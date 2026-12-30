import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';
import 'package:dmeas_mobile/features/auth/services/http_auth_service.dart';
import 'package:dmeas_mobile/features/gis/models/gis_models.dart';

abstract interface class GisDataService {
  Future<ServiceResult<List<GisZone>>> fetchZones();
  Future<ServiceResult<List<GisPlace>>> fetchPlaces();
  Future<ServiceResult<List<GisLocationUpdate>>> fetchLocationUpdates({
    bool history = false,
    DateTime? from,
    DateTime? to,
  });
  Future<ServiceResult<List<GisZoneEvent>>> fetchZoneEvents({
    DateTime? from,
    DateTime? to,
  });
}

class HttpGisService implements GisDataService {
  HttpGisService({
    required this.authRepository,
    http.Client? client,
    String? baseUrl,
    this.timeout = const Duration(seconds: 15),
  }) : _client = client ?? http.Client(),
       _baseUrl = _normalize(baseUrl ?? HttpAuthService.defaultBaseUrl());

  final AuthRepository authRepository;
  final http.Client _client;
  final String _baseUrl;
  final Duration timeout;

  static String _normalize(String value) =>
      value.trim().replaceFirst(RegExp(r'/+$'), '');

  @override
  Future<ServiceResult<List<GisZone>>> fetchZones() => _getList<GisZone>(
    '/api/gis/zones',
    GisZone.fromJson,
    'Unable to load emergency zones.',
  );

  @override
  Future<ServiceResult<List<GisPlace>>> fetchPlaces() => _getList<GisPlace>(
    '/api/gis/places',
    GisPlace.fromJson,
    'Unable to load safe locations.',
  );

  @override
  Future<ServiceResult<List<GisLocationUpdate>>> fetchLocationUpdates({
    bool history = false,
    DateTime? from,
    DateTime? to,
  }) {
    final Map<String, String> query = <String, String>{
      if (history) 'history': 'true',
      if (from != null) 'from': from.toUtc().toIso8601String(),
      if (to != null) 'to': to.toUtc().toIso8601String(),
    };
    final String path = Uri(
      path: '/api/gis/locations',
      queryParameters: query.isEmpty ? null : query,
    ).toString();
    return _getList<GisLocationUpdate>(
      path,
      GisLocationUpdate.fromJson,
      'Unable to load authorized location updates.',
    );
  }

  @override
  Future<ServiceResult<List<GisZoneEvent>>> fetchZoneEvents({
    DateTime? from,
    DateTime? to,
  }) {
    final Map<String, String> query = <String, String>{
      if (from != null) 'from': from.toUtc().toIso8601String(),
      if (to != null) 'to': to.toUtc().toIso8601String(),
    };
    final String path = Uri(
      path: '/api/gis/zone-events',
      queryParameters: query.isEmpty ? null : query,
    ).toString();
    return _getList<GisZoneEvent>(
      path,
      GisZoneEvent.fromJson,
      'Unable to load geofence history.',
    );
  }

  Future<ServiceResult<List<T>>> _getList<T>(
    String path,
    T Function(Map<String, Object?>) decode,
    String fallback,
  ) async {
    final AuthSession? session = await authRepository.checkCurrentSession();
    if (session == null || session.accessToken.isEmpty) {
      return ServiceResult<List<T>>.failure(
        'Your session has expired. Please sign in again.',
      );
    }
    try {
      final http.Response response = await _client
          .get(
            Uri.parse('$_baseUrl$path'),
            headers: <String, String>{
              'Accept': 'application/json',
              'Authorization': 'Bearer ${session.accessToken}',
            },
          )
          .timeout(timeout);
      final Object? parsed = jsonDecode(response.body);
      final Map<String, Object?>? body = parsed is Map<String, Object?>
          ? parsed
          : null;
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          body?['success'] != true) {
        final Object? error = body?['error'];
        final String message =
            error is Map<String, Object?> && error['message'] is String
            ? error['message'] as String
            : fallback;
        return ServiceResult<List<T>>.failure(message);
      }
      final Object? data = body?['data'];
      final Object? raw = data is Map<String, Object?> ? data['items'] : null;
      if (raw is! List<Object?>)
        return ServiceResult<List<T>>.failure(fallback);
      return ServiceResult<List<T>>.success(
        message: 'GIS data loaded.',
        data: raw
            .whereType<Map<String, Object?>>()
            .map(decode)
            .toList(growable: false),
      );
    } on TimeoutException {
      return ServiceResult<List<T>>.unavailable('GIS request timed out.');
    } on SocketException {
      return ServiceResult<List<T>>.unavailable(
        'Cannot reach the DMEAS server.',
      );
    } on http.ClientException {
      return ServiceResult<List<T>>.unavailable(
        'Cannot reach the DMEAS server.',
      );
    } on FormatException {
      return ServiceResult<List<T>>.failure(
        'The DMEAS server returned invalid GIS data.',
      );
    } catch (_) {
      return ServiceResult<List<T>>.unavailable('Unable to load GIS data.');
    }
  }
}
