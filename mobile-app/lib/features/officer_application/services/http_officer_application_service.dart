import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/auth/services/http_auth_service.dart';
import 'package:dmeas_mobile/features/officer_application/models/officer_application_models.dart';
import 'package:dmeas_mobile/features/officer_application/services/officer_application_service.dart';

/// Live HTTP implementation of [OfficerApplicationService] wired to the DMEAS
/// Node.js backend endpoints:
/// - `POST /api/officer-applications`
/// - `POST /api/officer-applications/resend-verification`
/// - `POST /api/officer-applications/verify-email`
/// - `POST /api/officer-applications/:id/documents`
/// - `POST /api/officer-applications/:id/submit`
/// - `POST /api/auth/activate-officer`
class HttpOfficerApplicationService implements OfficerApplicationService {
  HttpOfficerApplicationService({
    http.Client? client,
    String? baseUrl,
    this.timeout = const Duration(seconds: 20),
  }) : _client = client ?? http.Client(),
       _baseUrl = _normalizeBaseUrl(baseUrl ?? HttpAuthService.defaultBaseUrl());

  final http.Client _client;
  final String _baseUrl;
  final Duration timeout;

  VerifiedOfficerApplicantSession? _verifiedSession;
  String? _lastCreatedEmail;

  static String _normalizeBaseUrl(String raw) {
    final String trimmed = raw.trim();
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  @override
  Future<ServiceResult<void>> requestApplicantEmailVerification({
    required String email,
    String? fullName,
    String? phone,
    String? officerId,
    String? department,
    String? district,
  }) async {
    final String normalizedEmail = email.trim().toLowerCase();
    final bool hasFullDraft =
        (fullName ?? '').trim().isNotEmpty &&
        (phone ?? '').trim().isNotEmpty &&
        (officerId ?? '').trim().isNotEmpty &&
        (department ?? '').trim().isNotEmpty &&
        (district ?? '').trim().isNotEmpty;

    // If we already created an application for this email in this session (or
    // only an email was provided), hit the resend endpoint so a fresh link sends.
    if (!hasFullDraft || _lastCreatedEmail == normalizedEmail) {
      return resendApplicantEmailVerification(email: normalizedEmail);
    }

    try {
      final http.Response response = await _client
          .post(
            Uri.parse('$_baseUrl/api/officer-applications'),
            headers: const <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(<String, Object?>{
              'fullName': fullName!.trim(),
              'email': normalizedEmail,
              'phone': phone!.trim(),
              'officerId': officerId!.trim(),
              'department': department!.trim(),
              'district': district!.trim(),
            }),
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecode(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        _lastCreatedEmail = normalizedEmail;
        return ServiceResult<void>.success(
          message:
              _readString(body?['message']) ??
              'Verification email sent. Check your inbox.',
        );
      }

      return _mapError<void>(
        response.statusCode,
        body,
        fallback: 'Unable to send verification email.',
      );
    } on TimeoutException {
      return const ServiceResult<void>.unavailable(
        'Connection timed out. Please try again.',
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
        'Unable to send verification email right now.',
      );
    }
  }

  @override
  Future<ServiceResult<void>> resendApplicantEmailVerification({
    required String email,
  }) async {
    try {
      final http.Response response = await _client
          .post(
            Uri.parse('$_baseUrl/api/officer-applications/resend-verification'),
            headers: const <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(<String, Object?>{
              'email': email.trim().toLowerCase(),
            }),
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecode(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return ServiceResult<void>.success(
          message:
              _readString(body?['message']) ??
              'Verification email resent. Check your inbox.',
        );
      }

      return _mapError<void>(
        response.statusCode,
        body,
        fallback: 'Unable to resend verification email.',
      );
    } on TimeoutException {
      return const ServiceResult<void>.unavailable(
        'Connection timed out. Please try again.',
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
        'Unable to resend verification email right now.',
      );
    }
  }

  @override
  Future<ServiceResult<VerifiedOfficerApplicantSession>> verifyApplicantEmail({
    required String token,
  }) async {
    try {
      final http.Response response = await _client
          .post(
            Uri.parse('$_baseUrl/api/officer-applications/verify-email'),
            headers: const <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(<String, Object?>{'token': token.trim()}),
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecode(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final Map<String, Object?>? data =
            body?['data'] is Map<String, Object?>
            ? body!['data'] as Map<String, Object?>
            : null;
        final String? applicantToken = _readString(data?['applicantToken']);
        final Map<String, Object?>? app =
            data?['application'] is Map<String, Object?>
            ? data!['application'] as Map<String, Object?>
            : null;
        final int? appId = _readInt(app?['id']);

        if (applicantToken == null || appId == null || app == null) {
          return const ServiceResult<VerifiedOfficerApplicantSession>.failure(
            'Unexpected verification response from server.',
          );
        }

        final VerifiedOfficerApplicantSession session =
            VerifiedOfficerApplicantSession(
              applicationId: appId,
              applicantToken: applicantToken,
              fullName: _readString(app['fullName']) ?? '',
              email: _readString(app['email']) ?? '',
              phone: _readString(app['phone']) ?? '',
              officerId: _readString(app['officerId']) ?? '',
              department: _readString(app['department']) ?? '',
              district: _readString(app['district']) ?? '',
            );
        _verifiedSession = session;

        return ServiceResult<VerifiedOfficerApplicantSession>.success(
          message:
              _readString(body?['message']) ??
              'Applicant email verified. You may now upload your employment proof.',
          data: session,
        );
      }

      return _mapError<VerifiedOfficerApplicantSession>(
        response.statusCode,
        body,
        fallback: 'Verification link is invalid or has expired.',
      );
    } on TimeoutException {
      return const ServiceResult<VerifiedOfficerApplicantSession>.unavailable(
        'Connection timed out. Please try again.',
      );
    } on SocketException {
      return const ServiceResult<VerifiedOfficerApplicantSession>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } on http.ClientException {
      return const ServiceResult<VerifiedOfficerApplicantSession>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } catch (_) {
      return const ServiceResult<VerifiedOfficerApplicantSession>.failure(
        'Unable to verify email right now.',
      );
    }
  }

  @override
  Future<ServiceResult<void>> uploadEmploymentProof({
    required int applicationId,
    required String applicantToken,
    required SelectedEmploymentDocument document,
  }) async {
    if (document.bytes == null || document.bytes!.isEmpty) {
      return const ServiceResult<void>.failure(
        'Selected file data is unavailable. Please choose the document again.',
      );
    }

    try {
      final http.MultipartRequest req = http.MultipartRequest(
        'POST',
        Uri.parse('$_baseUrl/api/officer-applications/$applicationId/documents'),
      );
      req.headers['Accept'] = 'application/json';
      req.headers['Authorization'] = 'Bearer $applicantToken';
      req.files.add(
        http.MultipartFile.fromBytes(
          'document',
          document.bytes!,
          filename: document.fileName,
          contentType: _mediaTypeForExtension(document.extension),
        ),
      );

      final http.StreamedResponse streamed = await _client
          .send(req)
          .timeout(timeout);
      final http.Response response = await http.Response.fromStream(streamed);
      final Map<String, Object?>? body = _tryDecode(response.body);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return ServiceResult<void>.success(
          message:
              _readString(body?['message']) ??
              'Employment proof document uploaded securely.',
        );
      }

      return _mapError<void>(
        response.statusCode,
        body,
        fallback: 'Unable to upload employment proof document.',
      );
    } on TimeoutException {
      return const ServiceResult<void>.unavailable(
        'Document upload timed out. Please try again.',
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
        'Unable to upload employment proof right now.',
      );
    }
  }

  @override
  Future<ServiceResult<void>> submitApplication(
    OfficerApplicationDraft draft,
  ) async {
    final VerifiedOfficerApplicantSession? session = _verifiedSession;
    if (session == null) {
      return const ServiceResult<void>.failure(
        'Please verify your email link before submitting your application.',
      );
    }

    if (draft.employmentDocument != null) {
      final ServiceResult<void> uploadRes = await uploadEmploymentProof(
        applicationId: session.applicationId,
        applicantToken: session.applicantToken,
        document: draft.employmentDocument!,
      );
      if (!uploadRes.isSuccess) {
        return uploadRes;
      }
    }

    try {
      final http.Response response = await _client
          .post(
            Uri.parse(
              '$_baseUrl/api/officer-applications/${session.applicationId}/submit',
            ),
            headers: <String, String>{
              'Accept': 'application/json',
              'Authorization': 'Bearer ${session.applicantToken}',
            },
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecode(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return ServiceResult<void>.success(
          message:
              _readString(body?['message']) ??
              'Officer application submitted for administrator review.',
        );
      }

      return _mapError<void>(
        response.statusCode,
        body,
        fallback: 'Unable to submit officer application.',
      );
    } on TimeoutException {
      return const ServiceResult<void>.unavailable(
        'Connection timed out. Please try again.',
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
        'Unable to submit officer application right now.',
      );
    }
  }

  @override
  Future<ServiceResult<OfficerApplicationRecord>>
  fetchApplicationStatus() async {
    final VerifiedOfficerApplicantSession? session = _verifiedSession;
    if (session == null) {
      return const ServiceResult<OfficerApplicationRecord>.unavailable(
        'Use the secure status link sent to your email to view application status.',
      );
    }

    try {
      final http.Response response = await _client
          .get(
            Uri.parse(
              '$_baseUrl/api/officer-applications/${session.applicationId}/status',
            ),
            headers: <String, String>{
              'Accept': 'application/json',
              'Authorization': 'Bearer ${session.applicantToken}',
            },
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecode(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final Map<String, Object?>? data =
            body?['data'] is Map<String, Object?>
            ? body!['data'] as Map<String, Object?>
            : null;
        final Map<String, Object?>? app =
            data?['application'] is Map<String, Object?>
            ? data!['application'] as Map<String, Object?>
            : null;
        final String rawStatus = _readString(app?['applicationStatus']) ?? '';
        final OfficerApplicationStatus mapped = switch (rawStatus) {
          'approved' => OfficerApplicationStatus.approved,
          'rejected' => OfficerApplicationStatus.rejected,
          'pending_review' => OfficerApplicationStatus.pendingApproval,
          _ => OfficerApplicationStatus.correctionRequired,
        };
        return ServiceResult<OfficerApplicationRecord>.success(
          message: 'Application status retrieved.',
          data: OfficerApplicationRecord(
            status: mapped,
            applicationReference: 'APP-${session.applicationId}',
            submittedAt: DateTime.tryParse(
              _readString(app?['updatedAt']) ?? '',
            ),
            reviewerRemarks: _readString(app?['rejectionReason']),
          ),
        );
      }

      return _mapError<OfficerApplicationRecord>(
        response.statusCode,
        body,
        fallback: 'Unable to retrieve application status.',
      );
    } catch (_) {
      return const ServiceResult<OfficerApplicationRecord>.unavailable(
        'Unable to reach the DMEAS server.',
      );
    }
  }

  @override
  Future<ServiceResult<void>> activateOfficerAccount({
    required String token,
    required String newPassword,
  }) async {
    try {
      final http.Response response = await _client
          .post(
            Uri.parse('$_baseUrl/api/auth/activate-officer'),
            headers: const <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(<String, Object?>{
              'token': token.trim(),
              'newPassword': newPassword,
            }),
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecode(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return ServiceResult<void>.success(
          message:
              _readString(body?['message']) ??
              'Officer account activated. You can now sign in.',
        );
      }

      return _mapError<void>(
        response.statusCode,
        body,
        fallback: 'Unable to activate officer account.',
      );
    } on TimeoutException {
      return const ServiceResult<void>.unavailable(
        'Connection timed out. Please try again.',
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
        'Unable to activate officer account right now.',
      );
    }
  }

  MediaType _mediaTypeForExtension(String ext) {
    return switch (ext.toLowerCase()) {
      'pdf' => MediaType('application', 'pdf'),
      'png' => MediaType('image', 'png'),
      _ => MediaType('image', 'jpeg'),
    };
  }

  ServiceResult<T> _mapError<T>(
    int statusCode,
    Map<String, Object?>? body, {
    required String fallback,
  }) {
    if (statusCode == 503 || statusCode == 502 || statusCode == 504) {
      final Map<String, Object?>? errorObj =
          body?['error'] is Map<String, Object?>
          ? body!['error'] as Map<String, Object?>
          : null;
      return ServiceResult<T>.unavailable(
        _readString(errorObj?['message']) ??
            _readString(body?['message']) ??
            'Service is temporarily unavailable. Please try again.',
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
        if (detailMsg != null) return ServiceResult<T>.failure(detailMsg);
      }
    }
    return ServiceResult<T>.failure(
      _readString(errorObj?['message']) ??
          _readString(body?['message']) ??
          fallback,
    );
  }

  Map<String, Object?>? _tryDecode(String raw) {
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
      final String t = value.trim();
      return t.isEmpty ? null : t;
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
