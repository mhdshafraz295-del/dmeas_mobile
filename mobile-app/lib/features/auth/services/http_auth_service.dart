import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/auth/models/user_role.dart';
import 'package:dmeas_mobile/features/auth/services/auth_service.dart';

/// Live HTTP implementation of [AuthService] wired to the DMEAS Node.js API.
///
/// Base URL can be overridden at build/run time using:
/// `--dart-define=DMEAS_API_BASE_URL=http://<host>:5000`
class HttpAuthService implements AuthService {
  HttpAuthService({
    http.Client? client,
    String? baseUrl,
    this.timeout = const Duration(seconds: 15),
  }) : _client = client ?? http.Client(),
       _baseUrl = _normalizeBaseUrl(baseUrl ?? defaultBaseUrl());

  static const String _refreshTokenKey = 'dmeas_mobile_refresh_token';
  static const String _envBaseUrl = String.fromEnvironment(
    'DMEAS_API_BASE_URL',
  );

  final http.Client _client;
  final String _baseUrl;
  final Duration timeout;

  AuthSession? _cachedSession;

  /// Resolves the default API base URL per platform for local development.
  /// Android emulators reach host localhost via `10.0.2.2`.
  static String defaultBaseUrl() {
    if (_envBaseUrl.trim().isNotEmpty) {
      return _envBaseUrl.trim();
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:5000';
    }
    return 'http://127.0.0.1:5000';
  }

