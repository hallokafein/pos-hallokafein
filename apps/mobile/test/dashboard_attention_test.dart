import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_attention.dart';
import 'package:hallo_kafein_pos/features/pos/dashboard_attention_card.dart';

const _susu = {
  'name': 'Susu UHT',
  'baseUnit': 'MILLILITER',
  'status': 'URGENT',
  'coverDays': 2.0,
  'suggestedQuantity': 12000.0,
};

const _gula = {
  'name': 'Gula',
  'baseUnit': 'GRAM',
  'status': 'REORDER',
  'coverDays': 5.0,
  'suggestedQuantity': 8000.0,
};

void main() {
  group('buildAttentionItems', () {
    test('builds the three fixture rows in order', () {
      final items = buildAttentionItems(
        restockSuggestions: const [_susu, _gula],
        linesWithoutHpp: 3,
      );

      expect(items.map((item) => item.text).toList(), [
        'Susu UHT · 2 hari · beli 12 L',
        'Gula · 5 hari · beli 8 kg',
        'HPP 3 baris belum lengkap',
      ]);
      expect(items.map((item) => item.severity).toList(), [
        AttentionSeverity.urgent,
        AttentionSeverity.reorder,
        AttentionSeverity.info,
      ]);
      expect(items.map((item) => item.target).toList(), [
        AttentionTarget.restock,
        AttentionTarget.restock,
        AttentionTarget.sales,
      ]);
    });

    test('names the tab to open for each target', () {
      expect(attentionTabLabel(AttentionTarget.restock), 'Bahan Baku');
      expect(attentionTabLabel(AttentionTarget.sales), 'Penjualan');
      expect(attentionTabLabel(AttentionTarget.none), '');
    });

    test('puts URGENT first even when the API lists it later', () {
      final items = buildAttentionItems(
        restockSuggestions: const [_gula, _susu],
        linesWithoutHpp: 0,
      );

      expect(items.first.text, startsWith('Susu UHT'));
      expect(items.last.text, startsWith('Gula'));
      expect(items, hasLength(2));
    });

    test('keeps at most five rows', () {
      final items = buildAttentionItems(
        restockSuggestions: [
          for (var index = 0; index < 7; index++)
            {
              'name': 'Bahan $index',
              'baseUnit': 'EACH',
              'status': 'URGENT',
              'coverDays': 1.0,
              'suggestedQuantity': 3.0,
            },
        ],
        linesWithoutHpp: 2,
      );

      expect(items, hasLength(attentionMaxRows));
      expect(items.last.text, 'Bahan 4 · 1 hari · beli 3 pcs');
    });

    test('is empty when nothing needs attention', () {
      expect(
        buildAttentionItems(restockSuggestions: const [], linesWithoutHpp: 0),
        isEmpty,
      );
    });

    test('skips rows without URGENT or REORDER status', () {
      final items = buildAttentionItems(
        restockSuggestions: const [
          {'name': 'Biji house', 'status': 'OK', 'suggestedQuantity': 0},
        ],
        linesWithoutHpp: 0,
      );

      expect(items, isEmpty);
    });

    test('leaves out the day count when cover days are unknown', () {
      final items = buildAttentionItems(
        restockSuggestions: const [
          {
            'name': 'Matcha',
            'baseUnit': 'GRAM',
            'status': 'URGENT',
            'suggestedQuantity': 1500.0,
          },
        ],
        linesWithoutHpp: 0,
      );

      expect(items.single.text, 'Matcha · beli 1,5 kg');
    });
  });

  group('AttentionCard', () {
    Future<void> pump(WidgetTester tester, List<AttentionItem> items) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: AttentionCard(items: items)),
      ));
    }

    testWidgets('shows every row and the count', (tester) async {
      final items = buildAttentionItems(
        restockSuggestions: const [_susu, _gula],
        linesWithoutHpp: 3,
      );
      await pump(tester, items);

      expect(find.text('Perlu perhatian'), findsOneWidget);
      expect(find.text('(3)'), findsOneWidget);
      expect(find.text('Susu UHT · 2 hari · beli 12 L'), findsOneWidget);
      expect(find.text('Gula · 5 hari · beli 8 kg'), findsOneWidget);
      expect(find.text('HPP 3 baris belum lengkap'), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-attention-empty')),
          findsNothing);
    });

    testWidgets('opens the restock tab from a stock row and the sales tab from HPP',
        (tester) async {
      final items = buildAttentionItems(
        restockSuggestions: const [_susu, _gula],
        linesWithoutHpp: 3,
      );
      final opened = <AttentionTarget>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AttentionCard(items: items, onOpen: opened.add),
        ),
      ));

      await tester.tap(find.text('Susu UHT · 2 hari · beli 12 L'));
      await tester.pump();
      await tester.tap(find.text('Gula · 5 hari · beli 8 kg'));
      await tester.pump();
      await tester.tap(find.text('HPP 3 baris belum lengkap'));
      await tester.pump();

      expect(opened, [
        AttentionTarget.restock,
        AttentionTarget.restock,
        AttentionTarget.sales,
      ]);
    });

    testWidgets('shows one quiet line when there is nothing urgent',
        (tester) async {
      await pump(tester, const []);

      expect(find.text('Tidak ada yang mendesak'), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-attention-count')),
          findsNothing);
    });
  });
}
