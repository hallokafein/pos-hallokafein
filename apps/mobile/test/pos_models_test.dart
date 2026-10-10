import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/pos_models.dart';

void main() {
  group('CartLine', () {
    const base = Product(
      id: 'latte',
      name: 'Latte',
      category: 'Kopi',
      description: 'Milk and espresso',
      price: 28000,
      accent: 0xff315b49,
      modifierGroups: [],
    );

    test('adds modifier prices using integer rupiah', () {
      const line = CartLine(
        id: 'latte:oat',
        product: base,
        options: [
          ModifierOption(id: 'oat', name: 'Oat milk', priceAdjustment: 8000),
          ModifierOption(id: 'shot', name: 'Extra shot', priceAdjustment: 9000),
        ],
        quantity: 2,
      );

      expect(line.unitPrice, 45000);
      expect(line.lineTotal, 90000);
      expect(formatRupiah(line.lineTotal), 'Rp90.000');
    });
  });

  test('calculates recipe HPP from package unit costs and per-portion amounts',
      () {
    const ingredients = [
      Ingredient(
        id: 'beans',
        name: 'Biji kopi',
        packageQuantity: 1000,
        packagePrice: 85000,
        unit: 'g',
      ),
      Ingredient(
        id: 'milk',
        name: 'Susu segar',
        packageQuantity: 1000,
        packagePrice: 25000,
        unit: 'ml',
      ),
    ];
    const recipe = [
      RecipeLine(productId: 'aren-latte', ingredientId: 'beans', quantity: 18),
      RecipeLine(productId: 'aren-latte', ingredientId: 'milk', quantity: 150),
    ];

    expect(ingredients.first.costPerUnit, 85);
    expect(calculateRecipeHpp(recipeLines: recipe, ingredients: ingredients),
        5280);
    expect(
      recipeCostBreakdown(recipeLines: recipe, ingredients: ingredients)
          .lines
          .map((line) => line.cost)
          .toList(),
      [1530, 3750],
    );
    expect(roundIngredientCost(85, 18.5), 1573);
    final incompleteRecipe = recipeCostBreakdown(
      recipeLines: const [
        RecipeLine(
            productId: 'aren-latte', ingredientId: 'unknown', quantity: 10),
      ],
      ingredients: ingredients,
    );
    expect(incompleteRecipe.isComplete, isFalse);
    expect(incompleteRecipe.missingIngredientCount, 1);

    final excessiveRecipe = recipeCostBreakdown(
      recipeLines: const [
        RecipeLine(
            productId: 'aren-latte', ingredientId: 'beans', quantity: 1001),
      ],
      ingredients: ingredients,
    );
    expect(excessiveRecipe.isComplete, isFalse);
    expect(excessiveRecipe.missingIngredientCount, 1);
  });

  test('recommends a sale price from gross margin, not markup', () {
    expect(
      recommendedSalePrice(hpp: 8000, targetMarginPercent: 60),
      20000,
    );
    expect(
      recommendedSalePrice(hpp: 8000, targetMarginPercent: 0),
      8000,
    );
    expect(
      recommendedSalePrice(hpp: 8000, targetMarginPercent: 100),
      isNull,
    );
  });

  test('calculates tax on subtotal without adding a service charge', () {
    final bill = PosBillBreakdown.fromSubtotal(42000);

    expect(bill.subtotal, 42000);
    expect(bill.discount, 0);
    expect(bill.tax, 4620);
    expect(bill.total, 46620);
  });

  test('rounds tax to the nearest whole rupiah', () {
    final bill = PosBillBreakdown.fromSubtotal(101);

    expect(bill.tax, 11);
    expect(bill.total, 112);
  });

  test('formats rupiah input with dots and parses it back to whole rupiah', () {
    expect(formatRupiahInput('1000000'), '1.000.000');
    expect(parseRupiahInput('1.000.000'), 1000000);
    expect(formatRupiahInput('00025000'), '25.000');
    expect(parseRupiahInput(''), isNull);
  });

  test('order snapshots survive JSON serialization', () {
    final order = PosOrder(
      id: 'HK-DEMO-1',
      createdAt: DateTime.utc(2026, 10, 1, 10),
      lines: const [
        OrderLineSnapshot(
          productId: 'latte',
          name: 'Latte',
          quantity: 1,
          unitPrice: 36000,
          total: 36000,
          options: ['Dingin', 'Oat milk'],
        ),
      ],
      total: 41958,
      subtotal: 36000,
      discount: 0,
      serviceCharge: 1800,
      tax: 4158,
      paymentMethod: PaymentMethod.cash,
      fulfillmentStatus: FulfillmentStatus.processing,
      syncStatus: SyncStatus.pending,
      amountReceived: 50000,
      change: 8042,
    );

    final restored = PosOrder.decode(order.encode());

    expect(restored.id, order.id);
    expect(restored.lines.single.options, ['Dingin', 'Oat milk']);
    expect(restored.paymentMethod, PaymentMethod.cash);
    expect(restored.amountReceived, 50000);
    expect(restored.change, 8042);
    expect(
        restored.total,
        restored.subtotalAmount -
            restored.discount +
            restored.serviceCharge +
            restored.tax);
    expect(restored.subtotalAmount, 36000);
    expect(restored.serviceCharge, 1800);
    expect(restored.tax, 4158);
  });
}
