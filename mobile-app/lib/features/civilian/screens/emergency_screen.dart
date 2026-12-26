import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:dmeas_mobile/core/services/location_helper.dart';
import 'package:dmeas_mobile/core/theme/app_colors.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/incidents/models/incident.dart';
import 'package:dmeas_mobile/features/incidents/services/http_incident_service.dart';
import 'package:dmeas_mobile/features/incidents/widgets/incident_live_map.dart';

/// Tab 3 — Minimalist Emergency Hub:
/// 1. 3s Hold SOS Hero
/// 2. One-Tap Sri Lanka Emergency Hotlines (117, 119, 1990, 110)
/// 3. Nearby Shelters & Hospitals with one-tap Google Maps Directions
/// 4. Expandable Quick Safety Checklists (Flood, Landslide, Cyclone, Medical)
class EmergencyScreen extends StatefulWidget {
  const EmergencyScreen({
    super.key,
    this.incidentService,
    this.locationHelper = const LocationHelper(),
    this.onSosDispatched,
  });

  final IncidentService? incidentService;
  final LocationHelper locationHelper;
  final ValueChanged<CreateIncidentResponse>? onSosDispatched;

  @override
  State<EmergencyScreen> createState() => _EmergencyScreenState();
}

class _EmergencyScreenState extends State<EmergencyScreen>
    with SingleTickerProviderStateMixin {
  static const List<_Helpline> _helplines = <_Helpline>[
    _Helpline(
      number: '117',
      label: 'DMC',
      icon: Icons.campaign_rounded,
      accent: Color(0xFFEA580C),
    ),
    _Helpline(
      number: '119',
      label: 'Police',
      icon: Icons.local_police_outlined,
      accent: Color(0xFF0284C7),
    ),
    _Helpline(
      number: '1990',
      label: 'Ambulance',
      icon: Icons.medical_services_outlined,
      accent: Color(0xFFDC2626),
    ),
    _Helpline(
      number: '110',
      label: 'Fire',
      icon: Icons.local_fire_department_outlined,
      accent: Color(0xFFD97706),
    ),
  ];

  static const List<(String, String)> _sosServices = <(String, String)>[
    ('medical', 'Ambulance'),
    ('accident', 'Police'),
    ('fire', 'Fire'),
    ('flood', 'DMC'),
  ];

  /// Real Sri Lankan public hospitals & DMC safe centers with verified GPS.
  static const List<_EmergencyFacility> _facilities = <_EmergencyFacility>[
    _EmergencyFacility(
      name: 'National Hospital of Sri Lanka',
      type: 'Hospital',
      district: 'Colombo',
      latitude: 6.9188,
      longitude: 79.8689,
    ),
    _EmergencyFacility(
      name: 'DMC National Operations Centre',
      type: 'Shelter · DMC',
      district: 'Colombo',
      latitude: 6.9056,
      longitude: 79.8692,
    ),
    _EmergencyFacility(
      name: 'Teaching Hospital Kandy',
      type: 'Hospital',
      district: 'Kandy',
      latitude: 7.2869,
      longitude: 80.6317,
    ),
    _EmergencyFacility(
      name: 'Kandy Municipal Relief Centre',
      type: 'Shelter',
      district: 'Kandy',
      latitude: 7.2936,
      longitude: 80.6350,
    ),
    _EmergencyFacility(
      name: 'District General Hospital Ampara',
      type: 'Hospital',
      district: 'Ampara',
      latitude: 7.2914,
      longitude: 81.6746,
    ),
    _EmergencyFacility(
      name: 'Base Hospital Akkaraipattu',
      type: 'Hospital',
      district: 'Ampara',
      latitude: 7.2189,
      longitude: 81.8511,
    ),
    _EmergencyFacility(
      name: 'Teaching Hospital Karapitiya',
      type: 'Hospital',
      district: 'Galle',
      latitude: 6.0672,
      longitude: 80.2260,
    ),
    _EmergencyFacility(
      name: 'Teaching Hospital Jaffna',
      type: 'Hospital',
      district: 'Jaffna',
      latitude: 9.6656,
      longitude: 80.0156,
    ),
    _EmergencyFacility(
      name: 'Teaching Hospital Batticaloa',
      type: 'Hospital',
      district: 'Batticaloa',
      latitude: 7.7115,
      longitude: 81.7010,
    ),
    _EmergencyFacility(
      name: 'Teaching Hospital Ratnapura',
      type: 'Hospital',
      district: 'Ratnapura',
      latitude: 6.6873,
      longitude: 80.3941,
    ),
  ];

  static const List<_SafetyGuide> _checklists = <_SafetyGuide>[
    _SafetyGuide(
      title: 'Flood',
      icon: Icons.water_rounded,
      accent: Color(0xFF0284C7),
      steps: <String>[
        'Move immediately to higher ground.',
        'Switch off main electricity and gas.',
        'Avoid walking or driving through floodwater.',
        'Keep IDs, medicines, and flashlight in a dry bag.',
      ],
    ),
    _SafetyGuide(
      title: 'Landslide',
      icon: Icons.landscape_rounded,
      accent: Color(0xFFD97706),
      steps: <String>[
        'Watch for wall cracks, tilting trees, or muddy springs.',
        'Evacuate at once if you hear slope rumbling.',
        'Stay clear of steep embankments during heavy rain.',
        'Wait for official clearance before returning.',
      ],
    ),
    _SafetyGuide(
      title: 'Cyclone',
      icon: Icons.cyclone_rounded,
      accent: Color(0xFF7C3AED),
      steps: <String>[
        'Secure roof sheets, windows, and loose outdoor items.',
        'Store 3 days of water, dry food, and power banks.',
        'Stay indoors away from glass windows.',
        'Wait for the official all-clear after winds calm.',
      ],
    ),
    _SafetyGuide(
      title: 'Medical',
      icon: Icons.medical_services_outlined,
      accent: Color(0xFFDC2626),
      steps: <String>[
        'Call 1990 (Suwa Seriya) immediately.',
        'Check breathing and keep the airway clear.',
        'Apply firm pressure to stop heavy bleeding.',
        'Do not move suspected spine injuries unless unsafe.',
      ],
    ),
  ];

  late final AnimationController _sosController;
  String _selectedSosType = 'medical';
  bool _isSendingSos = false;
  String _activeDistrict = 'Colombo';
  String? _expandedGuide;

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
    _detectDistrict();
  }

  @override
  void dispose() {
    _sosController.dispose();
    super.dispose();
  }

  Future<void> _detectDistrict() async {
    final ResolvedLocation? loc = await widget.locationHelper
        .fetchCurrentLocation(reverseGeocode: false);
    if (!mounted || loc == null) return;
    final String resolved = LocationHelper.safeDistrictName(
      loc.matchedDistrict,
      latitude: loc.latitude,
      longitude: loc.longitude,
    );
    if (resolved != _activeDistrict) {
      setState(() => _activeDistrict = resolved);
    }
  }

  List<_EmergencyFacility> _matchingFacilities() {
    final List<_EmergencyFacility> local = _facilities
        .where(
          (_EmergencyFacility f) =>
              f.district.toLowerCase() == _activeDistrict.toLowerCase(),
        )
        .toList();
    if (local.isNotEmpty) return local;
    // Fallback to Sri Lanka national reference facilities.
    return _facilities.take(3).toList();
  }

  void _startHold() {
    if (_isSendingSos) return;
    HapticFeedback.mediumImpact();
    _sosController.forward(from: 0);
  }

  void _cancelHold() {
    if (_sosController.status == AnimationStatus.forward) {
      _sosController.reset();
    }
  }

  Future<void> _triggerSos() async {
    if (_isSendingSos) return;
    HapticFeedback.heavyImpact();
    setState(() => _isSendingSos = true);

    final IncidentService? svc = widget.incidentService;
    if (svc == null) {
      _sosController.reset();
      if (mounted) {
        setState(() => _isSendingSos = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('SOS service unavailable.')));
      }
      return;
    }

    final ResolvedLocation? loc = await widget.locationHelper
        .fetchCurrentLocation(reverseGeocode: true);
    final String district = LocationHelper.safeDistrictName(
      loc?.matchedDistrict,
      latitude: loc?.latitude,
      longitude: loc?.longitude,
    );
    final String locationLabel =
        loc?.suggestedLandmark ??
        (loc != null
            ? LocationHelper.formatCoordinates(loc.latitude, loc.longitude)
            : district);

    final ServiceResult<CreateIncidentResponse> res = await svc.createIncident(
      CreateIncidentRequest(
        disasterType: _selectedSosType,
        severity: 'critical',
        isSos: true,
        district: district,
        locationText: locationLabel,
        latitude: loc?.latitude,
        longitude: loc?.longitude,
      ),
    );

    if (!mounted) return;
    _sosController.reset();
    setState(() => _isSendingSos = false);

    if (res.isSuccess && res.data != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'SOS dispatched · ${res.data!.matchedService.toUpperCase()}',
          ),
        ),
      );
      widget.onSosDispatched?.call(res.data!);
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(res.message)));
    }
  }

  Future<void> _callNumber(String number) async {
    final Uri uri = Uri(scheme: 'tel', path: number);
    bool launched = false;
    try {
      launched = await launchUrl(uri);
    } catch (_) {
      launched = false;
    }

    if (!launched && mounted) {
      await Clipboard.setData(ClipboardData(text: number));
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Copied $number')));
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
    final List<_EmergencyFacility> nearbyFacilities = _matchingFacilities();

    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: const Text('Emergency'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: borderColor),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: <Widget>[
            // 1. 3s Hold SOS Hero Centerpiece
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: 22,
              ),
              decoration: BoxDecoration(
                color: colorScheme.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                children: <Widget>[
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: <Widget>[
                      for (final (String val, String label) in _sosServices)
                        GestureDetector(
                          onTap: _isSendingSos
                              ? null
                              : () => setState(() => _selectedSosType = val),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: _selectedSosType == val
                                  ? const Color(0xFFDC2626)
                                  : colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              label,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: _selectedSosType == val
                                    ? Colors.white
                                    : colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  GestureDetector(
                    onTapDown: (_) => _startHold(),
                    onTapUp: (_) => _cancelHold(),
                    onTapCancel: _cancelHold,
                    child: AnimatedBuilder(
                      animation: _sosController,
                      builder: (BuildContext context, Widget? _) {
                        final double progress = _sosController.value;
                        return SizedBox(
                          width: 140,
                          height: 140,
                          child: Stack(
                            alignment: Alignment.center,
                            children: <Widget>[
                              SizedBox(
                                width: 140,
                                height: 140,
                                child: CircularProgressIndicator(
                                  value: progress > 0 ? progress : 1,
                                  strokeWidth: 5,
                                  backgroundColor: const Color(
                                    0xFFDC2626,
                                  ).withValues(alpha: 0.14),
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    progress > 0
                                        ? const Color(0xFFDC2626)
                                        : const Color(
                                            0xFFDC2626,
                                          ).withValues(alpha: 0.2),
                                  ),
                                ),
                              ),
                              Container(
                                width: 118,
                                height: 118,
                                decoration: const BoxDecoration(
                                  color: Color(0xFFDC2626),
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: _isSendingSos
                                    ? const SizedBox(
                                        width: 26,
                                        height: 26,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Text(
                                        progress > 0
                                            ? '${((1 - progress) * 3).ceil()}s'
                                            : 'SOS',
                                        style: theme.textTheme.headlineMedium
                                            ?.copyWith(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 1.2,
                                            ),
                                      ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Hold 3s for SOS',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: AppSpacing.md),

            // 2. One-Tap Sri Lanka Hotlines Grid
            Text(
              'Hotlines',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _helplines.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.48,
              ),
              itemBuilder: (BuildContext context, int index) {
                final _Helpline line = _helplines[index];
                return Material(
                  color: colorScheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _callNumber(line.number),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: borderColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: line.accent.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  line.icon,
                                  color: line.accent,
                                  size: 18,
                                ),
                              ),
                              const Spacer(),
                              Icon(
                                Icons.call_rounded,
                                size: 16,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                line.number,
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              Text(
                                line.label,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),

            const SizedBox(height: AppSpacing.lg),

            // 3. Nearby Shelters & Hospitals
            Row(
              children: <Widget>[
                Text(
                  'Shelters & Hospitals',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: borderColor),
                  ),
                  child: Text(
                    _activeDistrict,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: colorScheme.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: borderColor),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: <Widget>[
                  for (int i = 0; i < nearbyFacilities.length; i++) ...<Widget>[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              nearbyFacilities[i].type.contains('Hospital')
                                  ? Icons.local_hospital_outlined
                                  : Icons.night_shelter_outlined,
                              size: 18,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  nearbyFacilities[i].name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${nearbyFacilities[i].type} · ${nearbyFacilities[i].district}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Material(
                            color: colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(999),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () {
                                final _EmergencyFacility facility =
                                    nearbyFacilities[i];
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (BuildContext _) =>
                                        FullScreenIncidentMapPage(
                                          titleOverride: facility.name,
                                          showZones: false,
                                          locationHelper: widget.locationHelper,
                                          initialIncident: IncidentReport(
                                            id: -(i + 1),
                                            reporterUserId: 0,
                                            disasterType:
                                                facility.type
                                                    .contains('Hospital')
                                                ? 'medical'
                                                : 'other',
                                            severity: 'low',
                                            district: facility.district,
                                            locationText: facility.name,
                                            description: facility.type,
                                            latitude: facility.latitude,
                                            longitude: facility.longitude,
                                            status: 'verified',
                                            createdAt: DateTime.now().toUtc(),
                                          ),
                                        ),
                                  ),
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: borderColor),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Icon(
                                      Icons.directions_rounded,
                                      size: 14,
                                      color: colorScheme.onSurface,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Directions',
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                            color: colorScheme.onSurface,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (i < nearbyFacilities.length - 1)
                      Divider(height: 1, color: borderColor),
                  ],
                ],
              ),
            ),

            const SizedBox(height: AppSpacing.lg),

            // 4. Expandable Quick Safety Checklists
            Text(
              'Safety Checklists',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            for (final _SafetyGuide guide in _checklists) ...<Widget>[
              _SafetyChecklistCard(
                guide: guide,
                expanded: _expandedGuide == guide.title,
                borderColor: borderColor,
                onToggle: () {
                  setState(() {
                    _expandedGuide = _expandedGuide == guide.title
                        ? null
                        : guide.title;
                  });
                },
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

class _SafetyChecklistCard extends StatelessWidget {
  const _SafetyChecklistCard({
    required this.guide,
    required this.expanded,
    required this.borderColor,
    required this.onToggle,
  });

  final _SafetyGuide guide;
  final bool expanded;
  final Color borderColor;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;

    return Material(
      color: colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          children: <Widget>[
            InkWell(
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: guide.accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(guide.icon, size: 17, color: guide.accent),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        guide.title,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Icon(
                      expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
            if (expanded) ...<Widget>[
              Divider(height: 1, color: borderColor),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    for (int i = 0; i < guide.steps.length; i++) ...<Widget>[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '${i + 1}.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colorScheme.onSurfaceVariant,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              guide.steps[i],
                              style: theme.textTheme.bodySmall?.copyWith(
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (i < guide.steps.length - 1) const SizedBox(height: 6),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Helpline {
  const _Helpline({
    required this.number,
    required this.label,
    required this.icon,
    required this.accent,
  });

  final String number;
  final String label;
  final IconData icon;
  final Color accent;
}

class _EmergencyFacility {
  const _EmergencyFacility({
    required this.name,
    required this.type,
    required this.district,
    required this.latitude,
    required this.longitude,
  });

  final String name;
  final String type;
  final String district;
  final double latitude;
  final double longitude;
}

class _SafetyGuide {
  const _SafetyGuide({
    required this.title,
    required this.icon,
    required this.accent,
    required this.steps,
  });

  final String title;
  final IconData icon;
  final Color accent;
  final List<String> steps;
}
