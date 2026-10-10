import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../../data/local/app_database.dart';
import 'pos_api_client.dart';
import 'pos_models.dart';

abstract interface class PosOrderRepository {
  bool get serverCatalogMode;
  Future<PosOrder> createDirectOrder(PosOrder order);
  Stream<List<PosOrder>> watchOrders();
  Stream<List<MenuPricing>> watchMenuPricing();
  Stream<List<Ingredient>> watchIngredients();
  Stream<List<RecipeLine>> watchRecipeLines();
  Future<void> saveIngredient(Ingredient ingredient);
  Future<void> saveRecipeLines(String productId, List<RecipeLine> lines);
  Future<void> saveMenuPricing(
    MenuPricing pricing, {
    required List<RecipeLine> recipeLines,
  });
  Future<PosOrder?> orderById(String id);
  Future<void> saveOrder(PosOrder order);
  Future<PosOrder> createDiscountedOrder(PosOrder order);
  Future<void> archiveDiscountedOrder(String id);
  Future<void> updateFulfillment(String id, FulfillmentStatus status);
  Future<void> updateSyncStatus(String id, SyncStatus status);
  void setOnline(bool isOnline);
  Future<void> syncPendingOrders();
  Future<void> refreshServerOrders();
  Future<List<Product>> refreshMenu();
  Future<void> saveServerMenuItem(Product product);
  Future<void> close();
}

class DriftPosOrderRepository implements PosOrderRepository {
  DriftPosOrderRepository(this.database);

  final AppDatabase database;
  PosApiClient? api;
  bool _menuLoaded = false;
  final Map<String, Product> _serverMenu = {};
  bool _syncing = false;
  bool _isOnline = true;

  @override
  bool get serverCatalogMode => api != null;

  @override
  Stream<List<PosOrder>> watchOrders() => database.watchOrders().map(
        (rows) => rows.map((row) {
          final order = PosOrder.decode(row.payloadJson);
          return order.copyWith(
            fulfillmentStatus:
                FulfillmentStatus.values.byName(row.fulfillmentStatus),
            syncStatus: SyncStatus.values.byName(row.syncStatus),
          );
        }).toList(),
      );

  @override
  Stream<List<MenuPricing>> watchMenuPricing() =>
      database.watchMenuPricing().map((entries) => entries
          .map((entry) => MenuPricing(
                productId: entry.productId,
                hpp: entry.hpp,
                targetMarginPercent: entry.targetMarginPercent,
                salePrice: entry.salePrice,
              ))
          .toList());

  @override
  Stream<List<Ingredient>> watchIngredients() =>
      database.watchIngredients().map((entries) => entries
          .map((entry) => Ingredient(
                id: entry.id,
                name: entry.name,
                packageQuantity: entry.packageQuantity,
                packagePrice: entry.packagePrice,
                unit: entry.unit,
              ))
          .toList());

  @override
  Stream<List<RecipeLine>> watchRecipeLines() =>
      database.watchRecipeLines().map((entries) => entries
          .map((entry) => RecipeLine(
                productId: entry.productId,
                ingredientId: entry.ingredientId,
                quantity: entry.quantity,
              ))
          .toList());

  @override
  Future<void> saveIngredient(Ingredient ingredient) => database.saveIngredient(
        id: ingredient.id,
        name: ingredient.name,
        packageQuantity: ingredient.packageQuantity,
        packagePrice: ingredient.packagePrice,
        unit: ingredient.unit,
      );

  @override
  Future<void> saveRecipeLines(String productId, List<RecipeLine> lines) =>
      database.saveRecipeLines(productId, lines);

  @override
  Future<void> saveMenuPricing(
    MenuPricing pricing, {
    required List<RecipeLine> recipeLines,
  }) =>
      database.saveMenuPricing(
        productId: pricing.productId,
        hpp: pricing.hpp,
        targetMarginPercent: pricing.targetMarginPercent,
        salePrice: pricing.salePrice,
        recipeLines: recipeLines,
      );

  @override
  Future<PosOrder> createDirectOrder(PosOrder order) async {
    final client = api;
    if (!_isOnline ||
        client == null ||
        !client.isAuthenticated ||
        client.isOfflineSession) {
      throw StateError('Checkout memerlukan koneksi server aktif.');
    }
    final created = await client.createOrder(order);
    await database.acknowledgeServerOrder(
      id: order.id,
      payloadJson: created.encode(),
      createdAt: created.createdAt,
      serverFulfillmentStatus: created.fulfillmentStatus.name,
      cashAmountReceived: created.amountReceived,
      cashChange: created.change,
    );
    return created;
  }

