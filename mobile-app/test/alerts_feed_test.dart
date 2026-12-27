import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dmeas_mobile/core/theme/app_theme.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/alerts/models/emergency_alert.dart';
import 'package:dmeas_mobile/features/alerts/screens/alerts_feed_screen.dart';
import 'package:dmeas_mobile/features/alerts/services/http_alert_service.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/auth/models/user_role.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';
import 'package:dmeas_mobile/features/auth/services/auth_service.dart';

class _StubAuthService extends UnconnectedAuthService {
  const _StubAuthService(this.session);

  final AuthSession? session;

  @override
  Future<AuthSession?> getActiveSession() async => session;

  @override
  Future<ServiceResult<void>> logout() async =>
      const ServiceResult<void>.success(message: 'Signed out.');
}

class _StubAlertService implements AlertService {
  _StubAlertService(this.result);

  final ServiceResult<AlertListResponse> result;
  int? deletedId;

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
  }) async => result;

  @override
  Future<ServiceResult<EmergencyAlert>> createAlert(
    CreateAlertRequest request,
  ) async => const ServiceResult<EmergencyAlert>.unavailable('Not stubbed');

  @override
  Future<ServiceResult<EmergencyAlert>> resolveAlert(int alertId) async =>
      const ServiceResult<EmergencyAlert>.unavailable('Not stubbed');

  @override
  Future<ServiceResult<AlertSafeCheckInResult>> markAlertSafe(
    int alertId,
  ) async => const ServiceResult<AlertSafeCheckInResult>.success(
    message: 'Marked as safe.',
    data: AlertSafeCheckInResult(safeCount: 1, markedSafeByMe: true),
  );

  @override
  Future<ServiceResult<void>> deleteAlert(int alertId) async {
    deletedId = alertId;
    return const ServiceResult<void>.success(message: 'Alert deleted');
  }
}

