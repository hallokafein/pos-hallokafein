import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/rupiah_input_formatter.dart';

void main() {
  final formatter = RupiahInputFormatter();

  test('inserts thousand separators while typing digits', () {
    final result = formatter.formatEditUpdate(
      const TextEditingValue(
          text: '1000', selection: TextSelection.collapsed(offset: 4)),
      const TextEditingValue(
          text: '10000', selection: TextSelection.collapsed(offset: 5)),
    );

    expect(result.text, '10.000');
    expect(result.selection.extentOffset, result.text.length);
  });

  test('accepts pasted dot-grouped values and normalizes the caret', () {
    final result = formatter.formatEditUpdate(
      const TextEditingValue(),
      const TextEditingValue(
          text: '1.000.000', selection: TextSelection.collapsed(offset: 9)),
    );

    expect(result.text, '1.000.000');
    expect(result.selection.extentOffset, result.text.length);
  });
}
