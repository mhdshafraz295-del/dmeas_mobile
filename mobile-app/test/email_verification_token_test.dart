import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dmeas_mobile/app/app.dart';
import 'package:dmeas_mobile/core/constants/app_strings.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';
import 'package:dmeas_mobile/features/auth/services/auth_service.dart';

class _RecordingVerifyAuthService extends UnconnectedAuthService {
  _RecordingVerifyAuthService(this.verifyResult);

  final ServiceResult<void> verifyResult;
  final List<String> verifiedTokens = <String>[];

  @override
  Future<ServiceResult<void>> verifyEmail({required String token}) async {
    verifiedTokens.add(token);
    return verifyResult;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Email verification token auto-verify', () {
    testWidgets(
      'navigating to /verify-email?token=abc123 automatically calls verifyEmail and shows success state',
      (WidgetTester tester) async {
        final _RecordingVerifyAuthService service = _RecordingVerifyAuthService(
          const ServiceResult<void>.success(
            message: 'Email verified successfully.',
          ),
        );

        await tester.pumpWidget(
          DmeasApp(
            authRepository: AuthRepository(authService: service),
            initialRoute: '/verify-email?token=abc123',
          ),
        );
        await tester.pumpAndSettle();

        expect(service.verifiedTokens, <String>['abc123']);
        expect(find.text('Email verified! You can now sign in.'), findsOneWidget);
        expect(find.widgetWithText(FilledButton, AppStrings.signIn), findsOneWidget);
        expect(find.text(AppStrings.resendVerification), findsNothing);
      },
    );

    testWidgets(
      'navigating to /verify-email?token=expired999 shows backend error and resend form on failure',
      (WidgetTester tester) async {
        final _RecordingVerifyAuthService service = _RecordingVerifyAuthService(
          const ServiceResult<void>.invalidOrExpired(
            'Verification token is invalid or has expired.',
          ),
        );

        await tester.pumpWidget(
          DmeasApp(
            authRepository: AuthRepository(authService: service),
            initialRoute: '/verify-email?token=expired999',
          ),
        );
        await tester.pumpAndSettle();

        expect(service.verifiedTokens, <String>['expired999']);
        expect(
          find.text('Verification token is invalid or has expired.'),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(FilledButton, AppStrings.resendVerification),
          findsOneWidget,
        );
      },
    );
  });
}
