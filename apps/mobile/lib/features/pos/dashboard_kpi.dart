/// Angka kartu KPI dashboard, dihitung dari baris `sales-daily`.
///
/// Satu sumber data untuk semua kartu supaya angka saling cocok:
/// omzet bersih = total − refund, rata-rata = omzet ÷ transaksi.
library;

class DashboardKpi {
  const DashboardKpi({
    required this.omzet,
    required this.omzetPrevious,
    required this.transactions,
    required this.transactionsPrevious,
    required this.averageTicket,
    required this.averageTicketBaseline,
    required this.averageTicketBaselineTransactions,
    required this.marginPercent,
    required this.marginBaselinePercent,
    required this.marginLinesWithoutHpp,
    required this.omzetSparkline,
    required this.revenueSeries,
  });

  /// Omzet bersih pada rentang yang dipilih. `null` bila belum ada data.
  final int? omzet;

  /// Omzet pembanding: kemarin sampai jam yang sama untuk `Hari ini`, atau
  /// rentang sebelumnya yang sama panjang.
  final int? omzetPrevious;

  /// Transaksi lunas pada rentang yang dipilih.
  final int? transactions;

  /// Transaksi pada pembanding.
  final int? transactionsPrevious;

  /// Rata-rata rupiah per transaksi.
  final int? averageTicket;

  /// Rata-rata per transaksi pembanding (28 hari untuk `Hari ini`).
  final int? averageTicketBaseline;
  final int averageTicketBaselineTransactions;

  /// Margin kotor dalam persen. `null` bila HPP belum diketahui.
  final int? marginPercent;

  /// Margin kotor pembanding. `null` bila tidak ada hari dasar dengan HPP.
  final int? marginBaselinePercent;
  final int marginLinesWithoutHpp;

  /// Omzet bersih 13 hari terakhir, terlama dulu, hari ini terakhir.
  /// Hari tanpa transaksi bernilai 0. Daftar kosong berarti tidak digambar.
  final List<int> omzetSparkline;

  /// Omzet 14 hari terakhir untuk grafik, terlama dulu, hari ini terakhir.
  /// Hari tanpa transaksi bernilai 0, bukan hilang.
  final List<DailyOmzet> revenueSeries;

  /// [windowDays] 1 = hari ini, 7 = tujuh hari terakhir, 30 = tiga puluh hari
  /// terakhir. Untuk satu hari, pembanding memakai [comparison] (jam yang
  /// sama). Untuk rentang lain, pembanding memakai rentang sebelumnya yang
  /// sama panjang dari baris yang sama.
  factory DashboardKpi.fromRows(
    List<Map<String, dynamic>> rows, {
    required String today,
    int windowDays = 1,
    Map<String, dynamic>? comparison,
  }) {
    final byDay = <String, Map<String, dynamic>>{};
    for (final row in rows) {
      final day = row['day']?.toString();
      if (day != null) byDay[day] = row;
    }
    final currentDays = _windowDays(today, windowDays);
    final previousDays = _windowDays(today, windowDays, offset: windowDays);

    final current = _totals(currentDays.map((day) => byDay[day]));
    final previous = _totals(previousDays.map((day) => byDay[day]));

    final sameClock = windowDays == 1 ? comparison : null;
    final sameClockCurrent = _section(sameClock, 'current');
    final sameClockPrevious = _section(sameClock, 'previous');

    final omzet = sameClockCurrent != null
        ? netOf(sameClockCurrent)
        : current.net;
    final transactions = sameClockCurrent != null
        ? _int(sameClockCurrent, 'transactions')
        : current.transactionsOrNull;

    // Untuk `Hari ini`, pembanding yang gagal dimuat dibiarkan kosong. Hari
    // kemarin penuh tidak dipakai sebagai pengganti.
    final omzetPrevious = windowDays == 1
        ? (sameClockPrevious != null ? netOf(sameClockPrevious) : null)
        : previous.net;
    final transactionsPrevious = windowDays == 1
        ? (sameClockPrevious != null
            ? _int(sameClockPrevious, 'transactions')
            : null)
        : previous.transactions;

    return DashboardKpi(
      omzet: omzet,
      omzetPrevious: omzetPrevious,
      transactions: transactions,
      transactionsPrevious: transactionsPrevious,
      averageTicket: omzet == null || transactions == null || transactions == 0
          ? null
          : (omzet / transactions).round(),
      averageTicketBaseline: windowDays == 1
          ? _baselineAverage(rows, today)
          : (previous.transactions == 0
              ? null
              : (previous.net! / previous.transactions).round()),
      averageTicketBaselineTransactions: windowDays == 1
          ? _baselineTransactions(rows, today)
          : previous.transactions,
      marginPercent: current.marginPercent,
      marginBaselinePercent: windowDays == 1
          ? _baselineMargin(rows, today)
          : previous.marginPercent,
      marginLinesWithoutHpp: current.linesWithoutHpp,
      omzetSparkline: _sparkline(rows, today),
      revenueSeries: _revenueSeries(rows, today),
    );
  }

  /// Hari-hari dalam satu jendela, terlama dulu. `offset` 0 = jendela terbaru,
  /// `offset` = panjang jendela berarti jendela sebelumnya.
  static List<String> _windowDays(
    String today,
    int windowDays, {
    int offset = 0,
  }) =>
      [
        for (var step = windowDays - 1; step >= 0; step--)
          shiftIsoDay(today, -(step + offset)),
      ];

