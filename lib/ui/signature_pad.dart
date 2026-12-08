import 'package:flutter/material.dart';

import '../domain/signature.dart';

/// A white box the recipient signs in with a finger.
class SignaturePad extends StatelessWidget {
  const SignaturePad({required this.value, required this.onChanged, super.key});

  final Signature value;
  final ValueChanged<Signature> onChanged;

  static const double height = 200;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth.round();
        const h = height;
        SigPoint pt(Offset o) => SigPoint(
          o.dx.clamp(0, w.toDouble()).round(),
          o.dy.clamp(0, h).round(),
        );
        return Semantics(
          label: 'Signature box. Recipient signs here with a finger.',
          child: GestureDetector(
            // Claim the drag so the page does not scroll while signing.
            onPanStart: (d) => onChanged(
              value
                  .resized(w, h.round())
                  .addPoint(pt(d.localPosition), newStroke: true),
            ),
            onPanUpdate: (d) => onChanged(
              value.addPoint(pt(d.localPosition), newStroke: false),
            ),
            child: Container(
              height: h,
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: Colors.black26),
                borderRadius: BorderRadius.circular(12),
              ),
              child: CustomPaint(
                painter: SignaturePainter(value),
                size: Size(w.toDouble(), h),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Draws a [Signature]'s strokes, scaled to fit the space it is given.
class SignaturePainter extends CustomPainter {
  SignaturePainter(this.sig);

  final Signature sig;

  @override
  void paint(Canvas canvas, Size size) {
    if (sig.isEmpty || sig.width == 0 || sig.height == 0) return;
    final scale = [
      size.width / sig.width,
      size.height / sig.height,
    ].reduce((a, b) => a < b ? a : b);
    final paint = Paint()
      ..color = const Color(0xFF111111)
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final s in sig.strokes) {
      if (s.isEmpty) continue;
      final path = Path()..moveTo(s.first.x * scale, s.first.y * scale);
      for (final p in s.skip(1)) {
        path.lineTo(p.x * scale, p.y * scale);
      }
      if (s.length == 1) {
        path.lineTo(s.first.x * scale + 0.1, s.first.y * scale);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(SignaturePainter old) => old.sig != sig;
}
