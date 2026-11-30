import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';

/// Rounded-square `Arcana · original square A` brand mark (`23%` corner ratio)
/// exported directly from Figma (`1:591` / `assets/images/arcana_logo.png`).
class ArcanaLogoMark extends StatelessWidget {
  const ArcanaLogoMark({
    super.key,
    this.size = 44,
  });

  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final radius = size * 0.23;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: c.accent.withValues(alpha: 0.14),
            blurRadius: size * 0.32,
            spreadRadius: 0,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.asset(
          'assets/images/arcana_logo.png',
          width: size,
          height: size,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
        ),
      ),
    );
  }
}

/// Grid + radial lime atmosphere background matching Figma `01 · Arcana / Splash`.
class ArcanaSplashBackground extends StatelessWidget {
  const ArcanaSplashBackground({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ColoredBox(
      color: c.splashCanvas,
      child: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 480,
            child: CustomPaint(
              painter: _SplashGridPainter(gridColor: c.splashGrid),
            ),
          ),
          Positioned(
            top: 40,
            right: -30,
            width: 340,
            height: 390,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: [
                      isDark
                          ? const Color(0x8C506824)
                          : c.accent.withValues(alpha: 0.24),
                      isDark
                          ? const Color(0x46303D1A)
                          : c.accent.withValues(alpha: 0.08),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.5, 1.0],
                  ),
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _SplashGridPainter extends CustomPainter {
  const _SplashGridPainter({required this.gridColor});
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    const step = 52.0;
    for (double x = 24; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 48), Offset(x, size.height), paint);
    }
    for (double y = 68; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SplashGridPainter oldDelegate) =>
      oldDelegate.gridColor != gridColor;
}
