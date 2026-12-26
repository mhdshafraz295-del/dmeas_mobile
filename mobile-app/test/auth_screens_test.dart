import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dmeas_mobile/core/constants/app_constants.dart';
import 'package:dmeas_mobile/core/constants/app_strings.dart';
import 'package:dmeas_mobile/core/theme/app_theme.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_logo.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';
import 'package:dmeas_mobile/features/auth/screens/civilian_registration_screen.dart';
import 'package:dmeas_mobile/features/auth/screens/email_verification_screen.dart';
import 'package:dmeas_mobile/features/auth/screens/forgot_password_screen.dart';
import 'package:dmeas_mobile/features/auth/screens/login_screen.dart';
import 'package:dmeas_mobile/features/auth/screens/reset_password_screen.dart';
import 'package:dmeas_mobile/features/auth/screens/splash_screen.dart';
import 'package:dmeas_mobile/features/auth/services/auth_service.dart';
import 'package:dmeas_mobile/features/settings/services/theme_service.dart';

void main() {
  const AuthRepository authRepository = AuthRepository(
    authService: UnconnectedAuthService(),
  );

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('DmeasLogo selects light and dark assets automatically', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: DmeasLogo(showWordmark: true)),
      ),
    );
    final Image lightImage = tester.widget<Image>(find.byType(Image));
    expect(
      (lightImage.image as AssetImage).assetName,
      AppConstants.logoLightAsset,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: const Scaffold(body: DmeasLogo(showWordmark: true)),
      ),
    );
    await tester.pumpAndSettle();
    final Image darkImage = tester.widget<Image>(find.byType(Image));
    expect(
      (darkImage.image as AssetImage).assetName,
      AppConstants.logoDarkAsset,
    );
  });

  testWidgets('Splash screen renders brand emblem, wordmark, and status', (
    WidgetTester tester,
  ) async {
    final ThemeService themeService = ThemeService();
    await tester.pumpWidget(
      ThemeScope(
        themeService: themeService,
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const SplashScreen(
            authRepository: authRepository,
            autoNavigate: false,
          ),
        ),
      ),
    );

    expect(find.text(AppStrings.appName), findsOneWidget);
    expect(find.text(AppStrings.startingDmeas), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets(
    'Login screen validates inputs, toggles password visibility, and shows honest unavailable feedback',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const LoginScreen(authRepository: authRepository),
        ),
      );

      // No role selector exists on login
      expect(find.textContaining('Role'), findsNothing);

      // Submit empty form shows validation errors
      await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
      await tester.pump();
      expect(find.text('Email is required'), findsOneWidget);
      expect(find.text('Password is required'), findsOneWidget);

      // Toggle password visibility
      await tester.tap(find.byTooltip(AppStrings.showPassword));
      await tester.pump();
      expect(find.byTooltip(AppStrings.hidePassword), findsOneWidget);

      // Enter valid test inputs and submit -> honest backend-unavailable message
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email'),
        'test.user@example.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        'TestPass123',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.loginServiceUnavailable), findsOneWidget);
    },
  );

  testWidgets(
    'Civilian Registration validates fields and reports backend unavailable',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const CivilianRegistrationScreen(
            authRepository: authRepository,
          ),
        ),
      );

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Full Name'),
        'Test Civilian',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email'),
        'civilian@example.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Phone'),
        '0771234567',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        'StrongPass1',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm Password'),
        'Mismatch1',
      );

      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Create Account'),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Create Account'));
      await tester.pump();
      expect(find.text("Passwords don't match"), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm Password'),
        'StrongPass1',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Create Account'));
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.registerServiceUnavailable), findsOneWidget);
    },
  );

  testWidgets(
    'Email Verification screen supports pending, invalid, and expired states',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const EmailVerificationScreen(
            authRepository: authRepository,
            initialState: EmailVerificationState.pending,
          ),
        ),
      );
      expect(
        find.text(AppStrings.emailVerificationPendingTitle),
        findsOneWidget,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const EmailVerificationScreen(
            authRepository: authRepository,
            initialState: EmailVerificationState.invalid,
          ),
        ),
      );
      expect(
        find.text(AppStrings.emailVerificationInvalidTitle),
        findsOneWidget,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const EmailVerificationScreen(
            authRepository: authRepository,
            initialState: EmailVerificationState.expired,
          ),
        ),
      );
      expect(
        find.text(AppStrings.emailVerificationExpiredTitle),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Forgot Password and Reset Password screens handle validation and token states honestly',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const ForgotPasswordScreen(authRepository: authRepository),
        ),
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, AppStrings.emailLabel),
        'user@example.com',
      );
      await tester.tap(
        find.widgetWithText(FilledButton, AppStrings.requestPasswordReset),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(AppStrings.forgotPasswordServiceUnavailable),
        findsOneWidget,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const ResetPasswordScreen(
            authRepository: authRepository,
            tokenState: SecurityTokenState.expired,
          ),
        ),
      );
      expect(find.text(AppStrings.resetExpiredTitle), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const ResetPasswordScreen(
            authRepository: authRepository,
            token: 'test-token-fixture',
            tokenState: SecurityTokenState.valid,
          ),
        ),
      );
      expect(find.text(AppStrings.updatePassword), findsOneWidget);
    },
  );
}