  @override
  Future<PosOrder> createDiscountedOrder(PosOrder order) =>
      createDirectOrder(order);

  @override
  Future<PosOrder?> orderById(String id) async {
    final row = await database.orderById(id);
    if (row == null) return null;
    return PosOrder.decode(row.payloadJson).copyWith(
      fulfillmentStatus: FulfillmentStatus.values.byName(row.fulfillmentStatus),
      syncStatus: SyncStatus.values.byName(row.syncStatus),
    );
  }

  @override
  Future<void> saveOrder(PosOrder order) async {
    if (api != null) {
      throw StateError('Order POS online tidak boleh masuk ke antrean lokal.');
    }
    await database.saveOrder(
      order.id,
      order.encode(),
      order.createdAt,
      cashAmountReceived: order.amountReceived,
      cashChange: order.change,
      fulfillmentStatus: order.fulfillmentStatus.name,
      syncStatus: order.syncStatus.name,
    );
    await syncPendingOrders();
  }

  @override
  Future<void> archiveDiscountedOrder(String id) async {
    await database.removeUnsyncedOrder(id);
  }

  @override
  Future<void> updateFulfillment(String id, FulfillmentStatus status) async {
    final existing = await database.orderById(id);
    if (existing == null) return;
    if (!existing.hasServerCopy) {
      if (api != null) {
        throw StateError(
          'Order lama belum ada di server; verifikasi idempotency key sebelum tindakan.',
        );
      }
      await database.saveOrder(
        id,
        existing.payloadJson,
        existing.createdAt,
        cashAmountReceived: existing.cashAmountReceived,
        cashChange: existing.cashChange,
        fulfillmentStatus: status.name,
        syncStatus: SyncStatus.pending.name,
      );
      await syncPendingOrders();
      return;
    }
    await database.updateFulfillment(id, status.name);
    await syncPendingOrders();
  }

  @override
  Future<void> updateSyncStatus(String id, SyncStatus status) =>
      database.updateSyncStatus(id, status.name);

  @override
  void setOnline(bool isOnline) => _isOnline = isOnline;

  @override
  Future<void> syncPendingOrders() async {
    final client = api;
    if (!_isOnline || client == null || !client.isAuthenticated || _syncing) {
      return;
    }
    _syncing = true;
    try {
      for (final row in await database.pendingOrders()) {
        if (!_isOnline) break;
        // Legacy outbox create requests can have committed while their response
        // was lost. They require explicit lookup/recovery, never auto-resend.
        if (!row.hasServerCopy) continue;
        if (row.syncStatus == SyncStatus.failed.name &&
            !row.needsFulfillmentSync) {
          continue;
        }
        final order = PosOrder.decode(row.payloadJson).copyWith(
          fulfillmentStatus:
              FulfillmentStatus.values.byName(row.fulfillmentStatus),
          syncStatus: SyncStatus.values.byName(row.syncStatus),
        );
        try {
          if (!row.needsFulfillmentSync) {
            await database.markFulfillmentSynced(
              id: order.id,
              payloadJson: order.encode(),
              serverFulfillmentStatus: order.fulfillmentStatus.name,
            );
            continue;
          }
          final updated = await client.updateFulfillment(
            order.id,
            order.fulfillmentStatus,
          );
          await database.markFulfillmentSynced(
            id: order.id,
            payloadJson: updated.encode(),
            serverFulfillmentStatus: updated.fulfillmentStatus.name,
          );
        } on DioException catch (error) {
          final statusCode = error.response?.statusCode;
          final retryable = row.needsFulfillmentSync ||
              statusCode == null ||
              statusCode >= 500 ||
              statusCode == 408 ||
              statusCode == 429;
          await database.updateSyncStatus(
            order.id,
            retryable ? SyncStatus.pending.name : SyncStatus.failed.name,
            attemptedAt: DateTime.now(),
          );
        }
      }
    } finally {
      _syncing = false;
    }
  }

