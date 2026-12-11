import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_anomalies.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_breakdown.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_insight_cards.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_kpi.dart';

void main() {
  group('paymentShares', () {
    test('splits cash and QRIS into tenths of a percent', () {
      final shares = paymentShares([
        {'method': 'CASH', 'grossAmount': 420000, 'transactions': 14},
        {'method': 'QRIS', 'grossAmount': 324000, 'transactions': 10},
      ]);

      expect(shares.map((share) => share.label), ['Tunai', 'QRIS']);
      expect(shares.first.amount, 420000);
      expect(shares.first.transactions, 14);
      expect(shares.first.percentLabel, '56,5%');
      expect(shares.last.percentLabel, '43,5%');
    });

    test('sums many days and gives the last share the remainder', () {
      final shares = paymentShares([
        {'method': 'CASH', 'day': '2026-12-09', 'grossAmount': 100000},
        {'method': 'QRIS', 'day': '2026-12-09', 'grossAmount': 50000},
        {'method': 'CASH', 'day': '2026-12-10', 'grossAmount': 100000},
        {'method': 'QRIS', 'day': '2026-12-10', 'grossAmount': 50001},
      ]);

      expect(shares.first.amount, 200000);
      expect(shares.last.amount, 100001);
      expect(
        shares.first.percentTenths + shares.last.percentTenths,
        1000,
      );
    });

    test('returns nothing without omzet', () {
      expect(paymentShares(const []), isEmpty);
      expect(
        paymentShares([
          {'method': 'CASH', 'grossAmount': 0},
        ]),
        isEmpty,
      );
    });
  });

  group('topMenus', () {
    test('sorts by units, caps the list and shares the omzet', () {
      final menus = topMenus([
        {'productName': 'Latte', 'units': 180, 'grossAmount': 170000},
        {'productName': 'Es Kopi Susu', 'units': 320, 'grossAmount': 280000},
        {'productName': 'Americano', 'units': 210, 'grossAmount': 200000},
        {'productName': 'Cappuccino', 'units': 150, 'grossAmount': 160000},
        {'productName': 'Matcha', 'units': 96, 'grossAmount': 120000},
        {'productName': 'Teh', 'units': 40, 'grossAmount': 70000},
      ]);

      expect(menus, hasLength(5));
      expect(menus.first.name, 'Es Kopi Susu');
      expect(menus.first.units, 320);
      expect(menus.first.fractionOfTop, 1);
      expect(menus.first.percentLabel, '28%');
      expect(menus.last.name, 'Matcha');
      expect(menus.last.fractionOfTop, closeTo(96 / 320, 0.001));
    });

    test('skips rows without a name', () {
      expect(
        topMenus([
          {'productName': '  ', 'units': 10, 'grossAmount': 1000},
        ]),
        isEmpty,
      );
    });
  });

  group('salesAnomalies', () {
    List<Map<String, dynamic>> days({
      required String today,
      required int count,
      required int gross,
      Map<int, int> spikes = const {},
    }) =>
        [
          for (var back = 0; back < count; back++)
            {
              'day': shiftIsoDay(today, -back),
              'grossAmount': spikes[back] ?? gross,
              'refundAmount': 0,
            },
        ];

    test('marks a spike against the previous 28 days', () {
      final today = '2026-12-10';
      final anomalies = salesAnomalies(
        days(today: today, count: 29, gross: 100000, spikes: {1: 500000}),
        today: today,
      );

      expect(anomalies, hasLength(1));
      expect(anomalies.first.day, '2026-12-09');
      expect(anomalies.first.isSpike, isTrue);
      expect(anomalies.first.label, 'Lonjakan');
      expect(anomalies.first.amount, 500000);
      expect(anomalies.first.expected, 100000);
    });

    test('marks a drop and skips today', () {
      final today = '2026-12-10';
      final anomalies = salesAnomalies(
        days(today: today, count: 29, gross: 100000, spikes: {1: 0, 0: 900000}),
        today: today,
      );

      expect(anomalies.map((item) => item.day), ['2026-12-09']);
      expect(anomalies.first.isSpike, isFalse);
      expect(anomalies.first.label, 'Penurunan');
    });

    test('needs 14 baseline days and real deviation', () {
      final today = '2026-12-10';
      expect(
        salesAnomalies(
          days(today: today, count: 10, gross: 100000, spikes: {1: 900000}),
          today: today,
        ),
        isEmpty,
      );
      expect(
        salesAnomalies(days(today: today, count: 29, gross: 100000),
            today: today),
        isEmpty,
      );
    });

    test('treats a missing day as no data, not zero', () {
      final today = '2026-12-10';
      final rows = days(today: today, count: 29, gross: 100000)
        ..removeWhere((row) => row['day'] == '2026-12-09');
      expect(salesAnomalies(rows, today: today), isEmpty);
    });
  });

  group('cards', () {
    Future<void> pump(WidgetTester tester, Widget child) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 420, child: SingleChildScrollView(child: child)),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('StockCard shows stock against the restock level',
        (tester) async {
      await pump(
        tester,
        StockCard(items: [
          {
            'name': 'Susu UHT',
            'baseUnit': 'MILLILITER',
            'status': 'URGENT',
            'availableQuantity': 4200.0,
            'reorderLevel': 6000.0,
          },
          {
            'name': 'Gula',
            'baseUnit': 'GRAM',
            'status': 'REORDER',
            'availableQuantity': 5000.0,
            'reorderLevel': 4000.0,
          },
          {
            'name': 'Tanpa batas',
            'baseUnit': 'EACH',
            'status': 'URGENT',
            'availableQuantity': 1.0,
            'reorderLevel': 0.0,
          },
        ]),
      );

      expect(find.byKey(const ValueKey('dashboard-stock-card')), findsOneWidget);
      expect(find.text('Persediaan'), findsOneWidget);
      expect(find.text('Susu UHT'), findsOneWidget);
      expect(find.text('4,2 L / 6 L'), findsOneWidget);
      expect(find.text('5 kg / 4 kg'), findsOneWidget);
      expect(find.text('Tanpa batas'), findsNothing);
    });

    testWidgets('StockCard says so when no threshold is set', (tester) async {
      await pump(tester, const StockCard(items: []));
      expect(find.byKey(const ValueKey('stock-empty')), findsOneWidget);
      expect(find.text('Belum ada bahan di bawah batas restok'), findsOneWidget);
    });

    testWidgets('MenuCard lists units and the omzet share', (tester) async {
      await pump(
        tester,
        MenuCard(menus: topMenus([
          {'productName': 'Es Kopi Susu', 'units': 320, 'grossAmount': 300000},
          {'productName': 'Americano', 'units': 210, 'grossAmount': 200000},
        ])),
      );

      expect(find.byKey(const ValueKey('dashboard-menu-card')), findsOneWidget);
      expect(find.text('Menu terlaris · 28 hari'), findsOneWidget);
      expect(find.text('Es Kopi Susu'), findsOneWidget);
      expect(find.text('320 · 60%'), findsOneWidget);
      expect(find.text('210 · 40%'), findsOneWidget);
    });

    testWidgets('MenuCard says so without sales', (tester) async {
      await pump(tester, const MenuCard(menus: []));
      expect(find.byKey(const ValueKey('menu-empty')), findsOneWidget);
    });

    testWidgets('PaymentCard shows a strip and both shares', (tester) async {
      await pump(
        tester,
        PaymentCard(shares: paymentShares([
          {'method': 'CASH', 'grossAmount': 420000},
          {'method': 'QRIS', 'grossAmount': 324000},
        ])),
      );

      expect(
          find.byKey(const ValueKey('dashboard-payment-card')), findsOneWidget);
      expect(find.text('Tunai'), findsOneWidget);
      expect(find.text('QRIS'), findsOneWidget);
      expect(find.text('Rp 420rb · 56,5%'), findsOneWidget);
      expect(find.text('Rp 324rb · 43,5%'), findsOneWidget);
    });

    testWidgets('PaymentCard says so without payments', (tester) async {
      await pump(tester, const PaymentCard(shares: []));
      expect(find.byKey(const ValueKey('payment-empty')), findsOneWidget);
    });

    testWidgets('AnomalyCard prints one line per event', (tester) async {
      await pump(
        tester,
        AnomalyCard(items: [
          SalesAnomaly(
            day: '2026-12-06',
            isSpike: true,
            amount: 2140000,
            expected: 1700000,
          ),
          SalesAnomaly(
            day: '2026-12-04',
            isSpike: false,
            amount: 400000,
            expected: 1200000,
          ),
        ]),
      );

      expect(
          find.byKey(const ValueKey('dashboard-anomaly-card')), findsOneWidget);
      expect(find.text('Anomali · 14 hari'), findsOneWidget);
      expect(find.text('6 Des · Lonjakan · Rp 2,1jt (biasa Rp 1,7jt)'),
          findsOneWidget);
      expect(find.text('4 Des · Penurunan · Rp 400rb (biasa Rp 1,2jt)'),
          findsOneWidget);
    });

    testWidgets('AnomalyCard says so when nothing stands out', (tester) async {
      await pump(tester, const AnomalyCard(items: []));
      expect(find.byKey(const ValueKey('anomaly-empty')), findsOneWidget);
    });
  });
}
