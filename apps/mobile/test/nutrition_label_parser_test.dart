import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/nutrition_label_parser.dart';

void main() {
  group('NutritionLabelParser', () {
    test('per100_ml: reads a per-100 ml label', () {
      final draft = NutritionLabelParser.parse([
        'INFORMASI NILAI GIZI',
        'Takaran per sajian',
        'per 100 ml',
        'Energi 60 kkal',
        'Gula 5 g',
      ]);

      expect(draft.status, NutritionDraftStatus.ok);
      expect(draft.takaranSaji, '100 ml');
      expect(draft.gula, '5 g');
    });

    test('per_sajian_sachet: uses the serving row', () {
      final draft = NutritionLabelParser.parse([
        'Takaran saji 20 g',
        'Energi 90 kkal',
        'Gula 12 g',
      ]);

      expect(draft.status, NutritionDraftStatus.ok);
      expect(draft.takaranSaji, '20 g');
      expect(draft.gula, '12 g');
    });

    test('dual_column: prefers the per-serving column', () {
      final draft = NutritionLabelParser.parse([
        'Takaran saji 20 g',
        'per 100 g',
        'Gula 50 g 12 g',
      ]);

      expect(draft.status, NutritionDraftStatus.ok);
      expect(draft.takaranSaji, '20 g');
      expect(draft.gula, '12 g');
    });

    test('upper_bound: keeps an upper bound out of the draft', () {
      final draft = NutritionLabelParser.parse([
        'Takaran saji 250 ml',
        'Gula tidak lebih dari 10 g',
      ]);

      expect(draft.status, NutritionDraftStatus.ambiguous);
      expect(draft.takaranSaji, '250 ml');
      expect(draft.gula, isNull);
      expect(draft.warnings, contains('gula: nilai batas atas'));
    });

    test('zero_sugar: an explicit zero is a real value', () {
      final draft = NutritionLabelParser.parse([
        'Takaran saji 100 ml',
        'Gula 0 g',
      ]);

      expect(draft.status, NutritionDraftStatus.ok);
      expect(draft.gula, '0 g');
    });

    test('no_basis: refuses both fields without a serving basis', () {
      final draft = NutritionLabelParser.parse([
        'Energi 120 kkal',
        'Gula 8 g',
      ]);

      expect(draft.status, NutritionDraftStatus.ambiguous);
      expect(draft.takaranSaji, isNull);
      expect(draft.gula, isNull);
      expect(draft.warnings, contains('basis penyajian tidak terbaca'));
    });

    test('decimal_comma: reads 0,5 g as 0.5 g', () {
      final draft = NutritionLabelParser.parse([
        'Takaran saji 100 ml',
        'Gula 0,5 g',
      ]);

      expect(draft.status, NutritionDraftStatus.ok);
      expect(draft.gula, '0.5 g');
    });

    test('thousand_separator: reads 1,000 mg as 1 g', () {
      final draft = NutritionLabelParser.parse([
        'Takaran saji 10 g',
        'Gula 1,000 mg',
      ]);

      expect(draft.status, NutritionDraftStatus.ok);
      expect(draft.gula, '1 g');
    });

    test('blur_noise: text without nutrition rows is missing', () {
      final draft = NutritionLabelParser.parse([
        'SUSU UHT',
        'Isi bersih 250 ml',
        'Simpan di tempat sejuk',
      ]);

      expect(draft.status, NutritionDraftStatus.missing);
      expect(draft.takaranSaji, isNull);
      expect(draft.gula, isNull);
    });

    test('partial: fills what it can when sugar is absent', () {
      final draft = NutritionLabelParser.parse([
        'Takaran saji 100 ml',
        'Energi 50 kkal',
      ]);

      expect(draft.status, NutritionDraftStatus.partial);
      expect(draft.takaranSaji, '100 ml');
      expect(draft.gula, isNull);
    });

    test('joins wrapped rows and reads a serving value on the next line', () {
      final draft = NutritionLabelParser.parse([
        'Takaran saji',
        '100 ml',
        'Gula 12',
        'g',
      ]);

      expect(draft.status, NutritionDraftStatus.ok);
      expect(draft.takaranSaji, '100 ml');
      expect(draft.gula, '12 g');
    });

    test('ignores a servings-per-package row that has no unit', () {
      final draft = NutritionLabelParser.parse([
        'Sajian per kemasan: 4',
        'Takaran saji 250 ml',
        'Gula 6 g',
      ]);

      expect(draft.takaranSaji, '250 ml');
      expect(draft.gula, '6 g');
      expect(draft.status, NutritionDraftStatus.ok);
    });
  });
}
