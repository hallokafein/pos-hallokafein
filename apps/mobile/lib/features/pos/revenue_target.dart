import 'pos_models.dart';

/// Target omzet yang berlaku pada satu hari, dari daftar target terurut naik.
///
/// Baris dengan `effectiveFrom` setelah `day` diabaikan. Hasil `null` berarti
/// target belum diisi, bukan target nol.
int? targetAmountForDay(List<Map<String, dynamic>> targets, String day) {
  int? amount;
  for (final row in targets) {
    final from = row['effectiveFrom']?.toString();
    if (from == null) continue;
    if (from.compareTo(day) > 0) break;
    final value = row['amount'];
    if (value is num) amount = value.round();
  }
  return amount;
}

/// Kemajuan omzet terhadap target. Semua pembulatan ke bawah supaya target
/// tidak terlihat lebih dekat dari kenyataan.
class RevenueTargetProgress {
  const RevenueTargetProgress({required this.omzet, required this.target});

  final int omzet;
  final int target;

  /// Persen 0–100, dibulatkan ke bawah. 744.000 dari 1.500.000 = 49.
  int get percent => target <= 0 ? 0 : (omzet * 100 ~/ target).clamp(0, 100);

  /// Sisa rupiah menuju target. Tidak pernah negatif.
  int get remaining => omzet >= target ? 0 : target - omzet;

  bool get reached => omzet >= target;
}

/// Rupiah ringkas untuk kartu. Selalu dibulatkan ke bawah.
/// 744.000 -> `Rp 744rb`, 1.500.000 -> `Rp 1,5jt`.
String compactRupiah(int amount) {
  if (amount >= 1000000) {
    final tenths = amount ~/ 100000;
    final whole = tenths ~/ 10;
    final fraction = tenths % 10;
    return fraction == 0 ? 'Rp ${whole}jt' : 'Rp $whole,${fraction}jt';
  }
  if (amount >= 1000) return 'Rp ${amount ~/ 1000}rb';
  return formatRupiah(amount);
}
