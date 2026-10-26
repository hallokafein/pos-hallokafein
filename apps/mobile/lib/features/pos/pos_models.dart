import 'dart:convert';

enum PaymentMethod { cash, qris }

enum FulfillmentStatus { processing, completed }

enum SyncStatus { pending, synced, failed }

class ModifierOption {
  const ModifierOption({
    required this.id,
    required this.name,
    this.priceAdjustment = 0,
    this.priceAdjustmentOverride,
  });

  final String id;
  final String name;
  final int priceAdjustment;
  final int? priceAdjustmentOverride;

  factory ModifierOption.fromJson(Map<String, dynamic> json) => ModifierOption(
        id: json['id'] as String,
        name: json['name'] as String,
        priceAdjustment: json['priceAdjustment'] as int? ?? 0,
        priceAdjustmentOverride: json['priceAdjustmentOverride'] as int?,
      );
}

class ModifierGroup {
  const ModifierGroup({
    required this.id,
    required this.title,
    required this.options,
    this.required = false,
    this.minSelections,
    this.maxSelections = 1,
  });

  final String id;
  final String title;
  final List<ModifierOption> options;
  final bool required;
  final int? minSelections;
  final int maxSelections;

  int get minimumSelections => minSelections ?? (required ? 1 : 0);

  factory ModifierGroup.fromJson(Map<String, dynamic> json) => ModifierGroup(
        id: json['id'] as String,
        title: json['title'] as String,
        required: json['required'] as bool? ?? false,
        minSelections: json['minSelections'] as int?,
        maxSelections: json['maxSelections'] as int? ?? 1,
        options: (json['options'] as List<dynamic>)
            .map((option) =>
                ModifierOption.fromJson(option as Map<String, dynamic>))
            .toList(growable: false),
      );
}

class MenuSizeVariant {
  const MenuSizeVariant({
    required this.id,
    required this.name,
    required this.hpp,
    this.priceAdjustment = 0,
  });

  final String id;
  final String name;
  final int hpp;
  final int priceAdjustment;

  factory MenuSizeVariant.fromJson(Map<String, dynamic> json) =>
      MenuSizeVariant(
        id: json['id'] as String,
        name: json['name'] as String,
        hpp: (json['hpp'] as num?)?.round() ?? 0,
        priceAdjustment: (json['priceAdjustment'] as num?)?.round() ?? 0,
      );
}

/// Turns a 409 response from order checkout into a message the cashier can act
/// on. Stock shortages are recognised by the server's English wording and shown
/// in Indonesian with a restock prompt; other conflicts keep the server text.
String stockConflictMessage(Object? responseData) {
  final message = responseData is Map && responseData['message'] is String
      ? responseData['message'] as String
      : null;
  if (message == null || message.isEmpty) {
    return 'Stok tidak mencukupi atau harga berubah. Keranjang tetap aman.';
  }
  final match =
      RegExp(r'Insufficient (?:available )?stock for ([^:]+?)[:.]?(?:\s|$)')
          .firstMatch(message);
  if (match != null) {
    return 'Stok ${match.group(1)} tidak cukup untuk pesanan ini. Restock dulu, lalu coba lagi. Keranjang tetap aman.';
  }
  return message;
}

class StockShortage {
  const StockShortage({
    required this.name,
    required this.baseUnit,
    required this.availableQuantity,
    required this.requiredQuantity,
  });

  final String name;
  final String baseUnit;
  final double availableQuantity;
  final double requiredQuantity;

  factory StockShortage.fromJson(Map<String, dynamic> json) => StockShortage(
        name: json['name'] as String,
        baseUnit: json['baseUnit'] as String,
        availableQuantity: (json['availableQuantity'] as num).toDouble(),
        requiredQuantity: (json['requiredQuantity'] as num).toDouble(),
      );

  Map<String, Object?> toJson() => {
        'name': name,
        'baseUnit': baseUnit,
        'availableQuantity': availableQuantity,
        'requiredQuantity': requiredQuantity,
      };
}

