import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dmeas_mobile/app/routes.dart';
import 'package:dmeas_mobile/core/constants/app_constants.dart';
import 'package:dmeas_mobile/core/services/location_helper.dart';
import 'package:dmeas_mobile/core/theme/app_colors.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/features/alerts/models/emergency_alert.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/auth/models/user_role.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';
import 'package:dmeas_mobile/features/settings/services/theme_service.dart';

/// Tab 4 — Minimalist Government-Grade Account Screen:
/// 1. Profile Header Card (Name, Email/Phone, Role badge)
/// 2. Preferences (Home District 25-district selector, Language EN/සි/தமிழ்,
///    Appearance, Alert Notifications switch)
/// 3. App Info / Version & Destructive Sign Out with confirmation dialog
class AccountScreen extends StatefulWidget {
  const AccountScreen({
    super.key,
    required this.authRepository,
    required this.preferredLanguage,
    required this.onLanguageChanged,
    this.locationHelper = const LocationHelper(),
  });

  final AuthRepository authRepository;
  final AlertLanguage preferredLanguage;
  final ValueChanged<AlertLanguage> onLanguageChanged;
  final LocationHelper locationHelper;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  static const String _prefNotificationsKey = 'dmeas_notifications_enabled';
  static const String _prefHomeDistrictKey = 'dmeas_home_district';
  static const String _appVersion = 'v1.0.0';

  AuthSession? _session;
  bool _isLoading = true;
  bool _isSigningOut = false;
  bool _notificationsEnabled = true;
  String _homeDistrict = 'Colombo';

  @override
  void initState() {
    super.initState();
    _loadState();
  }

  Future<void> _loadState() async {
    final AuthSession? session = await widget.authRepository
        .checkCurrentSession();
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final bool notif = prefs.getBool(_prefNotificationsKey) ?? true;
    String? savedDistrict = prefs.getString(_prefHomeDistrictKey);

    if (savedDistrict == null ||
        !AppConstants.sriLankaDistricts.contains(savedDistrict)) {
      final ResolvedLocation? loc = await widget.locationHelper
          .fetchCurrentLocation(reverseGeocode: false);
      savedDistrict = LocationHelper.safeDistrictName(
        loc?.matchedDistrict,
        latitude: loc?.latitude,
        longitude: loc?.longitude,
      );
    }

    if (!mounted) return;
    setState(() {
      _session = session;
      _notificationsEnabled = notif;
      _homeDistrict = savedDistrict!;
      _isLoading = false;
    });
  }

