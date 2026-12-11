/// Prediksi unit menu 14 hari dari `/analytics/sales-forecast`.
///
/// Balasan API berisi beberapa menu. Kartu hanya menampilkan menu pertama,
/// yaitu menu dengan penjualan 28 hari terbanyak.
library;

/// Satu menu yang diprediksi, dengan dua pembanding.
class MenuForecast {
  const MenuForecast({
    required this.name,
    required this.days,
    required this.model,
    required this.average7,
    required this.average28,
    required this.totalUnits,
    this.r2,
    this.mape,
  });

  final String name;

  /// Tanggal prediksi, urut naik.
  final List<String> days;

  /// Unit prediksi model.
  final List<double> model;

  /// Rata-rata bergerak 7 dan 28 hari sebagai pembanding.
  final List<double> average7;
  final List<double> average28;

  /// Jumlah unit 14 hari, dibulatkan.
  final int totalUnits;

  /// R² model utama dari evaluasi historis. `null` bila API tidak mengirimnya.
  final double? r2;

  /// MAPE model utama dalam persen. `null` bila API tidak mengirimnya.
  final double? mape;

  bool get hasData => days.isNotEmpty && model.any((units) => units > 0);
}

/// Menu pertama dari balasan, atau `null` bila balasan tidak berisi menu.
MenuForecast? menuForecast(Map<String, dynamic>? payload) {
  final menus = payload?['menus'];
  if (menus is! List || menus.isEmpty) return null;
  final first = menus.first;
  if (first is! Map) return null;
  final forecast = first['forecast'];
  if (forecast is! Map) return null;
  final days = _strings(forecast['days']);
  final model = _numbers(forecast['units'] ?? forecast['randomForest']);
  if (days.isEmpty || model.isEmpty) return null;
  final total = model.fold<double>(0, (sum, units) => sum + units);
  final evaluation = first['evaluation'];
  final metrics = evaluation is Map && evaluation['randomForest'] is Map
      ? evaluation['randomForest'] as Map
      : const {};
  final result = MenuForecast(
    name: first['productName']?.toString() ?? 'Menu',
    days: days,
    model: model,
    average7: _numbers(forecast['movingAverage7']),
    average28: _numbers(forecast['movingAverage28']),
    totalUnits: total.round(),
    r2: accuracyValue(metrics['r2']),
    mape: accuracyValue(metrics['mape']),
  );
  // Model yang memprediksi nol unit tidak digambar sebagai garis rata nol.
  return result.hasData ? result : null;
}

/// Alasan kartu tidak bisa menggambar garis. `null` berarti ada data.
String? forecastEmptyReason(Map<String, dynamic>? payload) {
  if (payload == null) return 'Prediksi tidak dapat dimuat';
  if (menuForecast(payload) != null) return null;
  final menus = payload['menus'];
  if (menus is List && menus.isNotEmpty) {
    return 'Belum ada penjualan 28 hari terakhir';
  }
  final skipped = payload['skipped'];
  if (skipped is List && skipped.isNotEmpty) {
    return 'Prediksi butuh 14 hari penjualan';
  }
  return 'Belum ada penjualan menu';
}

/// Angka metrik dari balasan API. Nilai yang bukan angka menjadi `null`.
double? accuracyValue(Object? raw) => raw is num ? raw.toDouble() : null;

/// Angka metrik dengan koma desimal dan akhiran opsional.
/// Nilai `null` menjadi `—` tanpa akhiran. Nilai negatif yang membulat
/// menjadi nol ditulis `0,00`, bukan `-0,00`.
String accuracyNumber(double? value, int digits, {String suffix = ''}) {
  if (value == null) return '—';
  var text = value.toStringAsFixed(digits);
  if (text.startsWith('-') && double.parse(text) == 0) {
    text = text.substring(1);
  }
  return '${text.replaceAll('.', ',')}$suffix';
}

/// Label R², misalnya `R² 0,62`.
String forecastR2Label(double? value) => 'R² ${accuracyNumber(value, 2)}';

/// Label MAPE, misalnya `MAPE 18,4%`. Nilai `null` ditulis `MAPE —`.
String forecastMapeLabel(double? value) =>
    'MAPE ${accuracyNumber(value, 1, suffix: '%')}';

List<String> _strings(Object? value) => value is List
    ? value.map((item) => item?.toString() ?? '').toList(growable: false)
    : const [];

List<double> _numbers(Object? value) => value is List
    ? value
        .whereType<num>()
        .map((item) => item.toDouble())
        .toList(growable: false)
    : const [];
