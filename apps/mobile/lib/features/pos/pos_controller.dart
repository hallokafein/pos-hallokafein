import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'pos_models.dart';
import 'pos_api_client.dart';
import 'pos_order_repository.dart';
import '../../main.dart' show posOrderRepositoryProvider;
import 'pos_repository.dart';

final menuProvider = Provider<List<Product>>((ref) {
  final pos = ref.watch(posControllerProvider).value ?? const PosState();
  if (pos.usesServerCatalog) return pos.serverMenu;
  final pricingByProduct = {
    for (final entry in pos.menuPricing) entry.productId: entry
  };
  final recipeByProduct = <String, List<RecipeLine>>{};
  for (final line in pos.recipeLines) {
    recipeByProduct.putIfAbsent(line.productId, () => []).add(line);
  }
  return demoProducts.map((product) {
    final pricing = pricingByProduct[product.id];
    final recipe = recipeByProduct[product.id] ?? const <RecipeLine>[];
    final recipeHpp = recipe.isEmpty
        ? null
        : calculateRecipeHpp(
            recipeLines: recipe,
            ingredients: pos.ingredients,
          );
    return product.copyWith(
      price: pricing?.salePrice,
      hpp: recipeHpp ?? pricing?.hpp,
      targetMarginPercent: pricing?.targetMarginPercent,
    );
  }).toList(growable: false);
});

final posControllerProvider =
    AsyncNotifierProvider<PosController, PosState>(PosController.new);

class PosState {
  const PosState({
    this.cart = const [],
    this.orders = const [],
    this.serverMenu = const [],
    this.usesServerCatalog = false,
    this.menuPricing = const [],
    this.ingredients = const [],
    this.recipeLines = const [],
    this.isOnline = true,
    this.isSimulatingSync = false,
  });

  final List<CartLine> cart;
  final List<PosOrder> orders;
  final List<Product> serverMenu;
  final bool usesServerCatalog;
  final List<MenuPricing> menuPricing;
  final List<Ingredient> ingredients;
  final List<RecipeLine> recipeLines;
  final bool isOnline;
  final bool isSimulatingSync;

  int get subtotal => cart.fold(0, (sum, line) => sum + line.lineTotal);
  PosBillBreakdown get bill => PosBillBreakdown.fromSubtotal(subtotal);
  int get total => bill.total;
  int get itemCount => cart.fold(0, (sum, line) => sum + line.quantity);
  int get pendingSyncCount =>
      orders.where((order) => order.syncStatus != SyncStatus.synced).length;

  PosState copyWith({
    List<CartLine>? cart,
    List<PosOrder>? orders,
    List<Product>? serverMenu,
    bool? usesServerCatalog,
    List<MenuPricing>? menuPricing,
    List<Ingredient>? ingredients,
    List<RecipeLine>? recipeLines,
    bool? isOnline,
    bool? isSimulatingSync,
  }) =>
      PosState(
        cart: cart ?? this.cart,
        orders: orders ?? this.orders,
        serverMenu: serverMenu ?? this.serverMenu,
        usesServerCatalog: usesServerCatalog ?? this.usesServerCatalog,
        menuPricing: menuPricing ?? this.menuPricing,
        ingredients: ingredients ?? this.ingredients,
        recipeLines: recipeLines ?? this.recipeLines,
        isOnline: isOnline ?? this.isOnline,
        isSimulatingSync: isSimulatingSync ?? this.isSimulatingSync,
      );
}

class PosController extends AsyncNotifier<PosState> {
  static final _idRandom = math.Random.secure();
  String? _pendingCheckoutFingerprint;
  PosOrder? _pendingCheckoutOrder;

  PosOrderRepository get _orders => ref.read(posOrderRepositoryProvider);
  StreamSubscription<List<PosOrder>>? _subscription;
  StreamSubscription<List<MenuPricing>>? _pricingSubscription;
  StreamSubscription<List<Ingredient>>? _ingredientSubscription;
  StreamSubscription<List<RecipeLine>>? _recipeSubscription;

