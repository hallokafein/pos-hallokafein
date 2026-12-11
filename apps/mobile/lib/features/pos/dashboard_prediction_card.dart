import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../shared/app_theme.dart';
import 'dashboard_forecast.dart';
import 'dashboard_kpi.dart';
import 'report_chart_style.dart';

/// Kartu `Prediksi menu · 14 hari`: tiga garis, model dan dua pembanding.
/// Tanpa data cukup, kartu menulis alasannya, bukan garis kosong.
class PredictionCard extends StatelessWidget {
  const PredictionCard({
    super.key,
    required this.forecast,
    required this.reason,
    this.compact = false,
  });

  final MenuForecast? forecast;

  /// Alasan tanpa garis. `null` bila [forecast] ada.
  final String? reason;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final data = forecast;
    final maximum = data == null
        ? 1.0
        : [
            ...data.model,
            ...data.average7,
            ...data.average28,
          ].fold<double>(0, (a, b) => a > b ? a : b);
    return Container(
      key: const ValueKey('dashboard-prediction-card'),
      padding: EdgeInsets.all(compact ? 12 : 14),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        border: Border.all(color: AppPalette.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('Prediksi menu · 14 hari',
                style: TextStyle(
                    fontSize: compact ? 9 : 10,
                    fontWeight: FontWeight.w800,
                    color: AppPalette.inkSoft)),
          ),
          if (data != null)
            Text(
              '${data.name} · ${data.totalUnits} unit',
              key: const ValueKey('prediction-summary'),
              style: TextStyle(
                  fontSize: compact ? 9 : 10, color: AppPalette.ink),
            ),
        ]),
        const SizedBox(height: 8),
        if (data == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(reason ?? 'Belum ada penjualan menu',
                key: const ValueKey('prediction-empty'),
                style: TextStyle(
                    fontSize: compact ? 10 : 11, color: AppPalette.inkFaint)),
          )
        else ...[
          SizedBox(
            height: 120,
            width: double.infinity,
            child: LineChart(
              LineChartData(
                minX: 0,
                maxX: (data.days.length - 1).toDouble(),
                minY: 0,
                maxY: maximum <= 0 ? 1 : maximum * 1.15,
                gridData: ReportChart.grid(),
                borderData: ReportChart.border,
                lineTouchData: ReportChart.lineTouchOff,
                titlesData: ReportChart.titles(
                  left: ReportChart.numberTitles(
                      maximum: maximum <= 0 ? 1 : maximum * 1.15),
                  bottom: ReportChart.textTitles(
                      ReportChart.sparseLabels([
                    for (final day in data.days) shortDayLabel(day),
                  ])),
                ),
                lineBarsData: [
                  _line(data.model, color: AppPalette.roast, width: 2.4),
                  _line(data.average7,
                      color: AppPalette.warning, width: 1.4),
                  _line(data.average28,
                      color: AppPalette.inkFaint, width: 1.4),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 12, runSpacing: 4, children: const [
            _Legend(color: AppPalette.roast, label: 'Model'),
            _Legend(color: AppPalette.warning, label: 'MA 7'),
            _Legend(color: AppPalette.inkFaint, label: 'MA 28'),
          ]),
          const SizedBox(height: 6),
          Text(
            '${forecastR2Label(data.r2)} · ${forecastMapeLabel(data.mape)}',
            key: const ValueKey('prediction-accuracy'),
            style: TextStyle(
                fontSize: compact ? 9 : 10, color: AppPalette.inkSoft),
          ),
        ],
      ]),
    );
  }

  static LineChartBarData _line(
    List<double> values, {
    required Color color,
    required double width,
  }) =>
      LineChartBarData(
        spots: [
          for (var index = 0; index < values.length; index++)
            FlSpot(index.toDouble(), values[index]),
        ],
        isCurved: true,
        curveSmoothness: .2,
        color: color,
        barWidth: width,
        dashArray: color == AppPalette.roast ? null : const [4, 3],
        dotData: const FlDotData(show: false),
      );
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 2, color: color),
        const SizedBox(width: 4),
        Text(label,
            style: const TextStyle(fontSize: 9, color: AppPalette.inkSoft)),
      ]);
}
