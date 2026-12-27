import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dmeas_mobile/core/theme/app_theme.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/alerts/models/emergency_alert.dart';
import 'package:dmeas_mobile/features/alerts/services/http_alert_service.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/auth/models/user_role.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';
import 'package:dmeas_mobile/features/auth/services/auth_service.dart';
import 'package:dmeas_mobile/features/incidents/models/incident.dart';
import 'package:dmeas_mobile/features/incidents/services/http_incident_service.dart';
import 'package:dmeas_mobile/features/officer/screens/create_alert_screen.dart';
import 'package:dmeas_mobile/features/officer/screens/officer_home_screen.dart';

class _OfficerStubAuthService extends UnconnectedAuthService {
  const _OfficerStubAuthService();

  @override
  Future<AuthSession?> getActiveSession() async => AuthSession(
    user: const UserProfile(
      id: '9',
      fullName: 'Officer Perera',
      email: 'officer@example.com',
      phoneNumber: '0770001122',
      role: UserRole.officer,
      emailVerified: true,
      isActive: true,
    ),
    accessToken: 'officer-jwt',
    expiresAt: DateTime.now().add(const Duration(minutes: 15)),
  );

  @override
  Future<ServiceResult<void>> logout() async =>
      const ServiceResult<void>.success(message: 'Signed out.');
}

class _OfficerStubAlertService implements AlertService {
  _OfficerStubAlertService(this.alerts);

  final List<EmergencyAlert> alerts;
  int? resolvedId;
  CreateAlertRequest? lastCreated;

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
  }) async {
    return ServiceResult<AlertListResponse>.success(
      message: 'ok',
      data: AlertListResponse(
        items: alerts,
        total: alerts.length,
        page: 1,
        totalPages: 1,
      ),
    );
  }

  @override
  Future<ServiceResult<EmergencyAlert>> createAlert(
    CreateAlertRequest request,
  ) async {
    lastCreated = request;
    return ServiceResult<EmergencyAlert>.success(
      message: 'Alert issued.',
      data: EmergencyAlert(
        id: 99,
        title: request.title,
        message: request.message,
        disasterType: request.disasterType,
        severity: request.severity,
        targetDistricts: request.targetDistricts,
        status: 'active',
        createdAt: DateTime.now().toUtc(),
      ),
    );
  }

  @override
  Future<ServiceResult<EmergencyAlert>> resolveAlert(int alertId) async {
    resolvedId = alertId;
    return ServiceResult<EmergencyAlert>.success(
      message: 'Alert resolved.',
      data: alerts.first,
    );
  }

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

class _OfficerStubIncidentService implements IncidentService {
  _OfficerStubIncidentService(this.incidents);

  final List<IncidentReport> incidents;
  String? lastUpdatedStatus;
  int? lastUpdatedId;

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
      items: incidents,
      total: incidents.length,
      page: 1,
      totalPages: 1,
    ),
  );

  @override
  Future<ServiceResult<IncidentReport>> getIncidentById(int incidentId) async =>
      const ServiceResult<IncidentReport>.unavailable('Not stubbed');

  @override
  Future<ServiceResult<CreateIncidentResponse>> createIncident(
    CreateIncidentRequest request,
  ) async =>
      const ServiceResult<CreateIncidentResponse>.unavailable('Not stubbed');

  @override
  Future<ServiceResult<IncidentReport>> updateIncidentStatus({
    required int incidentId,
    required String status,
    String? reviewNotes,
    bool? broadcastAlert,
  }) async {
    lastUpdatedId = incidentId;
    lastUpdatedStatus = status;
    return ServiceResult<IncidentReport>.success(
      message: 'Updated',
      data: incidents.first,
    );
  }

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
  }) async => const ServiceResult<IncidentReport>.unavailable('Not stubbed');

  @override
  Future<ServiceResult<void>> deleteIncident(int incidentId) async =>
      const ServiceResult<void>.success(message: 'Report deleted');

  @override
  String? resolvePhotoUrl(String? photoUrl) => photoUrl;
}

void main() {
  testWidgets(
    'OfficerHomeScreen shows Command header, Resolve flow, and live Civilian Reports review',
    (WidgetTester tester) async {
      final EmergencyAlert activeAlert = EmergencyAlert(
        id: 14,
        title: 'Landslide Watch',
        message: 'Monitor hillside areas in Kandy.',
        disasterType: 'landslide',
        severity: 'high',
        targetDistricts: const <String>['Kandy'],
        status: 'active',
        createdAt: DateTime.now().toUtc(),
      );
      final IncidentReport pendingReport = IncidentReport(
        id: 31,
        reporterUserId: 2,
        reporterName: 'Nimal Silva',
        disasterType: 'flood',
        severity: 'critical',
        district: 'Colombo',
        locationText: 'Wellampitiya Bridge',
        description: 'Water rising quickly across main road.',
        status: 'pending',
        createdAt: DateTime.now().toUtc(),
      );
      final _OfficerStubAlertService alertService = _OfficerStubAlertService(
        <EmergencyAlert>[activeAlert],
      );
      final _OfficerStubIncidentService incidentService =
          _OfficerStubIncidentService(<IncidentReport>[pendingReport]);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: OfficerHomeScreen(
            authRepository: const AuthRepository(
              authService: _OfficerStubAuthService(),
            ),
            alertService: alertService,
            incidentService: incidentService,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Command'), findsOneWidget);
      expect(find.text('Officer'), findsOneWidget);
      expect(find.text('Landslide Watch'), findsOneWidget);
      expect(find.text('New Alert'), findsOneWidget);

      // Tap Resolve -> confirm dialog -> calls resolveAlert(14)
      await tester.tap(find.widgetWithText(OutlinedButton, 'Resolve'));
      await tester.pumpAndSettle();
      expect(find.text('Resolve alert?'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Resolve'));
      await tester.pumpAndSettle();
      expect(alertService.resolvedId, 14);

      // Switch to Civilian Reports tab -> review pending report -> tap Verify
      await tester.tap(find.text('Civilian Reports'));
      await tester.pumpAndSettle();
      expect(find.text('Wellampitiya Bridge'), findsOneWidget);

      await tester.tap(find.text('Wellampitiya Bridge'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Verify'));
      await tester.pumpAndSettle();
      expect(incidentService.lastUpdatedId, 31);
      expect(incidentService.lastUpdatedStatus, 'verified');
    },
  );

  testWidgets('CreateAlertScreen validates required fields and submits payload', (
    WidgetTester tester,
  ) async {
    final _OfficerStubAlertService alertService = _OfficerStubAlertService(
      <EmergencyAlert>[],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: CreateAlertScreen(alertService: alertService),
      ),
    );
    await tester.pumpAndSettle();

    // Select a district using search
    await tester.tap(find.text('Select districts'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Colombo');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Colombo').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    // Enter English title and message
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Title'),
      'Kelani River Flood Warning',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Message'),
      'Water levels rising rapidly. Move to safe ground immediately.',
    );

    await tester.ensureVisible(
      find.widgetWithText(FilledButton, 'Issue Alert'),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Issue Alert'));
    await tester.pumpAndSettle();

    expect(alertService.lastCreated, isNotNull);
    expect(alertService.lastCreated!.title, 'Kelani River Flood Warning');
    expect(alertService.lastCreated!.targetDistricts, <String>['Colombo']);
  });
}
