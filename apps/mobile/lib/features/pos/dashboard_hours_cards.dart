import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../shared/app_theme.dart';
import '../../shared/app_type.dart';
import 'choice_segments.dart';
import 'dashboard_hours.dart';
import 'report_chart_style.dart';
import 'revenue_target.dart';

/// Kartu "Jam ramai" dengan pilihan 7 hari atau hari ini, dan latar abu untuk
/// jam tutup.
class HoursCard extends StatelessWidget {
  const HoursCard({
    super.key,
    required this.totals,
    required this.closedHours,
    required this.windowDays,
    required this.onChanged,
    this.compact = false,
  });

  /// Omzet per jam 0–23 untuk rentang yang dipilih.
  final List<int> totals;
  final Set<int> closedHours;

  /// 7 atau 1.
  final int windowDays;
  final ValueChanged<int> onChanged;
  final bool compact;

  bool get _hasData => totals.any((value) => value > 0);

  @override
  Widget build(BuildContext context) {
    final peak = peakHour(totals);
    final maximum = totals.fold<int>(0, (a, b) => a > b ? a : b);
    return Container(
      key: const ValueKey('dashboard-hours-card'),
      padding: EdgeInsets.all(compact ? 12 : 14),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        border: Border.all(color: AppPalette.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('Jam ramai · ${windowDays == 7 ? '7 hari' : 'hari ini'}',
                style: AppType.cardTitle),
          ),
          if (peak != null) ...[
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                '${hourLabel(peak)} · ${compactRupiah(totals[peak])}',
                key: const ValueKey('hours-peak'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: AppType.meta,
              ),
            ),
          ],
        ]),
        const SizedBox(height: 8),
        ChoiceSegments(
          labels: const ['7 hari', 'Hari ini'],
          keys: const ['hours-7', 'hours-today'],
          selected: windowDays == 7 ? 0 : 1,
          onSelected: (index) => onChanged(index == 0 ? 7 : 1),
          dense: true,
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 140,
          width: double.infinity,
          child: _hasData
              ? BarChart(
                  BarChartData(
                    minY: 0,
                    maxY: maximum <= 0 ? 1 : maximum * 1.15,
                    alignment: BarChartAlignment.spaceAround,
                    gridData: ReportChart.grid(),
                    borderData: ReportChart.border,
                    barTouchData: ReportChart.barTouchOff,
                    rangeAnnotations: RangeAnnotations(
                      verticalRangeAnnotations: [
                        for (final range in _ranges(closedHours))
                          VerticalRangeAnnotation(
                            x1: range.$1.toDouble() - 0.5,
                            x2: range.$2.toDouble() + 0.5,
                            color: AppPalette.cremaDark.withValues(alpha: .7),
                          ),
                      ],
                    ),
                    titlesData: ReportChart.titles(
                      left: ReportChart.moneyTitles(
                          maximum: maximum.toDouble()),
                      bottom: ReportChart.textTitles([
                        for (var hour = 0; hour < 24; hour++)
                          hour % 3 == 0 ? hourLabel(hour).substring(0, 2) : '',
                      ]),
                    ),
                    barGroups: [
                      for (var hour = 0; hour < 24; hour++)
                        BarChartGroupData(x: hour, barRods: [
                          BarChartRodData(
                            toY: totals[hour].toDouble(),
                            width: compact ? 5 : 7,
                            color: hour == peak
                                ? AppPalette.roastDeep
                                : AppPalette.roast,
                            borderRadius: BorderRadius.zero,
                          ),
                        ]),
                    ],
                  ),
                )
              : Center(
                  child: Text('Belum ada omzet untuk rentang ini',
                      key: const ValueKey('hours-empty'),
                      style: AppType.empty)),
        ),
      ]),
    );
  }

  /// Jam tutup berurutan digabung supaya latar abu tidak bergaris-garis.
  static List<(int, int)> _ranges(Set<int> hours) {
    final sorted = hours.toList()..sort();
    final ranges = <(int, int)>[];
    for (final hour in sorted) {
      if (ranges.isNotEmpty && ranges.last.$2 == hour - 1) {
        ranges[ranges.length - 1] = (ranges.last.$1, hour);
      } else {
        ranges.add((hour, hour));
      }
    }
    return ranges;
  }
}

/// Kartu "Hari ramai": satu batang per nama hari dalam 7 hari terakhir.
class WeekdayCard extends StatelessWidget {
  const WeekdayCard({
    super.key,
    required this.bars,
    required this.busiest,
    required this.quietest,
    this.compact = false,
  });

  final List<WeekdayBar> bars;
  final int? busiest;
  final int? quietest;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final maximum = bars.fold<int>(0, (a, b) => b.omzet > a ? b.omzet : a);
    final quiet = bars.where((bar) => bar.weekday == quietest).firstOrNull;
    return Container(
      key: const ValueKey('dashboard-weekday-card'),
      padding: EdgeInsets.all(compact ? 12 : 14),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        border: Border.all(color: AppPalette.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('Hari ramai · 7 hari', style: AppType.cardTitle),
          ),
          if (quiet != null) ...[
            const SizedBox(width: 8),
            Flexible(
              child: Text('paling sepi: ${quiet.label}',
                  key: const ValueKey('weekday-quietest'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: AppType.meta),
            ),
          ],
        ]),
        const SizedBox(height: 10),
        SizedBox(
          height: 120,
          width: double.infinity,
          child: maximum <= 0
              ? Center(
                  child: Text('Belum ada omzet 7 hari terakhir',
                      key: const ValueKey('weekday-empty'),
                      style: AppType.empty),
                )
              : BarChart(
                  BarChartData(
                    minY: 0,
                    maxY: maximum * 1.15,
                    alignment: BarChartAlignment.spaceAround,
                    gridData: ReportChart.grid(),
                    borderData: ReportChart.border,
                    barTouchData: ReportChart.barTouchOff,
                    titlesData: ReportChart.titles(
                      left: ReportChart.moneyTitles(
                          maximum: maximum.toDouble()),
                      bottom: ReportChart.textTitles(
                          [for (final bar in bars) bar.label]),
                    ),
                    barGroups: [
                      for (var index = 0; index < bars.length; index++)
                        BarChartGroupData(x: index, barRods: [
                          BarChartRodData(
                            toY: bars[index].omzet.toDouble(),
                            width: compact ? 14 : 22,
                            color: bars[index].weekday == busiest
                                ? AppPalette.roast
                                : AppPalette.roast.withValues(alpha: .35),
                            borderRadius: BorderRadius.zero,
                          ),
                        ]),
                    ],
                  ),
                ),
        ),
      ]),
    );
  }
}
