import 'package:flutter/material.dart';
import 'package:dmeas_mobile/core/constants/app_constants.dart';
import 'package:dmeas_mobile/core/constants/app_strings.dart';
import 'package:dmeas_mobile/core/theme/app_colors.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';

/// Displays the approved DMEAS shield & radar emblem, automatically selecting
/// the light or dark asset variant while preserving its 1:1 aspect ratio.
class DmeasLogo extends StatelessWidget {
  const DmeasLogo({
    super.key,
    this.emblemSize = 112,
    this.showWordmark = false,
    this.showFullName = false,
    this.wordmarkFontSize = 36,
  });

  final double emblemSize;
  final bool showWordmark;
  final bool showFullName;
  final double wordmarkFontSize;

  @override
  Widget build(BuildContext context) {
    final Brightness brightness = Theme.of(context).brightness;
    final bool isDark = brightness == Brightness.dark;
    final String assetPath = isDark
        ? AppConstants.logoDarkAsset
        : AppConstants.logoLightAsset;

    final Color wordmarkColor = isDark
        ? AppColors.darkTextPrimary
        : AppColors.navy;
    final Color subtitleColor = isDark
        ? AppColors.darkSubtitleCyan
        : AppColors.navy;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Semantics(
          label: 'DMEAS shield and radar emblem',
          image: true,
          child: SizedBox(
            width: emblemSize,
            height: emblemSize,
            child: Image.asset(
              assetPath,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
            ),
          ),
        ),
        if (showWordmark) ...<Widget>[
          const SizedBox(height: AppSpacing.xs),
          Text(
            AppStrings.appName,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
              fontSize: wordmarkFontSize,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.5,
              color: wordmarkColor,
            ),
          ),
        ],
        if (showFullName) ...<Widget>[
          const SizedBox(height: AppSpacing.xxs),
          Text(
            '${AppStrings.appFullNameLine1}\n${AppStrings.appFullNameLine2}',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.75,
              height: 1.38,
              color: subtitleColor,
            ),
          ),
        ],
      ],
    );
  }
}