  Future<void> _setHomeDistrict(String? district) async {
    if (district == null || district == _homeDistrict) return;
    setState(() => _homeDistrict = district);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefHomeDistrictKey, district);
  }

  Future<void> _toggleNotifications(bool value) async {
    setState(() => _notificationsEnabled = value);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefNotificationsKey, value);
  }

  Future<void> _confirmSignOut() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Sign out?'),
          content: const Text('You will need to sign in again to access DMEAS.'),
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
                minimumSize: const Size(88, 40),
              ),
              child: const Text('Sign Out'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted || _isSigningOut) return;
    setState(() => _isSigningOut = true);
    await widget.authRepository.logout();
    if (!mounted) return;
    Navigator.of(
      context,
    ).pushNamedAndRemoveUntil(AppRoutes.welcome, (_) => false);
  }

  String _initials(String name) {
    final List<String> parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return 'DM';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  (String, Color) _roleMeta(UserRole? role, ColorScheme colorScheme) {
    return switch (role) {
      UserRole.administrator => ('Admin', const Color(0xFF7C3AED)),
      UserRole.officer => ('Responder', const Color(0xFF0284C7)),
      _ => ('Civilian', colorScheme.onSurface),
    };
  }

  String _languageShortLabel(AlertLanguage lang) {
    return switch (lang) {
      AlertLanguage.en => 'EN',
      AlertLanguage.si => 'සි',
      AlertLanguage.ta => 'தமிழ்',
    };
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;
    final ThemeService? themeService = context
        .dependOnInheritedWidgetOfExactType<ThemeScope>()
        ?.notifier;
    final ThemeMode currentThemeMode =
        themeService?.themeMode ?? ThemeMode.system;
    final UserProfile? user = _session?.user;
    final (String roleLabel, Color roleColor) = _roleMeta(
      user?.role,
      colorScheme,
    );

    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: const Text('Account'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: borderColor),
        ),
      ),
      body: SafeArea(
        top: false,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2.5))
            : ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: <Widget>[
                  // 1. Profile Header Card
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: colorScheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: borderColor),
                    ),
                    child: Row(
                      children: <Widget>[
                        CircleAvatar(
                          radius: 26,
                          backgroundColor: colorScheme.surfaceContainerHighest,
                          child: Text(
                            _initials(user?.fullName ?? ''),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                user?.fullName.isNotEmpty == true
                                    ? user!.fullName
                                    : 'User',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                user?.email ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              if (user?.phoneNumber.isNotEmpty == true) ...<Widget>[
                                const SizedBox(height: 2),
                                Text(
                                  user!.phoneNumber,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                    fontFeatures: const <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: <Widget>[
                            _MetaPill(label: roleLabel, color: roleColor),
                            if (user?.emailVerified == true) ...<Widget>[
                              const SizedBox(height: 4),
                              const _MetaPill(
                                label: 'Verified',
                                color: Color(0xFF059669),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: AppSpacing.md),

                  // 2. Preferences Section
                  Text(
                    'Preferences',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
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
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        // Home District 25-district dropdown
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: 10,
                          ),
                          child: Row(
                            children: <Widget>[
                              Icon(
                                Icons.location_on_outlined,
                                size: 18,
                                color: colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 12),
                              Text(
                                'Home District',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: _homeDistrict,
                                  isDense: true,
                                  dropdownColor: colorScheme.surface,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  items: AppConstants.sriLankaDistricts
                                      .map(
                                        (String d) => DropdownMenuItem<String>(
                                          value: d,
                                          child: Text(d),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: _setHomeDistrict,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 1, color: borderColor),

                        // Language EN / සි / தமிழ்
                        Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                'Language',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 8),
                              _SegmentedOptionRow<AlertLanguage>(
                                selected: widget.preferredLanguage,
                                options: AlertLanguage.values
                                    .map(
                                      (AlertLanguage l) =>
                                          (l, _languageShortLabel(l)),
                                    )
                                    .toList(),
                                onChanged: widget.onLanguageChanged,
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 1, color: borderColor),

                        // Appearance System / Light / Dark
                        Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                'Appearance',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 8),
                              _SegmentedOptionRow<ThemeMode>(
                                selected: currentThemeMode,
                                options: const <(ThemeMode, String)>[
                                  (ThemeMode.system, 'System'),
                                  (ThemeMode.light, 'Light'),
                                  (ThemeMode.dark, 'Dark'),
                                ],
                                onChanged: (ThemeMode mode) {
                                  themeService?.setThemeMode(mode);
                                },
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 1, color: borderColor),

                        // Alert Notifications Switch
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: 8,
                          ),
                          child: Row(
                            children: <Widget>[
                              Icon(
                                Icons.notifications_none_rounded,
                                size: 18,
                                color: colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      'Alert Notifications',
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                    Text(
                                      'Critical & Official alerts',
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch.adaptive(
                                value: _notificationsEnabled,
                                onChanged: _toggleNotifications,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: AppSpacing.md),

                  // 3. App Info & Sign Out
                  Container(
                    decoration: BoxDecoration(
                      color: colorScheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: borderColor),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: 13,
                          ),
                          child: Row(
                            children: <Widget>[
                              Icon(
                                Icons.info_outline_rounded,
                                size: 18,
                                color: colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'App Info',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                'DMEAS $_appVersion',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 1, color: borderColor),
                        InkWell(
                          onTap: _isSigningOut ? null : _confirmSignOut,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                              vertical: 14,
                            ),
                            child: Row(
                              children: <Widget>[
                                const Icon(
                                  Icons.logout_rounded,
                                  size: 18,
                                  color: Color(0xFFDC2626),
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  'Sign Out',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: const Color(0xFFDC2626),
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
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

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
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

class _SegmentedOptionRow<T> extends StatelessWidget {
  const _SegmentedOptionRow({
    required this.selected,
    required this.options,
    required this.onChanged,
  });

  final T selected;
  final List<(T, String)> options;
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
        children: <Widget>[
          for (final (T value, String label) in options)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(value),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: selected == value
                        ? colorScheme.primary
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: selected == value
                          ? colorScheme.onPrimary
                          : colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
