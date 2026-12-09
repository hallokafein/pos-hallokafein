import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/pos_models.dart';
import 'package:hallo_kafein_pos/features/pos/pos_session.dart';
import 'package:hallo_kafein_pos/features/pos/queue_history_screen.dart';

PosOrder _order({required FulfillmentStatus fulfillmentStatus}) => PosOrder(
      id: 'order-1',
      createdAt: DateTime(2026, 10, 1, 9),
      lines: [
        OrderLineSnapshot(
          productId: 'menu-1',
          name: 'Espresso',
          quantity: 1,
          unitPrice: 25000,
          total: 25000,
          options: const [],
        ),
      ],
      total: 25000,
      paymentMethod: PaymentMethod.cash,
      fulfillmentStatus: fulfillmentStatus,
      syncStatus: SyncStatus.synced,
    );

PosSession _session({DateTime? ownerModeExpiresAt}) => PosSession(
      accessToken: 'test-token',
      email: 'user@example.test',
      name: 'Pengguna',
      role: 'BARISTA',
      accountRole: 'OWNER',
      ownerModeExpiresAt: ownerModeExpiresAt,
      outletId: 'outlet-1',
      outletName: 'Outlet',
      expiresAt: DateTime.now().add(const Duration(days: 1)),
    );

Widget _app(PosOrder order, PosSession session) => ProviderScope(
      overrides: [
        posSessionProvider.overrideWith(() => _SessionNotifier(session)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => OrderDetailsDialog(order: order),
              ),
              child: const Text('Buka detail'),
            ),
          ),
        ),
      ),
    );

Future<void> _openDialog(WidgetTester tester) async {
  await tester.tap(find.text('Buka detail'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('hides the refund button when owner mode is off', (tester) async {
    await tester.pumpWidget(_app(
      _order(fulfillmentStatus: FulfillmentStatus.completed),
      _session(),
    ));
    await _openDialog(tester);

    expect(find.text('Catat refund'), findsNothing);
    expect(find.text('Void pesanan'), findsNothing);
  });

  testWidgets('shows the refund button when owner mode is on', (tester) async {
    await tester.pumpWidget(_app(
      _order(fulfillmentStatus: FulfillmentStatus.completed),
      _session(ownerModeExpiresAt: DateTime.now().add(const Duration(minutes: 15))),
    ));
    await _openDialog(tester);

    expect(find.text('Catat refund'), findsOneWidget);
  });

  testWidgets('shows the void button when owner mode is on', (tester) async {
    await tester.pumpWidget(_app(
      _order(fulfillmentStatus: FulfillmentStatus.processing),
      _session(ownerModeExpiresAt: DateTime.now().add(const Duration(minutes: 15))),
    ));
    await _openDialog(tester);

    expect(find.text('Void pesanan'), findsOneWidget);
  });
}

class _SessionNotifier extends PosSessionNotifier {
  _SessionNotifier(this._session);

  final PosSession _session;

  @override
  PosSession? build() => _session;
}
