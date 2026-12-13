import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_kpi.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_screen.dart';
import 'package:hallo_kafein_pos/features/pos/pos_api_client.dart';

void main() {
  Future<void> pumpAt(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [posApiClientProvider.overrideWithValue(_LayoutApi())],
      child: const MaterialApp(home: Scaffold(body: DashboardScreen())),
    ));
    await tester.pumpAndSettle();
  }

  Rect rectOf(WidgetTester tester, String key) =>
      tester.getRect(find.byKey(ValueKey(key)));

  // Ponsel menampilkan satu kategori; 0 penjualan, 1 menu, 2 operasional.
  Future<void> selectSection(WidgetTester tester, int index) async {
    await tester.tap(find.byKey(ValueKey('section-chip-$index')));
    await tester.pumpAndSettle();
  }

  void expectNoClippedText(WidgetTester tester) {
    final paragraphs = tester
        .renderObjectList<RenderParagraph>(find.byType(RichText))
        .where((paragraph) => paragraph.didExceedMaxLines);
    expect(paragraphs.map((p) => p.text.toPlainText()), isEmpty,
        reason: 'teks terpotong');
  }

  testWidgets('400 px: two rows of two, equal widths and heights',
      (tester) async {
    await pumpAt(tester, 400);

    expect(tester.takeException(), isNull);
    final omzet = rectOf(tester, 'dashboard-revenue-card');
    final transactions = rectOf(tester, 'kpi-transactions');
    final average = rectOf(tester, 'kpi-average');
    final margin = rectOf(tester, 'kpi-margin');

    expect(omzet.top, transactions.top);
    expect(average.top, margin.top);
    expect(margin.top, greaterThan(omzet.bottom));
    expect(omzet.width, closeTo(transactions.width, 0.5));
    expect(omzet.height, closeTo(transactions.height, 0.5));
    expect(average.height, closeTo(margin.height, 0.5));
    expect(omzet.width, closeTo(average.width, 0.5));
    expect(find.byKey(const ValueKey('range-today')), findsOneWidget);
    expect(find.text('30 hari'), findsOneWidget);
    expect(find.text('Jam ramai · 7 hari'), findsOneWidget,
        reason: 'kategori Penjualan tampil lebih dulu di ponsel');
    expect(find.text('Perlu perhatian'), findsNothing,
        reason: 'kartu kategori lain baru tampil setelah chip dipilih');

    await selectSection(tester, 2);
    expect(find.text('Perlu perhatian'), findsOneWidget);
    expect(find.text('Susu UHT · 2 hari · beli 12 L'), findsOneWidget);
    expectNoClippedText(tester);
  });

  testWidgets('900 px: four cards in one row, no clipping', (tester) async {
    await pumpAt(tester, 900);

    expect(tester.takeException(), isNull);
    final cards = [
      rectOf(tester, 'dashboard-revenue-card'),
      rectOf(tester, 'kpi-transactions'),
      rectOf(tester, 'kpi-average'),
      rectOf(tester, 'kpi-margin'),
    ];
    for (final card in cards) {
      expect(card.top, cards.first.top);
      expect(card.width, closeTo(cards.first.width, 0.5));
      expect(card.height, closeTo(cards.first.height, 0.5));
    }
    expect(cards.first.width, greaterThan(180));
    expectNoClippedText(tester);
  });

  testWidgets('1400 px: four cards stay equal and readable', (tester) async {
    await pumpAt(tester, 1400);

    expect(tester.takeException(), isNull);
    final cards = [
      rectOf(tester, 'dashboard-revenue-card'),
      rectOf(tester, 'kpi-transactions'),
      rectOf(tester, 'kpi-average'),
      rectOf(tester, 'kpi-margin'),
    ];
    for (final card in cards) {
      expect(card.top, cards.first.top);
      expect(card.width, closeTo(cards.first.width, 0.5));
    }
    expectNoClippedText(tester);
  });

  /// Bagian 2.1: kiri 58%, kanan 42%, celah 12 px, padding halaman 20 px.
  void expectTwoColumns(WidgetTester tester, double width) {
    const pagePadding = 20.0;
    const gap = 12.0;
    final content = width - pagePadding * 2;
    final chart = rectOf(tester, 'dashboard-revenue-chart');
    final hours = rectOf(tester, 'dashboard-hours-card');
    final weekday = rectOf(tester, 'dashboard-weekday-card');
    final menu = rectOf(tester, 'dashboard-menu-card');
    final payment = rectOf(tester, 'dashboard-payment-card');
    final attention = rectOf(tester, 'dashboard-attention');
    final stock = rectOf(tester, 'dashboard-stock-card');
    final prediction = rectOf(tester, 'dashboard-prediction-card');
    final anomaly = rectOf(tester, 'dashboard-anomaly-card');

    expect(chart.left, closeTo(pagePadding, 0.5));
    expect(chart.width, closeTo((content - gap) * 0.58, 0.5));
    expect(attention.left, closeTo(chart.right + gap, 0.5));
    expect(attention.width, closeTo((content - gap) * 0.42, 0.5));
    expect(attention.right, closeTo(width - pagePadding, 0.5));

    // Grafik sejajar dengan blok perhatian; jam dan hari di baris kedua.
    expect(attention.top, closeTo(chart.top, 0.5));
    expect(hours.left, closeTo(chart.left, 0.5));
    expect(hours.width, closeTo(chart.width, 0.5));
    expect(hours.top, greaterThan(chart.bottom));

    // Kolom kiri berlanjut ke bawah: hari, menu, pembayaran.
    for (final card in [weekday, menu, payment]) {
      expect(card.left, closeTo(chart.left, 0.5));
      expect(card.width, closeTo(chart.width, 0.5));
    }
    expect(weekday.top, greaterThan(hours.bottom));
    expect(menu.top, greaterThan(weekday.bottom));
    expect(payment.top, greaterThan(menu.bottom));

    // Kolom kanan: perhatian, persediaan, prediksi, anomali.
    for (final card in [stock, prediction, anomaly]) {
      expect(card.left, closeTo(attention.left, 0.5));
      expect(card.width, closeTo(attention.width, 0.5));
    }
    expect(stock.top, greaterThan(attention.bottom));
    expect(prediction.top, greaterThan(stock.bottom));
    expect(anomaly.top, greaterThan(prediction.bottom));

    // Baris KPI tetap selebar halaman, di atas dua kolom.
    final omzet = rectOf(tester, 'dashboard-revenue-card');
    final margin = rectOf(tester, 'kpi-margin');
    expect(omzet.left, closeTo(pagePadding, 0.5));
    expect(margin.right, closeTo(width - pagePadding, 0.5));
    expect(omzet.top, closeTo(margin.top, 0.5));
    expect(omzet.bottom, lessThan(chart.top));
  }

  testWidgets('1000 px: two columns at 58 and 42 percent', (tester) async {
    await pumpAt(tester, 1000);

    expect(tester.takeException(), isNull);
    expectTwoColumns(tester, 1000);
    expectNoClippedText(tester);
  });

  testWidgets('1400 px: two columns keep the same split', (tester) async {
    await pumpAt(tester, 1400);

    expect(tester.takeException(), isNull);
    expectTwoColumns(tester, 1400);
    expectNoClippedText(tester);
  });

  testWidgets('insight cards show their numbers, payments follow the range',
      (tester) async {
    await pumpAt(tester, 400);

    await selectSection(tester, 1);
    expect(find.byKey(const ValueKey('dashboard-menu-card')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('dashboard-payment-card')), findsOneWidget);
    expect(find.text('Rp 100rb · 66,7%'), findsOneWidget);
    expect(find.text('Rp 50rb · 33,3%'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('range-7')));
    await tester.pumpAndSettle();
    expect(find.text('Rp 700rb · 66,7%'), findsOneWidget);
    expect(find.text('Rp 350rb · 33,3%'), findsOneWidget);

    await selectSection(tester, 2);
    expect(find.byKey(const ValueKey('dashboard-stock-card')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('dashboard-anomaly-card')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('dashboard-prediction-card')), findsOneWidget);
    expect(find.text('4,2 L / 6 L'), findsOneWidget);
    expect(find.text('Es Kopi Susu · 28 unit'), findsOneWidget);
    // Kemarin Rp 690rb di atas dasar Rp 300rb, jadi lonjakan.
    final yesterday = shiftIsoDay(
      DateTime.now().toIso8601String().substring(0, 10),
      -1,
    );
    expect(find.byKey(ValueKey('anomaly-$yesterday')), findsOneWidget);
    expect(find.textContaining('Lonjakan · Rp 690rb'), findsOneWidget);
    expectNoClippedText(tester);
  });

  testWidgets('999 px stays one column, 1000 px splits', (tester) async {
    await pumpAt(tester, 999);
    final narrowChart = rectOf(tester, 'dashboard-revenue-chart');
    final narrowAttention = rectOf(tester, 'dashboard-attention');
    expect(narrowChart.top,
        greaterThan(rectOf(tester, 'dashboard-revenue-card').bottom));
    expect(narrowAttention.top, greaterThan(narrowChart.bottom));
    expect(narrowChart.width, closeTo(narrowAttention.width, 0.5));

    await pumpAt(tester, 1000);
    expect(
      rectOf(tester, 'dashboard-attention').top,
      closeTo(rectOf(tester, 'dashboard-revenue-chart').top, 0.5),
    );
  });

  testWidgets('699 px falls back to two rows, 700 px uses one row',
      (tester) async {
    await pumpAt(tester, 699);
    expect(rectOf(tester, 'kpi-transactions').top,
        rectOf(tester, 'dashboard-revenue-card').top);
    expect(rectOf(tester, 'kpi-average').top,
        greaterThan(rectOf(tester, 'dashboard-revenue-card').bottom));

    await pumpAt(tester, 700);
    expect(rectOf(tester, 'kpi-average').top,
        rectOf(tester, 'dashboard-revenue-card').top);
  });
}

