import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../../features/pos/pos_models.dart';

part 'app_database.g.dart';

class OwnerIngredientEntries extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  RealColumn get packageQuantity => real()();
  IntColumn get packagePrice => integer()();
  TextColumn get unit => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class OwnerRecipeLines extends Table {
  TextColumn get productId => text()();
  TextColumn get ingredientId =>
      text().references(OwnerIngredientEntries, #id)();
  RealColumn get quantity => real()();

  @override
  Set<Column<Object>> get primaryKey => {productId, ingredientId};
}

class MenuPricingEntries extends Table {
  TextColumn get productId => text()();
  IntColumn get hpp => integer()();
  IntColumn get targetMarginPercent =>
      integer().withDefault(const Constant(60))();
  IntColumn get salePrice => integer()();

  @override
  Set<Column<Object>> get primaryKey => {productId};
}

class ServerMenuCache extends Table {
  TextColumn get code => text()();
  TextColumn get payloadJson => text()();

  @override
  Set<Column<Object>> get primaryKey => {code};
}

class PendingOrderOutbox extends Table {
  TextColumn get idempotencyKey => text()();
  TextColumn get payloadJson => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get lastAttemptAt => dateTime().nullable()();
  IntColumn get attemptCount => integer().withDefault(const Constant(0))();
  TextColumn get fulfillmentStatus =>
      text().withDefault(const Constant('processing'))();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  IntColumn get cashAmountReceived => integer().nullable()();
  IntColumn get cashChange => integer().nullable()();
  BoolColumn get hasServerCopy =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get needsFulfillmentSync =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {idempotencyKey};
}

@DriftDatabase(tables: [
  PendingOrderOutbox,
  ServerMenuCache,
  MenuPricingEntries,
  OwnerIngredientEntries,
  OwnerRecipeLines
])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  // Keep using the pre-auth demo DB so upgrading does not orphan local orders.
  AppDatabase.forDemo() : super(_openConnection());

  AppDatabase.forOutlet(String outletId)
      : super(_openConnection(name: databaseNameForOutlet(outletId)));

  static String databaseNameForOutlet(String outletId) {
    final encodedId =
        base64UrlEncode(utf8.encode(outletId)).replaceAll('=', '');
    return 'hallo_kafein_pos_outlet_$encodedId';
  }

  @override
  int get schemaVersion => 8;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (migrator) => migrator.createAll(),
        onUpgrade: (migrator, from, to) async {
          if (from < 2) {
            await migrator.addColumn(
                pendingOrderOutbox, pendingOrderOutbox.fulfillmentStatus);
            await migrator.addColumn(
                pendingOrderOutbox, pendingOrderOutbox.syncStatus);
          }
          if (from < 3) {
            await migrator.addColumn(
                pendingOrderOutbox, pendingOrderOutbox.cashAmountReceived);
            await migrator.addColumn(
                pendingOrderOutbox, pendingOrderOutbox.cashChange);
          }
          if (from < 4) {
            await migrator.createTable(menuPricingEntries);
          }
          if (from < 5) {
            await migrator.createTable(ownerIngredientEntries);
            await migrator.createTable(ownerRecipeLines);
          }
          if (from < 6) {
            await migrator.addColumn(
                pendingOrderOutbox, pendingOrderOutbox.hasServerCopy);
          }
          if (from < 7) {
            await migrator.addColumn(
                pendingOrderOutbox, pendingOrderOutbox.needsFulfillmentSync);
          }
          if (from < 8) {
            await migrator.createTable(serverMenuCache);
          }
        },
      );

  Future<List<ServerMenuCacheData>> cachedServerMenu() =>
      select(serverMenuCache).get();

  Future<void> saveServerMenuCache(List<Product> products) =>
      transaction(() async {
        await delete(serverMenuCache).go();
        if (products.isEmpty) return;
        await batch((batch) {
          batch.insertAll(
            serverMenuCache,
            products
                .map((product) => ServerMenuCacheCompanion.insert(
                      code: product.id,
                      payloadJson: jsonEncode(product.toServerCacheJson()),
                    ))
                .toList(growable: false),
          );
        });
      });

  Stream<List<PendingOrderOutboxData>> watchOrders() {
    return (select(pendingOrderOutbox)
          ..orderBy([(row) => OrderingTerm.desc(row.createdAt)]))
        .watch();
  }

  Future<List<PendingOrderOutboxData>> pendingOrders() =>
      (select(pendingOrderOutbox)
            ..where((row) =>
                row.syncStatus.equals('pending') |
                row.needsFulfillmentSync.equals(true))
            ..orderBy([(row) => OrderingTerm.asc(row.createdAt)]))
          .get();

  Future<PendingOrderOutboxData?> orderById(String id) =>
      (select(pendingOrderOutbox)
            ..where((row) => row.idempotencyKey.equals(id)))
          .getSingleOrNull();

  /// Waktu order server terbaru yang tersimpan. Dipakai untuk menarik hanya
  /// transaksi baru saat menyegarkan riwayat.
  Future<DateTime?> latestServerOrderCreatedAt() async {
    final row = await (selectOnly(pendingOrderOutbox)
          ..addColumns([pendingOrderOutbox.createdAt.max()])
          ..where(pendingOrderOutbox.hasServerCopy.equals(true)))
        .getSingle();
    return row.read(pendingOrderOutbox.createdAt.max());
  }

  /// Menyimpan satu halaman riwayat server dalam satu transaksi supaya stream
  /// [watchOrders] memancarkan daftar sekali per halaman, bukan sekali per
  /// order. Baris yang tidak berubah dilewati agar tidak memicu render ulang.
  Future<int> cacheServerOrders(List<PosOrder> orders) async {
    if (orders.isEmpty) return 0;
    final ids = orders.map((order) => order.id).toList(growable: false);
    final existingRows = await (select(pendingOrderOutbox)
          ..where((row) => row.idempotencyKey.isIn(ids)))
        .get();
    final existing = {
      for (final row in existingRows) row.idempotencyKey: row,
    };
    final pending = <PendingOrderOutboxCompanion>[];
    for (final order in orders) {
      final payload = order.encode();
      final row = existing[order.id];
      if (row == null) {
        pending.add(PendingOrderOutboxCompanion.insert(
          idempotencyKey: order.id,
          payloadJson: payload,
          createdAt: order.createdAt,
          fulfillmentStatus: Value(order.fulfillmentStatus.name),
          syncStatus: const Value('synced'),
          hasServerCopy: const Value(true),
          cashAmountReceived: Value(order.amountReceived),
          cashChange: Value(order.change),
        ));
        continue;
      }
      // Jangan timpa order lokal yang belum terkirim atau sedang diubah.
      if (!row.hasServerCopy ||
          row.needsFulfillmentSync ||
          row.syncStatus != 'synced') {
        continue;
      }
      if (row.payloadJson == payload &&
          row.fulfillmentStatus == order.fulfillmentStatus.name) {
        continue;
      }
      pending.add(PendingOrderOutboxCompanion.insert(
        idempotencyKey: order.id,
        payloadJson: payload,
        createdAt: order.createdAt,
        fulfillmentStatus: Value(order.fulfillmentStatus.name),
        syncStatus: const Value('synced'),
        hasServerCopy: const Value(true),
        cashAmountReceived:
            Value(order.amountReceived ?? row.cashAmountReceived),
        cashChange: Value(order.change ?? row.cashChange),
      ));
    }
    if (pending.isEmpty) return 0;
    await transaction(() async {
      await batch((batch) {
        batch.insertAllOnConflictUpdate(pendingOrderOutbox, pending);
      });
    });
    return pending.length;
  }

  Stream<List<MenuPricingEntry>> watchMenuPricing() =>
      select(menuPricingEntries).watch();

  Stream<List<OwnerIngredientEntry>> watchIngredients() =>
      select(ownerIngredientEntries).watch();

  Stream<List<OwnerRecipeLine>> watchRecipeLines() =>
      select(ownerRecipeLines).watch();

  Future<void> saveIngredient({
    required String id,
    required String name,
    required double packageQuantity,
    required int packagePrice,
    required String unit,
  }) =>
      into(ownerIngredientEntries).insertOnConflictUpdate(
        OwnerIngredientEntriesCompanion.insert(
          id: id,
          name: name,
          packageQuantity: packageQuantity,
          packagePrice: packagePrice,
          unit: unit,
        ),
      );

  Future<void> saveRecipeLines(String productId, List<RecipeLine> lines) =>
      transaction(() => _replaceRecipeLines(productId, lines));

  Future<void> _replaceRecipeLines(
      String productId, List<RecipeLine> lines) async {
    await (delete(ownerRecipeLines)
          ..where((row) => row.productId.equals(productId)))
        .go();
    if (lines.isNotEmpty) {
      await batch((batch) {
        batch.insertAll(
          ownerRecipeLines,
          lines
              .map((line) => OwnerRecipeLinesCompanion.insert(
                    productId: productId,
                    ingredientId: line.ingredientId,
                    quantity: line.quantity,
                  ))
              .toList(),
        );
      });
    }
  }

  Future<void> saveMenuPricing({
    required String productId,
    required int hpp,
    required int targetMarginPercent,
    required int salePrice,
    required List<RecipeLine> recipeLines,
  }) =>
      transaction(() async {
        await _replaceRecipeLines(productId, recipeLines);
        await into(menuPricingEntries).insertOnConflictUpdate(
          MenuPricingEntriesCompanion.insert(
            productId: productId,
            hpp: hpp,
            targetMarginPercent: Value(targetMarginPercent),
            salePrice: salePrice,
          ),
        );
      });

  Future<void> saveOrder(
    String idempotencyKey,
    String payloadJson,
    DateTime createdAt, {
    int? cashAmountReceived,
    int? cashChange,
    String fulfillmentStatus = 'processing',
    String syncStatus = 'pending',
    bool hasServerCopy = false,
  }) async {
    final existing = await orderById(idempotencyKey);
    await into(pendingOrderOutbox).insertOnConflictUpdate(
      PendingOrderOutboxCompanion.insert(
        idempotencyKey: idempotencyKey,
        payloadJson: payloadJson,
        createdAt: createdAt,
        fulfillmentStatus: Value(fulfillmentStatus),
        syncStatus: Value(syncStatus),
        hasServerCopy: Value(hasServerCopy || existing?.hasServerCopy == true),
        needsFulfillmentSync: Value(
          existing?.needsFulfillmentSync ?? false,
        ),
        cashAmountReceived: Value(cashAmountReceived),
        cashChange: Value(cashChange),
      ),
    );
  }

  Future<void> removeUnsyncedOrder(String id) async {
    final existing = await orderById(id);
    if (existing == null || existing.hasServerCopy) return;
    await (delete(pendingOrderOutbox)
          ..where((row) => row.idempotencyKey.equals(id)))
        .go();
  }

  Future<void> updateFulfillment(String id, String status) async {
    final existing = await orderById(id);
    if (existing == null) return;
    await (update(pendingOrderOutbox)
          ..where((row) => row.idempotencyKey.equals(id)))
        .write(PendingOrderOutboxCompanion(
      fulfillmentStatus: Value(status),
      syncStatus: existing.hasServerCopy
          ? const Value('pending')
          : const Value.absent(),
      needsFulfillmentSync:
          existing.hasServerCopy ? const Value(true) : const Value.absent(),
    ));
  }

  Future<void> cacheServerOrder(
    String id,
    String payloadJson,
    DateTime createdAt, {
    required String fulfillmentStatus,
    int? cashAmountReceived,
    int? cashChange,
  }) async {
    final existing = await orderById(id);
    await into(pendingOrderOutbox).insertOnConflictUpdate(
      PendingOrderOutboxCompanion.insert(
        idempotencyKey: id,
        payloadJson: payloadJson,
        createdAt: createdAt,
        fulfillmentStatus: Value(fulfillmentStatus),
        syncStatus: const Value('synced'),
        hasServerCopy: const Value(true),
        needsFulfillmentSync: Value(existing?.needsFulfillmentSync ?? false),
        cashAmountReceived:
            Value(cashAmountReceived ?? existing?.cashAmountReceived),
        cashChange: Value(cashChange ?? existing?.cashChange),
      ),
    );
  }

  Future<void> acknowledgeServerOrder({
    required String id,
    required String payloadJson,
    required DateTime createdAt,
    required String serverFulfillmentStatus,
    int? cashAmountReceived,
    int? cashChange,
  }) async {
    final existing = await orderById(id);
    final fulfillmentStatus =
        existing?.fulfillmentStatus ?? serverFulfillmentStatus;
    final needsFulfillmentSync = fulfillmentStatus != serverFulfillmentStatus;
    await into(pendingOrderOutbox).insertOnConflictUpdate(
      PendingOrderOutboxCompanion.insert(
        idempotencyKey: id,
        payloadJson: payloadJson,
        createdAt: createdAt,
        fulfillmentStatus: Value(fulfillmentStatus),
        syncStatus: Value(needsFulfillmentSync ? 'pending' : 'synced'),
        hasServerCopy: const Value(true),
        needsFulfillmentSync: Value(needsFulfillmentSync),
        cashAmountReceived:
            Value(cashAmountReceived ?? existing?.cashAmountReceived),
        cashChange: Value(cashChange ?? existing?.cashChange),
      ),
    );
  }

  Future<void> markFulfillmentSynced({
    required String id,
    required String payloadJson,
    required String serverFulfillmentStatus,
  }) async {
    final existing = await orderById(id);
    if (existing == null) return;
    final stillNeedsSync =
        existing.fulfillmentStatus != serverFulfillmentStatus;
    await (update(pendingOrderOutbox)
          ..where((row) => row.idempotencyKey.equals(id)))
        .write(PendingOrderOutboxCompanion(
      payloadJson: Value(payloadJson),
      fulfillmentStatus: stillNeedsSync
          ? Value(existing.fulfillmentStatus)
          : Value(serverFulfillmentStatus),
      syncStatus: Value(stillNeedsSync ? 'pending' : 'synced'),
      hasServerCopy: const Value(true),
      needsFulfillmentSync: Value(stillNeedsSync),
    ));
  }

  Future<void> updateSyncStatus(String id, String status,
      {DateTime? attemptedAt}) async {
    final existing = await (select(pendingOrderOutbox)
          ..where((row) => row.idempotencyKey.equals(id)))
        .getSingleOrNull();
    await (update(pendingOrderOutbox)
          ..where((row) => row.idempotencyKey.equals(id)))
        .write(PendingOrderOutboxCompanion(
      syncStatus: Value(status),
      lastAttemptAt:
          attemptedAt == null ? const Value.absent() : Value(attemptedAt),
      attemptCount: attemptedAt == null || existing == null
          ? const Value.absent()
          : Value(existing.attemptCount + 1),
    ));
  }
}

QueryExecutor _openConnection({String name = 'hallo_kafein_pos'}) {
  return driftDatabase(name: name);
}
