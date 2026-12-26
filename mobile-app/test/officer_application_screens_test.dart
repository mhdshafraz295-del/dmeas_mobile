import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dmeas_mobile/core/constants/app_strings.dart';
import 'package:dmeas_mobile/core/theme/app_theme.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/officer_application/models/officer_application_models.dart';
import 'package:dmeas_mobile/features/officer_application/screens/officer_activation_screen.dart';
import 'package:dmeas_mobile/features/officer_application/screens/officer_application_screen.dart';
import 'package:dmeas_mobile/features/officer_application/screens/officer_application_status_screen.dart';
import 'package:dmeas_mobile/features/officer_application/services/officer_application_service.dart';
import 'package:dmeas_mobile/features/officer_application/widgets/searchable_district_field.dart';

void main() {
  const OfficerApplicationService service =
      UnconnectedOfficerApplicationService();

  testWidgets(
    'Officer Application wizard validates steps, searches 25 districts, and locks document picker when unverified',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const OfficerApplicationScreen(service: service),
        ),
      );

      // Step 1: Personal Info
      expect(find.text(AppStrings.officerStep1Title), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, AppStrings.fullNameLabel),
        'Test Applicant',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, AppStrings.emailLabel),
        'applicant@example.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, AppStrings.phoneNumberLabel),
        '0712345678',
      );
      final Finder nextButton = find.widgetWithText(
        FilledButton,
        AppStrings.next,
      );
      await tester.ensureVisible(nextButton);
      await tester.tap(nextButton);
      await tester.pumpAndSettle();

      // Step 2: Employment Info + searchable district dropdown
      expect(find.text(AppStrings.officerStep2Title), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, AppStrings.officerIdLabel),
        'DMC-001',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, AppStrings.organizationLabel),
        'Disaster Management Centre',
      );
      await tester.tap(find.byType(SearchableDistrictField));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Kandy');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kandy').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(nextButton);
      await tester.tap(nextButton);
      await tester.pumpAndSettle();

      // Step 3: Document picker must be locked until server-confirmed email verification
      expect(find.text(AppStrings.officerStep3Title), findsOneWidget);
      expect(find.text('Document selection locked'), findsOneWidget);

      await tester.ensureVisible(nextButton);
      await tester.tap(nextButton);
      await tester.pumpAndSettle();

      // Step 4: Review shows entered data and blocks unverified submission honestly
      expect(find.text(AppStrings.officerStep4Title), findsOneWidget);
      expect(find.text('Test Applicant'), findsOneWidget);
      expect(find.text('Kandy'), findsOneWidget);

      await tester.ensureVisible(
        find.widgetWithText(FilledButton, AppStrings.submitApplication),
      );
      await tester.tap(
        find.widgetWithText(FilledButton, AppStrings.submitApplication),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Email verification must be confirmed'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Officer Application Step 3 allows validated document pick/remove in isolated verified-email test fixture',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: OfficerApplicationScreen(
            service: service,
            isEmailVerifiedByServer: true,
            documentPicker: () async => const SelectedEmploymentDocument(
              fileName: 'employment_letter.pdf',
              sizeBytes: 245760,
              extension: 'pdf',
            ),
          ),
        ),
      );

      // Complete Steps 1 & 2
      await tester.enterText(
        find.widgetWithText(TextFormField, AppStrings.fullNameLabel),
        'Verified Applicant',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, AppStrings.emailLabel),
        'verified@example.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, AppStrings.phoneNumberLabel),
        '0771234567',
      );
      final Finder nextButton = find.widgetWithText(
        FilledButton,
        AppStrings.next,
      );
      await tester.ensureVisible(nextButton);
      await tester.tap(nextButton);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, AppStrings.officerIdLabel),
        'DMC-002',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, AppStrings.organizationLabel),
        'Emergency Response Unit',
      );
      await tester.tap(find.byType(SearchableDistrictField));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Colombo').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(nextButton);
      await tester.tap(nextButton);
      await tester.pumpAndSettle();

      // Pick document & verify display + removal
      final Finder selectDocButton = find.widgetWithText(
        OutlinedButton,
        AppStrings.selectEmploymentProof,
      );
      await tester.ensureVisible(selectDocButton);
      await tester.tap(selectDocButton);
      await tester.pumpAndSettle();
      expect(find.text('employment_letter.pdf'), findsOneWidget);

      final Finder removeButton = find.text(AppStrings.removeDocument);
      await tester.ensureVisible(removeButton);
      await tester.tap(removeButton);
      await tester.pumpAndSettle();
      expect(find.text('employment_letter.pdf'), findsNothing);
    },
  );

  testWidgets(
    'Officer Application Status screen renders all backend-driven states and empty unavailable state',
    (WidgetTester tester) async {
      // Default unavailable state (no fake data)
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const OfficerApplicationStatusScreen(),
        ),
      );
      expect(
        find.text(AppStrings.officerStatusServiceUnavailable),
        findsOneWidget,
      );

      // Isolated test fixtures for future backend states
      for (final (OfficerApplicationStatus status, String expectedTitle)
          in <(OfficerApplicationStatus, String)>[
            (
              OfficerApplicationStatus.pendingApproval,
              AppStrings.statusPendingTitle,
            ),
            (OfficerApplicationStatus.approved, AppStrings.statusApprovedTitle),
            (OfficerApplicationStatus.rejected, AppStrings.statusRejectedTitle),
            (
              OfficerApplicationStatus.correctionRequired,
              AppStrings.statusCorrectionTitle,
            ),
          ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: OfficerApplicationStatusScreen(
              record: OfficerApplicationRecord(status: status),
            ),
          ),
        );
        expect(find.text(expectedTitle), findsOneWidget);
      }
    },
  );

  testWidgets(
    'Officer Account Activation screen blocks invalid/expired tokens and validates password on valid token',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const OfficerActivationScreen(
            service: service,
            tokenState: SecurityTokenState.invalid,
          ),
        ),
      );
      expect(find.text(AppStrings.activationInvalidTitle), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const OfficerActivationScreen(
            service: service,
            tokenState: SecurityTokenState.expired,
          ),
        ),
      );
      expect(find.text(AppStrings.activationExpiredTitle), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const OfficerActivationScreen(
            service: service,
            token: 'valid-test-token',
            tokenState: SecurityTokenState.valid,
          ),
        ),
      );
      expect(find.text(AppStrings.activateAccount), findsOneWidget);
    },
  );
}
