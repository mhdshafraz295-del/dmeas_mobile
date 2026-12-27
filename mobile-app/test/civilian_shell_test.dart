import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dmeas_mobile/core/services/location_helper.dart';
import 'package:dmeas_mobile/core/theme/app_theme.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/alerts/models/emergency_alert.dart';
import 'package:dmeas_mobile/features/alerts/services/http_alert_service.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/auth/models/user_role.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';
import 'package:dmeas_mobile/features/auth/services/auth_service.dart';
import 'package:dmeas_mobile/features/civilian/screens/account_screen.dart';
import 'package:dmeas_mobile/features/civilian/screens/civilian_shell.dart';
import 'package:dmeas_mobile/features/civilian/screens/emergency_screen.dart';
import 'package:dmeas_mobile/features/incidents/models/incident.dart';
import 'package:dmeas_mobile/features/incidents/services/http_incident_service.dart';
import 'package:dmeas_mobile/features/settings/services/theme_service.dart';

class _CivilianStubAuth extends UnconnectedAuthService {
  const _CivilianStubAuth();

  @override
  Future<AuthSession?> getActiveSession() async => AuthSession(
    user: const UserProfile(
      id: '2',
      fullName: 'Shafraz Civilian',
      email: 'civilian@example.com',
      phoneNumber: '0771234567',
      role: UserRole.civilian,
      emailVerified: true,
      isActive: true,
    ),
    accessToken: 'civ-jwt',
    expiresAt: DateTime.now().add(const Duration(minutes: 15)),
  );
}

class _CivilianStubAlerts implements AlertService {
  @override
  Future<ServiceResult<AlertListResponse>> fetchAlerts({
    String? status,
    String? severity,
    String? district,
    double? lat,
    double? lng,
    String? search,
    int page = 1,
    int limit = 25,
  }) async => ServiceResult<AlertListResponse>.success(
    message: 'ok',
    data: AlertListResponse(
      items: <EmergencyAlert>[
        EmergencyAlert(
          id: 1,
          title: 'Flood Warning Colombo',
          message: 'Stay on high ground.',
          disasterType: 'flood',
          severity: 'critical',
          targetDistricts: const <String>['Colombo'],
          status: 'active',
          createdAt: DateTime.now().toUtc(),
        ),
      ],
      total: 1,
      page: 1,
      totalPages: 1,
    ),
  );

  @override
  Future<ServiceResult<EmergencyAlert>> createAlert(
    CreateAlertRequest request,
  ) async => const ServiceResult<EmergencyAlert>.unavailable('n/a');

  @override
  Future<ServiceResult<EmergencyAlert>> resolveAlert(int alertId) async =>
      const ServiceResult<EmergencyAlert>.unavailable('n/a');

  @override
  Future<ServiceResult<AlertSafeCheckInResult>> markAlertSafe(
    int alertId,
  ) async => const ServiceResult<AlertSafeCheckInResult>.success(
    message: 'Marked as safe.',
    data: AlertSafeCheckInResult(safeCount: 1, markedSafeByMe: true),
  );

  @override
  Future<ServiceResult<void>> deleteAlert(int alertId) async =>
      const ServiceResult<void>.success(message: 'Alert deleted');
}

class _CivilianStubIncidents implements IncidentService {
  @override
  Future<ServiceResult<IncidentListResponse>> fetchIncidents({
    String? status,
    String? district,
    double? lat,
    double? lng,
    int page = 1,
    int limit = 30,
  }) async => ServiceResult<IncidentListResponse>.success(
    message: 'ok',
    data: IncidentListResponse(
      items: <IncidentReport>[
        IncidentReport(
          id: 5,
          reporterUserId: 2,
          disasterType: 'flood',
          severity: 'high',
          district: 'Colombo',
          locationText: 'Kelani Bridge',
          description: 'Water level rising near bridge.',
          status: 'verified',
          relation: 'own',
          createdAt: DateTime.now().toUtc(),
        ),
        IncidentReport(
          id: 8,
          reporterUserId: 9,
          disasterType: 'medical',
          severity: 'critical',
          isSos: true,
          district: 'Colombo',
          locationText: 'Galle Face',
          description: 'SOS',
          latitude: 6.9271,
          longitude: 79.8612,
          status: 'pending',
          relation: 'help_1km',
          distanceKm: 0.4,
          createdAt: DateTime.now().toUtc(),
        ),
        IncidentReport(
          id: 9,
          reporterUserId: 10,
          disasterType: 'flood',
          severity: 'high',
          district: 'Colombo',
          locationText: 'Kaduwela Junction',
          description: 'Road submerged.',
          latitude: 6.9350,
          longitude: 79.9840,
          roadBlocked: true,
          suggestedRouteNote: 'Use Malabe bypass',
          status: 'verified',
          relation: 'route_5km',
          distanceKm: 2.8,
          createdAt: DateTime.now().toUtc(),
        ),
      ],
      total: 3,
      page: 1,
      totalPages: 1,
    ),
  );

  @override
  Future<ServiceResult<IncidentReport>> getIncidentById(int incidentId) async =>
      const ServiceResult<IncidentReport>.unavailable('n/a');

