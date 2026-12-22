import 'package:flutter/material.dart';

import 'klonn_tokens.dart';

/// Bespoke vector glyphs for the organisation surfaces.
///
/// Drawn rather than imported so they stay crisp at any density and share one
/// stroke weight with the rest of the interface. No extra package or asset.
enum KGlyphKind { hospital, department, ward, person, rota }

class KGlyph extends StatelessWidget {
  final KGlyphKind kind;
  final double size;
  final Color? color;

  const KGlyph(this.kind, {super.key, this.size = 20, this.color});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _KGlyphPainter(kind, color ?? KlonnColors.tealDark),
      ),
    );
  }
}

class _KGlyphPainter extends CustomPainter {
  final KGlyphKind kind;
  final Color color;

  _KGlyphPainter(this.kind, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color.withValues(alpha: 0.10);
    final s = size.width;
    final r = Rect.fromLTWH(1, 2, s - 2, s - 4);

    switch (kind) {
      case KGlyphKind.hospital:
        canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(3)), fill);
        canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(3)), stroke);
        canvas.drawLine(Offset(s * 0.5, s * 0.32), Offset(s * 0.5, s * 0.70), stroke);
        canvas.drawLine(Offset(s * 0.31, s * 0.51), Offset(s * 0.69, s * 0.51), stroke);
        break;
      case KGlyphKind.department:
        for (var i = 0; i < 3; i++) {
          final y = s * (0.28 + i * 0.22);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(s * 0.16, y, s * 0.68, s * 0.13),
              const Radius.circular(2),
            ),
            i == 0 ? fill : stroke,
          );
          if (i == 0) {
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(s * 0.16, y, s * 0.68, s * 0.13),
                const Radius.circular(2),
              ),
              stroke,
            );
          }
        }
        break;
      case KGlyphKind.ward:
        canvas.drawLine(Offset(s * 0.16, s * 0.40), Offset(s * 0.16, s * 0.72), stroke);
        canvas.drawLine(Offset(s * 0.16, s * 0.58), Offset(s * 0.84, s * 0.58), stroke);
        canvas.drawLine(Offset(s * 0.84, s * 0.40), Offset(s * 0.84, s * 0.72), stroke);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(s * 0.22, s * 0.30, s * 0.34, s * 0.22),
            const Radius.circular(3),
          ),
          fill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(s * 0.22, s * 0.30, s * 0.34, s * 0.22),
            const Radius.circular(3),
          ),
          stroke,
        );
        break;
      case KGlyphKind.person:
        canvas.drawCircle(Offset(s * 0.5, s * 0.34), s * 0.14, fill);
        canvas.drawCircle(Offset(s * 0.5, s * 0.34), s * 0.14, stroke);
        canvas.drawArc(
          Rect.fromLTWH(s * 0.24, s * 0.50, s * 0.52, s * 0.44),
          3.14159,
          3.14159,
          false,
          stroke,
        );
        break;
      case KGlyphKind.rota:
        canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(3)), stroke);
        canvas.drawLine(Offset(1, s * 0.32), Offset(s - 1, s * 0.32), stroke);
        canvas.drawLine(Offset(s * 0.34, s * 0.32), Offset(s * 0.34, s - 2), stroke);
        canvas.drawLine(Offset(s * 0.67, s * 0.32), Offset(s * 0.67, s - 2), stroke);
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _KGlyphPainter old) =>
      old.kind != kind || old.color != color;
}
