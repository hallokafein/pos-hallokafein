import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/forecast_chart.dart';

void main() {
  testWidgets('tapping the forecast chart shows the selected day and value',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: ForecastChart(
          history: [1, 2, 3],
          randomForest: [4, 5],
          movingAverage7: [1, 1, 1],
          movingAverage28: [1, 1, 1],
          historyDays: ['2026-12-01', '2026-12-02', '2026-12-03'],
          forecastDays: ['2026-12-04', '2026-12-05'],
          unitLabel: 'kg',
        ),
      ),
    ));

    expect(find.textContaining('Ketuk atau geser'), findsOneWidget);

    final chart = find.byType(ForecastChart);
    final rect = tester.getRect(chart);
    final plotY = rect.top + 60;

    await tester.tapAt(Offset(rect.center.dx, plotY));
    await tester.pumpAndSettle();
    expect(find.text('Aktual · 3 Des 2026 · 3 kg'), findsOneWidget);

    await tester.tapAt(Offset(rect.right - 8, plotY));
    await tester.pumpAndSettle();
    expect(find.text('Prediksi · 5 Des 2026 · 5 kg'), findsOneWidget);

    // Menggulir laporan di atas grafik tidak boleh mengubah titik pilihan.
    await tester.dragFrom(Offset(rect.center.dx, plotY), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(find.text('Prediksi · 5 Des 2026 · 5 kg'), findsOneWidget);

    // Geseran mendatar memang memilih titik lain.
    await tester.dragFrom(Offset(rect.center.dx, plotY), const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(find.text('Prediksi · 5 Des 2026 · 5 kg'), findsNothing);

    final semantics = tester.ensureSemantics();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('Grafik pemakaian')), findsOneWidget);
    semantics.dispose();
    expect(tester.takeException(), isNull);
  });
}