  @override
  Future<PosState> build() async {
    final initialOrders = await _orders.watchOrders().first;
    List<Product> initialServerMenu;
    try {
      initialServerMenu = await _orders.refreshMenu();
    } catch (_) {
      initialServerMenu = const [];
    }
    final initialPricing = await _orders.watchMenuPricing().first;
    final initialIngredients = await _orders.watchIngredients().first;
    final initialRecipes = await _orders.watchRecipeLines().first;
    _subscription = _orders.watchOrders().listen((orders) {
      state = AsyncData(current.copyWith(orders: orders));
    });
    _pricingSubscription = _orders.watchMenuPricing().listen((pricing) {
      state = AsyncData(current.copyWith(menuPricing: pricing));
    });
    _ingredientSubscription = _orders.watchIngredients().listen((ingredients) {
      state = AsyncData(current.copyWith(ingredients: ingredients));
    });
    _recipeSubscription = _orders.watchRecipeLines().listen((recipeLines) {
      state = AsyncData(current.copyWith(recipeLines: recipeLines));
    });
    ref.onDispose(() {
      _subscription?.cancel();
      _pricingSubscription?.cancel();
      _ingredientSubscription?.cancel();
      _recipeSubscription?.cancel();
    });
    return PosState(
      orders: initialOrders,
      serverMenu: initialServerMenu,
      usesServerCatalog: _orders.serverCatalogMode,
      menuPricing: initialPricing,
      ingredients: initialIngredients,
      recipeLines: initialRecipes,
    );
  }

  PosState get current => state.value ?? const PosState();

  Future<void> refreshServerOrders() =>
      current.isOnline ? _orders.refreshServerOrders() : Future<void>.value();

  Future<void> checkConnection() async {
    final api = ref.read(posApiClientProvider);
    final connected = await api.checkConnection();
    await setOnline(connected);
  }

  Future<void> refreshMenu() async {
    final serverMenu = await _orders.refreshMenu();
    state = AsyncData(current.copyWith(serverMenu: serverMenu));
  }

  Future<void> saveServerMenuItem(Product product) async {
    await _orders.saveServerMenuItem(product);
    await refreshMenu();
  }

  void addToCart(
    Product product,
    List<ModifierOption> options, {
    MenuSizeVariant? sizeVariant,
  }) {
    final optionKey = options.map((option) => option.id).toList()..sort();
    final lineId =
        '${product.id}:${sizeVariant?.id ?? ''}:${optionKey.join(',')}';
    final lines = [...current.cart];
    final existingIndex = lines.indexWhere((line) => line.id == lineId);
    if (existingIndex >= 0) {
      lines[existingIndex] = lines[existingIndex].copyWith(
        quantity: lines[existingIndex].quantity + 1,
      );
    } else {
      lines.add(CartLine(
        id: lineId,
        product: product,
        options: options,
        quantity: 1,
        sizeVariant: sizeVariant,
      ));
    }
    state = AsyncData(current.copyWith(cart: lines));
  }

  void changeQuantity(String lineId, int change) {
    final lines = current.cart
        .map((line) => line.id == lineId
            ? line.copyWith(quantity: line.quantity + change)
            : line)
        .where((line) => line.quantity > 0)
        .toList();
    state = AsyncData(current.copyWith(cart: lines));
  }

  void removeLine(String lineId) {
    state = AsyncData(current.copyWith(
      cart: current.cart.where((line) => line.id != lineId).toList(),
    ));
  }

  Future<void> setOnline(bool isOnline) async {
    _orders.setOnline(isOnline);
    state = AsyncData(current.copyWith(isOnline: isOnline));
    if (isOnline) await _orders.refreshServerOrders();
  }

