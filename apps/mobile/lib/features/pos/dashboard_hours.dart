/// Perhitungan kartu "Jam ramai" dan "Hari ramai".
library;

const weekdayLabels = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];

/// Omzet per jam (0–23) dari baris `sales-hourly`. `day` membatasi ke satu
/// hari; `null` berarti semua hari di jendela.
List<int> hourTotals(
  List<Map<String, dynamic>> rows, {
  String? day,
}) {
  final totals = List<int>.filled(24, 0);
  for (final row in rows) {
    if (day != null && row['day']?.toString() != day) continue;
    final hour = (row['hour'] as num?)?.toInt() ?? -1;
    if (hour < 0 || hour > 23) continue;
    totals[hour] += ((row['grossAmount'] as num?)?.toDouble() ?? 0).round();
  }
  return totals;
}

/// Jam dengan omzet terbesar. Seri dimenangkan jam paling awal. `null` bila
/// semua jam nol.
int? peakHour(List<int> totals) {
  int? peak;
  for (var hour = 0; hour < totals.length; hour++) {
    if (totals[hour] <= 0) continue;
    if (peak == null || totals[hour] > totals[peak]) peak = hour;
  }
  return peak;
}

/// Jam tutup untuk satu hari. Hasil kosong berarti jam buka belum diisi, jadi
/// grafik tampil tanpa latar abu.
Set<int> closedHours(List<Map<String, dynamic>> businessHours, int weekday) {
  Map<String, dynamic>? row;
  for (final entry in businessHours) {
    if ((entry['weekday'] as num?)?.toInt() == weekday) {
      row = entry;
      break;
    }
  }
  if (row == null) return const {};
  if (row['isClosed'] == true) return {for (var hour = 0; hour < 24; hour++) hour};

  final open = (row['openMinute'] as num?)?.toInt() ?? 0;
  final close = (row['closeMinute'] as num?)?.toInt() ?? 0;
  if (open == close) return const {};

  final closed = <int>{};
  for (var hour = 0; hour < 24; hour++) {
    final start = hour * 60;
    final end = start + 60;
    final inside = close > open
        ? start >= open && end <= close
        : start >= open || end <= close;
    if (!inside) closed.add(hour);
  }
  return closed;
}

/// Jam tutup yang berlaku untuk seluruh jendela 7 hari: hanya jam yang tutup
/// di setiap hari. Jam buka yang berbeda tiap hari tidak digambar abu.
Set<int> closedHoursAcrossDays(
  List<Map<String, dynamic>> businessHours,
  List<int> weekdays,
) {
  if (weekdays.isEmpty || businessHours.isEmpty) return const {};
  final sets = [for (final weekday in weekdays) closedHours(businessHours, weekday)];
  return {
    for (var hour = 0; hour < 24; hour++)
      if (sets.every((closed) => closed.contains(hour))) hour,
  };
}

/// Omzet per hari dalam minggu untuk 7 hari terakhir, urut Senin–Minggu.
class WeekdayBar {
  const WeekdayBar({
    required this.weekday,
    required this.label,
    required this.omzet,
  });

  /// 1 = Senin sampai 7 = Minggu.
  final int weekday;
  final String label;
  final int omzet;
}

List<WeekdayBar> weekdayBars(List<Map<String, dynamic>> rows, String today) {
  final byWeekday = <int, int>{};
  for (final row in rows) {
    final day = row['day']?.toString();
    if (day == null) continue;
    final date = DateTime.parse(day);
    final weekday = date.weekday;
    byWeekday[weekday] =
        (byWeekday[weekday] ?? 0) + _netOf(row);
  }
  return [
    for (var weekday = 1; weekday <= 7; weekday++)
      WeekdayBar(
        weekday: weekday,
        label: weekdayLabels[weekday - 1],
        omzet: byWeekday[weekday] ?? 0,
      ),
  ];
}

/// Hari paling ramai dan paling sepi. `null` bila semua nol.
int? busiestWeekday(List<WeekdayBar> bars) {
  WeekdayBar? best;
  for (final bar in bars) {
    if (bar.omzet <= 0) continue;
    if (best == null || bar.omzet > best.omzet) best = bar;
  }
  return best?.weekday;
}

int? quietestWeekday(List<WeekdayBar> bars) {
  WeekdayBar? quiet;
  for (final bar in bars) {
    if (bar.omzet <= 0) continue;
    if (quiet == null || bar.omzet < quiet.omzet) quiet = bar;
  }
  return quiet?.weekday;
}

/// `9` -> `09.00`.
String hourLabel(int hour) => '${hour.toString().padLeft(2, '0')}.00';

int _netOf(Map<String, dynamic> row) {
  final gross = (row['grossAmount'] as num?)?.toDouble() ?? 0;
  final refund = (row['refundAmount'] as num?)?.toDouble() ?? 0;
  return (gross - refund).round();
}
