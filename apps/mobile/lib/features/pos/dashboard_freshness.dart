/// Umur data Ringkasan dari `/analytics/freshness`.
///
/// `loadedThrough` adalah penanda air ETL. Penanda ini tetap baru walau tidak
/// ada transaksi baru, jadi umur data dihitung dari `lastSaleDay`, hari
/// penjualan terakhir. Tanpa penjualan sama sekali, badge menyebut itu.
library;

/// Di atas ini data disebut tertinggal. Satu hari + dua jam, sama dengan
/// aturan bagian 5 dokumen rencana.
const freshnessStaleHours = 26;

String _two(int value) => value.toString().padLeft(2, '0');

/// Penanda waktu ETL dan hari penjualan terakhir untuk satu outlet.
class DataFreshness {
  const DataFreshness({
    required this.loadedThrough,
    this.lastRunAt,
    this.lastSaleDay,
    this.saleDayKnown = false,
  });

  final DateTime loadedThrough;
  final DateTime? lastRunAt;

  /// Hari penjualan terakhir, tanggal lokal outlet.
  final DateTime? lastSaleDay;

  /// `true` bila API ikut mengirim `lastSaleDay`. Balasan server lama tidak
  /// mengirimnya, jadi umur kembali dihitung dari penanda air ETL.
  final bool saleDayKnown;

  /// `false` hanya bila API menyatakan tidak ada baris penjualan.
  bool get hasSales => saleDayKnown ? lastSaleDay != null : true;

  /// Akhir hari penjualan terakhir: data dianggap lengkap sampai titik ini.
  DateTime get dataThrough {
    final day = lastSaleDay;
    if (day == null) return loadedThrough;
    return DateTime.utc(day.year, day.month, day.day)
        .add(const Duration(days: 1));
  }

  /// Jam dan menit waktu lokal perangkat, misalnya `09.12`.
  String get clockLabel {
    final local = loadedThrough.toLocal();
    return '${_two(local.hour)}.${_two(local.minute)}';
  }

  /// Umur data dalam jam penuh. Jam yang mundur dianggap nol.
  int ageHours({DateTime? now}) => _age(this, now ?? DateTime.now()).inHours;

  bool isStale({DateTime? now}) =>
      !hasSales || ageHours(now: now) > freshnessStaleHours;
}

/// Membaca balasan freshness. `null` bila penanda tidak ada atau tidak sah;
/// artinya badge tidak ditampilkan, bukan diganti angka karangan.
DataFreshness? parseFreshness(Map<String, dynamic>? payload) {
  if (payload == null) return null;
  final raw = payload['loadedThrough'];
  if (raw is! String || raw.isEmpty) return null;
  final loadedThrough = DateTime.tryParse(raw);
  if (loadedThrough == null) return null;
  final lastRun = payload['lastRunAt'];
  final rawDay = payload['lastSaleDay'];
  return DataFreshness(
    loadedThrough: loadedThrough,
    lastRunAt: lastRun is String ? DateTime.tryParse(lastRun) : null,
    lastSaleDay: rawDay is String && rawDay.isNotEmpty
        ? DateTime.tryParse(rawDay)
        : null,
    saleDayKnown: payload.containsKey('lastSaleDay'),
  );
}

/// Teks badge. Segar: `Diperbarui 09.12`. Tertinggal: `Data 27 jam lalu`,
/// atau `Data 3 hari lalu` bila umurnya 48 jam atau lebih. Tanpa penjualan:
/// `Belum ada data penjualan`.
String freshnessLabel(DataFreshness freshness, {DateTime? now}) {
  if (!freshness.hasSales) return 'Belum ada data penjualan';
  final age = _age(freshness, now ?? DateTime.now());
  if (age.inHours <= freshnessStaleHours) {
    return 'Diperbarui ${freshness.clockLabel}';
  }
  if (age.inHours >= 48) return 'Data ${age.inDays} hari lalu';
  return 'Data ${age.inHours} jam lalu';
}

Duration _age(DataFreshness freshness, DateTime now) {
  final age = now.difference(freshness.dataThrough);
  return age.isNegative ? Duration.zero : age;
}
