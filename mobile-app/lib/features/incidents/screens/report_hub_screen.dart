import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:dmeas_mobile/core/constants/app_constants.dart';
import 'package:dmeas_mobile/core/services/location_helper.dart';
import 'package:dmeas_mobile/core/theme/app_colors.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_buttons.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_status_banner.dart';
import 'package:dmeas_mobile/features/incidents/models/incident.dart';
import 'package:dmeas_mobile/features/incidents/services/http_incident_service.dart';
import 'package:dmeas_mobile/features/incidents/widgets/incident_live_map.dart';

/// Civilian Incident Reporting Hub:
/// - `My Reports` live list with Post-Submit Dispatch Confirmation, Status Timeline,
///   Photo thumbnails, Responder Live Location, and periodic Reporter Live GPS updates.
/// - `New Report` with `HOLD 3s FOR SOS` strip, Auto GPS + Reverse Geocoding,
///   Optional Photo upload, and conditional `Road Blocked?` alternate route field.
class ReportHubScreen extends StatefulWidget {
  const ReportHubScreen({
    super.key,
    required this.incidentService,
    this.locationHelper = const LocationHelper(),
  });

  final IncidentService incidentService;
  final LocationHelper locationHelper;

  @override
  State<ReportHubScreen> createState() => _ReportHubScreenState();
}

class _ReportHubScreenState extends State<ReportHubScreen> {
  int _subTab = 0; // 0 = My Reports, 1 = New Report
  bool _isLoading = true;
  String? _errorMessage;
  StatusBannerTone _errorTone = StatusBannerTone.error;
  List<IncidentReport> _reports = <IncidentReport>[];
  CreateIncidentResponse? _lastDispatch;
  Timer? _liveTrackingTimer;

  @override
  void initState() {
    super.initState();
    _loadReports();
  }

  @override
  void dispose() {
    _liveTrackingTimer?.cancel();
    super.dispose();
  }

