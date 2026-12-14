import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../shared/app_theme.dart';
import 'report_chart_style.dart';

const forecastHistoryColor = AppPalette.roast;
const forecastRandomForestColor = AppPalette.turquoise;
const forecastMovingAverage7Color = AppPalette.warning;
const forecastMovingAverage28Color = AppPalette.blue;

/// Grafik prediksi yang bisa disentuh: ketuk atau geser untuk memilih satu titik.
///
/// Digambar dengan `fl_chart`: garis aktual berisi area, prediksi putus-putus,
/// dua garis rata-rata bergerak, dan penanda titik pilihan.
class ForecastChart extends StatefulWidget {
  const ForecastChart({
    super.key,
    required this.history,
    required this.randomForest,
    required this.movingAverage7,
    required this.movingAverage28,
    this.historyDays = const [],
    this.forecastDays = const [],
    this.height = 150,
    this.unitLabel = '',
    this.captionKey,
    this.semanticsLabel,
  });

  final List<double> history;
  final List<double> randomForest;
  final List<double> movingAverage7;
  final List<double> movingAverage28;
  final List<String> historyDays;
  final List<String> forecastDays;
  final double height;
  final String unitLabel;
  final Key? captionKey;
  final String? semanticsLabel;

  @override
  State<ForecastChart> createState() => _ForecastChartState();
}

class _ForecastChartState extends State<ForecastChart> {
  int? _selected;

  int get _points => widget.history.length + widget.randomForest.length;

  /// Indeks aktual terakhir, tempat garis prediksi mulai.
  int get _boundary => widget.history.isEmpty ? 0 : widget.history.length - 1;

  void _select(int index) {
    if (_points == 0) return;
    final next = index.clamp(0, _points - 1);
    if (next == _selected) return;
    HapticFeedback.selectionClick();
    setState(() => _selected = next);
  }

  /// Teks satu titik: jenis, tanggal, nilai, dan satuan.
  String _pointText(int index) {
    if (index < 0 || index >= _points) return '';
    final actual = index < widget.history.length;
    final position = actual ? index : index - widget.history.length;
    final days = actual ? widget.historyDays : widget.forecastDays;
    final values = actual ? widget.history : widget.randomForest;
    if (position >= values.length) return '';
    final day = position < days.length ? _readableDay(days[position]) : '';
    final value = _valueText(values[position]);
    final parts = [
      if (actual) 'Aktual' else 'Prediksi',
      if (day.isNotEmpty) day,
      if (widget.unitLabel.isEmpty) value else '$value ${widget.unitLabel}',
    ];
    return parts.join(' · ');
  }

  /// Garis prediksi dan rata-rata bergerak mulai dari titik aktual terakhir.
  List<FlSpot> _seriesSpots(List<double> values, {bool fromBoundary = true}) {
    if (values.isEmpty) return const [];
    final spots = <FlSpot>[];
    if (fromBoundary && widget.history.isNotEmpty) {
      spots.add(FlSpot(_boundary.toDouble(), widget.history.last));
    }
    for (var index = 0; index < values.length; index++) {
      spots.add(FlSpot(
        _boundary + 1 + index.toDouble(),
        values[index],
      ));
    }
    return spots;
  }

