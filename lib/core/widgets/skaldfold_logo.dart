import 'package:flutter/material.dart';
import 'package:skaldfold/core/theme/panel_pop_theme.dart';

/// Skaldfold's Nordic rune emblem with Bangers wordmark matching Stitch.
class SkaldfoldLogo extends StatelessWidget {
  const SkaldfoldLogo({
    super.key,
    this.size = 34,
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
            painter: _RuneEmblemPainter(accent: PanelPopTheme.tangerinePop),
          ),
        ),
        if (showWordmark) ...[
          const SizedBox(width: 10),
          Text(
            'SKALDFOLD',
            style: PanelPopTheme.display(size * 0.72, color: textColor),
          ),
        ],
      ],
    );
  }
}

class _RuneEmblemPainter extends CustomPainter {
  const _RuneEmblemPainter({required this.accent});

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(w * 0.24),
    );

    canvas.drawRRect(rect, Paint()..color = const Color(0xFF181F31));
    canvas.drawRRect(
      rect,
      Paint()
        ..color = const Color(0xFF434655)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.06,
    );

    final path = Path()
      ..moveTo(w * 0.65, h * 0.2)
      ..lineTo(w * 0.34, h * 0.48)
      ..lineTo(w * 0.66, h * 0.52)
      ..lineTo(w * 0.35, h * 0.8);

    canvas.drawPath(
      path,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.12
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _RuneEmblemPainter oldDelegate) =>
      oldDelegate.accent != accent;
}