class Product {
  const Product({
    required this.id,
    required this.name,
    required this.category,
    required this.description,
    required this.price,
    required this.accent,
    required this.modifierGroups,
    this.available = true,
    this.stockLabel = 'Tersedia',
    this.featured = false,
    this.hpp,
    this.targetMarginPercent = 60,
    this.manualHpp,
    this.sizeVariants = const [],
    this.stockShortages = const [],
    this.maxServings,
  });

  final String id;
  final String name;
  final String category;
  final String description;
  final int price;
  final int accent;
  final List<ModifierGroup> modifierGroups;
  final bool available;
  final String stockLabel;
  final bool featured;
  final int? hpp;
  final int targetMarginPercent;
  final int? manualHpp;
  final List<MenuSizeVariant> sizeVariants;

  /// Ingredients that cannot cover one serving, as reported by the server.
  /// Empty for demo menus and for items whose stock is sufficient.
  final List<StockShortage> stockShortages;

  /// Full servings the tightest ingredient can still cover. Null when the item
  /// has no tracked recipe.
  final int? maxServings;

  bool get hasStockShortage => stockShortages.isNotEmpty;

  factory Product.fromCatalogJson(Map<String, dynamic> json) => Product(
        id: json['id'] as String,
        name: json['name'] as String,
        category: json['category'] as String? ?? 'Menu',
        description: json['description'] as String? ?? '',
        price: json['price'] as int,
        accent: json['accent'] as int? ?? 0xffb8865a,
        available: json['active'] as bool,
        maxServings: json['maxServings'] as int?,
        targetMarginPercent: json['targetMarginPercent'] as int? ?? 60,
        manualHpp: json['manualHpp'] as int?,
        modifierGroups: (json['modifierGroups'] as List<dynamic>? ?? const [])
            .map((group) =>
                ModifierGroup.fromJson(group as Map<String, dynamic>))
            .toList(growable: false),
        sizeVariants: (json['sizeVariants'] as List<dynamic>? ?? const [])
            .map((variant) =>
                MenuSizeVariant.fromJson(variant as Map<String, dynamic>))
            .toList(growable: false),
        stockShortages: (json['stockShortages'] as List<dynamic>? ?? const [])
            .map((row) => StockShortage.fromJson(row as Map<String, dynamic>))
            .toList(growable: false),
      );

  Map<String, Object?> toServerCacheJson() => {
        ...toMenuJson(),
        'id': id,
        'active': available,
        'stockShortages': [for (final s in stockShortages) s.toJson()],
        'maxServings': maxServings,
      };

  Map<String, Object?> toMenuJson() => {
        'code': id,
        'name': name,
        'category': category,
        'description': description,
        'price': price,
        'accent': accent,
        'targetMarginPercent': targetMarginPercent,
        'manualHpp': manualHpp,
        'sizeVariants': sizeVariants
            .map((variant) => {
                  'id': variant.id,
                  'name': variant.name,
                  'hpp': variant.hpp,
                })
            .toList(growable: false),
        'modifierGroups': modifierGroups
            .map((group) => {
                  'id': group.id,
                  'title': group.title,
                  'required': group.required,
                  'maxSelections': group.maxSelections,
                  'options': group.options
                      .map((option) => {
                            'id': option.id,
                            'name': option.name,
                            'priceAdjustment': option.priceAdjustment,
                            if (option.priceAdjustmentOverride != null)
                              'priceAdjustmentOverride':
                                  option.priceAdjustmentOverride,
                          })
                      .toList(growable: false),
                })
            .toList(growable: false),
      };

  factory Product.fromServerJson(Map<String, dynamic> json) => Product(
        id: json['id'] as String,
        name: json['name'] as String,
        category: json['category'] as String? ?? 'Menu',
        description: json['description'] as String? ?? '',
        price: json['price'] as int,
        accent: json['accent'] as int? ?? 0xffb8865a,
        available: json['active'] as bool,
        targetMarginPercent: json['targetMarginPercent'] as int? ?? 60,
        manualHpp: json['manualHpp'] as int?,
        modifierGroups: (json['modifierGroups'] as List<dynamic>? ?? const [])
            .map((group) =>
                ModifierGroup.fromJson(group as Map<String, dynamic>))
            .toList(growable: false),
        sizeVariants: (json['sizeVariants'] as List<dynamic>? ?? const [])
            .map((variant) =>
                MenuSizeVariant.fromJson(variant as Map<String, dynamic>))
            .toList(growable: false),
        stockShortages: (json['stockShortages'] as List<dynamic>? ?? const [])
            .map((row) => StockShortage.fromJson(row as Map<String, dynamic>))
            .toList(growable: false),
      );