  Future<void> saveIngredient(Ingredient ingredient) async {
    if (ingredient.name.trim().isEmpty ||
        !ingredient.packageQuantity.isFinite ||
        ingredient.packageQuantity <= 0 ||
        ingredient.packageQuantity > 100000000 ||
        ingredient.unit != 'g' &&
            ingredient.unit != 'ml' &&
            ingredient.unit != 'pcs' ||
        ingredient.packagePrice <= 0 ||
        ingredient.packagePrice > 2147483647) {
      throw ArgumentError('Data bahan tidak valid.');
    }
    await _orders.saveIngredient(ingredient);
    final updatedIngredients = [
      ...current.ingredients.where((item) => item.id != ingredient.id),
      ingredient,
    ];
    state = AsyncData(current.copyWith(ingredients: updatedIngredients));
  }

  Future<void> saveRecipeLines(String productId, List<RecipeLine> lines) async {
    final ingredientById = {
      for (final ingredient in current.ingredients) ingredient.id: ingredient
    };
    if (lines.any((line) {
          final ingredient = ingredientById[line.ingredientId];
          return line.productId != productId ||
              ingredient == null ||
              !line.quantity.isFinite ||
              line.quantity <= 0 ||
              line.quantity > 1000000 ||
              (ingredient.unit == 'pcs' &&
                  line.quantity != line.quantity.roundToDouble()) ||
              line.quantity > ingredient.packageQuantity;
        }) ||
        lines.map((line) => line.ingredientId).toSet().length != lines.length) {
      throw ArgumentError('Komposisi resep tidak valid.');
    }
    await _orders.saveRecipeLines(productId, lines);
    final updatedRecipes = [
      ...current.recipeLines.where((line) => line.productId != productId),
      ...lines,
    ];
    state = AsyncData(current.copyWith(recipeLines: updatedRecipes));
  }

  Future<void> saveMenuCatalogItem({
    required Product product,
    required int salePrice,
  }) async {
    if (salePrice < 0 || salePrice > 2147483647) {
      throw ArgumentError('Harga jual tidak valid.');
    }
    final catalogProduct = product.copyWith(price: salePrice);
    await _orders.saveServerMenuItem(catalogProduct);
    final updatedMenu = await _orders.refreshMenu();
    state = AsyncData(current.copyWith(serverMenu: updatedMenu));
  }

  Future<MenuPricing> saveMenuPricing({
    required Product product,
    required int hpp,
    required int targetMarginPercent,
    int? manualHpp,
  }) async {
    if (hpp <= 0) throw ArgumentError('HPP harus lebih dari nol.');
    final salePrice = recommendedSalePrice(
      hpp: hpp,
      targetMarginPercent: targetMarginPercent,
    );
    if (salePrice == null) {
      throw ArgumentError('HPP dan target margin tidak valid.');
    }
    final recipeLines = current.recipeLines
        .where((line) => line.productId == product.id)
        .toList(growable: false);
    final pricing = MenuPricing(
      productId: product.id,
      hpp: hpp,
      targetMarginPercent: targetMarginPercent,
      salePrice: salePrice,
    );
    await _orders.saveMenuPricing(pricing, recipeLines: recipeLines);
    final updatedPricing = [
      ...current.menuPricing.where((entry) => entry.productId != product.id),
      pricing,
    ];
    state = AsyncData(current.copyWith(menuPricing: updatedPricing));
    return pricing;
  }

