import 'package:dio/dio.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_forecast.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_prediction_card.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_screen.dart';
import 'package:hallo_kafein_pos/features/pos/pos_api_client.dart';

void main() {
  const today = '2026-12-11';

  Map<String, dynamic> payload({
    bool withMenu = true,
    bool withSkipped = false,
    bool withEvaluation = true,
    double units = 3,
  }) =>
      {
        'menus': [
          if (withMenu)
            {
              'productName': 'Es Kopi Susu',
              if (withEvaluation)
                'evaluation': {
                  'randomForest': {'r2': 0.62, 'mape': 18.4},
                },
              'forecast': {
                'days': [
                  for (var step = 0; step < 14; step++) _day(today, step)
                ],
                'units': [for (var step = 0; step < 14; step++) units],
                'movingAverage7': [for (var step = 0; step < 14; step++) 2.5],
                'movingAverage28': [for (var step = 0; step < 14; step++) 2.0],
              },
            },
        ],
        'skipped': [
          if (withSkipped) {'productName': 'Teh', 'activeDays': 4},
        ],
      };

  group('menuForecast', () {
    test('reads the first menu and its three series', () {
      final forecast = menuForecast(payload());

      expect(forecast, isNotNull);
      expect(forecast!.name, 'Es Kopi Susu');
      expect(forecast.days, hasLength(14));
      expect(forecast.model, hasLength(14));
      expect(forecast.average7, hasLength(14));
      expect(forecast.average28, hasLength(14));
      expect(forecast.totalUnits, 42);
      expect(forecast.r2, 0.62);
      expect(forecast.mape, 18.4);
      expect(forecast.hasData, isTrue);
    });

    test('leaves the accuracy empty when evaluation is missing', () {
      final forecast = menuForecast(payload(withEvaluation: false));

      expect(forecast!.r2, isNull);
      expect(forecast.mape, isNull);
    });

    test('drops the card data when the payload has no menu', () {
      expect(menuForecast(payload(withMenu: false)), isNull);
      expect(menuForecast(null), isNull);
      expect(menuForecast({'menus': []}), isNull);
      expect(
        menuForecast({
          'menus': [
            {'productName': 'Es Kopi Susu'},
          ],
        }),
        isNull,
      );
    });
  });

  group('accuracy labels', () {
    test('writes R2 with two decimals and a comma', () {
      expect(forecastR2Label(0.62), 'R² 0,62');
      expect(forecastR2Label(1), 'R² 1,00');
    });

    test('writes MAPE with one decimal and a percent sign', () {
      expect(forecastMapeLabel(18.4), 'MAPE 18,4%');
      expect(forecastMapeLabel(7), 'MAPE 7,0%');
    });

    test('writes an em dash for missing values', () {
      expect(forecastR2Label(null), 'R² —');
      expect(forecastMapeLabel(null), 'MAPE —');
    });

    test('keeps a negative R2 visible', () {
      expect(forecastR2Label(-0.31), 'R² -0,31');
      expect(forecastR2Label(-0.11), 'R² -0,11');
    });

    test('does not write a minus sign for a value that rounds to zero', () {
      expect(accuracyNumber(-0.001, 2), '0,00');
      expect(accuracyNumber(-0.0, 2), '0,00');
      expect(forecastR2Label(-0.004), 'R² 0,00');
    });

    test('adds the suffix only when a value exists', () {
      expect(accuracyNumber(18.4, 1, suffix: '%'), '18,4%');
      expect(accuracyNumber(null, 1, suffix: '%'), '—');
    });

    test('ignores a value that is not a number', () {
      expect(accuracyValue('0,5'), isNull);
      expect(accuracyValue(null), isNull);
      expect(accuracyValue(0.5), 0.5);
    });
  });

  group('forecastEmptyReason', () {
    test('names each empty state', () {
      expect(forecastEmptyReason(null), 'Prediksi tidak dapat dimuat');
      expect(
        forecastEmptyReason(payload(withMenu: false, withSkipped: true)),
        'Prediksi butuh 14 hari penjualan',
      );
      expect(
        forecastEmptyReason(payload(withMenu: false)),
        'Belum ada penjualan menu',
      );
      expect(forecastEmptyReason(payload()), isNull);
    });

    test('treats an all-zero model as no data', () {
      final zero = payload(units: 0);

      expect(menuForecast(zero), isNull);
      expect(
        forecastEmptyReason(zero),
        'Belum ada penjualan 28 hari terakhir',
      );
    });
  });

  group('PredictionCard', () {
    Future<void> pump(WidgetTester tester, Widget child) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body:
              SizedBox(width: 420, child: SingleChildScrollView(child: child)),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('draws three lines with the menu name and total',
        (tester) async {
      await pump(
        tester,
        PredictionCard(
          forecast: menuForecast(payload()),
          reason: forecastEmptyReason(payload()),
        ),
      );

      expect(find.byKey(const ValueKey('dashboard-prediction-card')),
          findsOneWidget);
      expect(find.text('Prediksi menu · 14 hari'), findsOneWidget);
      expect(find.text('Es Kopi Susu · 42 unit'), findsOneWidget);
      expect(find.text('Model'), findsOneWidget);
      expect(find.text('MA 7'), findsOneWidget);
      expect(find.text('MA 28'), findsOneWidget);
      expect(find.text('R² 0,62 · MAPE 18,4%'), findsOneWidget);

      final chart = tester.widget<LineChart>(find.byType(LineChart));
      expect(chart.data.lineBarsData, hasLength(3));
      for (final bar in chart.data.lineBarsData) {
        expect(bar.spots, hasLength(14));
      }
    });

    testWidgets('shows a dash when the evaluation is missing', (tester) async {
      final plain = payload(withEvaluation: false);
      await pump(
        tester,
        PredictionCard(
          forecast: menuForecast(plain),
          reason: forecastEmptyReason(plain),
        ),
      );

      expect(find.text('R² — · MAPE —'), findsOneWidget);
    });

    testWidgets('says when there is not enough history', (tester) async {
      final empty = payload(withMenu: false, withSkipped: true);
      await pump(
        tester,
        PredictionCard(
          forecast: menuForecast(empty),
          reason: forecastEmptyReason(empty),
        ),
      );

      expect(find.byKey(const ValueKey('prediction-empty')), findsOneWidget);
      expect(find.text('Prediksi butuh 14 hari penjualan'), findsOneWidget);
      expect(find.byType(LineChart), findsNothing);
    });

    testWidgets('says when the model predicts zero units', (tester) async {
      final zero = payload(units: 0);
      await pump(
        tester,
        PredictionCard(
          forecast: menuForecast(zero),
          reason: forecastEmptyReason(zero),
        ),
      );

      expect(find.byKey(const ValueKey('prediction-empty')), findsOneWidget);
      expect(find.text('Belum ada penjualan 28 hari terakhir'), findsOneWidget);
      expect(find.byType(LineChart), findsNothing);
    });

    testWidgets('says when the forecast failed', (tester) async {
      await pump(
        tester,
        const PredictionCard(forecast: null, reason: null),
      );

      expect(find.text('Belum ada penjualan menu'), findsOneWidget);
    });
  });

  group('DashboardScreen', () {
    Future<void> pumpScreen(WidgetTester tester, PosApiClient api) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [posApiClientProvider.overrideWithValue(api)],
        child: const MaterialApp(home: Scaffold(body: DashboardScreen())),
      ));
      await tester.pumpAndSettle();
      // Ponsel: kartu prediksi ada di kategori Operasional.
      await tester.tap(find.byKey(const ValueKey('section-chip-2')));
      await tester.pumpAndSettle();
    }

    testWidgets('shows the forecast card with the menu numbers',
        (tester) async {
      await pumpScreen(tester, _PredictionApi(forecast: payload()));

      await tester.ensureVisible(
          find.byKey(const ValueKey('dashboard-prediction-card')));
      await tester.pumpAndSettle();
      expect(find.text('Es Kopi Susu · 42 unit'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('dashboard-prediction-card')),
          matching: find.byType(LineChart),
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows the reason when the forecast request fails',
        (tester) async {
      await pumpScreen(tester, _PredictionApi(forecast: null, fail: true));

      await tester.ensureVisible(
          find.byKey(const ValueKey('dashboard-prediction-card')));
      await tester.pumpAndSettle();
      expect(find.text('Prediksi tidak dapat dimuat'), findsOneWidget);
    });
  });
}

