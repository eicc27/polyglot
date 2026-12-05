import 'package:material_ui/material_ui.dart';

import 'polyglot_theme.dart';

/// Independent, static, fail-open M1 Empty State atmosphere backdrop.
///
/// Isolated inside [IgnorePointer] + [RepaintBoundary] so it never blocks
/// input or triggers idle CPU/GPU redraws. Serves as the future extension slot
/// for M5's rich deep-space background layer.
final class EmptyStateAtmosphere extends StatelessWidget {
  const EmptyStateAtmosphere({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = context.isDark;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _AtmospherePainter(
            isDark: isDark,
            accent: colors.accentPrimary,
            gold: colors.accentSecondary,
            starlight: colors.textPrimary,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

final class _AtmospherePainter extends CustomPainter {
  const _AtmospherePainter({
    required this.isDark,
    required this.accent,
    required this.gold,
    required this.starlight,
  });

  final bool isDark;
  final Color accent;
  final Color gold;
  final Color starlight;

  static const List<(double, double, double, double, bool)> _stars = [
    (0.11, 0.14, 1.1, 0.42, false),
    (0.21, 0.23, 0.9, 0.25, false),
    (0.28, 0.10, 1.3, 0.52, true),
    (0.36, 0.17, 0.85, 0.22, false),
    (0.66, 0.09, 0.9, 0.28, false),
    (0.73, 0.12, 1.15, 0.48, true),
    (0.84, 0.20, 0.9, 0.30, false),
    (0.90, 0.14, 1.1, 0.36, false),
    (0.15, 0.72, 0.9, 0.20, false),
    (0.87, 0.69, 1.1, 0.26, true),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    // 1. Whisper-soft radial supernova horizon glow centered behind hero composer
    final haloCenter = Offset(size.width * 0.5, size.height * 0.46);
    final haloRadius = (size.width * 0.42).clamp(240.0, 520.0);
    final haloPaint = Paint()
      ..shader = RadialGradient(
        colors: isDark
            ? [
                accent.withValues(alpha: 0.14),
                gold.withValues(alpha: 0.045),
                Colors.transparent,
              ]
            : [
                accent.withValues(alpha: 0.065),
                gold.withValues(alpha: 0.045),
                Colors.transparent,
              ],
        stops: const [0.0, 0.48, 1.0],
      ).createShader(Rect.fromCircle(center: haloCenter, radius: haloRadius));
    canvas.drawCircle(haloCenter, haloRadius, haloPaint);

    // 2. Delicate dotted Kapton-gold orbital trajectory arc
    final arcStart = Offset(size.width * 0.10, size.height * 0.36);
    final arcCtrl = Offset(size.width * 0.50, size.height * 0.05);
    final arcEnd = Offset(size.width * 0.90, size.height * 0.31);
    final arcPath = Path()
      ..moveTo(arcStart.dx, arcStart.dy)
      ..quadraticBezierTo(arcCtrl.dx, arcCtrl.dy, arcEnd.dx, arcEnd.dy);

    final arcPaint = Paint()
      ..color = gold.withValues(alpha: isDark ? 0.18 : 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (final metric in arcPath.computeMetrics()) {
      const dash = 3.0;
      const gap = 6.0;
      var distance = 0.0;
      while (distance < metric.length) {
        final next = (distance + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), arcPaint);
        distance += dash + gap;
      }
      // Small bright marker riding on the orbital curve (t ≈ 0.67)
      final marker = metric.getTangentForOffset(metric.length * 0.67);
      if (marker != null) {
        canvas.drawCircle(
          marker.position,
          2.4,
          Paint()..color = accent.withValues(alpha: isDark ? 0.78 : 0.68),
        );
      }
    }

    // 3. Pinpoint deep-field stars in Dark mode only (calm & subtle)
    if (isDark) {
      for (final (rx, ry, r, opacity, isGold) in _stars) {
        canvas.drawCircle(
          Offset(size.width * rx, size.height * ry),
          r,
          Paint()
            ..color = (isGold ? gold : starlight).withValues(alpha: opacity),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_AtmospherePainter oldDelegate) =>
      oldDelegate.isDark != isDark ||
      oldDelegate.accent != accent ||
      oldDelegate.gold != gold ||
      oldDelegate.starlight != starlight;
}