  Product copyWith({
    int? price,
    int? hpp,
    int? targetMarginPercent,
    int? manualHpp,
    bool clearManualHpp = false,
    String? name,
    String? category,
    String? description,
    bool? available,
    List<ModifierGroup>? modifierGroups,
    List<MenuSizeVariant>? sizeVariants,
  }) =>
      Product(
        id: id,
        name: name ?? this.name,
        category: category ?? this.category,
        description: description ?? this.description,
        price: price ?? this.price,
        accent: accent,
        modifierGroups: modifierGroups ?? this.modifierGroups,
        available: available ?? this.available,
        stockLabel: stockLabel,
        featured: featured,
        hpp: hpp ?? this.hpp,
        targetMarginPercent: targetMarginPercent ?? this.targetMarginPercent,
        manualHpp: clearManualHpp ? null : (manualHpp ?? this.manualHpp),
        sizeVariants: sizeVariants ?? this.sizeVariants,
      );
}

class Ingredient {
  const Ingredient({
    required this.id,
    required this.name,
    required this.packageQuantity,
    required this.packagePrice,
    required this.unit,
    this.costPerUnitOverride,
  });

  final String id;
  final String name;
  final double packageQuantity;
  final int packagePrice;
  final String unit;

  /// Server inventory cost per base unit. When set, it takes precedence over
  /// [packagePrice] / [packageQuantity] so weighted-average costs with
  /// fractional rupiah values flow into HPP without rounding loss.
  final double? costPerUnitOverride;

  double get costPerUnit =>
      costPerUnitOverride ??
      (packageQuantity <= 0 ? 0 : packagePrice / packageQuantity);
}

class RecipeLine {
  const RecipeLine({
    required this.productId,
    required this.ingredientId,
    required this.quantity,
    this.modifierId = '',
  });

  final String productId;
  final String ingredientId;
  final double quantity;

  /// Modifier variant this line applies to, when the recipe tracks the same
  /// ingredient differently per option (for example milk for a hot variant).
  /// Empty for base recipe lines.
  final String modifierId;

  String get identity => '$ingredientId:$modifierId';
}

class RecipeCostLine {
  const RecipeCostLine({
    required this.ingredient,
    required this.quantity,
    required this.cost,
  });

  final Ingredient ingredient;
  final double quantity;
  final int cost;
}

class RecipeCostBreakdown {
  const RecipeCostBreakdown({
    required this.lines,
    required this.missingIngredientCount,
  });

  final List<RecipeCostLine> lines;
  final int missingIngredientCount;

  bool get isComplete => missingIngredientCount == 0 && lines.isNotEmpty;
}

class MenuPricing {
  const MenuPricing({
    required this.productId,
    required this.hpp,
    required this.targetMarginPercent,
    required this.salePrice,
  });

  final String productId;
  final int hpp;
  final int targetMarginPercent;
  final int salePrice;
}

int roundIngredientCost(double costPerBaseUnit, double quantity) =>
    (costPerBaseUnit * quantity).round();

int calculateRecipeHpp({
  required List<RecipeLine> recipeLines,
  required List<Ingredient> ingredients,
}) {
  final ingredientById = {
    for (final ingredient in ingredients) ingredient.id: ingredient
  };
  return recipeLines.fold(0, (total, line) {
    final ingredient = ingredientById[line.ingredientId];
    if (ingredient == null ||
        line.quantity <= 0 ||
        line.quantity > ingredient.packageQuantity) {
      return total;
    }
    return total + roundIngredientCost(ingredient.costPerUnit, line.quantity);
  });
}

