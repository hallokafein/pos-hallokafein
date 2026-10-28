import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/data/local/app_database.dart';
import 'package:hallo_kafein_pos/features/pos/pos_api_client.dart';
import 'package:hallo_kafein_pos/features/pos/pos_controller.dart';
import 'package:hallo_kafein_pos/features/pos/pos_models.dart';
import 'package:hallo_kafein_pos/features/pos/pos_order_repository.dart';
import 'package:hallo_kafein_pos/main.dart' show posOrderRepositoryProvider;
import 'package:hallo_kafein_pos/features/pos/pos_repository.dart';

void main() {
  late ProviderContainer container;
  late DriftPosOrderRepository repository;

  setUp(() async {
    repository = DriftPosOrderRepository(AppDatabase(NativeDatabase.memory()));
    container = ProviderContainer(
      overrides: [posOrderRepositoryProvider.overrideWithValue(repository)],
    );
    await container.read(posControllerProvider.future);
  });

  tearDown(() async {
    container.dispose();
    await repository.close();
  });

  test(
      'rejects cached server-catalog checkout while offline and preserves cart',
      () async {
    await repository.close();
    container.dispose();

    final offlineAdapter = _OfflineMenuAdapter();
    final tokenStorage = _MemoryTokenStorage();
    final api = PosApiClient(
      baseUrl: 'https://pos.example.test',
      storage: tokenStorage,
      dio: Dio(BaseOptions(baseUrl: 'https://pos.example.test'))
        ..httpClientAdapter = offlineAdapter,
    );
    await api.setSessionToken('test-token');
    final database = AppDatabase(NativeDatabase.memory());
    await database.saveServerMenuCache([demoProducts.first]);
    repository = DriftPosOrderRepository(database)..api = api;
    container = ProviderContainer(
      overrides: [posOrderRepositoryProvider.overrideWithValue(repository)],
    );
    await container.read(posControllerProvider.future);

    final controller = container.read(posControllerProvider.notifier);
    await controller.setOnline(false);
    controller.addToCart(demoProducts.first, const []);
    await expectLater(
      controller.checkout(method: PaymentMethod.qris),
      throwsStateError,
    );

    expect(await repository.watchOrders().first, isEmpty);
    expect(await database.pendingOrders(), isEmpty);
    expect(controller.current.cart, hasLength(1));
    expect(offlineAdapter.createOrderCalls, 0);
    await api.close();
  });

  test('keeps cart and retries an unknown server outcome with the same key',
      () async {
    await repository.close();
    container.dispose();

    final adapter = _RejectedOrderAdapter()..failWithTransportError = true;
    final storage = _MemoryTokenStorage();
    final api = PosApiClient(
      baseUrl: 'https://pos.example.test',
      storage: storage,
      dio: Dio(BaseOptions(baseUrl: 'https://pos.example.test'))
        ..httpClientAdapter = adapter,
    );
    await api.setSessionToken('test-token');
    repository = DriftPosOrderRepository(AppDatabase(NativeDatabase.memory()))
      ..api = api;
    container = ProviderContainer(
      overrides: [posOrderRepositoryProvider.overrideWithValue(repository)],
    );
    await container.read(posControllerProvider.future);

    final controller = container.read(posControllerProvider.notifier);
    controller.addToCart(demoProducts.first, const []);
    await expectLater(
      controller.checkout(
        method: PaymentMethod.qris,
        discountPresetId: 'automatic',
      ),
      throwsA(isA<DioException>()),
    );

    expect(await repository.watchOrders().first, isEmpty);
    expect(await repository.database.pendingOrders(), isEmpty);
    expect(
        container.read(posControllerProvider).requireValue.cart, hasLength(1));
    final acceptedKey = adapter.submittedIdempotencyKeys.single;
    expect(acceptedKey, isNotEmpty);
    adapter.failWithTransportError = false;
    adapter.orderStatusCode = 201;
    adapter.responseOrderKey = acceptedKey;
    final accepted = await controller.checkout(
      method: PaymentMethod.qris,
      discountPresetId: 'automatic',
    );
    expect(accepted?.id, acceptedKey);
    expect(adapter.submittedIdempotencyKeys, [acceptedKey, acceptedKey]);
    expect(container.read(posControllerProvider).requireValue.cart, isEmpty);
    expect(await repository.database.pendingOrders(), isEmpty);
    await api.close();
  });

  test(
      'persists cash amount/change and completed fulfillment state in demo mode',
      () async {
    final controller = container.read(posControllerProvider.notifier);
    controller.addToCart(demoProducts.first, const []);
    final order = await controller.checkout(
      method: PaymentMethod.cash,
      amountReceived: 50000,
    );

    expect(order, isNotNull);
    expect(order!.subtotalAmount, 28000);
    expect(order.discount, 0);
    expect(order.serviceCharge, 0);
    expect(order.tax, 3080);
    expect(order.roundingAdjustment, -80);
    expect(order.total, 31000);
    expect(order.amountReceived, 50000);
    expect(order.change, 19000);
    expect(order.fulfillmentStatus, FulfillmentStatus.processing,
        reason: 'a new order must reach the queue before it is completed');
    expect(container.read(posControllerProvider).requireValue.cart, isEmpty);
    await controller.markCompleted(order);

    final stored = await repository.watchOrders().first;
    expect(stored.single.fulfillmentStatus, FulfillmentStatus.completed);
    expect(stored.single.change, 19000);
  });

  test('queues durable fulfillment updates for server-backed orders', () async {
    final controller = container.read(posControllerProvider.notifier);
    controller.addToCart(demoProducts.first, const []);
    final order = await controller.checkout(method: PaymentMethod.qris);
    expect(order, isNotNull);

    await repository.database.acknowledgeServerOrder(
      id: order!.id,
      payloadJson: order.encode(),
      createdAt: order.createdAt,
      serverFulfillmentStatus: order.fulfillmentStatus.name,
    );
    await controller.markCompleted(order);

    final stored = await repository.database.orderById(order.id);
    expect(stored?.hasServerCopy, isTrue);
    expect(stored?.needsFulfillmentSync, isTrue);
    expect(stored?.syncStatus, 'pending');
    expect((await repository.database.pendingOrders()).single.idempotencyKey,
        order.id);

    await repository.database.markFulfillmentSynced(
      id: order.id,
      payloadJson: order
          .copyWith(fulfillmentStatus: FulfillmentStatus.completed)
          .encode(),
      serverFulfillmentStatus: FulfillmentStatus.completed.name,
    );
    expect(await repository.database.pendingOrders(), isEmpty);
    expect((await repository.watchOrders().first).single.fulfillmentStatus,
        FulfillmentStatus.completed);
  });

  test('saves owner pricing and applies it to the next cashier product',
      () async {
    final controller = container.read(posControllerProvider.notifier);
    final product = demoProducts.first;

    await controller.saveMenuPricing(
      product: product,
      hpp: 8000,
      targetMarginPercent: 60,
    );
    await Future<void>.delayed(Duration.zero);

    final updated = container.read(menuProvider).first;
    expect(updated.id, product.id);
    expect(updated.price, 20000);
    expect(updated.hpp, 8000);
    expect(updated.targetMarginPercent, 60);

    controller.addToCart(updated, const []);
    final order = await controller.checkout(method: PaymentMethod.qris);
    expect(order!.lines.single.unitPrice, 20000);

    final pricing = await repository.watchMenuPricing().first;
    expect(pricing.single.salePrice, 20000);
  });

  test(
      'persists ingredients and recipes and recalculates HPP when cost changes',
      () async {
    final controller = container.read(posControllerProvider.notifier);
    const beans = Ingredient(
      id: 'beans',
      name: 'Biji kopi',
      packageQuantity: 1000,
      packagePrice: 85000,
      unit: 'g',
    );
    await controller.saveIngredient(beans);
    await controller.saveRecipeLines('aren-latte', const [
      RecipeLine(productId: 'aren-latte', ingredientId: 'beans', quantity: 18),
    ]);
    expect(
      () => controller.saveRecipeLines('aren-latte', const [
        RecipeLine(
            productId: 'aren-latte', ingredientId: 'beans', quantity: 1001),
      ]),
      throwsArgumentError,
    );

    expect(container.read(menuProvider).first.hpp, 1530);
    final baseProduct = container.read(menuProvider).first;
    controller.addToCart(baseProduct, const []);
    await controller.saveMenuPricing(
      product: baseProduct,
      hpp: 1530,
      targetMarginPercent: 60,
    );
    expect(container.read(menuProvider).first.price, 3825);
    expect(container.read(posControllerProvider).requireValue.subtotal, 28000);

    final existingOrder = await controller.checkout(method: PaymentMethod.qris);
    expect(existingOrder!.lines.single.unitPrice, 28000);

    controller.addToCart(container.read(menuProvider).first, const []);
    final nextOrder = await controller.checkout(method: PaymentMethod.qris);
    expect(nextOrder!.lines.single.unitPrice, 3825);

    await controller.saveIngredient(const Ingredient(
      id: 'beans',
      name: 'Biji kopi',
      packageQuantity: 1000,
      packagePrice: 90000,
      unit: 'g',
    ));
    expect(container.read(menuProvider).first.hpp, 1620);
    expect(container.read(menuProvider).first.price, 3825,
        reason:
            'new HPP should recommend, not silently apply, a new sale price');

    final savedIngredients = await repository.watchIngredients().first;
    final savedRecipes = await repository.watchRecipeLines().first;
    expect(savedIngredients.single.packagePrice, 90000);
    expect(savedRecipes.single.quantity, 18);
  });

  test('records QRIS as the operator selected method', () async {
    final controller = container.read(posControllerProvider.notifier);
    controller.addToCart(demoProducts.first, const []);
    final order = await controller.checkout(method: PaymentMethod.qris);

    expect(order, isNotNull);
    expect(order!.paymentMethod, PaymentMethod.qris);
    expect(order.syncStatus, SyncStatus.pending);
    expect((await repository.watchOrders().first).single.paymentMethod,
        PaymentMethod.qris);
  });

  test('rejects cash amount below total without clearing the cart', () async {
    final controller = container.read(posControllerProvider.notifier);
    controller.addToCart(demoProducts.first, const []);
    final order = await controller.checkout(
      method: PaymentMethod.cash,
      amountReceived: 30000,
    );

    expect(order, isNull);
    expect((await repository.watchOrders().first), isEmpty);
    expect(
        container.read(posControllerProvider).requireValue.cart, hasLength(1));
  });
}