  Future<PosOrder?> checkout({
    required PaymentMethod method,
    int? amountReceived,
    String? discountPresetId,
    int discountAmount = 0,
  }) async {
    final cart = current.cart;
    if (cart.isEmpty) return null;
    if (current.usesServerCatalog &&
        (!current.isOnline || !_orders.serverCatalogMode)) {
      throw StateError('Checkout memerlukan koneksi server aktif.');
    }
    if (current.usesServerCatalog &&
        (current.serverMenu.isEmpty ||
            cart.any((line) => !current.serverMenu.any((product) =>
                product.id == line.product.id && product.available)))) {
      return null;
    }
    final subtotal = current.subtotal;
    if (current.usesServerCatalog &&
        (!current.isOnline || discountPresetId == null)) {
      throw StateError('Diskon otomatis perlu dihitung saat online.');
    }
    final bill = PosBillBreakdown.fromSubtotal(
      subtotal,
      discount: discountAmount,
      serviceCharge: 0,
    );
    final total = bill.total;
    if (method == PaymentMethod.cash &&
        (amountReceived == null || amountReceived < total)) {
      return null;
    }

    final fingerprint = [
      ...cart.map((line) => '${line.id}:${line.quantity}:${line.unitPrice}'),
      method.name,
      amountReceived?.toString() ?? '',
      discountPresetId ?? '',
      discountAmount.toString(),
    ].join('|');
    final retryOrder = _pendingCheckoutFingerprint == fingerprint
        ? _pendingCheckoutOrder
        : null;
    final now = DateTime.now();
    final randomSuffix = List.generate(
      12,
      (_) => _idRandom.nextInt(36).toRadixString(36),
    ).join().toUpperCase();
    final id = retryOrder?.id ??
        'HK${now.millisecondsSinceEpoch.toRadixString(36).toUpperCase()}-$randomSuffix';
    final candidateOrder = PosOrder(
      id: id,
      createdAt: now,
      lines: cart
          .map((line) => OrderLineSnapshot(
                productId: line.product.id,
                name: line.product.name,
                quantity: line.quantity,
                unitPrice: line.unitPrice,
                total: line.lineTotal,
                options: [
                  if (line.sizeVariant != null) line.sizeVariant!.name,
                  ...line.options.map((option) => option.name),
                ],
                modifierIds: line.options.map((option) => option.id).toList(),
                sizeVariantId: line.sizeVariant?.id,
                categorySnapshot: line.product.category,
              ))
          .toList(),
      total: total,
      subtotal: bill.subtotal,
      discount: bill.discount,
      serviceCharge: 0,
      tax: bill.tax,
      roundingAdjustment: bill.roundingAdjustment,
      paymentMethod: method,
      fulfillmentStatus: FulfillmentStatus.processing,
      syncStatus: SyncStatus.pending,
      amountReceived: amountReceived,
      change: method == PaymentMethod.cash ? amountReceived! - total : null,
      discountPresetId: discountPresetId,
    );
    final order = retryOrder ?? candidateOrder;

    if (_orders.serverCatalogMode) {
      // Preserve the exact timestamp and key after an unknown network outcome.
      _pendingCheckoutFingerprint = fingerprint;
      _pendingCheckoutOrder = order;
      final accepted = await _orders.createDirectOrder(order);
      _pendingCheckoutFingerprint = null;
      _pendingCheckoutOrder = null;
      state = AsyncData(current.copyWith(cart: []));
      return accepted;
    }

    // Local-only/demo repositories remain available to tests and demos only.
    await _orders.saveOrder(order);
    state = AsyncData(current.copyWith(cart: []));
    return await _orders.orderById(order.id) ?? order;
  }

  Future<void> markCompleted(PosOrder order) async {
    await _orders.updateFulfillment(order.id, FulfillmentStatus.completed);
  }

  Future<void> retrySync(PosOrder order) async {
    if (!current.isOnline ||
        current.usesServerCatalog ||
        current.isSimulatingSync) {
      return;
    }
    state = AsyncData(current.copyWith(isSimulatingSync: true));
    try {
      if (order.syncStatus == SyncStatus.failed) {
        await _orders.updateSyncStatus(order.id, SyncStatus.pending);
      }
      await _orders.syncPendingOrders();
      if (current.isOnline) await _orders.refreshServerOrders();
    } finally {
      state = AsyncData(current.copyWith(isSimulatingSync: false));
    }
  }
}
