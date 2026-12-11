import 'package:flutter/material.dart';

import '../../shared/app_theme.dart';

/// Garis kecil tanpa sumbu dan tanpa label. Nilai dipetakan ke tinggi kartu,
/// bukan ke nol, supaya bentuk harian tetap terbaca. Tidak dipakai untuk
/// membaca angka; angka ada di kartu.
class Sparkline extends StatelessWidget {
  const Sparkline({super.key, required this.points, this.height = 26});

  final List<int> points;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        key: const ValueKey('dashboard-revenue-sparkline'),
        height: height,
        width: double.infinity,
        child: CustomPaint(painter: SparklinePainter(points)),
      );
}

class SparklinePainter extends CustomPainter {
  const SparklinePainter(this.points);

  final List<int> points;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2 || size.width <= 0) return;
    final maxValue = points.reduce((a, b) => a > b ? a : b);
    final minValue = points.reduce((a, b) => a < b ? a : b);
    final span = (maxValue - minValue).toDouble();
    final stepX = size.width / (points.length - 1);
    final paint = Paint()
      ..color = AppPalette.roast
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;

    final path = Path();
    for (var index = 0; index < points.length; index++) {
      final ratio = span == 0 ? 0.5 : (points[index] - minValue) / span;
      final x = stepX * index;
      final y = size.height - ratio * size.height;
      if (index == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(SparklinePainter oldDelegate) =>
      !listEquals(oldDelegate.points, points);

  static bool listEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      if (a[index] != b[index]) return false;
    }
    return true;
  }
}
