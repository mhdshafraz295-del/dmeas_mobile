import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dmeas_mobile/core/services/location_helper.dart';
import 'package:dmeas_mobile/core/theme/app_theme.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/incidents/models/incident.dart';
import 'package:dmeas_mobile/features/incidents/screens/report_hub_screen.dart';
import 'package:dmeas_mobile/features/incidents/services/http_incident_service.dart';
import 'package:dmeas_mobile/features/incidents/widgets/incident_live_map.dart';

class _StubLocationHelper extends LocationHelper {
  const _StubLocationHelper();

  @override
  Future<ResolvedLocation?> fetchCurrentLocation({
    bool reverseGeocode = true,
  }) async => const ResolvedLocation(
    latitude: 7.2906,
    longitude: 80.6337,
    matchedDistrict: 'Kandy',
    suggestedLandmark: 'Peradeniya Road',
  );
}

class _StubReportIncidentService implements IncidentService {
  _StubReportIncidentService({List<IncidentReport>? initialItems})
    : _items = initialItems ?? <IncidentReport>[];

  final List<IncidentReport> _items;
  CreateIncidentRequest? lastRequest;
  int? lastDeletedId;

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
      items: List<IncidentReport>.from(_items),
      total: _items.length,
      page: 1,
      totalPages: _items.isEmpty ? 0 : 1,
    ),
  );

  @override
  Future<ServiceResult<IncidentReport>> getIncidentById(int incidentId) async =>
      const ServiceResult<IncidentReport>.unavailable('n/a');

  @override
  Future<ServiceResult<CreateIncidentResponse>> createIncident(
    CreateIncidentRequest request,
  ) async {
    lastRequest = request;
    final IncidentReport created = IncidentReport(
      id: 77,
      reporterUserId: 2,
      disasterType: request.disasterType,
      targetService: request.disasterType == 'medical' ? 'ambulance' : 'dmc',
      severity: request.severity ?? 'critical',
      isSos: request.isSos,
      district: request.district ?? 'Kandy',
      locationText: request.locationText ?? 'Peradeniya Road',
      description: request.description ?? 'Instant SOS emergency alert.',
      latitude: request.latitude ?? 7.2906,
      longitude: request.longitude ?? 80.6337,
      liveTrackingActive: request.isSos,
      roadBlocked: request.roadBlocked,
      suggestedRouteNote: request.suggestedRouteNote,
      responderLat: 7.2950,
      responderLng: 80.6390,
      responderUpdatedAt: DateTime.now().toUtc(),
      status: 'pending',
      createdAt: DateTime.now().toUtc(),
    );
    return ServiceResult<CreateIncidentResponse>.success(
      message: 'Alert dispatched automatically.',
      data: CreateIncidentResponse(
        incident: created,
        matchedService: created.targetService,
        helpNearbyCount: 2,
        routeAlertNearbyCount: 5,
        message: 'Alert dispatched automatically.',
      ),
    );
  }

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
  Future<ServiceResult<void>> deleteIncident(int incidentId) async {
    lastDeletedId = incidentId;
    _items.removeWhere((IncidentReport r) => r.id == incidentId);
    return const ServiceResult<void>.success(message: 'Report deleted');
  }

  @override
  String? resolvePhotoUrl(String? photoUrl) => photoUrl;
}

