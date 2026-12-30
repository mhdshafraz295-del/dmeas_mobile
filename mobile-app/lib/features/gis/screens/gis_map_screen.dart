import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:dmeas_mobile/core/services/location_helper.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/gis/models/gis_models.dart';
import 'package:dmeas_mobile/features/gis/services/http_gis_service.dart';
import 'package:dmeas_mobile/features/incidents/models/incident.dart';
import 'package:dmeas_mobile/features/incidents/services/http_incident_service.dart';
import 'package:dmeas_mobile/features/incidents/widgets/incident_live_map.dart';

const String _gisTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

class GisMapScreen extends StatefulWidget {
  const GisMapScreen({
    super.key,
    required this.incidentService,
    required this.gisService,
    this.allowLocationHistory = false,
  });

  final IncidentService incidentService;
  final GisDataService gisService;
  final bool allowLocationHistory;

  @override
  State<GisMapScreen> createState() => _GisMapScreenState();
}

class _GisMapScreenState extends State<GisMapScreen> {
  final MapController _mapController = MapController();
  Timer? _refreshTimer;
  bool _loading = true;
  bool _history = false;
  bool _showIncidents = true;
  bool _showZones = true;
  bool _showPlaces = true;
  bool _showResponders = true;
  bool _busyLocation = false;
  String? _error;
  String _search = '';
  String _districtFilter = '';
  String _category = 'all';
  String _severity = 'all';
  String _status = 'all';
  DateTime? _from;
  DateTime? _to;
  LatLng? _myPosition;
  IncidentReport? _selected;
  RoadRouteResult? _route;
  List<IncidentReport> _incidents = <IncidentReport>[];
  List<GisZone> _zones = <GisZone>[];
  List<GisPlace> _places = <GisPlace>[];
  List<GisLocationUpdate> _locations = <GisLocationUpdate>[];
  List<GisZoneEvent> _events = <GisZoneEvent>[];

