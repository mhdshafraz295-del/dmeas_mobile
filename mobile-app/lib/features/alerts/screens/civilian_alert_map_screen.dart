import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:dmeas_mobile/core/services/location_helper.dart';
import 'package:dmeas_mobile/core/theme/app_colors.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/alerts/models/emergency_alert.dart';
import 'package:dmeas_mobile/features/alerts/services/http_alert_service.dart';
import 'package:dmeas_mobile/features/incidents/widgets/incident_live_map.dart';

const String _osmTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const String _osmUserAgentPackage = 'com.example.dmeas_mobile';

/// Geographic inland center of Sri Lanka (near Dambulla/Matale).
/// Biasing evacuation candidates toward this point ensures coastal incidents
/// (e.g., Oluvil/Ampara on the east coast, Colombo on the west, Galle on the
/// south) always project inland onto real roads rather than into the ocean.
const LatLng _sriLankaInlandCenter = LatLng(7.8731, 80.7718);

/// Civilian in-app OpenStreetMap screen for:
/// - **600m Nearby Help Alert** (`alert.isNearbyHelp`): shows the help location
///   pin, 600 m circle, and route/distance from the civilian.
/// - **District Verified Alert** (`!alert.isNearbyHelp`): shows the red danger
///   zone circle and computes a green inland Safe Route snapped to a real road
///   outside the danger zone, with live Start/Stop Navigation, Google Maps, and
///   one-tap Emergency Call.
class CivilianAlertMapScreen extends StatefulWidget {
  const CivilianAlertMapScreen({
    super.key,
    required this.alert,
    this.alertService,
    this.onAlertUpdated,
  });

  final EmergencyAlert alert;
  final AlertService? alertService;
  final ValueChanged<EmergencyAlert>? onAlertUpdated;

  @override
  State<CivilianAlertMapScreen> createState() => _CivilianAlertMapScreenState();
}

class _CivilianAlertMapScreenState extends State<CivilianAlertMapScreen> {
  final MapController _mapController = MapController();
  late EmergencyAlert _alert;
  bool _isMarkingSafe = false;

  LatLng? _civilianPos;
  LatLng? _safeDestination;
  List<LatLng> _routePoints = const <LatLng>[];
  double? _distanceKm;
  int? _durationMin;
  bool _isFallbackStraightLine = false;
  bool _isLoadingGps = true;
  bool _isLoadingRoute = false;
  bool _isNavigating = false;
  bool _hasAutoFitted = false;
  String? _statusNotice;

  StreamSubscription<Position>? _positionSub;
  LatLng? _lastRoutedOrigin;

  LatLng get _alertPoint =>
      LatLng(widget.alert.latitude!, widget.alert.longitude!);

  bool get _isNearbyHelp => widget.alert.isNearbyHelp;

  double get _radiusKm => widget.alert.radiusKm ?? (_isNearbyHelp ? 0.6 : 1.0);

  LatLng get _activeDestination =>
      _isNearbyHelp ? _alertPoint : (_safeDestination ?? _alertPoint);

  @override
  void initState() {
    super.initState();
    _alert = widget.alert;
    _initLocation();
  }

