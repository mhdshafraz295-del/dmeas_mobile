import 'package:flutter/material.dart';

/// Neutral Zinc / Charcoal color tokens for DMEAS Light and Dark themes,
/// matching the DMEAS Admin Web Dashboard without neon cyan or navy tints.
abstract final class AppColors {
  // Core Brand & Accent Tokens (restrained, neutral-first)
  static const Color navy = Color(0xFF18181B);
  static const Color navyDeep = Color(0xFF09090B);
  static const Color cyan = Color(0xFF52525B);
  static const Color cyanBright = Color(0xFF2563EB);
  static const Color cyanSoft = Color(0xFF60A5FA);
  static const Color orange = Color(0xFFEA580C);

  // Light Mode — Neutral Zinc
  static const Color lightBackground = Color(0xFFF4F4F5);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceVariant = Color(0xFFF4F4F5);
  static const Color lightBorder = Color(0xFFE4E4E7);
  static const Color lightOutlinedBorder = Color(0xFFD4D4D8);
  static const Color lightTextPrimary = Color(0xFF18181B);
  static const Color lightTextSecondary = Color(0xFF71717A);
  static const Color lightRadarRing = Color(0xFFD4D4D8);

  // Dark Mode — Neutral Charcoal (zero navy tint, zero neon cyan)
  static const Color darkBackground = Color(0xFF09090B);
  static const Color darkSurface = Color(0xFF121215);
  static const Color darkSurfaceVariant = Color(0xFF18181B);
  static const Color darkBorder = Color(0xFF27272A);
  static const Color darkFocusBorder = Color(0xFF52525B);
  static const Color darkTextPrimary = Color(0xFFFAFAFA);
  static const Color darkTextSecondary = Color(0xFFA1A1AA);
  static const Color darkSubtitleCyan = Color(0xFFA1A1AA);
  static const Color darkRadarRing = Color(0xFF27272A);

  // Semantic Status Colors
  static const Color errorLight = Color(0xFFDC2626);
  static const Color errorDark = Color(0xFFF87171);
  static const Color warningLight = Color(0xFFEA580C);
  static const Color warningDark = Color(0xFFFB923C);
  static const Color successLight = Color(0xFF059669);
  static const Color successDark = Color(0xFF34D399);
  static const Color infoLight = Color(0xFF0284C7);
  static const Color infoDark = Color(0xFF60A5FA);
}
