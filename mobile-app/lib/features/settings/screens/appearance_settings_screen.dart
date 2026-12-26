import 'package:flutter/material.dart';
import 'package:dmeas_mobile/core/constants/app_strings.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/widgets/responsive_form_scaffold.dart';
import 'package:dmeas_mobile/features/settings/services/theme_service.dart';

/// Minimalist Appearance Settings screen supporting System, Light, and Dark.
class AppearanceSettingsScreen extends StatelessWidget {
  const AppearanceSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ThemeService themeService = ThemeScope.of(context);
    final ThemeMode currentMode = themeService.themeMode;

    return ResponsiveFormScaffold(
      title: AppStrings.appearanceTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const SizedBox(height: AppSpacing.xs),
          _ThemeOptionTile(
            mode: ThemeMode.system,
            selected: currentMode == ThemeMode.system,
            icon: Icons.brightness_auto_rounded,
            title: AppStrings.themeSystemTitle,
            subtitle: AppStrings.themeSystemSubtitle,
            onTap: () => themeService.setThemeMode(ThemeMode.system),
          ),
          const SizedBox(height: AppSpacing.sm),
          _ThemeOptionTile(
            mode: ThemeMode.light,
            selected: currentMode == ThemeMode.light,
            icon: Icons.light_mode_rounded,
            title: AppStrings.themeLightTitle,
            subtitle: AppStrings.themeLightSubtitle,
            onTap: () => themeService.setThemeMode(ThemeMode.light),
          ),
          const SizedBox(height: AppSpacing.sm),
          _ThemeOptionTile(
            mode: ThemeMode.dark,
            selected: currentMode == ThemeMode.dark,
            icon: Icons.dark_mode_rounded,
            title: AppStrings.themeDarkTitle,
            subtitle: AppStrings.themeDarkSubtitle,
            onTap: () => themeService.setThemeMode(ThemeMode.dark),
          ),
          const SizedBox(height: AppSpacing.xl),
        ],
      ),
    );
  }
}

class _ThemeOptionTile extends StatelessWidget {
  const _ThemeOptionTile({
    required this.mode,
    required this.selected,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final ThemeMode mode;
  final bool selected;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final Color borderColor = selected
        ? colorScheme.primary
        : colorScheme.outline;

    return Semantics(
      selected: selected,
      button: true,
      label: '$title. $subtitle',
      child: Material(
        color: colorScheme.surface,
        borderRadius: AppRadii.cardRadius,
        child: InkWell(
          borderRadius: AppRadii.cardRadius,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 72),
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              borderRadius: AppRadii.cardRadius,
              border: Border.all(
                color: borderColor,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: AppRadii.inputRadius,
                  ),
                  child: Icon(
                    icon,
                    size: 20,
                    color: selected
                        ? colorScheme.onSurface
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 20,
                  color: selected
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