  Future<void> _handleMarkSafe() async {
    final AlertService? svc = widget.alertService;
    if (svc == null || _alert.markedSafeByMe || _isMarkingSafe) return;
    setState(() => _isMarkingSafe = true);

    final ServiceResult<AlertSafeCheckInResult> res = await svc.markAlertSafe(
      _alert.id,
    );
    if (!mounted) return;
    setState(() => _isMarkingSafe = false);

    if (res.isSuccess && res.data != null) {
      final EmergencyAlert updated = _alert.copyWith(
        safeCount: res.data!.safeCount,
        markedSafeByMe: res.data!.markedSafeByMe,
      );
      setState(() => _alert = updated);
      widget.onAlertUpdated?.call(updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You have been marked safe.')),
      );
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(res.message)));
    }
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _initLocation() async {
    setState(() {
      _isLoadingGps = true;
      _statusNotice = null;
    });

    try {
      final bool enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        if (!mounted) return;
        setState(() {
          _isLoadingGps = false;
          _statusNotice = 'Location services off — showing alert location.';
        });
        return;
      }

      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (!mounted) return;
        setState(() {
          _isLoadingGps = false;
          _statusNotice = 'Location permission denied — showing alert location.';
        });
        return;
      }

      try {
        final Position current = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
          ),
        ).timeout(const Duration(seconds: 8));
        if (!mounted) return;
        await _onCivilianLocation(
          LatLng(current.latitude, current.longitude),
          forceRouteRefresh: true,
        );
      } catch (_) {
        if (mounted) {
          setState(() {
            _isLoadingGps = false;
            _statusNotice = 'Waiting for GPS fix...';
          });
        }
      }

      _startPositionStream();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingGps = false;
        _statusNotice = 'Location unavailable — showing alert pin.';
      });
    }
  }

  void _startPositionStream() {
    _positionSub?.cancel();
    _positionSub =
        Geolocator.getPositionStream(
          locationSettings: LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: _isNavigating ? 5 : 15,
          ),
        ).listen(
          (Position pos) {
            _onCivilianLocation(LatLng(pos.latitude, pos.longitude));
          },
          onError: (_) {
            if (!mounted || _civilianPos != null) return;
            setState(() {
              _isLoadingGps = false;
              _statusNotice = 'Live GPS unavailable — showing alert pin.';
            });
          },
        );
  }

  Future<void> _onCivilianLocation(
    LatLng pos, {
    bool forceRouteRefresh = false,
  }) async {
    if (!mounted) return;
    setState(() {
      _civilianPos = pos;
      _isLoadingGps = false;
      _statusNotice = null;
    });

    final bool movedEnough =
        _lastRoutedOrigin == null ||
        LocationHelper.haversineDistanceKm(
              _lastRoutedOrigin!.latitude,
              _lastRoutedOrigin!.longitude,
              pos.latitude,
              pos.longitude,
            ) >=
            (_isNavigating ? 0.015 : 0.025);

    if (forceRouteRefresh || movedEnough) {
      await _computeRoute(pos);
    }

    if (!mounted) return;
    if (_isNavigating) {
      final double currentZoom = _mapController.camera.zoom;
      _mapController.move(pos, currentZoom < 16.5 ? 16.8 : currentZoom);
    } else if (!_hasAutoFitted) {
      _hasAutoFitted = true;
      _fitCamera();
    }
  }

  Future<void> _toggleNavigation() async {
    if (_isNavigating) {
      setState(() => _isNavigating = false);
      _startPositionStream();
      _fitCamera();
      return;
    }

    setState(() => _isNavigating = true);
    if (_civilianPos != null) {
      _mapController.move(_civilianPos!, 16.8);
      _startPositionStream();
      await _computeRoute(_civilianPos!);
    } else {
      await _initLocation();
      if (mounted && _isNavigating && _civilianPos != null) {
        _mapController.move(_civilianPos!, 16.8);
      }
    }
  }

  Future<void> _openExternalGoogleMaps() async {
    final LatLng dest = _activeDestination;
    final Uri uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1'
      '&destination=${dest.latitude},${dest.longitude}'
      '&travelmode=driving',
    );
    try {
      final bool launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open Google Maps.')),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open Google Maps.')),
      );
    }
  }

  Future<void> _callEmergencyHotline() async {
    final Uri uri = Uri(scheme: 'tel', path: '119');
    try {
      final bool launched = await launchUrl(uri);
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Dial 119 for Police Emergency.')),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Dial 119 for Police Emergency.')),
      );
    }
  }

  /// Generates candidate inland safe points clearly outside the danger radius,
  /// biased toward Sri Lanka's inland center so coastal incidents never pick a
  /// point in the ocean.
  List<LatLng> _buildInlandSafeCandidates(LatLng userPos) {
    final double distUserToCenterKm = LocationHelper.haversineDistanceKm(
      _alertPoint.latitude,
      _alertPoint.longitude,
      userPos.latitude,
      userPos.longitude,
    );
    final double targetDistKm =
        math.max(_radiusKm + 1.0, distUserToCenterKm + 0.5);

    // Unit vector pointing inland toward Sri Lanka's geographic center.
    final double inlandLat = _sriLankaInlandCenter.latitude - _alertPoint.latitude;
    final double inlandLng = _sriLankaInlandCenter.longitude - _alertPoint.longitude;
    final double inlandAngle = math.atan2(inlandLat, inlandLng);

    // Candidate angles: direct inland, inland ±40°, and inland ±75°
    // (covers W, NW, SW on east coast; E, NE, SE on west coast, etc.).
    final List<double> angles = <double>[
      inlandAngle,
      inlandAngle + 0.70,
      inlandAngle - 0.70,
      inlandAngle + 1.30,
      inlandAngle - 1.30,
    ];

    final double cosLat = math
        .cos(_alertPoint.latitude * math.pi / 180.0)
        .abs()
        .clamp(0.2, 1.0);

    return angles.map((double angle) {
      final double dLat = (targetDistKm / 111.32) * math.sin(angle);
      final double dLng = (targetDistKm / (111.32 * cosLat)) * math.cos(angle);
      return LatLng(_alertPoint.latitude + dLat, _alertPoint.longitude + dLng);
    }).toList();
  }

  /// Computes how close a polyline comes to the danger epicenter. Higher is
  /// safer (avoids cutting through the center of the red danger zone).
  double _minClearanceFromDangerKm(List<LatLng> polyline) {
    if (polyline.length <= 2) {
      return LocationHelper.haversineDistanceKm(
        _alertPoint.latitude,
        _alertPoint.longitude,
        polyline.last.latitude,
        polyline.last.longitude,
      );
    }
    // Skip the first 2 points (user may already start inside the zone).
    double minDist = double.infinity;
    for (int i = 2; i < polyline.length; i++) {
      final double d = LocationHelper.haversineDistanceKm(
        _alertPoint.latitude,
        _alertPoint.longitude,
        polyline[i].latitude,
        polyline[i].longitude,
      );
      if (d < minDist) minDist = d;
    }
    return minDist.isFinite ? minDist : 0.0;
  }

  Future<void> _computeRoute(LatLng origin) async {
    _lastRoutedOrigin = origin;
    setState(() => _isLoadingRoute = true);

    if (_isNearbyHelp) {
      final RoadRouteResult? osrm = await fetchOsrmDrivingRoute(
        startLat: origin.latitude,
        startLng: origin.longitude,
        endLat: _alertPoint.latitude,
        endLng: _alertPoint.longitude,
      );
      if (!mounted) return;
      if (osrm != null && osrm.points.length >= 2) {
        setState(() {
          _safeDestination = null;
          _routePoints = osrm.points;
          _distanceKm = osrm.distanceKm;
          _durationMin = osrm.durationMin;
          _isFallbackStraightLine = false;
          _isLoadingRoute = false;
        });
        return;
      }
      final double straightKm = LocationHelper.haversineDistanceKm(
        origin.latitude,
        origin.longitude,
        _alertPoint.latitude,
        _alertPoint.longitude,
      );
      setState(() {
        _safeDestination = null;
        _routePoints = <LatLng>[origin, _alertPoint];
        _distanceKm = straightKm;
        _durationMin = straightKm < 0.05
            ? 1
            : (straightKm / 35.0 * 60.0).round().clamp(1, 9999);
        _isFallbackStraightLine = true;
        _isLoadingRoute = false;
      });
      return;
    }

    // District Verified Safe Route: probe inland candidates in parallel via
    // OSRM so the destination always snaps to a real inland road outside the
    // red danger zone circle and avoids crossing the epicenter.
    final List<LatLng> candidates = _buildInlandSafeCandidates(origin);
    final List<RoadRouteResult?> results = await Future.wait<RoadRouteResult?>(
      candidates.map(
        (LatLng target) => fetchOsrmDrivingRoute(
          startLat: origin.latitude,
          startLng: origin.longitude,
          endLat: target.latitude,
          endLng: target.longitude,
        ),
      ),
    );

    if (!mounted) return;

    RoadRouteResult? bestRoute;
    double bestScore = double.negativeInfinity;

    for (final RoadRouteResult? route in results) {
      if (route == null || route.points.length < 2) continue;
      final LatLng snappedEnd = route.points.last;
      final double endDistFromDanger = LocationHelper.haversineDistanceKm(
        _alertPoint.latitude,
        _alertPoint.longitude,
        snappedEnd.latitude,
        snappedEnd.longitude,
      );
      // Require snapped road endpoint to be outside the danger radius.
      if (endDistFromDanger < _radiusKm + 0.1) continue;

      final double clearance = _minClearanceFromDangerKm(route.points);
      // Prefer routes that stay furthest from the epicenter while keeping
      // travel distance reasonable.
      final double score = (clearance * 3.0) - (route.distanceKm * 0.45);
      if (score > bestScore) {
        bestScore = score;
        bestRoute = route;
      }
    }

    // Fallback to any valid OSRM inland route if strict radius filter missed.
    bestRoute ??= results.firstWhere(
      (RoadRouteResult? r) => r != null && r.points.length >= 2,
      orElse: () => null,
    );

    if (bestRoute != null) {
      // Snap green shield marker directly onto the real road endpoint of the
      // OSRM route line so it never floats in water or off-road.
      setState(() {
        _safeDestination = bestRoute!.points.last;
        _routePoints = bestRoute.points;
        _distanceKm = bestRoute.distanceKm;
        _durationMin = bestRoute.durationMin;
        _isFallbackStraightLine = false;
        _isLoadingRoute = false;
      });
      return;
    }

    // Offline straight-line fallback toward the primary inland point.
    final LatLng fallbackInland = candidates.first;
    final double straightKm = LocationHelper.haversineDistanceKm(
      origin.latitude,
      origin.longitude,
      fallbackInland.latitude,
      fallbackInland.longitude,
    );
    setState(() {
      _safeDestination = fallbackInland;
      _routePoints = <LatLng>[origin, fallbackInland];
      _distanceKm = straightKm;
      _durationMin = straightKm < 0.05
          ? 1
          : (straightKm / 35.0 * 60.0).round().clamp(1, 9999);
      _isFallbackStraightLine = true;
      _isLoadingRoute = false;
    });
  }

  void _fitCamera() {
    final List<LatLng> points = <LatLng>[
      _alertPoint,
      ?_civilianPos,
      ?_safeDestination,
      ..._routePoints,
    ];
    if (points.length <= 1) {
      _mapController.move(_alertPoint, 14.2);
      return;
    }
    final LatLngBounds bounds = LatLngBounds.fromPoints(points);
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: bounds,
        padding: const EdgeInsets.fromLTRB(48, 88, 48, 260),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;
    final Color routeColor = _isNearbyHelp
        ? const Color(0xFF2563EB)
        : const Color(0xFF059669);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isNearbyHelp ? 'Nearby Help Location' : 'Safe Route'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Fit map',
            onPressed: _fitCamera,
            icon: const Icon(Icons.center_focus_strong_rounded),
          ),
          IconButton(
            tooltip: 'Refresh GPS & route',
            onPressed: _civilianPos != null
                ? () => _computeRoute(_civilianPos!)
                : _initLocation,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Stack(
        children: <Widget>[
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _alertPoint,
              initialZoom: _isNearbyHelp ? 15.0 : 13.5,
              minZoom: 6.0,
              maxZoom: 18.5,
            ),
            children: <Widget>[
              TileLayer(
                urlTemplate: _osmTileUrl,
                userAgentPackageName: _osmUserAgentPackage,
              ),
              CircleLayer(
                circles: <CircleMarker>[
                  CircleMarker(
                    point: _alertPoint,
                    radius: _radiusKm * 1000.0,
                    useRadiusInMeter: true,
                    color: const Color(0xFFDC2626).withValues(alpha: 0.16),
                    borderColor: const Color(0xFFDC2626).withValues(alpha: 0.65),
                    borderStrokeWidth: 1.8,
                  ),
                ],
              ),
              if (_routePoints.length >= 2)
                PolylineLayer(
                  polylines: <Polyline>[
                    Polyline(
                      points: _routePoints,
                      strokeWidth: 4.5,
                      color: routeColor,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: <Marker>[
                  if (_civilianPos != null)
                    Marker(
                      point: _civilianPos!,
                      width: 44,
                      height: 44,
                      child: const _CirclePin(
                        color: Color(0xFF2563EB),
                        icon: Icons.person_rounded,
                      ),
                    ),
                  if (_safeDestination != null)
                    Marker(
                      point: _safeDestination!,
                      width: 44,
                      height: 44,
                      child: const _CirclePin(
                        color: Color(0xFF059669),
                        icon: Icons.shield_rounded,
                      ),
                    ),
                  Marker(
                    point: _alertPoint,
                    width: 48,
                    height: 48,
                    child: _CirclePin(
                      color: const Color(0xFFDC2626),
                      icon: _isNearbyHelp
                          ? Icons.sos_rounded
                          : Icons.warning_amber_rounded,
                    ),
                  ),
                ],
              ),
            ],
          ),

          // Compact top-left legend pill + Live badge when navigating
          Positioned(
            top: AppSpacing.sm,
            left: AppSpacing.md,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: colorScheme.surface.withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: borderColor),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const _LegendDot(color: Color(0xFFDC2626), label: 'Danger'),
                  const SizedBox(width: 8),
                  const _LegendDot(color: Color(0xFF2563EB), label: 'You'),
                  if (!_isNearbyHelp) ...<Widget>[
                    const SizedBox(width: 8),
                    const _LegendDot(color: Color(0xFF059669), label: 'Safe'),
                  ],
                  if (_isNavigating) ...<Widget>[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF059669).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.circle,
                            size: 7,
                            color: Color(0xFF059669),
                          ),
                          SizedBox(width: 4),
                          Text(
                            'Live',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF059669),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_isLoadingRoute || _isLoadingGps) ...<Widget>[
                    const SizedBox(width: 8),
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // Bottom navigation & emergency info card
          Positioned(
            left: AppSpacing.md,
            right: AppSpacing.md,
            bottom: AppSpacing.md,
            child: SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: borderColor),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            widget.alert.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDC2626).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _isNearbyHelp
                                ? '600m radius'
                                : '${_radiusKm.toStringAsFixed(_radiusKm == _radiusKm.roundToDouble() ? 0 : 1)} km danger',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: const Color(0xFFDC2626),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (_distanceKm != null && _durationMin != null)
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _MetricTile(
                              icon: Icons.route_rounded,
                              iconColor: routeColor,
                              label: _isFallbackStraightLine
                                  ? 'Direct Distance'
                                  : (_isNearbyHelp
                                      ? 'Distance to Help'
                                      : 'Safe Route Distance'),
                              value: _formatDistance(_distanceKm!),
                              borderColor: borderColor,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Expanded(
                            child: _MetricTile(
                              icon: Icons.schedule_rounded,
                              iconColor: routeColor,
                              label: 'Estimated Time',
                              value: _formatEta(_durationMin!),
                              borderColor: borderColor,
                            ),
                          ),
                        ],
                      )
                    else
                      Row(
                        children: <Widget>[
                          Icon(
                            _isLoadingGps
                                ? Icons.gps_fixed_rounded
                                : Icons.info_outline_rounded,
                            size: 16,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _statusNotice ?? 'Acquiring live GPS...',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          if (!_isLoadingGps)
                            TextButton(
                              onPressed: _initLocation,
                              child: const Text('Retry'),
                            ),
                        ],
                      ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _toggleNavigation,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              backgroundColor: _isNavigating
                                  ? const Color(0xFFDC2626)
                                  : null,
                              foregroundColor: _isNavigating
                                  ? Colors.white
                                  : null,
                            ),
                            icon: Icon(
                              _isNavigating
                                  ? Icons.stop_circle_outlined
                                  : Icons.navigation_rounded,
                              size: 18,
                            ),
                            label: Text(
                              _isNavigating
                                  ? 'Stop Navigation'
                                  : 'Start Navigation',
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        OutlinedButton.icon(
                          onPressed: _openExternalGoogleMaps,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                          ),
                          icon: const Icon(Icons.open_in_new_rounded, size: 16),
                          label: const Text('Google Maps'),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Row(
                      children: <Widget>[
                        if (widget.alertService != null) ...<Widget>[
                          Expanded(
                            child: _alert.markedSafeByMe
                                ? Container(
                                    height: 38,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: const Color(
                                        0xFF059669,
                                      ).withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: const Color(
                                          0xFF059669,
                                        ).withValues(alpha: 0.45),
                                      ),
                                    ),
                                    child: const Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: <Widget>[
                                        Icon(
                                          Icons.check_circle_rounded,
                                          size: 15,
                                          color: Color(0xFF059669),
                                        ),
                                        SizedBox(width: 6),
                                        Text(
                                          'Marked Safe ✓',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF059669),
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : OutlinedButton.icon(
                                    onPressed: _isMarkingSafe
                                        ? null
                                        : _handleMarkSafe,
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(0, 38),
                                      side: const BorderSide(
                                        color: Color(0xFF059669),
                                      ),
                                      foregroundColor: const Color(0xFF059669),
                                    ),
                                    icon: _isMarkingSafe
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Color(0xFF059669),
                                            ),
                                          )
                                        : const Icon(
                                            Icons.check_circle_outline_rounded,
                                            size: 16,
                                          ),
                                    label: const Text("I'm Safe"),
                                  ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                        ],
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _callEmergencyHotline,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 38),
                              side: const BorderSide(color: Color(0xFFDC2626)),
                              foregroundColor: const Color(0xFFDC2626),
                            ),
                            icon: const Icon(Icons.call_rounded, size: 16),
                            label: const Text('Call 119'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CirclePin extends StatelessWidget {
  const _CirclePin({required this.color, required this.icon});

  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.2),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2.5),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.24),
              blurRadius: 5,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Icon(icon, color: Colors.white, size: 17),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.borderColor,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 16, color: iconColor),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 10,
                  ),
                ),
                Text(
                  value,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _formatDistance(double km) {
  if (km < 1.0) {
    return '${(km * 1000).round()} m';
  }
  return '${km.toStringAsFixed(1)} km';
}

String _formatEta(int totalMinutes) {
  if (totalMinutes < 60) {
    return '$totalMinutes min';
  }
  final int hours = totalMinutes ~/ 60;
  final int mins = totalMinutes % 60;
  return mins == 0 ? '$hours hr' : '${hours}h ${mins}m';
}
