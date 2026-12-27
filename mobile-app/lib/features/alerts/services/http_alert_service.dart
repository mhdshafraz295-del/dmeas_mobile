import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/alerts/models/emergency_alert.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';
import 'package:dmeas_mobile/features/auth/services/http_auth_service.dart';

/// Result returned by `POST /api/alerts/:id/safe`.
class AlertSafeCheckInResult {
  const AlertSafeCheckInResult({
    required this.safeCount,
    required this.markedSafeByMe,
  });

  final int safeCount;
  final bool markedSafeByMe;
}

/// Service interface for fetching live emergency alerts.
abstract class AlertService {
  Future<ServiceResult<AlertListResponse>> fetchAlerts({
    String? status,
    String? severity,
    String? district,
    double? lat,
    double? lng,
    String? search,
    int page = 1,
    int limit = 25,
  });

  Future<ServiceResult<EmergencyAlert>> createAlert(CreateAlertRequest request);

  Future<ServiceResult<EmergencyAlert>> resolveAlert(int alertId);

  Future<ServiceResult<AlertSafeCheckInResult>> markAlertSafe(int alertId);

  Future<ServiceResult<void>> deleteAlert(int alertId);
}

/// Live HTTP implementation of [AlertService] wired to `GET /api/alerts`.
class HttpAlertService implements AlertService {
  HttpAlertService({
    required this.authRepository,
    http.Client? client,
    String? baseUrl,
    this.timeout = const Duration(seconds: 15),
  }) : _client = client ?? http.Client(),
       _baseUrl = _normalizeBaseUrl(baseUrl ?? HttpAuthService.defaultBaseUrl());

  final AuthRepository authRepository;
  final http.Client _client;
  final String _baseUrl;
  final Duration timeout;