  @override
  void initState() {
    super.initState();
    _load();
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _load(silent: true),
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && mounted)
      setState(() {
        _loading = true;
        _error = null;
      });
    final List<ServiceResult<Object?>>
    results = await Future.wait<ServiceResult<Object?>>(
      <Future<ServiceResult<Object?>>>[
        widget.incidentService
            .fetchIncidents(
              limit: 100,
              lat: _myPosition?.latitude,
              lng: _myPosition?.longitude,
            )
            .then(
              (r) => ServiceResult<Object?>.success(
                message: r.message,
                data: r.data,
              ),
            ),
        widget.gisService.fetchZones().then(
          (r) =>
              ServiceResult<Object?>.success(message: r.message, data: r.data),
        ),
        widget.gisService.fetchPlaces().then(
          (r) =>
              ServiceResult<Object?>.success(message: r.message, data: r.data),
        ),
        if (widget.allowLocationHistory)
          widget.gisService
              .fetchLocationUpdates(history: _history, from: _from, to: _to)
              .then(
                (r) => ServiceResult<Object?>.success(
                  message: r.message,
                  data: r.data,
                ),
              ),
        if (widget.allowLocationHistory)
          widget.gisService
              .fetchZoneEvents(from: _from, to: _to)
              .then(
                (r) => ServiceResult<Object?>.success(
                  message: r.message,
                  data: r.data,
                ),
              ),
      ],
    );
    if (!mounted) return;
    final IncidentListResponse? incidentData =
        results[0].data as IncidentListResponse?;
    final List<GisZone>? zoneData = results[1].data as List<GisZone>?;
    final List<GisPlace>? placeData = results[2].data as List<GisPlace>?;
    setState(() {
      _loading = false;
      if (incidentData != null) _incidents = incidentData.items;
      if (zoneData != null) _zones = zoneData;
      if (placeData != null) _places = placeData;
      if (widget.allowLocationHistory && results.length > 3)
        _locations =
            results[3].data as List<GisLocationUpdate>? ??
            <GisLocationUpdate>[];
      if (widget.allowLocationHistory && results.length > 4)
        _events = results[4].data as List<GisZoneEvent>? ?? <GisZoneEvent>[];
      final String? failure = results
          .take(3)
          .where((r) => r.data == null)
          .map((r) => r.message)
          .firstOrNull;
      _error = failure;
    });
  }

  List<IncidentReport> get _visibleIncidents => _incidents
      .where(
        (r) =>
            (_category == 'all' || r.disasterType == _category) &&
            (_districtFilter.isEmpty || r.district == _districtFilter) &&
            (_severity == 'all' || r.severity == _severity) &&
            (_status == 'all' || r.status == _status) &&
            (_search.isEmpty ||
                r.id.toString().contains(_search) ||
                r.locationText.toLowerCase().contains(_search.toLowerCase()) ||
                r.district.toLowerCase().contains(_search.toLowerCase())),
      )
      .toList(growable: false);

  Future<void> _locate() async {
    if (_busyLocation) return;
    setState(() => _busyLocation = true);
    String? message;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        message = 'Turn on device location to use your current position.';
      } else {
        LocationPermission permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied)
          permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied ||
            permission == LocationPermission.deniedForever) {
          message = permission == LocationPermission.deniedForever
              ? 'Location permission is blocked in device settings.'
              : 'Location permission was denied.';
        } else {
          final Position p = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              timeLimit: Duration(seconds: 10),
            ),
          );
          _myPosition = LatLng(p.latitude, p.longitude);
          _mapController.move(_myPosition!, 15.5);
        }
      }
    } on TimeoutException {
      message = 'GPS did not return a position in time. Try again outdoors.';
    } catch (_) {
      message =
          'Current location is unavailable. Check GPS and permission settings.';
    }
    if (!mounted) return;
    setState(() => _busyLocation = false);
    if (_myPosition != null) {
      await _load(silent: true);
      if (_selected != null) unawaited(_selectIncident(_selected!));
    }
    if (message != null && mounted)
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _setDate(bool isFrom) async {
    final DateTime now = DateTime.now();
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: isFrom ? (_from ?? now) : (_to ?? now),
      firstDate: DateTime(2020),
      lastDate: now,
    );
    if (picked == null) return;
    setState(
      () => isFrom
          ? _from = picked
          : _to = picked.add(
              const Duration(hours: 23, minutes: 59, seconds: 59),
            ),
    );
    await _load();
  }

  double _distanceKm(IncidentReport item) {
    if (_myPosition == null || item.latitude == null || item.longitude == null)
      return double.infinity;
    return LocationHelper.haversineDistanceKm(
      _myPosition!.latitude,
      _myPosition!.longitude,
      item.latitude!,
      item.longitude!,
    );
  }

  Color _severityColor(String value) => switch (value.toLowerCase()) {
    'critical' => const Color(0xFFEF4444),
    'high' => const Color(0xFFF97316),
    'medium' || 'moderate' => const Color(0xFFF0B429),
    'low' => const Color(0xFF10B981),
    _ => const Color(0xFF60A5FA),
  };

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final List<IncidentReport> incidents = _visibleIncidents;
    final List<IncidentReport> mapped = incidents
        .where((r) => r.latitude != null && r.longitude != null)
        .toList(growable: false);
    final int active = _incidents.where((r) => r.isActive).length;
    final int nearby = _myPosition == null
        ? 0
        : mapped.where((r) => _distanceKm(r) <= 5).length;
    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('GIS Command'),
            Text(
              'Live incident and safe location map',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w400),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Current location',
            onPressed: _busyLocation ? null : _locate,
            icon: _busyLocation
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.my_location_rounded),
          ),
          IconButton(
            tooltip: 'Refresh GIS data',
            onPressed: _loading ? null : () => _load(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          _summary(theme, active, mapped.length, nearby),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.sm,
            ),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: 'Search incident ID or location',
                isDense: true,
                filled: true,
                fillColor: scheme.surfaceContainerHighest,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: (v) => setState(() => _search = v),
            ),
          ),
          _filterBar(theme),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: MaterialBanner(
                content: Text(_error!),
                actions: <Widget>[
                  TextButton(
                    onPressed: () => _load(),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: Stack(
              children: <Widget>[
                FlutterMap(
                  mapController: _mapController,
                  options: const MapOptions(
                    initialCenter: LatLng(7.8731, 80.7718),
                    initialZoom: 7.5,
                    minZoom: 5,
                    maxZoom: 18,
                  ),
                  children: <Widget>[
                    TileLayer(
                      urlTemplate: _gisTileUrl,
                      userAgentPackageName: 'com.example.dmeas_mobile',
                    ),
                    if (_showZones)
                      CircleLayer(
                        circles: _zones
                            .where(
                              (z) =>
                                  z.shapeType == 'circle' &&
                                  z.centerLatitude != null &&
                                  z.centerLongitude != null,
                            )
                            .map(
                              (z) => CircleMarker(
                                point: LatLng(
                                  z.centerLatitude!,
                                  z.centerLongitude!,
                                ),
                                radius: z.radiusMeters ?? 0,
                                useRadiusInMeter: true,
                                color:
                                    (z.zoneType == 'restricted'
                                            ? const Color(0xFFFF5A6C)
                                            : const Color(0xFFF3A43B))
                                        .withValues(alpha: 0.13),
                                borderColor: z.zoneType == 'restricted'
                                    ? const Color(0xFFFF5A6C)
                                    : const Color(0xFFF3A43B),
                                borderStrokeWidth: 1.7,
                              ),
                            )
                            .toList(),
                      ),
                    if (_showZones)
                      PolygonLayer(
                        polygons: _zones
                            .where(
                              (z) =>
                                  z.shapeType == 'polygon' &&
                                  z.polygonCoordinates.length >= 3,
                            )
                            .map(
                              (z) => Polygon(
                                points: z.polygonCoordinates
                                    .map((p) => LatLng(p.$1, p.$2))
                                    .toList(),
                                color:
                                    (z.zoneType == 'restricted'
                                            ? const Color(0xFFFF5A6C)
                                            : const Color(0xFFF3A43B))
                                        .withValues(alpha: 0.14),
                                borderColor: z.zoneType == 'restricted'
                                    ? const Color(0xFFFF5A6C)
                                    : const Color(0xFFF3A43B),
                                borderStrokeWidth: 2,
                                label: z.name,
                              ),
                            )
                            .toList(),
                      ),
                    if (_showIncidents)
                      MarkerLayer(
                        markers: mapped
                            .map(
                              (r) => Marker(
                                point: LatLng(r.latitude!, r.longitude!),
                                width: 40,
                                height: 44,
                                child: _IncidentMapMarker(
                                  color: _severityColor(r.severity),
                                  selected: _selected?.id == r.id,
                                  onTap: () => _selectIncident(r),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    if (_showPlaces)
                      MarkerLayer(
                        markers: _places
                            .map(
                              (p) => Marker(
                                point: LatLng(p.latitude, p.longitude),
                                width: 37,
                                height: 37,
                                child: _PlaceMapMarker(
                                  type: p.placeType,
                                  onTap: () => _showPlace(p),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    if (_showResponders && widget.allowLocationHistory)
                      MarkerLayer(
                        markers: _locations
                            .map(
                              (l) => Marker(
                                point: LatLng(l.latitude, l.longitude),
                                width: 36,
                                height: 36,
                                child: _ResponderMapMarker(
                                  label: l.teamName ?? l.userName,
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    if (_history && _showResponders)
                      PolylineLayer(polylines: _historyPolylines()),
                    if (_route != null && _route!.points.length > 1)
                      PolylineLayer(
                        polylines: <Polyline>[
                          Polyline(
                            points: _route!.points,
                            color: const Color(0xFF38BDF8),
                            strokeWidth: 4,
                          ),
                        ],
                      ),
                    if (_myPosition != null)
                      MarkerLayer(
                        markers: <Marker>[
                          Marker(
                            point: _myPosition!,
                            width: 30,
                            height: 30,
                            child: const _MyPositionMarker(),
                          ),
                        ],
                      ),
                  ],
                ),
                Positioned(
                  top: AppSpacing.sm,
                  left: AppSpacing.sm,
                  child: _mapLayersButton(theme),
                ),
                if (_loading)
                  Positioned(
                    top: 12,
                    right: 12,
                    child: SizedBox(
                      width: 21,
                      height: 21,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                if (_selected != null)
                  Positioned(
                    left: AppSpacing.sm,
                    right: AppSpacing.sm,
                    bottom: AppSpacing.sm,
                    child: _incidentCard(theme, _selected!),
                  ),
              ],
            ),
          ),
          if (widget.allowLocationHistory && _history) _historyPanel(theme),
        ],
      ),
    );
  }

  Widget _summary(ThemeData theme, int active, int mapped, int nearby) {
    final ColorScheme scheme = theme.colorScheme;
    final double cardWidth = ((MediaQuery.sizeOf(context).width - 64) / 5)
        .clamp(150.0, 340.0)
        .toDouble();
    return SizedBox(
      height: 112,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: 8,
        ),
        children: <Widget>[
          _StatCard(
            label: 'Active incidents',
            value: '$active',
            icon: Icons.warning_amber_rounded,
            color: const Color(0xFFF97316),
            scheme: scheme,
            width: cardWidth,
          ),
          _StatCard(
            label: 'Mapped incidents',
            value: '$mapped',
            icon: Icons.location_on_outlined,
            color: const Color(0xFF38BDF8),
            scheme: scheme,
            width: cardWidth,
          ),
          _StatCard(
            label: 'Nearby · 5 km',
            value: '$nearby',
            icon: Icons.near_me_outlined,
            color: const Color(0xFF34D399),
            scheme: scheme,
            width: cardWidth,
          ),
          _StatCard(
            label: 'Safe places',
            value: '${_places.length}',
            icon: Icons.health_and_safety_outlined,
            color: const Color(0xFFA78BFA),
            scheme: scheme,
            width: cardWidth,
          ),
          _StatCard(
            label: 'Emergency zones',
            value: '${_zones.where((z) => z.zoneType == 'emergency').length}',
            icon: Icons.shield_outlined,
            color: const Color(0xFFFBBF24),
            scheme: scheme,
            width: cardWidth,
          ),
        ],
      ),
    );
  }

  Widget _filterBar(ThemeData theme) => SizedBox(
    height: 42,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      children: <Widget>[
        _choice(
          'Type',
          _category,
          theme,
          () async => _pickFilter('Category', _category, <String>[
            'all',
            ..._incidents.map((r) => r.disasterType).toSet().toList(),
          ], (v) => setState(() => _category = v)),
        ),
        _choice(
          'District',
          '${_districtFilter.isEmpty ? 'all' : _districtFilter}',
          theme,
          () async => _pickFilter(
            'District',
            _districtFilter.isEmpty ? 'all' : _districtFilter,
            <String>[
              'all',
              ..._incidents.map((r) => r.district).toSet().toList(),
            ],
            (v) => setState(() => _districtFilter = v == 'all' ? '' : v),
          ),
        ),
        _choice(
          'Severity',
          _severity,
          theme,
          () async => _pickFilter('Severity', _severity, const <String>[
            'all',
            'critical',
            'high',
            'medium',
            'moderate',
            'low',
          ], (v) => setState(() => _severity = v)),
        ),
        _choice(
          'Status',
          _status,
          theme,
          () async => _pickFilter('Status', _status, const <String>[
            'all',
            'pending',
            'verified',
            'dispatched',
            'resolved',
            'rejected',
          ], (v) => setState(() => _status = v)),
        ),
        if (widget.allowLocationHistory)
          _choice('History', _history ? 'On' : 'Off', theme, () async {
            setState(() => _history = !_history);
            await _load();
          }),
      ],
    ),
  );

  Widget _choice(
    String title,
    String value,
    ThemeData theme,
    VoidCallback onTap,
  ) => Padding(
    padding: const EdgeInsets.only(right: 7),
    child: ActionChip(
      label: Text('$title · $value', style: const TextStyle(fontSize: 11)),
      avatar: const Icon(Icons.tune_rounded, size: 14),
      onPressed: onTap,
    ),
  );
  Future<void> _pickFilter(
    String title,
    String current,
    List<String> options,
    ValueChanged<String> changed,
  ) async {
    final String? value = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: <Widget>[
            for (final String option in options)
              ListTile(
                title: Text(option == 'all' ? 'All $title' : option),
                trailing: current == option
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.pop(context, option),
              ),
          ],
        ),
      ),
    );
    if (value != null) changed(value);
  }

  Widget _mapLayersButton(ThemeData theme) => Material(
    elevation: 8,
    color: theme.colorScheme.surface.withValues(alpha: 0.94),
    borderRadius: BorderRadius.circular(13),
    child: IconButton(
      tooltip: 'Map layers and history',
      onPressed: () => _showLayers(theme),
      icon: const Icon(Icons.layers_rounded),
    ),
  );
  Future<void> _showLayers(ThemeData theme) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: theme.colorScheme.surface,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('Map layers', style: theme.textTheme.titleLarge),
                SwitchListTile(
                  title: const Text('Incidents'),
                  value: _showIncidents,
                  onChanged: (v) {
                    setState(() => _showIncidents = v);
                    update(() {});
                  },
                ),
                SwitchListTile(
                  title: const Text('Emergency and restricted zones'),
                  value: _showZones,
                  onChanged: (v) {
                    setState(() => _showZones = v);
                    update(() {});
                  },
                ),
                SwitchListTile(
                  title: const Text('Shelters, hospitals, safe points'),
                  value: _showPlaces,
                  onChanged: (v) {
                    setState(() => _showPlaces = v);
                    update(() {});
                  },
                ),
                if (widget.allowLocationHistory)
                  SwitchListTile(
                    title: const Text('Officer and response team locations'),
                    subtitle: const Text(
                      'Only locations currently shared or included in the selected history period',
                    ),
                    value: _showResponders,
                    onChanged: (v) {
                      setState(() => _showResponders = v);
                      update(() {});
                    },
                  ),
                if (widget.allowLocationHistory)
                  ListTile(
                    leading: const Icon(Icons.history_rounded),
                    title: const Text('Location and geofence history'),
                    subtitle: Text(
                      '${_from?.toLocal().toString().split(' ').first ?? 'Any date'} to ${_to?.toLocal().toString().split(' ').first ?? 'Today'}',
                    ),
                    onTap: () async {
                      Navigator.pop(context);
                      await _showHistoryRange();
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showHistoryRange() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.calendar_today),
              title: Text(
                'From: ${_from?.toLocal().toString().split(' ').first ?? 'Any date'}',
              ),
              onTap: () => _setDate(true),
            ),
            ListTile(
              leading: const Icon(Icons.event),
              title: Text(
                'To: ${_to?.toLocal().toString().split(' ').first ?? 'Today'}',
              ),
              onTap: () => _setDate(false),
            ),
            ListTile(
              leading: const Icon(Icons.manage_history),
              title: Text('${_events.length} geofence events'),
              onTap: () => _showEvents(),
            ),
            TextButton(
              onPressed: () {
                setState(() {
                  _from = null;
                  _to = null;
                });
                Navigator.pop(context);
                _load();
              },
              child: const Text('Clear date range'),
            ),
          ],
        ),
      ),
    );
  }

  void _showEvents() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(12),
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                'Geofence activity',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            if (_events.isEmpty)
              const ListTile(
                title: Text('No zone entry or exit events in this date range.'),
              ),
            for (final GisZoneEvent e in _events)
              ListTile(
                leading: Icon(
                  e.eventType == 'entered'
                      ? Icons.login_rounded
                      : Icons.logout_rounded,
                  color: e.eventType == 'entered' ? Colors.orange : Colors.blue,
                ),
                title: Text('${e.teamName ?? e.userName} · ${e.eventType}'),
                subtitle: Text('${e.zoneName} · ${e.occurredAt.toLocal()}'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _selectIncident(IncidentReport report) async {
    setState(() {
      _selected = report;
      _route = null;
    });
    if (report.latitude == null || report.longitude == null) return;
    _mapController.move(LatLng(report.latitude!, report.longitude!), 14.5);
    final LatLng? origin =
        _myPosition ??
        (_locations.isNotEmpty
            ? LatLng(_locations.first.latitude, _locations.first.longitude)
            : null);
    if (origin == null) return;
    final RoadRouteResult? route = await fetchOsrmDrivingRoute(
      startLat: origin.latitude,
      startLng: origin.longitude,
      endLat: report.latitude!,
      endLng: report.longitude!,
    );
    if (mounted) setState(() => _route = route);
  }

  void _showPlace(GisPlace place) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(place.name, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(
                '${place.placeType.replaceAll('_', ' ').toUpperCase()} · ${place.district}',
              ),
              if (place.address != null) Text(place.address!),
              if (place.contactName != null)
                Text('Contact: ${place.contactName}'),
              if (place.contactPhone != null)
                Text('Phone: ${place.contactPhone}'),
              if (place.contactEmail != null)
                Text('Email: ${place.contactEmail}'),
              if (place.notes != null) Text(place.notes!),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: () => _mapController.move(
                  LatLng(place.latitude, place.longitude),
                  15,
                ),
                icon: const Icon(Icons.center_focus_strong),
                label: const Text('Show on map'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _incidentCard(ThemeData theme, IncidentReport item) {
    final double distance = _distanceKm(item);
    final bool inZone =
        item.latitude != null &&
        item.longitude != null &&
        _zones.any((z) => _contains(z, item.latitude!, item.longitude!));
    return Card(
      elevation: 12,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(19),
        side: BorderSide(
          color: theme.colorScheme.primary.withValues(alpha: 0.22),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '#${item.id} · ${item.disasterType}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _selected = null),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            Text(
              '${item.severity.toUpperCase()} · ${item.status.toUpperCase()} · ${item.district}',
              style: theme.textTheme.labelMedium,
            ),
            Text(
              item.locationText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Wrap(
              spacing: 6,
              children: <Widget>[
                if (distance.isFinite)
                  Chip(
                    avatar: const Icon(Icons.near_me, size: 14),
                    label: Text('${distance.toStringAsFixed(1)} km'),
                  ),
                if (inZone)
                  const Chip(
                    avatar: Icon(Icons.shield_outlined, size: 14),
                    label: Text('Inside zone'),
                  ),
                if (item.latitude == null)
                  const Chip(label: Text('No GPS coordinates')),
              ],
            ),
            if (_route != null)
              Text(
                'Road route · ${_route!.distanceKm.toStringAsFixed(1)} km · ${_route!.durationMin} min',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: const Color(0xFF0284C7),
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Polyline> _historyPolylines() {
    final Map<String, List<GisLocationUpdate>> grouped =
        <String, List<GisLocationUpdate>>{};
    for (final GisLocationUpdate update in _locations) {
      final String key = update.responseTeamId != null
          ? 'team:${update.responseTeamId}'
          : 'user:${update.userId ?? update.userName}';
      grouped.putIfAbsent(key, () => <GisLocationUpdate>[]).add(update);
    }
    return grouped.values.where((rows) => rows.length > 1).map((rows) {
      rows.sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
      return Polyline(
        points: rows.map((p) => LatLng(p.latitude, p.longitude)).toList(),
        color: const Color(0xFF35C8E8).withValues(alpha: 0.8),
        strokeWidth: 3,
      );
    }).toList();
  }

  Widget _historyPanel(ThemeData theme) {
    return SizedBox(
      height: 154,
      child: Material(
        color: theme.colorScheme.surface,
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Text(
                'Location history',
                style: theme.textTheme.titleSmall,
              ),
            ),
            if (_locations.isEmpty)
              const ListTile(
                dense: true,
                leading: Icon(Icons.location_off_outlined),
                title: Text('No authorized location updates in this period.'),
              ),
            for (final GisLocationUpdate location in _locations.take(30))
              ListTile(
                dense: true,
                leading: const Icon(Icons.location_on_outlined),
                title: Text(location.teamName ?? location.userName),
                subtitle: Text(
                  '${location.recordedAt.toLocal()} · ${location.latitude.toStringAsFixed(5)}, ${location.longitude.toStringAsFixed(5)}',
                ),
                onTap: () => _mapController.move(
                  LatLng(location.latitude, location.longitude),
                  14,
                ),
              ),
          ],
        ),
      ),
    );
  }

  bool _contains(GisZone zone, double lat, double lng) {
    if (zone.shapeType == 'circle' &&
        zone.centerLatitude != null &&
        zone.centerLongitude != null) {
      const double rad = math.pi / 180;
      final double dLat = (lat - zone.centerLatitude!) * rad,
          dLng = (lng - zone.centerLongitude!) * rad;
      final double a =
          math.sin(dLat / 2) * math.sin(dLat / 2) +
          math.cos(zone.centerLatitude! * rad) *
              math.cos(lat * rad) *
              math.sin(dLng / 2) *
              math.sin(dLng / 2);
      return 6371000 * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a)) <=
          (zone.radiusMeters ?? 0);
    }
    final List<(double, double)> points = zone.polygonCoordinates;
    if (points.length < 3) return false;
    bool inside = false;
    for (int i = 0, j = points.length - 1; i < points.length; j = i++) {
      final (double yi, double xi) = points[i];
      final (double yj, double xj) = points[j];
      if ((yi > lat) != (yj > lat) &&
          lng < (xj - xi) * (lat - yi) / (yj - yi) + xi)
        inside = !inside;
    }
    return inside;
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.scheme,
    required this.width,
  });
  final String label, value;
  final IconData icon;
  final Color color;
  final ColorScheme scheme;
  final double width;
  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: 88,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(15),
      border: Border.all(color: color.withValues(alpha: 0.25)),
      boxShadow: <BoxShadow>[
        BoxShadow(
          color: color.withValues(alpha: 0.08),
          blurRadius: 16,
          offset: const Offset(0, 5),
        ),
      ],
    ),
    child: Row(
      children: <Widget>[
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
              ),
              Text(
                label,
                softWrap: true,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 11),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _IncidentMapMarker extends StatelessWidget {
  const _IncidentMapMarker({
    required this.color,
    required this.selected,
    required this.onTap,
  });
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: selected ? 38 : 32,
      height: selected ? 38 : 32,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: Colors.white, width: selected ? 3 : 2),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: color.withValues(alpha: 0.42),
            blurRadius: selected ? 18 : 10,
          ),
        ],
      ),
      child: const Icon(Icons.warning_rounded, color: Colors.white, size: 18),
    ),
  );
}

