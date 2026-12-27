import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:dmeas_mobile/app/routes.dart';
import 'package:dmeas_mobile/core/constants/app_constants.dart';
import 'package:dmeas_mobile/core/services/location_helper.dart';
import 'package:dmeas_mobile/core/theme/app_colors.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_status_banner.dart';
import 'package:dmeas_mobile/features/alerts/models/emergency_alert.dart';
import 'package:dmeas_mobile/features/alerts/screens/civilian_alert_map_screen.dart';
import 'package:dmeas_mobile/features/alerts/services/http_alert_service.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/auth/models/user_role.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';
import 'package:dmeas_mobile/features/incidents/models/incident.dart';
import 'package:dmeas_mobile/features/incidents/services/http_incident_service.dart';
import 'package:dmeas_mobile/features/incidents/widgets/incident_live_map.dart';

/// Live Emergency Alerts feed with Proximity Alerts (`Within 1 km` | `1–5 km`)
/// and Official DMC tri-lingual broadcasts.
class AlertsFeedScreen extends StatefulWidget {
  const AlertsFeedScreen({
    super.key,
    required this.authRepository,
    required this.alertService,
    this.incidentService,
    this.locationHelper = const LocationHelper(),
    this.initialLanguage = AlertLanguage.en,
    this.onLanguageChanged,
    this.showAccountMenu = true,
  });

  final AuthRepository authRepository;
  final AlertService alertService;
  final IncidentService? incidentService;
  final LocationHelper locationHelper;
  final AlertLanguage initialLanguage;
  final ValueChanged<AlertLanguage>? onLanguageChanged;
  final bool showAccountMenu;

  @override
  State<AlertsFeedScreen> createState() => _AlertsFeedScreenState();
}

class _AlertsFeedScreenState extends State<AlertsFeedScreen> {
  static const List<(String?, String)> _severityOptions = <(String?, String)>[
    (null, 'All'),
    ('critical', 'Critical'),
    ('high', 'High'),
    ('moderate', 'Moderate'),
    ('low', 'Low'),
  ];

  /// 0 = Within 1 km, 1 = 1–5 km, 2 = Official broadcasts.
  late int _feedMode;
  late AlertLanguage _language;
  String? _selectedSeverity;
  bool _activeOnly = true;
  String? _selectedDistrict;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  bool _isLoading = true;
  bool _isLoadingProximity = false;
  bool _isSigningOut = false;
  bool _isAdmin = false;
  String? _errorMessage;
  StatusBannerTone _errorTone = StatusBannerTone.error;
  List<EmergencyAlert> _alerts = <EmergencyAlert>[];
  List<IncidentReport> _help1Km = <IncidentReport>[];
  List<IncidentReport> _route5Km = <IncidentReport>[];
  Timer? _proximityPollTimer;
  final Set<int> _seenAlertIds = <int>{};
  final Set<int> _dismissedBannerIds = <int>{};
  final Set<int> _markingSafeIds = <int>{};
  bool _hasLoadedAlertsOnce = false;
  ResolvedLocation? _lastKnownLocation;

  bool get _hasProximity => widget.incidentService != null;

  @override
  void initState() {
    super.initState();
    _feedMode = _hasProximity ? 0 : 2;
    _language = widget.initialLanguage;
    _loadViewerRole();
    _refreshAll();
    if (_hasProximity) {
      _proximityPollTimer = Timer.periodic(
        const Duration(seconds: 20),
        (_) {
          _loadProximityIncidents(silent: true);
          _loadAlerts(silent: true);
        },
      );
    }
  }

  Future<void> _loadViewerRole() async {
    final AuthSession? session = await widget.authRepository
        .checkCurrentSession();
    if (!mounted) return;
    final bool isAdmin = session?.user.role == UserRole.administrator;
    if (isAdmin != _isAdmin) {
      setState(() => _isAdmin = isAdmin);
    }
  }

  Future<void> _confirmAndDeleteAlert(EmergencyAlert alert) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Delete alert?'),
          content: const Text('This will permanently remove this official alert.'),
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

    final ServiceResult<void> res = await widget.alertService.deleteAlert(
      alert.id,
    );
    if (!mounted) return;

