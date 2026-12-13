import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/nutrition_ocr_service.dart';
import 'package:hallo_kafein_pos/features/pos/owner_inventory_screen.dart';
import 'package:hallo_kafein_pos/features/pos/pos_api_client.dart';
import 'package:hallo_kafein_pos/features/pos/pos_session.dart';
import 'package:hallo_kafein_pos/shared/app_theme.dart';

void main() {
  testWidgets('filters inventory by category and restores all items',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 800);
    final adapter = _InventoryAdapter()
      ..items = [
        ..._InventoryAdapter().items,
        {
          'id': 'cup-small',
          'name': 'Cup kecil',
          'category': 'Kemasan',
          'baseUnit': 'EACH',
          'onHand': '20',
          'reorderLevel': '0',
          'averageUnitCost': '500',
          'isActive': true,
        },
        {
          'id': 'cup-lid',
          'name': 'Tutup cup',
          'category': 'Kemasan',
          'baseUnit': 'EACH',
          'onHand': '20',
          'reorderLevel': '0',
          'averageUnitCost': '100',
          'isActive': true,
        },
        {
          'id': 'milk-item',
          'name': 'Susu full cream',
          'category': '  susu  ',
          'baseUnit': 'MILLILITER',
          'onHand': '1000',
          'reorderLevel': '0',
          'averageUnitCost': '35',
          'isActive': true,
        },
        {
          'id': 'straw-item',
          'name': 'Sedotan',
          'category': '  ',
          'baseUnit': 'EACH',
          'onHand': '30',
          'reorderLevel': '0',
          'averageUnitCost': '50',
          'isActive': true,
        },
      ];
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('5 total'), findsOneWidget);
    expect(find.text('Filter kategori'), findsOneWidget);
    final filterRow = tester.getRect(
      find.byKey(const ValueKey('inventory-category-filter-scroll')),
    );
    expect(filterRow.top, greaterThanOrEqualTo(0));
    expect(filterRow.bottom, lessThan(tester.view.physicalSize.height));
    expect(
        find.byKey(const ValueKey('inventory-category-all')), findsOneWidget);
    expect(find.byKey(const ValueKey('inventory-category-kemasan')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey('inventory-category-susu')), findsOneWidget,
        reason: 'category labels normalize whitespace and case');
    expect(find.byKey(const ValueKey('inventory-category-lainnya')),
        findsOneWidget);
    expect(find.text('Biji kopi'), findsOneWidget);
    expect(find.text('Cup kecil'), findsOneWidget);
    expect(find.text('Tutup cup'), findsOneWidget);
    expect(find.text('Susu full cream'), findsOneWidget);
    expect(find.text('Sedotan'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('inventory-category-kemasan')));
    await tester.pumpAndSettle();
    expect(find.text('5 total'), findsOneWidget,
        reason: 'the header continues to count all inventory items');
    expect(find.text('Cup kecil'), findsOneWidget);
    expect(find.text('Tutup cup'), findsOneWidget);
    expect(find.text('Biji kopi'), findsNothing);
    expect(find.text('Susu full cream'), findsNothing);
    expect(find.text('Sedotan'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('inventory-category-lainnya')));
    await tester.pumpAndSettle();
    expect(find.text('Sedotan'), findsOneWidget,
        reason: 'items without a category appear under Lainnya');
    expect(find.text('Cup kecil'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('inventory-category-all')));
    await tester.pumpAndSettle();
    expect(find.text('5 total'), findsOneWidget);
    expect(find.text('Cup kecil'), findsOneWidget);
    expect(find.text('Biji kopi'), findsOneWidget);
    expect(find.text('Susu full cream'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('modifier form supports inventory-backed and manual options',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 900);
    final adapter = _InventoryAdapter(includeMilk: true);
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: OwnerInventoryScreen())),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tambahan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buat grup tambahan'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('modifier-option-name-0')), findsNothing,
        reason: 'options are only created after an explicit tap');
    expect(find.byKey(const ValueKey('modifier-add-option')), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('modifier-group-title')), 'Pilihan susu');
    final addOption = find.byKey(const ValueKey('modifier-add-option'));
    for (var index = 0; index < 3; index++) {
      await tester.ensureVisible(addOption);
      await tester.tap(addOption);
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const ValueKey('modifier-option-count')), findsOneWidget);
    final optionsScroll = find.byKey(const ValueKey('modifier-options-scroll'));
    await tester.drag(optionsScroll, const Offset(0, -1500));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('modifier-option-card-2')), findsOneWidget);
    await tester.drag(optionsScroll, const Offset(0, 1500));
    await tester.pumpAndSettle();

    final inventorySource =
        find.byKey(const ValueKey('modifier-option-source-inventory-0'));
    await tester.ensureVisible(inventorySource);
    await tester.tap(inventorySource);
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('modifier-inventory-item-milk-1')));
    await tester.pumpAndSettle();
    final inventoryPrice =
        find.byKey(const ValueKey('modifier-option-price-0'));
    await tester.ensureVisible(inventoryPrice);
    await tester.enterText(inventoryPrice, '5000');

    final manualName1 = find.byKey(const ValueKey('modifier-option-name-1'));
    await tester.ensureVisible(manualName1);
    await tester.enterText(manualName1, 'Panas');
    final manualName2 = find.byKey(const ValueKey('modifier-option-name-2'));
    await tester.ensureVisible(manualName2);
    await tester.enterText(manualName2, 'Dingin');
    final saveGroup = find.byKey(const ValueKey('modifier-form-save'));
    await tester.tap(saveGroup);
    await tester.pumpAndSettle();

    final request = adapter.requests.lastWhere((request) =>
        request.method == 'POST' &&
        request.path.endsWith('/menu/modifier-groups'));
    final payload = Map<String, dynamic>.from(request.data as Map);
    expect(payload['options'], [
      {
        'name': 'Susu full cream',
        'priceAdjustment': 5000,
        'inventoryItemId': 'milk-1'
      },
      {'name': 'Panas', 'priceAdjustment': 0},
      {'name': 'Dingin', 'priceAdjustment': 0},
    ]);

    await tester.tap(find.text('Resep & Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Latte'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
        find.byKey(const ValueKey('recipe-modifier-group-modifier-group-1')));
    await tester.tap(
        find.byKey(const ValueKey('recipe-modifier-group-modifier-group-1')));
    await tester.pumpAndSettle();
    expect(find.text('Susu full cream'), findsWidgets);
    final quantity = find.byKey(const ValueKey('milk-1:modifier-option-1'));
    expect(quantity, findsOneWidget);
    await tester.enterText(quantity, '30');
    await tester
        .ensureVisible(find.widgetWithText(FilledButton, 'Simpan resep'));
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan resep'));
    await tester.pumpAndSettle();
    final recipeSave = adapter.requests.lastWhere((request) =>
        request.method == 'PATCH' &&
        request.path.endsWith('/inventory/recipes/recipe-id'));
    final lines = (recipeSave.data as Map<String, dynamic>)['lines'] as List;
    expect(
      lines.any((line) =>
          line['inventoryItemId'] == 'inventory-1' &&
          line['modifierId'] == 'oat' &&
          line['quantity'] == 10.0),
      isTrue,
    );
    expect(
      lines.any((line) =>
          line['inventoryItemId'] == 'milk-1' &&
          line['modifierId'] == 'modifier-option-1' &&
          line['quantity'] == 30.0),
      isTrue,
    );
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('Barista can see and use inventory category filters',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 740);
    final adapter = _InventoryAdapter()
      ..items = [
        ..._InventoryAdapter().items,
        {
          'id': 'cup-small',
          'name': 'Cup kecil',
          'category': 'Kemasan',
          'baseUnit': 'EACH',
          'onHand': '20',
          'reorderLevel': '0',
          'averageUnitCost': '500',
          'isActive': true,
        },
      ];
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_BaristaSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Filter kategori'), findsOneWidget);
    expect(find.text('Biji kopi'), findsOneWidget);
    expect(find.text('Cup kecil'), findsOneWidget);
    final filterRow = tester.getRect(
      find.byKey(const ValueKey('inventory-category-filter-scroll')),
    );
    expect(filterRow.top, greaterThanOrEqualTo(0));
    expect(filterRow.bottom, lessThan(tester.view.physicalSize.height));

    await tester.tap(find.byKey(const ValueKey('inventory-category-kemasan')));
    await tester.pumpAndSettle();
    expect(find.text('Cup kecil'), findsOneWidget);
    expect(find.text('Biji kopi'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('inventory-category-kopi')));
    await tester.pumpAndSettle();
    expect(find.text('Biji kopi'), findsOneWidget);
    expect(find.text('Cup kecil'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('inventory-category-all')));
    await tester.pumpAndSettle();
    expect(find.text('Biji kopi'), findsOneWidget);
    expect(find.text('Cup kecil'), findsOneWidget);
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('Barista can filter recipes by their menu category',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 800);
    final adapter = _InventoryAdapter()
      ..recipes = [
        {
          'id': 'recipe-coffee',
          'code': 'coffee-menu',
          'name': 'Latte kategori',
          'category': 'Coffee',
          'menuCode': null,
          'menuName': null,
          'inventoryTracked': true,
          'targetMarginPercent': 0,
          'lines': <Map<String, dynamic>>[],
          'components': <Map<String, dynamic>>[],
        },
        {
          'id': 'recipe-tea',
          'code': 'tea-menu',
          'name': 'Teh kategori',
          'category': 'Teh',
          'menuCode': null,
          'menuName': null,
          'inventoryTracked': true,
          'targetMarginPercent': 0,
          'lines': <Map<String, dynamic>>[],
          'components': <Map<String, dynamic>>[],
        },
        {
          'id': 'recipe-no-category',
          'code': 'uncategorized-menu',
          'name': 'Menu tanpa kategori',
          'category': ' ',
          'menuCode': null,
          'menuName': null,
          'inventoryTracked': true,
          'targetMarginPercent': 0,
          'lines': <Map<String, dynamic>>[],
          'components': <Map<String, dynamic>>[],
        },
      ];
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_BaristaSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resep & Menu'));
    await tester.pumpAndSettle();

    expect(find.text('3 resep'), findsOneWidget);
    expect(find.text('Filter kategori'), findsOneWidget);
    expect(find.text('Latte kategori'), findsOneWidget);
    expect(find.text('Teh kategori'), findsOneWidget);
    expect(find.text('Menu tanpa kategori'), findsOneWidget);
    final filterRow = tester.getRect(
      find.byKey(const ValueKey('recipe-category-filter-scroll')),
    );
    expect(filterRow.top, greaterThanOrEqualTo(0));
    expect(filterRow.bottom, lessThan(tester.view.physicalSize.height));
    expect(find.byKey(const ValueKey('recipe-category-all')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('recipe-category-coffee')), findsOneWidget);
    expect(find.byKey(const ValueKey('recipe-category-teh')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('recipe-category-lainnya')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('recipe-category-teh')));
    await tester.pumpAndSettle();
    expect(find.text('Teh kategori'), findsOneWidget);
    expect(find.text('Latte kategori'), findsNothing);
    expect(find.text('Menu tanpa kategori'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('recipe-category-lainnya')));
    await tester.pumpAndSettle();
    expect(find.text('Menu tanpa kategori'), findsOneWidget);
    expect(find.text('Teh kategori'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('recipe-category-all')));
    await tester.pumpAndSettle();
    expect(find.text('Latte kategori'), findsOneWidget);
    expect(find.text('Teh kategori'), findsOneWidget);
    expect(find.text('Menu tanpa kategori'), findsOneWidget);
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('shows local inclusive discount dates and scope', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 2000);
    final adapter = _InventoryAdapter();
    adapter.discountPresets = [
      {
        'id': 'summer-promo',
        'name': 'Promo musim panas',
        'type': 'PERCENT',
        'value': 15,
        'startsAt': '2026-10-08T17:00:00.000Z',
        'endsAt': '2026-10-09T17:00:00.000Z',
        'isActive': true,
        'menuCodes': ['latte'],
        'menuNames': ['Latte'],
      },
    ];
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: OwnerInventoryScreen())),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Diskon'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Latte'), findsOneWidget);
    final localizations =
        MaterialLocalizations.of(tester.element(find.text('Diskon').first));
    final localStart = DateTime.parse('2026-10-08T17:00:00.000Z').toLocal();
    final localEndExclusive =
        DateTime.parse('2026-10-09T17:00:00.000Z').toLocal();
    final expectedInclusiveEnd = DateTime(
      localEndExclusive.year,
      localEndExclusive.month,
      localEndExclusive.day - 1,
    );
    final expectedRange =
        '${localizations.formatShortDate(localStart)} – ${localizations.formatShortDate(expectedInclusiveEnd)}';
    expect(find.textContaining(expectedRange), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows server inventory and saves a manual stock receipt',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 2000);
    final adapter = _InventoryAdapter(includeMilk: true);
    adapter.menuItems = [
      ...adapter.menuItems,
      {
        ...adapter.menuItems.first,
        'id': 'mocha',
        'code': 'mocha',
        'name': 'Mocha',
        'modifierGroups': <Map<String, dynamic>>[],
      },
    ];
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Inventory'), findsOneWidget);
    expect(find.text('Diskon'), findsOneWidget);
    await tester.tap(find.text('Diskon'));
    await tester.pumpAndSettle();
    expect(
        find.text(
            'Preset dikelola oleh Owner. Barista dapat menggunakannya saat checkout online.'),
        findsNothing);
    expect(find.byKey(const ValueKey('discount-create')), findsOneWidget);
    expect(find.text('Tambah diskon'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('discount-create')));
    await tester.pumpAndSettle();
    expect(find.text('Diskon baru'), findsOneWidget);
    expect(find.byKey(const ValueKey('discount-start-date')), findsOneWidget);
    expect(find.byKey(const ValueKey('discount-end-date')), findsOneWidget);
    expect(find.byKey(const ValueKey('discount-menu-picker')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('discount-menu-picker')));
    await tester.pumpAndSettle();
    expect(find.text('Pilih menu'), findsOneWidget);
    expect(find.text('Latte'), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('discount-menu-search')), 'lat');
    await tester.pumpAndSettle();
    expect(find.text('Latte'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('discount-menu-latte')));
    await tester.tap(find.byKey(const ValueKey('discount-menu-done')));
    await tester.pumpAndSettle();
    expect(find.text('1 menu dipilih'), findsOneWidget);
    expect(find.textContaining('zona waktu perangkat'), findsOneWidget);
    expect(find.textContaining('tanggal ini'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('discount-start-date')));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarDatePicker), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bahan Baku'));
    await tester.pumpAndSettle();
    expect(find.text('Tambah bahan'), findsOneWidget);
    expect(find.text('Resep & Menu'), findsOneWidget);
    expect(find.text('Bahan Baku'), findsOneWidget);
    expect(find.text('Biaya bahan rata-rata / g'), findsNothing);
    expect(find.text('AKTIF'), findsNothing);
    expect(find.text('Bahan baku'), findsOneWidget);
    expect(find.text('Biji kopi'), findsOneWidget);
    expect(find.text('1250 g'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('inventory-item-inventory-1')),
        matching: find.byIcon(Icons.coffee_rounded),
      ),
      findsOneWidget,
      reason: 'coffee beans get a recognizable visual when no photo is set',
    );
    expect(find.byKey(const ValueKey('inventory-item-inventory-1')),
        findsOneWidget);
    expect(find.text('Stok menipis · perlu dibeli'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('inventory-item-inventory-1')));
    await tester.pumpAndSettle();
    expect(find.text('Kategori'), findsOneWidget);
    expect(find.text('Biaya bahan rata-rata / g'), findsOneWidget);
    expect(find.text('Stok minimum'), findsNWidgets(2));
    expect(find.text('Stok masuk'), findsOneWidget);
    expect(find.text('Sesuaikan'), findsOneWidget);
    await tester.tap(find.text('Tutup'));
    await tester.pumpAndSettle();
    expect(find.text('Riwayat stok'), findsNothing);
    expect(
      adapter.requests
          .any((request) => request.path.endsWith('/inventory/movements')),
      isFalse,
      reason: 'stock history is displayed in reports, not in inventory items',
    );
    await tester.ensureVisible(find.text('Biji kopi').first);
    await tester.tap(find.byKey(const ValueKey('inventory-item-inventory-1')));
    await tester.pumpAndSettle();
    expect(find.text('Kategori'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Stok minimum'));
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    expect(find.text('PENGINGAT PERSEDIAAN'), findsOneWidget);
    expect(find.text('Stok saat ini'), findsOneWidget);
    expect(find.text('1250 g'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('inventory-reorder-level-input')),
        findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('inventory-reorder-level-input')), '1500');
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan batas'));
    await tester.pumpAndSettle();
    final reorderUpdate = adapter.requests.lastWhere((request) =>
        request.method == 'PATCH' &&
        request.path.endsWith('/inventory/items/inventory-1'));
    expect(reorderUpdate.data, {'reorderLevel': 1500.0});
    expect(find.text('Stok minimum'), findsNothing);
    expect(find.text('STOK RENDAH'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('inventory-item-inventory-1')));
    await tester.pumpAndSettle();
    expect(find.text('STOK RENDAH'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Stok masuk'));
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), '500');
    await tester.enterText(find.byType(TextFormField).at(1), '42500');
    await tester.enterText(find.byType(TextFormField).at(2), 'nota-1');
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan'));
    await tester.pumpAndSettle();

    final request = adapter.requests.lastWhere(
        (request) => request.path.endsWith('/inventory/receipts/manual'));
    final body = request.data as Map<String, dynamic>;
    expect(body['reference'], 'nota-1');
    expect(body['idempotencyKey'], startsWith('mobile-'));
    expect(body['lines'], [
      {'inventoryItemId': 'inventory-1', 'quantity': 500.0, 'totalCost': 42500}
    ]);
    expect(
      adapter.requests
          .any((request) => request.path == '/api/v1/inventory/recipes'),
      isTrue,
    );

    await tester.tap(find.text('Resep & Menu'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Menu: Latte'));
    expect(find.text('Menu: Latte'), findsOneWidget);
    expect(find.text('Harga menu'), findsOneWidget);
    expect(find.text('Harga pokok per porsi'), findsOneWidget);
    expect(find.text('Tambah resep'), findsOneWidget);
    expect(find.text('Tambah bahan'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Tambah resep'),
      280,
      scrollable: find
          .descendant(
            of: find.byKey(
              const PageStorageKey<String>('inventory-recipes'),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Tambah resep'));
    await tester.pumpAndSettle();
    expect(find.text('Pilih menu untuk resep'), findsNothing);
    expect(find.text('Nama resep'), findsOneWidget);
    expect(find.text('Kategori menu'), findsOneWidget);
    final recipeCategory = find.byKey(const ValueKey('recipe-menu-category'));
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama resep'), 'Latte uji');
    await tester.tap(find.byType(DropdownButtonFormField<String?>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Latte').last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextFormField>(recipeCategory).controller!.text,
      'Coffee',
    );
    await tester.enterText(recipeCategory, 'Kopi susu');
    expect(find.text('Belum ada bahan dipilih.'), findsOneWidget);
    expect(find.byKey(const ValueKey('inventory-1:')), findsNothing);
    await tester
        .tap(find.byKey(const ValueKey('recipe-add-ingredient-')).first);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('recipe-ingredient-search')), 'kopi');
    expect(
        find.byKey(const ValueKey('recipe-pick-inventory-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('recipe-pick-milk-1')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('recipe-pick-inventory-1')));
    await tester.pumpAndSettle();
    final baseQuantity = find.byKey(const ValueKey('inventory-1:'));
    await tester.enterText(baseQuantity, '18');
    final mainIngredientAdd =
        find.byKey(const ValueKey('recipe-add-ingredient-')).first;
    await tester.ensureVisible(mainIngredientAdd);
    await tester.tap(mainIngredientAdd);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('recipe-ingredient-search')), 'susu');
    expect(find.byKey(const ValueKey('recipe-pick-milk-1')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('recipe-pick-milk-1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('milk-1:')), '150');
    await tester.pump();
    expect(find.text('Kopi · Rp3 / g'), findsOneWidget);
    expect(find.text('Susu · Rp35 / ml'), findsOneWidget);
    expect(find.text('Harga pokok per porsi'), findsNWidgets(2));
    await tester
        .ensureVisible(find.byKey(const ValueKey('recipe-target-margin')));
    expect(find.text('60%'), findsOneWidget);
    expect(find.byKey(const ValueKey('recipe-sale-price')), findsOneWidget);
    expect(find.text('Rp5.304'), findsOneWidget);
    expect(find.text('60%'), findsOneWidget,
        reason: 'the recipe inherits the linked menu target margin');
    expect(find.text('Rp13.260'), findsOneWidget,
        reason: 'sale price is calculated from recipe HPP and 60% margin');
    await tester
        .ensureVisible(find.byKey(const ValueKey('recipe-target-margin')));
    expect(find.text('Harga jual menu'), findsOneWidget);
    expect(find.textContaining('Harga rekomendasi dihitung'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan resep'));
    await tester.pumpAndSettle();
    final updatedMenuRequests = adapter.requests
        .where((request) =>
            request.method == 'GET' && request.path.endsWith('/menu'))
        .length;
    expect(updatedMenuRequests, greaterThan(1),
        reason: 'the POS menu is refreshed after saving recipe-based pricing');
    final recipeSave = adapter.requests.lastWhere((request) =>
        request.method == 'POST' &&
        request.path.endsWith('/inventory/recipes'));
    expect(recipeSave.data, {
      'name': 'Latte uji',
      'category': 'Kopi susu',
      'menuCode': 'latte',
      'targetMarginPercent': 60,
      'createMenu': false,
      'targetYieldMl': null,
      'components': <Map<String, Object?>>[],
      'lines': [
        {'inventoryItemId': 'inventory-1', 'quantity': 18.0},
        {'inventoryItemId': 'milk-1', 'quantity': 150.0},
      ],
      'sizeVariants': [
        {
          'name': 'Reguler',
          'priceAdjustment': 0,
          'servingMl': null,
          'lines': [
            {'inventoryItemId': 'inventory-1', 'quantity': 18.0},
            {'inventoryItemId': 'milk-1', 'quantity': 150.0},
          ],
        },
      ],
    });

    await tester.tap(find.text('Bahan Baku'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-item-inventory-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Sesuaikan'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), '-20');
    await tester.enterText(find.byType(TextFormField).at(1), 'Stock count');
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan'));
    await tester.pumpAndSettle();
    final adjustment = adapter.requests
        .lastWhere((request) => request.path.endsWith('/adjustments'));
    expect((adjustment.data as Map<String, dynamic>)['quantityDelta'], -20.0);
    expect((adjustment.data as Map<String, dynamic>)['reason'], 'Stock count');
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('Barista saves a standalone recipe as an active cashier menu',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1600);
    final adapter = _InventoryAdapter()..items.first['averageUnitCost'] = '3';
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_BaristaSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resep & Menu'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Tambah resep'),
      260,
      scrollable: find
          .descendant(
            of: find.byKey(
              const PageStorageKey<String>('inventory-recipes'),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Tambah resep'));
    await tester.pumpAndSettle();
    expect(find.text('Buat menu baru otomatis'), findsOneWidget);
    expect(find.textContaining('margin tetap 60%'), findsOneWidget);
    expect(find.byKey(const ValueKey('recipe-target-margin')), findsNothing);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama resep'), 'Kopi Susu Baru');
    final categoryField = find.byKey(const ValueKey('recipe-menu-category'));
    await tester.enterText(categoryField, 'Minuman dingin');
    await tester
        .ensureVisible(find.byKey(const ValueKey('recipe-add-ingredient-')));
    await tester.tap(find.byKey(const ValueKey('recipe-add-ingredient-')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('recipe-pick-inventory-1')));
    await tester.pumpAndSettle();
    final quantity = find.byKey(const ValueKey('inventory-1:'));
    await tester.ensureVisible(quantity);
    await tester.enterText(quantity, '18');
    await tester.pumpAndSettle();
    expect(find.text('Rp135'), findsNothing,
        reason: 'Barista can create the menu without price-setting controls');
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan resep'));
    await tester.pumpAndSettle();

    final visiblePosMenu = adapter.menuItems.singleWhere(
      (item) => item['name'] == 'Kopi Susu Baru',
    );
    expect(visiblePosMenu['active'], isTrue);
    expect(visiblePosMenu['price'], 135);
    expect(visiblePosMenu['targetMarginPercent'], 60);
    expect(visiblePosMenu['category'], 'Minuman dingin');
    final createRequest = adapter.requests.lastWhere((request) =>
        request.method == 'POST' &&
        request.path.endsWith('/inventory/recipes'));
    expect(createRequest.data, {
      'name': 'Kopi Susu Baru',
      'category': 'Minuman dingin',
      'createMenu': true,
      'targetYieldMl': null,
      'components': <Map<String, Object?>>[],
      'lines': [
        {'inventoryItemId': 'inventory-1', 'quantity': 18.0},
      ],
      'sizeVariants': [
        {
          'name': 'Reguler',
          'priceAdjustment': 0,
          'servingMl': null,
          'lines': [
            {'inventoryItemId': 'inventory-1', 'quantity': 18.0},
          ],
        },
      ],
    });
    expect(
      adapter.requests
          .where((request) =>
              request.method == 'GET' && request.path.endsWith('/menu'))
          .length,
      greaterThan(1),
      reason: 'saving the recipe reloads the cashier menu catalog',
    );
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('can save a one-level recipe component with its expanded HPP',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1700);
    final adapter = _InventoryAdapter()..items.first['averageUnitCost'] = '3';
    adapter.recipes = [
      ...adapter.recipes,
      {
        'id': 'espresso-recipe',
        'code': 'espresso-recipe',
        'menuCode': null,
        'menuName': null,
        'isSubrecipe': true,
        'name': 'Espresso',
        'category': 'Menu',
        'price': null,
        'inventoryTracked': true,
        'hpp': 54,
        'availableSubrecipes': [],
        'components': [],
        'lines': [
          {
            'inventoryItemId': 'inventory-1',
            'quantity': '18.000',
            'modifierId': '',
            'inventoryItem': adapter.items.first,
          },
        ],
      },
      {
        'id': 'invalid-recipe',
        'code': 'invalid-recipe',
        'menuCode': null,
        'menuName': null,
        'isSubrecipe': true,
        'name': 'Resep tidak valid',
        'components': [],
        'lines': [
          {
            'inventoryItemId': 'inventory-1',
            'quantity': '1.000',
            'modifierId': 'menu-option',
            'inventoryItem': adapter.items.first,
          },
        ],
      },
    ];
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: OwnerInventoryScreen())),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resep & Menu'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Tambah resep'),
      280,
      scrollable: find
          .descendant(
            of: find.byKey(const PageStorageKey<String>('inventory-recipes')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Tambah resep'));
    await tester.pumpAndSettle();
    expect(find.text('Hanya subresep, tidak dijual langsung'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('recipe-create-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Hanya subresep, tidak dijual langsung'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama resep'), 'Latte');
    await tester.enterText(
      find.byKey(const ValueKey('recipe-component-espresso-recipe')),
      '1',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('recipe-sale-price')), findsOneWidget);
    expect(find.text('Rp54'), findsNWidgets(3));
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan resep'));
    await tester.pumpAndSettle();

    final save = adapter.requests.lastWhere((request) =>
        request.method == 'POST' &&
        request.path.endsWith('/inventory/recipes'));
    expect(save.data, containsPair('createMenu', false));
    expect(
        save.data,
        containsPair('components', [
          {'recipeId': 'espresso-recipe', 'quantity': 1.0},
        ]));
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('ingredient list and recipe tab remain reachable on a phone',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    final adapter = _InventoryAdapter();
    adapter.items = [
      ...adapter.items,
      for (var index = 2; index <= 14; index++)
        {
          'id': 'inventory-$index',
          'code': 'ITEM-$index',
          'name': 'Bahan $index',
          'category': 'Bahan',
          'baseUnit': 'GRAM',
          'onHand': '100.000',
          'reorderLevel': '0.000',
          'averageUnitCost': '2.000',
          'isActive': true,
        },
    ];
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Resep & Menu'), findsOneWidget);
    expect(find.text('Riwayat stok'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Tambah bahan'),
      280,
      scrollable: find
          .descendant(
            of: find.byKey(
              const PageStorageKey<String>('inventory-ingredients'),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Tambah bahan'), findsOneWidget);

    await tester.tap(find.text('Resep & Menu'));
    await tester.pumpAndSettle();
    final recipes = find.byKey(
      const PageStorageKey<String>('inventory-recipes'),
    );
    await tester.scrollUntilVisible(
      find.text('Tambah resep'),
      280,
      scrollable: find
          .descendant(
            of: recipes,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Tambah resep'), findsOneWidget);
    expect(find.text('Resep mandiri'), findsNothing);
    expect(find.text('Racik dari bahan Inventory'), findsNothing);
    expect(find.textContaining('Setiap resep memakai'), findsNothing);
    expect(tester.takeException(), isNull);

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('Owner adds a material with opening stock and label nutrition',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    final adapter = _InventoryAdapter();
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();

    final ingredients = find.byKey(
      const PageStorageKey<String>('inventory-ingredients'),
    );
    await tester.scrollUntilVisible(
      find.text('Tambah bahan'),
      280,
      scrollable: find
          .descendant(
            of: ingredients,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Tambah bahan'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(tester.widget<Dialog>(find.byType(Dialog)).backgroundColor,
        AppPalette.surface);
    expect(find.byKey(const ValueKey('inventory-opening-stock')), findsNothing,
        reason: 'initial stock must be entered in whole packages');
    expect(find.byKey(const ValueKey('inventory-package-count')), findsNothing,
        reason: 'package count appears after package name and size are set');
    expect(find.byKey(const ValueKey('inventory-save')), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('inventory-save'))).height,
        greaterThanOrEqualTo(48));
    expect(
      tester.getRect(find.byKey(const ValueKey('inventory-save'))).bottom,
      lessThanOrEqualTo(740),
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    final saveBottom =
        tester.getRect(find.byKey(const ValueKey('inventory-save'))).bottom;
    final cancelBottom = tester.getRect(find.text('Batal')).bottom;
    expect(
      saveBottom,
      lessThanOrEqualTo(460),
      reason: 'the pinned save action stays above the software keyboard',
    );
    expect(
      saveBottom,
      greaterThan(400),
      reason: 'the save action remains docked near the keyboard top',
    );
    expect(
      cancelBottom,
      greaterThan(400),
      reason: 'the cancel action remains beside the save action',
    );
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama bahan'), 'Susu full cream');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Kategori bahan'), 'Susu');
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-label')), 'box');
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-quantity')), '960');
    await tester.pump();
    expect(
        find.byKey(const ValueKey('inventory-package-count')), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-count')), '20');
    await tester.pump();
    await tester.enterText(
        find.byKey(const ValueKey('inventory-opening-unit-cost')), '36000');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inventory-opening-stock')), findsNothing);
    expect(find.text('Harga beli per box (Rp)'), findsOneWidget);
    expect(find.textContaining('Biaya bahan per 1 g ≈ Rp37,5'), findsOneWidget);
    expect(find.textContaining('Stok awal 19200 g'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const ValueKey('inventory-opening-unit-cost')),
          )
          .controller!
          .text,
      '36.000',
    );
    final unitDropdown = find.byKey(const ValueKey('inventory-unit-GRAM'));
    await tester.ensureVisible(unitDropdown);
    await tester.pumpAndSettle();

    await tester.tap(unitDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mililiter (ml)').last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -360));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-nutrition-section')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Takaran saji (contoh: 100 ml)'),
        '100 ml');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Protein (g)'), '3.2');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Lemak (g)'), '1.5');
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan bahan'));
    await tester.pumpAndSettle();
    final creation = adapter.requests.lastWhere((request) =>
        request.method == 'POST' && request.path.endsWith('/inventory/items'));
    expect(creation.data, {
      'name': 'Susu full cream',
      'baseUnit': 'MILLILITER',
      'packageLabel': 'box',
      'packageQuantity': 960.0,
      'reorderLevel': 0.0,
      'initialPackageCost': 36000,
      'initialPackageCount': 20,
      'category': 'Susu',
      'nutrition': {
        'protein': '3.2',
        'lemak': '1.5',
        'takaranSaji': '100 ml',
      },
      'nutritionSource': 'LABEL_MANUAL',
    });
    final createdItem = adapter.items.singleWhere(
      (item) => item['id'] == 'milk-1',
    );
    expect(createdItem, containsPair('name', 'Susu full cream'));
    expect(createdItem, containsPair('category', 'Susu'));
    expect(createdItem, containsPair('onHand', 19200.0));
    expect(
      (createdItem['averageUnitCost'] as num).toDouble(),
      closeTo(37.5, 0.0000001),
    );
    expect(createdItem['nutrition'], {
      'protein': '3.2',
      'lemak': '1.5',
      'takaranSaji': '100 ml',
    });
    expect(
      adapter.requests.any((request) =>
          request.method == 'POST' &&
          request.path.endsWith('/inventory/items')),
      isTrue,
      reason: 'opening package count is sent with item creation',
    );
    expect(
      adapter.requests.any((request) =>
          request.method == 'POST' &&
          request.path.endsWith('/inventory/receipts/manual')),
      isFalse,
      reason: 'the server records opening stock atomically with the item',
    );
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('creates a packaging unit with opening stock and unit cost',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    final adapter = _InventoryAdapter();
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Tambah bahan'),
      280,
      scrollable: find
          .descendant(
            of: find.byKey(
              const PageStorageKey<String>('inventory-ingredients'),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Tambah bahan'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama bahan'), 'Cup 12 oz');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Kategori bahan'), 'Kemasan');
    await tester
        .tap(find.byKey(const ValueKey('inventory-type-UNCATEGORIZED')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kemasan').last);
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('inventory-package-quantity')), findsNothing);
    expect(find.byKey(const ValueKey('inventory-opened-shelf-life-days')),
        findsNothing);
    expect(find.byKey(const ValueKey('inventory-nutrition-section')),
        findsNothing);
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-label')), 'cup');
    await tester.enterText(
        find.byKey(const ValueKey('inventory-packaging-opening-count')), '50');
    await tester.enterText(
        find.byKey(const ValueKey('inventory-packaging-opening-cost')),
        '25000');
    await tester.ensureVisible(
        find.byKey(const ValueKey('inventory-packaging-opening-cost')));
    await tester.pump();
    expect(find.text('Biaya per cup ≈ Rp500'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan bahan'));
    await tester.pumpAndSettle();

    final creation = adapter.requests.lastWhere((request) =>
        request.method == 'POST' && request.path.endsWith('/inventory/items'));
    expect(creation.data, {
      'name': 'Cup 12 oz',
      'baseUnit': 'EACH',
      'type': 'PACKAGING',
      'packageLabel': 'cup',
      'packageQuantity': 1.0,
      'reorderLevel': 0.0,
      'initialPackageCost': 500,
      'initialPackageCount': 50,
      'category': 'Kemasan',
    });
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('uses whole sealed package counts for shelf-life tracking',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1200);
    final adapter = _InventoryAdapter();
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: OwnerInventoryScreen())),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Tambah bahan'),
      280,
      scrollable: find
          .descendant(
            of: find.byKey(
              const PageStorageKey<String>('inventory-ingredients'),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Tambah bahan'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama bahan'), 'Susu UHT');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Kategori bahan'), 'Susu');
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-label')), 'kotak');
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-quantity')), '1000');
    await tester.pump();
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-count')), '3');
    await tester.pump();

    expect(find.byKey(const ValueKey('inventory-opening-stock')), findsNothing,
        reason: 'package stock cannot be mixed with loose opening stock');
    await tester.enterText(
        find.byKey(const ValueKey('inventory-opening-unit-cost')), '32000');
    await tester.enterText(
        find.byKey(const ValueKey('inventory-opened-shelf-life-days')), '3');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inventory-opening-stock')), findsNothing);
    expect(find.textContaining('kemasan tersegel'), findsOneWidget);
    expect(find.textContaining('masih tertutup'), findsOneWidget);
    expect(find.textContaining('tidak perlu menuang atau menimbang.'),
        findsOneWidget);
    expect(find.text('Harga beli per kotak (Rp)'), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('inventory-opening-unit-cost')), '32000');
    await tester.pump();
    expect(find.textContaining('Biaya bahan per 1 g ≈ Rp32'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const ValueKey('inventory-opening-unit-cost')),
          )
          .controller!
          .text,
      '32.000',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('inventory-save')));
    await tester.tap(find.byKey(const ValueKey('inventory-save')));
    await tester.pumpAndSettle();

    final request = adapter.requests.lastWhere((request) =>
        request.method == 'POST' && request.path.endsWith('/inventory/items'));
    expect(request.data, {
      'name': 'Susu UHT',
      'baseUnit': 'GRAM',
      'packageLabel': 'kotak',
      'packageQuantity': 1000.0,
      'openedShelfLifeDays': 3,
      'reorderLevel': 0.0,
      'initialPackageCost': 32000,
      'initialPackageCount': 3,
      'category': 'Susu',
    });
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('configures package and shelf life together for legacy stock',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1200);
    final adapter = _InventoryAdapter();
    adapter.items = [
      {
        'id': 'legacy-milk',
        'name': 'Susu lama',
        'category': 'Susu',
        'baseUnit': 'MILLILITER',
        'packageLabel': null,
        'packageQuantity': null,
        'openedShelfLifeDays': null,
        'onHand': '0.000',
        'reorderLevel': '0.000',
        'averageUnitCost': '0.00',
        'isActive': true,
        'packageLots': [],
        'openedPackages': [],
      },
    ];
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: OwnerInventoryScreen())),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-item-legacy-milk')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Atur masa simpan'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nama kemasan'),
      'box',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Isi per kemasan'),
      '1000',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Masa simpan (hari)'),
      '5',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan'));
    await tester.pumpAndSettle();
    expect(
      adapter.requests.map((request) => '${request.method} ${request.path}'),
      contains('PATCH /api/v1/inventory/items/legacy-milk'),
    );
    final update = adapter.requests.lastWhere((request) =>
        request.method == 'PATCH' &&
        request.path.endsWith('/inventory/items/legacy-milk'));
    expect(update.data, {
      'packageLabel': 'box',
      'packageQuantity': 1000.0,
      'openedShelfLifeDays': 5,
    });
    await tester.tap(find.byKey(const ValueKey('inventory-item-legacy-milk')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Ubah masa simpan'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Masa simpan (hari)'),
      '',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('receives untracked packages at package purchase cost',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1200);
    final adapter = _InventoryAdapter();
    adapter.items = [
      {
        'id': 'milk-1',
        'name': 'Susu',
        'category': 'Susu',
        'baseUnit': 'MILLILITER',
        'packageLabel': 'box',
        'packageQuantity': '1000.000',
        'openedShelfLifeDays': null,
        'onHand': '500.000',
        'reorderLevel': '0.000',
        'averageUnitCost': '25.00',
        'isActive': true,
        'packageLots': [],
        'openedPackages': [],
      },
    ];
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: OwnerInventoryScreen())),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-item-milk-1')));
    await tester.pumpAndSettle();
    expect(find.text('Paket masuk'), findsOneWidget);
    await tester.tap(find.text('Paket masuk'));
    await tester.pumpAndSettle();
    expect(find.text('Terima stok per kemasan'), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('inventory-receipt-package-count')), '2');
    await tester.enterText(
        find.byKey(const ValueKey('inventory-receipt-package-cost')), '35000');
    await tester.pump();
    expect(find.text('Biaya per ml ≈ Rp35'), findsOneWidget);
    expect(find.text('Tanggal kedaluwarsa (opsional)'), findsNothing);
    await tester.tap(find.text('Simpan paket'));
    await tester.pumpAndSettle();

    final request = adapter.requests.lastWhere((request) =>
        request.method == 'POST' &&
        request.path.endsWith('/inventory/receipts/manual'));
    final data = request.data as Map<String, dynamic>;
    expect(data['reference'], isNull);
    expect(data['lines'], [
      {'inventoryItemId': 'milk-1', 'quantity': 2000.0, 'totalCost': 70000},
    ]);
    expect(
      adapter.requests.any((request) =>
          request.method == 'POST' &&
          request.path.endsWith('/inventory/items/milk-1/packages')),
      isFalse,
    );
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('receives sealed packages with supplier expiry through the API',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1200);
    final adapter = _InventoryAdapter();
    adapter.items = [
      {
        'id': 'milk-1',
        'name': 'Susu',
        'category': 'Susu',
        'baseUnit': 'MILLILITER',
        'packageLabel': 'box',
        'packageQuantity': '1000.000',
        'openedShelfLifeDays': 5,
        'onHand': '0.000',
        'reorderLevel': '0.000',
        'averageUnitCost': '0.00',
        'isActive': true,
        'packageLots': [],
        'openedPackages': [],
      },
    ];
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: OwnerInventoryScreen())),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-item-milk-1')));
    await tester.pumpAndSettle();
    expect(find.text('Paket masuk'), findsOneWidget);
    await tester.tap(find.text('Paket masuk'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), '2');
    await tester.enterText(find.byType(TextFormField).at(1), '35000');
    await tester.tap(find.text('Tanggal kedaluwarsa (opsional)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan paket'));
    await tester.pumpAndSettle();
    final request = adapter.requests.lastWhere((request) =>
        request.method == 'POST' &&
        request.path.endsWith('/inventory/items/milk-1/packages'));
    final data = request.data as Map<String, dynamic>;
    expect(data['packageCount'], 2);
    expect(data['packageCost'], 35000);
    expect(data['supplierExpiresAt'], matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('Barista has the same inventory controls and cost view as Owner',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 740);
    final adapter = _InventoryAdapter();
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_BaristaSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Biji kopi'), findsOneWidget);
    expect(find.text('1250 g'), findsOneWidget);
    expect(find.text('AKTIF'), findsNothing);
    expect(find.text('Riwayat stok'), findsNothing);
    expect(find.text('Biaya bahan rata-rata / g'), findsNothing);
    expect(find.text('Stok masuk'), findsNothing);
    expect(find.text('Sesuaikan'), findsNothing);
    expect(find.text('Stok minimum'), findsNothing);
    expect(find.text('Resep & Menu'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('inventory-item-inventory-1')));
    await tester.pumpAndSettle();
    expect(find.text('Kategori'), findsOneWidget);
    expect(find.text('Biaya bahan rata-rata / g'), findsOneWidget);
    expect(find.text('Stok masuk'), findsOneWidget);
    await tester.tap(find.text('Tutup'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Tambah bahan'),
      280,
      scrollable: find
          .descendant(
            of: find.byKey(
              const PageStorageKey<String>('inventory-ingredients'),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Tambah bahan'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama bahan'), 'Susu full cream');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Kategori bahan'), 'Susu');
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-label')), 'box');
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-quantity')), '960');
    await tester.pump();
    expect(
        find.byKey(const ValueKey('inventory-package-count')), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-count')), '20');
    await tester.pump();
    await tester.enterText(
        find.byKey(const ValueKey('inventory-opening-unit-cost')), '36000');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inventory-opening-stock')), findsNothing);
    expect(find.text('Harga beli per box (Rp)'), findsOneWidget);
    expect(find.textContaining('Biaya bahan per 1 g ≈ Rp37,5'), findsOneWidget);
    expect(find.textContaining('Stok awal 19200 g'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -360));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-save')));
    await tester.pumpAndSettle();
    final baristaItemRequest = adapter.requests.lastWhere((request) =>
        request.method == 'POST' && request.path.endsWith('/inventory/items'));
    expect(baristaItemRequest.data, {
      'name': 'Susu full cream',
      'baseUnit': 'GRAM',
      'packageLabel': 'box',
      'packageQuantity': 960.0,
      'reorderLevel': 0.0,
      'initialPackageCost': 36000,
      'initialPackageCount': 20,
      'category': 'Susu',
    });

    await tester.tap(find.byKey(const ValueKey('inventory-item-milk-1')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.widgetWithText(OutlinedButton, 'Stok masuk'),
    );
    await tester.tap(find.widgetWithText(OutlinedButton, 'Stok masuk'));
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), '50');
    await tester.enterText(find.byType(TextFormField).at(1), '5000');
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan'));
    await tester.pumpAndSettle();
    expect(
      adapter.requests.any((request) =>
          request.method == 'POST' &&
          request.path.endsWith('/inventory/receipts/manual')),
      isTrue,
    );

    await tester.tap(find.text('Resep & Menu'));
    await tester.pumpAndSettle();
    expect(find.text('Latte'), findsOneWidget);
    expect(find.textContaining('18 g'), findsOneWidget);
    expect(find.textContaining('10 g'), findsOneWidget);
    expect(find.text('2 bahan · takaran per porsi'), findsNothing);
    expect(find.text('Rp54'), findsOneWidget,
        reason: 'Barista sees the same inventory HPP information as Owner');
    expect(find.text('Tambah resep'), findsOneWidget);
    await tester.tap(find.text('Latte'));
    await tester.pumpAndSettle();
    expect(find.text('Nama resep'), findsOneWidget);
    expect(find.text('Simpan resep'), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('inventory-1:')).first, '20');
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan resep'));
    await tester.pumpAndSettle();
    final editedRecipeRequest = adapter.requests.lastWhere((request) =>
        request.method == 'PATCH' &&
        request.path.endsWith('/inventory/recipes/recipe-id'));
    expect(editedRecipeRequest.data, containsPair('category', 'Coffee'));
    expect(
      adapter.requests.any((request) =>
          request.method == 'PATCH' &&
          request.path.endsWith('/inventory/recipes/recipe-id')),
      isTrue,
    );
    await tester.scrollUntilVisible(
      find.text('Tambah resep'),
      240,
      scrollable: find
          .descendant(
            of: find.byKey(
              const PageStorageKey<String>('inventory-recipes'),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Tambah resep'));
    await tester.pumpAndSettle();
    expect(find.text('Nama resep'), findsOneWidget);
    expect(find.text('Menu terkait'), findsOneWidget);
    expect(find.text('Kategori menu'), findsOneWidget);
    expect(find.text('Buat menu baru otomatis'), findsOneWidget);
    expect(find.textContaining('margin tetap 60%'), findsOneWidget);
    expect(find.byKey(const ValueKey('recipe-target-margin')), findsNothing);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama resep'), 'Resep barista');
    final baristaCategory = find.byKey(const ValueKey('recipe-menu-category'));
    expect(
      tester.widget<TextFormField>(baristaCategory).controller!.text,
      'Menu',
    );
    await tester.tap(find.byType(DropdownButtonFormField<String?>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Latte').last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextFormField>(baristaCategory).controller!.text,
      'Coffee',
    );
    await tester.enterText(baristaCategory, 'Kopi barista');
    final recipeAddIngredient =
        find.byKey(const ValueKey('recipe-add-ingredient-'));
    await tester.ensureVisible(recipeAddIngredient);
    await tester.tap(recipeAddIngredient);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('recipe-pick-milk-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String?>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Latte').last);
    await tester.pumpAndSettle();
    final baristaMilkQuantity = find.byKey(const ValueKey('milk-1:'));
    await tester.ensureVisible(baristaMilkQuantity);
    await tester.enterText(baristaMilkQuantity, '100');
    await tester.pump();
    final baristaRecipeSave = find.widgetWithText(FilledButton, 'Simpan resep');
    await tester.ensureVisible(baristaRecipeSave);
    await tester.tap(baristaRecipeSave);
    await tester.pumpAndSettle();
    final baristaRecipeRequest = adapter.requests.lastWhere((request) =>
        request.method == 'POST' &&
        request.path.endsWith('/inventory/recipes'));
    expect(baristaRecipeRequest.data, {
      'name': 'Resep barista',
      'category': 'Kopi barista',
      'menuCode': 'latte',
      'createMenu': false,
      'targetYieldMl': null,
      'components': <Map<String, Object?>>[],
      'lines': [
        {'inventoryItemId': 'milk-1', 'quantity': 100.0},
      ],
      'sizeVariants': [
        {
          'name': 'Reguler',
          'priceAdjustment': 0,
          'servingMl': null,
          'lines': [
            {'inventoryItemId': 'milk-1', 'quantity': 100.0},
          ],
        },
      ],
    });
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('blocks packaging classification while shelf-life is tracked',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1000);
    final adapter = _InventoryAdapter()
      ..items = [
        {
          'id': 'tracked-food',
          'name': 'Susu terlacak',
          'category': 'Susu',
          'baseUnit': 'MILLILITER',
          'onHand': '500',
          'reorderLevel': '0',
          'averageUnitCost': '35',
          'isActive': true,
          'type': 'FOOD',
          'packageLabel': 'box',
          'packageQuantity': '1000',
          'openedShelfLifeDays': 3,
          'packageLots': [],
          'openedPackages': [],
        },
      ];
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-item-tracked-food')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-edit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-type-FOOD')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kemasan').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan perubahan'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Selesaikan pelacakan masa simpan'),
        findsOneWidget);
    expect(
      adapter.requests.any((request) =>
          request.method == 'PATCH' &&
          request.path.endsWith('/inventory/items/tracked-food')),
      isFalse,
    );
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets(
      'edits inventory details and archives it without deleting history',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1400);
    final adapter = _InventoryAdapter()
      ..items = [
        {
          'id': 'inventory-1',
          'code': 'BEAN',
          'name': 'Biji kopi',
          'category': 'Kopi',
          'baseUnit': 'GRAM',
          'onHand': '0.000',
          'reorderLevel': '100.000',
          'averageUnitCost': '3.000',
          'isActive': true,
          'nutrition': {'protein': '2 g'},
          'packageLots': [],
          'openedPackages': [],
        },
      ]
      ..recipes = []
      ..historicalItemIds.add('inventory-1');
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-item-inventory-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-edit')));
    await tester.pumpAndSettle();
    expect(find.text('Edit biji kopi'), findsOneWidget,
        reason: 'bahan kategori Kopi diubah lewat form biji');
    expect(find.text('PROFIL BIJI KOPI'), findsOneWidget);
    expect(find.text('Satuan dasar'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama bahan'), 'Biji House Blend');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Kategori bahan'), 'Kopi Premium');
    await tester.ensureVisible(find.byKey(const ValueKey('inventory-save')));
    await tester.tap(find.byKey(const ValueKey('inventory-save')));
    await tester.pumpAndSettle();

    final editRequest = adapter.requests.lastWhere((request) =>
        request.method == 'PATCH' &&
        request.path.endsWith('/inventory/items/inventory-1'));
    expect(editRequest.data, containsPair('name', 'Biji House Blend'));
    expect(editRequest.data, containsPair('baseUnit', 'GRAM'));
    expect(editRequest.data, containsPair('category', 'Kopi Premium'));
    expect(editRequest.data, isNot(contains('onHand')));
    expect(editRequest.data, isNot(contains('averageUnitCost')));
    expect(adapter.items.single['name'], 'Biji House Blend');

    await tester.tap(find.byKey(const ValueKey('inventory-item-inventory-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-archive')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-archive-confirm')));
    await tester.pumpAndSettle();
    final archiveRequest = adapter.requests.lastWhere((request) =>
        request.method == 'POST' &&
        request.path.endsWith('/inventory/items/inventory-1/archive'));
    expect(archiveRequest.method, 'POST');
    expect(adapter.items.single['isActive'], isFalse);
    expect(adapter.items.single['onHand'], '0.000',
        reason: 'archiving preserves the inventory record and stock history');

    await tester.tap(find.byKey(const ValueKey('inventory-item-inventory-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-delete')));
    await tester.pumpAndSettle();
    expect(find.textContaining('akan tetap tersimpan sebagai nonaktif'),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('inventory-delete-confirm')));
    await tester.pumpAndSettle();
    final deleteRequest = adapter.requests.lastWhere((request) =>
        request.method == 'DELETE' &&
        request.path.endsWith('/inventory/items/inventory-1'));
    expect(deleteRequest.method, 'DELETE');
    expect(adapter.items, hasLength(1));
    expect(adapter.items.single['isActive'], isFalse);
    expect(
      find.textContaining('Bahan diarsipkan dan dipertahankan'),
      findsOneWidget,
    );

    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('hard-deletes an unused inventory item without history',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1200);
    final adapter = _InventoryAdapter()
      ..items = [
        {
          'id': 'ingredient-unused',
          'name': 'Kakao lama',
          'baseUnit': 'GRAM',
          'onHand': '0.000',
          'reorderLevel': '0.000',
          'averageUnitCost': '0.000',
          'isActive': true,
          'packageLots': [],
          'openedPackages': [],
        },
      ]
      ..recipes = [];
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: OwnerInventoryScreen())),
    ));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('inventory-item-ingredient-unused')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-delete-confirm')));
    await tester.pumpAndSettle();
    expect(
      adapter.requests.any((request) =>
          request.method == 'DELETE' &&
          request.path.endsWith('/inventory/items/ingredient-unused')),
      isTrue,
    );
    expect(adapter.items, isEmpty);
    expect(find.text('Bahan berhasil dihapus.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('can hard-delete a standalone inventory recipe from the card',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1200);
    final adapter = _InventoryAdapter()
      ..items = [
        {
          'id': 'ingredient-unused',
          'name': 'Kakao lama',
          'baseUnit': 'GRAM',
          'onHand': '0.000',
          'reorderLevel': '0.000',
          'averageUnitCost': '0.000',
          'isActive': true,
          'packageLots': [],
          'openedPackages': [],
        },
      ]
      ..recipes = [
        {
          'id': 'recipe-unused',
          'code': 'recipe-unused',
          'name': 'Resep lama',
          'menuCode': null,
          'menuName': null,
          'inventoryTracked': true,
          'lines': [],
        },
      ];
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: OwnerInventoryScreen())),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resep & Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-recipe-delete')));
    await tester.pumpAndSettle();
    expect(find.text('Hapus resep?'), findsOneWidget);
    expect(
        find.textContaining(
            'Histori order yang sudah tersimpan tidak berubah.'),
        findsOneWidget);
    await tester
        .tap(find.byKey(const ValueKey('inventory-recipe-delete-confirm')));
    await tester.pumpAndSettle();
    expect(adapter.requests.last.method, 'GET',
        reason:
            'successful delete is followed by refreshed inventory requests');
    expect(
        adapter.requests.any((request) =>
            request.method == 'DELETE' &&
            request.path.endsWith('/inventory/recipes/recipe-unused')),
        isTrue);
    expect(adapter.recipes, isEmpty);
    expect(find.text('Resep berhasil dihapus.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('rejects hard-delete of an inventory item still used by a recipe',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1200);
    final adapter = _InventoryAdapter()
      ..items = [
        {
          'id': 'ingredient-used',
          'name': 'Biji kopi',
          'baseUnit': 'GRAM',
          'onHand': '0.000',
          'reorderLevel': '0.000',
          'averageUnitCost': '0.000',
          'isActive': true,
          'packageLots': [],
          'openedPackages': [],
        },
      ]
      ..recipes = [
        {
          'id': 'recipe-uses-item',
          'name': 'Latte',
          'menuCode': 'latte',
          'inventoryTracked': true,
          'lines': [
            {'inventoryItemId': 'ingredient-used'}
          ],
        },
      ];
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: OwnerInventoryScreen())),
    ));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('inventory-item-ingredient-used')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-delete-confirm')));
    await tester.pumpAndSettle();
    expect(adapter.items, hasLength(1));
    expect(find.textContaining('masih dipakai di resep'), findsOneWidget);
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('uses the server inventory item id when replacing recipe',
      (tester) async {
    final adapter = _InventoryAdapter()..items.first['averageUnitCost'] = '3';
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 800);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Resep & Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Latte'));
    await tester.pumpAndSettle();
    expect(find.text('Nama resep'), findsOneWidget);
    final recipeDialog = find.ancestor(
      of: find.text('Nama resep'),
      matching: find.byType(AlertDialog),
    );
    expect(
      tester.getRect(recipeDialog).width,
      lessThanOrEqualTo(420),
      reason: 'recipe editor fits inside a 420px phone viewport',
    );
    expect(find.text('Menu terkait (opsional)'), findsOneWidget);
    expect(find.byKey(const ValueKey('recipe-target-margin')), findsOneWidget);
    expect(find.text('Ubah resep'), findsOneWidget);
    final removeBaseIngredient =
        find.byKey(const ValueKey('recipe-remove-ingredient-inventory-1:'));
    await tester.ensureVisible(removeBaseIngredient);
    await tester.ensureVisible(find.byKey(const ValueKey('recipe-add-size')));
    await tester.tap(find.byKey(const ValueKey('recipe-add-size')));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((widget) =>
          widget is TextFormField &&
          widget.key is ValueKey<String> &&
          (widget.key as ValueKey<String>)
              .value
              .startsWith('recipe-size-quantity-')),
      findsNothing,
      reason:
          'size quantity fields appear only after an ingredient is selected',
    );
    final sizeNameField = find.byWidgetPredicate((widget) =>
        widget is TextFormField &&
        widget.key is ValueKey<String> &&
        (widget.key as ValueKey<String>).value.startsWith('recipe-size-name-'));
    final sizeNameKey =
        (tester.widget<TextFormField>(sizeNameField).key as ValueKey<String>)
            .value;
    final sizeId = sizeNameKey.substring('recipe-size-name-'.length);
    final addSizeIngredient =
        find.byKey(ValueKey('recipe-size-add-ingredient-$sizeId'));
    await tester.ensureVisible(addSizeIngredient);
    await tester.tap(addSizeIngredient);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('recipe-pick-inventory-1')));
    await tester.pumpAndSettle();
    await tester.enterText(sizeNameField, 'Large');
    final sizeQuantity =
        find.byKey(ValueKey('recipe-size-quantity-$sizeId-inventory-1'));
    await tester.ensureVisible(sizeQuantity);
    await tester.enterText(sizeQuantity, '2');

    await tester.ensureVisible(removeBaseIngredient);
    await tester.tap(removeBaseIngredient);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inventory-1:')), findsNothing);
    expect(find.text('Belum ada bahan dipilih.'), findsOneWidget);
    final addBaseIngredient =
        find.byKey(const ValueKey('recipe-add-ingredient-'));
    await tester.ensureVisible(addBaseIngredient);
    await tester.tap(addBaseIngredient);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('recipe-pick-inventory-1')));
    await tester.pumpAndSettle();
    final baseQuantity = find.byKey(const ValueKey('inventory-1:'));
    await tester.enterText(baseQuantity, '20');
    final saveRecipe = find.widgetWithText(FilledButton, 'Simpan resep');
    await tester.ensureVisible(saveRecipe);
    await tester.tap(saveRecipe);
    await tester.pumpAndSettle();
    final update = adapter.requests.lastWhere((request) =>
        request.method == 'PATCH' &&
        request.path.endsWith('/inventory/recipes/recipe-id'));
    expect(update.data, {
      'name': 'Latte',
      'category': 'Coffee',
      'menuCode': 'latte',
      'targetMarginPercent': 60,
      'salePrice': 30000,
      'createMenu': false,
      'targetYieldMl': null,
      'components': <Map<String, Object?>>[],
      'lines': [
        {
          'inventoryItemId': 'inventory-1',
          'modifierId': 'oat',
          'quantity': 10.0,
        },
        {'inventoryItemId': 'inventory-1', 'quantity': 20.0},
      ],
      'sizeVariants': [
        {
          'name': 'Large',
          'priceAdjustment': 6,
          'servingMl': null,
          'lines': [
            {'inventoryItemId': 'inventory-1', 'quantity': 2.0},
          ],
        },
      ],
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('Owner adds Regular, Medium and Large sizes with price steps',
      (tester) async {
    final adapter = _InventoryAdapter()..items.first['averageUnitCost'] = '3';
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 800);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resep & Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Latte'));
    await tester.pumpAndSettle();

    final sizes = <({String name, String adjustment})>[
      (name: 'Regular', adjustment: '0'),
      (name: 'Medium', adjustment: '3000'),
      (name: 'Large', adjustment: '6000'),
    ];
    for (final size in sizes) {
      await tester.tap(find.byKey(const ValueKey('recipe-add-size')));
      await tester.pumpAndSettle();
      final nameField = find
          .byWidgetPredicate((widget) =>
              widget is TextFormField &&
              widget.key is ValueKey<String> &&
              (widget.key as ValueKey<String>)
                  .value
                  .startsWith('recipe-size-name-'))
          .last;
      final sizeNameKey =
          (tester.widget<TextFormField>(nameField).key as ValueKey<String>)
              .value;
      final sizeId = sizeNameKey.substring('recipe-size-name-'.length);
      await tester.enterText(nameField, size.name);

      final priceField = find.byKey(ValueKey('recipe-size-price-$sizeId'));
      await tester.ensureVisible(priceField);
      await tester.enterText(priceField, size.adjustment);

      final addIngredient =
          find.byKey(ValueKey('recipe-size-add-ingredient-$sizeId'));
      await tester.ensureVisible(addIngredient);
      await tester.tap(addIngredient);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('recipe-pick-inventory-1')));
      await tester.pumpAndSettle();
      final quantity =
          find.byKey(ValueKey('recipe-size-quantity-$sizeId-inventory-1'));
      await tester.ensureVisible(quantity);
      await tester.enterText(quantity, '1');
      await tester.pumpAndSettle();
    }

    final saveRecipe = find.widgetWithText(FilledButton, 'Simpan resep');
    await tester.ensureVisible(saveRecipe);
    await tester.tap(saveRecipe);
    await tester.pumpAndSettle();
    final update = adapter.requests.lastWhere((request) =>
        request.method == 'PATCH' &&
        request.path.endsWith('/inventory/recipes/recipe-id'));
    final payload = update.data as Map;
    final savedSizes = payload['sizeVariants'] as List;
    expect(
      savedSizes.map((size) => (size as Map)['name']).toList(),
      ['Regular', 'Medium', 'Large'],
    );
    expect(
      savedSizes.map((size) => (size as Map)['priceAdjustment']).toList(),
      [0, 3000, 6000],
    );
    for (final size in savedSizes) {
      expect((size as Map)['lines'], [
        {'inventoryItemId': 'inventory-1', 'quantity': 1.0},
      ]);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Size price hint follows ingredient quantity edits live', (
    tester,
  ) async {
    final adapter = _InventoryAdapter()..items.first['averageUnitCost'] = '3';
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 800);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resep & Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Latte'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('recipe-add-size')));
    await tester.pumpAndSettle();
    final nameField = find
        .byWidgetPredicate((widget) =>
            widget is TextFormField &&
            widget.key is ValueKey<String> &&
            (widget.key as ValueKey<String>)
                .value
                .startsWith('recipe-size-name-'))
        .last;
    final sizeId =
        ((tester.widget<TextFormField>(nameField).key as ValueKey<String>)
                .value)
            .substring('recipe-size-name-'.length);
    await tester.enterText(nameField, 'Large');

    final addIngredient =
        find.byKey(ValueKey('recipe-size-add-ingredient-$sizeId'));
    await tester.ensureVisible(addIngredient);
    await tester.tap(addIngredient);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('recipe-pick-inventory-1')));
    await tester.pumpAndSettle();
    final quantity =
        find.byKey(ValueKey('recipe-size-quantity-$sizeId-inventory-1'));
    await tester.ensureVisible(quantity);
    await tester.enterText(quantity, '2');
    await tester.pumpAndSettle();

    // 2 × Rp3 = Rp6 HPP bahan ukuran; tambahan harga = HPP tanpa margin.
    final priceField = find.byKey(ValueKey('recipe-size-price-$sizeId'));
    await tester.ensureVisible(priceField);
    expect(find.text('Kosongkan untuk otomatis: Rp6'), findsOneWidget);

    await tester.enterText(quantity, '4');
    await tester.pumpAndSettle();
    // 4 × Rp3 = Rp12 HPP; the hint updates before saving.
    expect(find.text('Kosongkan untuk otomatis: Rp12'), findsOneWidget);
    expect(find.text('Kosongkan untuk otomatis: Rp6'), findsNothing);
  });

  testWidgets(
      'Owner can enter a manual size HPP and the auto HPP is the fallback',
      (tester) async {
    final adapter = _InventoryAdapter()..items.first['averageUnitCost'] = '3';
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 800);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resep & Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Latte'));
    await tester.pumpAndSettle();

    final sizeIds = <String>[];
    for (final name in ['Regular', 'Large']) {
      await tester.tap(find.byKey(const ValueKey('recipe-add-size')));
      await tester.pumpAndSettle();
      final nameField = find
          .byWidgetPredicate((widget) =>
              widget is TextFormField &&
              widget.key is ValueKey<String> &&
              (widget.key as ValueKey<String>)
                  .value
                  .startsWith('recipe-size-name-'))
          .last;
      final sizeId =
          ((tester.widget<TextFormField>(nameField).key as ValueKey<String>)
                  .value)
              .substring('recipe-size-name-'.length);
      sizeIds.add(sizeId);
      await tester.enterText(nameField, name);

      final addIngredient =
          find.byKey(ValueKey('recipe-size-add-ingredient-$sizeId'));
      await tester.ensureVisible(addIngredient);
      await tester.tap(addIngredient);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('recipe-pick-inventory-1')));
      await tester.pumpAndSettle();
      final quantity =
          find.byKey(ValueKey('recipe-size-quantity-$sizeId-inventory-1'));
      await tester.ensureVisible(quantity);
      await tester.enterText(quantity, '2');
      await tester.pumpAndSettle();
    }

    // Regular: manual HPP 9000 overrides the auto HPP (2 × Rp 3.000 = 6.000).
    final manualField =
        find.byKey(ValueKey('recipe-size-manual-hpp-${sizeIds[0]}'));
    await tester.ensureVisible(manualField);
    await tester.enterText(manualField, '9000');
    await tester.pumpAndSettle();
    expect(find.text('Harga pokok bahan ukuran: Rp9.000 (manual)'),
        findsOneWidget);

    // Large: left empty, so the auto HPP is used: 2 units x averageUnitCost 3 = Rp 6.
    expect(find.text('Harga pokok bahan ukuran: Rp6'), findsOneWidget);

    final saveRecipe = find.widgetWithText(FilledButton, 'Simpan resep');
    await tester.ensureVisible(saveRecipe);
    await tester.tap(saveRecipe);
    await tester.pumpAndSettle();
    final update = adapter.requests.lastWhere((request) =>
        request.method == 'PATCH' &&
        request.path.endsWith('/inventory/recipes/recipe-id'));
    final savedSizes = (update.data as Map)['sizeVariants'] as List;
    expect((savedSizes[0] as Map)['manualHpp'], 9000);
    expect((savedSizes[1] as Map).containsKey('manualHpp'), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Barista can convert an unlinked recipe into a new cashier menu',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1400);
    final adapter = _InventoryAdapter()..items.first['averageUnitCost'] = '3';
    adapter.recipes = [
      {
        'id': 'unlinked-recipe',
        'name': 'Resep mandiri',
        'menuCode': null,
        'menuName': null,
        'inventoryTracked': true,
        'lines': [
          {
            'inventoryItemId': 'inventory-1',
            'quantity': '18.000',
            'modifierId': '',
            'inventoryItem': adapter.items.first,
          },
        ],
      },
    ];
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_BaristaSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resep & Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resep mandiri'));
    await tester.pumpAndSettle();
    expect(find.text('Buat menu baru otomatis'), findsOneWidget);
    expect(find.byKey(const ValueKey('recipe-target-margin')), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan resep'));
    await tester.pumpAndSettle();

    await tester.pumpAndSettle();
    final update = adapter.requests.lastWhere((request) =>
        request.method == 'PATCH' &&
        request.path.endsWith('/inventory/recipes/unlinked-recipe'));
    expect(update.data, {
      'name': 'Resep mandiri',
      'category': 'Menu',
      'createMenu': true,
      'targetYieldMl': null,
      'components': <Map<String, Object?>>[],
      'lines': [
        {'inventoryItemId': 'inventory-1', 'quantity': 18.0},
      ],
      'sizeVariants': <Map<String, Object?>>[],
    });
    final createdMenu = adapter.menuItems
        .singleWhere((menu) => menu['name'] == 'Resep mandiri');
    expect(createdMenu['targetMarginPercent'], 60);
    expect(createdMenu['price'], 135);
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('prefills nutrition fields from a photographed label',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1200);
    final adapter = _InventoryAdapter();
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
        nutritionLabelReaderProvider.overrideWithValue(
          () async => ['Takaran saji 20 g', 'Gula 12 g'],
        ),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: OwnerInventoryScreen())),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Tambah bahan'),
      280,
      scrollable: find
          .descendant(
            of: find.byKey(
              const PageStorageKey<String>('inventory-ingredients'),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Tambah bahan'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama bahan'), 'Kopi sachet');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Kategori bahan'), 'Kopi');
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-label')), 'sachet');
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-quantity')), '20');
    await tester.pump();
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-count')), '2');
    await tester.pump();
    await tester.enterText(
        find.byKey(const ValueKey('inventory-opening-unit-cost')), '25000');
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-nutrition-section')));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('inventory-nutrition-ocr')));
    await tester.tap(find.byKey(const ValueKey('inventory-nutrition-ocr')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Terisi dari foto'), findsOneWidget);
    expect(find.text('dari foto'), findsNWidgets(2));
    expect(
      tester
          .widget<TextFormField>(find.widgetWithText(
              TextFormField, 'Takaran saji (contoh: 100 ml)'))
          .controller!
          .text,
      '20 g',
    );

    await tester.ensureVisible(find.byKey(const ValueKey('inventory-save')));
    await tester.tap(find.byKey(const ValueKey('inventory-save')));
    await tester.pumpAndSettle();

    final request = adapter.requests.lastWhere((request) =>
        request.method == 'POST' && request.path.endsWith('/inventory/items'));
    expect(request.data, containsPair('nutritionSource', 'LABEL_OCR'));
    expect(
      (request.data as Map)['nutrition'],
      {'takaranSaji': '20 g', 'gula': '12 g'},
    );
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('form biji kopi terpisah dan tersimpan lewat API',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    final adapter = _InventoryAdapter();
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();

    final ingredients = find.byKey(
      const PageStorageKey<String>('inventory-ingredients'),
    );
    await tester.scrollUntilVisible(
      find.text('Tambah biji kopi'),
      280,
      scrollable: find
          .descendant(of: ingredients, matching: find.byType(Scrollable))
          .first,
    );
    expect(find.text('Tambah bahan'), findsOneWidget,
        reason: 'form bahan biasa tetap punya tombol sendiri');
    await tester.tap(find.text('Tambah biji kopi'));
    await tester.pumpAndSettle();

    final dialog = find.byType(Dialog);
    expect(
      find.descendant(of: dialog, matching: find.text('Tambah biji kopi')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextFormField>(
              find.widgetWithText(TextFormField, 'Kategori bahan'))
          .controller!
          .text,
      'Kopi',
      reason: 'kategori biji kopi sudah terisi',
    );
    expect(find.text('Jenis bahan'), findsNothing,
        reason: 'jenis bahan selalu bahan pangan di form biji kopi');
    expect(find.text('LABEL NUTRISI'), findsNothing);
    expect(find.text('PROFIL BIJI KOPI'), findsOneWidget);
    expect(find.text('Jenis biji'), findsOneWidget);
    expect(find.text('Simpan biji kopi'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('inventory-save')));
    await tester.pumpAndSettle();
    expect(find.text('Jenis biji wajib dipilih'), findsOneWidget);

    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama bahan'), 'Arabika Gayo');
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-label')), 'pack');
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-quantity')), '1000');
    await tester.pump();
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-count')), '2');
    await tester.pump();
    await tester.enterText(
        find.byKey(const ValueKey('inventory-opening-unit-cost')), '180000');
    await tester.pumpAndSettle();

    final species = find.byKey(const ValueKey('inventory-bean-species'));
    await tester.ensureVisible(species);
    await tester.pumpAndSettle();
    await tester.tap(species);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Arabika').last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('inventory-save')));
    await tester.tap(find.byKey(const ValueKey('inventory-save')));
    await tester.pumpAndSettle();

    final creation = adapter.requests.lastWhere((request) =>
        request.method == 'POST' && request.path.endsWith('/inventory/items'));
    expect(creation.data, {
      'name': 'Arabika Gayo',
      'baseUnit': 'GRAM',
      'type': 'FOOD',
      'packageLabel': 'pack',
      'packageQuantity': 1000.0,
      'reorderLevel': 0.0,
      'initialPackageCost': 180000,
      'initialPackageCount': 2,
      'category': 'Kopi',
      'beanSpecies': 'ARABIKA',
    });

    await tester.ensureVisible(find.text('Tambah bahan'));
    await tester.tap(find.text('Tambah bahan'));
    await tester.pumpAndSettle();
    expect(find.text('LABEL NUTRISI'), findsOneWidget);
    expect(find.text('PROFIL BIJI KOPI'), findsNothing,
        reason: 'form bahan biasa tidak menampilkan profil biji');
    expect(find.text('Jenis bahan'), findsOneWidget);
    expect(tester.takeException(), isNull);

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('kartu daftar menandai bahan biji kopi saja', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    final adapter = _InventoryAdapter();
    adapter.items = [
      {...adapter.items.first, 'beanSpecies': 'ARABIKA'},
      {
        ...adapter.items.first,
        'id': 'inventory-2',
        'name': 'Susu UHT',
        'category': 'Susu',
        'beanSpecies': null,
      },
    ];
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Susu UHT'), findsOneWidget);
    expect(find.textContaining('BIJI KOPI'), findsOneWidget,
        reason: 'hanya bahan dengan profil biji yang diberi penanda');
    expect(tester.takeException(), isNull);

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('bahan kategori Kopi tanpa profil biji diubah lewat form biji',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    final adapter = _InventoryAdapter();
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();

    // Bahan bawaan tes: kategori Kopi, tanpa jenis biji, sangrai, atau proses.
    await tester.tap(find.byKey(const ValueKey('inventory-item-inventory-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-edit')));
    await tester.pumpAndSettle();

    final dialog = find.byType(Dialog);
    expect(
      find.descendant(of: dialog, matching: find.text('Edit biji kopi')),
      findsOneWidget,
      reason: 'bahan kategori Kopi memakai form biji saat diubah',
    );
    expect(find.text('PROFIL BIJI KOPI'), findsOneWidget);
    expect(find.text('LABEL NUTRISI'), findsOneWidget,
        reason: 'label nutrisi lama tetap tampil di form biji');

    final species = find.byKey(const ValueKey('inventory-bean-species'));
    await tester.ensureVisible(species);
    await tester.pumpAndSettle();
    await tester.tap(species);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Robusta').last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('inventory-save')));
    await tester.tap(find.byKey(const ValueKey('inventory-save')));
    await tester.pumpAndSettle();

    final update = adapter.requests.lastWhere((request) =>
        request.method == 'PATCH' &&
        request.path.endsWith('/inventory/items/inventory-1'));
    expect(update.data, containsPair('beanSpecies', 'ROBUSTA'));
    expect(update.data, containsPair('category', 'Kopi'));
    expect(tester.takeException(), isNull);

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('kategori berawalan Kopi memakai form biji dan diberi penanda',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    final adapter = _InventoryAdapter();
    adapter.items = [
      {
        ...adapter.items.first,
        'name': 'Arabika Premium',
        'category': 'Kopi Premium',
        'beanSpecies': null,
        'nutrition': null,
      },
    ];
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('BIJI KOPI'), findsOneWidget,
        reason: 'kategori berawalan Kopi tetap diberi penanda');

    await tester.tap(find.byKey(const ValueKey('inventory-item-inventory-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inventory-edit')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Edit biji kopi'),
      ),
      findsOneWidget,
      reason: 'kategori Kopi Premium memakai form biji saat diubah',
    );
    expect(find.text('PROFIL BIJI KOPI'), findsOneWidget);
    expect(find.text('Jenis bahan'), findsNothing);
    expect(find.text('LABEL NUTRISI'), findsNothing,
        reason: 'bahan ini belum punya data nutrisi');
    expect(tester.takeException(), isNull);

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets(
      'bahan biji lama tetap menampilkan, mengubah, dan menghapus nutrisi',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    final adapter = _InventoryAdapter();
    adapter.items = [
      {
        ...adapter.items.first,
        'beanSpecies': 'ARABIKA',
        'roastLevel': 'MEDIUM',
        'nutrition': {'takaranSaji': '100 g', 'protein': '2 g'},
        'nutritionSource': 'LABEL_MANUAL',
      },
    ];
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();

    Future<void> openEdit() async {
      await tester.tap(find.byKey(const ValueKey('inventory-item-inventory-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('inventory-edit')));
      await tester.pumpAndSettle();
    }

    await openEdit();
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Edit biji kopi'),
      ),
      findsOneWidget,
    );
    expect(find.text('LABEL NUTRISI'), findsOneWidget,
        reason: 'label nutrisi lama tetap tampil di form biji');

    final protein = find.widgetWithText(TextFormField, 'Protein (g)');
    await tester.ensureVisible(protein);
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(protein).controller!.text, '2 g',
        reason: 'nilai nutrisi lama terbaca di form biji');

    await tester.enterText(protein, '3 g');
    await tester.ensureVisible(find.byKey(const ValueKey('inventory-save')));
    await tester.tap(find.byKey(const ValueKey('inventory-save')));
    await tester.pumpAndSettle();
    final update = adapter.requests.lastWhere((request) =>
        request.method == 'PATCH' &&
        request.path.endsWith('/inventory/items/inventory-1'));
    expect(update.data,
        containsPair('nutrition', {'takaranSaji': '100 g', 'protein': '3 g'}));
    expect(update.data, containsPair('nutritionSource', 'LABEL_MANUAL'));
    expect(update.data, isNot(contains('clearNutrition')));

    await openEdit();
    final clear = find.byKey(const ValueKey('inventory-clear-nutrition'));
    await tester.ensureVisible(clear);
    await tester.pumpAndSettle();
    await tester.tap(clear);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('inventory-save')));
    await tester.tap(find.byKey(const ValueKey('inventory-save')));
    await tester.pumpAndSettle();
    final cleared = adapter.requests.lastWhere((request) =>
        request.method == 'PATCH' &&
        request.path.endsWith('/inventory/items/inventory-1'));
    expect(cleared.data, containsPair('clearNutrition', true));
    expect(cleared.data, isNot(contains('nutrition')));
    expect(tester.takeException(), isNull);

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('tombol tambah bahan dan tambah biji kopi rapi di layar sempit',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    final adapter = _InventoryAdapter();
    final client = _client(adapter);
    final container = ProviderContainer(
      overrides: [
        posApiClientProvider.overrideWithValue(client),
        posSessionProvider.overrideWith(_OwnerSessionNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: OwnerInventoryScreen()),
      ),
    ));
    await tester.pumpAndSettle();

    final ingredients = find.byKey(
      const PageStorageKey<String>('inventory-ingredients'),
    );
    await tester.scrollUntilVisible(
      find.text('Mode RnD'),
      280,
      scrollable: find
          .descendant(of: ingredients, matching: find.byType(Scrollable))
          .first,
    );

    final bahan = find.widgetWithText(FilledButton, 'Tambah bahan');
    final biji = find.widgetWithText(FilledButton, 'Tambah biji kopi');
    final rnd = find.widgetWithText(FilledButton, 'Mode RnD');
    expect(bahan, findsOneWidget);
    expect(biji, findsOneWidget);
    expect(rnd, findsOneWidget);
    expect(find.descendant(of: bahan, matching: find.byIcon(Icons.add_rounded)),
        findsOneWidget);
    expect(
      find.descendant(of: biji, matching: find.byIcon(Icons.coffee_rounded)),
      findsOneWidget,
      reason: 'ikon biji kopi berbeda dari ikon tambah bahan',
    );

    final rects = [
      tester.getRect(bahan),
      tester.getRect(biji),
      tester.getRect(rnd),
    ];
    expect(rects[1].top, greaterThanOrEqualTo(rects[0].bottom));
    expect(rects[2].top, greaterThanOrEqualTo(rects[1].bottom));
    for (final rect in rects) {
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(320));
      expect(rect.width, rects.first.width);
    }
    expect(tester.takeException(), isNull);

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

class _BaristaSessionNotifier extends PosSessionNotifier {
  @override
  PosSession? build() => PosSession(
        accessToken: 'barista-token',
        email: 'barista@example.com',
        name: 'Barista',
        role: 'BARISTA',
        accountRole: 'BARISTA',
        ownerModeExpiresAt: null,
        outletId: 'outlet-1',
        outletName: 'Outlet',
        expiresAt: DateTime.now().add(const Duration(days: 1)),
      );
}

class _OwnerSessionNotifier extends PosSessionNotifier {
  @override
  PosSession? build() => PosSession(
        accessToken: 'token',
        email: 'owner@example.com',
        name: 'Owner',
        role: 'OWNER',
        accountRole: 'OWNER',
        ownerModeExpiresAt: DateTime.now().add(const Duration(minutes: 15)),
        outletId: 'outlet-1',
        outletName: 'Outlet',
        expiresAt: DateTime.now().add(const Duration(days: 1)),
      );
}

PosApiClient _client(_InventoryAdapter adapter) {
  final dio = Dio(BaseOptions(baseUrl: 'https://pos.example.test'))
    ..httpClientAdapter = adapter;
  final client = PosApiClient(baseUrl: 'https://pos.example.test', dio: dio);
  client.setSessionToken('test-token');
  return client;
}

class _InventoryAdapter implements HttpClientAdapter {
  _InventoryAdapter({bool includeMilk = false}) {
    if (includeMilk) {
      items.add({
        'id': 'milk-1',
        'code': 'MILK',
        'name': 'Susu full cream',
        'category': 'Susu',
        'baseUnit': 'MILLILITER',
        'packageLabel': 'box',
        'packageQuantity': '980.000',
        'onHand': '9800.000',
        'reorderLevel': '0.000',
        'averageUnitCost': '35.000',
        'isActive': true,
        'imageUrl': 'https://pos.example.test/milk.png',
      });
    }
  }

  final List<RequestOptions> requests = [];
  List<Map<String, dynamic>> discountPresets = [];
  List<Map<String, dynamic>> modifierGroups = [];
  List<Map<String, dynamic>> modifierOptions = [];
  List<Map<String, dynamic>> menuItems = [
    {
      'id': 'latte',
      'code': 'latte',
      'name': 'Latte',
      'category': 'Coffee',
      'description': '',
      'price': 30000,
      'accent': 12027994,
      'active': true,
      'targetMarginPercent': 60,
      'modifierGroups': [
        {
          'id': 'milk',
          'title': 'Susu',
          'required': true,
          'maxSelections': 1,
          'options': [
            {'id': 'oat', 'name': 'Oat milk', 'priceAdjustment': 0},
          ],
        },
      ],
    },
  ];
  List<Map<String, dynamic>> recipes = [
    {
      'id': 'recipe-id',
      'code': 'latte',
      'menuCode': 'latte',
      'menuItemId': 'menu-id',
      'menuName': 'Latte',
      'name': 'Latte',
      'category': 'Coffee',
      'price': 30000,
      'targetMarginPercent': 60,
      'inventoryTracked': true,
      'modifierGroups': [
        {
          'id': 'milk',
          'title': 'Susu',
          'required': true,
          'maxSelections': 2,
          'options': [
            {'id': 'oat', 'name': 'Oat milk'},
          ],
        },
      ],
      'lines': [
        {
          'inventoryItemId': 'inventory-1',
          'quantity': '18.000',
          'modifierId': '',
          'inventoryItem': {
            'id': 'inventory-1',
            'name': 'Biji kopi',
            'baseUnit': 'GRAM',
            'averageUnitCost': 3,
          },
        },
        {
          'inventoryItemId': 'inventory-1',
          'quantity': '10.000',
          'modifierId': 'oat',
          'inventoryItem': {
            'id': 'inventory-1',
            'name': 'Biji kopi',
            'baseUnit': 'GRAM',
            'averageUnitCost': 3,
          },
        },
      ],
    },
  ];
  final historicalItemIds = <String>{};
  List<Map<String, dynamic>> items = [
    {
      'id': 'inventory-1',
      'code': 'BEAN',
      'name': 'Biji kopi',
      'category': 'Kopi',
      'baseUnit': 'GRAM',
      'onHand': '1250.000',
      'reorderLevel': '100.000',
      'averageUnitCost': '3.000',
      'isActive': true,
      'nutrition': {'protein': '2 g'},
    },
  ];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    Object response;
    if (options.method == 'GET' &&
        options.path.endsWith('/menu/modifier-groups')) {
      response = modifierGroups
          .map((group) => {
                ...group,
                'options':
                    (group['options'] as List<dynamic>? ?? const []).map((raw) {
                  final option = Map<String, dynamic>.from(raw as Map);
                  final itemId = option['inventoryItemId'];
                  if (itemId is String) {
                    final inventoryItem =
                        items.where((item) => item['id'] == itemId).firstOrNull;
                    if (inventoryItem != null) {
                      option['inventoryItem'] = {
                        'id': inventoryItem['id'],
                        'name': inventoryItem['name'],
                        'baseUnit': inventoryItem['baseUnit'],
                      };
                    }
                  }
                  return option;
                }).toList(growable: false),
              })
          .toList(growable: false);
    } else if (options.method == 'GET' &&
        options.path.endsWith('/inventory/discount-presets')) {
      response = discountPresets;
    } else if (options.method == 'POST' &&
        options.path.endsWith('/menu/modifier-groups')) {
      final data = Map<String, dynamic>.from(options.data as Map);
      final groupId = 'modifier-group-${modifierGroups.length + 1}';
      final groupOptions =
          (data['options'] as List<dynamic>).asMap().entries.map((entry) {
        final option = Map<String, dynamic>.from(entry.value as Map);
        final saved = {
          'id': 'modifier-option-${modifierOptions.length + 1}',
          'code': 'option-${entry.key}',
          'groupId': groupId,
          ...option,
          if (option['inventoryItemId'] case final String inventoryItemId)
            'inventoryItem': items
                .where((item) => item['id'] == inventoryItemId)
                .map((item) => {
                      'id': item['id'],
                      'name': item['name'],
                      'baseUnit': item['baseUnit'],
                    })
                .firstOrNull,
          'isActive': true,
        };
        modifierOptions = [...modifierOptions, saved];
        return saved;
      }).toList(growable: false);
      final group = {
        'id': groupId,
        ...data,
        'options': groupOptions,
        'isActive': true,
      };
      modifierGroups = [...modifierGroups, group];
      response = group;
    } else if (options.method == 'PATCH' &&
        RegExp(r'/menu/modifier-groups/[^/]+$').hasMatch(options.path)) {
      final id = options.path.split('/').last;
      final changes = Map<String, dynamic>.from(options.data as Map);
      modifierGroups = modifierGroups
          .map((group) => group['id'] == id ? {...group, ...changes} : group)
          .toList(growable: false);
      response = modifierGroups.firstWhere((group) => group['id'] == id);
    } else if (options.method == 'POST' &&
        options.path.endsWith('/inventory/discount-presets')) {
      final preset = {
        'id': 'discount-${discountPresets.length + 1}',
        ...Map<String, dynamic>.from(options.data as Map),
      };
      discountPresets = [...discountPresets, preset];
      response = preset;
    } else if (options.method == 'DELETE' &&
        RegExp(r'/inventory/discount-presets/[^/]+$').hasMatch(options.path)) {
      final id = options.path.split('/').last;
      discountPresets = discountPresets
          .map((preset) =>
              preset['id'] == id ? {...preset, 'isActive': false} : preset)
          .toList(growable: false);
      response = {'id': id, 'isActive': false};
    } else if (options.method == 'GET' &&
        options.path.endsWith('/inventory/items')) {
      response = items;
    } else if (options.method == 'POST' &&
        options.path.endsWith('/inventory/items')) {
      final data = Map<String, dynamic>.from(options.data as Map);
      final initialStock = (data['initialStock'] as num?)?.toDouble() ??
          ((data['initialPackageCount'] as num?)?.toDouble() ?? 0) *
              ((data['packageQuantity'] as num?)?.toDouble() ?? 0);
      response = {
        'id': 'milk-1',
        'code': 'SUSU-123',
        'name': data['name'],
        'category': data['category'],
        'nutrition': data['nutrition'],
        'baseUnit': data['baseUnit'],
        'packageLabel': data['packageLabel'],
        'packageQuantity': data['packageQuantity'],
        'onHand': initialStock,
        'averageUnitCost': data['initialPackageCost'] != null
            ? (data['initialPackageCost'] as int) /
                ((data['packageQuantity'] as num).toDouble())
            : data['initialUnitCost'] ?? 0,
        'isActive': true,
      };
      items = [
        ...items.where((item) => item['id'] != 'milk-1'),
        Map<String, dynamic>.from(response as Map),
      ];
    } else if (options.method == 'DELETE' &&
        RegExp(r'/inventory/items/[^/]+$').hasMatch(options.path)) {
      final itemId = options.path.split('/').last;
      final index = items.indexWhere((item) => item['id'] == itemId);
      final item = items[index];
      final inUse = recipes.any((recipe) =>
          (recipe['lines'] as List<dynamic>? ?? const [])
              .any((line) => line['inventoryItemId'] == itemId));
      final hasStock = double.tryParse(item['onHand']?.toString() ?? '') != 0;
      final hasActivePackage = (item['packageLots'] as List<dynamic>? ??
                  const [])
              .any((lot) =>
                  lot is Map && (lot['sealedCount'] as num? ?? 0) > 0) ||
          (item['openedPackages'] as List<dynamic>? ?? const [])
              .any((package) => package is Map && package['status'] == 'OPEN');
      if (inUse || hasStock || hasActivePackage) {
        throw DioException(
          requestOptions: options,
          response: Response(
            requestOptions: options,
            statusCode: 409,
            data: {
              'message': inUse
                  ? 'Bahan belum dapat dihapus: masih dipakai di resep.'
                  : 'Bahan belum dapat dihapus: masih memiliki stok atau paket aktif.'
            },
          ),
          type: DioExceptionType.badResponse,
        );
      }
      if (historicalItemIds.contains(itemId)) {
        items = items
            .map((item) =>
                item['id'] == itemId ? {...item, 'isActive': false} : item)
            .toList(growable: false);
        response = {
          'deleted': false,
          'archived': true,
          'message':
              'Bahan diarsipkan dan dipertahankan karena memiliki riwayat penerimaan/mutasi/paket.'
        };
      } else {
        items =
            items.where((item) => item['id'] != itemId).toList(growable: false);
        response = {
          'deleted': true,
          'archived': false,
          'message': 'Bahan berhasil dihapus.'
        };
      }
    } else if (options.method == 'DELETE' &&
        RegExp(r'/inventory/recipes/[^/]+$').hasMatch(options.path)) {
      final recipeId = options.path.split('/').last;
      final recipe = recipes.firstWhere((recipe) => recipe['id'] == recipeId);
      final menuCode = recipe['menuCode']?.toString();
      recipes = recipes
          .where((recipe) => recipe['id'] != recipeId)
          .toList(growable: false);
      response = {
        'deleted': true,
        'menuDeleted': menuCode == null,
        'menuArchived': false,
        'message': 'Resep berhasil dihapus.'
      };
    } else if (options.method == 'POST' &&
        RegExp(r'/inventory/items/[^/]+/archive$').hasMatch(options.path)) {
      final itemId = options.path.split('/')[5];
      items = items
          .map((item) =>
              item['id'] == itemId ? {...item, 'isActive': false} : item)
          .toList(growable: false);
      response = items.firstWhere((item) => item['id'] == itemId);
    } else if (options.method == 'PATCH' &&
        RegExp(r'/inventory/items/[^/]+$').hasMatch(options.path)) {
      final data = options.data as Map<String, dynamic>;
      final itemId = options.path.split('/').last;
      items = items
          .map((item) => item['id'] == itemId ? {...item, ...data} : item)
          .toList(growable: false);
      response = items.firstWhere((item) => item['id'] == itemId);
    } else if (options.method == 'POST' &&
        options.path.endsWith('/inventory/recipes')) {
      final data = Map<String, dynamic>.from(options.data as Map);
      final effectiveMargin = data['targetMarginPercent'] as int? ?? 60;
      response = {
        'id': 'recipe-new',
        ...data,
        'targetMarginPercent': effectiveMargin
      };
      if (data['createMenu'] == true) {
        final lines = (data['lines'] as List).cast<Map>();
        final hpp = lines
            .where((line) => line['modifierId'] == null)
            .fold<double>(0, (sum, line) {
          final item =
              items.firstWhere((item) => item['id'] == line['inventoryItemId']);
          final unitCost = item['averageUnitCost'] is num
              ? (item['averageUnitCost'] as num).toDouble()
              : double.parse(item['averageUnitCost'].toString());
          return sum + (unitCost * (line['quantity'] as num).toDouble());
        });
        final margin = effectiveMargin;
        final price = (hpp * 100 / (100 - margin)).round();
        final code = (data['name'] as String)
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
            .replaceAll(RegExp(r'^-+|-+$'), '');
        final menu = {
          'id': code,
          'code': code,
          'name': data['name'],
          'category': data['category'] ?? 'Menu',
          'description': '',
          'price': price,
          'accent': 12027994,
          'active': true,
          'targetMarginPercent': margin,
          'modifierGroups': <Map<String, dynamic>>[],
        };
        menuItems = [...menuItems, menu];
        recipes = [
          ...recipes,
          {
            'id': 'recipe-new',
            'code': code,
            'menuCode': code,
            'menuItemId': 'menu-new',
            'menuName': data['name'],
            'name': data['name'],
            'price': price,
            'targetMarginPercent': margin,
            'inventoryTracked': true,
            'modifierGroups': <Map<String, dynamic>>[],
            'lines': [
              for (final line in lines)
                {
                  ...Map<String, dynamic>.from(line),
                  'modifierId': line['modifierId'] ?? '',
                  'inventoryItem': items.firstWhere(
                      (item) => item['id'] == line['inventoryItemId']),
                },
            ],
          },
        ];
        response = {
          'id': 'recipe-new',
          'name': data['name'],
          'menuItemId': 'menu-new',
          'menuItem': menu,
        };
      }
    } else if (options.method == 'PATCH' &&
        RegExp(r'/inventory/recipes/[^/]+$').hasMatch(options.path)) {
      final data = Map<String, dynamic>.from(options.data as Map);
      response = {
        'id': 'recipe-id',
        ...data,
      };
      if (data['createMenu'] == true) {
        final lines = (data['lines'] as List).cast<Map>();
        final hpp = lines
            .where((line) => line['modifierId'] == null)
            .fold<double>(0, (sum, line) {
          final item =
              items.firstWhere((item) => item['id'] == line['inventoryItemId']);
          final unitCost = item['averageUnitCost'] is num
              ? (item['averageUnitCost'] as num).toDouble()
              : double.parse(item['averageUnitCost'].toString());
          return sum + (unitCost * (line['quantity'] as num).toDouble());
        });
        final margin = data['targetMarginPercent'] as int? ?? 60;
        final price = (hpp * 100 / (100 - margin)).round();
        final code = (data['name'] as String)
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
            .replaceAll(RegExp(r'^-+|-+$'), '');
        final menu = {
          'id': code,
          'code': code,
          'name': data['name'],
          'category': data['category'] ?? 'Menu',
          'description': '',
          'price': price,
          'accent': 12027994,
          'active': true,
          'targetMarginPercent': margin,
          'modifierGroups': <Map<String, dynamic>>[],
        };
        menuItems = [...menuItems, menu];
        response = {
          'id': 'recipe-id',
          'name': data['name'],
          'menuItemId': 'menu-new',
          'menuItem': menu,
        };
      }
    } else if (options.method == 'GET' && options.path.endsWith('/menu')) {
      response = menuItems;
    } else if (options.path.endsWith('/inventory/movements')) {
      response = [
        {
          'id': 'movement-1',
          'kind': 'RECEIPT',
          'quantityDelta': '500.000',
          'reason': 'counter purchase',
          'createdAt': '2026-01-02T10:00:00.000Z',
          'inventoryItem': {
            'id': 'inventory-1',
            'name': 'Biji kopi',
            'baseUnit': 'GRAM',
          },
        },
        {
          'id': 'movement-2',
          'kind': 'SALE_CONSUMPTION',
          'quantityDelta': '-36.000',
          'reason': null,
          'createdAt': '2026-01-02T10:05:00.000Z',
          'inventoryItem': {
            'id': 'inventory-1',
            'name': 'Biji kopi',
            'baseUnit': 'GRAM',
          },
        },
      ];
    } else if (options.method == 'POST' &&
        RegExp(r'/inventory/items/[^/]+/packages$').hasMatch(options.path)) {
      response = {'id': 'package-lot-1'};
    } else if (options.method == 'POST' &&
        RegExp(r'/inventory/packages/[^/]+/(open|discard)$')
            .hasMatch(options.path)) {
      response = {'id': 'package-1'};
    } else if (options.method == 'POST' &&
        options.path.endsWith('/inventory/recipes')) {
      response = {
        'id': 'recipe-new',
        ...Map<String, dynamic>.from(options.data as Map)
      };
    } else if (options.method == 'PATCH' &&
        RegExp(r'/inventory/recipes/[^/]+$').hasMatch(options.path)) {
      response = {
        'id': 'recipe-id',
        ...Map<String, dynamic>.from(options.data as Map)
      };
    } else if (options.method == 'GET' &&
        options.path.endsWith('/inventory/recipes')) {
      response = recipes;
    } else if (options.path.endsWith('/inventory/receipts/manual')) {
      response = {'movements': []};
    } else if (options.method == 'PATCH' &&
        options.path.endsWith('/inventory/items/inventory-1')) {
      final data = options.data as Map<String, dynamic>;
      items = items.map((item) => {...item, ...data}).toList(growable: false);
      response = items.first;
    } else if (options.method == 'PUT' && options.path.endsWith('/recipe')) {
      response = [];
    } else {
      response = {'id': 'inventory-1'};
    }
    return ResponseBody.fromString(
      jsonEncode(response),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType]
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