  static String _normalizeBaseUrl(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.endsWith('/')) {
      return trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  @override
  Future<ServiceResult<AlertListResponse>> fetchAlerts({
    String? status,
    String? severity,
    String? district,
    double? lat,
    double? lng,
    String? search,
    int page = 1,
    int limit = 25,
  }) async {
    final AuthSession? session = await authRepository.checkCurrentSession();
    if (session == null || session.accessToken.isEmpty) {
      return const ServiceResult<AlertListResponse>.failure(
        'Your session has expired. Please sign in again.',
      );
    }

    final Map<String, String> queryParams = <String, String>{
      'page': page.toString(),
      'limit': limit.toString(),
    };
    if (status != null && status.isNotEmpty) {
      queryParams['status'] = status;
    }
    if (severity != null && severity.isNotEmpty) {
      queryParams['severity'] = severity;
    }
    if (district != null && district.isNotEmpty) {
      queryParams['district'] = district;
    }
    if (lat != null && lng != null) {
      queryParams['lat'] = lat.toString();
      queryParams['lng'] = lng.toString();
    }
    if (search != null && search.trim().isNotEmpty) {
      queryParams['search'] = search.trim();
    }

    final Uri uri = Uri.parse(
      '$_baseUrl/api/alerts',
    ).replace(queryParameters: queryParams);

    try {
      final http.Response response = await _client
          .get(
            uri,
            headers: <String, String>{
              'Accept': 'application/json',
              'Authorization': 'Bearer ${session.accessToken}',
            },
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecodeJson(response.body);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final Object? data = body?['data'];
        if (data is! Map<String, Object?>) {
          return const ServiceResult<AlertListResponse>.failure(
            'Unexpected alerts response from server.',
          );
        }

        final List<EmergencyAlert> items = <EmergencyAlert>[];
        final Object? rawItems = data['items'];
        if (rawItems is List<Object?>) {
          for (final Object? entry in rawItems) {
            if (entry is Map<String, Object?>) {
              items.add(EmergencyAlert.fromJson(entry));
            }
          }
        }

        final Map<String, Object?>? pagination =
            data['pagination'] is Map<String, Object?>
            ? data['pagination'] as Map<String, Object?>
            : null;

        return ServiceResult<AlertListResponse>.success(
          message: 'Alerts loaded.',
          data: AlertListResponse(
            items: items,
            total: _readInt(pagination?['total']) ?? items.length,
            page: _readInt(pagination?['page']) ?? page,
            totalPages: _readInt(pagination?['totalPages']) ?? 1,
          ),
        );
      }

      if (response.statusCode == 401) {
        return const ServiceResult<AlertListResponse>.failure(
          'Your session has expired. Please sign in again.',
        );
      }

      if (response.statusCode == 503 ||
          response.statusCode == 502 ||
          response.statusCode == 504) {
        return const ServiceResult<AlertListResponse>.unavailable(
          'Alert service is temporarily unavailable. Pull to retry.',
        );
      }

      final Map<String, Object?>? errorObj =
          body?['error'] is Map<String, Object?>
          ? body!['error'] as Map<String, Object?>
          : null;
      final String message =
          _readString(errorObj?['message']) ??
          _readString(body?['message']) ??
          'Unable to load emergency alerts.';
      return ServiceResult<AlertListResponse>.failure(message);
    } on TimeoutException {
      return const ServiceResult<AlertListResponse>.unavailable(
        'Connection timed out. Pull to retry.',
      );
    } on SocketException {
      return const ServiceResult<AlertListResponse>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } on http.ClientException {
      return const ServiceResult<AlertListResponse>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } catch (_) {
      return const ServiceResult<AlertListResponse>.failure(
        'Unable to load emergency alerts right now.',
      );
    }
  }

  @override
  Future<ServiceResult<EmergencyAlert>> createAlert(
    CreateAlertRequest request,
  ) async {
    final AuthSession? session = await authRepository.checkCurrentSession();
    if (session == null || session.accessToken.isEmpty) {
      return const ServiceResult<EmergencyAlert>.failure(
        'Your session has expired. Please sign in again.',
      );
    }

    final Uri uri = Uri.parse('$_baseUrl/api/alerts');
    try {
      final http.Response response = await _client
          .post(
            uri,
            headers: <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer ${session.accessToken}',
            },
            body: jsonEncode(request.toJson()),
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecodeJson(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final Map<String, Object?>? data =
            body?['data'] is Map<String, Object?>
            ? body!['data'] as Map<String, Object?>
            : null;
        final Object? rawAlert = data?['alert'];
        if (rawAlert is Map<String, Object?>) {
          return ServiceResult<EmergencyAlert>.success(
            message: _readString(body?['message']) ?? 'Alert issued.',
            data: EmergencyAlert.fromJson(rawAlert),
          );
        }
        return const ServiceResult<EmergencyAlert>.failure(
          'Unexpected response while creating alert.',
        );
      }

      return _mapWriteError<EmergencyAlert>(
        response.statusCode,
        body,
        fallback: 'Unable to issue alert.',
      );
    } on TimeoutException {
      return const ServiceResult<EmergencyAlert>.unavailable(
        'Connection timed out. Try again.',
      );
    } on SocketException {
      return const ServiceResult<EmergencyAlert>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } on http.ClientException {
      return const ServiceResult<EmergencyAlert>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } catch (_) {
      return const ServiceResult<EmergencyAlert>.failure(
        'Unable to issue alert right now.',
      );
    }
  }

  @override
  Future<ServiceResult<EmergencyAlert>> resolveAlert(int alertId) async {
    final AuthSession? session = await authRepository.checkCurrentSession();
    if (session == null || session.accessToken.isEmpty) {
      return const ServiceResult<EmergencyAlert>.failure(
        'Your session has expired. Please sign in again.',
      );
    }

    final Uri uri = Uri.parse('$_baseUrl/api/alerts/$alertId/status');
    try {
      final http.Response response = await _client
          .patch(
            uri,
            headers: <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer ${session.accessToken}',
            },
            body: jsonEncode(<String, Object?>{'status': 'resolved'}),
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecodeJson(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final Map<String, Object?>? data =
            body?['data'] is Map<String, Object?>
            ? body!['data'] as Map<String, Object?>
            : null;
        final Object? rawAlert = data?['alert'];
        if (rawAlert is Map<String, Object?>) {
          return ServiceResult<EmergencyAlert>.success(
            message: _readString(body?['message']) ?? 'Alert marked resolved.',
            data: EmergencyAlert.fromJson(rawAlert),
          );
        }
        return const ServiceResult<EmergencyAlert>.failure(
          'Unexpected response while updating alert.',
        );
      }

      return _mapWriteError<EmergencyAlert>(
        response.statusCode,
        body,
        fallback: 'Unable to resolve alert.',
      );
    } on TimeoutException {
      return const ServiceResult<EmergencyAlert>.unavailable(
        'Connection timed out. Try again.',
      );
    } on SocketException {
      return const ServiceResult<EmergencyAlert>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } on http.ClientException {
      return const ServiceResult<EmergencyAlert>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } catch (_) {
      return const ServiceResult<EmergencyAlert>.failure(
        'Unable to resolve alert right now.',
      );
    }
  }

  @override
  Future<ServiceResult<AlertSafeCheckInResult>> markAlertSafe(
    int alertId,
  ) async {
    final AuthSession? session = await authRepository.checkCurrentSession();
    if (session == null || session.accessToken.isEmpty) {
      return const ServiceResult<AlertSafeCheckInResult>.failure(
        'Your session has expired. Please sign in again.',
      );
    }

    final Uri uri = Uri.parse('$_baseUrl/api/alerts/$alertId/safe');
    try {
      final http.Response response = await _client
          .post(
            uri,
            headers: <String, String>{
              'Accept': 'application/json',
              'Authorization': 'Bearer ${session.accessToken}',
            },
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecodeJson(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final Map<String, Object?>? data =
            body?['data'] is Map<String, Object?>
            ? body!['data'] as Map<String, Object?>
            : null;
        return ServiceResult<AlertSafeCheckInResult>.success(
          message: _readString(body?['message']) ?? 'Marked as safe.',
          data: AlertSafeCheckInResult(
            safeCount: _readInt(data?['safeCount']) ?? 1,
            markedSafeByMe: data?['markedSafeByMe'] != false,
          ),
        );
      }

      return _mapWriteError<AlertSafeCheckInResult>(
        response.statusCode,
        body,
        fallback: 'Unable to record safe check-in.',
      );
    } on TimeoutException {
      return const ServiceResult<AlertSafeCheckInResult>.unavailable(
        'Connection timed out. Try again.',
      );
    } on SocketException {
      return const ServiceResult<AlertSafeCheckInResult>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } on http.ClientException {
      return const ServiceResult<AlertSafeCheckInResult>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } catch (_) {
      return const ServiceResult<AlertSafeCheckInResult>.failure(
        'Unable to record safe check-in right now.',
      );
    }
  }

  @override
  Future<ServiceResult<void>> deleteAlert(int alertId) async {
    final AuthSession? session = await authRepository.checkCurrentSession();
    if (session == null || session.accessToken.isEmpty) {
      return const ServiceResult<void>.failure(
        'Your session has expired. Please sign in again.',
      );
    }

    final Uri uri = Uri.parse('$_baseUrl/api/alerts/$alertId');
    try {
      final http.Response response = await _client
          .delete(
            uri,
            headers: <String, String>{
              'Accept': 'application/json',
              'Authorization': 'Bearer ${session.accessToken}',
            },
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecodeJson(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return ServiceResult<void>.success(
          message: _readString(body?['message']) ?? 'Alert deleted',
        );
      }

      return _mapWriteError<void>(
        response.statusCode,
        body,
        fallback: 'Unable to delete alert.',
      );
    } on TimeoutException {
      return const ServiceResult<void>.unavailable(
        'Connection timed out. Try again.',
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
        'Unable to delete alert right now.',
      );
    }
  }

  ServiceResult<T> _mapWriteError<T>(
    int statusCode,
    Map<String, Object?>? body, {
    required String fallback,
  }) {
    if (statusCode == 401) {
      return const ServiceResult.failure(
        'Your session has expired. Please sign in again.',
      );
    }
    if (statusCode == 503 || statusCode == 502 || statusCode == 504) {
      return const ServiceResult.unavailable(
        'Alert service is temporarily unavailable. Try again soon.',
      );
    }
    final Map<String, Object?>? errorObj =
        body?['error'] is Map<String, Object?>
        ? body!['error'] as Map<String, Object?>
        : null;
    final Object? details = errorObj?['details'];
    if (details is List<Object?> && details.isNotEmpty) {
      final Object? first = details.first;
      if (first is Map<String, Object?>) {
        final String? detailMsg = _readString(first['message']);
        if (detailMsg != null) {
          return ServiceResult<T>.failure(detailMsg);
        }
      }
    }
    final String message =
        _readString(errorObj?['message']) ??
        _readString(body?['message']) ??
        fallback;
    return ServiceResult<T>.failure(message);
  }

  Map<String, Object?>? _tryDecodeJson(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      return decoded is Map<String, Object?> ? decoded : null;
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
