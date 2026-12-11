import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_kpi.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_revenue_chart.dart';
import 'package:hallo_kafein_pos/features/pos/report_chart_style.dart';

const _today = '2026-12-10';

/// 14 titik: nilai naik ke 2,14 juta lalu turun ke 744 ribu seperti fixture.
const _values = [
  1420000,
  1610000,
  1880000,
  1240000,
  1310000,
  1460000,
  1720000,
  1980000,
  2140000,
  1560000,
  1680000,
  1980000,
  2000000,
  744000,
];

List<DailyOmzet> _series() => [
      for (var index = 0; index < _values.length; index++)
        DailyOmzet(
          day: shiftIsoDay(_today, index - (_values.length - 1)),
          omzet: _values[index],
        ),
    ];

void main() {
  group('revenueSeries', () {
    test('keeps 14 days ending today, with zeros for missing days', () {
      final kpi = DashboardKpi.fromRows(
        [
          {'day': _today, 'grossAmount': 744000, 'refundAmount': 0},
          {
            'day': shiftIsoDay(_today, -1),
            'grossAmount': 690000,
            'refundAmount': 20000,
          },
        ],
        today: _today,
      );

      expect(kpi.revenueSeries, hasLength(chartDays));
      expect(kpi.revenueSeries.last.day, _today);
      expect(kpi.revenueSeries.last.omzet, 744000);
      expect(kpi.revenueSeries[12].omzet, 670000);
      expect(kpi.revenueSeries.first.omzet, 0);
      expect(shiftIsoDay(_today, -13), kpi.revenueSeries.first.day);
    });

    test('formats short day labels in Indonesian', () {
      expect(shortDayLabel('2026-12-10'), '10 Des');
      expect(shortDayLabel('2026-08-01'), '1 Agu');
      expect(shortDayLabel('2026-05-31'), '31 Mei');
    });
  });

  group('RevenueChartCard', () {
    Future<void> pump(WidgetTester tester, List<DailyOmzet> series) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                const SizedBox(height: 200),
                RevenueChartCard(series: series),
                const SizedBox(height: 600),
              ],
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    String selectedLabel(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const ValueKey('revenue-chart-selected')))
        .data!;

    testWidgets('starts on today and shows its omzet', (tester) async {
      await pump(tester, _series());

      expect(find.text('Omzet 14 hari'), findsOneWidget);
      expect(selectedLabel(tester), '10 Des · Rp 744rb');
    });

    testWidgets('a tap picks the nearest day', (tester) async {
      await pump(tester, _series());
      final rect =
          tester.getRect(find.byKey(const ValueKey('revenue-chart-interaction')));

      await tester.tapAt(
          Offset(rect.left + ReportChart.moneyAxisWidth + 2, rect.center.dy));
      await tester.pumpAndSettle();

      expect(selectedLabel(tester), '27 Nov · Rp 1,4jt');
    });

    testWidgets('the two plot edges map to the first and last day',
        (tester) async {
      await pump(tester, _series());
      final rect =
          tester.getRect(find.byKey(const ValueKey('revenue-chart-interaction')));
      const axis = ReportChart.moneyAxisWidth;

      await tester.tapAt(Offset(rect.right - 2, rect.center.dy));
      await tester.pumpAndSettle();
      expect(selectedLabel(tester), '10 Des · Rp 744rb');

      await tester.tapAt(Offset(rect.left + axis + 1, rect.center.dy));
      await tester.pumpAndSettle();
      expect(selectedLabel(tester), '27 Nov · Rp 1,4jt');
    });

    testWidgets('a tap on the value axis selects the first day, not a later one',
        (tester) async {
      await pump(tester, _series());
      final rect =
          tester.getRect(find.byKey(const ValueKey('revenue-chart-interaction')));

      await tester.tapAt(Offset(rect.right - 2, rect.center.dy));
      await tester.pumpAndSettle();
      expect(selectedLabel(tester), '10 Des · Rp 744rb');

      await tester.tapAt(Offset(rect.left + 4, rect.center.dy));
      await tester.pumpAndSettle();
      expect(selectedLabel(tester), '27 Nov · Rp 1,4jt');
    });

    testWidgets('a horizontal drag moves the selection', (tester) async {
      await pump(tester, _series());
      final rect =
          tester.getRect(find.byKey(const ValueKey('revenue-chart-interaction')));

      await tester.tapAt(
          Offset(rect.left + ReportChart.moneyAxisWidth + 2, rect.center.dy));
      await tester.pumpAndSettle();
      expect(selectedLabel(tester), '27 Nov · Rp 1,4jt');

      await tester.dragFrom(
        Offset(rect.left + ReportChart.moneyAxisWidth + 2, rect.center.dy),
        Offset(rect.width * 0.5, 0),
      );
      await tester.pumpAndSettle();

      expect(selectedLabel(tester), isNot('27 Nov · Rp 1,4jt'));
      expect(selectedLabel(tester), contains('Des'));
    });

    testWidgets('a vertical drag scrolls the page and keeps the point',
        (tester) async {
      await pump(tester, _series());
      final before = selectedLabel(tester);
      final rect =
          tester.getRect(find.byKey(const ValueKey('revenue-chart-interaction')));

      await tester.dragFrom(rect.center, const Offset(0, -120));
      await tester.pumpAndSettle();

      expect(selectedLabel(tester), before);
      final scrollable =
          tester.state<ScrollableState>(find.byType(Scrollable).first);
      expect(scrollable.position.pixels, greaterThan(0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('says so when no day in the window has omzet', (tester) async {
      final empty = [
        for (final point in _series())
          DailyOmzet(day: point.day, omzet: 0),
      ];
      await pump(tester, empty);

      expect(find.byKey(const ValueKey('revenue-chart-empty')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('revenue-chart-interaction')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
