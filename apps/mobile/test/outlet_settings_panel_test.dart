import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/outlet_settings_panel.dart';
import 'package:hallo_kafein_pos/features/pos/pos_api_client.dart';

void main() {
  testWidgets('shows saved targets and business hours', (tester) async {
    final api = _SettingsApi();
    final container = _container(api);
    addTearDown(container.dispose);

    await _pump(tester, container);

    expect(find.byKey(const ValueKey('outlet-settings-panel')), findsOneWidget);
    expect(find.text('Rp1.500.000'), findsOneWidget);
    expect(find.text('01/12/2026'), findsOneWidget);
    expect(find.text('07.00'), findsNWidgets(6));
    expect(find.text('Tutup'), findsOneWidget);
    expect(find.textContaining('hanya contoh'), findsNothing);
  });

  testWidgets('saves a new target for the chosen date', (tester) async {
    final api = _SettingsApi();
    final container = _container(api);
    addTearDown(container.dispose);

    await _pump(tester, container);

    await tester.enterText(
        find.byKey(const ValueKey('outlet-target-amount')), '2500000');
    await tester.pump();
    expect(find.text('2.500.000'), findsWidgets);

    await tester.ensureVisible(find.byKey(const ValueKey('outlet-target-save')));
    await tester.tap(find.byKey(const ValueKey('outlet-target-save')));
    await tester.pumpAndSettle();

    final now = DateTime.now();
    final expectedDate = '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    expect(api.lastTarget, {
      'effectiveFrom': expectedDate,
      'amount': 2500000,
    });
    expect(api.targetCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('saves seven days and marks a closed day', (tester) async {
    final api = _SettingsApi(hoursSaved: false);
    final container = _container(api);
    addTearDown(container.dispose);

    await _pump(tester, container);
    expect(find.textContaining('hanya contoh'), findsOneWidget);

    final saturday = find.byKey(const ValueKey('outlet-hour-closed-5'));
    await tester.ensureVisible(saturday);
    await tester.tap(saturday);
    await tester.pump();

    final save = find.byKey(const ValueKey('outlet-hours-save'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    final hours = api.lastHours;
    expect(hours, isNotNull);
    expect(hours!.length, 7);
    expect(hours[5]['isClosed'], isTrue);
    expect(hours[5]['openMinute'], 0);
    expect(hours[0]['isClosed'], isFalse);
    expect(hours[0]['openMinute'], 420);
    expect(hours[0]['closeMinute'], 1320);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pump(WidgetTester tester, ProviderContainer container) async {
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: const MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: OutletSettingsPanel()),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

ProviderContainer _container(_SettingsApi api) => ProviderContainer(
      overrides: [posApiClientProvider.overrideWithValue(api)],
    );

class _SettingsApi extends PosApiClient {
  _SettingsApi({this.hoursSaved = true})
      : super(baseUrl: 'https://pos.example.test', dio: _dio());

  final bool hoursSaved;
  Map<String, Object?>? lastTarget;
  List<Map<String, Object>>? lastHours;
  int targetCalls = 0;

  static Dio _dio() =>
      Dio(BaseOptions(baseUrl: 'https://pos.example.test'));

  @override
  Future<Map<String, dynamic>> fetchOutletSettings() async => {
        'timezone': 'Asia/Jakarta',
        'revenueTargets': [
          {
            'effectiveFrom': '2026-12-01',
            'amount': 1500000,
            'updatedAt': '2026-12-01T02:10:00.000Z',
          },
        ],
        'businessHours': hoursSaved
            ? [
                for (var weekday = 0; weekday < 7; weekday++)
                  {
                    'weekday': weekday,
                    'isClosed': weekday == 6,
                    'openMinute': weekday == 6 ? 0 : 420,
                    'closeMinute': weekday == 6 ? 0 : 1320,
                  },
              ]
            : const [],
      };

  @override
  Future<List<Map<String, dynamic>>> putRevenueTarget({
    required String effectiveFrom,
    required int amount,
  }) async {
    targetCalls += 1;
    lastTarget = {'effectiveFrom': effectiveFrom, 'amount': amount};
    return [
      {
        'effectiveFrom': effectiveFrom,
        'amount': amount,
        'updatedAt': '2026-12-10T03:00:00.000Z',
      },
    ];
  }

  @override
  Future<List<Map<String, dynamic>>> deleteRevenueTarget(
      String effectiveFrom) async {
    return const [];
  }

  @override
  Future<List<Map<String, dynamic>>> putBusinessHours(
      List<Map<String, Object>> hours) async {
    lastHours = hours;
    return hours
        .map((hour) => Map<String, dynamic>.from(hour))
        .toList(growable: false);
  }

  @override
  Future<void> close() async {}
}
