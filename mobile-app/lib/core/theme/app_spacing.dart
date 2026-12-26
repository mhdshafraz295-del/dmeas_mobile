import 'package:flutter/material.dart';

/// Consistent spacing and border radius tokens across all DMEAS screens.
abstract final class AppSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;

  static const EdgeInsets screenPadding = EdgeInsets.symmetric(
    horizontal: lg,
    vertical: md,
  );
}

abstract final class AppRadii {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double pill = 28;

  static final BorderRadius cardRadius = BorderRadius.circular(lg);
  static final BorderRadius inputRadius = BorderRadius.circular(md);
  static final BorderRadius buttonRadius = BorderRadius.circular(md);
}
