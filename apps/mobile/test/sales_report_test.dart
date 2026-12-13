import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/pos_api_client.dart';
import 'package:hallo_kafein_pos/features/pos/pos_controller.dart';
import 'package:hallo_kafein_pos/features/pos/pos_order_repository.dart';
import 'package:hallo_kafein_pos/features/pos/pos_session.dart';
import 'package:hallo_kafein_pos/features/pos/queue_history_screen.dart';
import 'package:hallo_kafein_pos/features/pos/report_chart_style.dart';
import 'package:hallo_kafein_pos/main.dart' show posOrderRepositoryProvider;

void main() {
  testWidgets(
      'Barista sees server totals and operational details, not BI money',
      (tester) async {
    final api = _SalesReportApi(owner: false);
    final container = _container(api, owner: false);
    addTearDown(container.dispose);
    addTearDown(api.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: BusinessIntelligenceScreen(isOwner: false)),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Penjualan'));
    await tester.tap(find.text('Penjualan'));
    await tester.pumpAndSettle();

    expect(find.text('2 transaksi tercatat'), findsOneWidget);
    expect(
        find.text('QRIS dicatat manual — belum terverifikasi'), findsOneWidget);
    expect(find.byKey(const ValueKey('sales-menu-card-0')), findsOneWidget);
    expect(find.text('3 unit'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('sales-ledger-report')), findsOneWidget);
    expect(find.byKey(const ValueKey('sales-ledger-summary')), findsOneWidget);
    expect(find.text('Catatan penjualan'), findsOneWidget);
    expect(find.text('TOTAL PEMBAYARAN'), findsOneWidget);
    expect(find.byKey(const ValueKey('barista-total')), findsOneWidget);
    expect(find.text('Rp990.000'), findsOneWidget,
        reason: 'The Barista may see the approved combined payment total.');
    expect(find.text('Ringkasan keuangan'), findsNothing);
    expect(find.byKey(const ValueKey('bi-export-transactions')), findsNothing);
    expect(find.byKey(const ValueKey('bi-export-report')), findsNothing);
    expect(find.byKey(const ValueKey('sales-trend-chart')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('sales-trend-selected-day')), findsOneWidget);
    expect(find.textContaining('1 Okt · 2 transaksi · 3 unit'),
        findsOneWidget);

    final trendRect = tester.getRect(
        find.byKey(const ValueKey('sales-trend-interaction')));
    await tester.dragFrom(Offset(trendRect.center.dx, trendRect.top + 40),
        const Offset(0, -80));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 Okt · 2 transaksi · 3 unit'), findsOneWidget,
        reason: 'Scrolling over the trend chart keeps the selected day.');
    expect(api.lastQuery?['allHistory'], isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Owner sees BI analysis inline in Penjualan and selects period',
      (tester) async {
    final api = _SalesReportApi(owner: true);
    final container = _container(api, owner: true);
    addTearDown(container.dispose);
    addTearDown(api.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: BusinessIntelligenceScreen(isOwner: true)),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Analisis BI'), findsNothing);
    expect(find.text('Data outlet'), findsOneWidget);
    await tester.ensureVisible(find.text('Penjualan'));
    await tester.tap(find.text('Penjualan'));
    await tester.pumpAndSettle();

    expect(api.lastQuery?['ownerAnalysis'], isTrue);
    expect(find.text('Catatan penjualan'), findsOneWidget);
    expect(find.byKey(const ValueKey('sales-ledger-trend-section')),
        findsOneWidget);
    expect(find.text('Ringkasan keuangan'), findsOneWidget);
    expect(find.text('Margin produk'), findsOneWidget);
    expect(find.byKey(const ValueKey('owner-sales-analysis')), findsOneWidget);
    expect(find.byKey(const ValueKey('sales-metric-neto')), findsOneWidget);
    expect(find.text('Penjualan bersih'), findsWidgets);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('sales-metric-neto')),
        matching: find.byType(FittedBox),
      ),
      findsOneWidget,
      reason: 'Metric values scale down instead of being cut off.',
    );
    expect(find.byKey(const ValueKey('sales-category-Coffee')), findsOneWidget);
    expect(find.text('Total Rp990.000 omzet'), findsOneWidget);
    expect(find.text('Tunai'), findsWidgets);
    expect(find.text('Total Rp990.000 dari 2 transaksi'), findsOneWidget);

    // Donat proporsi bisa dipilih lewat baris legenda.
    final focus = find.byKey(const ValueKey('sales-proportion-focus')).first;
    final before = tester.widget<Text>(focus).data;
    final qrisRow = find
        .ancestor(of: find.text('QRIS').first, matching: find.byType(InkWell))
        .first;
    final qrisPercent = tester
        .widgetList<Text>(
            find.descendant(of: qrisRow, matching: find.byType(Text)))
        .last
        .data;
    await tester.ensureVisible(qrisRow);
    await tester.pumpAndSettle();
    await tester.tap(qrisRow);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(focus).data, qrisPercent);
    expect(before, isNot(qrisPercent),
        reason: 'Ketukan baris legenda memindahkan sorotan donat.');

    // Ketuk irisan donat sisi kanan: Tunai ikut arah jarum jam dari puncak.
    final tunaiRow = find
        .ancestor(of: find.text('Tunai').last, matching: find.byType(InkWell))
        .first;
    final tunaiPercent = tester
        .widgetList<Text>(
            find.descendant(of: tunaiRow, matching: find.byType(Text)))
        .last
        .data;
    final donut = tester.getRect(find.byType(PieChart).first);
    await tester.tapAt(Offset(donut.center.dx + 45, donut.center.dy));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(focus).data, tunaiPercent,
        reason: 'Ketukan irisan memilih bagian itu.');

    // Gulir tegak tepat di atas donat tidak mengubah pilihan.
    await tester.dragFrom(Offset(donut.center.dx, donut.center.dy - 40),
        const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(focus).data, tunaiPercent,
        reason: 'Gulir di atas donat tidak memindahkan sorotan.');
    expect(find.byKey(const ValueKey('sales-margin-Latte')), findsOneWidget);
    expect(find.byKey(const ValueKey('sales-inventory-milk')), findsNothing);
    final inventoryToggle =
        find.byKey(const ValueKey('sales-inventory-toggle'));
    await tester.ensureVisible(inventoryToggle);
    await tester.pumpAndSettle();
    await tester.tap(inventoryToggle);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sales-inventory-milk')), findsOneWidget);
    expect(find.textContaining('bukan audit stok fisik'), findsOneWidget);
    expect(find.byKey(const ValueKey('bi-export-analysis')), findsNothing);
    expect(find.byKey(const ValueKey('bi-export-menu')), findsOneWidget);

    final periodToday = find.byKey(const ValueKey('bi-period-today'));
    await tester.drag(
        find.byKey(const PageStorageKey<String>('business-intelligence')),
        const Offset(0, 4000));
    await tester.pumpAndSettle();
    expect(periodToday, findsOneWidget);
    await tester.tap(periodToday);
    await tester.pumpAndSettle();
    expect(api.lastQuery, {
      'from': _today(),
      'to': _today(),
      'ownerAnalysis': true,
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('Owner hour and weekday charts show and select net values',
      (tester) async {
    final api = _TimeBucketReportApi();
    final container = _container(api, owner: true);
    addTearDown(container.dispose);
    addTearDown(api.close);

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 2400);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: BusinessIntelligenceScreen(isOwner: true)),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Penjualan'));
    await tester.tap(find.text('Penjualan'));
    await tester.pumpAndSettle();
    // Ponsel: grafik jam dan hari ada di kategori Analisis.
    await tester.tap(find.text('Analisis'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Jam ramai'));
    await tester.pumpAndSettle();

    final hourChart = find.byKey(const ValueKey('sales-hour-chart'));
    final weekdayChart = find.byKey(const ValueKey('sales-weekday-chart'));
    expect(hourChart, findsOneWidget);
    expect(weekdayChart, findsOneWidget);
    expect(find.text('10:00 · Rp990.000'), findsOneWidget,
        reason: 'The hour chart opens on the busiest hour.');
    expect(find.text('Kam · Rp990.000'), findsOneWidget,
        reason: 'The weekday chart maps Thu to Kam and shows its net.');

    final hourPlot = find.byKey(const ValueKey('sales-hour-chart-plot'));
    final hourRect = tester.getRect(hourPlot);
    final plotLeft = hourRect.left + ReportChart.barAxisWidth;
    final plotWidth = hourRect.width - ReportChart.barAxisWidth;
    await tester.tapAt(Offset(plotLeft + plotWidth / 2, hourRect.center.dy));
    await tester.pumpAndSettle();
    expect(find.textContaining('12:00 · '), findsOneWidget,
        reason: 'Tapping the middle of the hour chart moves the selection.');

    await tester.dragFrom(
        Offset(plotLeft + plotWidth / 2, hourRect.center.dy),
        const Offset(0, -80));
    await tester.pumpAndSettle();
    expect(find.textContaining('12:00 · '), findsOneWidget,
        reason: 'Scrolling the report over the chart keeps the selection.');

    await tester.dragFrom(
        Offset(plotLeft + plotWidth / 2, hourRect.center.dy),
        const Offset(60, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('12:00 · '), findsNothing,
        reason: 'A horizontal drag moves the selection.');
    expect(tester.takeException(), isNull);

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('Owner sees daily analytics and stock consumption in Penjualan',
      (tester) async {
    final api = _SalesReportApi(owner: true);
    final container = _container(api, owner: true);
    addTearDown(container.dispose);
    addTearDown(api.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: BusinessIntelligenceScreen(isOwner: true)),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Penjualan'));
    await tester.tap(find.text('Penjualan'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bi-period-today')));
    await tester.pumpAndSettle();

    expect(api.analyticsCalls, greaterThan(0));
    expect(find.byKey(const ValueKey('analytics-section')), findsOneWidget);
    expect(find.text('Tren harian'), findsOneWidget);
    expect(find.byKey(const ValueKey('analytics-daily-chart')), findsOneWidget);
    expect(find.byKey(const ValueKey('analytics-daily-total')), findsOneWidget);
    expect(find.text('Total Rp110.000'), findsOneWidget);
    expect(find.textContaining('garis putus-putus menandai rata-rata'),
        findsOneWidget);
    expect(find.text('Konsumsi bahan · Rp4.500'), findsOneWidget);
    expect(find.text('Susu · 50 ml'), findsOneWidget);
    expect(find.text('Menu bulanan'), findsOneWidget);
    expect(find.textContaining('Kopi Susu'), findsOneWidget);
    expect(      find.textContaining('Kesegaran data · diperbarui sampai'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Owner sees a retry message when daily analytics fails',
      (tester) async {
    final api = _SalesReportApi(owner: true)..analyticsFailure = true;
    final container = _container(api, owner: true);
    addTearDown(container.dispose);
    addTearDown(api.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: BusinessIntelligenceScreen(isOwner: true)),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Penjualan'));
    await tester.tap(find.text('Penjualan'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bi-period-today')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('analytics-section')), findsNothing);
    expect(find.text('Data analisis harian belum dapat dimuat.'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sales ledger adapts to phone and tablet widths without overflow',
      (tester) async {
    final api = _SalesReportApi(owner: false);
    final container = _container(api, owner: false);
    addTearDown(container.dispose);
    addTearDown(api.close);

    for (final size in [const Size(360, 800), const Size(900, 900)]) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: BusinessIntelligenceScreen(isOwner: false)),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Penjualan'));
      await tester.tap(find.text('Penjualan'));
      await tester.pumpAndSettle();

      final report = find.byKey(const ValueKey('sales-ledger-report'));
      expect(report, findsOneWidget);
      expect(tester.getSize(report).width, size.width);
      expect(
          find.byKey(const ValueKey('sales-ledger-summary')), findsOneWidget);
      if (find.text('Tren').evaluate().isNotEmpty) {
        await tester.tap(find.text('Tren'));
        await tester.pumpAndSettle();
      }
      expect(find.byKey(const ValueKey('sales-trend-chart')), findsOneWidget);
      expect(find.byKey(const ValueKey('sales-menu-card-0')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

String _today() {
  final today = DateTime.now();
  return '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
}

ProviderContainer _container(_SalesReportApi api, {required bool owner}) =>
    ProviderContainer(overrides: [
      posApiClientProvider.overrideWithValue(api),
      posSessionProvider.overrideWith(() => _SessionNotifier(owner: owner)),
      posControllerProvider.overrideWith(_EmptyOrdersController.new),
      posOrderRepositoryProvider.overrideWith((ref) {
        final repository = MemoryPosOrderRepository();
        ref.onDispose(repository.close);
        return repository;
      }),
    ]);

class _SessionNotifier extends PosSessionNotifier {
  _SessionNotifier({required this.owner});
  final bool owner;

  @override
  PosSession? build() => PosSession(
        accessToken: 'report-token',
        email: 'test@example.test',
        name: owner ? 'Owner' : 'Barista',
        role: owner ? 'OWNER' : 'BARISTA',
        accountRole: owner ? 'OWNER' : 'BARISTA',
        ownerModeExpiresAt:
            owner ? DateTime.now().add(const Duration(minutes: 15)) : null,
        outletId: 'outlet-1',
        outletName: 'Outlet',
        expiresAt: DateTime.now().add(const Duration(days: 1)),
      );
}

class _EmptyOrdersController extends PosController {
  @override
  Future<PosState> build() async => const PosState();
}

class _TimeBucketReportApi extends _SalesReportApi {
  _TimeBucketReportApi() : super(owner: true);

  @override
  Future<Map<String, dynamic>> fetchSalesReport({
    String? from,
    String? to,
    bool allHistory = false,
    bool ownerAnalysis = false,
  }) async {
    final payload = _SalesReportApi._sampleResponse(owner: true);
    final owner = Map<String, dynamic>.from(payload['owner'] as Map);
    owner['hours'] = [
      {
        'hour': 10,
        'transactions': 2,
        'units': 3,
        'gross': 1000000,
        'net': 990000,
      },
      {
        'hour': 9,
        'transactions': 1,
        'units': 1,
        'gross': 250000,
        'net': 250000,
      },
    ];
    owner['weekdays'] = [
      {
        'weekday': 'Thu',
        'transactions': 2,
        'units': 3,
        'gross': 1000000,
        'net': 990000,
      },
      {
        'weekday': 'Wed',
        'transactions': 1,
        'units': 1,
        'gross': 400000,
        'net': 400000,
      },
    ];
    payload['owner'] = owner;
    return payload;
  }
}

class _SalesReportApi extends PosApiClient {
  _SalesReportApi({required this.owner})
      : super(baseUrl: 'https://pos.example.test', dio: _dio());

  final bool owner;
  Map<String, dynamic>? lastQuery;
  int analyticsCalls = 0;
  bool analyticsFailure = false;

  static Dio _dio() {
    final dio = Dio(BaseOptions(baseUrl: 'https://pos.example.test'));
    dio.httpClientAdapter = _SalesReportAdapter((request) async {
      return ResponseBody.fromString(jsonEncode({}), 200, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });
    });
    return dio;
  }

  @override
  Future<Map<String, dynamic>> fetchSalesReport({
    String? from,
    String? to,
    bool allHistory = false,
    bool ownerAnalysis = false,
  }) async {
    lastQuery = {
      if (from != null) 'from': from,
      if (to != null) 'to': to,
      if (allHistory) 'allHistory': true,
      'ownerAnalysis': ownerAnalysis,
    };
    return _sampleResponse(owner: ownerAnalysis || owner);
  }

  @override
  Future<Map<String, dynamic>> fetchAnalyticsReport({
    required String from,
    required String to,
  }) async {
    analyticsCalls += 1;
    if (analyticsFailure) throw StateError('analytics unavailable');
    return {
      'salesDaily': [
        {'day': '2026-10-01', 'transactions': 2, 'grossAmount': 110000},
      ],
      'stockConsumption': [
        {
          'itemName': 'Susu',
          'consumedQuantity': 50,
          'baseUnit': 'ml',
          'consumedValue': 4500,
        },
      ],
      'menuMonthly': [
        {
          'monthStart': '2026-10-01',
          'productName': 'Kopi Susu',
          'units': 3,
          'grossAmount': 75000,
        },
      ],
      'freshness': {'loadedThrough': '2026-10-01T03:00:00.000Z'},
    };
  }

  static Map<String, dynamic> _sampleResponse({bool owner = false}) => {
        'period': {
          'from': '2026-10-01T00:00:00.000Z',
          'toExclusive': '2026-10-02T00:00:00.000Z',
          'timezone': 'Asia/Jakarta',
          'localFrom': '2026-10-01',
          'localTo': '2026-10-01',
        },
        'dataQuality': {
          'timezoneWarning': null,
          'acceptedTransactions': 2,
          'voidedTransactions': 0,
          'pendingTransactions': 0,
          'categorySnapshotCoverage': 1,
        },
        'summary': {
          'transactions': 2,
          'payments': {
            'total': 990000,
            'cash': {'count': 1, 'amount': 300000},
            'qris': {
              'count': 1,
              'amount': 690000,
              'label': 'QRIS dicatat manual — belum terverifikasi',
            },
          },
        },
        'operational': {
          'trendInterval': 'day',
          'trend': [
            {
              'date': '2026-10-01',
              'label': '2026-10-01',
              'transactions': 2,
              'units': 3,
            },
          ],
          'daily': [
            {'date': '2026-10-01', 'transactions': 2, 'units': 3},
          ],
          'products': [
            {'name': 'Latte', 'productId': 'latte', 'units': 3},
          ],
          'categories': [
            {'category': 'Coffee', 'units': 3},
          ],
          'hours': [
            {'hour': 10, 'transactions': 2, 'units': 3},
          ],
          'weekdays': [
            {'weekday': 'Thu', 'transactions': 2, 'units': 3},
          ],
        },
        if (owner)
          'owner': {
            'revenue': {
              'gross': 1000000,
              'refunds': 10000,
              'net': 990000,
              'voided': 0
            },
            'averageOrderValue': 495000,
            'growth': {
              'previousNet': 900000,
              'percent': 10,
              'comparable': true,
              'note': null
            },
            'categories': [
              {
                'category': 'Coffee',
                'units': 3,
                'gross': 1000000,
                'net': 990000
              },
            ],
            'products': [
              {
                'name': 'Latte',
                'units': 3,
                'gross': 1000000,
                'net': 990000,
                'hpp': 300000,
                'grossProfit': 690000,
                'marginPercent': 69.7
              },
            ],
            'hours': [
              {
                'hour': 10,
                'transactions': 2,
                'units': 3,
                'gross': 1000000,
                'net': 990000
              },
            ],
            'weekdays': [
              {
                'weekday': 'Thu',
                'transactions': 2,
                'units': 3,
                'gross': 1000000,
                'net': 990000
              },
            ],
            'payments': {
              'cash': {'count': 1, 'amount': 300000},
              'qris': {'count': 1, 'amount': 690000},
              'qrisNote': 'QRIS dicatat manual — belum terverifikasi.',
            },
            'profitabilityCoverage': {
              'lines': 1,
              'hppLines': 1,
              'ratio': 1,
              'refundAllocationEventsMissing': 0
            },
            'inventoryVsSales': [
              {
                'inventoryItemId': 'milk',
                'name': 'Susu',
                'unit': 'ml',
                'theoreticalUsage': 50,
                'movementUsage': 48,
                'actualSaleConsumption': 48,
                'waste': 2,
                'adjustment': 0
              },
            ],
          },
      };
}

class _SalesReportAdapter implements HttpClientAdapter {
  _SalesReportAdapter(this.respond);
  final Future<ResponseBody> Function(RequestOptions request) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      respond(options);

  @override
  void close({bool force = false}) {}
}