RecipeCostBreakdown recipeCostBreakdown({
  required List<RecipeLine> recipeLines,
  required List<Ingredient> ingredients,
}) {
  final ingredientById = {
    for (final ingredient in ingredients) ingredient.id: ingredient
  };
  final lines = recipeLines
      .where((line) =>
          ingredientById.containsKey(line.ingredientId) &&
          line.quantity > 0 &&
          line.quantity <= ingredientById[line.ingredientId]!.packageQuantity)
      .map((line) {
    final ingredient = ingredientById[line.ingredientId]!;
    return RecipeCostLine(
      ingredient: ingredient,
      quantity: line.quantity,
      cost: roundIngredientCost(ingredient.costPerUnit, line.quantity),
    );
  }).toList(growable: false);
  return RecipeCostBreakdown(
    lines: lines,
    missingIngredientCount: recipeLines.length - lines.length,
  );
}

int? recommendedSalePrice({
  required int hpp,
  required int targetMarginPercent,
}) {
  if (hpp <= 0 || targetMarginPercent < 0 || targetMarginPercent >= 100) {
    return null;
  }
  return (hpp * 100 / (100 - targetMarginPercent)).round();
}

class CartLine {
  const CartLine({
    required this.id,
    required this.product,
    required this.options,
    required this.quantity,
    this.sizeVariant,
  });

  final String id;
  final Product product;
  final List<ModifierOption> options;
  final int quantity;
  final MenuSizeVariant? sizeVariant;

  int get unitPrice =>
      product.price +
      (sizeVariant?.priceAdjustment ?? 0) +
      options.fold(0, (total, option) => total + option.priceAdjustment);
  int get lineTotal => unitPrice * quantity;

  CartLine copyWith({
    Product? product,
    int? quantity,
    List<ModifierOption>? options,
    MenuSizeVariant? sizeVariant,
  }) =>
      CartLine(
        id: id,
        product: product ?? this.product,
        options: options ?? this.options,
        quantity: quantity ?? this.quantity,
        sizeVariant: sizeVariant ?? this.sizeVariant,
      );
}

class PosBillBreakdown {
  const PosBillBreakdown({
    required this.subtotal,
    required this.discount,
    required this.serviceCharge,
    required this.tax,
    required this.rawTotal,
    required this.roundingAdjustment,
    required this.total,
  });

  static const discountPercent = 0;
  static const taxPercent = 11;

  final int subtotal;
  final int discount;
  final int serviceCharge;
  final int tax;
  final int rawTotal;
  final int roundingAdjustment;
  final int total;

  factory PosBillBreakdown.fromSubtotal(
    int subtotal, {
    int discount = 0,
    int serviceCharge = 0,
  }) {
    if (subtotal < 0 || serviceCharge < 0) {
      throw ArgumentError('Order amounts must not be negative');
    }
    final safeDiscount = discount.clamp(0, subtotal);
    final tax = _roundedPercent(subtotal - safeDiscount, taxPercent);
    final rawTotal = subtotal - safeDiscount + serviceCharge + tax;
    final total = ((rawTotal + 500) ~/ 1000) * 1000;
    return PosBillBreakdown(
      subtotal: subtotal,
      discount: safeDiscount,
      serviceCharge: serviceCharge,
      tax: tax,
      rawTotal: rawTotal,
      roundingAdjustment: total - rawTotal,
      total: total,
    );
  }

  factory PosBillBreakdown.fromQuote({
    required int subtotal,
    required int discount,
    required int serviceCharge,
    required int tax,
    required int roundingAdjustment,
    required int total,
  }) {
    final calculated = PosBillBreakdown.fromSubtotal(
      subtotal,
      discount: discount,
      serviceCharge: serviceCharge,
    );
    if (calculated.tax != tax ||
        calculated.roundingAdjustment != roundingAdjustment ||
        calculated.total != total) {
      throw const FormatException(
        'Discount quote amounts do not reconcile with the order policy',
      );
    }
    return calculated;
  }
}

int _roundedPercent(int amount, int percent) => (amount * percent + 50) ~/ 100;

class OrderLineSnapshot {
  const OrderLineSnapshot({
    this.id,
    required this.productId,
    required this.name,
    required this.quantity,
    required this.unitPrice,
    required this.total,
    required this.options,
    this.modifierIds = const [],
    this.sizeVariantId,
    this.categorySnapshot,
    this.hppSnapshot,
  });

  final String? id;
  final String productId;
  final String name;
  final int quantity;
  final int unitPrice;
  final int total;
  final List<String> options;
  final List<String> modifierIds;
  final String? sizeVariantId;
  final String? categorySnapshot;
  final int? hppSnapshot;

