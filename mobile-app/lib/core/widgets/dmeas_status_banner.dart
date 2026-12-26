import 'package:flutter/material.dart';
import 'package:dmeas_mobile/core/theme/app_colors.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';

enum StatusBannerTone { info, warning, error, success }

/// Inline status banner used for honest backend-unavailable notices,
/// security reminders, and validation or state feedback.
class DmeasStatusBanner extends StatelessWidget {
  const DmeasStatusBanner({
    super.key,
    required this.message,
    this.title,
    this.tone = StatusBannerTone.info,
    this.icon,
  });

  final String? title;
  final String message;
  final StatusBannerTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accentColor = switch (tone) {
      StatusBannerTone.info =>
        isDark ? AppColors.infoDark : AppColors.infoLight,
      StatusBannerTone.warning =>
        isDark ? AppColors.warningDark : AppColors.warningLight,
      StatusBannerTone.error =>
        isDark ? AppColors.errorDark : AppColors.errorLight,
      StatusBannerTone.success =>
        isDark ? AppColors.successDark : AppColors.successLight,
    };

    final IconData resolvedIcon =
        icon ??
        switch (tone) {
          StatusBannerTone.info => Icons.info_outline_rounded,
          StatusBannerTone.warning => Icons.cloud_off_rounded,
          StatusBannerTone.error => Icons.error_outline_rounded,
          StatusBannerTone.success => Icons.check_circle_outline_rounded,
        };

    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: accentColor.withValues(alpha: isDark ? 0.14 : 0.09),
          borderRadius: AppRadii.inputRadius,
          border: Border.all(
            color: accentColor.withValues(alpha: isDark ? 0.42 : 0.32),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(resolvedIcon, color: accentColor, size: 22),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (title != null) ...<Widget>[
                    Text(
                      title!,
                      style: Theme.of(
                        context,
                      ).textTheme.titleSmall?.copyWith(color: accentColor),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                  ],
                  Text(
                    message,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurface,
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
