import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_freshness.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_freshness_badge.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_screen.dart';
import 'package:hallo_kafein_pos/features/pos/pos_api_client.dart';
import 'package:hallo_kafein_pos/shared/app_theme.dart';

String clock(DateTime value) {
  final local = value.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}.'
      '${local.minute.toString().padLeft(2, '0')}';
}

void main() {
  group('parseFreshness', () {
    test('reads the marker and the last run', () {
      final freshness = parseFreshness({
        'loadedThrough': '2026-12-10T02:12:00.000Z',
        'lastRunAt': '2026-12-10T03:00:00.000Z',
        'lastSaleDay': '2026-12-09',
      });

      expect(freshness, isNotNull);
      expect(freshness!.loadedThrough, DateTime.utc(2026, 12, 10, 2, 12));
      expect(freshness.lastRunAt, DateTime.utc(2026, 12, 10, 3));
      expect(freshness.lastSaleDay, DateTime(2026, 12, 9));
      expect(freshness.hasSales, isTrue);
    });

    test('says there is no sale when the API reports none', () {
      final freshness = parseFreshness({
        'loadedThrough': '2026-12-11T06:00:00.000Z',
        'lastSaleDay': null,
      });

      expect(freshness, isNotNull);
      expect(freshness!.hasSales, isFalse);
      expect(freshness.isStale(), isTrue);
      expect(freshnessLabel(freshness), 'Belum ada data penjualan');
    });

    test('returns nothing without a valid marker', () {
      expect(parseFreshness(null), isNull);
      expect(parseFreshness(const {}), isNull);
      expect(parseFreshness({'loadedThrough': 'kemarin'}), isNull);
      expect(parseFreshness({'loadedThrough': ''}), isNull);
      expect(parseFreshness(null), isNull);
    });
  });

  group('freshnessLabel', () {
    final now = DateTime.utc(2026, 12, 11, 12);

    test('shows the clock while the data is fresh', () {
      final loaded = now.subtract(const Duration(hours: 2, minutes: 14));
      final freshness = DataFreshness(loadedThrough: loaded);

      expect(
          freshnessLabel(freshness, now: now), 'Diperbarui ${clock(loaded)}');
      expect(freshness.isStale(now: now), isFalse);
      expect(freshness.ageHours(now: now), 2);
    });

    test('treats exactly 26 hours as fresh, one hour more as late', () {
      final atLimit = DataFreshness(
        loadedThrough: now.subtract(const Duration(hours: 26)),
      );
      final late = DataFreshness(
        loadedThrough: now.subtract(const Duration(hours: 27)),
      );

      expect(atLimit.isStale(now: now), isFalse);
      expect(freshnessLabel(atLimit, now: now), startsWith('Diperbarui'));
      expect(late.isStale(now: now), isTrue);
      expect(freshnessLabel(late, now: now), 'Data 27 jam lalu');
    });

    test('uses days once the age reaches 48 hours', () {
      final freshness = DataFreshness(
        loadedThrough: now.subtract(const Duration(days: 3)),
      );

      expect(freshnessLabel(freshness, now: now), 'Data 3 hari lalu');
    });

    test('counts the age from the last sale day, not the ETL marker', () {
      final freshness = DataFreshness(
        loadedThrough: now,
        lastSaleDay: DateTime.utc(2026, 12, 4),
      );

      // Data 4 Desember dianggap lengkap sampai 5 Desember 00.00.
      expect(freshness.ageHours(now: now), 156);
      expect(freshness.isStale(now: now), isTrue);
      expect(freshnessLabel(freshness, now: now), 'Data 6 hari lalu');
    });

    test('a future marker is not late', () {
      final freshness = DataFreshness(
        loadedThrough: now.add(const Duration(hours: 5)),
      );

      expect(freshness.ageHours(now: now), 0);
      expect(freshness.isStale(now: now), isFalse);
    });
  });

  group('FreshnessBadge', () {
    final now = DateTime.utc(2026, 12, 11, 12);

    Future<void> pump(WidgetTester tester, Widget child) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Center(child: child)),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('shows a quiet pill while the data is fresh', (tester) async {
      var tapped = 0;
      await pump(
        tester,
        FreshnessBadge(
          freshness: DataFreshness(
            loadedThrough: now.subtract(const Duration(hours: 1)),
          ),
          now: now,
          onRefresh: () => tapped++,
        ),
      );

      expect(find.byKey(const ValueKey('dashboard-freshness-badge')),
          findsOneWidget);
      expect(find.textContaining('Diperbarui'), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-freshness-refresh')),
          findsNothing);
      await tester.tap(find.byKey(const ValueKey('dashboard-freshness-badge')));
      expect(tapped, 0);
    });

    testWidgets('warns and can reload when the data is late', (tester) async {
      var tapped = 0;
      await pump(
        tester,
        FreshnessBadge(
          freshness: DataFreshness(
            loadedThrough: now.subtract(const Duration(days: 2)),
          ),
          now: now,
          onRefresh: () => tapped++,
        ),
      );

      expect(find.text('Data 2 hari lalu'), findsOneWidget);
      final container = tester.widget<Container>(
        find.byKey(const ValueKey('dashboard-freshness-badge')),
      );
      expect(
          (container.decoration! as BoxDecoration).color, AppPalette.warningBg);

      await tester
          .tap(find.byKey(const ValueKey('dashboard-freshness-refresh')));
      expect(tapped, 1);
    });
  });

  group('DashboardScreen', () {
    Future<void> pumpScreen(WidgetTester tester, PosApiClient api) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [posApiClientProvider.overrideWithValue(api)],
        child: const MaterialApp(home: Scaffold(body: DashboardScreen())),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('shows the badge from the freshness endpoint', (tester) async {
      await pumpScreen(
          tester,
          _FreshnessApi(freshness: {
            'loadedThrough': DateTime.now()
                .subtract(const Duration(hours: 30))
                .toUtc()
                .toIso8601String(),
          }));

      expect(find.byKey(const ValueKey('dashboard-freshness-badge')),
          findsOneWidget);
      expect(find.textContaining('Data 30 jam lalu'), findsOneWidget);
    });

    testWidgets('hides the badge when freshness fails', (tester) async {
      await pumpScreen(tester, _FreshnessApi(freshness: null, fail: true));

      expect(find.byKey(const ValueKey('dashboard-freshness-badge')),
          findsNothing);
      expect(find.text('Ringkasan outlet'), findsOneWidget);
    });
  });
}

class _FreshnessApi extends PosApiClient {
  _FreshnessApi({required this.freshness, this.fail = false})
      : super(
          baseUrl: 'https://pos.example.test',
          dio: Dio(BaseOptions(baseUrl: 'https://pos.example.test')),
        );

  final Map<String, dynamic>? freshness;
  final bool fail;

  @override
  Future<Map<String, dynamic>> fetchFreshness() async {
    if (fail) throw const FormatException('freshness gagal');
    return freshness!;
  }

  @override
  Future<Map<String, dynamic>> fetchSalesForecast({int limit = 3}) async =>
      {'menus': [], 'skipped': []};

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
          'day': to,
          'transactions': 24,
          'grossAmount': 800000,
          'refundAmount': 0,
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
          'refundAmount': 0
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
