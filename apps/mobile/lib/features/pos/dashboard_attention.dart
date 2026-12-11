/// Satu baris blok "Perlu perhatian". Teksnya angka, bukan kalimat.
class AttentionItem {
  const AttentionItem({
    required this.text,
    required this.severity,
    this.target = AttentionTarget.none,
  });

  final String text;
  final AttentionSeverity severity;

  /// Tab yang dibuka saat baris diketuk.
  final AttentionTarget target;
}

enum AttentionSeverity { urgent, reorder, info }

enum AttentionTarget { restock, sales, none }

/// Nama tab Laporan untuk setiap tujuan. Harus sama dengan label tab di
/// `queue_history_screen.dart`.
String attentionTabLabel(AttentionTarget target) => switch (target) {
      AttentionTarget.restock => 'Bahan Baku',
      AttentionTarget.sales => 'Penjualan',
      AttentionTarget.none => '',
    };

/// Batas baris di layar. Lebih dari ini tidak terbaca cepat.
const attentionMaxRows = 5;

/// Urut dari paling mendesak: URGENT, lalu REORDER, lalu HPP tidak lengkap.
List<AttentionItem> buildAttentionItems({
  required List<Map<String, dynamic>> restockSuggestions,
  required int linesWithoutHpp,
  int max = attentionMaxRows,
}) {
  final urgent = <AttentionItem>[];
  final reorder = <AttentionItem>[];
  for (final row in restockSuggestions) {
    final status = row['status']?.toString();
    final severity = status == 'URGENT'
        ? AttentionSeverity.urgent
        : status == 'REORDER'
            ? AttentionSeverity.reorder
            : null;
    if (severity == null) continue;
    final item = AttentionItem(
      text: _restockText(row),
      severity: severity,
      target: AttentionTarget.restock,
    );
    (severity == AttentionSeverity.urgent ? urgent : reorder).add(item);
  }

  final items = <AttentionItem>[...urgent, ...reorder];
  if (linesWithoutHpp > 0) {
    items.add(AttentionItem(
      text: 'HPP $linesWithoutHpp baris belum lengkap',
      severity: AttentionSeverity.info,
      target: AttentionTarget.sales,
    ));
  }
  return items.length <= max ? items : items.sublist(0, max);
}

/// `Susu UHT · 2 hari · beli 12 L`. Bagian hari dan jumlah hilang bila datanya
/// tidak ada, bukan diisi angka karangan.
String _restockText(Map<String, dynamic> row) {
  final name = row['name']?.toString() ?? 'Bahan';
  final parts = <String>[name];
  final coverDays = (row['coverDays'] as num?)?.toDouble();
  if (coverDays != null) parts.add('${_count(coverDays)} hari');
  final quantity = restockQuantity(row);
  if (quantity != null) parts.add('beli $quantity');
  return parts.join(' · ');
}

/// Jumlah saran dalam satuan tampilan: ml → L, g → kg, biji tetap.
String? restockQuantity(Map<String, dynamic> row) {
  final value = (row['suggestedQuantity'] as num?)?.toDouble();
  if (value == null || value <= 0) return null;
  switch (row['baseUnit']?.toString()) {
    case 'MILLILITER':
      return '${_count(value / 1000)} L';
    case 'GRAM':
      return '${_count(value / 1000)} kg';
    case 'EACH':
      return '${value.ceil()} pcs';
    default:
      return _count(value);
  }
}

/// Bilangan bulat tanpa desimal, selain itu satu desimal dengan koma.
String _count(double value) {
  if ((value - value.roundToDouble()).abs() < 0.05) {
    return value.round().toString();
  }
  return value.toStringAsFixed(1).replaceAll('.', ',');
}
