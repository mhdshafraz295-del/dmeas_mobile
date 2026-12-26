import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/auth/models/user_role.dart';
import 'package:dmeas_mobile/features/auth/services/http_auth_service.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('HttpAuthService', () {
    test('login parses backend session payload and persists refresh token', () async {
      late http.Request capturedRequest;
      final MockClient client = MockClient((http.Request request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode(<String, Object?>{
            'success': true,
            'message': 'Signed in successfully.',
            'data': <String, Object?>{
              'accessToken': 'jwt.access.token',
              'refreshToken': 'raw-refresh-token-value',
              'tokenType': 'Bearer',
              'expiresIn': 900,
              'user': <String, Object?>{
                'id': 42,
                'role': 'civilian',
                'fullName': 'Test Civilian',
                'email': 'civilian@example.com',
                'phone': '0771234567',
                'accountStatus': 'active',
                'emailVerified': true,
              },
            },
          }),
          200,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });

      final HttpAuthService service = HttpAuthService(
        client: client,
        baseUrl: 'http://127.0.0.1:5000',
      );

      final ServiceResult<AuthSession> result = await service.login(
        const LoginRequest(
          email: '  Civilian@Example.com ',
          password: 'TestPassword1',
        ),
      );

      expect(capturedRequest.method, 'POST');
      expect(capturedRequest.url.toString(), 'http://127.0.0.1:5000/api/auth/login');
      final Map<String, Object?> sentBody =
          jsonDecode(capturedRequest.body) as Map<String, Object?>;
      expect(sentBody, <String, Object?>{
        'email': 'civilian@example.com',
        'password': 'TestPassword1',
      });

      expect(result.isSuccess, isTrue);
      expect(result.data, isNotNull);
      expect(result.data!.user.id, '42');
      expect(result.data!.user.role, UserRole.civilian);
      expect(result.data!.user.emailVerified, isTrue);
      expect(result.data!.user.isActive, isTrue);
      expect(result.data!.accessToken, 'jwt.access.token');

      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('dmeas_mobile_refresh_token'),
        'raw-refresh-token-value',
      );
    });

    test('login surfaces 429 brute-force lockout error message', () async {
      final MockClient client = MockClient((http.Request _) async {
        return http.Response(
          jsonEncode(<String, Object?>{
            'success': false,
            'error': <String, Object?>{
              'code': 'LOGIN_LOCKED',
              'message': 'Too many failed login attempts. Try again in 15 minutes.',
              'details': <String, Object?>{'retryAfterSeconds': 900},
            },
          }),
          429,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });

      final HttpAuthService service = HttpAuthService(
        client: client,
        baseUrl: 'http://127.0.0.1:5000',
      );

      final ServiceResult<AuthSession> result = await service.login(
        const LoginRequest(email: 'user@example.com', password: 'WrongPassword1'),
      );

      expect(result.isSuccess, isFalse);
      expect(result.status, ServiceResultStatus.failure);
      expect(result.message, contains('Too many failed login attempts'));
    });

    test('registerCivilian sends exact strict backend payload without role or district', () async {
      late http.Request capturedRequest;
      final MockClient client = MockClient((http.Request request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode(<String, Object?>{
            'success': true,
            'message': 'Registration received. Check your email to verify your account.',
            'data': null,
          }),
          202,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });

      final HttpAuthService service = HttpAuthService(
        client: client,
        baseUrl: 'http://127.0.0.1:5000',
      );

      final ServiceResult<void> result = await service.registerCivilian(
        const CivilianRegistrationRequest(
          fullName: 'Test Civilian',
          email: 'NewUser@Example.com',
          phoneNumber: '0771234567',
          password: 'StrongPassword1',
        ),
      );

      expect(capturedRequest.method, 'POST');
      expect(
        capturedRequest.url.toString(),
        'http://127.0.0.1:5000/api/auth/register',
      );
      final Map<String, Object?> sentBody =
          jsonDecode(capturedRequest.body) as Map<String, Object?>;
      expect(sentBody.keys.toSet(), <String>{
        'fullName',
        'email',
        'phone',
        'password',
      });
      expect(sentBody['email'], 'newuser@example.com');
      expect(result.isSuccess, isTrue);
    });

    test('network error returns unavailable status cleanly', () async {
      final MockClient client = MockClient((http.Request _) async {
        throw http.ClientException('Connection refused');
      });

      final HttpAuthService service = HttpAuthService(
        client: client,
        baseUrl: 'http://127.0.0.1:5000',
      );

      final ServiceResult<AuthSession> result = await service.login(
        const LoginRequest(email: 'user@example.com', password: 'TestPassword1'),
      );

      expect(result.isUnavailable, isTrue);
      expect(result.message, contains('Cannot reach the DMEAS server'));
    });
  });
}