void main() {
  test('LocationHelper matches Sri Lanka districts and nearest centroid cleanly', () {
    expect(
      LocationHelper.matchSriLankaDistrict(<String?>['Kandy District']),
      'Kandy',
    );
    expect(
      LocationHelper.matchSriLankaDistrict(<String?>['Western', 'Colombo']),
      'Colombo',
    );
    expect(LocationHelper.nearestSriLankaDistrict(6.0535, 80.2210), 'Galle');
    expect(LocationHelper.nearestSriLankaDistrict(9.6615, 80.0255), 'Jaffna');
    expect(LocationHelper.nearestSriLankaDistrict(7.2906, 80.6337), 'Kandy');
    expect(LocationHelper.safeDistrictName('Unknown'), 'Colombo');
    expect(
      LocationHelper.safeDistrictName('', latitude: 6.0535, longitude: 80.2210),
      'Galle',
    );
    expect(LocationHelper.districtCoordinates('Kandy'), (7.2906, 80.6337));
  });

  testWidgets(
    'IncidentLiveMapCard renders Approx. location fallback when GPS is pending',
    (WidgetTester tester) async {
      final IncidentReport pendingGpsReport = IncidentReport(
        id: 88,
        reporterUserId: 2,
        disasterType: 'medical',
        severity: 'critical',
        isSos: true,
        district: 'Colombo',
        locationText: 'Colombo (GPS pending)',
        description: 'SOS',
        status: 'pending',
        createdAt: DateTime.now().toUtc(),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: IncidentLiveMapCard(incident: pendingGpsReport),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Approx. location'), findsOneWidget);
      expect(find.text('Full Map'), findsOneWidget);
      expect(find.text('Google Maps'), findsOneWidget);
    },
  );

  test('LocationHelper parses OpenStreetMap Nominatim Sri Lanka suggestions', () async {
    final MockClient client = MockClient((http.Request req) async {
      expect(req.url.queryParameters['countrycodes'], 'lk');
      return http.Response(
        jsonEncode(<Object?>[
          <String, Object?>{
            'display_name': 'Peradeniya Botanical Garden, Kandy, Sri Lanka',
            'lat': '7.2699',
            'lon': '80.5966',
            'address': <String, Object?>{'state_district': 'Kandy District'},
          },
        ]),
        200,
        headers: <String, String>{'content-type': 'application/json'},
      );
    });

    final List<PlaceSuggestion> results = await const LocationHelper()
        .searchSriLankaPlaces('Peradeniya', client: client);
    expect(results.length, 1);
    expect(results.first.district, 'Kandy');
    expect(results.first.latitude, closeTo(7.2699, 0.0001));
  });

  test('fetchOsrmDrivingRoute parses GeoJSON route, distance, and duration cleanly', () async {
    final MockClient client = MockClient((http.Request req) async {
      expect(req.url.host, 'router.project-osrm.org');
      expect(req.url.queryParameters['geometries'], 'geojson');
      return http.Response(
        jsonEncode(<String, Object?>{
          'code': 'Ok',
          'routes': <Object?>[
            <String, Object?>{
              'distance': 3400.0,
              'duration': 480.0,
              'geometry': <String, Object?>{
                'type': 'LineString',
                'coordinates': <Object?>[
                  <double>[79.8612, 6.9271],
                  <double>[79.8650, 6.9310],
                  <double>[79.8700, 6.9350],
                ],
              },
            },
          ],
        }),
        200,
        headers: <String, String>{'content-type': 'application/json'},
      );
    });

    final RoadRouteResult? route = await fetchOsrmDrivingRoute(
      startLat: 6.9271,
      startLng: 79.8612,
      endLat: 6.9350,
      endLng: 79.8700,
      client: client,
    );
    expect(route, isNotNull);
    expect(route!.points.length, 3);
    expect(route.distanceKm, closeTo(3.4, 0.01));
    expect(route.durationMin, 8);
    expect(route.summaryLabel, '3.4 km · 8 min');

    // Same start & end skips request and returns null gracefully
    final RoadRouteResult? samePoint = await fetchOsrmDrivingRoute(
      startLat: 6.9271,
      startLng: 79.8612,
      endLat: 6.9271,
      endLng: 79.8612,
      client: client,
    );
    expect(samePoint, isNull);
  });

  testWidgets(
    'New Report auto-fills GPS, reveals Road Blocked route note only when ON, and shows Post-Submit Dispatch Card',
    (WidgetTester tester) async {
      final _StubReportIncidentService service = _StubReportIncidentService();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: ReportHubScreen(
            incidentService: service,
            locationHelper: const _StubLocationHelper(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to New Report tab
      await tester.tap(find.text('New Report').first);
      await tester.pumpAndSettle();

      expect(find.text('HOLD 3s FOR SOS'), findsOneWidget);
      expect(find.text('Kandy'), findsOneWidget);
      expect(find.text('Alternate Route'), findsNothing);

      // Toggle Road Blocked ON -> reveals alternate route field
      await tester.ensureVisible(find.text('Road Blocked'));
      await tester.tap(find.text('Road Blocked'));
      await tester.pumpAndSettle();
      expect(find.text('Alternate Route'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Alternate Route'),
        'Take Katugastota bypass',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Description'),
        'Medical emergency near Peradeniya Road with traffic blocked.',
      );

      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Submit Report'),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Report'));
      await tester.pumpAndSettle();

      expect(service.lastRequest, isNotNull);
      expect(service.lastRequest!.roadBlocked, isTrue);
      expect(
        service.lastRequest!.suggestedRouteNote,
        'Take Katugastota bypass',
      );
      expect(find.text('Dispatched'), findsWidgets);
      expect(find.text('2 · 1 km'), findsOneWidget);
      expect(find.text('5 · 5 km'), findsOneWidget);
      expect(find.text('Full Map'), findsWidgets);
      expect(find.text('Google Maps'), findsWidgets);

      // Tap Full Map -> opens FullScreenIncidentMapPage with road block banner & live tracking sheet
      await tester.ensureVisible(find.text('Full Map').first);
      await tester.tap(find.text('Full Map').first);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Road Blocked · Take Katugastota bypass'),
        findsOneWidget,
      );
      expect(find.text('Start Live Track'), findsOneWidget);
      expect(find.byTooltip('Recenter'), findsOneWidget);
      await tester.tap(find.text('Start Live Track'));
      await tester.pumpAndSettle();
      expect(find.text('Stop'), findsOneWidget);
      await tester.tap(find.text('Stop'));
      await tester.pumpAndSettle();
      expect(find.text('Start Live Track'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Verify responder distance readout on the embedded live map card
      expect(find.textContaining('Responder'), findsWidgets);
    },
  );

  testWidgets(
    'My Reports deletes an incident after confirmation and shows snackbar',
    (WidgetTester tester) async {
      final _StubReportIncidentService service = _StubReportIncidentService(
        initialItems: <IncidentReport>[
          IncidentReport(
            id: 42,
            reporterUserId: 2,
            disasterType: 'flood',
            severity: 'high',
            district: 'Colombo',
            locationText: 'Wellawatte Canal',
            description: 'Test flood report.',
            latitude: 6.8741,
            longitude: 79.8605,
            status: 'pending',
            createdAt: DateTime.now().toUtc(),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: ReportHubScreen(
            incidentService: service,
            locationHelper: const _StubLocationHelper(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Wellawatte Canal'), findsOneWidget);

      await tester.tap(find.byTooltip('Delete report'));
      await tester.pumpAndSettle();

      expect(find.text('Delete Report?'), findsOneWidget);
      expect(
        find.text('This will permanently remove this report.'),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(service.lastDeletedId, 42);
      expect(find.text('Report deleted'), findsOneWidget);
      expect(find.text('Wellawatte Canal'), findsNothing);
    },
  );

  testWidgets(
    'FullScreenIncidentMapPage real-GPS tracking renders human icon, route ETA, and no simulated car marker',
    (WidgetTester tester) async {
      final IncidentReport amparaIncident = IncidentReport(
        id: 91,
        reporterUserId: 2,
        disasterType: 'flood',
        severity: 'critical',
        isSos: true,
        district: 'Ampara',
        locationText: 'Oluvil Junction',
        description: 'Flooding near Oluvil.',
        latitude: 7.2906,
        longitude: 81.8582,
        status: 'dispatched',
        createdAt: DateTime.now().toUtc(),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: FullScreenIncidentMapPage(
            initialIncident: amparaIncident,
            locationHelper: const _StubLocationHelper(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Simulate'), findsNothing);
      expect(find.byIcon(Icons.person_rounded), findsOneWidget);
      expect(find.byIcon(Icons.directions_car_rounded), findsNothing);
      expect(find.textContaining('min'), findsOneWidget);
      expect(find.text('Start Live Track'), findsOneWidget);
    },
  );
}
