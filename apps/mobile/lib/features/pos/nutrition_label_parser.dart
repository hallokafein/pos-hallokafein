/// Reads the two nutrition fields the inventory form needs out of raw OCR
/// lines from a packaging nutrition table (takaran saji and gula).
///
/// The parser never guesses: an unknown serving basis or an upper-bound sugar
/// value leaves the field empty and reports why in [NutritionDraft.warnings].
/// See `docs/superpowers/specs/2026-12-06-prefill-nutrisi-ocr-design.md` §3.
enum NutritionDraftStatus { ok, partial, ambiguous, missing }

class NutritionDraft {
  const NutritionDraft({
    required this.status,
    this.takaranSaji,
    this.gula,
    this.warnings = const [],
  });

  final NutritionDraftStatus status;
  final String? takaranSaji;
  final String? gula;
  final List<String> warnings;
}

class NutritionLabelParser {
  static final _quantity = RegExp(
    r'(\d+(?:\.\d+)?)\s*(mg|gram|gr|ml|g|l)\b',
    caseSensitive: false,
  );
  static final _quantityOnly = RegExp(
    r'^[\s(]*(\d+(?:\.\d+)?)\s*(mg|gram|gr|ml|g|l)\)?[\s]*$',
    caseSensitive: false,
  );
  static final _serving = RegExp(
    r'takaran\s*saji|ukuran\s*saji|per\s*sajian|\bsajian\b',
    caseSensitive: false,
  );
  static final _per100 = RegExp(r'per\s*100\s*(g|ml)\b', caseSensitive: false);
  static final _sugar = RegExp(r'\bgula\b|\bsugar\b', caseSensitive: false);
  static final _upperBound = RegExp(r'tidak lebih dari|kurang dari|<|≤');
  static final _leadingSeparator = RegExp(r'^[\s:=–-]+');

  static NutritionDraft parse(List<String> lines) {
    final rows = _normalize(lines);
    final warnings = <String>[];
    var per100Unit = '';
    String? servingValue;
    String? sugarRow;

    for (var index = 0; index < rows.length; index++) {
      final row = rows[index];
      final lower = row.toLowerCase();

      final per100 = _per100.firstMatch(lower);
      if (per100 != null) {
        per100Unit = _unit(per100.group(1)!);
        continue;
      }

      final serving = _serving.firstMatch(lower);
      if (serving != null && servingValue == null) {
        if (_quantity.hasMatch(lower)) {
          servingValue = _servingValue(row, serving.end);
        } else if (index + 1 < rows.length &&
            _quantityOnly.hasMatch(rows[index + 1])) {
          servingValue = rows[index + 1].trim();
        }
      }

      sugarRow ??= _sugar.hasMatch(lower) ? row : null;
    }

    final takaranSaji =
        servingValue ?? (per100Unit.isEmpty ? null : '100 $per100Unit');

    if (sugarRow == null && takaranSaji == null) {
      return const NutritionDraft(status: NutritionDraftStatus.missing);
    }
    if (takaranSaji == null) {
      return const NutritionDraft(
        status: NutritionDraftStatus.ambiguous,
        warnings: ['basis penyajian tidak terbaca'],
      );
    }

    final gula = _sugarValue(
      sugarRow,
      dualColumn: servingValue != null && per100Unit.isNotEmpty,
      warnings: warnings,
    );
    if (gula != null) {
      return NutritionDraft(
        status: NutritionDraftStatus.ok,
        takaranSaji: takaranSaji,
        gula: gula,
      );
    }
    return NutritionDraft(
      status: warnings.isEmpty
          ? NutritionDraftStatus.partial
          : NutritionDraftStatus.ambiguous,
      takaranSaji: takaranSaji,
      warnings: warnings,
    );
  }

  /// Joins wrapped rows, then normalises thousands and decimal separators.
  static List<String> _normalize(List<String> lines) {
    final rows = <String>[];
    for (final raw in lines) {
      final row = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (row.isEmpty) continue;
      // Only fragment rows join their predecessor; a lowercase row that carries
      // a quantity ("per 100 g") is its own table header.
      if (rows.isNotEmpty &&
          !_quantity.hasMatch(row) &&
          !RegExp(r'^[A-Z0-9]').hasMatch(row)) {
        rows[rows.length - 1] = '${rows.last} $row';
        continue;
      }
      rows.add(row);
    }
    return rows.map(_normalizeDigits).toList();
  }

  static String _normalizeDigits(String row) {
    // 1,000 mg is one thousand milligrams, not 1.000 mg.
    var text = row.replaceAll(RegExp(r'(?<=\d),(?=\d{3}(?![0-9]))'), '');
    text = text.replaceAll(RegExp(r'(?<=\d),(?=\d{1,2}(?![0-9]))'), '.');
    return text.replaceAll(RegExp(r'(?<=\d)[Oo](?=\d)'), '0');
  }

  static String _unit(String raw) {
    final unit = raw.toLowerCase();
    return unit == 'ml' || unit == 'l' ? unit : 'g';
  }

  static String _servingValue(String row, int keywordEnd) {
    final rest = row
        .substring(keywordEnd)
        .replaceFirst(_leadingSeparator, '')
        .replaceFirst(RegExp(r'^\(\s*'), '')
        .replaceFirst(RegExp(r'\s*\)$'), '')
        .trim();
    if (RegExp(r'\d').hasMatch(rest)) return rest;
    return _quantity.firstMatch(row)!.group(0)!.trim();
  }

  static String? _sugarValue(
    String? row, {
    required bool dualColumn,
    required List<String> warnings,
  }) {
    if (row == null) return null;
    if (_upperBound.hasMatch(row)) {
      warnings.add('gula: nilai batas atas');
      return null;
    }
    final matches = _quantity.allMatches(row).toList();
    if (matches.isEmpty) {
      warnings.add('gula: nilai tidak terbaca');
      return null;
    }
    // A dual-column table lists per-100 first and per-serving second.
    final picked = dualColumn ? matches.last : matches.first;
    final value = double.parse(picked.group(1)!);
    switch (picked.group(2)!.toLowerCase()) {
      case 'mg':
        return _formatGram(value / 1000);
      case 'g' || 'gr' || 'gram':
        return _formatGram(value);
      default:
        warnings.add('gula: satuan tidak dikenal');
        return null;
    }
  }

  static String _formatGram(double value) {
    if (value == value.roundToDouble()) return '${value.toStringAsFixed(0)} g';
    return '${value.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')} g';
  }
}