class _LayoutApi extends PosApiClient {
  _LayoutApi()
      : super(
          baseUrl: 'https://pos.example.test',
          dio: Dio(BaseOptions(baseUrl: 'https://pos.example.test')),
        );

  @override
  Future<List<Map<String, dynamic>>> fetchSalesDailyRows({
    required String from,
    required String to,
  }) async {
    final rows = <Map<String, dynamic>>[
      {
        'day': to,
        'transactions': 24,
        'grossAmount': 800000,
        'refundAmount': 56000,
        'hppKnownAmount': 380000,
        'linesWithoutHpp': 3,
      },
      {
        'day': shiftIsoDay(to, -1),
        'transactions': 20,
        'grossAmount': 690000,
        'refundAmount': 0,
        'linesWithoutHpp': 0,
        'hppKnownAmount': 345000,
      },
    ];
    for (var index = 2; index <= 27; index++) {
      rows.add({
        'day': shiftIsoDay(to, -index),
        'transactions': 10,
        'grossAmount': 300000,
        'refundAmount': 0,
        'hppKnownAmount': 150000,
        'linesWithoutHpp': 0,
      });
    }
    return rows;
  }

  @override
  Future<Map<String, dynamic>> fetchSalesComparison({
    String? day,
    String? until,
  }) async =>
      {
        'day': day,
        'until': until,
        'current': {
          'transactions': 24,
          'grossAmount': 800000,
          'refundAmount': 56000,
        },
        'previous': {
          'transactions': 20,
          'grossAmount': 690000,
          'refundAmount': 0,
        },
      };