  @override
  Future<ServiceResult<CreateIncidentResponse>> createIncident(
    CreateIncidentRequest request,
  ) async => const ServiceResult<CreateIncidentResponse>.unavailable('n/a');

  @override
  Future<ServiceResult<IncidentReport>> updateIncidentStatus({
    required int incidentId,
    required String status,
    String? reviewNotes,
    bool? broadcastAlert,
  }) async => const ServiceResult<IncidentReport>.unavailable('n/a');

  @override
  Future<ServiceResult<void>> updateUserLocation({
    required double latitude,
    required double longitude,
  }) async => const ServiceResult<void>.success(message: 'ok');

  @override
  Future<ServiceResult<IncidentReport>> updateReporterLocation({
    required int incidentId,
    required double latitude,
    required double longitude,
  }) async => const ServiceResult<IncidentReport>.unavailable('n/a');

  @override
  Future<ServiceResult<void>> deleteIncident(int incidentId) async =>
      const ServiceResult<void>.success(message: 'Report deleted');

  @override
  String? resolvePhotoUrl(String? photoUrl) => photoUrl;
}

class _StubShellLocationHelper extends LocationHelper {
  const _StubShellLocationHelper();

  @override
  Future<ResolvedLocation?> fetchCurrentLocation({
    bool reverseGeocode = true,
  }) async => const ResolvedLocation(
    latitude: 6.9271,
    longitude: 79.8612,
    matchedDistrict: 'Colombo',
    suggestedLandmark: 'Galle Face',
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets(
    'CivilianShell switches cleanly across Alerts, Report, Emergency, and Account tabs',
    (WidgetTester tester) async {
      final ThemeService themeService = ThemeService();
      await tester.pumpWidget(
        ThemeScope(
          themeService: themeService,
          child: MaterialApp(
            theme: AppTheme.light,
            home: CivilianShell(
              authRepository: const AuthRepository(
                authService: _CivilianStubAuth(),
              ),
              alertService: _CivilianStubAlerts(),
              incidentService: _CivilianStubIncidents(),
              locationHelper: const _StubShellLocationHelper(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tab 1: Alerts -> Within 1 km, 1–5 km, and Official broadcasts
      expect(find.text('Within 1 km'), findsOneWidget);
      expect(find.text('0.4 km'), findsOneWidget);
      expect(find.text('Map'), findsOneWidget);

      await tester.tap(find.text('1–5 km'));
      await tester.pumpAndSettle();
      expect(find.text('Road Blocked'), findsOneWidget);
      expect(find.text('Use Malabe bypass'), findsOneWidget);

      await tester.tap(find.text('Official'));
      await tester.pumpAndSettle();
      expect(find.text('Flood Warning Colombo'), findsOneWidget);
      expect(find.text('Critical: 1'), findsOneWidget);

      // Tab 2: Report -> My Reports shows live status timeline
      await tester.tap(find.text('Report'));
      await tester.pumpAndSettle();
      expect(find.text('Kelani Bridge'), findsOneWidget);
      expect(find.text('Verified'), findsWidgets);

      // Tab 3: Emergency -> 3s Hold SOS hero + hotlines + shelters + checklists
      await tester.tap(find.text('Emergency'));
      await tester.pumpAndSettle();
      expect(find.text('Hold 3s for SOS'), findsOneWidget);
      expect(find.text('117'), findsOneWidget);
      expect(find.text('119'), findsOneWidget);
      expect(find.text('1990'), findsOneWidget);
      expect(find.text('110'), findsOneWidget);

      final Finder emergencyScroll = find
          .descendant(
            of: find.byType(EmergencyScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Shelters & Hospitals'),
        200,
        scrollable: emergencyScroll,
      );
      expect(find.text('Directions'), findsWidgets);

      // Tap Directions -> opens in-app OpenStreetMap route view
      await tester.tap(find.text('Directions').first);
      await tester.pumpAndSettle();
      expect(find.text('Start Live Track'), findsOneWidget);
      expect(find.byTooltip('Open in Google Maps'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Medical'),
        200,
        scrollable: emergencyScroll,
      );
      await tester.tap(find.text('Flood'));
      await tester.pumpAndSettle();
      expect(
        find.text('Move immediately to higher ground.'),
        findsOneWidget,
      );

      // Tab 4: Account -> profile header + Home District + Alert Notifications + App Info + Sign Out
      await tester.tap(find.text('Account'));
      await tester.pumpAndSettle();
      expect(find.text('Shafraz Civilian'), findsOneWidget);
      expect(find.text('civilian@example.com'), findsOneWidget);
      expect(find.text('Civilian'), findsOneWidget);
      expect(find.text('Home District'), findsOneWidget);
      final Finder accountScroll = find
          .descendant(
            of: find.byType(AccountScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Sign Out'),
        200,
        scrollable: accountScroll,
      );
      expect(find.text('Alert Notifications'), findsOneWidget);
      expect(find.text('DMEAS v1.0.0'), findsOneWidget);
      expect(find.text('Sign Out'), findsOneWidget);
    },
  );
}