  Map<String, Object?> toJson() => {
        if (id != null) 'id': id,
        'productId': productId,
        'name': name,
        'quantity': quantity,
        'unitPrice': unitPrice,
        'total': total,
        'options': options,
        'modifierIds': modifierIds,
        if (sizeVariantId != null) 'sizeVariantId': sizeVariantId,
        if (categorySnapshot != null) 'categorySnapshot': categorySnapshot,
        if (hppSnapshot != null) 'hppSnapshot': hppSnapshot,
      };

  factory OrderLineSnapshot.fromJson(Map<String, dynamic> json) =>
      OrderLineSnapshot(
        id: json['id'] as String?,
        productId: json['productId'] as String,
        name: json['name'] as String,
        quantity: json['quantity'] as int,
        unitPrice: json['unitPrice'] as int,
        total: json['total'] as int,
        options: (json['options'] as List<dynamic>).cast<String>(),
        modifierIds:
            (json['modifierIds'] as List<dynamic>? ?? const []).cast<String>(),
        sizeVariantId: json['sizeVariantId'] as String?,
        categorySnapshot: json['categorySnapshot'] as String?,
        hppSnapshot: json['hppSnapshot'] as int?,
      );
}

class PosOrder {
  const PosOrder({
    required this.id,
    required this.createdAt,
    required this.lines,
    required this.total,
    this.subtotal,
    this.discount = 0,
    this.serviceCharge = 0,
    this.tax = 0,
    this.roundingAdjustment = 0,
    required this.paymentMethod,
    required this.fulfillmentStatus,
    required this.syncStatus,
    this.amountReceived,
    this.change,
    this.discountPresetId,
    this.discountSnapshot,
    this.serverReceivedAt,
    this.financialDisposition,
    this.financialEvents = const [],
  });

  final String id;
  final DateTime createdAt;
  final List<OrderLineSnapshot> lines;
  final int total;
  final int? subtotal;
  final int discount;
  final int serviceCharge;
  final int tax;
  final int roundingAdjustment;
  final PaymentMethod paymentMethod;

  int get subtotalAmount =>
      subtotal ?? lines.fold(0, (sum, line) => sum + line.total);
  final FulfillmentStatus fulfillmentStatus;
  final SyncStatus syncStatus;
  final int? amountReceived;
  final int? change;
  final String? discountPresetId;
  final Map<String, dynamic>? discountSnapshot;
  final DateTime? serverReceivedAt;
  final String? financialDisposition;
  final List<Map<String, dynamic>> financialEvents;

  int get recordedRefundAmount =>
      financialEvents.where((event) => event['type'] == 'REFUND').fold<int>(
          0, (sum, event) => sum + ((event['amount'] as num?)?.toInt() ?? 0));

  String? get voidReason {
    for (final event in financialEvents) {
      if (event['type'] == 'VOID') return event['reason'] as String?;
    }
    return null;
  }

  PosOrder copyWith({
    FulfillmentStatus? fulfillmentStatus,
    SyncStatus? syncStatus,
    String? discountPresetId,
    Map<String, dynamic>? discountSnapshot,
    DateTime? serverReceivedAt,
    String? financialDisposition,
    List<Map<String, dynamic>>? financialEvents,
  }) =>
      PosOrder(
        id: id,
        createdAt: createdAt,
        lines: lines,
        total: total,
        subtotal: subtotalAmount,
        discount: discount,
        serviceCharge: serviceCharge,
        tax: tax,
        roundingAdjustment: roundingAdjustment,
        paymentMethod: paymentMethod,
        fulfillmentStatus: fulfillmentStatus ?? this.fulfillmentStatus,
        syncStatus: syncStatus ?? this.syncStatus,
        amountReceived: amountReceived,
        change: change,
        discountPresetId: discountPresetId ?? this.discountPresetId,
        discountSnapshot: discountSnapshot ?? this.discountSnapshot,
        serverReceivedAt: serverReceivedAt ?? this.serverReceivedAt,
        financialDisposition: financialDisposition ?? this.financialDisposition,
        financialEvents: financialEvents ?? this.financialEvents,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'createdAt': createdAt.toIso8601String(),
        'lines': lines.map((line) => line.toJson()).toList(),
        'subtotal': subtotalAmount,
        'discount': discount,
        'serviceCharge': serviceCharge,
        'tax': tax,
        'roundingAdjustment': roundingAdjustment,
        'total': total,
        'paymentMethod': paymentMethod.name,
        'fulfillmentStatus': fulfillmentStatus.name,
        'syncStatus': syncStatus.name,
        'amountReceived': amountReceived,
        'change': change,
        if (discountPresetId != null) 'discountPresetId': discountPresetId,
        if (discountSnapshot != null) 'discountSnapshot': discountSnapshot,
        if (serverReceivedAt != null)
          'serverReceivedAt': serverReceivedAt!.toUtc().toIso8601String(),
        if (financialDisposition != null)
          'financialDisposition': financialDisposition,
        if (financialEvents.isNotEmpty) 'financialEvents': financialEvents,
      };

