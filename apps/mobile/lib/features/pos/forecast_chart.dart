import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../shared/app_theme.dart';

const forecastHistoryColor = AppPalette.roast;
const forecastRandomForestColor = AppPalette.roastDeep;
const forecastMovingAverage7Color = AppPalette.turquoise;
const forecastMovingAverage28Color = AppPalette.blue;

/// Grafik pemakaian: garis aktual di kiri, garis prediksi putus-putus di kanan.
class ForecastChartPainter extends CustomPainter {
  const ForecastChartPainter({
    required this.history,
    required this.randomForest,
    required this.movingAverage7,
    required this.movingAverage28,
    required this.gridColor,
    this.historyDays = const [],
    this.forecastDays = const [],
    this.showValueScale = false,
    this.axisColor = AppPalette.inkFaint,
  });

  /// Nilai aktual yang sudah padat (hari tanpa pemakaian = 0).
  final List<double> history;
  final List<double> randomForest;
  final List<double> movingAverage7;
  final List<double> movingAverage28;
  final Color gridColor;

  /// Tanggal ISO untuk [history] dan [randomForest], dipakai sebagai label sumbu.
  final List<String> historyDays;
  final List<String> forecastDays;

  /// Angka minimum dan maksimum di sisi kiri grafik.
  final bool showValueScale;
  final Color axisColor;

  @override
  void paint(Canvas canvas, Size size) {
    final all = [
      ...history,
      ...randomForest,
      ...movingAverage7,
      ...movingAverage28,
    ];
    if (all.isEmpty || size.isEmpty) return;
    final maximum = all.reduce((a, b) => a > b ? a : b);
    final maxLabel = _axisText(_axisValue(maximum));
    final zeroLabel = _axisText('0');
    const right = 6.0;
    const top = 10.0;
    final left =
        showValueScale ? math.max(maxLabel.width, zeroLabel.width) + 10 : 6.0;
    final hasDateAxis = historyDays.isNotEmpty || forecastDays.isNotEmpty;
    final bottom = hasDateAxis ? 20.0 : 8.0;
    final chart =
        Rect.fromLTRB(left, top, size.width - right, size.height - bottom);
    if (chart.height <= 0 || chart.width <= 0) return;
    final total = history.length + randomForest.length;

    double xAt(int index) => total <= 1
        ? chart.center.dx
        : chart.left + chart.width * index / (total - 1);
    double yAt(double value) {
      final fraction = maximum <= 0 ? 0.02 : value / maximum;
      return chart.bottom - (chart.height * fraction).clamp(0, chart.height);
    }

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var row = 0; row < 3; row++) {
      final y = chart.top + chart.height * row / 2;
      canvas.drawLine(Offset(chart.left, y), Offset(chart.right, y), gridPaint);
    }

