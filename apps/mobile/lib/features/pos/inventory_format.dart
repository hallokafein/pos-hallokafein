// Format angka bahan yang dipakai beberapa layar inventori.

double inventoryNumber(Object? value) => value is num
    ? value.toDouble()
    : double.tryParse(value?.toString() ?? '') ?? 0;

String inventoryUnitLabel(Object? unit) => switch (unit) {
      'GRAM' => 'g',
      'MILLILITER' => 'ml',
      'EACH' => 'pcs',
      _ => unit?.toString() ?? '',
    };

/// Angka tanpa nol ekor di belakang koma, maksimal [fractionDigits] desimal.
String inventoryQuantity(Object? value, {int fractionDigits = 3}) {
  final amount = inventoryNumber(value);
  if (amount == amount.roundToDouble()) return amount.toStringAsFixed(0);
  return amount
      .toStringAsFixed(fractionDigits)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}
