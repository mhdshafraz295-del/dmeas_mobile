import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';
import 'package:dmeas_mobile/features/auth/services/http_auth_service.dart';

class HttpAuthorityDispatchService {
  HttpAuthorityDispatchService({required this.authRepository, http.Client? client, String? baseUrl})
    : _client = client ?? http.Client(),
      _baseUrl = (baseUrl ?? HttpAuthService.defaultBaseUrl()).replaceFirst(RegExp(r'/+$'), '');

  final AuthRepository authRepository;
  final http.Client _client;
  final String _baseUrl;

  Future<ServiceResult<Map<String, Object?>>> get(String path) => _request('GET', path);
  Future<ServiceResult<Map<String, Object?>>> post(String path, [Map<String, Object?>? body]) => _request('POST', path, body);
  Future<ServiceResult<Map<String, Object?>>> patch(String path, Map<String, Object?> body) => _request('PATCH', path, body);

  Future<ServiceResult<Map<String, Object?>>> _request(String method, String path, [Map<String, Object?>? body]) async {
    final session = await authRepository.checkCurrentSession();
    if (session == null || session.accessToken.isEmpty) {
      return const ServiceResult<Map<String, Object?>>.invalidOrExpired('Your session has expired. Please sign in again.');
    }
    try {
      final uri = Uri.parse('$_baseUrl/api/module3$path');
      final headers = <String, String>{'Accept': 'application/json', 'Authorization': 'Bearer ${session.accessToken}'};
      late final http.Response response;
      if (method == 'GET') {
        response = await _client.get(uri, headers: headers).timeout(const Duration(seconds: 20));
      } else {
        headers['Content-Type'] = 'application/json';
        final payload = body == null ? null : jsonEncode(body);
        response = switch (method) {
          'PATCH' => await _client.patch(uri, headers: headers, body: payload).timeout(const Duration(seconds: 20)),
          _ => await _client.post(uri, headers: headers, body: payload).timeout(const Duration(seconds: 20)),
        };
      }
      final Object? decoded = response.body.isEmpty ? null : jsonDecode(response.body);
      final Map<String, Object?>? envelope = decoded is Map<String, Object?> ? decoded : null;
      if (response.statusCode >= 200 && response.statusCode < 300 && envelope?['success'] == true) {
        final Object? data = envelope?['data'];
        return ServiceResult<Map<String, Object?>>.success(
          message: envelope?['message'] as String? ?? 'Request completed.',
          data: data is Map<String, Object?> ? data : <String, Object?>{'items': data},
        );
      }
      final Object? error = envelope?['error'];
      final String message = error is Map<String, Object?>
          ? error['message'] as String? ?? 'Request failed (${response.statusCode}).'
          : 'Request failed (${response.statusCode}).';
      return ServiceResult<Map<String, Object?>>.failure(message);
    } on TimeoutException {
      return const ServiceResult<Map<String, Object?>>.unavailable('Connection timed out. Pull to retry.');
    } on SocketException {
      return const ServiceResult<Map<String, Object?>>.unavailable('Cannot reach the DMEAS server. Check your connection.');
    } on http.ClientException {
      return const ServiceResult<Map<String, Object?>>.unavailable('Cannot reach the DMEAS server. Check your connection.');
    } on FormatException {
      return const ServiceResult<Map<String, Object?>>.failure('Unexpected response from the server.');
    } catch (_) {
      return const ServiceResult<Map<String, Object?>>.failure('The request could not be completed.');
    }
  }
}
