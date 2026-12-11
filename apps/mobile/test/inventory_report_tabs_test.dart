import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/inventory_report_tabs.dart';
import 'package:hallo_kafein_pos/features/pos/pos_api_client.dart';
import 'package:hallo_kafein_pos/features/pos/pos_controller.dart';
import 'package:hallo_kafein_pos/features/pos/pos_order_repository.dart';
import 'package:hallo_kafein_pos/main.dart' show posOrderRepositoryProvider;
import 'package:hallo_kafein_pos/features/pos/pos_session.dart';
import 'package:hallo_kafein_pos/features/pos/queue_history_screen.dart';

void main() {
  testWidgets('inventory report converts base quantities into flexible packs',
      (tester) async {
    final api = _InventoryReportApi();
    final container = _container(api);
    addTearDown(container.dispose);
    addTearDown(api.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: InventoryStockReportTab()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('10 box'), findsOneWidget,
        reason: '9800 ml / 980 ml per box is ten whole boxes');
    expect(find.textContaining('Stok minimum 10.000 ml'), findsOneWidget);
    expect(find.text('SEGERA RESTOCK'), findsOneWidget);
    expect(find.text('STOK TERSEDIA'), findsOneWidget);
    expect(find.text('9.800 ml total · 1 box = 980 ml'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stock history matches the compact filtered empty state',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(273, 300);
    final api = _InventoryReportApi(emptyMovements: true);
    final container = _container(api);
    addTearDown(container.dispose);
    addTearDown(api.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: InventoryStockReportTab()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Pemakaian & riwayat stok'), findsOneWidget);
    expect(find.text('Semua bahan'), findsOneWidget);
    expect(find.text('Pilih tanggal'), findsOneWidget);
    expect(find.text('Belum ada pergerakan stok pada filter ini.'),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey('report-stock-item-filter')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('stock history connects recipe usage to its menu and UTC time',
      (tester) async {
    final api = _InventoryReportApi(linkedSaleMovement: true);
    final container = _container(api);
    addTearDown(container.dispose);
    addTearDown(api.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: InventoryStockReportTab()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Menu/resep: Latte'), findsOneWidget);
    expect(find.text('Bahan keluar: Susu full cream · 36 ml'), findsOneWidget);
    expect(find.text('Terpakai per menu: 18 ml × 2 menu'), findsOneWidget);
    expect(
        find.text('Komposisi resep: Susu full cream · 18 ml'), findsOneWidget);
    expect(find.textContaining('2026-10-01T10:00:00.000Z UTC'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stock history labels package waste clearly', (tester) async {
    final api = _InventoryReportApi(wasteMovement: true);
    final container = _container(api);
    addTearDown(container.dispose);
    addTearDown(api.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: InventoryStockReportTab()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Stok dibuang / kedaluwarsa'), findsOneWidget);
    expect(
        find.text('Bahan keluar: Susu full cream · 9.800 ml'), findsOneWidget);
    expect(find.text('-9.800 ml'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('forecast renders chart totals, stock insight, and menu sales',
      (tester) async {
    final api = _InventoryReportApi();
    final container = _container(api);
    addTearDown(container.dispose);
    addTearDown(api.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: BusinessIntelligenceScreen(isOwner: true)),
      ),
    ));
    await tester.pumpAndSettle();

    // Tab Ringkasan memuat prediksi untuk kartu dasbor. Hitungan di bawah
    // hanya mengukur pemuatan dari tab Prediksi.
    final salesForecastCallsBefore = api.salesForecastCalls;

    await tester.ensureVisible(find.text('Prediksi'));
    await tester.tap(find.text('Prediksi'));
    await tester.pumpAndSettle();

    expect(api.salesForecastCalls, salesForecastCallsBefore,
        reason: 'membuka tab Prediksi tidak memuat model');

    await tester.tap(find.text('Muat prediksi penjualan'));
    await tester.pumpAndSettle();

    expect(api.salesForecastCalls - salesForecastCallsBefore, 1,
        reason: 'prediksi menu hanya dimuat saat diminta');
    expect(find.byKey(const ValueKey('forecast-chart')), findsNothing,
        reason: 'detail baru dimuat setelah bahan dibuka');
    expect(find.text('Belum ada pemakaian tercatat'), findsOneWidget);
    await tester
        .ensureVisible(find.byKey(const ValueKey('forecast-item-milk-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('forecast-item-milk-1')));
    await tester.pumpAndSettle();

    expect(find.text('Total prediksi 14 hari: 56 g · rata-rata 4 g/hari'),
        findsOneWidget);
    expect(find.text('Stok tersedia'), findsOneWidget);
    expect(find.textContaining('habis sekitar 2027-07-03'), findsOneWidget);
    expect(find.text('Saran beli 30 hari'), findsOneWidget);
    expect(find.text('Pola mingguan'), findsOneWidget);
    expect(find.text('Lonjakan · 9 g (biasa 3)'), findsOneWidget);
    expect(find.text('Latte'), findsOneWidget);
    expect(find.text('70 unit'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('report navigation groups stock history, sales, and BI',
      (tester) async {
    final api = _InventoryReportApi();
    final container = _container(api);
    addTearDown(container.dispose);
    addTearDown(api.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: BusinessIntelligenceScreen(isOwner: true)),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Laporan'), findsOneWidget);
    expect(find.text('Bahan Baku'), findsOneWidget);
    expect(find.text('Penjualan'), findsOneWidget);
    expect(find.text('Prediksi'), findsOneWidget);
    expect(find.text('Transaksi'), findsNothing,
        reason: 'transactions are embedded within the sales report, not a tab');
    expect(find.text('Analisis BI'), findsNothing);
    expect(find.text('Business Intelligence'), findsNothing);

    // Tab awal untuk owner adalah Ringkasan, jadi Bahan Baku dibuka dulu.
    await tester.tap(find.text('Bahan Baku'));
    await tester.pumpAndSettle();

    expect(find.text('Stok bahan baku'), findsOneWidget);

    expect(find.text('Stok masuk'), findsOneWidget);
    expect(
        find.text('Bahan keluar: Susu full cream · 9.800 ml'), findsOneWidget);

    await tester.ensureVisible(find.text('Prediksi'));
    await tester.tap(find.text('Prediksi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Muat prediksi penjualan'));
    await tester.pumpAndSettle();
    expect(find.text('Prediksi pemakaian'), findsOneWidget);
    expect(find.byKey(const ValueKey('forecast-prediction')), findsNothing);
    await tester
        .ensureVisible(find.byKey(const ValueKey('forecast-item-milk-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('forecast-item-milk-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('forecast-prediction')), findsOneWidget);
    expect(find.byKey(const ValueKey('forecast-evaluation')), findsOneWidget);
    expect(find.byKey(const ValueKey('forecast-chart')), findsOneWidget);
    expect(find.byKey(const ValueKey('forecast-insights')), findsOneWidget);
    expect(find.byKey(const ValueKey('forecast-sales')), findsOneWidget);
    expect(find.byKey(const ValueKey('forecast-sales-chart-LATTE')),
        findsOneWidget);
    expect(
        find.text('Aktual 28 hari · 2026-09-28 – 2026-10-25 · '
            'puncak 3 unit/hari'),
        findsOneWidget);
    expect(find.text('Prediksi 2026-10-26 – 2026-11-08 · puncak 6 unit/hari'),
        findsOneWidget);
    expect(find.text('Aktual (unit)'), findsOneWidget);
    expect(find.text('Grafik pemakaian'), findsOneWidget);
    expect(find.text('Prediksi penjualan menu · 14 hari'), findsOneWidget);
    expect(find.textContaining('habis sekitar 2027-07-03'), findsOneWidget);
    expect(find.text('Pemakaian yang diperkirakan · 14 hari'), findsOneWidget);
    expect(find.text('Evaluasi historis · 3 × 14 hari'), findsOneWidget);

    // Detail yang terbuka membuat halaman panjang; kembali ke atas dulu agar
    // tab bar kembali terjangkau.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 1200));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Penjualan'));
    await tester.tap(find.text('Penjualan'));
    await tester.pumpAndSettle();
    expect(find.text('Ringkasan keuangan'), findsOneWidget);
    expect(find.text('Margin produk'), findsOneWidget);
    expect(find.byKey(const ValueKey('sales-metric-neto')), findsOneWidget);
    expect(find.byKey(const ValueKey('sales-inventory-milk')), findsNothing);
    expect(find.textContaining('prediksi'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('forecast isolates one failed item and retries it on demand',
      (tester) async {
    final api = _InventoryReportApi(failFirstForecast: true);
    final container = _container(api);
    addTearDown(container.dispose);
    addTearDown(api.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: BusinessIntelligenceScreen(isOwner: true)),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Prediksi'));
    await tester.tap(find.text('Prediksi'));
    await tester.pumpAndSettle();

    await tester
        .ensureVisible(find.byKey(const ValueKey('forecast-item-milk-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('forecast-item-milk-1')));
    await tester.pumpAndSettle();

    expect(find.text('Riwayat pemakaian belum cukup untuk bahan ini.'),
        findsOneWidget);
    expect(find.byKey(const ValueKey('forecast-chart')), findsNothing,
        reason: 'detail tidak boleh tampil setengah jadi saat gagal');
    expect(find.byKey(const ValueKey('forecast-item-beans-1')), findsOneWidget,
        reason: 'kegagalan satu bahan tidak menghapus bahan lain');
    expect(api.forecastCalls, 1);

    await tester.ensureVisible(find.text('Coba lagi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Coba lagi'));
    await tester.pumpAndSettle();

    expect(find.text('Riwayat pemakaian belum cukup untuk bahan ini.'),
        findsNothing);
    expect(find.byKey(const ValueKey('forecast-chart')), findsOneWidget);
    expect(find.byKey(const ValueKey('forecast-evaluation')), findsOneWidget);
    expect(find.textContaining('R² 0,5'), findsOneWidget);
    expect(find.textContaining('selisih puncak 1,50'), findsOneWidget);
    expect(find.textContaining('meleset 12,00%'), findsOneWidget);
    expect(api.forecastCalls, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('forecast keeps the list when usage numbers are unavailable',
      (tester) async {
    final api = _InventoryReportApi(usageUnavailable: true);
    final container = _container(api);
    addTearDown(container.dispose);
    addTearDown(api.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: BusinessIntelligenceScreen(isOwner: true)),
      ),
    ));
    await tester.pumpAndSettle();

    // Tab Ringkasan memuat prediksi kartu dasbor sekali saat layar dibuka.
    // Selisih dihitung dari titik ini agar hanya tab Prediksi yang diukur.
    final salesForecastCallsBefore = api.salesForecastCalls;

    await tester.ensureVisible(find.text('Prediksi'));
    await tester.tap(find.text('Prediksi'));
    await tester.pumpAndSettle();

    expect(find.text('Angka pemakaian belum tersedia.'), findsOneWidget);
    expect(api.salesForecastCalls, salesForecastCallsBefore,
        reason: 'membuka tab tidak boleh memicu pelatihan model');
    expect(find.text('Data pemakaian tidak tersedia'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('forecast-item-milk-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('forecast-item-beans-1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('restock card lists what to buy for an unlocked owner',
      (tester) async {
    final api = _InventoryReportApi(restockSuggestions: true);
    final container = _container(api);
    addTearDown(container.dispose);
    addTearDown(api.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: InventoryStockReportTab()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('restock-section')), findsOneWidget);
    expect(find.byKey(const ValueKey('restock-row-milk')), findsOneWidget);
    expect(find.text('MENDESAK'), findsOneWidget);
    expect(find.text('1 bahan'), findsOneWidget);
    expect(find.byKey(const ValueKey('restock-total-cost')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('restock card stays hidden for a cashier session',
      (tester) async {
    final api = _InventoryReportApi(restockSuggestions: true);
    final container = _container(api, barista: true);
    addTearDown(container.dispose);
    addTearDown(api.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: InventoryStockReportTab()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('restock-section')), findsNothing);
    expect(find.text('Saran belanja bahan'), findsNothing);
    expect(api.restockCalls, 0,
        reason: 'sesi kasir tidak boleh memanggil endpoint analytics');
    expect(tester.takeException(), isNull);
  });
}

ProviderContainer _container(_InventoryReportApi api, {bool barista = false}) =>
    ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(api),
        posSessionProvider.overrideWith(
            barista ? _BaristaSessionNotifier.new : _OwnerSessionNotifier.new),
        posControllerProvider.overrideWith(_EmptyOrdersController.new),
        posOrderRepositoryProvider.overrideWith((ref) {
          final repository = MemoryPosOrderRepository();
          ref.onDispose(repository.close);
          return repository;
        }),
      ],
    );

class _EmptyOrdersController extends PosController {
  @override
  Future<PosState> build() async => const PosState();
}

class _OwnerSessionNotifier extends PosSessionNotifier {
  @override
  PosSession? build() => PosSession(
        accessToken: 'owner-token',
        email: 'owner@example.test',
        name: 'Owner',
        role: 'OWNER',
        accountRole: 'OWNER',
        ownerModeExpiresAt: DateTime.now().add(const Duration(minutes: 15)),
        outletId: 'outlet-1',
        outletName: 'Outlet',
        expiresAt: DateTime.now().add(const Duration(days: 1)),
      );
}

class _BaristaSessionNotifier extends PosSessionNotifier {
  @override
  PosSession? build() => PosSession(
        accessToken: 'cashier-token',
        email: 'cashier@example.test',
        name: 'Kasir',
        role: 'BARISTA',
        accountRole: 'BARISTA',
        ownerModeExpiresAt: null,
        outletId: 'outlet-1',
        outletName: 'Outlet',
        expiresAt: DateTime.now().add(const Duration(days: 1)),
      );
}

class _InventoryReportApi extends PosApiClient {
  _InventoryReportApi({
    this.emptyMovements = false,
    this.wasteMovement = false,
    this.linkedSaleMovement = false,
    this.failFirstForecast = false,
    this.usageUnavailable = false,
    this.restockSuggestions = false,
  }) : super(baseUrl: 'https://pos.example.test', dio: _dio());

  final bool emptyMovements;
  final bool wasteMovement;
  final bool linkedSaleMovement;
  final bool failFirstForecast;
  final bool usageUnavailable;
  final bool restockSuggestions;
  int restockCalls = 0;
  int forecastCalls = 0;
  int salesForecastCalls = 0;

  static final _adapter = _ReportAdapter();
  static Dio _dio() => Dio(BaseOptions(baseUrl: 'https://pos.example.test'))
    ..httpClientAdapter = _adapter;

  @override
  @override
  Future<Map<String, dynamic>> fetchItemUsage() async => {
        'generatedAt': '2026-10-25T08:00:00.000Z',
        'demandWindowDays': 28,
        'usageAvailable': !usageUnavailable,
        'items': [
          {
            'inventoryItemId': 'milk-1',
            'code': 'milk',
            'name': 'Susu full cream',
            'baseUnit': 'MILLILITER',
            'availableQuantity': 9800,
            'averageDailyUsage': 350,
            'coverDays': 28,
          },
          {
            'inventoryItemId': 'beans-1',
            'code': 'beans',
            'name': 'Biji kopi',
            'baseUnit': 'GRAM',
            'availableQuantity': 1000,
            'averageDailyUsage': 0,
            'coverDays': null,
          },
        ],
      };

  @override
  Future<Map<String, dynamic>> fetchRestockSuggestions() async {
    restockCalls += 1;
    return {
      'generatedAt': '2026-10-25T08:00:00.000Z',
      'demandWindowDays': 28,
      'leadTimeDays': 7,
      'targetCoverDays': 30,
      'advisory': 'Saran berbasis aturan.',
      'suggestions': restockSuggestions
          ? [
              {
                'inventoryItemId': 'milk-1',
                'code': 'milk',
                'name': 'Susu full cream',
                'baseUnit': 'MILLILITER',
                'status': 'URGENT',
                'availableQuantity': 9800,
                'reorderLevel': 10000,
                'averageDailyUsage': 350,
                'coverDays': 28,
                'suggestedQuantity': 700,
                'estimatedCost': 17500,
                'reasons': const <String>[],
              },
            ]
          : const <Map<String, dynamic>>[],
    };
  }

  @override
  Future<Map<String, dynamic>> fetchForecast(String inventoryItemId) async {
    forecastCalls += 1;
    if (failFirstForecast && forecastCalls == 1) {
      final options = RequestOptions(path: '/api/v1/analytics/forecast');
      throw DioException(
        requestOptions: options,
        response: Response<Map<String, dynamic>>(
          requestOptions: options,
          statusCode: 400,
          data: const {
            'message': 'Riwayat pemakaian belum cukup untuk bahan ini.',
          },
        ),
      );
    }
    return {
        'inventoryItemId': inventoryItemId,
        'range': {'from': '2026-06-28', 'to': '2026-10-25'},
        'historyDays': 120,
        'evaluation': {
          'randomForest': {
            'mae': 1.2,
            'rmse': 1.5,
            'mape': 12.0, 'r2': 0.5,
            'forecastedDays': 42,
          },
          'movingAverage7': {
            'mae': 1.5,
            'rmse': 1.8,
            'mape': 14.0, 'r2': 0.4,
            'forecastedDays': 42,
          },
          'movingAverage28': {
            'mae': 2.0,
            'rmse': 2.2,
            'mape': 18.0, 'r2': 0.3,
            'forecastedDays': 42,
          },
          'horizonDays': 14,
          'folds': 3,
        },
        'forecast': {
          'horizonDays': 14,
          'days': [
            for (var index = 1; index <= 14; index++)
              DateTime.utc(2026, 10, 25 + index)
                  .toIso8601String()
                  .substring(0, 10),
          ],
          'randomForest': List<double>.filled(14, 4),
          'movingAverage7': List<double>.filled(14, 3.5),
          'movingAverage28': List<double>.filled(14, 3),
        },
        'history': {
          'days': [
            for (var index = 119; index >= 0; index--)
              DateTime.utc(2026, 10, 25 - index)
                  .toIso8601String()
                  .substring(0, 10),
          ],
          'quantities': List<double>.filled(120, 3),
          'unit': 'GRAM',
        },
        'insights': {
          'weekdayPattern': [
            for (final day in const [
              'Senin',
              'Selasa',
              'Rabu',
              'Kamis',
              'Jumat',
              'Sabtu',
              'Minggu',
            ])
              {'weekday': day, 'average': 3, 'days': 4},
          ],
          'peakWeekday': 'Sabtu',
          'quietWeekday': 'Senin',
          'anomalies': [
            {
              'day': '2026-10-10',
              'actual': 9,
              'expected': 3,
              'direction': 'SPIKE',
            },
          ],
          'stock': {
            'baseUnit': 'GRAM',
            'availableQuantity': 1000,
            'reorderLevel': 250,
            'averageDailyForecast': 4,
            'coverDays': 250,
            'stockoutDay': '2027-07-03',
            'suggestedPurchaseQuantity': 20,
            'estimatedCost': 20000,
            'targetCoverDays': 30,
          },
          'advisory':
              'Estimasi dari forecast pemakaian bahan. Bukan purchase order.',
        },
      };
  }

  @override
  Future<Map<String, dynamic>> fetchSalesForecast({int limit = 3}) async {
    salesForecastCalls += 1;
    return {
        'range': {'from': '2026-06-28', 'to': '2026-10-25'},
        'historyDays': 120,
        'limit': limit,
        'menus': [
          {
            'menuCode': 'LATTE',
            'productName': 'Latte',
            'activeDays': 120,
            'unitsLast28Days': 140,
            'averageDailyUnits': 5,
            'forecastTotalUnits': 70,
            'historyDays': 120,
            'history': {
              'days': [
                for (var index = 119; index >= 0; index--)
                  DateTime.utc(2026, 10, 25 - index)
                      .toIso8601String()
                      .substring(0, 10),
              ],
              'units': List<double>.filled(120, 3),
            },
            'evaluation': {
              'randomForest': {'mae': 1.1},
            },
            'forecast': {
              'days': [
                for (var index = 1; index <= 14; index++)
                  DateTime.utc(2026, 10, 25 + index)
                      .toIso8601String()
                      .substring(0, 10),
              ],
              'units': [
                4, 5, 5, 6, 4, 5, 6, 6, 5, 5, 4, 5, 5, 5, //
              ],
              'movingAverage7': List<double>.filled(14, 3.5),
              'movingAverage28': List<double>.filled(14, 3),
            },
          },
        ],
        'skipped': const [],
      };
  }

  @override
  Future<Map<String, dynamic>> fetchSalesReport({
    String? from,
    String? to,
    bool allHistory = false,
    bool ownerAnalysis = false,
  }) async =>
      {
        'period': {
          'from': '2026-10-01T00:00:00.000Z',
          'toExclusive': '2026-10-02T00:00:00.000Z',
          'timezone': 'Asia/Jakarta',
          'localFrom': '2026-10-01',
          'localTo': '2026-10-01',
        },
        'summary': {
          'transactions': 0,
          'payments': {
            'total': 0,
            'cash': {'count': 0, 'amount': 0},
            'qris': {
              'count': 0,
              'amount': 0,
              'label': 'QRIS dicatat manual — belum terverifikasi',
            },
          },
        },
        'dataQuality': {'timezoneWarning': null},
        'operational': {
          'daily': const [],
          'products': const [],
          'categories': const [],
          'hours': const [],
          'weekdays': const [],
        },
        if (ownerAnalysis)
          'owner': {
            'revenue': {'gross': 0, 'refunds': 0, 'net': 0, 'voided': 0},
            'averageOrderValue': null,
            'growth': {'percent': null, 'note': 'Baseline tidak tersedia.'},
            'categories': const [],
            'products': const [],
            'hours': const [],
            'weekdays': const [],
            'payments': {
              'cash': {'count': 0, 'amount': 0},
              'qris': {'count': 0, 'amount': 0},
              'qrisNote': 'QRIS dicatat manual — belum terverifikasi.',
            },
            'profitabilityCoverage': {
              'ratio': 0,
              'hppLines': 0,
              'lines': 0,
            },
            'inventoryVsSales': const [],
          },
      };

  @override
  Future<List<Map<String, dynamic>>> fetchInventoryItems() async => [
        {
          'id': 'milk-1',
          'name': 'Susu full cream',
          'category': 'Susu',
          'baseUnit': 'MILLILITER',
          'packageLabel': 'box',
          'packageQuantity': '980.000',
          'onHand': '9800.000',
          'reorderLevel': '10000.000',
          'isActive': true,
        },
        {
          'id': 'beans-1',
          'name': 'Biji kopi',
          'baseUnit': 'GRAM',
          'packageLabel': 'pack',
          'packageQuantity': 500,
          'onHand': 1000,
          'reorderLevel': 250,
          'isActive': true,
        },
      ];

  @override
  Future<List<Map<String, dynamic>>> fetchInventoryMovements({
    String? inventoryItemId,
    DateTime? from,
    DateTime? to,
  }) async =>
      emptyMovements
          ? []
          : [
              {
                'id': 'movement-1',
                'kind': linkedSaleMovement
                    ? 'SALE_CONSUMPTION'
                    : wasteMovement
                        ? 'WASTE'
                        : 'RECEIPT',
                'quantityDelta': linkedSaleMovement
                    ? '-36.000'
                    : wasteMovement
                        ? '-9800.000'
                        : '9800.000',
                'reason': 'Pembelian',
                'createdAt': '2026-10-01T10:00:00.000Z',
                'inventoryItemId': 'milk-1',
                if (wasteMovement || linkedSaleMovement)
                  'orderLine': {
                    'name': 'Latte',
                    'quantity': 2,
                    'recipeSnapshot': [
                      {
                        'name': 'Susu full cream',
                        'code': 'milk',
                        'inventoryItemId': 'milk-1',
                        'quantity': '18',
                        'baseUnit': 'MILLILITER',
                      },
                    ],
                  },
                'inventoryItem': {
                  'id': 'milk-1',
                  'code': 'milk',
                  'name': 'Susu full cream',
                  'baseUnit': 'MILLILITER',
                },
              },
            ];

  @override
  Future<Map<String, dynamic>> updateInventoryItem(
    String id,
    Map<String, Object?> changes,
  ) async =>
      {
        'id': id,
        ...changes,
      };
}

class _ReportAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromString(
        jsonEncode([]),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType]
        },
      );

  @override
  void close({bool force = false}) {}
}
