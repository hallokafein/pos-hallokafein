import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_kpi.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_screen.dart';
import 'package:hallo_kafein_pos/features/pos/pos_api_client.dart';
import 'package:hallo_kafein_pos/features/pos/revenue_target.dart';
import 'package:hallo_kafein_pos/features/pos/revenue_target_card.dart';
import 'package:hallo_kafein_pos/features/pos/sparkline.dart';

void main() {
  group('target maths', () {
    test('floor percent so the target never looks closer than it is', () {
      const progress = RevenueTargetProgress(omzet: 744000, target: 1500000);
      expect(progress.percent, 49);
      expect(progress.remaining, 756000);
      expect(progress.reached, isFalse);
    });

    test('remaining never goes below zero', () {
      const progress = RevenueTargetProgress(omzet: 2000000, target: 1500000);
      expect(progress.remaining, 0);
      expect(progress.percent, 100);
      expect(progress.reached, isTrue);
    });

    test('compact rupiah rounds down, never up', () {
      expect(compactRupiah(744000), 'Rp 744rb');
      expect(compactRupiah(1500000), 'Rp 1,5jt');
      expect(compactRupiah(999999), 'Rp 999rb');
      expect(compactRupiah(2000000), 'Rp 2jt');
      expect(compactRupiah(900), 'Rp900');
    });

    test('picks the newest target that already applies on the day', () {
      final targets = <Map<String, dynamic>>[
        {'effectiveFrom': '2026-12-01', 'amount': 1500000},
        {'effectiveFrom': '2026-12-10', 'amount': 1750000},
        {'effectiveFrom': '2026-12-20', 'amount': 2000000},
      ];
      expect(targetAmountForDay(targets, '2026-12-10'), 1750000);
      expect(targetAmountForDay(targets, '2026-12-19'), 1750000);
      expect(targetAmountForDay(targets, '2026-11-30'), isNull);
      expect(targetAmountForDay(const [], '2026-12-10'), isNull);
    });

    test('sparkline keeps the last 13 days, oldest first', () {
      final values = [
        1420000, 1610000, 1880000, 1240000, 1310000, 1460000, 1720000,
        1980000, 2140000, 1560000, 1680000, 1980000, 744000,
      ];
      const today = '2026-12-10';
      final rows = [
        for (var index = 0; index < values.length; index++)
          {
            'day': shiftIsoDay(today, index - 12),
            'grossAmount': values[index],
            'refundAmount': 0,
          },
      ];

      final kpi = DashboardKpi.fromRows(rows, today: today);

      expect(kpi.omzetSparkline, values);
      expect(kpi.omzetSparkline, hasLength(13));
    });

    test('seven-day window sums both windows and compares them', () {
      const today = '2026-12-10';
      final rows = <Map<String, dynamic>>[
        {
          'day': today,
          'transactions': 10,
          'grossAmount': 100000,
          'refundAmount': 0,
          'hppKnownAmount': 50000,
          'linesWithoutHpp': 1,
        },
        for (var step = 1; step <= 6; step++)
          {
            'day': shiftIsoDay(today, -step),
            'transactions': 5,
            'grossAmount': 50000,
            'refundAmount': 0,
            'hppKnownAmount': 25000,
            'linesWithoutHpp': 0,
          },
        for (var step = 7; step <= 13; step++)
          {
            'day': shiftIsoDay(today, -step),
            'transactions': 4,
            'grossAmount': 40000,
            'refundAmount': 0,
            'hppKnownAmount': 20000,
            'linesWithoutHpp': 0,
          },
      ];

      final kpi = DashboardKpi.fromRows(rows, today: today, windowDays: 7);

      expect(kpi.omzet, 400000);
      expect(kpi.omzetPrevious, 280000);
      expect(kpi.transactions, 40);
      expect(kpi.transactionsPrevious, 28);
      expect(kpi.averageTicket, 10000);
      expect(kpi.marginLinesWithoutHpp, 1);
    });

    test('thirty-day window ignores days outside the window', () {
      const today = '2026-12-10';
      final rows = [
        for (var step = 0; step < 40; step++)
          {
            'day': shiftIsoDay(today, -step),
            'transactions': 1,
            'grossAmount': 10000,
            'refundAmount': 0,
          },
      ];

      final kpi = DashboardKpi.fromRows(rows, today: today, windowDays: 30);

      expect(kpi.omzet, 300000);
      expect(kpi.transactions, 30);
      // Hanya 10 hari yang punya baris di jendela pembanding.
      expect(kpi.omzetPrevious, 100000);
    });

    test('sparkline stays hidden when no day has omzet', () {
      expect(
        DashboardKpi.fromRows(const [], today: '2026-12-10').omzetSparkline,
        isEmpty,
      );
    });

    test('net omzet subtracts refunds', () {
      expect(
        netFromSalesRow({'grossAmount': 800000, 'refundAmount': 56000}),
        744000,
      );
      expect(netFromSalesRow(const {}), 0);
    });
  });

  group('RevenueTargetCard', () {
    Future<void> pump(WidgetTester tester, Widget card) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: card)));
      await tester.pump();
    }

    testWidgets('shows bar, floor percent and remaining rupiah',
        (tester) async {
      await pump(
        tester,
        const RevenueTargetCard(omzet: 744000, target: 1500000),
      );

      expect(find.text('Rp 744rb'), findsOneWidget);
      expect(find.text('dari Rp 1,5jt · kurang Rp 756rb'), findsOneWidget);
      expect(find.byKey(const ValueKey('revenue-target-track')), findsOneWidget);
      final fill = tester.widget<FractionallySizedBox>(
          find.byType(FractionallySizedBox));
      expect(fill.widthFactor, closeTo(0.49, 0.0001));
    });

    testWidgets('hides every target label when no target is set',
        (tester) async {
      await pump(tester, const RevenueTargetCard(omzet: 744000, target: null));

      expect(find.text('Rp 744rb'), findsOneWidget);
      expect(find.byKey(const ValueKey('revenue-target-label')), findsNothing);
      expect(find.byKey(const ValueKey('revenue-target-track')), findsNothing);
      expect(find.textContaining('kurang'), findsNothing);
    });

    testWidgets('hides the bar when the target is zero', (tester) async {
      await pump(tester, const RevenueTargetCard(omzet: 744000, target: 0));

      expect(find.byKey(const ValueKey('revenue-target-track')), findsNothing);
      expect(find.byKey(const ValueKey('revenue-target-label')), findsNothing);
    });

    testWidgets('says tercapai when the omzet passes the target',
        (tester) async {
      await pump(
        tester,
        const RevenueTargetCard(omzet: 2000000, target: 1500000),
      );

      expect(find.text('dari Rp 1,5jt · tercapai'), findsOneWidget);
      final fill = tester.widget<FractionallySizedBox>(
          find.byType(FractionallySizedBox));
      expect(fill.widthFactor, 1);
    });

    testWidgets('shows a dash and no bar when there is no omzet data',
        (tester) async {
      await pump(tester, const RevenueTargetCard(omzet: null, target: 1500000));

      expect(find.text('—'), findsOneWidget);
      expect(find.byKey(const ValueKey('revenue-target-track')), findsNothing);
      expect(find.byKey(const ValueKey('revenue-target-label')), findsNothing);
    });
  });

  group('DashboardScreen', () {
    Future<void> pumpDashboard(
      WidgetTester tester,
      _DashboardApi api, {
      ValueChanged<String>? onOpenTab,
    }) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [posApiClientProvider.overrideWithValue(api)],
        child: MaterialApp(
            home: Scaffold(body: DashboardScreen(onOpenTab: onOpenTab))),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('connects today omzet to the saved target', (tester) async {
      final api = _DashboardApi(targets: [
        {'effectiveFrom': '2026-12-01', 'amount': 1500000},
      ]);
      await pumpDashboard(tester, api);

      expect(find.text('Rp 744rb'), findsOneWidget);
      expect(find.text('+7,8% vs kemarin Rp 690rb'), findsOneWidget);
      expect(find.text('dari Rp 1,5jt · kurang Rp 756rb'), findsOneWidget);
      expect(find.byKey(const ValueKey('revenue-target-track')), findsOneWidget);
      expect(shiftIsoDay(api.lastTo!, -59), api.lastFrom);
    });

    testWidgets('three KPI cards show the fixture numbers', (tester) async {
      final api = _DashboardApi(targets: [
        {'effectiveFrom': '2026-12-01', 'amount': 1500000},
      ]);
      await pumpDashboard(tester, api);

      // 24 transaksi, +4 dari kemarin (20).
      expect(find.text('24'), findsOneWidget);
      expect(find.text('+4 vs kemarin'), findsOneWidget);
      // 744.000 ÷ 24 = 31.000, dibanding 8.400.000 ÷ 280 = 30.000.
      expect(find.text('Rp 31rb'), findsOneWidget);
      expect(find.text('+3,3% vs Rp 30rb'), findsOneWidget);
      // (744.000 − 380.000) ÷ 744.000 = 48,9%, tampil 49%.
      expect(find.text('49%*'), findsOneWidget);
      final sparkline = tester.widget<Sparkline>(find.byType(Sparkline));
      expect(sparkline.points, hasLength(13));
      expect(sparkline.points.last, 744000);
      // Hari dasar HPP-nya setengah omzet, jadi margin dasar 50%.
      expect(find.text('-1 poin vs 50% · 3 baris tanpa HPP'), findsOneWidget);
    });

    testWidgets('margin baseline hides when the base days have no HPP',
        (tester) async {
      final api = _DashboardApi(targets: const [], baselineHpp: false);
      await pumpDashboard(tester, api);

      expect(find.text('49%*'), findsOneWidget);
      expect(find.text('3 baris tanpa HPP'), findsOneWidget);
      expect(find.textContaining('poin dari'), findsNothing);
    });

    testWidgets('margin shows no value and no baseline without today HPP',
        (tester) async {
      final api = _DashboardApi(targets: const [], todayHpp: null);
      await pumpDashboard(tester, api);

      expect(find.textContaining('poin dari'), findsNothing);
      expect(find.text('—'), findsOneWidget);
      expect(find.byKey(const ValueKey('kpi-margin')), findsOneWidget);
    });

    testWidgets('deltas use the same clock, not the full previous day',
        (tester) async {
      // Kemarin penuh 1.050.000, tetapi sampai jam yang sama 690.000.
      final api = _DashboardApi(
        targets: const [],
        yesterdayTransactions: 30,
        yesterdayNet: 1050000,
      );
      await pumpDashboard(tester, api);

      expect(find.text('Rp 744rb'), findsOneWidget);
      expect(find.text('+7,8% vs kemarin Rp 690rb'), findsOneWidget);
      expect(find.text('+4 vs kemarin'), findsOneWidget);
    });

    testWidgets('hides the deltas when the comparison fails', (tester) async {
      final api = _DashboardApi(targets: const [], failComparison: true);
      await pumpDashboard(tester, api);

      expect(find.text('Rp 744rb'), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-revenue-delta')), findsNothing);
      expect(find.textContaining('vs kemarin'), findsNothing);
      expect(find.byKey(const ValueKey('dashboard-error')), findsNothing);
    });

    testWidgets('shows the busy hours and busiest day cards', (tester) async {
      final api = _DashboardApi(targets: const []);
      await pumpDashboard(tester, api);

      expect(find.text('Jam ramai · 7 hari'), findsOneWidget);
      expect(find.byKey(const ValueKey('hours-peak')), findsOneWidget);
      expect(find.text('Hari ramai · 7 hari'), findsOneWidget);
    });

    testWidgets('attention rows ask for the right report tab', (tester) async {
      final api = _DashboardApi(
        targets: const [],
        restock: const [
          {
            'name': 'Susu UHT',
            'baseUnit': 'MILLILITER',
            'status': 'URGENT',
            'coverDays': 2.0,
            'suggestedQuantity': 12000.0,
          },
        ],
      );
      final opened = <String>[];
      await pumpDashboard(tester, api, onOpenTab: opened.add);

      await tester.ensureVisible(find.text('Susu UHT · 2 hari · beli 12 L'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Susu UHT · 2 hari · beli 12 L'));
      await tester.pump();
      expect(opened, ['Bahan Baku']);

      await tester.ensureVisible(find.text('HPP 3 baris belum lengkap'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('HPP 3 baris belum lengkap'));
      await tester.pump();
      expect(opened, ['Bahan Baku', 'Penjualan']);
    });

    testWidgets('range picker starts on Hari ini and switches the numbers',
        (tester) async {
      final api = _DashboardApi(targets: [
        {'effectiveFrom': '2026-12-01', 'amount': 1500000},
      ]);
      await pumpDashboard(tester, api);

      expect(find.text('RINGKASAN · HARI INI'), findsOneWidget);
      expect(find.text('Omzet bersih · hari ini'), findsOneWidget);
      expect(find.text('+4 vs kemarin'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('range-7')));
      await tester.pumpAndSettle();

      expect(find.text('RINGKASAN · 7 HARI TERAKHIR'), findsOneWidget);
      expect(find.text('Omzet bersih · 7 hari terakhir'), findsOneWidget);
      expect(find.textContaining('vs 7 hari sebelumnya'), findsWidgets);
      // Target harian 1,5jt dijumlahkan untuk 7 hari.
      expect(find.textContaining('dari Rp 10,5jt'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('range-30')));
      await tester.pumpAndSettle();

      expect(find.text('RINGKASAN · 30 HARI TERAKHIR'), findsOneWidget);
      expect(find.textContaining('vs 30 hari sebelumnya'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('range-today')));
      await tester.pumpAndSettle();

      expect(find.text('RINGKASAN · HARI INI'), findsOneWidget);
    });

    testWidgets('thin baseline shows the count, not a percent', (tester) async {
      final api = _DashboardApi(
        targets: const [],
        baselineDays: 0,
        yesterdayTransactions: 4,
        yesterdayNet: 100000,
        previousTransactions: 4,
        previousNet: 100000,
      );
      await pumpDashboard(tester, api);

      expect(find.text('dasar hanya 4 transaksi'), findsOneWidget);
      expect(find.textContaining('% dari'), findsNothing);
      // Kemarin 4 transaksi: omzet dibandingkan dengan rupiahnya saja.
      expect(find.text('vs kemarin Rp 100rb'), findsOneWidget);
      expect(find.textContaining('% vs'), findsNothing);
    });

    testWidgets('omzet shows without a bar before a target is saved',
        (tester) async {
      final api = _DashboardApi(targets: const []);
      await pumpDashboard(tester, api);

      expect(find.text('Rp 744rb'), findsOneWidget);
      expect(find.byKey(const ValueKey('revenue-target-label')), findsNothing);
      expect(find.byKey(const ValueKey('revenue-target-track')), findsNothing);
    });

    testWidgets('a failed target request keeps the omzet and drops only the bar',
        (tester) async {
      final api = _DashboardApi(
        targets: [
          {'effectiveFrom': '2026-12-01', 'amount': 1500000},
        ],
        failTarget: true,
      );
      await pumpDashboard(tester, api);

      expect(find.text('Rp 744rb'), findsOneWidget);
      expect(find.byKey(const ValueKey('revenue-target-label')), findsNothing);
      expect(find.byKey(const ValueKey('revenue-target-track')), findsNothing);
      expect(find.byKey(const ValueKey('dashboard-error')), findsNothing);
    });

    testWidgets('a failed omzet request shows the error and can retry',
        (tester) async {
      final api = _DashboardApi(targets: const [], failSales: true);
      await pumpDashboard(tester, api);

      expect(find.byKey(const ValueKey('dashboard-error')), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-revenue-card')), findsNothing);

      api.failSales = false;
      await tester.tap(find.byKey(const ValueKey('dashboard-retry')));
      await tester.pumpAndSettle();

      expect(find.text('Rp 744rb'), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-error')), findsNothing);
    });
  });
}

class _DashboardApi extends PosApiClient {
  _DashboardApi({
    required this.targets,
    this.failTarget = false,
    this.failSales = false,
    this.baselineDays = 26,
    this.yesterdayTransactions = 20,
    this.yesterdayNet = 690000,
    this.baselineHpp = true,
    this.todayHpp = 380000,
    this.failComparison = false,
    this.previousTransactions = 20,
    this.previousNet = 690000,
    this.restock = const [],
  }) : super(baseUrl: 'https://pos.example.test', dio: _emptyDio());

  final List<Map<String, dynamic>> targets;
  bool failTarget;
  bool failSales;
  final int baselineDays;
  final int yesterdayTransactions;
  final int yesterdayNet;
  final bool baselineHpp;
  final double? todayHpp;
  final bool failComparison;
  final int previousTransactions;
  final int previousNet;
  final List<Map<String, dynamic>> restock;
  String? lastFrom;
  String? lastTo;

  static Dio _emptyDio() =>
      Dio(BaseOptions(baseUrl: 'https://pos.example.test'));

  @override
  Future<List<Map<String, dynamic>>> fetchSalesDailyRows({
    required String from,
    required String to,
  }) async {
    if (failSales) throw Exception('omzet offline');
    lastFrom = from;
    lastTo = to;
    final today = to;
    final yesterday = shiftIsoDay(today, -1);
    final rows = <Map<String, dynamic>>[
      {
        'day': today,
        'transactions': 24,
        'grossAmount': 800000,
        'refundAmount': 56000,
        'hppKnownAmount': todayHpp,
        'linesWithoutHpp': 3,
        'targetAmount': targets.isEmpty ? null : 1500000,
      },
      {
        'day': yesterday,
        'transactions': yesterdayTransactions,
        'grossAmount': yesterdayNet,
        'refundAmount': 0,
        'linesWithoutHpp': 0,
      },
    ];
    // 26 hari lain: total transaksi 260, total omzet 7.710.000 sehingga dasar
    // rata-rata 28 hari tepat 8.400.000 ÷ 280 = 30.000.
    for (var index = 2; index <= baselineDays + 1; index++) {
      final net = index == 2 ? 296550 : 296538;
      rows.add({
        'day': shiftIsoDay(today, -index),
        'transactions': 10,
        'grossAmount': net,
        'refundAmount': 0,
        'hppKnownAmount': baselineHpp ? net / 2 : null,
        'linesWithoutHpp': 0,
      });
    }
    return rows;
  }

  @override
  Future<Map<String, dynamic>> fetchSalesComparison({
    String? day,
    String? until,
  }) async {
    if (failComparison) throw Exception('pembanding offline');
    return {
      'day': day,
      'until': until,
      'current': {
        'transactions': 24,
        'grossAmount': 800000,
        'refundAmount': 56000,
      },
      'previous': {
        'transactions': previousTransactions,
        'grossAmount': previousNet,
        'refundAmount': 0,
      },
    };
  }

  @override
  Future<Map<String, dynamic>> fetchRestockSuggestions() async => {
        'suggestions': restock,
      };

  @override
  Future<List<Map<String, dynamic>>> fetchSalesHourly({
    required String from,
    required String to,
  }) async => [
        {'day': to, 'hour': 8, 'grossAmount': 272000},
        {'day': to, 'hour': 9, 'grossAmount': 286000},
        {'day': to, 'hour': 10, 'grossAmount': 186000},
      ];

  @override
  Future<Map<String, dynamic>> fetchOutletSettings() async {
    if (failTarget) throw Exception('target offline');
    return {
      'timezone': 'Asia/Jakarta',
      'revenueTargets': targets,
      'businessHours': const <Map<String, dynamic>>[],
    };
  }

  @override
  Future<void> close() async {}
}