    if (history.length > 1) {
      final points = [
        for (var index = 0; index < history.length; index++)
          Offset(xAt(index), yAt(history[index])),
      ];
      final line = _smoothPath(points);
      final area = Path.from(line)
        ..lineTo(points.last.dx, chart.bottom)
        ..lineTo(points.first.dx, chart.bottom)
        ..close();
      canvas.drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              forecastHistoryColor.withValues(alpha: .18),
              forecastHistoryColor.withValues(alpha: .01),
            ],
          ).createShader(chart),
      );
      canvas.drawPath(line, _linePaint(forecastHistoryColor, 2.2));
    }

    final boundaryIndex = history.length - 1;
    if (boundaryIndex >= 0 && randomForest.isNotEmpty) {
      final boundary = xAt(boundaryIndex);
      canvas.drawLine(
        Offset(boundary, chart.top),
        Offset(boundary, chart.bottom),
        Paint()
          ..color = gridColor
          ..strokeWidth = 1,
      );
    }

    void drawSeries(
      List<double> values,
      Color color,
      double width, {
      bool dashed = false,
    }) {
      if (values.isEmpty) return;
      final points = <Offset>[];
      if (history.isNotEmpty) {
        points.add(Offset(xAt(history.length - 1), yAt(history.last)));
      }
      for (var index = 0; index < values.length; index++) {
        points.add(
          Offset(xAt(history.length + index), yAt(values[index])),
        );
      }
      final paint = _linePaint(color, width);
      if (dashed) {
        _drawDashed(canvas, points, paint);
      } else {
        canvas.drawPath(_smoothPath(points), paint);
      }
    }

    drawSeries(movingAverage28, forecastMovingAverage28Color, 1.4);
    drawSeries(movingAverage7, forecastMovingAverage7Color, 1.4);
    drawSeries(randomForest, forecastRandomForestColor, 2, dashed: true);

    if (showValueScale) {
      _paintLabel(canvas, maxLabel,
          Offset(left - maxLabel.width - 4, chart.top - maxLabel.height / 2));
      _paintLabel(
          canvas,
          zeroLabel,
          Offset(
              left - zeroLabel.width - 4, chart.bottom - zeroLabel.height / 2));
    }
    if (hasDateAxis) {
      _paintDateAxis(canvas, chart, xAt(history.length - 1));
    }
  }

  /// Tanggal pertama, hari terakhir riwayat, dan hari terakhir prediksi.
  void _paintDateAxis(Canvas canvas, Rect chart, double boundaryX) {
    final y = chart.bottom + 6;
    var lastRight = chart.left - 8;
    final firstDay =
        historyDays.isNotEmpty ? historyDays.first : forecastDays.first;
    final first = _axisText(_shortDay(firstDay));
    _paintLabel(canvas, first, Offset(chart.left, y));
    lastRight = chart.left + first.width;

    if (historyDays.isNotEmpty && history.isNotEmpty) {
      final boundary = _axisText(_shortDay(historyDays.last));
      final boundaryLeft = boundaryX - boundary.width / 2;
      if (boundaryLeft > lastRight + 6) {
        _paintLabel(canvas, boundary, Offset(boundaryLeft, y));
        lastRight = boundaryLeft + boundary.width;
      }
    }

    if (forecastDays.isNotEmpty) {
      final last = _axisText(_shortDay(forecastDays.last));
      final lastLeft = chart.right - last.width;
      if (lastLeft > lastRight + 6) {
        _paintLabel(canvas, last, Offset(lastLeft, y));
      }
    }
  }

  TextPainter _axisText(String text) => TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(fontSize: 8, color: axisColor),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  void _paintLabel(Canvas canvas, TextPainter painter, Offset offset) =>
      painter.paint(canvas, offset);

  String _axisValue(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(1);

  String _shortDay(String iso) {
    final parts = iso.split('-');
    return parts.length == 3 ? '${parts[2]}/${parts[1]}' : iso;
  }

  Paint _linePaint(Color color, double width) => Paint()
    ..color = color
    ..strokeWidth = width
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;

  Path _smoothPath(List<Offset> points) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var index = 1; index < points.length; index++) {
      final previous = points[index - 1];
      final current = points[index];
      final middle = (previous.dx + current.dx) / 2;
      path.cubicTo(
          middle, previous.dy, middle, current.dy, current.dx, current.dy);
    }
    return path;
  }

  void _drawDashed(Canvas canvas, List<Offset> points, Paint paint) {
    const dash = 6.0;
    const gap = 4.0;
    for (var index = 1; index < points.length; index++) {
      final start = points[index - 1];
      final end = points[index];
      final distance = (end - start).distance;
      if (distance == 0) continue;
      final direction = (end - start) / distance;
      var travelled = 0.0;
      while (travelled < distance) {
        final segmentEnd = (travelled + dash).clamp(0.0, distance).toDouble();
        canvas.drawLine(
          start + direction * travelled,
          start + direction * segmentEnd,
          paint,
        );
        travelled = segmentEnd + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant ForecastChartPainter oldDelegate) =>
      history != oldDelegate.history ||
      randomForest != oldDelegate.randomForest ||
      movingAverage7 != oldDelegate.movingAverage7 ||
      movingAverage28 != oldDelegate.movingAverage28 ||
      historyDays != oldDelegate.historyDays ||
      forecastDays != oldDelegate.forecastDays ||
      showValueScale != oldDelegate.showValueScale ||
      gridColor != oldDelegate.gridColor ||
      axisColor != oldDelegate.axisColor;
}

class MenuForecastChart extends StatelessWidget {
  const MenuForecastChart({
    super.key,
    required this.units,
    required this.movingAverage7,
    required this.movingAverage28,
    this.history = const [],
    this.historyDays = const [],
    this.forecastDays = const [],
    this.height = 110,
  });

  final List<double> history;
  final List<String> historyDays;
  final List<String> forecastDays;
  final List<double> units;
  final List<double> movingAverage7;
  final List<double> movingAverage28;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: ForecastChartPainter(
              history: history,
              randomForest: units,
              movingAverage7: movingAverage7,
              movingAverage28: movingAverage28,
              historyDays: historyDays,
              forecastDays: forecastDays,
              showValueScale: true,
              gridColor: AppPalette.line,
            ),
          ),
        ),
        const SizedBox(height: 6),
        ForecastChartLegend(
          showActual: history.isNotEmpty,
          unitLabel: 'unit',
        ),
      ],
    );
  }
}

class ForecastChartLegend extends StatelessWidget {
  const ForecastChartLegend({
    super.key,
    this.unitLabel,
    this.showActual = true,
  });

  final String? unitLabel;
  final bool showActual;

  @override
  Widget build(BuildContext context) {
    final suffix = (unitLabel ?? '').isEmpty ? '' : ' ($unitLabel)';
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        if (showActual)
          _LegendItem(color: forecastHistoryColor, label: 'Aktual$suffix'),
        _LegendItem(
          color: forecastRandomForestColor,
          label: 'Random Forest',
          dashed: true,
        ),
        _LegendItem(color: forecastMovingAverage7Color, label: 'MA 7'),
        _LegendItem(color: forecastMovingAverage28Color, label: 'MA 28'),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.color,
    required this.label,
    this.dashed = false,
  });

  final Color color;
  final String label;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      CustomPaint(
        size: const Size(16, 8),
        painter: _LegendSwatchPainter(color: color, dashed: dashed),
      ),
      const SizedBox(width: 5),
      Text(label,
          style: const TextStyle(fontSize: 10, color: AppPalette.inkSoft)),
    ]);
  }
}

class _LegendSwatchPainter extends CustomPainter {
  const _LegendSwatchPainter({required this.color, required this.dashed});

  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    if (!dashed) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      return;
    }
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawLine(
        Offset(x, y),
        Offset((x + 4).clamp(0, size.width).toDouble(), y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LegendSwatchPainter oldDelegate) =>
      color != oldDelegate.color || dashed != oldDelegate.dashed;
}
