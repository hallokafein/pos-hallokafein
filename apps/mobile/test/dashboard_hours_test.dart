import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_hours.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_hours_cards.dart';

const _today = '2026-12-10';

List<Map<String, dynamic>> _hourly() => [
      {'day': _today, 'hour': 8, 'grossAmount': 100000},
      {'day': _today, 'hour': 9, 'grossAmount': 50000},
      {'day': shiftDay(_today, -1), 'hour': 8, 'grossAmount': 172000},
      {'day': shiftDay(_today, -1), 'hour': 9, 'grossAmount': 236000},
      {'day': shiftDay(_today, -2), 'hour': 9, 'grossAmount': 186000},
    ];

String shiftDay(String day, int days) {
  final date = DateTime.parse(day).add(Duration(days: days));
  return '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

void main() {
  group('hourTotals', () {
    test('sums every day in the window', () {
      final totals = hourTotals(_hourly());

      expect(totals[8], 272000);
      expect(totals[9], 472000);
      expect(totals[0], 0);
      expect(totals, hasLength(24));
    });

    test('filters to one day when asked', () {
      final totals = hourTotals(_hourly(), day: _today);

      expect(totals[8], 100000);
      expect(totals[9], 50000);
      expect(peakHour(totals), 8);
    });

    test('peak is the largest hour, earliest on a tie', () {
      expect(peakHour(hourTotals(_hourly())), 9);
      expect(peakHour(List<int>.filled(24, 0)), isNull);
      final tie = List<int>.filled(24, 0)..[3] = 500..[7] = 500;
      expect(peakHour(tie), 3);
    });

    test('formats hour labels with a dot', () {
      expect(hourLabel(9), '09.00');
      expect(hourLabel(23), '23.00');
    });
  });

  group('closed hours', () {
    const open = {
      'weekday': 1,
      'isClosed': false,
      'openMinute': 420,
      'closeMinute': 1320,
    };

    test('shades hours outside opening times', () {
      expect(closedHours(const [open], 1), {
        0, 1, 2, 3, 4, 5, 6, 22, 23,
      });
    });

    test('handles a day that passes midnight', () {
      final late = {
        'weekday': 5,
        'isClosed': false,
        'openMinute': 1320,
        'closeMinute': 120,
      };
      expect(closedHours([late], 5), {for (var hour = 2; hour <= 21; hour++) hour});
    });

    test('a closed day shades the whole day', () {
      final closed = {
        'weekday': 7,
        'isClosed': true,
        'openMinute': 0,
        'closeMinute': 0,
      };
      expect(closedHours([closed], 7), hasLength(24));
    });

    test('returns nothing when business hours are not filled', () {
      expect(closedHours(const [], 1), isEmpty);
      expect(closedHoursAcrossDays(const [], const [1, 2]), isEmpty);
    });

    test('only keeps hours closed on every day of the window', () {
      final tuesdayOpen = {
        'weekday': 2,
        'isClosed': false,
        'openMinute': 600,
        'closeMinute': 1200,
      };

      // Senin 07–22, Selasa 10–20: hanya jam 00–06 dan 22–23 yang tutup di
      // kedua hari. Jam 07–09 buka di Senin, jam 20–21 buka di Senin.
      expect(
        closedHoursAcrossDays([open, tuesdayOpen], const [1, 2]),
        {0, 1, 2, 3, 4, 5, 6, 22, 23},
      );
    });
  });

  group('weekdayBars', () {
    test('labels Monday to Sunday and finds busiest and quietest', () {
      final bars = weekdayBars([
        {'day': '2026-12-05', 'grossAmount': 2180000, 'refundAmount': 0},
        {'day': '2026-12-08', 'grossAmount': 1380000, 'refundAmount': 0},
        {'day': '2026-12-04', 'grossAmount': 1920000, 'refundAmount': 0},
      ], _today);

      expect(bars.map((bar) => bar.label).toList(),
          ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min']);
      expect(bars[5].omzet, 2180000);
      expect(busiestWeekday(bars), 6);
      expect(quietestWeekday(bars), 2);
    });

    test('returns nulls when the window has no omzet', () {
      final bars = weekdayBars(const [], _today);

      expect(busiestWeekday(bars), isNull);
      expect(quietestWeekday(bars), isNull);
    });
  });

  group('HoursCard', () {
    testWidgets('switches between 7 days and today', (tester) async {
      var window = 7;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => HoursCard(
              totals: hourTotals(_hourly(),
                  day: window == 1 ? _today : null),
              closedHours: const {0, 1, 2, 3, 4, 5, 6, 22, 23},
              windowDays: window,
              onChanged: (days) => setState(() => window = days),
            ),
          ),
        ),
      ));

      expect(find.text('Jam ramai · 7 hari'), findsOneWidget);
      expect(find.text('09.00 · Rp 472rb'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('hours-today')));
      await tester.pumpAndSettle();

      expect(find.text('Jam ramai · hari ini'), findsOneWidget);
      expect(find.text('08.00 · Rp 100rb'), findsOneWidget);
    });

    testWidgets('says so when the window has no omzet', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: HoursCard(
            totals: List<int>.filled(24, 0),
            closedHours: const {},
            windowDays: 7,
            onChanged: (_) {},
          ),
        ),
      ));

      expect(find.byKey(const ValueKey('hours-empty')), findsOneWidget);
    });
  });

  group('WeekdayCard', () {
    testWidgets('names the quietest day', (tester) async {
      final bars = weekdayBars([
        {'day': '2026-12-05', 'grossAmount': 2180000},
        {'day': '2026-12-08', 'grossAmount': 1380000},
      ], _today);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: WeekdayCard(
            bars: bars,
            busiest: busiestWeekday(bars),
            quietest: quietestWeekday(bars),
          ),
        ),
      ));

      expect(find.text('Hari ramai · 7 hari'), findsOneWidget);
      expect(find.text('paling sepi: Sel'), findsOneWidget);
    });

    testWidgets('says so when the week has no omzet', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: WeekdayCard(
            bars: weekdayBars(const [], _today),
            busiest: null,
            quietest: null,
          ),
        ),
      ));

      expect(find.byKey(const ValueKey('weekday-empty')), findsOneWidget);
      expect(find.byKey(const ValueKey('weekday-quietest')), findsNothing);
    });
  });
}
