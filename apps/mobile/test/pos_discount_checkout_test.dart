import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/checkout_screen.dart';
import 'package:hallo_kafein_pos/features/pos/pos_api_client.dart';
import 'package:hallo_kafein_pos/features/pos/pos_controller.dart';
import 'package:hallo_kafein_pos/features/pos/pos_models.dart';

void main() {
  testWidgets('does not repeatedly request a quote that has failed',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 1200);
    final api = _QueuedDiscountQuoteApi();
    final container = ProviderContainer(
      overrides: [
        posControllerProvider
            .overrideWith(_ServerCatalogCheckoutController.new),
        posApiClientProvider.overrideWithValue(api),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(api.close);
    await container.read(posControllerProvider.future);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: CheckoutScreen())),
    ));
    await tester.pump();
    expect(api.requests, hasLength(1));

    api.fail(0);
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(api.requests, hasLength(1),
        reason: 'a failure should not trigger an unbounded render/retry loop');
    expect(
        find.textContaining('Diskon otomatis tidak tersedia'), findsOneWidget);
    expect(
        find.byKey(const ValueKey('discount-online-required')), findsNothing);
    expect(find.byKey(const ValueKey('automatic-discount-pending')),
        findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets(
    'requotes automatic discounts after cart changes and ignores a stale quote',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 1200);
      final api = _QueuedDiscountQuoteApi();
      final container = ProviderContainer(
        overrides: [
          posControllerProvider
              .overrideWith(_ServerCatalogCheckoutController.new),
          posApiClientProvider.overrideWithValue(api),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(api.close);
      await container.read(posControllerProvider.future);

      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: CheckoutScreen()),
        ),
      ));
      await tester.pump();

      expect(api.requests, hasLength(1));
      expect(api.requests.single.single['quantity'], 1);
      expect(find.byKey(const ValueKey('automatic-discount-loading')),
          findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('checkout-increase-latte:')));
      await tester.pump();
      expect(
        container.read(posControllerProvider).requireValue.cart.single.quantity,
        2,
      );
      expect(find.byKey(const ValueKey('automatic-discount-promo-latte')),
          findsNothing,
          reason:
              'a quote for the previous cart must never display as current');

      api.complete(0, _quote(subtotal: 28000, discount: 2800));
      await tester.pump();
      await tester.pump();

      expect(api.requests, hasLength(2));
      expect(api.requests[1].single['quantity'], 2);
      expect(find.byKey(const ValueKey('automatic-discount-promo-latte')),
          findsNothing,
          reason: 'the stale response must not replace the updated cart quote');
      expect(find.text('Rp62.000'), findsOneWidget,
          reason:
              'until the updated quote arrives, the prior cart quote is not used');

      api.complete(1, _quote(subtotal: 56000, discount: 11200));
      await tester.pump();
      await tester.pump();

      expect(
        find.text('Promo Latte · potongan Rp11.200'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('automatic-discount-loading')),
        findsNothing,
      );
      expect(find.text('- Rp11.200'), findsOneWidget,
          reason: 'the quoted discount is reflected in the checkout bill');
      expect(find.text('Rp50.000'), findsOneWidget,
          reason: 'the payable total uses the updated discounted quote');
      expect(find.text('Rp62.000'), findsNothing,
          reason: 'the old cart total is replaced by the refreshed quote');
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    },
  );
}

Map<String, dynamic> _quote({
  required int subtotal,
  required int discount,
}) {
  final discountedSubtotal = subtotal - discount;
  final tax = (discountedSubtotal * 11 + 50) ~/ 100;
  final rawTotal = discountedSubtotal + tax;
  final total = ((rawTotal + 500) ~/ 1000) * 1000;
  return {
    'subtotal': subtotal,
    'discount': discount,
    'serviceCharge': 0,
    'tax': tax,
    'roundingAdjustment': total - rawTotal,
    'total': total,
    'appliedPresets': [
      {
        'id': 'promo-latte',
        'name': 'Promo Latte',
        'amount': discount,
      },
    ],
  };
}

class _QueuedDiscountQuoteApi extends PosApiClient {
  _QueuedDiscountQuoteApi() : super(baseUrl: 'https://pos.example.test');

  @override
  bool get isOfflineSession => false;

  final requests = <List<Map<String, Object?>>>[];
  final _responses = <Completer<Map<String, dynamic>>>[];

  @override
  Future<Map<String, dynamic>> quoteDiscount(
    List<Map<String, Object?>> lines,
  ) {
    requests.add(lines);
    final response = Completer<Map<String, dynamic>>();
    _responses.add(response);
    return response.future;
  }

  void complete(int index, Map<String, dynamic> quote) =>
      _responses[index].complete(quote);

  void fail(int index) =>
      _responses[index].completeError(StateError('offline'));
}

class _ServerCatalogCheckoutController extends PosController {
  @override
  Future<PosState> build() async {
    const latte = Product(
      id: 'latte',
      name: 'Latte',
      category: 'Kopi',
      description: '',
      price: 28000,
      accent: 0xff315b49,
      modifierGroups: [],
    );
    return const PosState(
      cart: [
        CartLine(
          id: 'latte:',
          product: latte,
          options: [],
          quantity: 1,
        ),
      ],
      serverMenu: [latte],
      usesServerCatalog: true,
      isOnline: true,
    );
  }
}
