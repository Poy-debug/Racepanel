import 'package:flutter/material.dart';

const _off = Color(0xFF1C2A3D);
const _blue = Color(0xFF19E3FF);
const _orange = Color(0xFFFF8A1F);
const _red = Color(0xFFFF2E4D);

class RevArc extends StatelessWidget {
  const RevArc({super.key, required this.speed});
  final double speed;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 70,
        width: double.infinity,
        child: CustomPaint(painter: _Arc(speed / 160)),
      );
}

class _Arc extends CustomPainter {
  _Arc(this.fraction);
  final double fraction;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final path = Path()
      ..moveTo(0, h)
      ..cubicTo(w * 0.04, h * 0.6, w * 0.08, h * 0.2, w * 0.16, h * 0.2)
      ..lineTo(w, h * 0.2);
    final line = path.computeMetrics().first;
    const n = 40;
    for (var i = 0; i < n; i++) {
      final a = i / n, b = (i + 0.8) / n;
      final color = a < 0.5 ? _blue : a < 0.8 ? _orange : _red;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14
        ..strokeCap = StrokeCap.butt
        ..color = fraction > a ? color : _off;
      canvas.drawPath(
          line.extractPath(line.length * a, line.length * b), paint);
    }
  }

  @override
  bool shouldRepaint(_Arc old) => old.fraction != fraction;
}
