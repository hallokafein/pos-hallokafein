import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/data/local/app_database.dart';
import 'package:hallo_kafein_pos/features/pos/pos_api_client.dart';
import 'package:hallo_kafein_pos/features/pos/pos_models.dart';
import 'package:hallo_kafein_pos/features/pos/pos_order_repository.dart';

void main() {
  late AppDatabase database;
  late Directory tempDirectory;
  late PosApiClient client;
  late DriftPosOrderRepository repository;
  late PosOrder pendingOrder;
  var createCalls = 0;
  final orderListFrom = <String?>[];

  setUp(() async {
    createCalls = 0;
    orderListFrom.clear();
    tempDirectory = await Directory.systemTemp.createTemp('pos-offline-it-');
    final databaseFile = File('${tempDirectory.path}/pos.sqlite');
    database = AppDatabase(NativeDatabase(databaseFile));
    final dio = Dio(BaseOptions(baseUrl: 'https://pos.example.test'))
      ..httpClientAdapter = _RecoveryAdapter((request) async {
        if (request.path == '/api/v1/menu') {
          return _jsonResponse([_menuJson()]);
        }
        if (request.path == '/api/v1/orders' && request.method == 'POST') {
          createCalls += 1;
          final body = request.data as Map<String, dynamic>;
          return _jsonResponse(
            _serverOrderJson(body['idempotencyKey'] as String),
          );
        }
        if (request.path == '/api/v1/orders' && request.method == 'GET') {
          orderListFrom.add(request.uri.queryParameters['from']);
          return _jsonResponse({
            'orders': [_serverOrderJson('server-only-order')],
            'nextCursor': null,
          });
        }
        throw StateError(
          'Unexpected API request ${request.method} ${request.path}',
        );
      });
    client = PosApiClient(
      baseUrl: 'https://pos.example.test',
      storage: _MemoryTokenStorage(),
      dio: dio,
    );
    await client.setSessionToken('integration-token');
    repository = DriftPosOrderRepository(database)..api = client;
    repository.setOnline(false);
    pendingOrder = _localOrder();
    await database.saveOrder(
      pendingOrder.id,
      pendingOrder.encode(),
      pendingOrder.createdAt,
      fulfillmentStatus: pendingOrder.fulfillmentStatus.name,
      syncStatus: pendingOrder.syncStatus.name,
      cashAmountReceived: pendingOrder.amountReceived,
      cashChange: pendingOrder.change,
    );
    await repository.close();

    // Reopen the SQLite file as the app does after a process restart.
    database = AppDatabase(NativeDatabase(databaseFile));
    repository = DriftPosOrderRepository(database)..api = client;
  });

  tearDown(() async {
    await repository.close();
    await tempDirectory.delete(recursive: true);
    await client.close();
  });

  test(
      'retains an unsent order through restart without blind server submission',
      () async {
    final beforeRecovery = await repository.watchOrders().first;
    expect(beforeRecovery.single.id, pendingOrder.id);
    expect(beforeRecovery.single.syncStatus, SyncStatus.pending);
    expect(createCalls, 0);

    repository.setOnline(true);
    await repository.refreshServerOrders();

    final persisted = await database.orderById(pendingOrder.id);
    expect(createCalls, 0);
    expect(persisted?.hasServerCopy, isFalse);
    expect(persisted?.syncStatus, 'pending');
    expect(persisted?.cashAmountReceived, 130000);
    expect(persisted?.cashChange, 7900);
    final cachedOrders = await repository.watchOrders().first;
    expect(cachedOrders, hasLength(2));
    expect(
        cachedOrders.firstWhere((order) => order.id == pendingOrder.id).total,
        122100);

    final serverOrders = await repository.watchOrders().first;
    expect(
        serverOrders.map((order) => order.id), contains('server-only-order'));
    await repository.refreshServerOrders();
    expect(
      createCalls,
      0,
      reason: 'legacy unsent order requires manual key lookup/recovery',
    );
  });

  test('refreshes only orders newer than the newest cached server order',
      () async {
    await repository.refreshServerOrders();
    expect(orderListFrom, [null]);

    await repository.refreshServerOrders();
    final from = orderListFrom.last;
    expect(from, isNotNull);
    expect(
      DateTime.parse(from!).isBefore(DateTime.utc(2026, 10, 2, 10)),
      isTrue,
      reason: 'the overlapping window must start shortly before the newest '
          'cached order',
    );
  });

  test('reconciles server orders without automatically resending local orders',
      () async {
    await (database.delete(database.pendingOrderOutbox)
          ..where((row) => row.idempotencyKey.equals(pendingOrder.id)))
        .go();
    await repository.refreshServerOrders();

    final restored = await database.orderById('server-only-order');
    expect(restored?.hasServerCopy, isTrue);
    expect(restored?.syncStatus, 'synced');
    expect(restored?.cashAmountReceived, 130000);
    expect(restored?.cashChange, 7900);
    expect((await repository.watchOrders().first).length, 1);
    expect(createCalls, 0);
  });
}

class _MemoryTokenStorage implements PosTokenStorage {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

class _RecoveryAdapter implements HttpClientAdapter {
  _RecoveryAdapter(this.respond);

  final Future<ResponseBody> Function(RequestOptions request) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      respond(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Object? data) => ResponseBody.fromString(
      jsonEncode(data),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

Map<String, Object?> _menuJson() => {
      'id': 'latte',
      'code': 'latte',
      'name': 'Latte',
      'price': 100000,
      'category': 'Kopi',
      'description': 'Test catalog',
      'accent': 12027994,
      'active': true,
      'modifierGroups': [
        {
          'id': 'milk',
          'title': 'Milk',
          'required': true,
          'maxSelections': 1,
          'options': [
            {'id': 'oat', 'name': 'Oat', 'priceAdjustment': 10000},
          ],
        },
      ],
    };

Map<String, Object?> _serverOrderJson(String id) => {
      'id': id,
      'createdAt': '2026-10-02T10:00:00.000Z',
      'paymentMethod': 'cash',
      'fulfillmentStatus': 'processing',
      'subtotal': 110000,
      'discount': 0,
      'serviceCharge': 0,
      'tax': 12100,
      'total': 122100,
      'amountReceived': 130000,
      'change': 7900,
      'lines': [
        {
          'productId': 'latte',
          'name': 'Latte',
          'quantity': 1,
          'unitPrice': 110000,
          'total': 110000,
          'options': ['Oat'],
          'modifierIds': ['oat'],
        },
      ],
    };

PosOrder _localOrder() => PosOrder(
      id: 'offline-order-001',
      createdAt: DateTime.utc(2026, 10, 2, 10),
      lines: const [
        OrderLineSnapshot(
          productId: 'latte',
          name: 'Latte local snapshot',
          quantity: 1,
          unitPrice: 110000,
          total: 110000,
          options: ['Oat'],
          modifierIds: ['oat'],
        ),
      ],
      subtotal: 110000,
      discount: 0,
      serviceCharge: 0,
      tax: 12100,
      total: 122100,
      paymentMethod: PaymentMethod.cash,
      fulfillmentStatus: FulfillmentStatus.processing,
      syncStatus: SyncStatus.pending,
      amountReceived: 130000,
      change: 7900,
    );
