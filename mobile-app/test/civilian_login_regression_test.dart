import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dmeas_mobile/app/routes.dart';
import 'package:dmeas_mobile/core/theme/app_theme.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/auth/models/user_role.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';
import 'package:dmeas_mobile/features/auth/screens/login_screen.dart';
import 'package:dmeas_mobile/features/auth/services/http_auth_service.dart';

/// Exact `POST /api/auth/login` response shape produced by backend
/// `AuthService#loginForClient` + `toPublicUser` (emailVerified is a boolean).
Map<String, Object?> _backendLoginBody({
  required String role,
  required bool emailVerified,
  String accountStatus = 'active',
}) {
  return <String, Object?>{
    'success': true,
    'message': 'Signed in successfully.',
    'data': <String, Object?>{
      'accessToken': 'header.payload.signature',
      'refreshToken': 'r' * 64,
      'tokenType': 'Bearer',
      'expiresIn': 900,
      'user': <String, Object?>{
        'id': 2,
        'role': role,
        'fullName': 'Regression Civilian',
        'email': 'civilian.regression@example.com',
        'phone': '0771234567',
        'accountStatus': accountStatus,
        'emailVerified': emailVerified,
        'createdAt': '2026-12-01T00:00:00.000Z',
        'updatedAt': '2026-12-01T00:00:00.000Z',
      },
    },
  };
}

HttpAuthService _serviceReturning(Map<String, Object?> body) {
  return HttpAuthService(
    baseUrl: 'http://127.0.0.1:5000',
    client: MockClient(
      (http.Request _) async => http.Response(
        jsonEncode(body),
        200,
        headers: <String, String>{'content-type': 'application/json'},
      ),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Civilian login regression', () {
    test(
      'parses backend boolean emailVerified=true as verified civilian',
      () async {
        final HttpAuthService service = _serviceReturning(
          _backendLoginBody(role: 'civilian', emailVerified: true),
        );

        final ServiceResult<AuthSession> result = await service.login(
          const LoginRequest(
            email: 'civilian.regression@example.com',
            password: 'TestPass123',
          ),
        );

        expect(result.isSuccess, isTrue);
        expect(result.data!.user.role, UserRole.civilian);
        expect(result.data!.user.emailVerified, isTrue);
        expect(result.data!.user.isActive, isTrue);
      },
    );

    test('parses backend boolean emailVerified=false as unverified', () async {
      final HttpAuthService service = _serviceReturning(
        _backendLoginBody(role: 'civilian', emailVerified: false),
      );

      final ServiceResult<AuthSession> result = await service.login(
        const LoginRequest(
          email: 'civilian.regression@example.com',
          password: 'TestPass123',
        ),
      );

      expect(result.data!.user.emailVerified, isFalse);
    });

    testWidgets(
      'verified civilian login routes to Alerts, never shows admin portal message',
      (WidgetTester tester) async {
        final AuthRepository repository = AuthRepository(
          authService: _serviceReturning(
            _backendLoginBody(role: 'civilian', emailVerified: true),
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: LoginScreen(authRepository: repository),
            routes: <String, WidgetBuilder>{
              AppRoutes.alerts: (BuildContext _) =>
                  const Scaffold(body: Text('ALERTS_ROUTE')),
              AppRoutes.officerHome: (BuildContext _) =>
                  const Scaffold(body: Text('OFFICER_ROUTE')),
            },
          ),
        );

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Email'),
          'civilian.regression@example.com',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Password'),
          'TestPass123',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
        await tester.pumpAndSettle();

        expect(
          find.text('Use the Admin Web Portal for administrator accounts.'),
          findsNothing,
        );
        expect(find.text('ALERTS_ROUTE'), findsOneWidget);
        expect(find.text('OFFICER_ROUTE'), findsNothing);
      },
    );
  });
}
