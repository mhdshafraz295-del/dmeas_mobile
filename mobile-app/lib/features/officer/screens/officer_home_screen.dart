import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:dmeas_mobile/app/routes.dart';
import 'package:dmeas_mobile/core/services/location_helper.dart';
import 'package:dmeas_mobile/core/theme/app_colors.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_status_banner.dart';
import 'package:dmeas_mobile/features/alerts/models/emergency_alert.dart';
import 'package:dmeas_mobile/features/alerts/services/http_alert_service.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';
import 'package:dmeas_mobile/features/incidents/models/incident.dart';
import 'package:dmeas_mobile/features/incidents/services/http_incident_service.dart';
import 'package:dmeas_mobile/features/officer/screens/create_alert_screen.dart';
import 'package:dmeas_mobile/features/officer/screens/incident_map_screen.dart';
import 'package:dmeas_mobile/features/officer/screens/officer_dispatch_screen.dart';
import 'package:dmeas_mobile/features/officer/services/http_authority_dispatch_service.dart';
import 'package:dmeas_mobile/features/gis/screens/gis_map_screen.dart';
import 'package:dmeas_mobile/features/gis/services/http_gis_service.dart';

/// Officer Command Screen for authenticated Emergency Officers.
///
/// Tab 0: Manage Alerts (live list, tri-lingual toggle, Resolve action, + New Alert FAB).
/// Tab 1: Civilian Reports (honest empty state until backend incidents API is built).
class OfficerHomeScreen extends StatefulWidget {
  const OfficerHomeScreen({
    super.key,
    required this.authRepository,
    required this.alertService,
    this.incidentService,
    this.authorityDispatchService,
    this.gisService,
  });

  final AuthRepository authRepository;
  final AlertService alertService;
  final IncidentService? incidentService;
  final HttpAuthorityDispatchService? authorityDispatchService;
  final GisDataService? gisService;

  @override
  State<OfficerHomeScreen> createState() => _OfficerHomeScreenState();
}

class _OfficerHomeScreenState extends State<OfficerHomeScreen> {
  int _selectedTab = 0;
  AlertLanguage _language = AlertLanguage.en;
  bool _activeOnly = true;

  bool _isLoading = true;
  bool _isSigningOut = false;
  int? _resolvingAlertId;
  String? _errorMessage;
  StatusBannerTone _errorTone = StatusBannerTone.error;
  List<EmergencyAlert> _alerts = <EmergencyAlert>[];

  bool _isLoadingIncidents = false;
  String? _incidentsError;
  StatusBannerTone _incidentsErrorTone = StatusBannerTone.error;
  List<IncidentReport> _incidents = <IncidentReport>[];
  String? _incidentStatusFilter;

  static const List<(String?, String)> _incidentFilterOptions =
      <(String?, String)>[
        (null, 'All'),
        ('pending', 'Pending'),
        ('verified', 'Verified'),
        ('dispatched', 'Dispatched'),
        ('resolved', 'Resolved'),
      ];

  @override
  void initState() {
    super.initState();
    _loadAlerts();
    if (widget.incidentService != null) {
      _loadIncidents();
    }
  }

  Future<void> _loadIncidents() async {
    final IncidentService? svc = widget.incidentService;
    if (svc == null) return;
    setState(() {
      _isLoadingIncidents = true;
      _incidentsError = null;
    });
    final ServiceResult<IncidentListResponse> res = await svc.fetchIncidents(
      limit: 50,
    );
    if (!mounted) return;
    setState(() {
      _isLoadingIncidents = false;
      if (res.isSuccess && res.data != null) {
        _incidents = res.data!.items;
        _incidentsError = null;
      } else {
        _incidentsError = res.message;
        _incidentsErrorTone = res.isUnavailable
            ? StatusBannerTone.warning
            : StatusBannerTone.error;
      }
    });
  }

