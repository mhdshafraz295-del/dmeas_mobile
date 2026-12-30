import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';
import 'package:dmeas_mobile/features/auth/services/http_auth_service.dart';
import 'package:dmeas_mobile/features/incidents/models/incident.dart';

/// Service interface for civilian incident reporting, SOS dispatch,
/// 2-way live location tracking, and officer review.
abstract class IncidentService {
  Future<ServiceResult<IncidentListResponse>> fetchIncidents({
    String? status,
    String? district,
    double? lat,
    double? lng,
    int page = 1,
    int limit = 30,
  });

  Future<ServiceResult<IncidentReport>> getIncidentById(int incidentId);

  Future<ServiceResult<CreateIncidentResponse>> createIncident(
    CreateIncidentRequest request,
  );

  Future<ServiceResult<IncidentReport>> updateIncidentStatus({
    required int incidentId,
    required String status,
    String? reviewNotes,
    bool? broadcastAlert,
  });

  Future<ServiceResult<void>> updateUserLocation({
    required double latitude,
    required double longitude,
  });

  Future<ServiceResult<IncidentReport>> updateReporterLocation({
    required int incidentId,
    required double latitude,
    required double longitude,
  });

  Future<ServiceResult<void>> deleteIncident(int incidentId);

  String? resolvePhotoUrl(String? photoUrl);
}

abstract interface class OfficerLocationService {
  Future<ServiceResult<void>> shareOfficerLocation({
    required double latitude,
    required double longitude,
    int? teamId,
    bool sharingActive = true,
  });

  Future<ServiceResult<int?>> getActiveTeamForIncident(int incidentId);
}

/// Live HTTP implementation wired to Step 1 `/api/incidents` & `/api/auth/location`.
class HttpIncidentService implements IncidentService, OfficerLocationService {
  HttpIncidentService({
    required this.authRepository,
    http.Client? client,
    String? baseUrl,
    this.timeout = const Duration(seconds: 20),
  }) : _client = client ?? http.Client(),
       _baseUrl = _normalizeBaseUrl(baseUrl ?? HttpAuthService.defaultBaseUrl());

  final AuthRepository authRepository;
  final http.Client _client;
  final String _baseUrl;
  final Duration timeout;

  static String _normalizeBaseUrl(String raw) {
    final String t = raw.trim();
    return t.endsWith('/') ? t.substring(0, t.length - 1) : t;
  }

  @override
  String? resolvePhotoUrl(String? photoUrl) {
    if (photoUrl == null || photoUrl.trim().isEmpty) return null;
    final String trimmed = photoUrl.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    return trimmed.startsWith('/') ? '$_baseUrl$trimmed' : '$_baseUrl/$trimmed';
  }