  @override
  Future<void> refreshServerOrders() async {
    final client = api;
    if (!_isOnline || client == null || !client.isAuthenticated) return;
    try {
      final remoteOrders = await client.fetchOrders();
      for (final order in remoteOrders) {
        final existing = await database.orderById(order.id);
        if (existing == null) {
          await database.cacheServerOrder(
            order.id,
            order.encode(),
            order.createdAt,
            fulfillmentStatus: order.fulfillmentStatus.name,
            cashAmountReceived: order.amountReceived,
            cashChange: order.change,
          );
        } else if (existing.hasServerCopy &&
            !existing.needsFulfillmentSync &&
            existing.syncStatus == SyncStatus.synced.name &&
            (existing.fulfillmentStatus != order.fulfillmentStatus.name ||
                existing.payloadJson != order.encode())) {
          await database.cacheServerOrder(
            order.id,
            order.encode(),
            order.createdAt,
            fulfillmentStatus: order.fulfillmentStatus.name,
            cashAmountReceived: order.amountReceived,
            cashChange: order.change,
          );
        }
      }
      await syncPendingOrders();
    } on DioException {
      if (_isOnline) rethrow;
      // Keep cached orders visible, but do not submit queued orders.
    }
  }

  @override
  Future<List<Product>> refreshMenu() async {
    final client = api;
    if (!_menuLoaded) {
      final cached = await database.cachedServerMenu();
      _serverMenu.addEntries(cached.map((entry) {
        final json = jsonDecode(entry.payloadJson) as Map<String, dynamic>;
        final product = Product.fromServerJson(json);
        return MapEntry(product.id, product);
      }));
      _menuLoaded = true;
    }
    if (client == null || !client.isAuthenticated) {
      return List.unmodifiable(
          _serverMenu.values.where((product) => product.available));
    }
    try {
      final products = await client.fetchMenu();
      _serverMenu
        ..clear()
        ..addEntries(products.map((product) => MapEntry(product.id, product)));
      await database.saveServerMenuCache(products);
    } on DioException {
      if (_isOnline) rethrow;
      // Keep cached menu visible, but checkout remains blocked while offline.
    }
    return List.unmodifiable(
        _serverMenu.values.where((product) => product.available));
  }

  @override
  Future<void> saveServerMenuItem(Product product) async {
    final client = api;
    if (client == null || !client.isAuthenticated) {
      throw StateError('Server session is required to save menu items');
    }
    final saved = _serverMenu.containsKey(product.id)
        ? await client.updateMenuItem(product)
        : await client.createMenuItem(product);
    _serverMenu[saved.id] = saved;
    _menuLoaded = true;
    await database.saveServerMenuCache(_serverMenu.values.toList());
  }

  @override
  Future<void> close() => database.close();
}

class MemoryPosOrderRepository implements PosOrderRepository {
  MemoryPosOrderRepository({PosApiClient? api}) : _api = api;

  final PosApiClient? _api;

  @override
  bool get serverCatalogMode => _api != null;
  final List<PosOrder> _orders = [];
  final Set<String> _serverOrderIds = {};
  final Map<String, MenuPricing> _menuPricing = {};
  bool _menuLoaded = false;
  final Map<String, Product> _serverMenu = {};
  final Map<String, Ingredient> _ingredients = {};
  final Map<String, List<RecipeLine>> _recipeLines = {};
  bool _syncing = false;
  bool _isOnline = true;

  final StreamController<List<Ingredient>> _ingredientChanges =
      StreamController<List<Ingredient>>.broadcast();
  final StreamController<List<RecipeLine>> _recipeChanges =
      StreamController<List<RecipeLine>>.broadcast();
  final StreamController<List<MenuPricing>> _pricingChanges =
      StreamController<List<MenuPricing>>.broadcast();
  final StreamController<List<PosOrder>> _changes =
      StreamController<List<PosOrder>>.broadcast();

  Future<List<PosOrder>> _loadOrders() async {
    final api = _api;
    if (api == null || !api.isAuthenticated) return List.unmodifiable(_orders);
    try {
      final remote = await api.fetchOrders();
      _serverOrderIds.addAll(remote.map((order) => order.id));
      final remoteById = {for (final order in remote) order.id: order};
      final merged = <PosOrder>[];
      for (final order in _orders) {
        final serverOrder = remoteById.remove(order.id);
        if (serverOrder == null) {
          merged.add(order);
        } else if (order.syncStatus == SyncStatus.pending ||
            order.syncStatus == SyncStatus.failed) {
          merged.add(order);
        } else {
          merged.add(serverOrder);
        }
      }
      merged.addAll(remoteById.values);
      return merged;
    } on DioException {
      return List.unmodifiable(_orders);
    }
  }

  @override
  Stream<List<PosOrder>> watchOrders() async* {
    yield await _loadOrders();
    yield* _changes.stream;
  }

  @override
  Stream<List<MenuPricing>> watchMenuPricing() async* {
    yield List.unmodifiable(_menuPricing.values);
    yield* _pricingChanges.stream;
  }

  @override
  Stream<List<Ingredient>> watchIngredients() async* {
    yield List.unmodifiable(_ingredients.values);
    yield* _ingredientChanges.stream;
  }

