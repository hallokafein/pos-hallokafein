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

    test('size price is base menu price plus size HPP without margin', () {
      // Base price already carries the recipe margin; the Large adjustment is
      // only the HPP of the size's own ingredients (Rp14.278 here).
      const large = MenuSizeVariant(
        id: 'large',
        name: 'Large',
        hpp: 14278,
        priceAdjustment: 14278,
      );
      const line = CartLine(
        id: 'latte:large',
        product: base,
        sizeVariant: large,
        options: [],
        quantity: 1,
      );

      expect(line.unitPrice, base.price + 14278);
      expect(line.unitPrice, 42278);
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

  test('reads server stock shortages onto the catalog product', () {
    final product = Product.fromCatalogJson({
      'id': 'espresso',
      'name': 'Espresso',
      'price': 18000,
      'active': true,
      'stockShortages': [
        {
          'inventoryItemId': 'coffee',
          'name': 'Kopi',
          'baseUnit': 'g',
          'availableQuantity': 10,
          'requiredQuantity': 18,
        },
      ],
    });

    expect(product.hasStockShortage, isTrue);
    expect(product.stockShortages.single.name, 'Kopi');
    expect(product.stockShortages.single.availableQuantity, 10);

    final serverProduct = Product.fromServerJson({
      'id': 'espresso',
      'name': 'Espresso',
      'price': 18000,
      'active': true,
      'stockShortages': [
        {
          'name': 'Kopi',
          'baseUnit': 'g',
          'availableQuantity': 10,
          'requiredQuantity': 18,
        },
      ],
    });
    expect(serverProduct.hasStockShortage, isTrue);
    expect(serverProduct.stockShortages.single.requiredQuantity, 18);

    final cached = Product.fromServerJson(
        Map<String, dynamic>.from(serverProduct.toServerCacheJson()));
    expect(cached.stockShortages.single.name, 'Kopi');
  });

  test('explains a 409 stock conflict in Indonesian with a restock prompt', () {
    expect(
      stockConflictMessage({
        'message': 'Insufficient stock for Kopi: 10 available, 18 required',
      }),
      allOf(contains('Kopi'), contains('Beli bahan dulu')),
    );
    expect(
      stockConflictMessage({'message': 'Order is already completed'}),
      'Order is already completed',
    );
  });

  test('calculates tax on subtotal without adding a service charge', () {
    final bill = PosBillBreakdown.fromSubtotal(42000);

    expect(bill.subtotal, 42000);
    expect(bill.discount, 0);
    expect(bill.tax, 4620);
    expect(bill.rawTotal, 46620);
    expect(bill.roundingAdjustment, 380);
    expect(bill.total, 47000);
  });

  test('rounds the final payable total half-up to the nearest thousand', () {
    final belowHalf = PosBillBreakdown.fromSubtotal(18378);
    final rawTie = PosBillBreakdown.fromSubtotal(18468, serviceCharge: 1);
    final aboveHalf = PosBillBreakdown.fromSubtotal(18604);
    final exactThousand = PosBillBreakdown.fromSubtotal(18018);

    expect(belowHalf.rawTotal, 20400);
    expect(belowHalf.roundingAdjustment, -400);
    expect(belowHalf.total, 20000);
    expect(rawTie.rawTotal, 20500);
    expect(rawTie.roundingAdjustment, 500);
    expect(rawTie.total, 21000);
    expect(aboveHalf.rawTotal, 20650);
    expect(aboveHalf.roundingAdjustment, 350);
    expect(aboveHalf.total, 21000);
    expect(exactThousand.rawTotal, 20000);
    expect(exactThousand.roundingAdjustment, 0);
    expect(exactThousand.total, 20000);
  });

  test('validates discount quotes against the same rounding policy', () {
    final quote = PosBillBreakdown.fromQuote(
      subtotal: 18604,
      discount: 0,
      serviceCharge: 0,
      tax: 2046,
      roundingAdjustment: 350,
      total: 21000,
    );
    expect(quote.total, 21000);
    expect(
      () => PosBillBreakdown.fromQuote(
        subtotal: 18604,
        discount: 0,
        serviceCharge: 0,
        tax: 2046,
        roundingAdjustment: 0,
        total: 20650,
      ),
      throwsFormatException,
    );
  });

  test('rounds tax to the nearest whole rupiah', () {
    final bill = PosBillBreakdown.fromSubtotal(101);

    expect(bill.tax, 11);
    expect(bill.rawTotal, 112);
    expect(bill.roundingAdjustment, -112);
    expect(bill.total, 0);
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
      total: 42000,
      subtotal: 36000,
      discount: 0,
      serviceCharge: 1800,
      tax: 4158,
      roundingAdjustment: 42,
      paymentMethod: PaymentMethod.cash,
      fulfillmentStatus: FulfillmentStatus.processing,
      syncStatus: SyncStatus.pending,
      amountReceived: 50000,
      change: 8000,
    );

    final restored = PosOrder.decode(order.encode());

    expect(restored.id, order.id);
    expect(restored.lines.single.options, ['Dingin', 'Oat milk']);
    expect(restored.paymentMethod, PaymentMethod.cash);
    expect(restored.amountReceived, 50000);
    expect(restored.change, 8000);
    expect(
        restored.total,
        restored.subtotalAmount -
            restored.discount +
            restored.serviceCharge +
            restored.tax +
            restored.roundingAdjustment);
    expect(restored.subtotalAmount, 36000);
    expect(restored.serviceCharge, 1800);
    expect(restored.tax, 4158);
    expect(restored.roundingAdjustment, 42);
    expect(
      PosOrder.fromJson({
        ...order.toJson()..remove('roundingAdjustment'),
      }).roundingAdjustment,
      0,
    );
  });
}