  @override
  Future<ServiceResult<IncidentListResponse>> fetchIncidents({
    String? status,
    String? district,
    double? lat,
    double? lng,
    int page = 1,
    int limit = 30,
  }) async {
    final AuthSession? session = await authRepository.checkCurrentSession();
    if (session == null || session.accessToken.isEmpty) {
      return const ServiceResult<IncidentListResponse>.failure(
        'Your session has expired. Please sign in again.',
      );
    }

    final Map<String, String> query = <String, String>{
      'page': page.toString(),
      'limit': limit.toString(),
    };
    if (status != null && status.isNotEmpty) query['status'] = status;
    if (district != null && district.isNotEmpty) query['district'] = district;
    if (lat != null && lng != null) {
      query['lat'] = lat.toString();
      query['lng'] = lng.toString();
    }

    final Uri uri = Uri.parse(
      '$_baseUrl/api/incidents',
    ).replace(queryParameters: query);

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

      final Map<String, Object?>? body = _tryDecode(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final Object? data = body?['data'];
        if (data is! Map<String, Object?>) {
          return const ServiceResult<IncidentListResponse>.failure(
            'Unexpected incidents response from server.',
          );
        }
        final List<IncidentReport> items = <IncidentReport>[];
        final Object? rawItems = data['items'];
        if (rawItems is List<Object?>) {
          for (final Object? entry in rawItems) {
            if (entry is Map<String, Object?>) {
              items.add(IncidentReport.fromJson(entry));
            }
          }
        }
        final Map<String, Object?>? pagination =
            data['pagination'] is Map<String, Object?>
            ? data['pagination'] as Map<String, Object?>
            : null;
        return ServiceResult<IncidentListResponse>.success(
          message: 'Incidents loaded.',
          data: IncidentListResponse(
            items: items,
            total: _readInt(pagination?['total']) ?? items.length,
            page: _readInt(pagination?['page']) ?? page,
            totalPages: _readInt(pagination?['totalPages']) ?? 1,
          ),
        );
      }
      return _mapError<IncidentListResponse>(
        response.statusCode,
        body,
        fallback: 'Unable to load incident reports.',
      );
    } on TimeoutException {
      return const ServiceResult<IncidentListResponse>.unavailable(
        'Connection timed out. Pull to retry.',
      );
    } on SocketException {
      return const ServiceResult<IncidentListResponse>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } on http.ClientException {
      return const ServiceResult<IncidentListResponse>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } catch (_) {
      return const ServiceResult<IncidentListResponse>.failure(
        'Unable to load incident reports right now.',
      );
    }
  }

  @override
  Future<ServiceResult<IncidentReport>> getIncidentById(int incidentId) async {
    final AuthSession? session = await authRepository.checkCurrentSession();
    if (session == null || session.accessToken.isEmpty) {
      return const ServiceResult<IncidentReport>.failure(
        'Your session has expired. Please sign in again.',
      );
    }

    try {
      final http.Response response = await _client
          .get(
            Uri.parse('$_baseUrl/api/incidents/$incidentId'),
            headers: <String, String>{
              'Accept': 'application/json',
              'Authorization': 'Bearer ${session.accessToken}',
            },
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecode(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final Map<String, Object?>? data =
            body?['data'] is Map<String, Object?>
            ? body!['data'] as Map<String, Object?>
            : null;
        final Object? rawIncident = data?['incident'];
        if (rawIncident is Map<String, Object?>) {
          return ServiceResult<IncidentReport>.success(
            message: 'Incident loaded.',
            data: IncidentReport.fromJson(rawIncident),
          );
        }
      }
      return _mapError<IncidentReport>(
        response.statusCode,
        body,
        fallback: 'Unable to refresh incident.',
      );
    } catch (_) {
      return const ServiceResult<IncidentReport>.unavailable(
        'Unable to refresh incident right now.',
      );
    }
  }

  @override
  Future<ServiceResult<CreateIncidentResponse>> createIncident(
    CreateIncidentRequest request,
  ) async {
    final AuthSession? session = await authRepository.checkCurrentSession();
    if (session == null || session.accessToken.isEmpty) {
      return const ServiceResult<CreateIncidentResponse>.failure(
        'Your session has expired. Please sign in again.',
      );
    }

    final Uri uri = Uri.parse('$_baseUrl/api/incidents');
    try {
      late final http.Response response;

      if (request.hasPhoto) {
        final http.MultipartRequest multipart = http.MultipartRequest(
          'POST',
          uri,
        );
        multipart.headers['Accept'] = 'application/json';
        multipart.headers['Authorization'] = 'Bearer ${session.accessToken}';
        multipart.fields.addAll(request.toMultipartFields());

        final MediaType contentType = _parseMediaType(request.photoMimeType);
        multipart.files.add(
          http.MultipartFile.fromBytes(
            'photo',
            request.photoBytes!,
            filename: request.photoFilename ?? 'incident.jpg',
            contentType: contentType,
          ),
        );
        final http.StreamedResponse streamed = await _client
            .send(multipart)
            .timeout(timeout);
        response = await http.Response.fromStream(streamed);
      } else {
        response = await _client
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
      }

      final Map<String, Object?>? body = _tryDecode(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final Map<String, Object?>? data =
            body?['data'] is Map<String, Object?>
            ? body!['data'] as Map<String, Object?>
            : null;
        final Object? rawIncident = data?['incident'];
        if (rawIncident is Map<String, Object?>) {
          final IncidentReport incident = IncidentReport.fromJson(rawIncident);
          final String msg =
              _readString(data?['message']) ??
              _readString(body?['message']) ??
              'Alert dispatched automatically.';
          return ServiceResult<CreateIncidentResponse>.success(
            message: msg,
            data: CreateIncidentResponse(
              incident: incident,
              matchedService:
                  _readString(data?['matchedService']) ??
                  incident.targetService,
              helpNearbyCount: _readInt(data?['helpNearbyCount']) ?? 0,
              routeAlertNearbyCount:
                  _readInt(data?['routeAlertNearbyCount']) ?? 0,
              message: msg,
            ),
          );
        }
      }
      return _mapError<CreateIncidentResponse>(
        response.statusCode,
        body,
        fallback: 'Unable to submit incident report.',
      );
    } on TimeoutException {
      return const ServiceResult<CreateIncidentResponse>.unavailable(
        'Connection timed out. Try again.',
      );
    } on SocketException {
      return const ServiceResult<CreateIncidentResponse>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } on http.ClientException {
      return const ServiceResult<CreateIncidentResponse>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } catch (_) {
      return const ServiceResult<CreateIncidentResponse>.failure(
        'Unable to submit incident report right now.',
      );
    }
  }

  @override
  Future<ServiceResult<IncidentReport>> updateIncidentStatus({
    required int incidentId,
    required String status,
    String? reviewNotes,
    bool? broadcastAlert,
  }) async {
    final AuthSession? session = await authRepository.checkCurrentSession();
    if (session == null || session.accessToken.isEmpty) {
      return const ServiceResult<IncidentReport>.failure(
        'Your session has expired. Please sign in again.',
      );
    }

    try {
      final http.Response response = await _client
          .patch(
            Uri.parse('$_baseUrl/api/incidents/$incidentId/status'),
            headers: <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer ${session.accessToken}',
            },
            body: jsonEncode(<String, Object?>{
              'status': status,
              if (reviewNotes != null && reviewNotes.trim().isNotEmpty)
                'review_notes': reviewNotes.trim(),
              'broadcast_alert': ?broadcastAlert,
            }),
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecode(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final Map<String, Object?>? data =
            body?['data'] is Map<String, Object?>
            ? body!['data'] as Map<String, Object?>
            : null;
        final Object? rawIncident = data?['incident'];
        if (rawIncident is Map<String, Object?>) {
          return ServiceResult<IncidentReport>.success(
            message: _readString(body?['message']) ?? 'Incident updated.',
            data: IncidentReport.fromJson(rawIncident),
          );
        }
      }
      return _mapError<IncidentReport>(
        response.statusCode,
        body,
        fallback: 'Unable to update incident status.',
      );
    } on TimeoutException {
      return const ServiceResult<IncidentReport>.unavailable(
        'Connection timed out. Try again.',
      );
    } on SocketException {
      return const ServiceResult<IncidentReport>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } on http.ClientException {
      return const ServiceResult<IncidentReport>.unavailable(
        'Cannot reach the DMEAS server. Check your connection.',
      );
    } catch (_) {
      return const ServiceResult<IncidentReport>.failure(
        'Unable to update incident status right now.',
      );
    }
  }

  @override
  Future<ServiceResult<void>> updateUserLocation({
    required double latitude,
    required double longitude,
  }) async {
    final AuthSession? session = await authRepository.checkCurrentSession();
    if (session == null || session.accessToken.isEmpty) {
      return const ServiceResult<void>.failure(
        'Your session has expired. Please sign in again.',
      );
    }

    try {
      final http.Response response = await _client
          .patch(
            Uri.parse('$_baseUrl/api/auth/location'),
            headers: <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer ${session.accessToken}',
            },
            body: jsonEncode(<String, Object?>{
              'latitude': latitude,
              'longitude': longitude,
            }),
          )
          .timeout(timeout);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return const ServiceResult<void>.success(message: 'Location updated.');
      }
      return _mapError<void>(
        response.statusCode,
        _tryDecode(response.body),
        fallback: 'Unable to update location.',
      );
    } catch (_) {
      return const ServiceResult<void>.unavailable(
        'Unable to update location right now.',
      );
    }
  }

  @override
  Future<ServiceResult<void>> shareOfficerLocation({
    required double latitude,
    required double longitude,
    int? teamId,
    bool sharingActive = true,
  }) async {
    final AuthSession? session = await authRepository.checkCurrentSession();
    if (session == null || session.accessToken.isEmpty) {
      return const ServiceResult<void>.failure(
        'Your session has expired. Please sign in again.',
      );
    }
    try {
      final http.Response response = await _client
          .post(
            Uri.parse('$_baseUrl/api/gis/locations'),
            headers: <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer ${session.accessToken}',
            },
            body: jsonEncode(<String, Object?>{
              'latitude': latitude,
              'longitude': longitude,
              'team_id': ?teamId,
              'sharing_active': sharingActive,
            }),
          )
          .timeout(timeout);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return ServiceResult<void>.success(
          message: sharingActive
              ? 'Officer location sharing is active.'
              : 'Officer location sharing stopped.',
        );
      }
      return _mapError<void>(
        response.statusCode,
        _tryDecode(response.body),
        fallback: 'Unable to update officer location sharing.',
      );
    } on TimeoutException {
      return const ServiceResult<void>.unavailable(
        'Location update timed out.',
      );
    } catch (_) {
      return const ServiceResult<void>.unavailable(
        'Unable to update officer location sharing right now.',
      );
    }
  }

  @override
  Future<ServiceResult<int?>> getActiveTeamForIncident(int incidentId) async {
    final AuthSession? session = await authRepository.checkCurrentSession();
    if (session == null || session.accessToken.isEmpty) {
      return const ServiceResult<int?>.failure(
        'Your session has expired. Please sign in again.',
      );
    }
    try {
      final http.Response response = await _client
          .get(
            Uri.parse('$_baseUrl/api/module3/incidents/$incidentId'),
            headers: <String, String>{
              'Accept': 'application/json',
              'Authorization': 'Bearer ${session.accessToken}',
            },
          )
          .timeout(timeout);
      final Map<String, Object?>? body = _tryDecode(response.body);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return _mapError<int?>(
          response.statusCode,
          body,
          fallback: 'Unable to load assigned response team.',
        );
      }
      final Map<String, Object?>? data = body?['data'] is Map<String, Object?>
          ? body!['data'] as Map<String, Object?>
          : null;
      final Object? raw = data?['assignments'];
      if (raw is List<Object?>) {
        for (final Object? item in raw) {
          if (item is Map<String, Object?> &&
              const <String>{
                'assigned',
                'dispatched',
                'arrived',
              }.contains(item['status'])) {
            final int? id = _readInt(item['teamId']);
            if (id != null) {
              return ServiceResult<int?>.success(
                message: 'Assigned response team loaded.',
                data: id,
              );
            }
          }
        }
      }
      return const ServiceResult<int?>.success(
        message: 'No active response team is assigned.',
        data: null,
      );
    } on TimeoutException {
      return const ServiceResult<int?>.unavailable(
        'Response team request timed out.',
      );
    } catch (_) {
      return const ServiceResult<int?>.unavailable(
        'Unable to load the assigned response team.',
      );
    }
  }

  @override
  Future<ServiceResult<IncidentReport>> updateReporterLocation({
    required int incidentId,
    required double latitude,
    required double longitude,
  }) async {
    final AuthSession? session = await authRepository.checkCurrentSession();
    if (session == null || session.accessToken.isEmpty) {
      return const ServiceResult<IncidentReport>.failure(
        'Your session has expired. Please sign in again.',
      );
    }

    try {
      final http.Response response = await _client
          .patch(
            Uri.parse('$_baseUrl/api/incidents/$incidentId/reporter-location'),
            headers: <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer ${session.accessToken}',
            },
            body: jsonEncode(<String, Object?>{
              'latitude': latitude,
              'longitude': longitude,
            }),
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecode(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final Map<String, Object?>? data = body?['data'] is Map<String, Object?>
            ? body!['data'] as Map<String, Object?>
            : null;
        final Object? rawIncident = data?['incident'];
        if (rawIncident is Map<String, Object?>) {
          return ServiceResult<IncidentReport>.success(
            message: 'Live location updated.',
            data: IncidentReport.fromJson(rawIncident),
          );
        }
      }
      return _mapError<IncidentReport>(
        response.statusCode,
        body,
        fallback: 'Unable to update live location.',
      );
    } catch (_) {
      return const ServiceResult<IncidentReport>.unavailable(
        'Unable to update live location right now.',
      );
    }
  }

  @override
  Future<ServiceResult<void>> deleteIncident(int incidentId) async {
    final AuthSession? session = await authRepository.checkCurrentSession();
    if (session == null || session.accessToken.isEmpty) {
      return const ServiceResult<void>.failure(
        'Your session has expired. Please sign in again.',
      );
    }

    try {
      final http.Response response = await _client
          .delete(
            Uri.parse('$_baseUrl/api/incidents/$incidentId'),
            headers: <String, String>{
              'Accept': 'application/json',
              'Authorization': 'Bearer ${session.accessToken}',
            },
          )
          .timeout(timeout);

      final Map<String, Object?>? body = _tryDecode(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return ServiceResult<void>.success(
          message: _readString(body?['message']) ?? 'Report deleted',
        );
      }
      return _mapError<void>(
        response.statusCode,
        body,
        fallback: 'Unable to delete report.',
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
        'Unable to delete report right now.',
      );
    }
  }

  MediaType _parseMediaType(String? mime) {
    final String lower = (mime ?? 'image/jpeg').toLowerCase();
    if (lower == 'image/png') return MediaType('image', 'png');
    if (lower == 'image/webp') return MediaType('image', 'webp');
    return MediaType('image', 'jpeg');
  }

  ServiceResult<T> _mapError<T>(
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
        'Service is temporarily unavailable. Try again soon.',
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
