import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:dmeas_mobile/core/theme/app_colors.dart';

/// Restrained neutral concentric rings backdrop for the Splash screen.
class RadarBackdrop extends StatefulWidget {
  const RadarBackdrop({
    super.key,
    required this.child,
    this.ringCenterYFraction = 0.43,
  });

  final Widget child;
  final double ringCenterYFraction;

  @override
  State<RadarBackdrop> createState() => _RadarBackdropState();
}

class _RadarBackdropState extends State<RadarBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _controller.stop();
      _controller.value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final bool disableAnimations = MediaQuery.disableAnimationsOf(context);

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ColoredBox(
          color: isDark ? AppColors.darkBackground : AppColors.lightBackground,
        ),
        AnimatedBuilder(
          animation: _controller,
          builder: (BuildContext context, Widget? _) {
            return CustomPaint(
              painter: _RadarBackdropPainter(
                isDark: isDark,
                centerYFraction: widget.ringCenterYFraction,
                pulseValue: disableAnimations
                    ? 0.5
                    : (math.sin(_controller.value * 2 * math.pi) + 1) / 2,
              ),
            );
          },
        ),
        widget.child,
      ],
    );
  }
}

class _RadarBackdropPainter extends CustomPainter {
  const _RadarBackdropPainter({
    required this.isDark,
    required this.centerYFraction,
    required this.pulseValue,
  });

  final bool isDark;
  final double centerYFraction;
  final double pulseValue;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height * centerYFraction);
    final double baseRadius = math.min(size.width, size.height) * 0.24;

    final Color ringColor = isDark
        ? AppColors.darkBorder.withValues(alpha: 0.7)
        : AppColors.lightRadarRing.withValues(alpha: 0.55);

    final Paint ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = ringColor;

    final List<double> radii = <double>[
      baseRadius * 0.85,
      baseRadius * 1.35,
      baseRadius * 1.85,
      baseRadius * 2.35,
    ];

    for (final double radius in radii) {
      canvas.drawCircle(center, radius, ringPaint);
    }

    // Subtle neutral + single warm signal dot (no neon cyan glow)
    final double dotAlpha = 0.45 + (pulseValue * 0.3);
    canvas.drawCircle(
      Offset(center.dx - (baseRadius * 1.25), center.dy - (baseRadius * 0.95)),
      3.0,
      Paint()..color = AppColors.orange.withValues(alpha: dotAlpha),
    );
  }

  @override
  bool shouldRepaint(covariant _RadarBackdropPainter oldDelegate) {
    return oldDelegate.isDark != isDark ||
        oldDelegate.pulseValue != pulseValue ||
        oldDelegate.centerYFraction != centerYFraction;
  }
}
