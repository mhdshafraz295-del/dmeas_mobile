import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:dmeas_mobile/core/services/location_helper.dart';
import 'package:dmeas_mobile/core/theme/app_colors.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/incidents/models/incident.dart';
import 'package:dmeas_mobile/features/incidents/services/http_incident_service.dart';

const String _osmTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const String _osmUserAgentPackage = 'com.example.dmeas_mobile';

/// Parsed road route returned by the free OSRM public driving API.
class RoadRouteResult {
  const RoadRouteResult({
    required this.points,
    required this.distanceKm,
    required this.durationMin,
  });

  final List<LatLng> points;
  final double distanceKm;
  final int durationMin;

  String get summaryLabel =>
      '${distanceKm.toStringAsFixed(1)} km · $durationMin min';
}

/// Fetches a real road route between `(startLat, startLng)` and `(endLat, endLng)`
/// using the free OSRM driving API (no API key required).
/// Returns `null` gracefully if start == end or the request fails.
Future<RoadRouteResult?> fetchOsrmDrivingRoute({
  required double startLat,
  required double startLng,
  required double endLat,
  required double endLng,
  http.Client? client,
}) async {
  // Skip routing when origin and destination are effectively identical (< 30 m).
  final double straightKm = LocationHelper.haversineDistanceKm(
    startLat,
    startLng,
    endLat,
    endLng,
  );
  if (straightKm < 0.03) return null;

  final Uri uri = Uri.parse(
    'https://router.project-osrm.org/route/v1/driving/'
    '$startLng,$startLat;$endLng,$endLat'
    '?overview=full&geometries=geojson',
  );

  final http.Client httpClient = client ?? http.Client();
  final bool shouldClose = client == null;
  try {
    final http.Response res = await httpClient
        .get(
          uri,
          headers: const <String, String>{
            'Accept': 'application/json',
            'User-Agent': 'DMEAS-Mobile/1.0 (Disaster Management Sri Lanka)',
          },
        )
        .timeout(const Duration(seconds: 6));

    if (res.statusCode < 200 || res.statusCode >= 300) return null;

    final Object? decoded = jsonDecode(res.body);
    if (decoded is! Map<String, Object?>) return null;

    final Object? rawRoutes = decoded['routes'];
    if (rawRoutes is! List<Object?> || rawRoutes.isEmpty) return null;

    final Object? firstRoute = rawRoutes.first;
    if (firstRoute is! Map<String, Object?>) return null;

    final Object? rawGeometry = firstRoute['geometry'];
    if (rawGeometry is! Map<String, Object?>) return null;

    final Object? rawCoords = rawGeometry['coordinates'];
    if (rawCoords is! List<Object?> || rawCoords.length < 2) return null;

    final List<LatLng> points = <LatLng>[];
    for (final Object? entry in rawCoords) {
      if (entry is List<Object?> && entry.length >= 2) {
        final Object? lngRaw = entry[0];
        final Object? latRaw = entry[1];
        if (lngRaw is num && latRaw is num) {
          points.add(LatLng(latRaw.toDouble(), lngRaw.toDouble()));
        }
      }
    }
    if (points.length < 2) return null;

    final double distanceMeters = (firstRoute['distance'] is num)
        ? (firstRoute['distance'] as num).toDouble()
        : straightKm * 1000;
    final double durationSeconds = (firstRoute['duration'] is num)
        ? (firstRoute['duration'] as num).toDouble()
        : 60;

    return RoadRouteResult(
      points: points,
      distanceKm: distanceMeters / 1000.0,
      durationMin: (durationSeconds / 60.0).round().clamp(1, 9999),
    );
  } catch (_) {
    return null;
  } finally {
    if (shouldClose) {
      httpClient.close();
    }
  }
}

/// Launches Google Maps turn-by-turn driving directions to `(latitude, longitude)`.
Future<void> openExternalGoogleMaps({
  required double latitude,
  required double longitude,
}) async {
  final Uri uri = Uri.parse(
    'https://www.google.com/maps/dir/?api=1&destination=$latitude,$longitude&travelmode=driving',
  );
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    // Ignore if platform cannot open external browser/maps app.
  }
}