  @override
  Future<Map<String, dynamic>> fetchRestockSuggestions() async => {
        'suggestions': [
          {
            'name': 'Susu UHT',
            'baseUnit': 'MILLILITER',
            'status': 'URGENT',
            'coverDays': 2.0,
            'suggestedQuantity': 12000.0,
            'availableQuantity': 4200.0,
            'reorderLevel': 6000.0,
          },
          {
            'name': 'Gula',
            'baseUnit': 'GRAM',
            'status': 'REORDER',
            'coverDays': 5.0,
            'suggestedQuantity': 8000.0,
            'availableQuantity': 5000.0,
            'reorderLevel': 4000.0,
          },
        ],
      };

  @override
  Future<Map<String, dynamic>> fetchSalesForecast({int limit = 3}) async {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    return {
        'menus': [
          {
            'productName': 'Es Kopi Susu',
            'forecast': {
              'days': [
                for (var step = 0; step < 14; step++) shiftIsoDay(today, step),
              ],
              'units': [for (var step = 0; step < 14; step++) 2.0],
              'movingAverage7': [for (var step = 0; step < 14; step++) 1.5],
              'movingAverage28': [for (var step = 0; step < 14; step++) 1.0],
            },
          },
        ],
        'skipped': [],
      };
  }

  @override
  Future<Map<String, dynamic>> fetchSalesBreakdown({
    required String from,
    required String to,
  }) async =>
      {
        'payments': [
          for (var step = 0; step < 30; step++) ...[
            {
              'day': shiftIsoDay(to, -step),
              'method': 'CASH',
              'transactions': 10,
              'grossAmount': 100000,
            },
            {
              'day': shiftIsoDay(to, -step),
              'method': 'QRIS',
              'transactions': 5,
              'grossAmount': 50000,
            },
          ],
        ],
        'menus': [
          {'productName': 'Es Kopi Susu', 'units': 320, 'grossAmount': 300000},
          {'productName': 'Americano', 'units': 210, 'grossAmount': 200000},
        ],
      };

  @override
  Future<List<Map<String, dynamic>>> fetchSalesHourly({
    required String from,
    required String to,
  }) async => [
        for (var step = 0; step < 7; step++)
          for (final hour in [8, 9, 10, 19])
            {
              'day': shiftIsoDay(to, -step),
              'hour': hour,
              'grossAmount': 40000 + hour * 1000 + step * 500,
            },
      ];

  @override
  Future<Map<String, dynamic>> fetchOutletSettings() async => {
        'timezone': 'Asia/Jakarta',
        'revenueTargets': [
          {'effectiveFrom': '2026-12-01', 'amount': 1500000},
        ],
        'businessHours': [
          for (var weekday = 1; weekday <= 7; weekday++)
            {
              'weekday': weekday,
              'isClosed': false,
              'openMinute': 420,
              'closeMinute': 1320,
            },
        ],
      };

  @override
  Future<void> close() async {}
}
