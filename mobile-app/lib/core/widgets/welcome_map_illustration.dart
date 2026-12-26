import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:dmeas_mobile/core/theme/app_colors.dart';

/// Restrained geometric map & radar illustration for the Welcome Screen,
/// styled in neutral Zinc / Charcoal tones with zero neon glow.
class WelcomeMapIllustration extends StatelessWidget {
  const WelcomeMapIllustration({super.key, this.height = 152});

  final double height;

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    return Semantics(
      excludeSemantics: true,
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: CustomPaint(painter: _WelcomeMapPainter(isDark: isDark)),
      ),
    );
  }
}

class _WelcomeMapPainter extends CustomPainter {
  const _WelcomeMapPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect bounds = Offset.zero & size;
    final Offset center = Offset(size.width / 2, size.height * 0.5);
    final double radius = math.min(size.width * 0.42, size.height * 0.46);

    canvas.saveLayer(bounds, Paint());

    // Neutral abstract block shapes
    final Paint blockPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = isDark
          ? const Color(0xFF18181B)
          : const Color(0xFFE4E4E7).withValues(alpha: 0.72);

    final List<Rect> blocks = <Rect>[
      Rect.fromLTWH(size.width * 0.14, size.height * 0.14, 34, 24),
      Rect.fromLTWH(size.width * 0.25, size.height * 0.42, 40, 28),
      Rect.fromLTWH(size.width * 0.18, size.height * 0.72, 32, 20),
      Rect.fromLTWH(size.width * 0.64, size.height * 0.16, 36, 22),
      Rect.fromLTWH(size.width * 0.68, size.height * 0.50, 38, 28),
      Rect.fromLTWH(size.width * 0.56, size.height * 0.74, 34, 18),
      Rect.fromLTWH(size.width * 0.42, size.height * 0.12, 26, 20),
    ];

    for (int i = 0; i < blocks.length; i++) {
      canvas.save();
      final Offset bCenter = blocks[i].center;
      canvas.translate(bCenter.dx, bCenter.dy);
      canvas.rotate((i.isEven ? -1 : 1) * 0.14);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: blocks[i].width,
            height: blocks[i].height,
          ),
          const Radius.circular(4),
        ),
        blockPaint,
      );
      canvas.restore();
    }

    // Subtle neutral corridor strokes
    final Paint majorRoadPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..color = isDark
          ? const Color(0xFF27272A)
          : Colors.white.withValues(alpha: 0.92);

    final Paint minorRoadPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round
      ..color = isDark
          ? const Color(0xFF27272A).withValues(alpha: 0.65)
          : Colors.white.withValues(alpha: 0.75);

    final Path major1 = Path()
      ..moveTo(size.width * 0.08, size.height * 0.68)
      ..quadraticBezierTo(
        size.width * 0.42,
        size.height * 0.54,
        size.width * 0.92,
        size.height * 0.24,
      );
    final Path major2 = Path()
      ..moveTo(size.width * 0.22, size.height * 0.08)
      ..quadraticBezierTo(
        size.width * 0.46,
        size.height * 0.48,
        size.width * 0.72,
        size.height * 0.94,
      );
    final Path major3 = Path()
      ..moveTo(size.width * 0.06, size.height * 0.34)
      ..lineTo(size.width * 0.88, size.height * 0.66);

    canvas.drawPath(major1, majorRoadPaint);
    canvas.drawPath(major2, majorRoadPaint);
    canvas.drawPath(major3, majorRoadPaint);

    canvas.drawLine(
      Offset(size.width * 0.38, size.height * 0.05),
      Offset(size.width * 0.16, size.height * 0.92),
      minorRoadPaint,
    );
    canvas.drawLine(
      Offset(size.width * 0.74, size.height * 0.06),
      Offset(size.width * 0.52, size.height * 0.95),
      minorRoadPaint,
    );

    // Smooth radial edge fade
    final Paint fadeMask = Paint()
      ..blendMode = BlendMode.dstIn
      ..shader = RadialGradient(
        center: Alignment.center,
        radius: 0.8,
        colors: const <Color>[Colors.white, Colors.white, Colors.transparent],
        stops: const <double>[0.0, 0.55, 1.0],
      ).createShader(bounds);
    canvas.drawRect(bounds, fadeMask);
    canvas.restore();

    // Neutral concentric radar rings
    final List<double> radarRadii = <double>[
      radius * 0.38,
      radius * 0.70,
      radius * 1.0,
    ];
    for (int i = 0; i < radarRadii.length; i++) {
      final Paint ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = (isDark ? const Color(0xFF52525B) : const Color(0xFFA1A1AA))
            .withValues(alpha: 0.55 - (i * 0.14));
      canvas.drawCircle(center, radarRadii[i], ring);
    }

    // Clean monochrome center pin
    _drawCenterPin(canvas, center);

    // Restrained orange alert dot
    final Offset orangeDot = Offset(
      center.dx + (radius * 0.72),
      center.dy - (radius * 0.54),
    );
    canvas.drawCircle(orangeDot, 4.5, Paint()..color = AppColors.orange);
  }

  void _drawCenterPin(Canvas canvas, Offset center) {
    final double pinRadius = 10.5;
    final Offset headCenter = Offset(center.dx, center.dy - 8);

    final Path pinPath = Path()
      ..moveTo(center.dx, center.dy + 10)
      ..quadraticBezierTo(
        center.dx - pinRadius * 1.05,
        center.dy - 1,
        center.dx - pinRadius,
        headCenter.dy,
      )
      ..arcToPoint(
        Offset(center.dx + pinRadius, headCenter.dy),
        radius: Radius.circular(pinRadius),
      )
      ..quadraticBezierTo(
        center.dx + pinRadius * 1.05,
        center.dy - 1,
        center.dx,
        center.dy + 10,
      )
      ..close();

    final Paint pinFill = Paint()
      ..color = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    canvas.drawPath(pinPath, pinFill);

    canvas.drawCircle(
      headCenter,
      3.8,
      Paint()
        ..color = isDark
            ? AppColors.darkBackground
            : AppColors.lightSurface,
    );
  }

  @override
  bool shouldRepaint(covariant _WelcomeMapPainter oldDelegate) {
    return oldDelegate.isDark != isDark;
  }
}