String _day(String start, int step) {
  final date = DateTime.parse(start).add(Duration(days: step));
  return '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

class _PredictionApi extends PosApiClient {
  _PredictionApi({required this.forecast, this.fail = false})
      : super(
          baseUrl: 'https://pos.example.test',
          dio: Dio(BaseOptions(baseUrl: 'https://pos.example.test')),
        );

  final Map<String, dynamic>? forecast;
  final bool fail;

  @override
  Future<Map<String, dynamic>> fetchSalesForecast({int limit = 3}) async {
    if (fail) throw const FormatException('prediksi gagal');
    return forecast!;
  }

  @override
  Future<Map<String, dynamic>> fetchSalesBreakdown({
    required String from,
    required String to,
  }) async =>
      {'payments': [], 'menus': []};

  @override
  Future<List<Map<String, dynamic>>> fetchSalesDailyRows({
    required String from,
    required String to,
  }) async =>
      [
        {
          'day': _day(to, 0),
          'transactions': 24,
          'grossAmount': 800000,
          'refundAmount': 56000,
          'hppKnownAmount': 380000,
          'linesWithoutHpp': 0,
        },
      ];

  @override
  Future<Map<String, dynamic>> fetchSalesComparison({
    String? day,
    String? until,
  }) async =>
      {
        'current': {
          'transactions': 24,
          'grossAmount': 800000,
          'refundAmount': 56000
        },
        'previous': {
          'transactions': 20,
          'grossAmount': 690000,
          'refundAmount': 0
        },
      };

  @override
  Future<List<Map<String, dynamic>>> fetchSalesHourly({
    required String from,
    required String to,
  }) async =>
      const [];

  @override
  Future<Map<String, dynamic>> fetchRestockSuggestions() async =>
      {'suggestions': []};

  @override
  Future<Map<String, dynamic>> fetchOutletSettings() async => {
        'timezone': 'Asia/Jakarta',
        'revenueTargets': [],
        'businessHours': [],
      };

  @override
  Future<void> close() async {}
}