/// Rounded, border-framed live embedded OpenStreetMap widget for incident cards
/// and dispatch confirmations, with 1 km & 5 km meter-radius geo-alert circles,
/// reporter & responder live pins, in-app OSRM road route polyline,
/// `"Approx. location"` fallback badge, and `Full Map` / `Google Maps` pills.
class IncidentLiveMapCard extends StatefulWidget {
  const IncidentLiveMapCard({
    super.key,
    required this.incident,
    this.incidentService,
    this.locationHelper = const LocationHelper(),
    this.height = 200,
    this.showActionPills = true,
  });

  final IncidentReport incident;
  final IncidentService? incidentService;
  final LocationHelper locationHelper;
  final double height;
  final bool showActionPills;

  @override
  State<IncidentLiveMapCard> createState() => _IncidentLiveMapCardState();
}

class _IncidentLiveMapCardState extends State<IncidentLiveMapCard> {
  RoadRouteResult? _route;

  bool get _isApproximate =>
      widget.incident.latitude == null || widget.incident.longitude == null;

  (double, double) get _resolvedCoords => _isApproximate
      ? LocationHelper.districtCoordinates(widget.incident.district)
      : (widget.incident.latitude!, widget.incident.longitude!);

  LatLng get _target {
    final (double lat, double lng) = _resolvedCoords;
    return LatLng(lat, lng);
  }

  @override
  void initState() {
    super.initState();
    _loadRoute();
  }

