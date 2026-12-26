import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Seamless, borderless animated radar hero displaying the transparent
/// Sri Lanka island cutout centered over concentric blue radar rings and
/// a continuously rotating 360° blue sweep cone.
class SriLankaRadarHero extends StatefulWidget {
  const SriLankaRadarHero({super.key, this.maxSize = 272});

  final double maxSize;

  static const String cutoutAsset = 'assets/images/sri_lanka_cutout.png';

  @override
  State<SriLankaRadarHero> createState() => _SriLankaRadarHeroState();
}

class _SriLankaRadarHeroState extends State<SriLankaRadarHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _controller.stop();
      _controller.value = 0.12;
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
    final Size screen = MediaQuery.sizeOf(context);
    final double responsiveSize = math.min(
      widget.maxSize,
      math.min(screen.width - 64, screen.height * 0.34).clamp(196.0, widget.maxSize),
    );

    return Semantics(
      label: 'Animated Sri Lanka emergency alert radar',
      child: SizedBox(
        width: responsiveSize,
        height: responsiveSize,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            // 1. Static concentric radar rings & crosshairs
            Positioned.fill(
              child: CustomPaint(
                painter: _RadarGridPainter(isDark: isDark),
              ),
            ),

            // 2. Continuously rotating blue radar sweep cone
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (BuildContext context, Widget? child) {
                  return Transform.rotate(
                    angle: _controller.value * 2 * math.pi,
                    child: child,
                  );
                },
                child: CustomPaint(
                  painter: _RadarSweepPainter(isDark: isDark),
                ),
              ),
            ),

            // 3. Stationary transparent Sri Lanka island cutout
            SizedBox(
              width: responsiveSize * 0.60,
              height: responsiveSize * 0.60,
              child: Image.asset(
                SriLankaRadarHero.cutoutAsset,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RadarGridPainter extends CustomPainter {
  const _RadarGridPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double outerRadius = (math.min(size.width, size.height) / 2) - 2;

    final Color baseBlue = isDark
        ? const Color(0xFF60A5FA)
        : const Color(0xFF2563EB);
    final double ringAlpha = isDark ? 0.22 : 0.16;

    final Paint solidRingPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..color = baseBlue.withValues(alpha: ringAlpha);

    final Paint outerRingPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = baseBlue.withValues(alpha: isDark ? 0.30 : 0.24);

    // 4 evenly spaced concentric circles (ring #3 dashed)
    final List<double> fractions = <double>[0.28, 0.52, 0.76, 1.0];
    for (int i = 0; i < fractions.length; i++) {
      final double r = outerRadius * fractions[i];
      if (i == 2) {
        _drawDashedCircle(
          canvas,
          center,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.1
            ..color = baseBlue.withValues(alpha: isDark ? 0.28 : 0.22),
        );
      } else if (i == 3) {
        canvas.drawCircle(center, r, outerRingPaint);
      } else {
        canvas.drawCircle(center, r, solidRingPaint);
      }
    }

    // Subtle vertical and horizontal crosshairs
    final Paint crosshairPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..color = baseBlue.withValues(alpha: isDark ? 0.18 : 0.14);

    canvas.drawLine(
      Offset(center.dx - outerRadius, center.dy),
      Offset(center.dx + outerRadius, center.dy),
      crosshairPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - outerRadius),
      Offset(center.dx, center.dy + outerRadius),
      crosshairPaint,
    );
  }

  void _drawDashedCircle(
    Canvas canvas,
    Offset center,
    double radius,
    Paint paint,
  ) {
    const int dashCount = 48;
    const double sweepStep = (2 * math.pi) / dashCount;
    const double dashAngle = sweepStep * 0.48;
    final Rect rect = Rect.fromCircle(center: center, radius: radius);

    for (int i = 0; i < dashCount; i++) {
      canvas.drawArc(rect, i * sweepStep, dashAngle, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RadarGridPainter oldDelegate) {
    return oldDelegate.isDark != isDark;
  }
}

class _RadarSweepPainter extends CustomPainter {
  const _RadarSweepPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = (math.min(size.width, size.height) / 2) - 2;
    final Rect rect = Rect.fromCircle(center: center, radius: radius);

    // 65° translucent blue sweep cone
    const double coneRadians = 65 * math.pi / 180;
    const double coneFraction = coneRadians / (2 * math.pi);

    final Paint conePaint = Paint()
      ..style = PaintingStyle.fill
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: 2 * math.pi,
        colors: <Color>[
          Colors.transparent,
          const Color(0xFF3B82F6).withValues(alpha: 0.28),
          Colors.transparent,
        ],
        stops: const <double>[0.0, coneFraction, coneFraction + 0.002],
      ).createShader(rect);

    canvas.drawCircle(center, radius, conePaint);

    // Crisp leading edge line at the front of the 65° cone
    final Color edgeColor = (isDark
            ? const Color(0xFF60A5FA)
            : const Color(0xFF2563EB))
        .withValues(alpha: 0.65);

    final Paint edgePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..color = edgeColor;

    final Offset edgeEnd = Offset(
      center.dx + radius * math.cos(coneRadians),
      center.dy + radius * math.sin(coneRadians),
    );
    canvas.drawLine(center, edgeEnd, edgePaint);
  }

  @override
  bool shouldRepaint(covariant _RadarSweepPainter oldDelegate) {
    return oldDelegate.isDark != isDark;
  }
}
