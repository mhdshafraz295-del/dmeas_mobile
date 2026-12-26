import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dmeas_mobile/app/app.dart';
import 'package:dmeas_mobile/app/routes.dart';
import 'package:dmeas_mobile/core/constants/app_strings.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets(
    'App initializes on Splash and navigates to Welcome when unauthenticated',
    (WidgetTester tester) async {
      await tester.pumpWidget(const DmeasApp());
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text(AppStrings.welcomeHeadline), findsOneWidget);
      expect(find.text(AppStrings.welcomeSubtitle), findsOneWidget);
      expect(find.text(AppStrings.signIn), findsOneWidget);
      expect(find.text(AppStrings.createCivilianAccount), findsOneWidget);
      expect(find.text(AppStrings.applyAsEmergencyOfficer), findsOneWidget);
    },
  );

  testWidgets(
    'Welcome screen navigates to Sign In, Registration, Officer Application, and Appearance',
    (WidgetTester tester) async {
      await tester.pumpWidget(const DmeasApp(initialRoute: AppRoutes.welcome));
      await tester.pump(const Duration(milliseconds: 300));

      // Navigate to Sign In
      await tester.ensureVisible(find.text(AppStrings.signIn));
      await tester.tap(find.text(AppStrings.signIn));
      await tester.pumpAndSettle();
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Sign in to DMEAS'), findsOneWidget);

      // Return to Welcome and navigate to Civilian Registration
      await tester.pageBack();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.ensureVisible(find.text(AppStrings.createCivilianAccount));
      await tester.tap(find.text(AppStrings.createCivilianAccount));
      await tester.pumpAndSettle();
      expect(find.text('Create account'), findsOneWidget);
      expect(find.text('Verify your email after signing up.'), findsOneWidget);

      // Return to Welcome and navigate to Officer Application
      await tester.pageBack();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.ensureVisible(find.text(AppStrings.applyAsEmergencyOfficer));
      await tester.tap(find.text(AppStrings.applyAsEmergencyOfficer));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.officerApplicationTitle), findsOneWidget);

      // Return to Welcome and open Appearance Settings
      await tester.pageBack();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.ensureVisible(find.byTooltip(AppStrings.appearance));
      await tester.tap(find.byTooltip(AppStrings.appearance));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.appearanceTitle), findsOneWidget);
    },
  );

  testWidgets('Protected dashboard routes block unauthenticated access', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const DmeasApp(initialRoute: AppRoutes.civilianDashboard),
    );
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.civilianGuardMessage), findsOneWidget);

    await tester.pumpWidget(
      const DmeasApp(
        key: ValueKey<String>('officer_guard'),
        initialRoute: AppRoutes.officerDashboard,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.officerGuardMessage), findsOneWidget);
  });
}
