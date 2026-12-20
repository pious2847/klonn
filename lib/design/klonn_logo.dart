import 'package:flutter/material.dart';

import '../design/klonn_tokens.dart';

/// The Klonn brand mark, drawn as vectors: two interlocking rounded squares
/// (every node keeps a copy) with a clinical cross at the heart.
/// Mirrors assets/images/klonn_logo.svg.
class KlonnLogo extends StatelessWidget {
  final double size;
  final bool showWordmark;
  final Color? tileColor;

  const KlonnLogo({
    super.key,
    this.size = 40,
    this.showWordmark = false,
    this.tileColor,
  });

  @override
  Widget build(BuildContext context) {
    final mark = SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _LogoPainter(tile: tileColor ?? KlonnColors.teal),
      ),
    );
    if (!showWordmark) return mark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Klonn',
                style: TextStyle(
                    fontSize: size * 0.42,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    color: KlonnColors.ink)),
            Text('BY TOVO LABS',
                style: TextStyle(
                    fontSize: size * 0.19,
                    letterSpacing: 1.6,
                    fontWeight: FontWeight.w700,
                    color: KlonnColors.ink3)),
          ],
        ),
      ],
    );
  }
}

class _LogoPainter extends CustomPainter {
  final Color tile;
  _LogoPainter({required this.tile});

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final r = Rect.fromLTWH(0, 0, s, s);
    final bg = Paint()
      ..shader = LinearGradient(
        colors: [tile, KlonnColors.tealDark],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(r);
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, Radius.circular(s * 0.22)),
      bg,
    );

    final stroke = s * 0.055;
    final white = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    // back square
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s * 0.23, s * 0.23, s * 0.39, s * 0.39),
        Radius.circular(s * 0.11),
      ),
      white,
    );
    // front square (slightly transparent)
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s * 0.38, s * 0.38, s * 0.39, s * 0.39),
        Radius.circular(s * 0.11),
      ),
      white..color = Colors.white.withValues(alpha: 0.62),
    );
    // cross
    final cross = Paint()
      ..color = Colors.white
      ..strokeCap = StrokeCap.round
      ..strokeWidth = s * 0.05;
    canvas.drawLine(
      Offset(s * 0.5, s * 0.42), Offset(s * 0.5, s * 0.58), cross);
    canvas.drawLine(
      Offset(s * 0.42, s * 0.5), Offset(s * 0.58, s * 0.5), cross);
  }

  @override
  bool shouldRepaint(covariant _LogoPainter old) => old.tile != tile;
}
