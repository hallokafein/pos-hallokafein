import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/pos_api_client.dart';
import 'package:hallo_kafein_pos/features/pos/pos_models.dart';

void main() {
  test('follows order pagination using the API-provided cursor', () async {
    final cursors = <String?>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://pos.example.test'))
      ..httpClientAdapter = _JsonAdapter((request) async {
        final cursor = request.queryParameters['cursor'] as String?;
        cursors.add(cursor);
        return cursor == null
            ? _jsonResponse({
                'orders': [_orderJson('HK-order-001')],
                'nextCursor': 'HK-order-001',
              })
            : _jsonResponse({
                'orders': [_orderJson('HK-order-002')],
                'nextCursor': null,
              });
      });
    final api = PosApiClient(
      baseUrl: 'https://pos.example.test',
      storage: _MemoryTokenStorage(),
      dio: dio,
    );
    addTearDown(api.close);
    await api.setSessionToken('test-token');

    final orders = await api.fetchOrders();

    expect(cursors, [null, 'HK-order-001']);
    expect(orders.map((order) => order.id), ['HK-order-001', 'HK-order-002']);
  });

  test('decodes server catalog including modifier group constraints', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://pos.example.test'))
      ..httpClientAdapter = _JsonAdapter((_) async => _jsonResponse([
            {
              'id': 'aren-latte',
              'code': 'aren-latte',
              'name': 'Kopi susu server',
              'category': 'Kopi susu',
              'description': 'Dari menu server',
              'price': 30000,
              'accent': 12027994,
              'active': true,
              'modifierGroups': [
                {
                  'id': 'milk',
                  'title': 'Susu',
                  'required': true,
                  'maxSelections': 1,
                  'options': [
                    {
                      'id': 'oat',
                      'name': 'Oat milk',
                      'priceAdjustment': 8000,
                    },
                  ],
                },
              ],
            },
          ]));
    final api = PosApiClient(
      baseUrl: 'https://pos.example.test',
      storage: _MemoryTokenStorage(),
      dio: dio,
    );
    addTearDown(api.close);
    await api.setSessionToken('test-token');

    final menu = await api.fetchMenu();

    expect(menu.single.price, 30000);
    expect(
        menu.single.modifierGroups.single.options.single.priceAdjustment, 8000);
  });

  test('decodes active cashier items with no modifiers', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://pos.example.test'))
      ..httpClientAdapter = _JsonAdapter((_) async => _jsonResponse([
            {
              'id': 'kopi-susu-baru',
              'code': 'kopi-susu-baru',
              'name': 'Kopi Susu Baru',
              'category': 'Menu',
              'description': '',
              'price': 135,
              'active': true,
              'modifierGroups': <Object?>[],
            },
          ]));
    final api = PosApiClient(
      baseUrl: 'https://pos.example.test',
      storage: _MemoryTokenStorage(),
      dio: dio,
    );
    addTearDown(api.close);
    await api.setSessionToken('test-token');

    final menu = await api.fetchMenu();

    expect(menu.single.id, 'kopi-susu-baru');
    expect(menu.single.name, 'Kopi Susu Baru');
    expect(menu.single.price, 135);
    expect(menu.single.available, isTrue);
    expect(menu.single.modifierGroups, isEmpty);
  });

  test('order POST contains only identifiers and quantity, not client prices',
      () async {
    Map<String, dynamic>? payload;
    final dio = Dio(BaseOptions(baseUrl: 'https://pos.example.test'))
      ..httpClientAdapter = _JsonAdapter((request) async {
        payload = (request.data as Map).cast<String, dynamic>();
        return _jsonResponse(_orderJson('HK-order-003'));
      });
    final api = PosApiClient(
      baseUrl: 'https://pos.example.test',
      storage: _MemoryTokenStorage(),
      dio: dio,
    );
    addTearDown(api.close);
    await api.setSessionToken('test-token');

    await api.createOrder(_order('HK-order-003'));

    final line = (payload!['lines'] as List).single as Map;
    expect(line['productId'], 'espresso');
    expect(line['quantity'], 1);
    expect(line['modifierIds'], ['oat']);
    expect(line.containsKey('unitPrice'), isFalse);
    expect(line.containsKey('total'), isFalse);
    expect(payload!.containsKey('subtotal'), isFalse);
    expect(payload!.containsKey('total'), isFalse);
    expect(payload!.containsKey('fulfillmentStatus'), isFalse);
  });
}

Map<String, Object?> _orderJson(String id) => {
      'id': id,
      'createdAt': '2026-10-02T00:00:00.000Z',
      'paymentMethod': 'qris',
      'fulfillmentStatus': 'processing',
      'subtotal': 100,
      'discount': 0,
      'serviceCharge': 0,
      'tax': 0,
      'roundingAdjustment': 0,
      'total': 100,
      'amountReceived': null,
      'change': null,
      'lines': [
        {
          'productId': 'espresso',
          'name': 'Espresso',
          'quantity': 1,
          'unitPrice': 100,
          'total': 100,
          'options': ['Oat milk'],
          'modifierIds': ['oat'],
        },
      ],
    };

PosOrder _order(String id) => PosOrder(
      id: id,
      createdAt: DateTime.utc(2026, 10, 2),
      lines: const [
        OrderLineSnapshot(
          productId: 'espresso',
          name: 'Nama harga manipulasi',
          quantity: 1,
          unitPrice: 1,
          total: 1,
          options: ['Oat milk'],
          modifierIds: ['oat'],
        ),
      ],
      subtotal: 1,
      discount: 0,
      serviceCharge: 0,
      tax: 0,
      total: 1,
      paymentMethod: PaymentMethod.qris,
      fulfillmentStatus: FulfillmentStatus.processing,
      syncStatus: SyncStatus.pending,
    );

class _MemoryTokenStorage implements PosTokenStorage {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

class _JsonAdapter implements HttpClientAdapter {
  _JsonAdapter(this.respond);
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

ResponseBody _jsonResponse(Object? body) => ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType]
      },
    );
