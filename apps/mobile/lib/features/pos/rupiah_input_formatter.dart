import 'package:flutter/services.dart';

import 'pos_models.dart';

class RupiahInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digitsBeforeCaret = newValue.text
        .substring(
            0, newValue.selection.extentOffset.clamp(0, newValue.text.length))
        .replaceAll(RegExp(r'\D'), '')
        .length;
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final formatted = formatRupiahInput(digits);
    final caret = _offsetAfterDigits(formatted, digitsBeforeCaret);

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: caret),
      composing: TextRange.empty,
    );
  }

  int _offsetAfterDigits(String text, int digitCount) {
    if (digitCount == 0) return 0;
    var seen = 0;
    for (var index = 0; index < text.length; index++) {
      if (RegExp(r'\d').hasMatch(text[index])) {
        seen++;
        if (seen == digitCount) return index + 1;
      }
    }
    return text.length;
  }
}
