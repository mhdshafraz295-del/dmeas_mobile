import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dmeas_mobile/core/services/location_helper.dart';
import 'package:dmeas_mobile/core/theme/app_colors.dart';
import 'package:dmeas_mobile/features/alerts/models/emergency_alert.dart';
import 'package:dmeas_mobile/features/alerts/screens/alerts_feed_screen.dart';
import 'package:dmeas_mobile/features/alerts/services/http_alert_service.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';
import 'package:dmeas_mobile/features/civilian/screens/account_screen.dart';
import 'package:dmeas_mobile/features/civilian/screens/emergency_screen.dart';
import 'package:dmeas_mobile/features/incidents/screens/report_hub_screen.dart';
import 'package:dmeas_mobile/features/incidents/services/http_incident_service.dart';
import 'package:dmeas_mobile/features/gis/screens/gis_map_screen.dart';
import 'package:dmeas_mobile/features/gis/services/http_gis_service.dart';

/// 4-Tab Civilian Shell: Alerts | Report | Emergency | Account.
class CivilianShell extends StatefulWidget {
  const CivilianShell({
    super.key,
    required this.authRepository,
    required this.alertService,
    required this.incidentService,
    this.locationHelper = const LocationHelper(),
    this.gisService,
  });

  final AuthRepository authRepository;
  final AlertService alertService;
  final IncidentService incidentService;
  final LocationHelper locationHelper;
  final GisDataService? gisService;

  @override
  State<CivilianShell> createState() => _CivilianShellState();
}

class _CivilianShellState extends State<CivilianShell> {
  static const String _prefLangKey = 'dmeas_preferred_alert_language';
  late final GisDataService _gisService =
      widget.gisService ?? HttpGisService(authRepository: widget.authRepository);

  int _selectedIndex = 0;
  AlertLanguage _preferredLanguage = AlertLanguage.en;

  @override
  void initState() {
    super.initState();
    _loadPreferredLanguage();
  }

  Future<void> _loadPreferredLanguage() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? saved = prefs.getString(_prefLangKey);
    if (!mounted || saved == null) return;
    final AlertLanguage resolved = switch (saved) {
      'si' => AlertLanguage.si,
      'ta' => AlertLanguage.ta,
      _ => AlertLanguage.en,
    };
    if (resolved != _preferredLanguage) {
      setState(() => _preferredLanguage = resolved);
    }
  }

  Future<void> _setPreferredLanguage(AlertLanguage lang) async {
    setState(() => _preferredLanguage = lang);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefLangKey, lang.name);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;

    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: <Widget>[
          AlertsFeedScreen(
            authRepository: widget.authRepository,
            alertService: widget.alertService,
            incidentService: widget.incidentService,
            locationHelper: widget.locationHelper,
            initialLanguage: _preferredLanguage,
            onLanguageChanged: _setPreferredLanguage,
            showAccountMenu: false,
          ),
          ReportHubScreen(
            incidentService: widget.incidentService,
            locationHelper: widget.locationHelper,
          ),
          EmergencyScreen(
            incidentService: widget.incidentService,
            locationHelper: widget.locationHelper,
            onSosDispatched: (_) => setState(() => _selectedIndex = 1),
          ),
          AccountScreen(
            authRepository: widget.authRepository,
            preferredLanguage: _preferredLanguage,
            onLanguageChanged: _setPreferredLanguage,
            locationHelper: widget.locationHelper,
          ),
          GisMapScreen(
            incidentService: widget.incidentService,
            gisService: _gisService,
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: borderColor)),
        ),
        child: NavigationBar(
          selectedIndex: _selectedIndex,
          backgroundColor: colorScheme.surface,
          indicatorColor: colorScheme.surfaceContainerHighest,
          onDestinationSelected: (int index) {
            setState(() => _selectedIndex = index);
          },
          destinations: const <NavigationDestination>[
            NavigationDestination(
              icon: Icon(Icons.notifications_outlined),
              selectedIcon: Icon(Icons.notifications_rounded),
              label: 'Alerts',
            ),
            NavigationDestination(
              icon: Icon(Icons.report_outlined),
              selectedIcon: Icon(Icons.report_rounded),
              label: 'Report',
            ),
            NavigationDestination(
              icon: Icon(Icons.health_and_safety_outlined),
              selectedIcon: Icon(Icons.health_and_safety_rounded),
              label: 'Emergency',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline_rounded),
              selectedIcon: Icon(Icons.person_rounded),
              label: 'Account',
            ),
            NavigationDestination(
              icon: Icon(Icons.map_outlined),
              selectedIcon: Icon(Icons.map_rounded),
              label: 'GIS Map',
            ),
          ],
        ),
      ),
    );
  }
}