    if (res.isSuccess) {
      setState(() {
        _alerts = _alerts
            .where((EmergencyAlert a) => a.id != alert.id)
            .toList();
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Alert deleted')));
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(res.message)));
    }
  }

  Future<void> _refreshAll() async {
    await Future.wait<void>(<Future<void>>[
      _loadAlerts(),
      if (_hasProximity) _loadProximityIncidents(),
    ]);
  }

  Future<void> _loadProximityIncidents({bool silent = false}) async {
    final IncidentService? svc = widget.incidentService;
    if (svc == null) return;
    if (!silent && mounted) {
      setState(() => _isLoadingProximity = true);
    }

    final ResolvedLocation? loc = await widget.locationHelper
        .fetchCurrentLocation(reverseGeocode: false);
    if (loc != null) {
      _lastKnownLocation = loc;
    }
    final ServiceResult<IncidentListResponse> res = await svc.fetchIncidents(
      lat: loc?.latitude ?? 6.9271,
      lng: loc?.longitude ?? 79.8612,
      limit: 50,
    );

    if (!mounted) return;
    setState(() {
      _isLoadingProximity = false;
      if (res.isSuccess && res.data != null) {
        final List<IncidentReport> all = res.data!.items;
        _help1Km = all
            .where(
              (IncidentReport r) =>
                  r.relation == 'help_1km' ||
                  (r.relation != 'own' &&
                      r.distanceKm != null &&
                      r.distanceKm! <= r.helpRadiusKm),
            )
            .toList();
        _route5Km = all
            .where(
              (IncidentReport r) =>
                  r.relation == 'route_5km' ||
                  (r.relation != 'own' &&
                      r.distanceKm != null &&
                      r.distanceKm! > r.helpRadiusKm &&
                      r.distanceKm! <= r.routeAlertRadiusKm),
            )
            .toList();
      }
    });
  }

  @override
  void didUpdateWidget(covariant AlertsFeedScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialLanguage != widget.initialLanguage) {
      _language = widget.initialLanguage;
    }
    if (oldWidget.authRepository != widget.authRepository) {
      _loadViewerRole();
    }
  }

  @override
  void dispose() {
    _proximityPollTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _triggerAlertVibration() async {
    try {
      await HapticFeedback.heavyImpact();
    } catch (_) {
      // Fail gracefully on Flutter Web / unsupported platforms.
    }
  }

  void _applyUpdatedAlert(EmergencyAlert updated) {
    if (!mounted) return;
    setState(() {
      _alerts = _alerts
          .map((EmergencyAlert a) => a.id == updated.id ? updated : a)
          .toList();
    });
  }

  Future<void> _handleMarkSafe(EmergencyAlert alert) async {
    if (alert.markedSafeByMe || _markingSafeIds.contains(alert.id)) return;
    setState(() => _markingSafeIds.add(alert.id));

    final ServiceResult<AlertSafeCheckInResult> res = await widget.alertService
        .markAlertSafe(alert.id);
    if (!mounted) return;

    setState(() => _markingSafeIds.remove(alert.id));
    if (res.isSuccess && res.data != null) {
      _applyUpdatedAlert(
        alert.copyWith(
          safeCount: res.data!.safeCount,
          markedSafeByMe: res.data!.markedSafeByMe,
        ),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You have been marked safe.')),
      );
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(res.message)));
    }
  }

  EmergencyAlert? get _featuredBannerAlert {
    final Iterable<EmergencyAlert> activeGeo = _alerts.where(
      (EmergencyAlert a) =>
          a.status == 'active' &&
          a.hasCoordinates &&
          !_dismissedBannerIds.contains(a.id),
    );
    for (final EmergencyAlert a in activeGeo) {
      if (a.isNearbyHelp) return a;
    }
    return activeGeo.isNotEmpty ? activeGeo.first : null;
  }

  Future<void> _loadAlerts({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    ResolvedLocation? loc = _lastKnownLocation;
    if (loc == null && _hasProximity) {
      loc = await widget.locationHelper.fetchCurrentLocation(
        reverseGeocode: false,
      );
      if (loc != null) {
        _lastKnownLocation = loc;
      }
    }

    final ServiceResult<AlertListResponse> result = await widget.alertService
        .fetchAlerts(
          status: _activeOnly ? 'active' : null,
          severity: _selectedSeverity,
          district: _selectedDistrict,
          lat: loc?.latitude,
          lng: loc?.longitude,
          search: _searchQuery.isEmpty ? null : _searchQuery,
          limit: 50,
        );

    if (!mounted) return;

    bool hasNewUrgentAlert = false;
    if (result.isSuccess && result.data != null) {
      final List<EmergencyAlert> nextItems = result.data!.items;
      if (_hasLoadedAlertsOnce) {
        for (final EmergencyAlert item in nextItems) {
          if (item.status == 'active' &&
              !_seenAlertIds.contains(item.id) &&
              (item.isNearbyHelp || item.hasCoordinates)) {
            hasNewUrgentAlert = true;
            break;
          }
        }
      }
      for (final EmergencyAlert item in nextItems) {
        _seenAlertIds.add(item.id);
      }
      _hasLoadedAlertsOnce = true;
    }

    setState(() {
      _isLoading = false;
      if (result.isSuccess && result.data != null) {
        _alerts = result.data!.items;
        _errorMessage = null;
      } else if (!silent) {
        _errorMessage = result.message;
        _errorTone = result.isUnavailable
            ? StatusBannerTone.warning
            : StatusBannerTone.error;
      }
    });

    if (hasNewUrgentAlert) {
      _triggerAlertVibration();
    }
  }

  Future<void> _handleSignOut() async {
    if (_isSigningOut) return;
    setState(() => _isSigningOut = true);
    await widget.authRepository.logout();
    if (!mounted) return;
    Navigator.of(
      context,
    ).pushNamedAndRemoveUntil(AppRoutes.welcome, (_) => false);
  }

  Future<void> _openDistrictPicker() async {
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext sheetContext) {
        return _DistrictPickerSheet(selectedDistrict: _selectedDistrict);
      },
    );

    if (picked == null) return;
    final String? nextDistrict = picked == '__ALL__' ? null : picked;
    if (nextDistrict != _selectedDistrict) {
      setState(() => _selectedDistrict = nextDistrict);
      _loadAlerts();
    }
  }

  void _openAlertDetail(EmergencyAlert alert) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext _) {
        return _AlertDetailSheet(alert: alert, initialLanguage: _language);
      },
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

    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: const Text('Alerts'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: borderColor),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Refresh',
            onPressed: (_isLoading || _isLoadingProximity) ? null : _refreshAll,
            icon: (_isLoading || _isLoadingProximity)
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
          if (widget.showAccountMenu)
            PopupMenuButton<String>(
            tooltip: 'Account & settings',
            icon: const Icon(Icons.account_circle_outlined),
            color: colorScheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: borderColor),
            ),
            onSelected: (String value) {
              if (value == 'appearance') {
                Navigator.of(context).pushNamed(AppRoutes.appearanceSettings);
              } else if (value == 'signout') {
                _handleSignOut();
              }
            },
            itemBuilder: (BuildContext _) => const <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                value: 'appearance',
                child: Row(
                  children: <Widget>[
                    Icon(Icons.palette_outlined, size: 18),
                    SizedBox(width: 10),
                    Text('Appearance'),
                  ],
                ),
              ),
              PopupMenuDivider(),
              PopupMenuItem<String>(
                value: 'signout',
                child: Row(
                  children: <Widget>[
                    Icon(Icons.logout_rounded, size: 18),
                    SizedBox(width: 10),
                    Text('Sign Out'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: <Widget>[
            // Proximity / Official segmented bar
            if (_hasProximity)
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
                      _FeedSegmentTab(
                        label: 'Within 1 km',
                        badgeCount: _help1Km.length,
                        selected: _feedMode == 0,
                        onTap: () => setState(() => _feedMode = 0),
                      ),
                      _FeedSegmentTab(
                        label: '1–5 km',
                        badgeCount: _route5Km.length,
                        selected: _feedMode == 1,
                        onTap: () => setState(() => _feedMode = 1),
                      ),
                      _FeedSegmentTab(
                        label: 'Official',
                        badgeCount: _alerts.length,
                        selected: _feedMode == 2,
                        onTap: () => setState(() => _feedMode = 2),
                      ),
                    ],
                  ),
                ),
              ),

            // Prominent in-app emergency banner for 600m Nearby Help & District Verified Alerts
            if (_featuredBannerAlert != null)
              _LiveEmergencyBanner(
                alert: _featuredBannerAlert!,
                isMarkingSafe: _markingSafeIds.contains(
                  _featuredBannerAlert!.id,
                ),
                onDismiss: () {
                  setState(
                    () => _dismissedBannerIds.add(_featuredBannerAlert!.id),
                  );
                },
                onMarkSafe: () => _handleMarkSafe(_featuredBannerAlert!),
                onOpenMap: () {
                  final EmergencyAlert target = _featuredBannerAlert!;
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (BuildContext _) => CivilianAlertMapScreen(
                        alert: target,
                        alertService: widget.alertService,
                        onAlertUpdated: _applyUpdatedAlert,
                      ),
                    ),
                  );
                },
              ),

            // Official alert filters (shown only on Official tab)
            if (_feedMode == 2)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.md,
                  AppSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  border: Border(bottom: BorderSide(color: borderColor)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        _LanguagePill(
                          selected: _language,
                          onChanged: (AlertLanguage lang) {
                            setState(() => _language = lang);
                            widget.onLanguageChanged?.call(lang);
                          },
                        ),
                        const Spacer(),
                        _StatusTogglePill(
                          activeOnly: _activeOnly,
                          onChanged: (bool activeOnly) {
                            if (_activeOnly != activeOnly) {
                              setState(() => _activeOnly = activeOnly);
                              _loadAlerts();
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: 'Search alerts...',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                tooltip: 'Clear search',
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                  _loadAlerts();
                                },
                              )
                            : null,
                      ),
                      onChanged: (String value) {
                        final String trimmed = value.trim();
                        if (trimmed.isEmpty && _searchQuery.isNotEmpty) {
                          setState(() => _searchQuery = '');
                          _loadAlerts();
                        } else {
                          setState(() => _searchQuery = trimmed);
                        }
                      },
                      onSubmitted: (String value) {
                        setState(() => _searchQuery = value.trim());
                        _loadAlerts();
                      },
                    ),
                    if (_alerts.isNotEmpty) ...<Widget>[
                      const SizedBox(height: AppSpacing.sm),
                      _ActiveSummaryStrip(alerts: _alerts),
                    ],
                    const SizedBox(height: AppSpacing.sm),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: <Widget>[
                          _FilterActionChip(
                            label: _selectedDistrict ?? 'All Districts',
                            icon: Icons.location_on_outlined,
                            selected: _selectedDistrict != null,
                            trailingIcon: Icons.keyboard_arrow_down_rounded,
                            onTap: _openDistrictPicker,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          for (final (String? value, String label)
                              in _severityOptions) ...<Widget>[
                            _FilterActionChip(
                              label: label,
                              selected: _selectedSeverity == value,
                              accentDot: value != null
                                  ? _severityColor(value)
                                  : null,
                              onTap: () {
                                if (_selectedSeverity != value) {
                                  setState(() => _selectedSeverity = value);
                                  _loadAlerts();
                                }
                              },
                            ),
                            const SizedBox(width: AppSpacing.xs),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),

            // Feed list
            Expanded(
              child: RefreshIndicator(
                onRefresh: _refreshAll,
                color: colorScheme.primary,
                child: _feedMode == 2
                    ? _buildBody(context)
                    : _buildProximityBody(
                        context,
                        items: _feedMode == 0 ? _help1Km : _route5Km,
                        isRouteMode: _feedMode == 1,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProximityBody(
    BuildContext context, {
    required List<IncidentReport> items,
    required bool isRouteMode,
  }) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;

    if (_isLoadingProximity && items.isEmpty) {
      return ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.md),
        itemCount: 3,
        separatorBuilder: (BuildContext _, int _) =>
            const SizedBox(height: AppSpacing.sm),
        itemBuilder: (BuildContext _, int _) => const _AlertSkeletonCard(),
      );
    }

    if (items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.xl),
        children: <Widget>[
          const SizedBox(height: 64),
          Icon(
            Icons.verified_user_outlined,
            size: 44,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'All clear within 5 km',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(AppSpacing.md),
      itemCount: items.length,
      separatorBuilder: (BuildContext _, int _) =>
          const SizedBox(height: AppSpacing.sm),
      itemBuilder: (BuildContext context, int index) {
        final IncidentReport item = items[index];
        return _ProximityIncidentCard(
          incident: item,
          isRouteMode: isRouteMode,
          onOpenMap: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (BuildContext _) => FullScreenIncidentMapPage(
                  initialIncident: item,
                  incidentService: widget.incidentService,
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildBody(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;

    if (_isLoading && _alerts.isEmpty) {
      return ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.md),
        itemCount: 4,
        separatorBuilder: (BuildContext _, int _) =>
            const SizedBox(height: AppSpacing.sm),
        itemBuilder: (BuildContext _, int _) => const _AlertSkeletonCard(),
      );
    }

    if (_errorMessage != null && _alerts.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: <Widget>[
          const SizedBox(height: AppSpacing.xl),
          DmeasStatusBanner(message: _errorMessage!, tone: _errorTone),
          const SizedBox(height: AppSpacing.md),
          Center(
            child: OutlinedButton.icon(
              onPressed: _loadAlerts,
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

    if (_alerts.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.xl),
        children: <Widget>[
          const SizedBox(height: 64),
          Icon(
            Icons.notifications_none_rounded,
            size: 44,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            _activeOnly ? 'No active alerts' : 'No alerts found',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Pull down to refresh.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(AppSpacing.md),
      itemCount: _alerts.length + (_errorMessage != null ? 1 : 0),
      separatorBuilder: (BuildContext _, int _) =>
          const SizedBox(height: AppSpacing.sm),
      itemBuilder: (BuildContext context, int index) {
        if (_errorMessage != null && index == 0) {
          return DmeasStatusBanner(message: _errorMessage!, tone: _errorTone);
        }
        final int alertIndex = _errorMessage != null ? index - 1 : index;
        final EmergencyAlert alert = _alerts[alertIndex];
        return _AlertCard(
          alert: alert,
          language: _language,
          onTap: () => _openAlertDetail(alert),
          onDelete: _isAdmin ? () => _confirmAndDeleteAlert(alert) : null,
        );
      },
    );
  }
}

class _AlertSkeletonCard extends StatelessWidget {
  const _AlertSkeletonCard();

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;
    final Color shimmerFill = isDark
        ? const Color(0xFF1F1F23)
        : const Color(0xFFE4E4E7);

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: 1),
      ),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 64,
                height: 20,
                decoration: BoxDecoration(
                  color: shimmerFill,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Container(
                width: 54,
                height: 16,
                decoration: BoxDecoration(
                  color: shimmerFill,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Container(
            width: double.infinity,
            height: 18,
            decoration: BoxDecoration(
              color: shimmerFill,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Container(
            width: 220,
            height: 14,
            decoration: BoxDecoration(
              color: shimmerFill,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
        ],
      ),
    );
  }
}

class _AlertCard extends StatelessWidget {
  const _AlertCard({
    required this.alert,
    required this.language,
    required this.onTap,
    this.onDelete,
  });

  final EmergencyAlert alert;
  final AlertLanguage language;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;
    final Color severityColor = _severityColor(alert.severity);

    return Material(
      color: colorScheme.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Container(width: 4, color: severityColor),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            _ToneBadge(
                              label: _capitalize(alert.severity),
                              color: severityColor,
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Icon(
                              _disasterIcon(alert.disasterType),
                              size: 14,
                              color: colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _capitalize(alert.disasterType),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const Spacer(),
                            _StatusDotBadge(status: alert.status),
                            if (onDelete != null)
                              IconButton(
                                tooltip: 'Delete alert',
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 30,
                                  minHeight: 30,
                                ),
                                onPressed: onDelete,
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          alert.localizedTitle(language),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          alert.localizedMessage(language),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            height: 1.4,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: <Widget>[
                            Expanded(
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: _buildDistrictChips(context),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Text(
                              _formatShortTimestamp(alert.createdAt),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildDistrictChips(BuildContext context) {
    final List<String> labels = alert.isNational
        ? const <String>['All Districts']
        : alert.targetDistricts.take(3).toList();
    final int remaining = alert.isNational
        ? 0
        : (alert.targetDistricts.length - labels.length);

    return <Widget>[
      for (final String d in labels) _DistrictChip(label: d),
      if (remaining > 0) _DistrictChip(label: '+$remaining'),
    ];
  }
}

class _AlertDetailSheet extends StatefulWidget {
  const _AlertDetailSheet({
    required this.alert,
    required this.initialLanguage,
  });

  final EmergencyAlert alert;
  final AlertLanguage initialLanguage;

  @override
  State<_AlertDetailSheet> createState() => _AlertDetailSheetState();
}

class _AlertDetailSheetState extends State<_AlertDetailSheet> {
  late AlertLanguage _language;

  @override
  void initState() {
    super.initState();
    _language = widget.initialLanguage;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;
    final Color severityColor = _severityColor(widget.alert.severity);

    return SafeArea(
      top: false,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.92,
        builder: (BuildContext context, ScrollController scrollController) {
          return Column(
            children: <Widget>[
              const SizedBox(height: 10),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: borderColor,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.md,
                    AppSpacing.lg,
                    AppSpacing.xl,
                  ),
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        _ToneBadge(
                          label: _capitalize(widget.alert.severity),
                          color: severityColor,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        _ToneBadge(
                          label: _capitalize(widget.alert.disasterType),
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const Spacer(),
                        _StatusDotBadge(status: widget.alert.status),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      children: <Widget>[
                        _LanguagePill(
                          selected: _language,
                          onChanged: (AlertLanguage lang) {
                            setState(() => _language = lang);
                          },
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Copy alert text',
                          onPressed: () async {
                            final String text =
                                '${widget.alert.localizedTitle(_language)}\n\n'
                                '${widget.alert.localizedMessage(_language)}\n\n'
                                'Districts: ${widget.alert.isNational ? 'All Districts' : widget.alert.targetDistricts.join(', ')}';
                            await Clipboard.setData(ClipboardData(text: text));
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Alert copied to clipboard.'),
                              ),
                            );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 19),
                        ),
                      ],
                    ),
                    if (_language != AlertLanguage.en &&
                        !widget.alert.hasTranslation(_language)) ...<Widget>[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Showing English (translation not provided).',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      widget.alert.localizedTitle(_language),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      widget.alert.localizedMessage(_language),
                      style: theme.textTheme.bodyLarge?.copyWith(height: 1.55),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: borderColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          _MetaRow(
                            label: 'Target Districts',
                            value: widget.alert.isNational
                                ? 'All Districts (National)'
                                : widget.alert.targetDistricts.join(', '),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          _MetaRow(
                            label: 'Issued',
                            value: _formatFullTimestamp(widget.alert.createdAt),
                          ),
                          if (widget.alert.createdByName != null) ...<Widget>[
                            const SizedBox(height: AppSpacing.xs),
                            _MetaRow(
                              label: 'Issued By',
                              value: widget.alert.createdByName!,
                            ),
                          ],
                          if (widget.alert.resolvedAt != null) ...<Widget>[
                            const SizedBox(height: AppSpacing.xs),
                            _MetaRow(
                              label: 'Resolved',
                              value: _formatFullTimestamp(
                                widget.alert.resolvedAt!,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DistrictPickerSheet extends StatelessWidget {
  const _DistrictPickerSheet({required this.selectedDistrict});

  final String? selectedDistrict;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.65,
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
                    'Filter by District',
                    style: theme.textTheme.titleMedium?.copyWith(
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
            const Divider(height: 1),
            Expanded(
              child: ListView(
                children: <Widget>[
                  ListTile(
                    title: const Text('All Districts'),
                    trailing: selectedDistrict == null
                        ? Icon(Icons.check_rounded, color: colorScheme.primary)
                        : null,
                    onTap: () => Navigator.of(context).pop('__ALL__'),
                  ),
                  for (final String district in AppConstants.sriLankaDistricts)
                    ListTile(
                      title: Text(district),
                      trailing: selectedDistrict == district
                          ? Icon(
                              Icons.check_rounded,
                              color: colorScheme.primary,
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

class _LanguagePill extends StatelessWidget {
  const _LanguagePill({required this.selected, required this.onChanged});

  final AlertLanguage selected;
  final ValueChanged<AlertLanguage> onChanged;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final AlertLanguage lang in AlertLanguage.values)
            GestureDetector(
              onTap: () => onChanged(lang),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: selected == lang
                      ? colorScheme.primary
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  lang.label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: selected == lang
                        ? colorScheme.onPrimary
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StatusTogglePill extends StatelessWidget {
  const _StatusTogglePill({required this.activeOnly, required this.onChanged});

  final bool activeOnly;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _SegmentBtn(
            label: 'Active',
            selected: activeOnly,
            onTap: () => onChanged(true),
          ),
          _SegmentBtn(
            label: 'All',
            selected: !activeOnly,
            onTap: () => onChanged(false),
          ),
        ],
      ),
    );
  }
}

class _SegmentBtn extends StatelessWidget {
  const _SegmentBtn({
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? colorScheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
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

class _FilterActionChip extends StatelessWidget {
  const _FilterActionChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.trailingIcon,
    this.accentDot,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final IconData? trailingIcon;
  final Color? accentDot;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;
    final Color borderColor = selected
        ? colorScheme.primary
        : (isDark ? AppColors.darkBorder : AppColors.lightBorder);

    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? colorScheme.primary
              : colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(
                icon,
                size: 14,
                color: selected
                    ? colorScheme.onPrimary
                    : colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
            ],
            if (accentDot != null) ...<Widget>[
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: accentDot,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: selected
                    ? colorScheme.onPrimary
                    : colorScheme.onSurface,
              ),
            ),
            if (trailingIcon != null) ...<Widget>[
              const SizedBox(width: 2),
              Icon(
                trailingIcon,
                size: 16,
                color: selected
                    ? colorScheme.onPrimary
                    : colorScheme.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ToneBadge extends StatelessWidget {
  const _ToneBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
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

class _StatusDotBadge extends StatelessWidget {
  const _StatusDotBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final bool isActive = status == 'active';
    final Color color = isActive
        ? AppColors.successLight
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          _capitalize(status),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: color,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _DistrictChip extends StatelessWidget {
  const _DistrictChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: 112,
          child: Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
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

IconData _disasterIcon(String type) {
  return switch (type.toLowerCase()) {
    'flood' => Icons.water_rounded,
    'landslide' => Icons.landscape_rounded,
    'cyclone' => Icons.cyclone_rounded,
    'tsunami' => Icons.tsunami_rounded,
    'fire' => Icons.local_fire_department_rounded,
    'drought' => Icons.wb_sunny_outlined,
    _ => Icons.warning_amber_rounded,
  };
}

class _ActiveSummaryStrip extends StatelessWidget {
  const _ActiveSummaryStrip({required this.alerts});

  final List<EmergencyAlert> alerts;

  @override
  Widget build(BuildContext context) {
    int critical = 0;
    int high = 0;
    int moderate = 0;
    int low = 0;
    for (final EmergencyAlert a in alerts) {
      switch (a.severity) {
        case 'critical':
          critical++;
        case 'high':
          high++;
        case 'moderate':
          moderate++;
        case 'low':
          low++;
      }
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          _SummaryCountBadge(
            label: 'Critical',
            count: critical,
            color: const Color(0xFFDC2626),
          ),
          const SizedBox(width: 6),
          _SummaryCountBadge(
            label: 'High',
            count: high,
            color: const Color(0xFFEA580C),
          ),
          const SizedBox(width: 6),
          _SummaryCountBadge(
            label: 'Moderate',
            count: moderate,
            color: const Color(0xFFD97706),
          ),
          const SizedBox(width: 6),
          _SummaryCountBadge(
            label: 'Low',
            count: low,
            color: const Color(0xFF0284C7),
          ),
        ],
      ),
    );
  }
}

class _SummaryCountBadge extends StatelessWidget {
  const _SummaryCountBadge({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '$label: $count',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

String _capitalize(String raw) {
  if (raw.isEmpty) return raw;
  return '${raw[0].toUpperCase()}${raw.substring(1)}';
}

String _formatShortTimestamp(DateTime utcTime) {
  final DateTime local = utcTime.toLocal();
  final Duration diff = DateTime.now().difference(local);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  const List<String> months = <String>[
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final String hh = local.hour.toString().padLeft(2, '0');
  final String mm = local.minute.toString().padLeft(2, '0');
  return '${months[local.month - 1]} ${local.day}, $hh:$mm';
}

String _formatFullTimestamp(DateTime utcTime) {
  final DateTime local = utcTime.toLocal();
  const List<String> months = <String>[
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final String hh = local.hour.toString().padLeft(2, '0');
  final String mm = local.minute.toString().padLeft(2, '0');
  return '${months[local.month - 1]} ${local.day}, ${local.year} · $hh:$mm';
}

class _FeedSegmentTab extends StatelessWidget {
  const _FeedSegmentTab({
    required this.label,
    required this.badgeCount,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int badgeCount;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? colorScheme.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: selected
                        ? colorScheme.onPrimary
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (badgeCount > 0) ...<Widget>[
                const SizedBox(width: 4),
                Text(
                  '$badgeCount',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: selected
                        ? colorScheme.onPrimary.withValues(alpha: 0.85)
                        : colorScheme.onSurfaceVariant,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ProximityIncidentCard extends StatelessWidget {
  const _ProximityIncidentCard({
    required this.incident,
    required this.isRouteMode,
    required this.onOpenMap,
  });

  final IncidentReport incident;
  final bool isRouteMode;
  final VoidCallback onOpenMap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;
    final Color baseBorder = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;
    final Color accentColor = isRouteMode
        ? const Color(0xFFD97706)
        : const Color(0xFFDC2626);
    final Color cardBorder = (isRouteMode && incident.roadBlocked)
        ? const Color(0xFFD97706).withValues(alpha: 0.45)
        : baseBorder;

    final String distanceLabel = incident.distanceKm != null
        ? '${incident.distanceKm!.toStringAsFixed(1)} km'
        : (isRouteMode ? '1–5 km' : '< 1 km');

    final String safeDistrict = LocationHelper.safeDistrictName(
      incident.district,
      latitude: incident.latitude,
      longitude: incident.longitude,
    );
    final String rawLoc = incident.locationText.trim();
    final String rawLocLower = rawLoc.toLowerCase();
    final bool hasUsablePlace =
        rawLoc.isNotEmpty &&
        rawLocLower != 'unknown' &&
        !rawLocLower.contains('live gps sos') &&
        !rawLocLower.contains('gps pending');
    final String placeLine = hasUsablePlace
        ? '$rawLoc · $safeDistrict'
        : safeDistrict;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Container(width: 4, color: accentColor),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        if (incident.isSos) ...<Widget>[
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
                        if (isRouteMode && incident.roadBlocked) ...<Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFD97706).withValues(
                                alpha: 0.14,
                              ),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'Road Blocked',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: const Color(0xFFD97706),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ] else ...<Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              _capitalize(incident.disasterType),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colorScheme.onSurface,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Text(
                          distanceLabel,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: accentColor,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                        const Spacer(),
                        Material(
                          color: colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(999),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: onOpenMap,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: baseBorder),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    Icons.map_outlined,
                                    size: 13,
                                    color: colorScheme.onSurface,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Map',
                                    style: theme.textTheme.labelSmall?.copyWith(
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
                    const SizedBox(height: 6),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            placeLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _formatShortTimestamp(incident.createdAt),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (isRouteMode &&
                        incident.suggestedRouteNote != null &&
                        incident.suggestedRouteNote!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD97706).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const Icon(
                              Icons.alt_route_rounded,
                              size: 13,
                              color: Color(0xFFD97706),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                incident.suggestedRouteNote!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colorScheme.onSurface,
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
            ),
          ],
        ),
      ),
    );
  }
}

class _LiveEmergencyBanner extends StatelessWidget {
  const _LiveEmergencyBanner({
    required this.alert,
    required this.isMarkingSafe,
    required this.onDismiss,
    required this.onMarkSafe,
    required this.onOpenMap,
  });

  final EmergencyAlert alert;
  final bool isMarkingSafe;
  final VoidCallback onDismiss;
  final VoidCallback onMarkSafe;
  final VoidCallback onOpenMap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isNearby = alert.isNearbyHelp;
    final Color accent = isNearby
        ? const Color(0xFFDC2626)
        : const Color(0xFFEA580C);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        border: Border(
          bottom: BorderSide(color: accent.withValues(alpha: 0.35)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  isNearby ? Icons.sos_rounded : Icons.warning_amber_rounded,
                  size: 18,
                  color: accent,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      alert.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      alert.message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Dismiss',
                onPressed: onDismiss,
                icon: const Icon(Icons.close_rounded, size: 18),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              FilledButton.icon(
                onPressed: onOpenMap,
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                icon: Icon(
                  isNearby
                      ? Icons.location_on_outlined
                      : Icons.alt_route_rounded,
                  size: 15,
                ),
                label: Text(isNearby ? 'View Location' : 'View Safe Route'),
              ),
              if (alert.markedSafeByMe)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF059669).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: const Color(0xFF059669).withValues(alpha: 0.45),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.check_circle_rounded,
                        size: 14,
                        color: Color(0xFF059669),
                      ),
                      SizedBox(width: 5),
                      Text(
                        'Marked Safe ✓',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF059669),
                        ),
                      ),
                    ],
                  ),
                )
              else
                OutlinedButton.icon(
                  onPressed: isMarkingSafe ? null : onMarkSafe,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    visualDensity: VisualDensity.compact,
                    side: const BorderSide(color: Color(0xFF059669)),
                    foregroundColor: const Color(0xFF059669),
                  ),
                  icon: isMarkingSafe
                      ? const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Color(0xFF059669),
                          ),
                        )
                      : const Icon(Icons.check_circle_outline_rounded, size: 15),
                  label: const Text("I'm Safe"),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