  @override
  Stream<List<RecipeLine>> watchRecipeLines() async* {
    yield List.unmodifiable(_recipeLines.values.expand((lines) => lines));
    yield* _recipeChanges.stream;
  }

  @override
  Future<void> saveIngredient(Ingredient ingredient) async {
    _ingredients[ingredient.id] = ingredient;
    _ingredientChanges.add(List.unmodifiable(_ingredients.values));
  }

  @override
  Future<void> saveRecipeLines(String productId, List<RecipeLine> lines) async {
    _recipeLines[productId] = List.of(lines);
    _recipeChanges.add(List.unmodifiable(_recipeLines.values.expand((e) => e)));
  }

  @override
  Future<void> saveMenuPricing(
    MenuPricing pricing, {
    required List<RecipeLine> recipeLines,
  }) async {
    _menuPricing[pricing.productId] = pricing;
    _recipeLines[pricing.productId] = List.of(recipeLines);
    _pricingChanges.add(List.unmodifiable(_menuPricing.values));
    _recipeChanges.add(List.unmodifiable(_recipeLines.values.expand((e) => e)));
  }

  @override
  Future<PosOrder> createDirectOrder(PosOrder order) async {
    final api = _api;
    if (!_isOnline ||
        api == null ||
        !api.isAuthenticated ||
        api.isOfflineSession) {
      throw StateError('Checkout memerlukan koneksi server aktif.');
    }
    final created = await api.createOrder(order);
    _serverOrderIds.add(created.id);
    _orders.removeWhere((existing) => existing.id == created.id);
    _orders.insert(0, created);
    _publish();
    return created;
  }

  @override
  Future<PosOrder?> orderById(String id) async {
    for (final order in _orders) {
      if (order.id == id) return order;
    }
    return null;
  }

  @override
  Future<void> saveOrder(PosOrder order) async {
    if (_api != null) {
      throw StateError('Order POS online tidak boleh masuk ke antrean lokal.');
    }
    final previousIndex = _orders.indexWhere((item) => item.id == order.id);
    if (previousIndex >= 0 &&
        _orders[previousIndex].syncStatus == SyncStatus.synced) {
      final syncedOrder = _orders[previousIndex];
      _orders[previousIndex] = order.copyWith(
        syncStatus: syncedOrder.syncStatus,
        fulfillmentStatus: syncedOrder.fulfillmentStatus,
      );
    } else {
      _orders.removeWhere((existing) => existing.id == order.id);
      _orders.insert(0, order);
    }
    _publish();
    await syncPendingOrders();
  }

  @override
  void setOnline(bool isOnline) => _isOnline = isOnline;

  @override
  Future<void> syncPendingOrders() async {
    final api = _api;
    if (!_isOnline || api == null || !api.isAuthenticated || _syncing) return;
    _syncing = true;
    try {
      for (final order in _orders
          .where((order) => order.syncStatus == SyncStatus.pending)
          .toList(growable: false)) {
        if (!_isOnline) break;
        if (!_serverOrderIds.contains(order.id)) continue;
        try {
          if (!_menuLoaded) await refreshMenu();
          if (!_menuLoaded || !_isOnline) break;
          final serverOrder =
              await api.updateFulfillment(order.id, order.fulfillmentStatus);
          _serverOrderIds.add(order.id);
          var index = _orders.indexWhere((item) => item.id == order.id);
          if (index < 0) continue;
          var latestOrder = _orders[index];
          var syncedOrder = serverOrder;
          if (serverOrder.fulfillmentStatus != latestOrder.fulfillmentStatus) {
            if (!_isOnline) {
              await updateSyncStatus(order.id, SyncStatus.pending);
              continue;
            }
            syncedOrder = await api.updateFulfillment(
              order.id,
              latestOrder.fulfillmentStatus,
            );
            index = _orders.indexWhere((item) => item.id == order.id);
            if (index < 0) continue;
            latestOrder = _orders[index];
            if (syncedOrder.fulfillmentStatus !=
                latestOrder.fulfillmentStatus) {
              _orders[index] = latestOrder.copyWith(
                syncStatus: SyncStatus.pending,
              );
              _publish();
              continue;
            }
          }
          final localOrder = _orders[index];
          _orders[index] = syncedOrder.copyWith(
            fulfillmentStatus: localOrder.fulfillmentStatus,
            syncStatus: SyncStatus.synced,
          );
          _publish();
        } on DioException catch (error) {
          final status = error.response?.statusCode;
          final retryable =
              status == null || status >= 500 || status == 408 || status == 429;
          await updateSyncStatus(
            order.id,
            retryable ? SyncStatus.pending : SyncStatus.failed,
          );
        }
      }
    } finally {
      _syncing = false;
    }
  }