class _PlaceMapMarker extends StatelessWidget {
  const _PlaceMapMarker({required this.type, required this.onTap});
  final String type;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final IconData icon = type == 'hospital'
        ? Icons.local_hospital_rounded
        : type == 'shelter'
        ? Icons.house_siding_rounded
        : Icons.health_and_safety_rounded;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF7C6EE6),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: const Color(0xFF7C6EE6).withValues(alpha: 0.4),
              blurRadius: 12,
            ),
          ],
        ),
        child: Icon(icon, color: Colors.white, size: 18),
      ),
    );
  }
}

class _ResponderMapMarker extends StatelessWidget {
  const _ResponderMapMarker({required this.label});
  final String label;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Container(
      decoration: BoxDecoration(
        color: const Color(0xFF14B8A6),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: const Icon(
        Icons.local_police_rounded,
        color: Colors.white,
        size: 18,
      ),
    ),
  );
}

class _MyPositionMarker extends StatelessWidget {
  const _MyPositionMarker();

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: const Color(0xFF38BDF8).withValues(alpha: 0.22),
      shape: BoxShape.circle,
    ),
    padding: const EdgeInsets.all(5),
    child: Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0284C7),
        shape: BoxShape.circle,
      ),
      child: const Icon(Icons.my_location, color: Colors.white, size: 17),
    ),
  );
}