void main() {
  final AuthSession testSession = AuthSession(
    user: const UserProfile(
      id: '7',
      fullName: 'Test Civilian',
      email: 'civilian@example.com',
      phoneNumber: '0771234567',
      role: UserRole.civilian,
      emailVerified: true,
      isActive: true,
    ),
    accessToken: 'test-jwt-token',
    expiresAt: DateTime.now().add(const Duration(minutes: 15)),
  );

  group('EmergencyAlert & HttpAlertService', () {
    test('parses tri-lingual alert JSON and falls back to English', () {
      final EmergencyAlert alert = EmergencyAlert.fromJson(<String, Object?>{
        'id': 12,
        'title': 'Flood Warning',
        'title_si': 'ගංවතුර අනතුරු ඇඟවීම',
        'title_ta': null,
        'message': 'Move to higher ground.',
        'message_si': 'උස් ස්ථානයකට යන්න.',
        'message_ta': '',
        'disasterType': 'flood',
        'severity': 'critical',
        'targetDistricts': <String>['Colombo', 'Gampaha'],
        'status': 'active',
        'createdAt': '2026-12-26T09:00:00.000Z',
        'createdByName': 'DMC Admin',
      });

      expect(alert.id, 12);
      expect(alert.localizedTitle(AlertLanguage.en), 'Flood Warning');
      expect(alert.localizedTitle(AlertLanguage.si), 'ගංවතුර අනතුරු ඇඟවීම');
      expect(alert.localizedTitle(AlertLanguage.ta), 'Flood Warning');
      expect(alert.localizedMessage(AlertLanguage.ta), 'Move to higher ground.');
      expect(alert.isNational, isFalse);
    });

    test('HttpAlertService sends Bearer token and filter params', () async {
      late http.Request captured;
      final MockClient client = MockClient((http.Request req) async {
        captured = req;
        return http.Response(
          jsonEncode(<String, Object?>{
            'success': true,
            'message': 'Emergency alerts retrieved.',
            'data': <String, Object?>{
              'items': <Object?>[
                <String, Object?>{
                  'id': 1,
                  'title': 'Cyclone Advisory',
                  'message': 'Stay indoors.',
                  'disasterType': 'cyclone',
                  'severity': 'high',
                  'targetDistricts': <String>['ALL'],
                  'status': 'active',
                  'createdAt': '2026-12-26T09:00:00.000Z',
                },
              ],
              'pagination': <String, Object?>{
                'page': 1,
                'limit': 25,
                'total': 1,
                'totalPages': 1,
              },
            },
          }),
          200,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });

      final HttpAlertService service = HttpAlertService(
        authRepository: AuthRepository(authService: _StubAuthService(testSession)),
        client: client,
        baseUrl: 'http://127.0.0.1:5000',
      );

      final ServiceResult<AlertListResponse> res = await service.fetchAlerts(
        status: 'active',
        severity: 'high',
        district: 'Colombo',
      );

      expect(captured.headers['Authorization'], 'Bearer test-jwt-token');
      expect(captured.url.queryParameters['status'], 'active');
      expect(captured.url.queryParameters['severity'], 'high');
      expect(captured.url.queryParameters['district'], 'Colombo');
      expect(res.isSuccess, isTrue);
      expect(res.data!.items.length, 1);
      expect(res.data!.items.first.isNational, isTrue);
    });
  });

  group('AlertsFeedScreen', () {
    testWidgets('renders tri-lingual alert card, switches language, and opens detail sheet', (
      WidgetTester tester,
    ) async {
      final EmergencyAlert sample = EmergencyAlert(
        id: 5,
        title: 'Heavy Rainfall Alert',
        titleSi: 'තද වැසි අනතුරු ඇඟවීම',
        titleTa: 'கனமழை எச்சரிக்கை',
        message: 'Avoid low-lying roads.',
        messageSi: 'පහත් බිම් මාර්ග වලින් වළකින්න.',
        messageTa: 'தாழ்வான சாலைகளைத் தவிர்க்கவும்.',
        disasterType: 'flood',
        severity: 'critical',
        targetDistricts: const <String>['Colombo'],
        status: 'active',
        createdAt: DateTime.now().toUtc(),
        createdByName: 'DMC Control',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: AlertsFeedScreen(
            authRepository: AuthRepository(
              authService: _StubAuthService(testSession),
            ),
            alertService: _StubAlertService(
              ServiceResult<AlertListResponse>.success(
                message: 'ok',
                data: AlertListResponse(
                  items: <EmergencyAlert>[sample],
                  total: 1,
                  page: 1,
                  totalPages: 1,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Heavy Rainfall Alert'), findsOneWidget);

      await tester.tap(find.text('සිං'));
      await tester.pumpAndSettle();
      expect(find.text('තද වැසි අනතුරු ඇඟවීම'), findsOneWidget);

      await tester.tap(find.text('தமிழ்'));
      await tester.pumpAndSettle();
      expect(find.text('கனமழை எச்சரிக்கை'), findsOneWidget);

      // Open detail sheet
      await tester.tap(find.text('கனமழை எச்சரிக்கை'));
      await tester.pumpAndSettle();
      expect(find.text('Target Districts'), findsOneWidget);
      expect(find.text('DMC Control'), findsOneWidget);
    });

    testWidgets('renders honest empty state when no active alerts exist', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: AlertsFeedScreen(
            authRepository: AuthRepository(
              authService: _StubAuthService(testSession),
            ),
            alertService: _StubAlertService(
              const ServiceResult<AlertListResponse>.success(
                message: 'ok',
                data: AlertListResponse(
                  items: <EmergencyAlert>[],
                  total: 0,
                  page: 1,
                  totalPages: 0,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No active alerts'), findsOneWidget);
    });

    testWidgets(
      'hides delete icon for civilians and allows admins to delete an official alert',
      (WidgetTester tester) async {
        final EmergencyAlert sample = EmergencyAlert(
          id: 55,
          title: 'Test Official Alert',
          message: 'Alert body text.',
          disasterType: 'flood',
          severity: 'high',
          targetDistricts: const <String>['Colombo'],
          status: 'active',
          createdAt: DateTime.now().toUtc(),
        );

        // 1. Civilian viewer -> no delete button
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: AlertsFeedScreen(
              authRepository: AuthRepository(
                authService: _StubAuthService(testSession),
              ),
              alertService: _StubAlertService(
                ServiceResult<AlertListResponse>.success(
                  message: 'ok',
                  data: AlertListResponse(
                    items: <EmergencyAlert>[sample],
                    total: 1,
                    page: 1,
                    totalPages: 1,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byTooltip('Delete alert'), findsNothing);

        // 2. Admin viewer -> shows delete button, confirms, deletes, shows snackbar
        final AuthSession adminSession = AuthSession(
          user: const UserProfile(
            id: '1',
            fullName: 'DMC Admin',
            email: 'admin@example.com',
            phoneNumber: '0770000000',
            role: UserRole.administrator,
            emailVerified: true,
            isActive: true,
          ),
          accessToken: 'admin-jwt',
          expiresAt: DateTime.now().add(const Duration(minutes: 15)),
        );
        final _StubAlertService adminAlertService = _StubAlertService(
          ServiceResult<AlertListResponse>.success(
            message: 'ok',
            data: AlertListResponse(
              items: <EmergencyAlert>[sample],
              total: 1,
              page: 1,
              totalPages: 1,
            ),
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: AlertsFeedScreen(
              key: const ValueKey<String>('admin_alerts'),
              authRepository: AuthRepository(
                authService: _StubAuthService(adminSession),
              ),
              alertService: adminAlertService,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byTooltip('Delete alert'), findsOneWidget);
        await tester.tap(find.byTooltip('Delete alert'));
        await tester.pumpAndSettle();

        expect(find.text('Delete alert?'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();

        expect(adminAlertService.deletedId, 55);
        expect(find.text('Alert deleted'), findsOneWidget);
        expect(find.text('Test Official Alert'), findsNothing);
      },
    );
  });
}