  /// Tanggal di sumbu bawah: awal, akhir data aktual, dan akhir prediksi.
  /// Di grafik sempit tanggal tengah dilewati supaya label tidak bertumpuk.
  List<String> _axisLabels({bool includeMiddle = true}) {
    final labels = List<String>.filled(_points, '');
    if (widget.historyDays.isNotEmpty) {
      labels[0] = _shortDay(widget.historyDays.first);
      if (includeMiddle) {
        labels[widget.history.length - 1] = _shortDay(widget.historyDays.last);
      }
    }
    if (widget.forecastDays.isNotEmpty) {
      labels[_points - 1] = _shortDay(widget.forecastDays.last);
    }
    return labels;
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final hint = 'Ketuk atau geser grafik untuk membaca satu titik.';
    final caption = selected == null ? hint : _pointText(selected);
    final next =
        ((selected ?? -1) + 1).clamp(0, _points == 0 ? 0 : _points - 1);
    final previous =
        ((selected ?? _points) - 1).clamp(0, _points == 0 ? 0 : _points - 1);
    final all = [
      ...widget.history,
      ...widget.randomForest,
      ...widget.movingAverage7,
      ...widget.movingAverage28,
    ];
    final maximum = all.isEmpty ? 1.0 : all.reduce((a, b) => a > b ? a : b);
    final maxY = maximum <= 0 ? 1.0 : maximum * 1.1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: widget.height,
          width: double.infinity,
          child: LayoutBuilder(builder: (context, constraints) {
            int indexAt(double dx) {
              if (_points == 0 || constraints.maxWidth <= 0) return 0;
              return ((dx / constraints.maxWidth) * (_points - 1))
                  .round()
                  .clamp(0, _points - 1);
            }

            return Semantics(
              label: widget.semanticsLabel ??
                  'Grafik pemakaian: ${widget.history.length} hari aktual '
                      'dan ${widget.randomForest.length} hari prediksi',
              hint: 'Ketuk atau geser grafik untuk memilih satu titik',
              value: caption,
              increasedValue: _points == 0 ? caption : _pointText(next),
              decreasedValue: _points == 0 ? caption : _pointText(previous),
              onIncrease: _points == 0 ? null : () => _select(next),
              onDecrease: _points == 0 ? null : () => _select(previous),
              child: ChartTouchArea(
                onSelectAt: (dx) => _select(indexAt(dx)),
                child: LineChart(
                  LineChartData(
                    minX: 0,
                    maxX: (_points - 1).toDouble().clamp(0.0, 999.0),
                    minY: 0,
                    maxY: maxY,
                    clipData: ReportChart.clip,
                    gridData: ReportChart.grid(),
                    borderData: ReportChart.border,
                    lineTouchData: ReportChart.lineTouchOff,
                    titlesData: ReportChart.titles(
                      left: ReportChart.numberTitles(maximum: maximum),
                      bottom: ReportChart.textTitles(constraints.maxWidth < 220
                          ? _axisLabels(includeMiddle: false)
                          : _axisLabels()),
                    ),
                    extraLinesData: ExtraLinesData(
                      verticalLines: [
                        if (selected != null && _points > 0)
                          VerticalLine(
                            x: selected.toDouble(),
                            color: AppPalette.ink.withValues(alpha: .3),
                            strokeWidth: 1,
                            dashArray: const [3, 3],
                          ),
                      ],
                    ),
                    lineBarsData: [
                      if (widget.history.length > 1)
                        LineChartBarData(
                          spots: [
                            for (var index = 0;
                                index < widget.history.length;
                                index++)
                              FlSpot(index.toDouble(), widget.history[index]),
                          ],
                          isCurved: true,
                          curveSmoothness: .22,
                          color: forecastHistoryColor,
                          barWidth: 2.4,
                          isStrokeCapRound: true,
                          dotData: const FlDotData(show: false),
                          belowBarData:
                              ReportChart.areaGradient(forecastHistoryColor),
                        ),
                      if (widget.movingAverage28.isNotEmpty)
                        LineChartBarData(
                          spots: _seriesSpots(widget.movingAverage28),
                          isCurved: true,
                          curveSmoothness: .22,
                          color: forecastMovingAverage28Color,
                          barWidth: 1.4,
                          dotData: const FlDotData(show: false),
                        ),
                      if (widget.movingAverage7.isNotEmpty)
                        LineChartBarData(
                          spots: _seriesSpots(widget.movingAverage7),
                          isCurved: true,
                          curveSmoothness: .22,
                          color: forecastMovingAverage7Color,
                          barWidth: 1.4,
                          dotData: const FlDotData(show: false),
                        ),
                      if (widget.randomForest.isNotEmpty)
                        LineChartBarData(
                          spots: _seriesSpots(widget.randomForest),
                          isCurved: true,
                          curveSmoothness: .22,
                          color: forecastRandomForestColor,
                          barWidth: 2.2,
                          dashArray: const [6, 4],
                          isStrokeCapRound: true,
                          dotData: const FlDotData(show: false),
                        ),
                      if (selected != null && _pointText(selected).isNotEmpty)
                        LineChartBarData(
                          spots: [
                            FlSpot(
                              selected.toDouble(),
                              selected < widget.history.length
                                  ? widget.history[selected]
                                  : widget.randomForest[
                                      selected - widget.history.length],
                            ),
                          ],
                          color: AppPalette.ink,
                          barWidth: 0,
                          dotData: FlDotData(
                            show: true,
                            getDotPainter: (spot, percent, bar, index) =>
                                FlDotCirclePainter(
                              radius: 4,
                              color: AppPalette.ink,
                              strokeWidth: 2,
                              strokeColor: AppPalette.surface,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 4),
        Text(
          caption,
          key: widget.captionKey,
          style: TextStyle(
            fontSize: 10,
            fontWeight: selected == null ? FontWeight.w400 : FontWeight.w700,
            color: selected == null ? AppPalette.inkFaint : AppPalette.ink,
          ),
        ),
      ],
    );
  }
}

String _readableDay(String iso) {
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return iso;
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];
  return '${parsed.day} ${months[parsed.month - 1]} ${parsed.year}';
}

String _shortDay(String iso) {
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return iso;
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];
  return '${parsed.day} ${months[parsed.month - 1]}';
}

String _valueText(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(1).replaceAll('.', ',');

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
    this.semanticsLabel,
  });

  final List<double> history;
  final List<String> historyDays;
  final List<String> forecastDays;
  final List<double> units;
  final List<double> movingAverage7;
  final List<double> movingAverage28;
  final double height;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ForecastChart(
          history: history,
          randomForest: units,
          movingAverage7: movingAverage7,
          movingAverage28: movingAverage28,
          historyDays: historyDays,
          forecastDays: forecastDays,
          height: height,
          unitLabel: 'unit',
          captionKey: const ValueKey('forecast-selected-point'),
          semanticsLabel: semanticsLabel,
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