  void _syncLiveTrackingTimer() {
    final bool hasAnyActive = _reports.any((IncidentReport r) => r.isActive);
    if (!hasAnyActive) {
      _liveTrackingTimer?.cancel();
      _liveTrackingTimer = null;
      return;
    }
    if (_liveTrackingTimer != null && _liveTrackingTimer!.isActive) return;

    _liveTrackingTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _pollLiveUpdates(),
    );
  }

  Future<void> _pollLiveUpdates() async {
    final List<IncidentReport> liveReports = _reports
        .where((IncidentReport r) => r.liveTrackingActive && r.isActive)
        .toList();

    if (liveReports.isNotEmpty) {
      final ResolvedLocation? loc = await widget.locationHelper
          .fetchCurrentLocation(reverseGeocode: false);
      if (loc != null && mounted) {
        await widget.incidentService.updateUserLocation(
          latitude: loc.latitude,
          longitude: loc.longitude,
        );
        for (final IncidentReport r in liveReports) {
          await widget.incidentService.updateReporterLocation(
            incidentId: r.id,
            latitude: loc.latitude,
            longitude: loc.longitude,
          );
        }
      }
    }

    // Quietly refresh list so responder coordinates & status update live.
    final ServiceResult<IncidentListResponse> res = await widget.incidentService
        .fetchIncidents(limit: 50);
    if (!mounted) return;
    if (res.isSuccess && res.data != null) {
      setState(() {
        _reports = res.data!.items;
        if (_lastDispatch != null) {
          final IncidentReport? updated = _reports
              .where((IncidentReport r) => r.id == _lastDispatch!.incident.id)
              .firstOrNull;
          if (updated != null) {
            _lastDispatch = CreateIncidentResponse(
              incident: updated,
              matchedService: _lastDispatch!.matchedService,
              helpNearbyCount: _lastDispatch!.helpNearbyCount,
              routeAlertNearbyCount: _lastDispatch!.routeAlertNearbyCount,
              message: _lastDispatch!.message,
            );
          }
        }
      });
      _syncLiveTrackingTimer();
    }
  }

  Future<void> _loadReports() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final ServiceResult<IncidentListResponse> res = await widget.incidentService
        .fetchIncidents(limit: 50);

    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (res.isSuccess && res.data != null) {
        _reports = res.data!.items;
        _errorMessage = null;
      } else {
        _errorMessage = res.message;
        _errorTone = res.isUnavailable
            ? StatusBannerTone.warning
            : StatusBannerTone.error;
      }
    });
    _syncLiveTrackingTimer();
  }

  void _onReportSubmitted(CreateIncidentResponse dispatch) {
    setState(() {
      _lastDispatch = dispatch;
      _reports = <IncidentReport>[dispatch.incident, ..._reports];
      _subTab = 0;
    });
    _syncLiveTrackingTimer();
  }

  Future<void> _confirmAndDeleteReport(IncidentReport report) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Delete Report?'),
          content: const Text('This will permanently remove this report.'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
                minimumSize: const Size(84, 40),
              ),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    final ServiceResult<void> res = await widget.incidentService.deleteIncident(
      report.id,
    );
    if (!mounted) return;

    if (res.isSuccess) {
      setState(() {
        _reports = _reports
            .where((IncidentReport r) => r.id != report.id)
            .toList();
        if (_lastDispatch?.incident.id == report.id) {
          _lastDispatch = null;
        }
      });
      _syncLiveTrackingTimer();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Report deleted')));
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(res.message)));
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

    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: const Text('Report'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: borderColor),
        ),
        actions: <Widget>[
          if (_subTab == 0)
            IconButton(
              tooltip: 'Refresh reports',
              onPressed: _isLoading ? null : _loadReports,
              icon: _isLoading
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: <Widget>[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: colorScheme.surface,
                border: Border(bottom: BorderSide(color: borderColor)),
              ),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: _SubTabButton(
                        label: 'My Reports',
                        selected: _subTab == 0,
                        onTap: () => setState(() => _subTab = 0),
                      ),
                    ),
                    Expanded(
                      child: _SubTabButton(
                        label: 'New Report',
                        selected: _subTab == 1,
                        onTap: () => setState(() => _subTab = 1),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: _subTab == 0
                  ? _buildMyReports(context)
                  : ReportIncidentForm(
                      incidentService: widget.incidentService,
                      locationHelper: widget.locationHelper,
                      onSubmitted: _onReportSubmitted,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMyReports(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;

    if (_isLoading && _reports.isEmpty) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.5));
    }

    if (_errorMessage != null && _reports.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: <Widget>[
          const SizedBox(height: AppSpacing.xl),
          DmeasStatusBanner(message: _errorMessage!, tone: _errorTone),
          const SizedBox(height: AppSpacing.md),
          Center(
            child: OutlinedButton.icon(
              onPressed: _loadReports,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Retry'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(140, 44),
              ),
            ),
          ),
        ],
      );
    }

    if (_reports.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadReports,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppSpacing.xl),
          children: <Widget>[
            const SizedBox(height: 56),
            Icon(
              Icons.report_gmailerrorred_outlined,
              size: 44,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'No reports yet',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Center(
              child: FilledButton.icon(
                onPressed: () => setState(() => _subTab = 1),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('New Report'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(168, 44),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final int headerOffset = _lastDispatch != null ? 1 : 0;

    return RefreshIndicator(
      onRefresh: _loadReports,
      color: colorScheme.primary,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.md),
        itemCount: _reports.length + headerOffset,
        separatorBuilder: (BuildContext _, int _) =>
            const SizedBox(height: AppSpacing.sm),
        itemBuilder: (BuildContext context, int index) {
          if (_lastDispatch != null && index == 0) {
            return _DispatchConfirmationCard(
              dispatch: _lastDispatch!,
              incidentService: widget.incidentService,
              onDismiss: () => setState(() => _lastDispatch = null),
            );
          }
          final int reportIndex = index - headerOffset;
          final IncidentReport report = _reports[reportIndex];
          return _IncidentReportCard(
            report: report,
            incidentService: widget.incidentService,
            photoUrl: widget.incidentService.resolvePhotoUrl(report.photoUrl),
            initiallyExpanded: reportIndex == 0 && _lastDispatch == null,
            onDelete: () => _confirmAndDeleteReport(report),
          );
        },
      ),
    );
  }
}

/// Clean `New Report` form featuring the `HOLD 3s FOR SOS` strip, Auto GPS,
/// Optional Photo picker, and conditional `Road Blocked?` alternate route.
class ReportIncidentForm extends StatefulWidget {
  const ReportIncidentForm({
    super.key,
    required this.incidentService,
    required this.onSubmitted,
    this.locationHelper = const LocationHelper(),
  });

  final IncidentService incidentService;
  final ValueChanged<CreateIncidentResponse> onSubmitted;
  final LocationHelper locationHelper;

  @override
  State<ReportIncidentForm> createState() => _ReportIncidentFormState();
}

class _ReportIncidentFormState extends State<ReportIncidentForm>
    with SingleTickerProviderStateMixin {
  static const List<(String, String, IconData)> _disasterTypes =
      <(String, String, IconData)>[
        ('medical', 'Ambulance', Icons.medical_services_outlined),
        ('accident', 'Police', Icons.local_police_outlined),
        ('fire', 'Fire', Icons.local_fire_department_rounded),
        ('flood', 'DMC · Flood', Icons.water_rounded),
        ('landslide', 'Landslide', Icons.landscape_rounded),
        ('cyclone', 'Cyclone', Icons.cyclone_rounded),
        ('tsunami', 'Tsunami', Icons.tsunami_rounded),
        ('other', 'Other', Icons.warning_amber_rounded),
      ];

  static const List<(String, String)> _sosPresets = <(String, String)>[
    ('medical', 'Ambulance'),
    ('accident', 'Police'),
    ('fire', 'Fire'),
    ('flood', 'DMC'),
  ];

  static const List<(String, String, Color)> _severities =
      <(String, String, Color)>[
        ('critical', 'Critical', Color(0xFFDC2626)),
        ('high', 'High', Color(0xFFEA580C)),
        ('moderate', 'Moderate', Color(0xFFD97706)),
        ('low', 'Low', Color(0xFF0284C7)),
      ];

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _locationController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _routeNoteController = TextEditingController();
  final ImagePicker _imagePicker = ImagePicker();

  late final AnimationController _sosController;
  String _sosType = 'medical';
  bool _isSendingSos = false;

  String _disasterType = 'medical';
  String _severity = 'high';
  String? _district;
  String? _districtError;

  bool _isFetchingGps = false;
  ResolvedLocation? _resolvedLocation;

  Timer? _placeSearchDebounce;
  bool _isSearchingPlaces = false;
  List<PlaceSuggestion> _placeSuggestions = <PlaceSuggestion>[];

  bool _roadBlocked = false;

  Uint8List? _photoBytes;
  String? _photoFilename;
  String? _photoMimeType;

  bool _isSubmitting = false;
  String? _errorMessage;
  StatusBannerTone _errorTone = StatusBannerTone.error;

  @override
  void initState() {
    super.initState();
    _sosController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..addStatusListener((AnimationStatus status) {
        if (status == AnimationStatus.completed) {
          _triggerSos();
        }
      });
    _refreshGps(autoFill: true);
  }

  @override
  void dispose() {
    _placeSearchDebounce?.cancel();
    _sosController.dispose();
    _locationController.dispose();
    _descriptionController.dispose();
    _routeNoteController.dispose();
    super.dispose();
  }

  void _onLocationQueryChanged(String value) {
    _placeSearchDebounce?.cancel();
    final String trimmed = value.trim();
    if (trimmed.length < 3) {
      if (_placeSuggestions.isNotEmpty || _isSearchingPlaces) {
        setState(() {
          _placeSuggestions = <PlaceSuggestion>[];
          _isSearchingPlaces = false;
        });
      }
      return;
    }

    _placeSearchDebounce = Timer(const Duration(milliseconds: 420), () async {
      if (!mounted) return;
      setState(() => _isSearchingPlaces = true);
      final List<PlaceSuggestion> hits = await widget.locationHelper
          .searchSriLankaPlaces(trimmed);
      if (!mounted) return;
      setState(() {
        _isSearchingPlaces = false;
        _placeSuggestions = hits;
      });
    });
  }

  void _selectPlaceSuggestion(PlaceSuggestion suggestion) {
    setState(() {
      _locationController.text = suggestion.shortLabel;
      _district = suggestion.district;
      _districtError = null;
      _resolvedLocation = ResolvedLocation(
        latitude: suggestion.latitude,
        longitude: suggestion.longitude,
        matchedDistrict: suggestion.district,
        suggestedLandmark: suggestion.shortLabel,
      );
      _placeSuggestions = <PlaceSuggestion>[];
    });
    FocusScope.of(context).unfocus();
  }

  Future<void> _refreshGps({bool autoFill = false}) async {
    if (_isFetchingGps) return;
    setState(() => _isFetchingGps = true);

    final ResolvedLocation? loc = await widget.locationHelper
        .fetchCurrentLocation(reverseGeocode: true);

    if (!mounted) return;
    setState(() {
      _isFetchingGps = false;
      if (loc != null) {
        _resolvedLocation = loc;
        if ((autoFill || _district == null) && loc.matchedDistrict != null) {
          _district = loc.matchedDistrict;
          _districtError = null;
        }
        if ((autoFill || _locationController.text.trim().isEmpty) &&
            loc.suggestedLandmark != null &&
            loc.suggestedLandmark!.isNotEmpty) {
          _locationController.text = loc.suggestedLandmark!;
        }
      }
    });

    if (loc != null) {
      widget.incidentService.updateUserLocation(
        latitude: loc.latitude,
        longitude: loc.longitude,
      );
    }
  }

  void _startSosHold() {
    if (_isSendingSos || _isSubmitting) return;
    HapticFeedback.mediumImpact();
    setState(() => _errorMessage = null);
    _sosController.forward(from: 0);
  }

  void _cancelSosHold() {
    if (_sosController.status == AnimationStatus.forward) {
      _sosController.reset();
    }
  }

  Future<void> _triggerSos() async {
    if (_isSendingSos) return;
    HapticFeedback.heavyImpact();
    setState(() {
      _isSendingSos = true;
      _errorMessage = null;
    });

    final ResolvedLocation? freshLoc =
        await widget.locationHelper.fetchCurrentLocation(
          reverseGeocode: true,
        ) ??
        _resolvedLocation;

    final String resolvedDistrict = LocationHelper.safeDistrictName(
      freshLoc?.matchedDistrict ?? _district,
      latitude: freshLoc?.latitude,
      longitude: freshLoc?.longitude,
    );

    final String resolvedLocationLabel =
        freshLoc?.suggestedLandmark ??
        (freshLoc != null
            ? LocationHelper.formatCoordinates(
                freshLoc.latitude,
                freshLoc.longitude,
              )
            : resolvedDistrict);

    final ServiceResult<CreateIncidentResponse> res = await widget
        .incidentService
        .createIncident(
          CreateIncidentRequest(
            disasterType: _sosType,
            severity: 'critical',
            isSos: true,
            district: resolvedDistrict,
            locationText: resolvedLocationLabel,
            latitude: freshLoc?.latitude,
            longitude: freshLoc?.longitude,
          ),
        );

    if (!mounted) return;
    _sosController.reset();
    setState(() => _isSendingSos = false);

    if (res.isSuccess && res.data != null) {
      widget.onSubmitted(res.data!);
      return;
    }

    setState(() {
      _errorMessage = res.message;
      _errorTone = res.isUnavailable
          ? StatusBannerTone.warning
          : StatusBannerTone.error;
    });
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final XFile? file = await _imagePicker.pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 82,
      );
      if (file == null || !mounted) return;
      final Uint8List bytes = await file.readAsBytes();
      if (bytes.lengthInBytes > 5 * 1024 * 1024) {
        if (!mounted) return;
        setState(() {
          _errorMessage = 'Photo exceeds the 5 MB limit.';
          _errorTone = StatusBannerTone.error;
        });
        return;
      }
      final String name = file.name.isNotEmpty ? file.name : 'incident.jpg';
      final String lower = name.toLowerCase();
      final String mime = lower.endsWith('.png')
          ? 'image/png'
          : lower.endsWith('.webp')
          ? 'image/webp'
          : 'image/jpeg';

      if (!mounted) return;
      setState(() {
        _photoBytes = bytes;
        _photoFilename = name;
        _photoMimeType = mime;
        _errorMessage = null;
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Camera or gallery is unavailable on this device.'),
        ),
      );
    }
  }

  Future<void> _pickDistrict() async {
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext _) => _SingleDistrictPicker(selected: _district),
    );
    if (picked != null) {
      setState(() {
        _district = picked;
        _districtError = null;
      });
    }
  }

  Future<void> _handleSubmit() async {
    FocusScope.of(context).unfocus();
    final bool valid = _formKey.currentState?.validate() ?? false;
    if (_district == null || _district!.isEmpty) {
      setState(() => _districtError = 'Select your district');
      return;
    }
    if (!valid) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _districtError = null;
    });

    final ServiceResult<CreateIncidentResponse> res = await widget
        .incidentService
        .createIncident(
          CreateIncidentRequest(
            disasterType: _disasterType,
            severity: _severity,
            isSos: false,
            district: _district!,
            locationText: _locationController.text.trim(),
            description: _descriptionController.text.trim(),
            latitude: _resolvedLocation?.latitude,
            longitude: _resolvedLocation?.longitude,
            roadBlocked: _roadBlocked,
            suggestedRouteNote: _roadBlocked
                ? _routeNoteController.text.trim()
                : null,
            photoBytes: _photoBytes,
            photoFilename: _photoFilename,
            photoMimeType: _photoMimeType,
          ),
        );

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (res.isSuccess && res.data != null) {
      _locationController.clear();
      _descriptionController.clear();
      _routeNoteController.clear();
      setState(() {
        _photoBytes = null;
        _photoFilename = null;
        _photoMimeType = null;
        _roadBlocked = false;
      });
      widget.onSubmitted(res.data!);
      return;
    }

    setState(() {
      _errorMessage = res.message;
      _errorTone = res.isUnavailable
          ? StatusBannerTone.warning
          : StatusBannerTone.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;
    final bool busy = _isSubmitting || _isSendingSos;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (_errorMessage != null) ...<Widget>[
                  DmeasStatusBanner(message: _errorMessage!, tone: _errorTone),
                  const SizedBox(height: AppSpacing.md),
                ],

                // 1. Compact HOLD 3s FOR SOS Strip
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: const Color(0xFFDC2626).withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          for (final (String val, String label) in _sosPresets)
                            GestureDetector(
                              onTap: busy
                                  ? null
                                  : () => setState(() => _sosType = val),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: _sosType == val
                                      ? const Color(0xFFDC2626)
                                      : colorScheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  label,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: _sosType == val
                                        ? Colors.white
                                        : colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      GestureDetector(
                        onTapDown: (_) => _startSosHold(),
                        onTapUp: (_) => _cancelSosHold(),
                        onTapCancel: _cancelSosHold,
                        child: AnimatedBuilder(
                          animation: _sosController,
                          builder: (BuildContext context, Widget? _) {
                            final double progress = _sosController.value;
                            return ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Stack(
                                children: <Widget>[
                                  Container(
                                    height: 46,
                                    color: const Color(0xFFDC2626),
                                    alignment: Alignment.center,
                                    child: _isSendingSos
                                        ? const SizedBox(
                                            width: 20,
                                            height: 20,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2.2,
                                              color: Colors.white,
                                            ),
                                          )
                                        : Text(
                                            progress > 0
                                                ? 'HOLDING... ${((1 - progress) * 3).ceil()}s'
                                                : 'HOLD 3s FOR SOS',
                                            style: theme.textTheme.labelLarge
                                                ?.copyWith(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.w700,
                                                  letterSpacing: 0.4,
                                                ),
                                          ),
                                  ),
                                  if (progress > 0)
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: 0,
                                      child: LinearProgressIndicator(
                                        value: progress,
                                        minHeight: 4,
                                        backgroundColor: Colors.black26,
                                        valueColor:
                                            const AlwaysStoppedAnimation<Color>(
                                              Colors.white,
                                            ),
                                      ),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: AppSpacing.md),

                // 2. Service / Category Chips
                Text(
                  'Service & Category',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: <Widget>[
                    for (final (String val, String label, IconData icon)
                        in _disasterTypes)
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: busy
                            ? null
                            : () => setState(() => _disasterType = val),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: _disasterType == val
                                ? colorScheme.primary
                                : colorScheme.surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _disasterType == val
                                  ? colorScheme.primary
                                  : borderColor,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                icon,
                                size: 15,
                                color: _disasterType == val
                                    ? colorScheme.onPrimary
                                    : colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                label,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: _disasterType == val
                                      ? colorScheme.onPrimary
                                      : colorScheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),

                const SizedBox(height: AppSpacing.md),

                // Severity Chips
                Text(
                  'Severity',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: <Widget>[
                    for (final (String val, String label, Color dot)
                        in _severities)
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: busy
                            ? null
                            : () => setState(() => _severity = val),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: _severity == val
                                ? colorScheme.primary
                                : colorScheme.surface,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: _severity == val
                                  ? colorScheme.primary
                                  : borderColor,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: dot,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                label,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: _severity == val
                                      ? colorScheme.onPrimary
                                      : colorScheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),

                const SizedBox(height: AppSpacing.md),

                // District Picker
                Text(
                  'District',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: busy ? null : _pickDistrict,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? AppColors.darkSurfaceVariant
                          : AppColors.lightSurface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _districtError != null
                            ? colorScheme.error
                            : borderColor,
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.location_on_outlined,
                          size: 20,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            _district ?? 'Select district',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: _district == null
                                  ? colorScheme.onSurfaceVariant
                                  : colorScheme.onSurface,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_districtError != null) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    _districtError!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.error,
                    ),
                  ),
                ],

                const SizedBox(height: AppSpacing.md),

                // Location / Landmark with OpenStreetMap Nominatim Autocomplete + GPS button
                TextFormField(
                  controller: _locationController,
                  enabled: !busy,
                  maxLength: 200,
                  textInputAction: TextInputAction.next,
                  onChanged: _onLocationQueryChanged,
                  decoration: InputDecoration(
                    labelText: 'Location',
                    hintText: 'Search place or landmark...',
                    prefixIcon: const Icon(Icons.pin_drop_outlined),
                    suffixIcon: _isSearchingPlaces || _isFetchingGps
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : IconButton(
                            tooltip: 'Use GPS',
                            onPressed: busy
                                ? null
                                : () => _refreshGps(autoFill: true),
                            icon: Icon(
                              Icons.my_location_rounded,
                              size: 18,
                              color: _resolvedLocation != null
                                  ? AppColors.successLight
                                  : colorScheme.onSurfaceVariant,
                            ),
                          ),
                    counterText: '',
                  ),
                  validator: (String? v) {
                    final String t = (v ?? '').trim();
                    if (t.isEmpty) return 'Location is required';
                    if (t.length < 3) return 'Min 3 characters';
                    return null;
                  },
                ),
                if (_placeSuggestions.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Material(
                    color: colorScheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: Clip.antiAlias,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: borderColor),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          for (int i = 0; i < _placeSuggestions.length; i++) ...<Widget>[
                            ListTile(
                              dense: true,
                              leading: Icon(
                                Icons.location_on_outlined,
                                size: 18,
                                color: colorScheme.onSurfaceVariant,
                              ),
                              title: Text(
                                _placeSuggestions[i].shortLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                '${_placeSuggestions[i].district} · ${_placeSuggestions[i].displayName}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              onTap: () =>
                                  _selectPlaceSuggestion(_placeSuggestions[i]),
                            ),
                            if (i < _placeSuggestions.length - 1)
                              Divider(height: 1, color: borderColor),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                Builder(
                  builder: (BuildContext _) {
                    final bool approx = _resolvedLocation == null;
                    final (double fallbackLat, double fallbackLng) =
                        LocationHelper.districtCoordinates(_district);
                    final double previewLat =
                        _resolvedLocation?.latitude ?? fallbackLat;
                    final double previewLng =
                        _resolvedLocation?.longitude ?? fallbackLng;
                    return LocationPreviewMap(
                      latitude: previewLat,
                      longitude: previewLng,
                      isApproximate: approx,
                      onLocationSelected: (point) {
                        final String district =
                            LocationHelper.nearestSriLankaDistrict(
                              point.latitude,
                              point.longitude,
                            );
                        setState(() {
                          _resolvedLocation = ResolvedLocation(
                            latitude: point.latitude,
                            longitude: point.longitude,
                            matchedDistrict: district,
                            suggestedLandmark: LocationHelper.formatCoordinates(
                              point.latitude,
                              point.longitude,
                            ),
                          );
                          _district = district;
                          _districtError = null;
                          _locationController.text =
                              'Pinned location · ${LocationHelper.formatCoordinates(point.latitude, point.longitude)}';
                          _placeSuggestions = <PlaceSuggestion>[];
                        });
                      },
                      label: _locationController.text.trim().isNotEmpty
                          ? _locationController.text.trim()
                          : LocationHelper.safeDistrictName(_district),
                    );
                  },
                ),

                const SizedBox(height: AppSpacing.md),

                // Compact Photo Tile
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.xs,
                        runSpacing: 4,
                        children: <Widget>[
                          Text(
                            'Photo',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              if (!kIsWeb)
                                TextButton.icon(
                                  onPressed: busy
                                      ? null
                                      : () => _pickPhoto(ImageSource.camera),
                                  icon: const Icon(
                                    Icons.camera_alt_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('Camera'),
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                  ),
                                ),
                              TextButton.icon(
                                onPressed: busy
                                    ? null
                                    : () => _pickPhoto(ImageSource.gallery),
                                icon: const Icon(
                                  Icons.photo_library_outlined,
                                  size: 16,
                                ),
                                label: const Text('Gallery'),
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      if (_photoBytes != null) ...<Widget>[
                        const SizedBox(height: AppSpacing.xs),
                        Stack(
                          children: <Widget>[
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.memory(
                                _photoBytes!,
                                height: 140,
                                width: double.infinity,
                                fit: BoxFit.cover,
                              ),
                            ),
                            Positioned(
                              top: 6,
                              right: 6,
                              child: Material(
                                color: Colors.black54,
                                shape: const CircleBorder(),
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: busy
                                      ? null
                                      : () => setState(() {
                                          _photoBytes = null;
                                          _photoFilename = null;
                                          _photoMimeType = null;
                                        }),
                                  child: const Padding(
                                    padding: EdgeInsets.all(6),
                                    child: Icon(
                                      Icons.close_rounded,
                                      size: 16,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: AppSpacing.md),

                // Sleek Road Blocked Toggle Pill + Conditional Alternate Route
                Material(
                  color: colorScheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: borderColor),
                    ),
                    child: Column(
                      children: <Widget>[
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: Text(
                            'Road Blocked',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          value: _roadBlocked,
                          onChanged: busy
                              ? null
                              : (bool val) =>
                                    setState(() => _roadBlocked = val),
                        ),
                        if (_roadBlocked) ...<Widget>[
                          const SizedBox(height: AppSpacing.xs),
                          TextFormField(
                            controller: _routeNoteController,
                            enabled: !busy,
                            maxLength: 500,
                            decoration: const InputDecoration(
                              labelText: 'Alternate Route',
                              hintText: 'e.g. Kaduwela bypass',
                              counterText: '',
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                        ],
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: AppSpacing.md),

                // Description
                TextFormField(
                  controller: _descriptionController,
                  enabled: !busy,
                  minLines: 3,
                  maxLines: 5,
                  maxLength: 3000,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    hintText: 'Brief details...',
                    alignLabelWithHint: true,
                    counterText: '',
                  ),
                  validator: (String? v) {
                    final String t = (v ?? '').trim();
                    if (t.isEmpty) return 'Description is required';
                    if (t.length < 10) return 'Min 10 characters';
                    return null;
                  },
                ),

                const SizedBox(height: AppSpacing.lg),
                DmeasPrimaryButton(
                  label: 'Submit Report',
                  isLoading: _isSubmitting,
                  onPressed: _handleSubmit,
                ),
                const SizedBox(height: AppSpacing.lg),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DispatchConfirmationCard extends StatelessWidget {
  const _DispatchConfirmationCard({
    required this.dispatch,
    required this.incidentService,
    required this.onDismiss,
  });

  final CreateIncidentResponse dispatch;
  final IncidentService incidentService;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;

    final String effectiveStatus =
        dispatch.incident.status == 'pending'
            ? 'dispatched'
            : dispatch.incident.status;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.successLight.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.successLight.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(
                      Icons.check_circle_rounded,
                      size: 13,
                      color: AppColors.successLight,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _cap(effectiveStatus),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: AppColors.successLight,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  dispatch.matchedService.toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: onDismiss,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: <Widget>[
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: <Widget>[
                      Text(
                        '${dispatch.helpNearbyCount} · 1 km',
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'Help',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: <Widget>[
                      Text(
                        '${dispatch.routeAlertNearbyCount} · 5 km',
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'Route',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          _StatusTimeline(status: effectiveStatus),
          const SizedBox(height: AppSpacing.sm),
          IncidentLiveMapCard(
            incident: dispatch.incident,
            incidentService: incidentService,
            height: 200,
          ),
        ],
      ),
    );
  }
}

class _IncidentReportCard extends StatefulWidget {
  const _IncidentReportCard({
    required this.report,
    required this.incidentService,
    this.photoUrl,
    this.initiallyExpanded = true,
    this.onDelete,
  });

  final IncidentReport report;
  final IncidentService incidentService;
  final String? photoUrl;
  final bool initiallyExpanded;
  final VoidCallback? onDelete;

  @override
  State<_IncidentReportCard> createState() => _IncidentReportCardState();
}

class _IncidentReportCardState extends State<_IncidentReportCard> {
  late bool _mapExpanded;

  @override
  void initState() {
    super.initState();
    _mapExpanded = widget.initiallyExpanded;
  }

  @override
  void didUpdateWidget(covariant _IncidentReportCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.report.id != widget.report.id) {
      _mapExpanded = widget.initiallyExpanded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final IncidentReport report = widget.report;
    final IncidentService incidentService = widget.incidentService;
    final String? photoUrl = widget.photoUrl;
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;
    final Color sevColor = _severityColor(report.severity);

    final String safeDistrict = LocationHelper.safeDistrictName(
      report.district,
      latitude: report.latitude,
      longitude: report.longitude,
    );
    final String locLower = report.locationText.toLowerCase();
    final bool isRedundantSosLocation =
        locLower.contains('live gps sos') ||
        locLower.contains('gps pending') ||
        locLower == 'unknown' ||
        report.locationText.trim().isEmpty;
    final bool isRedundantSosDescription =
        report.isSos &&
        report.description.toLowerCase().startsWith('instant sos emergency');
    final String displayLocation = isRedundantSosLocation
        ? (report.latitude != null && report.longitude != null
              ? LocationHelper.formatCoordinates(
                  report.latitude!,
                  report.longitude!,
                )
              : safeDistrict)
        : report.locationText;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Container(width: 4, color: sevColor),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        if (report.isSos) ...<Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDC2626),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              'SOS',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            '${_cap(report.disasterType)} · $safeDistrict',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        _IncidentStatusPill(status: report.status),
                        if (widget.onDelete != null)
                          IconButton(
                            tooltip: 'Delete report',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            onPressed: widget.onDelete,
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            displayLocation,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _shortAgo(report.createdAt),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (!isRedundantSosDescription &&
                        report.description.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(
                        report.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (photoUrl != null) ...<Widget>[
                      const SizedBox(height: AppSpacing.xs),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          photoUrl,
                          height: 110,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorBuilder:
                              (BuildContext _, Object _, StackTrace? _) =>
                                  const SizedBox.shrink(),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.sm),
                    if (_mapExpanded)
                      IncidentLiveMapCard(
                        incident: report,
                        incidentService: incidentService,
                        height: 200,
                      )
                    else
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: <Widget>[
                          _CompactCardPill(
                            icon: Icons.map_outlined,
                            label: 'Map',
                            onTap: () => setState(() => _mapExpanded = true),
                          ),
                          _CompactCardPill(
                            icon: Icons.fullscreen_rounded,
                            label: 'Full Map',
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (BuildContext _) =>
                                      FullScreenIncidentMapPage(
                                        initialIncident: report,
                                        incidentService: incidentService,
                                      ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    if (report.reviewNotes != null) ...<Widget>[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        report.reviewNotes!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.sm),
                    _StatusTimeline(status: report.status),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactCardPill extends StatelessWidget {
  const _CompactCardPill({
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
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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

class _StatusTimeline extends StatelessWidget {
  const _StatusTimeline({required this.status});

  final String status;

  static const List<String> _steps = <String>[
    'pending',
    'verified',
    'dispatched',
    'resolved',
  ];

  Color _stepAccent(String s) {
    return switch (s) {
      'verified' => const Color(0xFF0284C7),
      'dispatched' => const Color(0xFF7C3AED),
      'resolved' => const Color(0xFF059669),
      _ => const Color(0xFFEA580C),
    };
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    if (status == 'rejected') {
      return Row(
        children: <Widget>[
          const Icon(
            Icons.cancel_outlined,
            size: 14,
            color: AppColors.errorLight,
          ),
          const SizedBox(width: 4),
          Text(
            'Status: Rejected',
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppColors.errorLight,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      );
    }

    final int activeIndex = _steps.indexOf(status).clamp(0, _steps.length - 1);
    final Color activeColor = _stepAccent(status);
    final Color inactiveColor = colorScheme.outlineVariant;

    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            for (int i = 0; i < _steps.length; i++) ...<Widget>[
              _StepNode(
                isCompleted: i < activeIndex || status == 'resolved',
                isCurrent: i == activeIndex && status != 'resolved',
                activeColor: activeColor,
                inactiveColor: inactiveColor,
              ),
              if (i < _steps.length - 1)
                Expanded(
                  child: Container(
                    height: 2.5,
                    color: i < activeIndex ? activeColor : inactiveColor,
                  ),
                ),
            ],
          ],
        ),
        const SizedBox(height: 5),
        Row(
          children: <Widget>[
            for (int i = 0; i < _steps.length; i++)
              Expanded(
                child: Text(
                  _cap(_steps[i]),
                  textAlign: i == 0
                      ? TextAlign.start
                      : i == _steps.length - 1
                      ? TextAlign.end
                      : TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 10,
                    fontWeight: i == activeIndex
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: i == activeIndex
                        ? activeColor
                        : i < activeIndex
                        ? colorScheme.onSurface
                        : colorScheme.onSurfaceVariant,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _StepNode extends StatelessWidget {
  const _StepNode({
    required this.isCompleted,
    required this.isCurrent,
    required this.activeColor,
    required this.inactiveColor,
  });

  final bool isCompleted;
  final bool isCurrent;
  final Color activeColor;
  final Color inactiveColor;

  @override
  Widget build(BuildContext context) {
    if (isCompleted) {
      return Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          color: activeColor,
          shape: BoxShape.circle,
        ),
        child: const Icon(
          Icons.check_rounded,
          size: 12,
          color: Colors.white,
        ),
      );
    }
    if (isCurrent) {
      return Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          color: activeColor.withValues(alpha: 0.18),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: activeColor,
            shape: BoxShape.circle,
          ),
        ),
      );
    }
    return Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        color: Colors.transparent,
        shape: BoxShape.circle,
        border: Border.all(color: inactiveColor, width: 2),
      ),
    );
  }
}

class _IncidentStatusPill extends StatelessWidget {
  const _IncidentStatusPill({required this.status});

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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        _cap(status),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _SubTabButton extends StatelessWidget {
  const _SubTabButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: selected ? colorScheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: selected
                ? colorScheme.onPrimary
                : colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _SingleDistrictPicker extends StatefulWidget {
  const _SingleDistrictPicker({this.selected});

  final String? selected;

  @override
  State<_SingleDistrictPicker> createState() => _SingleDistrictPickerState();
}

class _SingleDistrictPickerState extends State<_SingleDistrictPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final List<String> filtered = AppConstants.sriLankaDistricts
        .where((String d) => d.toLowerCase().contains(_query.toLowerCase()))
        .toList();

    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.xs,
              ),
              child: Row(
                children: <Widget>[
                  Text(
                    'Select District',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Search district...',
                  prefixIcon: Icon(Icons.search_rounded, size: 20),
                ),
                onChanged: (String v) => setState(() => _query = v.trim()),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                children: <Widget>[
                  for (final String district in filtered)
                    ListTile(
                      title: Text(district),
                      trailing: widget.selected == district
                          ? Icon(
                              Icons.check_rounded,
                              color: Theme.of(context).colorScheme.primary,
                            )
                          : null,
                      onTap: () => Navigator.of(context).pop(district),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Color _severityColor(String severity) {
  return switch (severity.toLowerCase()) {
    'critical' => const Color(0xFFDC2626),
    'high' => const Color(0xFFEA580C),
    'moderate' => const Color(0xFFD97706),
    'low' => const Color(0xFF0284C7),
    _ => const Color(0xFF71717A),
  };
}

String _cap(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

String _shortAgo(DateTime utcTime) {
  final Duration diff = DateTime.now().difference(utcTime.toLocal());
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  return '${diff.inDays}d ago';
}