  @override
  Future<void> refreshServerOrders() async {
    final api = _api;
    if (!_isOnline || api == null || !api.isAuthenticated) return;
    try {
      final remote = await api.fetchOrders();
      _serverOrderIds.addAll(remote.map((order) => order.id));
      final remoteById = {for (final order in remote) order.id: order};
      for (var index = 0; index < _orders.length; index++) {
        final serverOrder = remoteById.remove(_orders[index].id);
        if (serverOrder != null &&
            _orders[index].syncStatus == SyncStatus.synced) {
          _orders[index] = serverOrder;
        }
      }
      _orders.addAll(remoteById.values);
      _orders.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      _publish();
      await syncPendingOrders();
    } on DioException {
      // Keep local demo data and unsynced orders when server is unavailable.
    }
  }

  @override
  Future<PosOrder> createDiscountedOrder(PosOrder order) =>
      createDirectOrder(order);

  @override
  Future<void> archiveDiscountedOrder(String id) async {
    _orders.removeWhere((order) => order.id == id);
    _publish();
  }

  @override
  Future<void> updateFulfillment(String id, FulfillmentStatus status) async {
    final index = _orders.indexWhere((order) => order.id == id);
    if (index < 0) return;
    final existing = _orders[index];
    _orders[index] = existing.copyWith(
      fulfillmentStatus: status,
      syncStatus: existing.syncStatus == SyncStatus.synced ||
              existing.syncStatus == SyncStatus.failed
          ? SyncStatus.pending
          : existing.syncStatus,
    );
    _publish();
    if (existing.syncStatus != SyncStatus.synced) {
      await syncPendingOrders();
      return;
    }
    final api = _api;
    if (api == null || !api.isAuthenticated || !_isOnline) return;
    try {
      final updated = await api.updateFulfillment(id, status);
      final latestIndex = _orders.indexWhere((order) => order.id == id);
      if (latestIndex < 0) return;
      if (updated.fulfillmentStatus != _orders[latestIndex].fulfillmentStatus) {
        _orders[latestIndex] = _orders[latestIndex].copyWith(
          syncStatus: SyncStatus.pending,
        );
        _publish();
        return;
      }
      _orders[latestIndex] = updated;
      _serverOrderIds.add(id);
      _publish();
    } on DioException catch (error) {
      final statusCode = error.response?.statusCode;
      _orders[index] = _orders[index].copyWith(
        syncStatus: statusCode != null && statusCode >= 400 && statusCode < 500
            ? SyncStatus.failed
            : SyncStatus.pending,
      );
      _publish();
    }
  }

  @override
  Future<void> updateSyncStatus(String id, SyncStatus status) async {
    final index = _orders.indexWhere((order) => order.id == id);
    if (index < 0) return;
    _orders[index] = _orders[index].copyWith(syncStatus: status);
    _publish();
  }

  void _publish() => _changes.add(List.unmodifiable(_orders));

  @override
  Future<List<Product>> refreshMenu() async {
    final api = _api;
    if (api == null) {
      return List.unmodifiable(
          _serverMenu.values.where((product) => product.available));
    }
    if (!api.isAuthenticated) {
      return List.unmodifiable(
          _serverMenu.values.where((product) => product.available));
    }
    try {
      final products = await api.fetchMenu();
      _serverMenu
        ..clear()
        ..addEntries(products.map((product) => MapEntry(product.id, product)));
      _menuLoaded = true;
    } on DioException {
      // Keep the last successfully fetched menu in memory.
    }
    return List.unmodifiable(
        _serverMenu.values.where((product) => product.available));
  }

  @override
  Future<void> saveServerMenuItem(Product product) async {
    final api = _api;
    if (api == null || !api.isAuthenticated) {
      throw StateError('Server session is required to save menu items');
    }
    if (!_menuLoaded) await refreshMenu();
    if (!api.isAuthenticated) {
      throw StateError('Server session is required to save menu items');
    }
    final saved = _serverMenu.containsKey(product.id)
        ? await api.updateMenuItem(product)
        : await api.createMenuItem(product);
    _serverMenu[saved.id] = saved;
    _menuLoaded = true;
  }

  @override
  Future<void> close() async {
    await _changes.close();
    await _pricingChanges.close();
    await _ingredientChanges.close();
    await _recipeChanges.close();
  }
}