  Future<void> _openIncidentReviewSheet(IncidentReport report) async {
    final IncidentService? svc = widget.incidentService;
    if (svc == null) return;
    final bool? updated = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext _) => _OfficerIncidentReviewSheet(
        report: report,
        incidentService: svc,
        authorityDispatchService: widget.authorityDispatchService,
      ),
    );
    if (updated == true && mounted) {
      _loadIncidents();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Incident status updated.')));
    }
  }

  Future<void> _loadAlerts() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final ServiceResult<AlertListResponse> result = await widget.alertService
        .fetchAlerts(status: _activeOnly ? 'active' : null, limit: 50);

    if (!mounted) return;

    setState(() {
      _isLoading = false;
      if (result.isSuccess && result.data != null) {
        _alerts = result.data!.items;
        _errorMessage = null;
      } else {
        _errorMessage = result.message;
        _errorTone = result.isUnavailable
            ? StatusBannerTone.warning
            : StatusBannerTone.error;
      }
    });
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

  Future<void> _openCreateAlert() async {
    final bool? created = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext _) =>
            CreateAlertScreen(alertService: widget.alertService),
      ),
    );
    if (created == true && mounted) {
      _loadAlerts();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Emergency alert issued.')));
    }
  }

  Future<void> _confirmAndResolve(EmergencyAlert alert) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Resolve alert?'),
          content: Text(
            'Mark "${alert.localizedTitle(_language)}" as resolved?',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                minimumSize: const Size(88, 40),
              ),
              child: const Text('Resolve'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() => _resolvingAlertId = alert.id);
    final ServiceResult<EmergencyAlert> result = await widget.alertService
        .resolveAlert(alert.id);
    if (!mounted) return;

    setState(() => _resolvingAlertId = null);

    if (result.isSuccess) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Alert marked resolved.')));
      _loadAlerts();
    } else {
      setState(() {
        _errorMessage = result.message;
        _errorTone = result.isUnavailable
            ? StatusBannerTone.warning
            : StatusBannerTone.error;
      });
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
      builder: (BuildContext _) =>
          _OfficerAlertDetailSheet(alert: alert, initialLanguage: _language),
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
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text('Command'),
            const SizedBox(width: AppSpacing.xs),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFF0284C7).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Officer',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: isDark
                      ? const Color(0xFF38BDF8)
                      : const Color(0xFF0284C7),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: borderColor),
        ),
        actions: <Widget>[
          if (widget.gisService != null && widget.incidentService != null)
            IconButton(
              tooltip: 'Open GIS command map',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => GisMapScreen(
                    incidentService: widget.incidentService!,
                    gisService: widget.gisService!,
                    allowLocationHistory: true,
                  ),
                ),
              ),
              icon: const Icon(Icons.map_outlined),
            ),
          IconButton(
            tooltip: _selectedTab == 0 ? 'Refresh alerts' : 'Refresh reports',
            onPressed: _selectedTab == 0
                ? (_isLoading ? null : _loadAlerts)
                : (_isLoadingIncidents ? null : _loadIncidents),
            icon: (_selectedTab == 0 ? _isLoading : _isLoadingIncidents)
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
        child: _selectedTab == 0
            ? _buildManageAlertsTab(context)
            : _buildCivilianReportsTab(context),
      ),
      floatingActionButton: _selectedTab == 0
          ? FloatingActionButton.extended(
              onPressed: _openCreateAlert,
              backgroundColor: colorScheme.primary,
              foregroundColor: colorScheme.onPrimary,
              elevation: 2,
              icon: const Icon(Icons.add_rounded),
              label: const Text('New Alert'),
            )
          : null,
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: borderColor)),
        ),
        child: NavigationBar(
          selectedIndex: _selectedTab,
          backgroundColor: colorScheme.surface,
          indicatorColor: colorScheme.surfaceContainerHighest,
          onDestinationSelected: (int index) {
            setState(() => _selectedTab = index);
          },
          destinations: const <NavigationDestination>[
            NavigationDestination(
              icon: Icon(Icons.campaign_outlined),
              selectedIcon: Icon(Icons.campaign_rounded),
              label: 'Manage Alerts',
            ),
            NavigationDestination(
              icon: Icon(Icons.assignment_outlined),
              selectedIcon: Icon(Icons.assignment_rounded),
              label: 'Civilian Reports',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildManageAlertsTab(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;

    return Column(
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
          child: Row(
            children: <Widget>[
              _SegmentedGroup<AlertLanguage>(
                selected: _language,
                items: AlertLanguage.values
                    .map((AlertLanguage l) => (l, l.label))
                    .toList(),
                onChanged: (AlertLanguage lang) {
                  setState(() => _language = lang);
                },
              ),
              const Spacer(),
              _SegmentedGroup<bool>(
                selected: _activeOnly,
                items: const <(bool, String)>[(true, 'Active'), (false, 'All')],
                onChanged: (bool next) {
                  if (_activeOnly != next) {
                    setState(() => _activeOnly = next);
                    _loadAlerts();
                  }
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadAlerts,
            color: colorScheme.primary,
            child: _buildAlertsList(context),
          ),
        ),
      ],
    );
  }

  Widget _buildAlertsList(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;

    if (_isLoading && _alerts.isEmpty) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.5));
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
            Icons.campaign_outlined,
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
            'Tap + New Alert to issue an emergency alert.',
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
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md,
        88,
      ),
      itemCount: _alerts.length + (_errorMessage != null ? 1 : 0),
      separatorBuilder: (BuildContext _, int _) =>
          const SizedBox(height: AppSpacing.sm),
      itemBuilder: (BuildContext context, int index) {
        if (_errorMessage != null && index == 0) {
          return DmeasStatusBanner(message: _errorMessage!, tone: _errorTone);
        }
        final int alertIndex = _errorMessage != null ? index - 1 : index;
        final EmergencyAlert alert = _alerts[alertIndex];
        return _OfficerAlertCard(
          alert: alert,
          language: _language,
          isResolving: _resolvingAlertId == alert.id,
          onTap: () => _openAlertDetail(alert),
          onResolve: alert.status == 'active'
              ? () => _confirmAndResolve(alert)
              : null,
        );
      },
    );
  }

  Widget _buildCivilianReportsTab(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;

    if (widget.incidentService == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Text(
            'Incident service unavailable.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    if (_isLoadingIncidents && _incidents.isEmpty) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.5));
    }

    if (_incidentsError != null && _incidents.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: <Widget>[
          const SizedBox(height: AppSpacing.xl),
          DmeasStatusBanner(
            message: _incidentsError!,
            tone: _incidentsErrorTone,
          ),
          const SizedBox(height: AppSpacing.md),
          Center(
            child: OutlinedButton.icon(
              onPressed: _loadIncidents,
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

    final List<IncidentReport> visibleIncidents = _incidentStatusFilter == null
        ? _incidents
        : _incidents
            .where(
              (IncidentReport r) =>
                  r.status.toLowerCase() == _incidentStatusFilter,
            )
            .toList();

    return Column(
      children: <Widget>[
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            border: Border(bottom: BorderSide(color: borderColor)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                for (final (String? statusKey, String label)
                    in _incidentFilterOptions) ...<Widget>[
                  ChoiceChip(
                    label: Text(label),
                    selected: _incidentStatusFilter == statusKey,
                    onSelected: (_) {
                      setState(() => _incidentStatusFilter = statusKey);
                    },
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                ],
              ],
            ),
          ),
        ),
        Expanded(
          child: visibleIncidents.isEmpty
              ? RefreshIndicator(
                  onRefresh: _loadIncidents,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(AppSpacing.xl),
                    children: <Widget>[
                      const SizedBox(height: 64),
                      Icon(
                        Icons.assignment_turned_in_outlined,
                        size: 44,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        _incidentStatusFilter == null
                            ? 'No civilian reports yet'
                            : 'No ${_capitalize(_incidentStatusFilter!)} reports',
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
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadIncidents,
                  color: colorScheme.primary,
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(AppSpacing.md),
                    itemCount: visibleIncidents.length,
                    separatorBuilder: (BuildContext _, int _) =>
                        const SizedBox(height: AppSpacing.sm),
                    itemBuilder: (BuildContext context, int index) {
                      final IncidentReport report = visibleIncidents[index];
                      final Color sevColor = _severityColor(report.severity);
                      final Color statusColor = _incidentStatusColor(
                        report.status,
                      );
                      return Material(
                        color: colorScheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => _openIncidentReviewSheet(report),
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: borderColor),
                            ),
                            child: IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  Container(width: 4, color: sevColor),
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.all(
                                        AppSpacing.md,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Row(
                                            children: <Widget>[
                                              Expanded(
                                                child: Text(
                                                  '${_capitalize(report.disasterType)} · ${report.district}',
                                                  style: theme
                                                      .textTheme
                                                      .titleSmall
                                                      ?.copyWith(
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: statusColor.withValues(
                                                    alpha: 0.14,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  _capitalize(report.status),
                                                  style: theme
                                                      .textTheme
                                                      .labelSmall
                                                      ?.copyWith(
                                                        color: statusColor,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                ),
                                              ),
                                            ],
                                          ),
                              const SizedBox(height: 4),
                              Text(
                                report.locationText,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                report.description,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              if (report.latitude != null &&
                                  report.longitude != null) ...<Widget>[
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: AppSpacing.xs,
                                  runSpacing: AppSpacing.xs,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: <Widget>[
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            colorScheme.surfaceContainerHighest,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        border: Border.all(color: borderColor),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          const Icon(
                                            Icons.my_location_rounded,
                                            size: 12,
                                            color: Color(0xFF0284C7),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            LocationHelper.formatCoordinates(
                                              report.latitude!,
                                              report.longitude!,
                                            ),
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                                  color: colorScheme.onSurface,
                                                  fontWeight: FontWeight.w600,
                                                  fontFeatures:
                                                      const <FontFeature>[
                                                        FontFeature.tabularFigures(),
                                                      ],
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () {
                                        Navigator.of(context).push(
                                          MaterialPageRoute<void>(
                                            builder: (BuildContext _) =>
                                                IncidentMapScreen(
                                                  report: report,
                                                  incidentService: widget.incidentService,
                                                ),
                                          ),
                                        );
                                      },
                                      icon: const Icon(
                                        Icons.map_outlined,
                                        size: 14,
                                      ),
                                      label: const Text('View on Map'),
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(0, 30),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        visualDensity: VisualDensity.compact,
                                        textStyle: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              if (report.reporterName != null) ...<Widget>[
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                  'Reported by ${report.reporterName!}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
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
                          ),
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

class _OfficerAlertCard extends StatelessWidget {
  const _OfficerAlertCard({
    required this.alert,
    required this.language,
    required this.isResolving,
    required this.onTap,
    this.onResolve,
  });

  final EmergencyAlert alert;
  final AlertLanguage language;
  final bool isResolving;
  final VoidCallback onTap;
  final VoidCallback? onResolve;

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
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: severityColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                _capitalize(alert.severity),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: severityColor,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Text(
                              _capitalize(alert.disasterType),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              _capitalize(alert.status),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: alert.status == 'active'
                                    ? AppColors.successLight
                                    : colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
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
                        const SizedBox(height: AppSpacing.xs),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(
                              0xFF059669,
                            ).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const Icon(
                                Icons.verified_user_outlined,
                                size: 13,
                                color: Color(0xFF059669),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Safe check-ins: ${alert.safeCount}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: const Color(0xFF059669),
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                alert.isNational
                                    ? 'All Districts'
                                    : alert.targetDistricts.join(', '),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (onResolve != null) ...<Widget>[
                              const SizedBox(width: AppSpacing.sm),
                              OutlinedButton(
                                onPressed: isResolving ? null : onResolve,
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(84, 34),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 4,
                                  ),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: isResolving
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Text('Resolve'),
                              ),
                            ],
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
}

class _OfficerAlertDetailSheet extends StatefulWidget {
  const _OfficerAlertDetailSheet({
    required this.alert,
    required this.initialLanguage,
  });

  final EmergencyAlert alert;
  final AlertLanguage initialLanguage;

  @override
  State<_OfficerAlertDetailSheet> createState() =>
      _OfficerAlertDetailSheetState();
}

class _OfficerAlertDetailSheetState extends State<_OfficerAlertDetailSheet> {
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

    return SafeArea(
      top: false,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.68,
        minChildSize: 0.45,
        maxChildSize: 0.9,
        builder: (BuildContext context, ScrollController scrollController) {
          return ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              AppSpacing.xl,
            ),
            children: <Widget>[
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: borderColor,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _SegmentedGroup<AlertLanguage>(
                selected: _language,
                items: AlertLanguage.values
                    .map((AlertLanguage l) => (l, l.label))
                    .toList(),
                onChanged: (AlertLanguage lang) {
                  setState(() => _language = lang);
                },
              ),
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
              Text(
                'Districts: ${widget.alert.isNational ? 'All Districts' : widget.alert.targetDistricts.join(', ')}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SegmentedGroup<T> extends StatelessWidget {
  const _SegmentedGroup({
    required this.selected,
    required this.items,
    required this.onChanged,
  });

  final T selected;
  final List<(T, String)> items;
  final ValueChanged<T> onChanged;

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
          for (final (T value, String label) in items)
            GestureDetector(
              onTap: () => onChanged(value),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: selected == value
                      ? colorScheme.primary
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: selected == value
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

class _OfficerIncidentReviewSheet extends StatefulWidget {
  const _OfficerIncidentReviewSheet({
    required this.report,
    required this.incidentService,
    this.authorityDispatchService,
  });

  final IncidentReport report;
  final IncidentService incidentService;
  final HttpAuthorityDispatchService? authorityDispatchService;

  @override
  State<_OfficerIncidentReviewSheet> createState() =>
      _OfficerIncidentReviewSheetState();
}

class _OfficerIncidentReviewSheetState
    extends State<_OfficerIncidentReviewSheet> {
  final TextEditingController _notesController = TextEditingController();
  bool _isSaving = false;
  bool _broadcastAlert = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _notesController.text = widget.report.reviewNotes ?? '';
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  List<(String, String)> get _availableActions {
    return switch (widget.report.status) {
      'pending' => const <(String, String)>[
        ('verified', 'Verify'),
        ('rejected', 'Reject'),
      ],
      'verified' => const <(String, String)>[
        ('dispatched', 'Dispatch Team'),
        ('rejected', 'Reject'),
      ],
      'dispatched' => const <(String, String)>[
        ('resolved', 'Mark Resolved'),
      ],
      _ => const <(String, String)>[],
    };
  }

  Future<void> _applyStatus(String status) async {
    setState(() {
      _isSaving = true;
      _error = null;
    });

    final ServiceResult<IncidentReport> res = await widget.incidentService
        .updateIncidentStatus(
          incidentId: widget.report.id,
          status: status,
          reviewNotes: _notesController.text.trim(),
          broadcastAlert: status == 'verified' ? _broadcastAlert : null,
        );

    if (!mounted) return;
    setState(() => _isSaving = false);

    if (res.isSuccess) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() => _error = res.message);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final List<(String, String)> actions = _availableActions;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.md,
          AppSpacing.lg,
          MediaQuery.viewInsetsOf(context).bottom + AppSpacing.lg,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '${_capitalize(widget.report.disasterType)} · ${widget.report.district}',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${widget.report.locationText} · Status: ${_capitalize(widget.report.status)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(widget.report.description, style: theme.textTheme.bodyMedium),
              if (widget.report.latitude != null &&
                  widget.report.longitude != null) ...<Widget>[
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: <Widget>[
                    const Icon(
                      Icons.my_location_rounded,
                      size: 15,
                      color: Color(0xFF0284C7),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'GPS: ${LocationHelper.formatCoordinates(widget.report.latitude!, widget.report.longitude!)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (BuildContext _) =>
                                IncidentMapScreen(report: widget.report, incidentService: widget.incidentService),
                          ),
                        );
                      },
                      icon: const Icon(Icons.map_outlined, size: 15),
                      label: const Text('View on Map'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ],
                ),
              ],
              if (widget.report.reporterName != null) ...<Widget>[
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'Reporter: ${widget.report.reporterName!}${widget.report.reporterPhone != null ? ' (${widget.report.reporterPhone!})' : ''}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (widget.report.reporterPhone != null &&
                        widget.report.reporterPhone!.trim().isNotEmpty) ...<Widget>[
                      const SizedBox(width: AppSpacing.xs),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final String phone =
                              widget.report.reporterPhone!.trim();
                          final Uri telUri = Uri(scheme: 'tel', path: phone);
                          try {
                            final bool ok = await launchUrl(telUri);
                            if (!ok && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Call $phone')),
                              );
                            }
                          } catch (_) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Call $phone')),
                              );
                            }
                          }
                        },
                        icon: const Icon(Icons.call_rounded, size: 15),
                        label: const Text('Call'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 34),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
              if (widget.authorityDispatchService != null) ...<Widget>[
                const SizedBox(height: AppSpacing.md),
                OutlinedButton.icon(
                  onPressed: _isSaving ? null : () {
                    Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => OfficerDispatchScreen(
                        report: widget.report,
                        service: widget.authorityDispatchService!,
                      ),
                    ));
                  },
                  icon: const Icon(Icons.hub_outlined),
                  label: const Text('Authority Coordination & Dispatch'),
                ),
              ],
              if (_error != null) ...<Widget>[
                const SizedBox(height: AppSpacing.md),
                DmeasStatusBanner(
                  message: _error!,
                  tone: StatusBannerTone.error,
                ),
              ],
              if (actions.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _notesController,
                  enabled: !_isSaving,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Review Notes (Optional)',
                    hintText: 'Add verification or dispatch notes...',
                  ),
                ),
                if (widget.report.status == 'pending') ...<Widget>[
                  const SizedBox(height: AppSpacing.xs),
                  CheckboxListTile(
                    value: _broadcastAlert,
                    onChanged: _isSaving
                        ? null
                        : (bool? next) {
                            setState(() => _broadcastAlert = next ?? true);
                          },
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    dense: true,
                    title: Text(
                      'Broadcast Alert to ${widget.report.district} Civilians',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: <Widget>[
                    for (final (String status, String label) in actions)
                      status == 'rejected'
                          ? OutlinedButton(
                              onPressed: _isSaving
                                  ? null
                                  : () => _applyStatus(status),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(96, 42),
                                side: const BorderSide(
                                  color: Color(0xFFDC2626),
                                ),
                              ),
                              child: Text(
                                label,
                                style: const TextStyle(
                                  color: Color(0xFFDC2626),
                                ),
                              ),
                            )
                          : FilledButton(
                              onPressed: _isSaving
                                  ? null
                                  : () => _applyStatus(status),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(104, 42),
                              ),
                              child: Text(label),
                            ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Color _incidentStatusColor(String status) {
  return switch (status.toLowerCase()) {
    'verified' => const Color(0xFF0284C7),
    'dispatched' => const Color(0xFF7C3AED),
    'resolved' => const Color(0xFF059669),
    'rejected' => const Color(0xFFDC2626),
    _ => const Color(0xFFEA580C),
  };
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

String _capitalize(String raw) {
  if (raw.isEmpty) return raw;
  return '${raw[0].toUpperCase()}${raw.substring(1)}';
}