  static _Totals _totals(Iterable<Map<String, dynamic>?> rows) {
    int? net;
    var transactions = 0;
    var hppNet = 0;
    var hpp = 0.0;
    var hppKnown = false;
    var linesWithoutHpp = 0;
    for (final row in rows) {
      if (row == null) continue;
      final rowNet = netOf(row);
      net = (net ?? 0) + rowNet;
      transactions += _int(row, 'transactions');
      linesWithoutHpp += _int(row, 'linesWithoutHpp');
      final rowHpp = (row['hppKnownAmount'] as num?)?.toDouble();
      if (rowHpp != null && rowNet > 0) {
        hppNet += rowNet;
        hpp += rowHpp;
        hppKnown = true;
      }
    }
    return _Totals(
      net: net,
      hasRows: net != null,
      transactions: transactions,
      linesWithoutHpp: linesWithoutHpp,
      marginPercent: !hppKnown || hppNet <= 0
          ? null
          : ((hppNet - hpp) / hppNet * 100).round(),
    );
  }

  /// Dasar rata-rata per transaksi: semua hari sebelum hari ini dalam jendela
  /// yang tersedia. Dipakai hanya untuk rentang `Hari ini`.
  static int? _baselineAverage(List<Map<String, dynamic>> rows, String today) {
    var net = 0;
    var transactions = 0;
    for (final row in rows) {
      final day = row['day']?.toString();
      if (day == null || day.compareTo(today) >= 0) continue;
      final count = _int(row, 'transactions');
      if (count <= 0) continue;
      net += netOf(row);
      transactions += count;
    }
    return transactions == 0 ? null : (net / transactions).round();
  }

  static int _baselineTransactions(
    List<Map<String, dynamic>> rows,
    String today,
  ) {
    var transactions = 0;
    for (final row in rows) {
      final day = row['day']?.toString();
      if (day == null || day.compareTo(today) >= 0) continue;
      transactions += _int(row, 'transactions');
    }
    return transactions;
  }

  /// Dasar margin 28 hari dari hari yang HPP-nya diketahui.
  static int? _baselineMargin(List<Map<String, dynamic>> rows, String today) {
    final previous = rows
        .where((row) => (row['day']?.toString() ?? '').compareTo(today) < 0)
        .toList(growable: false);
    return _totals(previous).marginPercent;
  }

  /// 14 hari terakhir untuk grafik omzet.
  static List<DailyOmzet> _revenueSeries(
    List<Map<String, dynamic>> rows,
    String today,
  ) {
    final byDay = <String, int>{};
    for (final row in rows) {
      final day = row['day']?.toString();
      if (day != null) byDay[day] = netOf(row);
    }
    return [
      for (var offset = chartDays - 1; offset >= 0; offset--)
        DailyOmzet(
          day: shiftIsoDay(today, -offset),
          omzet: byDay[shiftIsoDay(today, -offset)] ?? 0,
        ),
    ];
  }

  /// 13 hari terakhir, termasuk hari ini. Disembunyikan bila belum ada omzet
  /// sama sekali, supaya garis rata di nol tidak terbaca sebagai data.
  static List<int> _sparkline(
    List<Map<String, dynamic>> rows,
    String today,
  ) {
    final byDay = <String, int>{};
    for (final row in rows) {
      final day = row['day']?.toString();
      if (day != null) byDay[day] = netOf(row);
    }
    final points = [
      for (var offset = sparklineDays - 1; offset >= 0; offset--)
        byDay[shiftIsoDay(today, -offset)] ?? 0,
    ];
    return points.any((value) => value > 0) ? points : const [];
  }

  static Map<String, dynamic>? _section(
    Map<String, dynamic>? comparison,
    String key,
  ) {
    final section = comparison?[key];
    return section is Map ? Map<String, dynamic>.from(section) : null;
  }

  static int _int(Map<String, dynamic> row, String key) =>
      (row[key] as num?)?.toInt() ?? 0;

  /// Omzet bersih satu baris: total transaksi − refund.
  static int netOf(Map<String, dynamic> row) =>
      _int(row, 'grossAmount') - _int(row, 'refundAmount');
}

class _Totals {
  const _Totals({
    required this.net,
    required this.hasRows,
    required this.transactions,
    required this.linesWithoutHpp,
    required this.marginPercent,
  });

  final int? net;
  final bool hasRows;
  final int transactions;
  final int linesWithoutHpp;

  int? get transactionsOrNull => hasRows ? transactions : null;
  final int? marginPercent;
}

/// Jumlah titik sparkline omzet, sesuai fixture.
const sparklineDays = 13;

/// Jumlah hari di grafik omzet.
const chartDays = 14;

/// Satu titik grafik omzet harian.
class DailyOmzet {
  const DailyOmzet({required this.day, required this.omzet});

  /// Tanggal ISO `YYYY-MM-DD`.
  final String day;
  final int omzet;
}

/// Tanggal ringkas untuk label grafik: `2026-12-10` -> `10 Des`.
String shortDayLabel(String day) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
    'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
  ];
  final date = DateTime.parse(day);
  return '${date.day} ${months[date.month - 1]}';
}

/// Geser tanggal ISO `YYYY-MM-DD` sebanyak `days` hari.
String shiftIsoDay(String day, int days) {
  final date = DateTime.parse(day).add(Duration(days: days));
  return '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

/// Persen bertanda dengan satu desimal dan koma, misal `+3,3%`.
String signedPercent(double value) {
  final text = value.toStringAsFixed(1).replaceAll('.', ',');
  return value >= 0 ? '+$text%' : '$text%';
}

/// Baris pembanding transaksi: `+4 vs kemarin`, `+12 vs 7 hari sebelumnya`.
String transactionDelta(
  int transactions,
  int? previous, {
  String label = 'kemarin',
}) {
  if (previous == null) return '';
  final diff = transactions - previous;
  return '${diff >= 0 ? '+' : ''}$diff vs $label';
}