  String encode() => jsonEncode(toJson());

  factory PosOrder.decode(String payload) =>
      PosOrder.fromJson(jsonDecode(payload) as Map<String, dynamic>);

  factory PosOrder.fromJson(Map<String, dynamic> json) => PosOrder(
        id: json['id'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
        lines: (json['lines'] as List<dynamic>)
            .map((line) =>
                OrderLineSnapshot.fromJson(line as Map<String, dynamic>))
            .toList(),
        total: json['total'] as int,
        subtotal: json['subtotal'] as int? ??
            (json['lines'] as List<dynamic>).fold<int>(
                0,
                (sum, line) =>
                    sum + ((line as Map<String, dynamic>)['total'] as int)),
        discount: json['discount'] as int? ?? 0,
        serviceCharge: json['serviceCharge'] as int? ?? 0,
        tax: json['tax'] as int? ?? 0,
        roundingAdjustment: json['roundingAdjustment'] as int? ?? 0,
        paymentMethod:
            PaymentMethod.values.byName(json['paymentMethod'] as String),
        fulfillmentStatus: FulfillmentStatus.values
            .byName(json['fulfillmentStatus'] as String),
        syncStatus: SyncStatus.values.byName(json['syncStatus'] as String),
        amountReceived: json['amountReceived'] as int?,
        change: json['change'] as int?,
        discountPresetId: json['discountPresetId'] as String?,
        discountSnapshot: json['discountSnapshot'] is Map
            ? Map<String, dynamic>.from(json['discountSnapshot'] as Map)
            : null,
        serverReceivedAt: json['serverReceivedAt'] == null
            ? null
            : DateTime.parse(json['serverReceivedAt'] as String),
        financialDisposition: json['financialDisposition'] as String?,
        financialEvents: (json['financialEvents'] as List<dynamic>? ?? const [])
            .map((event) => Map<String, dynamic>.from(event as Map))
            .toList(growable: false),
      );
}

/// Maps a server inventory base unit to the compact label used across the
/// POS screens.
String baseUnitLabel(String baseUnit) => switch (baseUnit) {
      'GRAM' => 'g',
      'MILLILITER' => 'ml',
      'EACH' => 'pcs',
      _ => baseUnit,
    };

String formatRupiahInput(String digits) {
  if (digits.isEmpty) return '';
  final normalized = digits.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  return normalized.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
}

int? parseRupiahInput(String formatted) {
  final digits = formatted.replaceAll('.', '');
  return digits.isEmpty ? null : int.tryParse(digits);
}

String formatRupiah(int amount) {
  final digits = amount.abs().toString();
  final grouped = formatRupiahInput(digits);
  return '${amount < 0 ? '- ' : ''}Rp$grouped';
}

String formatRupiahDecimal(double amount, {int decimalPlaces = 2}) {
  if (!amount.isFinite) return formatRupiah(0);
  final rounded = amount.toStringAsFixed(decimalPlaces).split('.');
  final whole = int.tryParse(rounded.first) ?? 0;
  final fraction =
      rounded.length == 1 ? '' : rounded.last.replaceFirst(RegExp(r'0+$'), '');
  return fraction.isEmpty
      ? formatRupiah(whole)
      : '${formatRupiah(whole)},$fraction';
}