  static String _normalizeBaseUrl(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.endsWith('/')) {
      return trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  Uri _uri(String path) => Uri.parse('$_baseUrl$path');

  Map<String, String> _jsonHeaders({String? accessToken}) {
    final Map<String, String> headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (accessToken != null && accessToken.isNotEmpty) {
      headers['Authorization'] = 'Bearer $accessToken';
    }
    return headers;
  }

  @override
  Future<AuthSession?> getActiveSession() async {
    if (_cachedSession != null && !_cachedSession!.isExpired) {
      return _cachedSession;
    }

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? storedRefreshToken = prefs.getString(_refreshTokenKey);
    if (storedRefreshToken == null || storedRefreshToken.isEmpty) {
      return null;
    }

    try {
      final http.Response response = await _client
          .post(
            _uri('/api/auth/refresh'),
            headers: _jsonHeaders(),
            body: jsonEncode(<String, Object?>{
              'refreshToken': storedRefreshToken,
            }),
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecodeJson(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final _ParsedSession? parsed = _parseSessionData(body?['data']);
        if (parsed != null) {
          _cachedSession = parsed.session;
          if (parsed.refreshToken != null && parsed.refreshToken!.isNotEmpty) {
            await prefs.setString(_refreshTokenKey, parsed.refreshToken!);
          }
          return _cachedSession;
        }
      }

      if (response.statusCode == 401 || response.statusCode == 403) {
        await prefs.remove(_refreshTokenKey);
        _cachedSession = null;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<ServiceResult<AuthSession>> login(LoginRequest request) async {
    try {
      final http.Response response = await _client
          .post(
            _uri('/api/auth/login'),
            headers: _jsonHeaders(),
            body: jsonEncode(<String, Object?>{
              'email': request.email.trim().toLowerCase(),
              'password': request.password,
            }),
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecodeJson(response.body);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final _ParsedSession? parsed = _parseSessionData(body?['data']);
        if (parsed == null) {
          return const ServiceResult<AuthSession>.failure(
            'Unexpected sign-in response from server.',
          );
        }

        _cachedSession = parsed.session;
        if (parsed.refreshToken != null && parsed.refreshToken!.isNotEmpty) {
          final SharedPreferences prefs = await SharedPreferences.getInstance();
          await prefs.setString(_refreshTokenKey, parsed.refreshToken!);
        }

        final String message =
            _readString(body?['message']) ?? 'Signed in successfully.';
        return ServiceResult<AuthSession>.success(
          message: message,
          data: parsed.session,
        );
      }

      return _mapErrorResult<AuthSession>(
        response.statusCode,
        body,
        fallback: 'Invalid email or password.',
      );
    } on TimeoutException {
      return const ServiceResult<AuthSession>.unavailable(
        'Connection timed out. Check your network and try again.',
      );
    } on SocketException {
      return const ServiceResult<AuthSession>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } on http.ClientException {
      return const ServiceResult<AuthSession>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } catch (_) {
      return const ServiceResult<AuthSession>.failure(
        'Unable to sign in right now. Please try again.',
      );
    }
  }

  @override
  Future<ServiceResult<void>> registerCivilian(
    CivilianRegistrationRequest request,
  ) async {
    try {
      final http.Response response = await _client
          .post(
            _uri('/api/auth/register'),
            headers: _jsonHeaders(),
            body: jsonEncode(<String, Object?>{
              'fullName': request.fullName.trim(),
              'email': request.email.trim().toLowerCase(),
              'phone': request.phoneNumber.trim(),
              'password': request.password,
            }),
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecodeJson(response.body);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final String message =
            _readString(body?['message']) ??
            'Account created. Check your email to verify your address.';
        return ServiceResult<void>.success(message: message);
      }

      return _mapErrorResult<void>(
        response.statusCode,
        body,
        fallback: 'Unable to create account. Check your details and try again.',
      );
    } on TimeoutException {
      return const ServiceResult<void>.unavailable(
        'Connection timed out. Check your network and try again.',
      );
    } on SocketException {
      return const ServiceResult<void>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } on http.ClientException {
      return const ServiceResult<void>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } catch (_) {
      return const ServiceResult<void>.failure(
        'Unable to create account right now. Please try again.',
      );
    }
  }

  @override
  Future<ServiceResult<void>> verifyEmail({required String token}) async {
    return _postVoid(
      '/api/auth/verify-email',
      <String, Object?>{'token': token.trim()},
      defaultSuccess: 'Email verified successfully.',
      defaultFailure: 'Verification link is invalid or has expired.',
    );
  }

  @override
  Future<ServiceResult<void>> resendVerificationEmail({
    required String email,
  }) async {
    return _postVoid(
      '/api/auth/resend-verification',
      <String, Object?>{'email': email.trim().toLowerCase()},
      defaultSuccess: 'Verification email sent if an unverified account exists.',
      defaultFailure: 'Unable to resend verification email.',
    );
  }

  @override
  Future<ServiceResult<void>> requestPasswordReset({
    required String email,
  }) async {
    return _postVoid(
      '/api/auth/forgot-password',
      <String, Object?>{'email': email.trim().toLowerCase()},
      defaultSuccess: 'Password reset instructions sent if an account exists.',
      defaultFailure: 'Unable to request password reset.',
    );
  }

  @override
  Future<ServiceResult<void>> resetPassword({
    required String token,
    required String newPassword,
  }) async {
    return _postVoid(
      '/api/auth/reset-password',
      <String, Object?>{'token': token.trim(), 'newPassword': newPassword},
      defaultSuccess: 'Password updated successfully.',
      defaultFailure: 'Reset link is invalid or has expired.',
    );
  }

  @override
  Future<ServiceResult<void>> logout() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? storedRefreshToken = prefs.getString(_refreshTokenKey);
    final String? accessToken = _cachedSession?.accessToken;

    _cachedSession = null;
    await prefs.remove(_refreshTokenKey);

    try {
      final http.Response response = await _client
          .post(
            _uri('/api/auth/logout'),
            headers: _jsonHeaders(accessToken: accessToken),
            body: jsonEncode(<String, Object?>{
              if (storedRefreshToken != null && storedRefreshToken.isNotEmpty)
                'refreshToken': storedRefreshToken,
            }),
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecodeJson(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return ServiceResult<void>.success(
          message: _readString(body?['message']) ?? 'Signed out.',
        );
      }
      return const ServiceResult<void>.success(message: 'Signed out.');
    } catch (_) {
      return const ServiceResult<void>.success(message: 'Signed out.');
    }
  }

  Future<ServiceResult<void>> _postVoid(
    String path,
    Map<String, Object?> payload, {
    required String defaultSuccess,
    required String defaultFailure,
  }) async {
    try {
      final http.Response response = await _client
          .post(_uri(path), headers: _jsonHeaders(), body: jsonEncode(payload))
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecodeJson(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return ServiceResult<void>.success(
          message: _readString(body?['message']) ?? defaultSuccess,
        );
      }
      return _mapErrorResult<void>(
        response.statusCode,
        body,
        fallback: defaultFailure,
      );
    } on TimeoutException {
      return const ServiceResult<void>.unavailable(
        'Connection timed out. Check your network and try again.',
      );
    } on SocketException {
      return const ServiceResult<void>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } on http.ClientException {
      return const ServiceResult<void>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } catch (_) {
      return ServiceResult<void>.failure(defaultFailure);
    }
  }

  ServiceResult<T> _mapErrorResult<T>(
    int statusCode,
    Map<String, Object?>? body, {
    required String fallback,
  }) {
    final Map<String, Object?>? errorObj = body?['error'] is Map<String, Object?>
        ? body!['error'] as Map<String, Object?>
        : null;
    final String? code = _readString(errorObj?['code']);
    final String? serverMessage =
        _readString(errorObj?['message']) ?? _readString(body?['message']);

    if (statusCode == 503 || statusCode == 502 || statusCode == 504) {
      return ServiceResult<T>.unavailable(
        serverMessage ?? 'Service is temporarily unavailable. Try again soon.',
      );
    }

    if (statusCode == 429) {
      final Map<String, Object?>? details =
          errorObj?['details'] is Map<String, Object?>
          ? errorObj!['details'] as Map<String, Object?>
          : null;
      final int? retrySeconds = _readInt(details?['retryAfterSeconds']);
      if (serverMessage != null && serverMessage.isNotEmpty) {
        return ServiceResult<T>.failure(serverMessage);
      }
      if (retrySeconds != null && retrySeconds > 0) {
        final int mins = (retrySeconds / 60).ceil();
        return ServiceResult<T>.failure(
          'Too many attempts. Try again in $mins min.',
        );
      }
      return const ServiceResult.failure(
        'Too many attempts. Please wait and try again.',
      );
    }

    if (code == 'INVALID_OR_EXPIRED_TOKEN' || code == 'TOKEN_EXPIRED') {
      return ServiceResult<T>.invalidOrExpired(serverMessage ?? fallback);
    }

    // Surface first field validation detail if backend returns Zod issues
    final Object? details = errorObj?['details'];
    if (details is List<Object?> && details.isNotEmpty) {
      final Object? first = details.first;
      if (first is Map<String, Object?>) {
        final String? issueMessage = _readString(first['message']);
        if (issueMessage != null && issueMessage.isNotEmpty) {
          return ServiceResult<T>.failure(issueMessage);
        }
      }
    }

    return ServiceResult<T>.failure(serverMessage ?? fallback);
  }

  _ParsedSession? _parseSessionData(Object? rawData) {
    if (rawData is! Map<String, Object?>) return null;
    final String? accessToken = _readString(rawData['accessToken']);
    final Object? rawUser = rawData['user'];
    if (accessToken == null ||
        accessToken.isEmpty ||
        rawUser is! Map<String, Object?>) {
      return null;
    }

    final int expiresInSeconds = _readInt(rawData['expiresIn']) ?? 900;
    final String? refreshToken = _readString(rawData['refreshToken']);
    final UserRole role = _parseRole(_readString(rawUser['role']));
    final String status =
        (_readString(rawUser['accountStatus']) ?? '').toLowerCase();

    final UserProfile profile = UserProfile(
      id: (rawUser['id'] ?? '').toString(),
      fullName: _readString(rawUser['fullName']) ?? '',
      email: _readString(rawUser['email']) ?? '',
      phoneNumber: _readString(rawUser['phone']) ?? '',
      role: role,
      emailVerified: _parseEmailVerified(rawUser),
      isActive: status == 'active',
    );

    return _ParsedSession(
      session: AuthSession(
        user: profile,
        accessToken: accessToken,
        expiresAt: DateTime.now().add(Duration(seconds: expiresInSeconds)),
      ),
      refreshToken: refreshToken,
    );
  }

  /// Backend `toPublicUser` returns `emailVerified` as a boolean. A legacy
  /// `emailVerifiedAt` timestamp is accepted as a fallback only.
  bool _parseEmailVerified(Map<String, Object?> rawUser) {
    final Object? flag = rawUser['emailVerified'];
    if (flag is bool) return flag;
    if (flag is num) return flag != 0;
    if (flag is String) return flag.toLowerCase() == 'true';
    final Object? verifiedAt = rawUser['emailVerifiedAt'];
    return verifiedAt is String && verifiedAt.trim().isNotEmpty;
  }

  UserRole _parseRole(String? raw) {
    return switch ((raw ?? '').toLowerCase()) {
      'officer' => UserRole.officer,
      'admin' || 'administrator' => UserRole.administrator,
      _ => UserRole.civilian,
    };
  }

  Map<String, Object?>? _tryDecodeJson(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) {
        return decoded;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  String? _readString(Object? value) {
    if (value is String) {
      final String trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }
    return null;
  }

  int? _readInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }
}

class _ParsedSession {
  const _ParsedSession({required this.session, this.refreshToken});

  final AuthSession session;
  final String? refreshToken;
}