  @override
  void didUpdateWidget(covariant IncidentLiveMapCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.incident.id != widget.incident.id ||
        oldWidget.incident.latitude != widget.incident.latitude ||
        oldWidget.incident.longitude != widget.incident.longitude ||
        oldWidget.incident.responderLat != widget.incident.responderLat ||
        oldWidget.incident.responderLng != widget.incident.responderLng) {
      _loadRoute();
    }
  }

  Future<void> _loadRoute() async {
    final (double endLat, double endLng) = _resolvedCoords;
    double? startLat;
    double? startLng;

    if (widget.incident.hasResponderLocation) {
      startLat = widget.incident.responderLat;
      startLng = widget.incident.responderLng;
    } else {
      final ResolvedLocation? userLoc = await widget.locationHelper
          .fetchCurrentLocation(reverseGeocode: false);
      startLat = userLoc?.latitude;
      startLng = userLoc?.longitude;
    }

    if (startLat == null || startLng == null || !mounted) return;

    final RoadRouteResult? route = await fetchOsrmDrivingRoute(
      startLat: startLat,
      startLng: startLng,
      endLat: endLat,
      endLng: endLng,
    );
    if (!mounted) return;
    if (route != null) {
      setState(() => _route = route);
    }
  }

  List<CircleMarker> _buildCircles() {
    return <CircleMarker>[
      CircleMarker(
        point: _target,
        radius: widget.incident.routeAlertRadiusKm * 1000,
        useRadiusInMeter: true,
        color: const Color(0x14D97706),
        borderColor: const Color(0xFFD97706),
        borderStrokeWidth: 1.5,
      ),
      CircleMarker(
        point: _target,
        radius: widget.incident.helpRadiusKm * 1000,
        useRadiusInMeter: true,
        color: const Color(0x26DC2626),
        borderColor: const Color(0xFFDC2626),
        borderStrokeWidth: 2,
      ),
    ];
  }

  List<Marker> _buildMarkers() {
    final List<Marker> markers = <Marker>[
      Marker(
        point: _target,
        width: 36,
        height: 36,
        child: _MapPinBadge(
          color: widget.incident.isSos
              ? const Color(0xFFDC2626)
              : const Color(0xFF09090B),
          icon: widget.incident.isSos
              ? Icons.sos_rounded
              : Icons.location_on_rounded,
        ),
      ),
    ];

    if (widget.incident.hasResponderLocation) {
      markers.add(
        Marker(
          point: LatLng(
            widget.incident.responderLat!,
            widget.incident.responderLng!,
          ),
          width: 34,
          height: 34,
          child: const _MapPinBadge(
            color: Color(0xFF059669),
            icon: Icons.directions_car_rounded,
          ),
        ),
      );
    }

    return markers;
  }

  @override
  Widget build(BuildContext context) {
    final (double lat, double lng) = _resolvedCoords;
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor, width: 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: FlutterMap(
                  key: ValueKey<String>(
                    'osm_${widget.incident.id}_${lat}_${lng}_${widget.incident.responderLat}_${widget.incident.responderLng}',
                  ),
                  options: MapOptions(
                    initialCenter: _target,
                    initialZoom: 12.5,
                    interactionOptions: const InteractionOptions(
                      flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag,
                    ),
                  ),
                  children: <Widget>[
                    TileLayer(
                      urlTemplate: _osmTileUrl,
                      userAgentPackageName: _osmUserAgentPackage,
                      errorTileCallback: (_, _, _) {},
                    ),
                    CircleLayer(circles: _buildCircles()),
                    if (_route != null && _route!.points.length >= 2)
                      PolylineLayer(
                        polylines: <Polyline>[
                          Polyline(
                            points: _route!.points,
                            color: const Color(0xFF2563EB),
                            strokeWidth: 4.5,
                          ),
                        ],
                      ),
                    MarkerLayer(markers: _buildMarkers()),
                  ],
                ),
              ),
              if (_isApproximate)
                Positioned(
                  top: 8,
                  left: 8,
                  child: _ApproxLocationPill(borderColor: borderColor),
                ),
              if (_route != null)
                Positioned(
                  bottom: 8,
                  left: 8,
                  child: _RouteSummaryPill(
                    label: _route!.summaryLabel,
                    borderColor: borderColor,
                  ),
                ),
            ],
          ),
        ),
        if (widget.showActionPills) ...<Widget>[
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: <Widget>[
              _MapActionPill(
                icon: Icons.fullscreen_rounded,
                label: 'Full Map',
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (BuildContext _) => FullScreenIncidentMapPage(
                        initialIncident: widget.incident,
                        incidentService: widget.incidentService,
                        locationHelper: widget.locationHelper,
                      ),
                    ),
                  );
                },
              ),
              _MapActionPill(
                icon: Icons.open_in_new_rounded,
                label: 'Google Maps',
                onTap: () =>
                    openExternalGoogleMaps(latitude: lat, longitude: lng),
              ),
            ],
          ),
        ],
        if (widget.incident.hasResponderLocation) ...<Widget>[
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              const Icon(
                Icons.navigation_rounded,
                size: 13,
                color: Color(0xFF059669),
              ),
              const SizedBox(width: 4),
              Text(
                'Responder ${LocationHelper.haversineDistanceKm(lat, lng, widget.incident.responderLat!, widget.incident.responderLng!).toStringAsFixed(2)} km away',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Compact OpenStreetMap preview used inside `New Report` when GPS, district,
/// or OpenStreetMap Nominatim autocomplete sets coordinates.
class LocationPreviewMap extends StatelessWidget {
  const LocationPreviewMap({
    super.key,
    required this.latitude,
    required this.longitude,
    this.label,
    this.height = 140,
    this.isApproximate = false,
    this.onLocationSelected,
  });

  final double latitude;
  final double longitude;
  final String? label;
  final double height;
  final bool isApproximate;
  final ValueChanged<LatLng>? onLocationSelected;

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;
    final LatLng target = LatLng(latitude, longitude);

    return Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: FlutterMap(
              key: ValueKey<String>('preview_osm_${latitude}_$longitude'),
              options: MapOptions(
                initialCenter: target,
                initialZoom: isApproximate ? 11.5 : 14.5,
                onTap: onLocationSelected == null
                    ? null
                    : (_, LatLng point) => onLocationSelected!(point),
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag,
                ),
              ),
              children: <Widget>[
                TileLayer(
                  urlTemplate: _osmTileUrl,
                  userAgentPackageName: _osmUserAgentPackage,
                  errorTileCallback: (_, _, _) {},
                ),
                CircleLayer(
                  circles: <CircleMarker>[
                    CircleMarker(
                      point: target,
                      radius: 1000,
                      useRadiusInMeter: true,
                      color: const Color(0x18DC2626),
                      borderColor: const Color(0xFFDC2626),
                      borderStrokeWidth: 1.5,
                    ),
                  ],
                ),
                MarkerLayer(
                  markers: <Marker>[
                    Marker(
                      point: target,
                      width: 34,
                      height: 34,
                      child: const _MapPinBadge(
                        color: Color(0xFF2563EB),
                        icon: Icons.location_on_rounded,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (isApproximate)
            Positioned(
              top: 8,
              left: 8,
              child: _ApproxLocationPill(borderColor: borderColor),
            ),
        ],
      ),
    );
  }
}

/// Full-screen interactive OpenStreetMap page with live status pill,
/// 1 km / 5 km circles, OSRM road route line + ETA chip, responder distance,
/// road-block banner, zoom controls, and live polling.
class FullScreenIncidentMapPage extends StatefulWidget {
  const FullScreenIncidentMapPage({
    super.key,
    required this.initialIncident,
    this.incidentService,
    this.locationHelper = const LocationHelper(),
    this.titleOverride,
    this.showZones = true,
  });

  final IncidentReport initialIncident;
  final IncidentService? incidentService;
  final LocationHelper locationHelper;
  final String? titleOverride;
  final bool showZones;

  @override
  State<FullScreenIncidentMapPage> createState() =>
      _FullScreenIncidentMapPageState();
}

class _FullScreenIncidentMapPageState extends State<FullScreenIncidentMapPage> {
  final MapController _mapController = MapController();
  late IncidentReport _incident;
  RoadRouteResult? _route;
  LatLng? _liveUserPos;
  LatLng? _lastRoutedStart;
  bool _isTracking = false;
  bool _isFetchingRoute = false;
  bool _hasFittedBounds = false;
  String? _trackingStatusHint;
  StreamSubscription<Position>? _positionSub;
  Timer? _pollTimer;

  (double, double) get _destinationCoords {
    final (double fallbackLat, double fallbackLng) =
        LocationHelper.districtCoordinates(_incident.district);
    return (
      _incident.latitude ?? fallbackLat,
      _incident.longitude ?? fallbackLng,
    );
  }

  @override
  void initState() {
    super.initState();
    _incident = widget.initialIncident;
    _loadRoute();
    if (widget.incidentService != null && _incident.isActive) {
      _pollTimer = Timer.periodic(
        const Duration(seconds: 12),
        (_) => _refreshIncident(),
      );
    }
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _pollTimer?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  void _showTrackingSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _toggleLiveTracking() async {
    if (_isTracking) {
      await _positionSub?.cancel();
      _positionSub = null;
      if (mounted) {
        setState(() {
          _isTracking = false;
          _trackingStatusHint = null;
        });
      }
      return;
    }

    setState(() {
      _isTracking = true;
      _trackingStatusHint = 'Locating GPS...';
    });

    // Seed immediately with a real GPS fix.
    final ResolvedLocation? initialLoc = await widget.locationHelper
        .fetchCurrentLocation(reverseGeocode: false);
    if (mounted && initialLoc != null) {
      final LatLng initialPoint = LatLng(
        initialLoc.latitude,
        initialLoc.longitude,
      );
      setState(() {
        _liveUserPos = initialPoint;
        _trackingStatusHint = null;
      });
      _moveCameraSafe(initialPoint, math.max(_currentZoomSafe(), 14.5));
      _loadRoute(originOverride: initialPoint, forceFit: true);
    }

    try {
      if (!kIsWeb) {
        final bool enabled = await Geolocator.isLocationServiceEnabled();
        if (!enabled) {
          if (mounted) {
            setState(() {
              _isTracking = false;
              _trackingStatusHint = 'Location services disabled';
            });
            _showTrackingSnack('Enable GPS / location services to track live.');
          }
          return;
        }
      }

      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (mounted) {
          setState(() {
            _isTracking = false;
            _trackingStatusHint = 'Location permission denied';
          });
          _showTrackingSnack(
            'Allow location permission in browser or device settings to track live.',
          );
        }
        return;
      }

      if (_liveUserPos == null && !kIsWeb) {
        final Position? lastKnown = await Geolocator.getLastKnownPosition();
        if (lastKnown != null && mounted) {
          final LatLng pt = LatLng(lastKnown.latitude, lastKnown.longitude);
          setState(() {
            _liveUserPos = pt;
            _trackingStatusHint = null;
          });
          _loadRoute(originOverride: pt, forceFit: true);
        }
      }

      await _positionSub?.cancel();
      _positionSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 5,
        ),
      ).listen(
        (Position pos) {
          if (!mounted || !_isTracking) return;
          final LatLng next = LatLng(pos.latitude, pos.longitude);
          setState(() {
            _liveUserPos = next;
            _trackingStatusHint = null;
          });
          _moveCameraSafe(next, math.max(_currentZoomSafe(), 15.0));

          final bool movedEnough =
              _lastRoutedStart == null ||
              LocationHelper.haversineDistanceKm(
                    _lastRoutedStart!.latitude,
                    _lastRoutedStart!.longitude,
                    next.latitude,
                    next.longitude,
                  ) >=
                  0.02;
          if (movedEnough) {
            _loadRoute(originOverride: next);
          }
        },
        onError: (_) {
          if (!mounted) return;
          setState(() {
            _trackingStatusHint = 'GPS unavailable — check device location';
          });
          _showTrackingSnack(
            'Could not read live GPS. Check location permission.',
          );
        },
      );
    } catch (_) {
      if (mounted && _liveUserPos == null) {
        setState(() {
          _trackingStatusHint = 'GPS unavailable on this device';
        });
      }
    }
  }

  double _currentZoomSafe() {
    try {
      return _mapController.camera.zoom;
    } catch (_) {
      return 12.5;
    }
  }

  void _moveCameraSafe(LatLng point, double zoom) {
    try {
      _mapController.move(point, zoom);
    } catch (_) {
      // Map not yet mounted/attached.
    }
  }

  void _fitBoundsIfNeeded(
    LatLng start,
    LatLng end, {
    bool force = false,
  }) {
    if (!force && (_hasFittedBounds || _isTracking)) return;
    _hasFittedBounds = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        final List<LatLng> pts = _route != null && _route!.points.length >= 2
            ? _route!.points
            : <LatLng>[start, end];
        _mapController.fitCamera(
          CameraFit.bounds(
            bounds: LatLngBounds.fromPoints(pts),
            padding: const EdgeInsets.fromLTRB(48, 120, 48, 168),
            maxZoom: 16.0,
          ),
        );
      } catch (_) {
        // Ignore if camera is not ready yet.
      }
    });
  }

  Future<void> _loadRoute({
    LatLng? originOverride,
    bool forceFit = false,
  }) async {
    final (double endLat, double endLng) = _destinationCoords;
    double? startLat = originOverride?.latitude ?? _liveUserPos?.latitude;
    double? startLng = originOverride?.longitude ?? _liveUserPos?.longitude;

    if (startLat == null || startLng == null) {
      if (_incident.hasResponderLocation) {
        startLat = _incident.responderLat;
        startLng = _incident.responderLng;
      } else {
        final ResolvedLocation? userLoc = await widget.locationHelper
            .fetchCurrentLocation(reverseGeocode: false);
        if (userLoc != null && mounted) {
          startLat = userLoc.latitude;
          startLng = userLoc.longitude;
          setState(() => _liveUserPos ??= LatLng(startLat!, startLng!));
        }
      }
    }

    if (startLat == null || startLng == null || !mounted) return;

    final double straightKm = LocationHelper.haversineDistanceKm(
      startLat,
      startLng,
      endLat,
      endLng,
    );
    if (straightKm < 0.03) {
      if (mounted) {
        setState(() {
          _isFetchingRoute = false;
          _trackingStatusHint = 'At incident location';
        });
      }
      return;
    }

    setState(() => _isFetchingRoute = true);
    final RoadRouteResult? route = await fetchOsrmDrivingRoute(
      startLat: startLat,
      startLng: startLng,
      endLat: endLat,
      endLng: endLng,
    );
    if (!mounted) return;
    setState(() {
      _isFetchingRoute = false;
      if (route != null) {
        _route = route;
        _lastRoutedStart = LatLng(startLat!, startLng!);
        _trackingStatusHint = null;
      } else {
        // Graceful direct-line fallback if OSRM server is unreachable.
        _route = RoadRouteResult(
          points: <LatLng>[LatLng(startLat!, startLng!), LatLng(endLat, endLng)],
          distanceKm: straightKm,
          durationMin: math.max(1, (straightKm / 0.55).round()),
        );
        _lastRoutedStart = LatLng(startLat, startLng);
        _trackingStatusHint = null;
      }
    });
    _fitBoundsIfNeeded(
      LatLng(startLat, startLng),
      LatLng(endLat, endLng),
      force: forceFit,
    );
  }

  Future<void> _refreshIncident() async {
    final IncidentService? svc = widget.incidentService;
    if (svc == null) return;
    final ServiceResult<IncidentReport> res = await svc.getIncidentById(
      _incident.id,
    );
    if (!mounted) return;
    if (res.isSuccess && res.data != null) {
      setState(() => _incident = res.data!);
      _loadRoute();
      if (!_incident.isActive) {
        _pollTimer?.cancel();
      }
    }
  }

  void _zoomBy(double delta) {
    final double nextZoom = (_currentZoomSafe() + delta).clamp(4.0, 18.0);
    try {
      _mapController.move(_mapController.camera.center, nextZoom);
    } catch (_) {}
  }

  void _recenter(LatLng target) {
    if (_liveUserPos != null) {
      if (_isTracking) {
        _moveCameraSafe(_liveUserPos!, math.max(_currentZoomSafe(), 15.0));
      } else {
        _hasFittedBounds = false;
        _fitBoundsIfNeeded(_liveUserPos!, target);
      }
    } else {
      _moveCameraSafe(target, 12.5);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;
    final bool isApproximate =
        _incident.latitude == null || _incident.longitude == null;
    final (double lat, double lng) = _destinationCoords;
    final LatLng target = LatLng(lat, lng);
    final String safeDistrict = LocationHelper.safeDistrictName(
      _incident.district,
      latitude: _incident.latitude,
      longitude: _incident.longitude,
    );

    final double? responderDistanceKm = _incident.hasResponderLocation
        ? LocationHelper.haversineDistanceKm(
            lat,
            lng,
            _incident.responderLat!,
            _incident.responderLng!,
          )
        : null;

    final String routeStatusText = _route != null
        ? _route!.summaryLabel
        : _isFetchingRoute
        ? 'Calculating route...'
        : _trackingStatusHint ?? 'Ready to track';

    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: Text(
          widget.titleOverride ??
              '${_incident.isSos ? 'SOS · ' : ''}$safeDistrict',
          overflow: TextOverflow.ellipsis,
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Open in Google Maps',
            onPressed: () =>
                openExternalGoogleMaps(latitude: lat, longitude: lng),
            icon: const Icon(Icons.open_in_new_rounded, size: 20),
          ),
        ],
      ),
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(initialCenter: target, initialZoom: 12.5),
              children: <Widget>[
                TileLayer(
                  urlTemplate: _osmTileUrl,
                  userAgentPackageName: _osmUserAgentPackage,
                  errorTileCallback: (_, _, _) {},
                ),
                if (widget.showZones)
                  CircleLayer(
                    circles: <CircleMarker>[
                      CircleMarker(
                        point: target,
                        radius: _incident.routeAlertRadiusKm * 1000,
                        useRadiusInMeter: true,
                        color: const Color(0x14D97706),
                        borderColor: const Color(0xFFD97706),
                        borderStrokeWidth: 1.5,
                      ),
                      CircleMarker(
                        point: target,
                        radius: _incident.helpRadiusKm * 1000,
                        useRadiusInMeter: true,
                        color: const Color(0x24DC2626),
                        borderColor: const Color(0xFFDC2626),
                        borderStrokeWidth: 2,
                      ),
                    ],
                  ),
                if (_route != null && _route!.points.length >= 2)
                  PolylineLayer(
                    polylines: <Polyline>[
                      Polyline(
                        points: _route!.points,
                        color: const Color(0xFF2563EB),
                        strokeWidth: 5.0,
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: <Marker>[
                    Marker(
                      point: target,
                      width: 38,
                      height: 38,
                      child: _MapPinBadge(
                        color: !widget.showZones
                            ? const Color(0xFF059669)
                            : _incident.isSos
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF09090B),
                        icon: !widget.showZones
                            ? Icons.local_hospital_rounded
                            : _incident.isSos
                            ? Icons.sos_rounded
                            : Icons.location_on_rounded,
                      ),
                    ),
                    if (_liveUserPos != null)
                      Marker(
                        point: _liveUserPos!,
                        width: 42,
                        height: 42,
                        child: const _UserLocationDot(),
                      ),
                  ],
                ),
              ],
            ),
          ),

          // Top live status & road-block overlay
          Positioned(
            top: AppSpacing.md,
            left: AppSpacing.md,
            right: AppSpacing.md,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: <Widget>[
                      _LiveStatusChip(status: _incident.status),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          responderDistanceKm != null
                              ? 'Responder ${responderDistanceKm.toStringAsFixed(2)} km away'
                              : isApproximate
                              ? 'Approx. · $safeDistrict'
                              : LocationHelper.formatCoordinates(lat, lng),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (widget.incidentService != null)
                        IconButton(
                          tooltip: 'Refresh live map',
                          visualDensity: VisualDensity.compact,
                          onPressed: _refreshIncident,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                        ),
                    ],
                  ),
                ),
                if (_incident.roadBlocked) ...<Widget>[
                  const SizedBox(height: AppSpacing.xs),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD97706),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: <Widget>[
                        const Icon(
                          Icons.warning_amber_rounded,
                          size: 18,
                          color: Colors.white,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(
                            _incident.suggestedRouteNote != null
                                ? 'Road Blocked · ${_incident.suggestedRouteNote!}'
                                : 'Road Blocked — use alternate route.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Right-side compact zoom controls above the bottom card
          Positioned(
            right: AppSpacing.md,
            bottom: 146,
            child: Column(
              children: <Widget>[
                _MapControlButton(
                  icon: Icons.add_rounded,
                  tooltip: 'Zoom in',
                  onTap: () => _zoomBy(1.0),
                ),
                const SizedBox(height: 8),
                _MapControlButton(
                  icon: Icons.remove_rounded,
                  tooltip: 'Zoom out',
                  onTap: () => _zoomBy(-1.0),
                ),
              ],
            ),
          ),

          // Uber / PickMe style live tracking bottom overlay card
          Positioned(
            left: AppSpacing.md,
            right: AppSpacing.md,
            bottom: AppSpacing.md,
            child: SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: borderColor),
                  boxShadow: const <BoxShadow>[
                    BoxShadow(
                      color: Color(0x1A000000),
                      blurRadius: 12,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: _isTracking
                                ? const Color(0xFF059669)
                                : const Color(0xFF2563EB),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            routeStatusText,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        Text(
                          _isTracking
                              ? 'Live'
                              : widget.showZones
                              ? '1 km · 5 km'
                              : safeDistrict,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: _isTracking
                                ? const Color(0xFF059669)
                                : colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _toggleLiveTracking,
                            icon: Icon(
                              _isTracking
                                  ? Icons.stop_rounded
                                  : Icons.navigation_rounded,
                              size: 18,
                            ),
                            label: Text(
                              _isTracking ? 'Stop' : 'Start Live Track',
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: _isTracking
                                  ? const Color(0xFFDC2626)
                                  : colorScheme.primary,
                              foregroundColor: _isTracking
                                  ? Colors.white
                                  : colorScheme.onPrimary,
                              minimumSize: const Size.fromHeight(44),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        _MapControlButton(
                          icon: Icons.my_location_rounded,
                          tooltip: 'Recenter',
                          onTap: () => _recenter(target),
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

class _UserLocationDot extends StatelessWidget {
  const _UserLocationDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF2563EB).withValues(alpha: 0.18),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: const Color(0xFF2563EB),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2.5),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: const Icon(Icons.person_rounded, size: 16, color: Colors.white),
      ),
    );
  }
}

class _RouteSummaryPill extends StatelessWidget {
  const _RouteSummaryPill({required this.label, required this.borderColor});

  final String label;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colorScheme.surface.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: borderColor),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x1A000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(
            Icons.directions_car_outlined,
            size: 14,
            color: Color(0xFF2563EB),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w700,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _MapPinBadge extends StatelessWidget {
  const _MapPinBadge({required this.color, required this.icon});

  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: 16, color: Colors.white),
    );
  }
}

class _ApproxLocationPill extends StatelessWidget {
  const _ApproxLocationPill({required this.borderColor});

  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colorScheme.surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: borderColor),
      ),
      child: Text(
        'Approx. location',
        style: theme.textTheme.labelSmall?.copyWith(
          color: colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _MapControlButton extends StatelessWidget {
  const _MapControlButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;
    return Material(
      color: colorScheme.surface,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Tooltip(
          message: tooltip,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderColor),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 18, color: colorScheme.onSurface),
          ),
        ),
      ),
    );
  }
}

class _MapActionPill extends StatelessWidget {
  const _MapActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;

    return Material(
      color: colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 14, color: colorScheme.onSurface),
              const SizedBox(width: 5),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveStatusChip extends StatelessWidget {
  const _LiveStatusChip({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final Color color = switch (status) {
      'verified' => const Color(0xFF0284C7),
      'dispatched' => const Color(0xFF7C3AED),
      'resolved' => const Color(0xFF059669),
      'rejected' => const Color(0xFFDC2626),
      _ => const Color(0xFFEA580C),
    };
    final String label = status.isEmpty
        ? 'Pending'
        : '${status[0].toUpperCase()}${status.substring(1)}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
