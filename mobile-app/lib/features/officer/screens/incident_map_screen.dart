import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:dmeas_mobile/core/services/location_helper.dart';
import 'package:dmeas_mobile/core/theme/app_colors.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/features/incidents/models/incident.dart';
import 'package:dmeas_mobile/features/incidents/services/http_incident_service.dart';
import 'package:dmeas_mobile/features/incidents/widgets/incident_live_map.dart';

const String _osmTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const String _osmUserAgentPackage = 'com.example.dmeas_mobile';

/// Full-screen in-app OpenStreetMap view for Officers responding to a civilian
/// incident report.
///
/// Displays:
/// - Red Disaster Pin + translucent danger radius circle at the incident GPS.
/// - Blue Officer Start marker updated live via [Geolocator].
/// - PickMe-style driving route via OSRM (with straight-line fallback) plus
///   distance (km) and estimated travel time.
class IncidentMapScreen extends StatefulWidget {
  const IncidentMapScreen({
    super.key,
    required this.report,
    this.incidentService,
  });

  final IncidentReport report;
  final IncidentService? incidentService;

  @override
  State<IncidentMapScreen> createState() => _IncidentMapScreenState();
}

class _IncidentMapScreenState extends State<IncidentMapScreen> {
  OfficerLocationService? get _locationSharing {
    final IncidentService? service = widget.incidentService;
    return service is OfficerLocationService
        ? service as OfficerLocationService
        : null;
  }

  final MapController _mapController = MapController();

  LatLng? _officerPosition;
  List<LatLng> _routePoints = const <LatLng>[];
  double? _distanceKm;
  int? _durationMin;
  bool _isFallbackStraightLine = false;
  bool _isLoadingGps = true;
  bool _isLoadingRoute = false;
  bool _isNavigating = false;
  bool _hasAutoFitted = false;
  String? _locationNotice;

  StreamSubscription<Position>? _positionSub;
  LatLng? _lastRoutedOrigin;
  DateTime? _lastSharedAt;
  int? _activeTeamId;

  LatLng get _disasterPoint =>
      LatLng(widget.report.latitude!, widget.report.longitude!);

  double get _dangerRadiusMeters =>
      (widget.report.helpRadiusKm > 0 ? widget.report.helpRadiusKm : 1.0) *
      1000.0;

  @override
  void initState() {
    super.initState();
    _initOfficerLocation();
  }

  @override
  void dispose() {
    final LatLng? lastPosition = _officerPosition;
    if (_isNavigating && lastPosition != null) {
      _locationSharing?.shareOfficerLocation(
        latitude: lastPosition.latitude,
        longitude: lastPosition.longitude,
        teamId: _activeTeamId,
        sharingActive: false,
      );
    }
    _positionSub?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _initOfficerLocation() async {
    setState(() {
      _isLoadingGps = true;
      _locationNotice = null;
    });

    try {
      final bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (!mounted) return;
        setState(() {
          _isLoadingGps = false;
          _locationNotice = 'Location services off — showing incident pin.';
        });
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (!mounted) return;
        setState(() {
          _isLoadingGps = false;
          _locationNotice = 'Location permission denied — showing incident pin.';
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
        await _onOfficerLocationUpdate(
          LatLng(current.latitude, current.longitude),
          forceRouteRefresh: true,
        );
      } catch (_) {
        if (mounted) {
          setState(() {
            _isLoadingGps = false;
            _locationNotice = 'Waiting for officer GPS fix...';
          });
        }
      }

      _startPositionStream();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingGps = false;
        _locationNotice = 'Location unavailable — showing incident pin.';
      });
    }
  }

