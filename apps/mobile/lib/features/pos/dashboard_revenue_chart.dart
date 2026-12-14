import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../shared/app_theme.dart';
import '../../shared/app_type.dart';
import 'dashboard_kpi.dart';
import 'report_chart_style.dart';
import 'revenue_target.dart';

/// Grafik omzet 14 hari. Ketuk atau geser mendatar untuk memilih titik; geser
/// tegak diteruskan ke halaman, bukan ke grafik.
class RevenueChartCard extends StatefulWidget {
  const RevenueChartCard({
    super.key,
    required this.series,
    this.compact = false,
  });

  final List<DailyOmzet> series;
  final bool compact;

  @override
  State<RevenueChartCard> createState() => _RevenueChartCardState();
}

class _RevenueChartCardState extends State<RevenueChartCard> {
  late int _selected = widget.series.isEmpty ? 0 : widget.series.length - 1;

  @override
  void didUpdateWidget(RevenueChartCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.series.isEmpty) {
      _selected = 0;
    } else if (_selected >= widget.series.length) {
      _selected = widget.series.length - 1;
    }
  }

  /// Memetakan ketukan ke titik memakai area gambar saja. Sumbu nilai di kiri
  /// bukan bagian dari grafik, jadi lebar itu dibuang lebih dulu.
  int _indexAt(double dx, double width) {
    final length = widget.series.length;
    final plotWidth = width - ReportChart.moneyAxisWidth;
    if (length <= 1 || plotWidth <= 0) return 0;
    final ratio = (dx - ReportChart.moneyAxisWidth) / plotWidth;
    return (ratio * (length - 1)).round().clamp(0, length - 1);
  }

  void _select(int index) {
    final next = index.clamp(0, widget.series.length - 1);
    if (next == _selected) return;
    setState(() => _selected = next);
  }

  @override
  Widget build(BuildContext context) {
    final series = widget.series;
    final hasData = series.any((point) => point.omzet > 0);
    final selected = series.isEmpty
        ? null
        : series[_selected.clamp(0, series.length - 1)];
    return Container(
      key: const ValueKey('dashboard-revenue-chart'),
      padding: EdgeInsets.all(widget.compact ? 12 : 14),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        border: Border.all(color: AppPalette.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(
            child: Text('Omzet 14 hari',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.cardTitle),
          ),
          if (selected != null) ...[
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                '${shortDayLabel(selected.day)} · '
                '${compactRupiah(selected.omzet)}',
                key: const ValueKey('revenue-chart-selected'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: AppType.meta.copyWith(color: AppPalette.ink),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 8),
        if (!hasData)
          SizedBox(
            height: 140,
            child: Center(
              child: Text('Belum ada omzet 14 hari terakhir',
                  key: const ValueKey('revenue-chart-empty'),
                  style: AppType.empty),
            ),
          )
        else
          SizedBox(
            height: 150,
            width: double.infinity,
            child: LayoutBuilder(builder: (context, constraints) {
              final maximum = series
                  .map((point) => point.omzet)
                  .reduce((a, b) => a > b ? a : b);
              final average =
                  series.fold<int>(0, (sum, point) => sum + point.omzet) /
                      series.length;
              return Semantics(
                key: const ValueKey('revenue-chart-interaction'),
                label: 'Grafik omzet 14 hari',
                hint: 'Geser mendatar untuk memilih hari',
                onIncrease: () => _select(_selected + 1),
                onDecrease: () => _select(_selected - 1),
                child: ChartTouchArea(
                  onSelectAt: (dx) =>
                      _select(_indexAt(dx, constraints.maxWidth)),
                  child: LineChart(
                    LineChartData(
                      minX: 0,
                      maxX: (series.length - 1).toDouble(),
                      minY: 0,
                      maxY: maximum <= 0 ? 1 : maximum * 1.12,
                      clipData: ReportChart.clip,
                      gridData: ReportChart.grid(),
                      borderData: ReportChart.border,
                      lineTouchData: ReportChart.lineTouchOff,
                      titlesData: ReportChart.titles(
                        left: ReportChart.moneyTitles(
                            maximum: maximum.toDouble()),
                        bottom: ReportChart.textTitles(
                          [
                            for (var index = 0; index < series.length; index++)
                              index % 3 == 0 || index == series.length - 1
                                  ? shortDayLabel(series[index].day)
                                  : '',
                          ],
                        ),
                      ),
                      extraLinesData: ExtraLinesData(
                        horizontalLines: [
                          if (average > 0)
                            ReportChart.averageHorizontal(average),
                        ],
                        verticalLines: [
                          VerticalLine(
                            x: _selected.toDouble(),
                            color: AppPalette.ink.withValues(alpha: .25),
                            strokeWidth: 1,
                            dashArray: const [3, 3],
                          ),
                        ],
                      ),
                      lineBarsData: [
                        LineChartBarData(
                          spots: [
                            for (var index = 0; index < series.length; index++)
                              FlSpot(
                                  index.toDouble(), series[index].omzet.toDouble()),
                          ],
                          isCurved: false,
                          color: AppPalette.roast,
                          barWidth: 2,
                          dotData: FlDotData(
                            show: true,
                            getDotPainter: (spot, percent, bar, index) =>
                                FlDotCirclePainter(
                              radius: index == _selected ? 3.5 : 0,
                              color: AppPalette.roast,
                              strokeWidth: 0,
                            ),
                          ),
                          belowBarData: BarAreaData(
                            show: true,
                            color: AppPalette.roast.withValues(alpha: .06),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
      ]),
    );
  }
}
