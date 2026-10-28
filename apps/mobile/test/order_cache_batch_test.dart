import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/data/local/app_database.dart';
import 'package:hallo_kafein_pos/features/pos/pos_models.dart';

void main() {
  test('caches a whole page of server orders in a single watch emission',
      () async {
    final directory = await Directory.systemTemp.createTemp('pos-cache-page-');
    final database = AppDatabase(NativeDatabase(
      File('${directory.path}/pos.sqlite'),
    ));
    addTearDown(() async {
      await database.close();
      await directory.delete(recursive: true);
    });

    final emissions = <int>[];
    final subscription =
        database.watchOrders().listen((rows) => emissions.add(rows.length));
    await pumpEventQueue();
    emissions.clear();

    final orders = [
      for (var index = 0; index < 40; index++) _serverOrder('order-$index'),
    ];
    final written = await database.cacheServerOrders(orders);
    await pumpEventQueue();
    await subscription.cancel();

    expect(written, 40);
    expect(emissions, isNotEmpty);
    expect(emissions.last, 40);
    expect(
      emissions.length,
      lessThanOrEqualTo(2),
      reason: 'inserting one page must not emit the full list once per order',
    );
  });
}

PosOrder _serverOrder(String id) => PosOrder(
      id: id,
      createdAt: DateTime.utc(2026, 10, 2, 10),
      lines: const [
        OrderLineSnapshot(
          productId: 'latte',
          name: 'Latte',
          quantity: 1,
          unitPrice: 20000,
          total: 20000,
          options: [],
        ),
      ],
      subtotal: 20000,
      discount: 0,
      serviceCharge: 0,
      tax: 2200,
      roundingAdjustment: -200,
      total: 22000,
      paymentMethod: PaymentMethod.cash,
      fulfillmentStatus: FulfillmentStatus.processing,
      syncStatus: SyncStatus.synced,
    );