  void _startPositionStream() {
    _positionSub?.cancel();
    _positionSub =
        Geolocator.getPositionStream(
          locationSettings: LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: _isNavigating ? 5 : 10,
          ),
        ).listen(
          (Position pos) {
            _onOfficerLocationUpdate(LatLng(pos.latitude, pos.longitude));
          },
          onError: (_) {
            if (!mounted) return;
            if (_officerPosition == null) {
              setState(() {
                _isLoadingGps = false;
                _locationNotice = 'Live GPS unavailable — showing incident pin.';
              });
            }
          },
        );
  }

  Future<void> _toggleNavigation() async {
    if (_isNavigating) {
      final LatLng? lastPosition = _officerPosition;
      setState(() => _isNavigating = false);
      if (lastPosition != null) {
        await _locationSharing?.shareOfficerLocation(
          latitude: lastPosition.latitude,
          longitude: lastPosition.longitude,
          teamId: _activeTeamId,
          sharingActive: false,
        );
      }
      _startPositionStream();
      _fitCameraToBoth();
      return;
    }

    setState(() => _isNavigating = true);
    final teamResult = await _locationSharing?.getActiveTeamForIncident(
      widget.report.id,
    );
    _activeTeamId = teamResult?.data;
    if (_officerPosition != null) {
      _lastSharedAt = DateTime.now();
      await _locationSharing?.shareOfficerLocation(
        latitude: _officerPosition!.latitude,
        longitude: _officerPosition!.longitude,
        teamId: _activeTeamId,
      );
      _mapController.move(_officerPosition!, 16.8);
      _startPositionStream();
      await _loadRoute(_officerPosition!);
    } else {
      await _initOfficerLocation();
      if (mounted && _isNavigating && _officerPosition != null) {
        _lastSharedAt = DateTime.now();
        await _locationSharing?.shareOfficerLocation(
          latitude: _officerPosition!.latitude,
          longitude: _officerPosition!.longitude,
          teamId: _activeTeamId,
        );
        _mapController.move(_officerPosition!, 16.8);
      }
    }
  }

  Future<void> _openExternalGoogleMaps() async {
    final Uri uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1'
      '&destination=${_disasterPoint.latitude},${_disasterPoint.longitude}'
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

  Future<void> _onOfficerLocationUpdate(
    LatLng nextOrigin, {
    bool forceRouteRefresh = false,
  }) async {
    if (!mounted) return;
    setState(() {
      _officerPosition = nextOrigin;
      _isLoadingGps = false;
      _locationNotice = null;
    });

    final DateTime now = DateTime.now();
    if (_isNavigating &&
        _locationSharing != null &&
        (_lastSharedAt == null ||
            now.difference(_lastSharedAt!) >= const Duration(seconds: 15))) {
      _lastSharedAt = now;
      await _locationSharing!.shareOfficerLocation(
        latitude: nextOrigin.latitude,
        longitude: nextOrigin.longitude,
        teamId: _activeTeamId,
      );
    }

    final bool movedEnough =
        _lastRoutedOrigin == null ||
        LocationHelper.haversineDistanceKm(
              _lastRoutedOrigin!.latitude,
              _lastRoutedOrigin!.longitude,
              nextOrigin.latitude,
              nextOrigin.longitude,
            ) >=
            (_isNavigating ? 0.015 : 0.02);

    if (forceRouteRefresh || movedEnough) {
      await _loadRoute(nextOrigin);
    }

    if (!mounted) return;
    if (_isNavigating) {
      final double currentZoom = _mapController.camera.zoom;
      _mapController.move(
        nextOrigin,
        currentZoom < 16.5 ? 16.8 : currentZoom,
      );
    } else if (!_hasAutoFitted) {
      _hasAutoFitted = true;
      _fitCameraToBoth();
    }
  }

  Future<void> _loadRoute(LatLng origin) async {
    _lastRoutedOrigin = origin;
    setState(() => _isLoadingRoute = true);

    final RoadRouteResult? osrmRoute = await fetchOsrmDrivingRoute(
      startLat: origin.latitude,
      startLng: origin.longitude,
      endLat: _disasterPoint.latitude,
      endLng: _disasterPoint.longitude,
    );

    if (!mounted) return;

    if (osrmRoute != null && osrmRoute.points.length >= 2) {
      setState(() {
        _routePoints = osrmRoute.points;
        _distanceKm = osrmRoute.distanceKm;
        _durationMin = osrmRoute.durationMin;
        _isFallbackStraightLine = false;
        _isLoadingRoute = false;
      });
      return;
    }

    // Graceful straight-line fallback if OSRM is unreachable or points overlap.
    final double straightKm = LocationHelper.haversineDistanceKm(
      origin.latitude,
      origin.longitude,
      _disasterPoint.latitude,
      _disasterPoint.longitude,
    );
    final int estimatedMin = straightKm < 0.05
        ? 1
        : (straightKm / 40.0 * 60.0).round().clamp(1, 9999);

    setState(() {
      _routePoints = <LatLng>[origin, _disasterPoint];
      _distanceKm = straightKm;
      _durationMin = estimatedMin;
      _isFallbackStraightLine = true;
      _isLoadingRoute = false;
    });
  }

  void _fitCameraToBoth() {
    if (_officerPosition == null) {
      _mapController.move(_disasterPoint, 14.0);
      return;
    }
    final double km = LocationHelper.haversineDistanceKm(
      _officerPosition!.latitude,
      _officerPosition!.longitude,
      _disasterPoint.latitude,
      _disasterPoint.longitude,
    );
    if (km < 0.05) {
      _mapController.move(_disasterPoint, 15.0);
      return;
    }
    final LatLngBounds bounds = LatLngBounds.fromPoints(<LatLng>[
      _officerPosition!,
      _disasterPoint,
      ..._routePoints,
    ]);
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: bounds,
        padding: const EdgeInsets.fromLTRB(48, 88, 48, 220),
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
    final String title =
        '${_capitalize(widget.report.disasterType)} · ${widget.report.district}';

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(title),
            Text(
              widget.report.locationText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Fit route & pin',
            onPressed: _fitCameraToBoth,
            icon: const Icon(Icons.center_focus_strong_rounded),
          ),
          IconButton(
            tooltip: 'Refresh GPS & route',
            onPressed: _officerPosition != null
                ? () => _loadRoute(_officerPosition!)
                : _initOfficerLocation,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Stack(
        children: <Widget>[
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _disasterPoint,
              initialZoom: 13.5,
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
                    point: _disasterPoint,
                    radius: _dangerRadiusMeters,
                    useRadiusInMeter: true,
                    color: const Color(0xFFDC2626).withValues(alpha: 0.14),
                    borderColor: const Color(0xFFDC2626).withValues(alpha: 0.55),
                    borderStrokeWidth: 1.5,
                  ),
                ],
              ),
              if (_routePoints.length >= 2)
                PolylineLayer(
                  polylines: <Polyline>[
                    Polyline(
                      points: _routePoints,
                      strokeWidth: 4.5,
                      color: const Color(0xFF2563EB),
                    ),
                  ],
                ),
              MarkerLayer(
                markers: <Marker>[
                  if (_officerPosition != null)
                    Marker(
                      point: _officerPosition!,
                      width: 46,
                      height: 46,
                      child: _OfficerStartMarker(),
                    ),
                  Marker(
                    point: _disasterPoint,
                    width: 48,
                    height: 48,
                    child: _DisasterPinMarker(isSos: widget.report.isSos),
                  ),
                ],
              ),
            ],
          ),

          // Compact legend pill at top-left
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
                  const _LegendDot(color: Color(0xFFDC2626), label: 'Disaster'),
                  const SizedBox(width: 10),
                  const _LegendDot(color: Color(0xFF2563EB), label: 'You'),
                  if (_isNavigating) ...<Widget>[
                    const SizedBox(width: 10),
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

          // PickMe-style bottom info & ETA sheet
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
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                widget.report.locationText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                LocationHelper.formatCoordinates(
                                  widget.report.latitude!,
                                  widget.report.longitude!,
                                ),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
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
                            '${widget.report.helpRadiusKm.toStringAsFixed(0)} km zone',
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
                            child: _RouteMetricTile(
                              icon: Icons.route_rounded,
                              label: _isFallbackStraightLine
                                  ? 'Direct Distance'
                                  : 'Driving Distance',
                              value: '${_distanceKm!.toStringAsFixed(1)} km',
                              borderColor: borderColor,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Expanded(
                            child: _RouteMetricTile(
                              icon: Icons.schedule_rounded,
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
                              _locationNotice ?? 'Acquiring officer GPS...',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          if (!_isLoadingGps)
                            TextButton(
                              onPressed: _initOfficerLocation,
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

class _DisasterPinMarker extends StatelessWidget {
  const _DisasterPinMarker({required this.isSos});

  final bool isSos;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFDC2626).withValues(alpha: 0.2),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: const Color(0xFFDC2626),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2.5),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.28),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Icon(
          isSos ? Icons.sos_rounded : Icons.warning_amber_rounded,
          color: Colors.white,
          size: 18,
        ),
      ),
    );
  }
}

class _OfficerStartMarker extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF2563EB).withValues(alpha: 0.22),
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
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 5,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: const Icon(
          Icons.navigation_rounded,
          color: Colors.white,
          size: 16,
        ),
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

class _RouteMetricTile extends StatelessWidget {
  const _RouteMetricTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.borderColor,
  });

  final IconData icon;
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
          Icon(icon, size: 16, color: const Color(0xFF2563EB)),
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

String _formatEta(int totalMinutes) {
  if (totalMinutes < 60) {
    return '$totalMinutes min';
  }
  final int hours = totalMinutes ~/ 60;
  final int mins = totalMinutes % 60;
  return mins == 0 ? '$hours hr' : '${hours}h ${mins}m';
}

String _capitalize(String raw) {
  if (raw.isEmpty) return raw;
  return '${raw[0].toUpperCase()}${raw.substring(1)}';
}
