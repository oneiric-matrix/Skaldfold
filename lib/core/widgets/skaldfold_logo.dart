import 'package:flutter/material.dart';
import 'package:skaldfold/core/theme/panel_pop_theme.dart';

/// Skaldfold's Nordic rune emblem with optional wordmark.
class SkaldfoldLogo extends StatelessWidget {
  const SkaldfoldLogo({
    super.key,
    this.size = 36,
    this.showWordmark = true,
  });

  final double size;
  final bool showWordmark;

  @override
  Widget build(BuildContext context) {
    final textColor = Theme.of(context).colorScheme.onSurface;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _RuneEmblemPainter(
              accent: PanelPopTheme.runeAmber,
              stroke: textColor,
            ),
          ),
        ),
        if (showWordmark) ...[
          const SizedBox(width: 10),
          Text(
            'SKALDFOLD',
            style: TextStyle(
              fontSize: size * 0.56,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.8,
              color: textColor,
            ),
          ),
        ],
      ],
    );
  }
}

class _RuneEmblemPainter extends CustomPainter {
  const _RuneEmblemPainter({
    required this.accent,
    required this.stroke,
  });

  final Color accent;
  final Color stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(w * 0.22),
    );

    canvas.drawRRect(rect, Paint()..color = accent);
    canvas.drawRRect(
      rect,
      Paint()
        ..color = PanelPopTheme.darkInk
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.08,
    );

    // Stylized Nordic Sowilo / fold rune symbolizing comic panels.
    final path = Path()
      ..moveTo(w * 0.64, h * 0.18)
      ..lineTo(w * 0.32, h * 0.48)
      ..lineTo(w * 0.68, h * 0.52)
      ..lineTo(w * 0.36, h * 0.82);

    canvas.drawPath(
      path,
      Paint()
        ..color = PanelPopTheme.darkInk
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.11
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Vertical spine accent representing a book/comic fold.
    canvas.drawLine(
      Offset(w * 0.5, h * 0.2),
      Offset(w * 0.5, h * 0.8),
      Paint()
        ..color = stroke.withValues(alpha: 0.28)
        ..strokeWidth = w * 0.04,
    );
  }

  @override
  bool shouldRepaint(covariant _RuneEmblemPainter oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.stroke != stroke;
}