class _MemoryTokenStorage implements PosTokenStorage {
  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> delete(String key) async {}
}

class _RejectedOrderAdapter implements HttpClientAdapter {
  int orderStatusCode = 409;
  bool failWithTransportError = false;
  String? responseOrderKey;
  String? acceptedIdempotencyKey;
  final List<String> submittedIdempotencyKeys = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == '/api/v1/menu') {
      return ResponseBody.fromString(
        '[{"id":"aren-latte","code":"aren-latte","name":"Latte","category":"Coffee","description":"","price":28000,"accent":12027994,"active":true,"modifierGroups":[]}]',
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType]
        },
      );
    }
    if (options.path == '/api/v1/orders' && options.method == 'POST') {
      final payload = options.data as Map<String, dynamic>;
      final key = payload['idempotencyKey'] as String;
      submittedIdempotencyKeys.add(key);
      if (failWithTransportError) {
        acceptedIdempotencyKey = key;
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        );
      }
      if (orderStatusCode < 400) {
        return ResponseBody.fromString(
          jsonEncode({
            'id': responseOrderKey,
            'createdAt': payload['createdAt'],
            'paymentMethod': 'qris',
            'fulfillmentStatus': 'processing',
            'syncStatus': 'synced',
            'subtotal': 28000,
            'discount': 0,
            'serviceCharge': 0,
            'tax': 3080,
            'total': 31080,
            'lines': [
              {
                'productId': 'aren-latte',
                'name': 'Latte',
                'quantity': 1,
                'unitPrice': 28000,
                'total': 28000,
                'options': [],
                'modifierIds': [],
              },
            ],
          }),
          orderStatusCode,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType]
          },
        );
      }
      acceptedIdempotencyKey = key;
      return ResponseBody.fromString(
        '{"message":"invalid order"}',
        orderStatusCode,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType]
        },
      );
    }
    return ResponseBody.fromString(
      '{"orders":[],"nextCursor":null}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType]
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _OfflineMenuAdapter implements HttpClientAdapter {
  int createOrderCalls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == '/api/v1/orders' && options.method == 'POST') {
      createOrderCalls += 1;
    }
    return ResponseBody.fromString(
      '{"message":"offline"}',
      503,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
