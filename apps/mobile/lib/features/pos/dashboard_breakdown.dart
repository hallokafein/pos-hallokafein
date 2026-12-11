/// Angka untuk kartu pembayaran dan menu terlaris di tab Ringkasan.
/// Semua nilai dihitung dari baris API, tidak ada angka karangan.
library;

/// Persen dikali sepuluh, ditulis dengan koma bila perlu: 565 -> `56,5%`.
String percentText(int tenths) {
  final whole = tenths ~/ 10;
  final fraction = tenths % 10;
  return fraction == 0 ? '$whole%' : '$whole,$fraction%';
}

/// Satu metode pembayaran pada rentang yang dipilih.
class PaymentShare {
  const PaymentShare({
    required this.method,
    required this.label,
    required this.amount,
    required this.transactions,
    required this.percentTenths,
  });

  final String method;
  final String label;
  final int amount;
  final int transactions;

  /// Bagian dari total omzet, dikali sepuluh dan dibulatkan ke bawah.
  final int percentTenths;

  String get percentLabel => percentText(percentTenths);
}

/// Tunai dan QRIS, urut tetap. Bagian terakhir menyerap sisa pembulatan supaya
/// jumlah kedua persen selalu 100. Tanpa omzet, hasilnya kosong.
List<PaymentShare> paymentShares(List<Map<String, dynamic>> rows) {
  var cash = 0;
  var cashTransactions = 0;
  var qris = 0;
  var qrisTransactions = 0;
  for (final row in rows) {
    final amount = (row['grossAmount'] as num?)?.round() ?? 0;
    final transactions = (row['transactions'] as num?)?.round() ?? 0;
    switch (row['method']?.toString()) {
      case 'CASH':
        cash += amount;
        cashTransactions += transactions;
      case 'QRIS':
        qris += amount;
        qrisTransactions += transactions;
    }
  }
  final total = cash + qris;
  if (total <= 0) return const [];
  // Bagian tunai dibulatkan ke persepuluh terdekat, sisanya untuk QRIS supaya
  // jumlahnya tetap 100%. 420.000 dari 744.000 = 56,5%.
  final cashTenths = (cash * 1000 / total).round();
  return [
    PaymentShare(
      method: 'CASH',
      label: 'Tunai',
      amount: cash,
      transactions: cashTransactions,
      percentTenths: cashTenths,
    ),
    PaymentShare(
      method: 'QRIS',
      label: 'QRIS',
      amount: qris,
      transactions: qrisTransactions,
      percentTenths: 1000 - cashTenths,
    ),
  ];
}

/// Satu menu pada kartu menu terlaris.
class MenuShare {
  const MenuShare({
    required this.name,
    required this.units,
    required this.amount,
    required this.percentTenths,
    required this.fractionOfTop,
  });

  final String name;
  final int units;
  final int amount;

  /// Bagian omzet menu ini dari omzet semua menu di jendela yang sama.
  final int percentTenths;

  /// Panjang batang: unit dibagi unit menu teratas, 0–1.
  final double fractionOfTop;

  String get percentLabel => percentText(percentTenths);
}

/// Menu terbanyak, maksimal [limit] baris. Urut unit menurun, lalu nama.
List<MenuShare> topMenus(
  List<Map<String, dynamic>> rows, {
  int limit = 5,
}) {
  final entries = <({String name, int units, int amount})>[];
  for (final row in rows) {
    final name = row['productName']?.toString().trim() ?? '';
    if (name.isEmpty) continue;
    entries.add((
      name: name,
      units: (row['units'] as num?)?.round() ?? 0,
      amount: (row['grossAmount'] as num?)?.round() ?? 0,
    ));
  }
  if (entries.isEmpty) return const [];
  entries.sort((a, b) {
    final byUnits = b.units.compareTo(a.units);
    return byUnits != 0 ? byUnits : a.name.compareTo(b.name);
  });
  final totalAmount =
      entries.fold<int>(0, (sum, entry) => sum + entry.amount);
  final topUnits = entries.first.units;
  return [
    for (final entry in entries.take(limit))
      MenuShare(
        name: entry.name,
        units: entry.units,
        amount: entry.amount,
        percentTenths:
            totalAmount > 0 ? entry.amount * 1000 ~/ totalAmount : 0,
        fractionOfTop: topUnits > 0 ? entry.units / topUnits : 0,
      ),
  ];
}
