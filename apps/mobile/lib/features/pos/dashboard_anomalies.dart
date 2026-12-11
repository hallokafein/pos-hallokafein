/// Anomali omzet harian untuk kartu Ringkasan.
///
/// Aturan, sama untuk lonjakan dan penurunan: satu hari dibandingkan dengan
/// rata-rata 28 hari sebelumnya. Hari itu anomali bila selisihnya minimal dua
/// simpangan baku DAN minimal 10% dari rata-rata. Minimal 14 hari dasar harus
/// ada, supaya hari pertama data tidak langsung disebut anomali. Hari tanpa
/// baris dianggap tidak punya data, bukan nol.
library;

import 'dart:math';

import 'dashboard_kpi.dart';

/// Batas baris di layar.
const anomalyMaxRows = 5;

/// Lama hari yang diperiksa ke belakang, tidak termasuk hari ini.
const anomalyLookbackDays = 14;

/// Lama dasar rata-rata.
const anomalyBaselineDays = 28;

/// Satu kejadian anomali pada satu hari.
class SalesAnomaly {
  const SalesAnomaly({
    required this.day,
    required this.isSpike,
    required this.amount,
    required this.expected,
  });

  final String day;

  /// `true` lonjakan, `false` penurunan.
  final bool isSpike;

  /// Omzet bersih hari itu.
  final int amount;

  /// Rata-rata omzet bersih hari dasar, dibulatkan.
  final int expected;

  String get label => isSpike ? 'Lonjakan' : 'Penurunan';
}

/// Anomali terbaru lebih dulu, maksimal [max] baris.
List<SalesAnomaly> salesAnomalies(
  List<Map<String, dynamic>> rows, {
  String? today,
  int lookbackDays = anomalyLookbackDays,
  int baselineDays = anomalyBaselineDays,
  int max = anomalyMaxRows,
}) {
  final latest = today ?? _latestDay(rows);
  if (latest == null) return const [];
  final byDay = <String, int>{};
  for (final row in rows) {
    final day = row['day']?.toString();
    if (day == null || day.isEmpty) continue;
    final gross = (row['grossAmount'] as num?)?.round() ?? 0;
    final refund = (row['refundAmount'] as num?)?.round() ?? 0;
    byDay[day] = gross - refund;
  }

  final found = <SalesAnomaly>[];
  for (var back = 1; back <= lookbackDays; back++) {
    final day = shiftIsoDay(latest, -back);
    final amount = byDay[day];
    if (amount == null) continue;
    final baseline = <int>[
      for (var step = back + 1; step <= back + baselineDays; step++)
        if (byDay[shiftIsoDay(latest, -step)] != null)
          byDay[shiftIsoDay(latest, -step)]!,
    ];
    if (baseline.length < 14) continue;
    final mean =
        baseline.reduce((sum, value) => sum + value) / baseline.length;
    if (mean <= 0) continue;
    final variance = baseline
            .map((value) => (value - mean) * (value - mean))
            .reduce((sum, value) => sum + value) /
        baseline.length;
    final deviation = amount - mean;
    final limit = 2 * sqrt(variance);
    if (deviation.abs() < limit) continue;
    if (deviation.abs() < mean * 0.1) continue;
    found.add(SalesAnomaly(
      day: day,
      isSpike: deviation > 0,
      amount: amount,
      expected: mean.round(),
    ));
    if (found.length >= max) break;
  }
  return found;
}

String? _latestDay(List<Map<String, dynamic>> rows) {
  String? latest;
  for (final row in rows) {
    final day = row['day']?.toString();
    if (day == null || day.isEmpty) continue;
    if (latest == null || day.compareTo(latest) > 0) latest = day;
  }
  return latest;
}
