import 'dart:async';

import 'package:cross_file/cross_file.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hallo_kafein_pos/data/local/app_database.dart';
import 'package:hallo_kafein_pos/features/pos/cashier_screen.dart';
import 'package:hallo_kafein_pos/features/pos/checkout_screen.dart';
import 'package:hallo_kafein_pos/features/pos/pos_controller.dart';
import 'package:hallo_kafein_pos/features/pos/pos_models.dart';
import 'package:hallo_kafein_pos/features/pos/pos_order_repository.dart';
import 'package:hallo_kafein_pos/features/pos/pos_repository.dart';
import 'package:hallo_kafein_pos/features/pos/pos_api_client.dart';
import 'package:hallo_kafein_pos/features/pos/pos_session.dart';
import 'package:hallo_kafein_pos/features/pos/owner_pricing_screen.dart';
import 'package:hallo_kafein_pos/features/pos/queue_history_screen.dart';
import 'package:hallo_kafein_pos/main.dart';
import 'package:hallo_kafein_pos/shared/app_theme.dart';
import 'package:hallo_kafein_pos/shared/motion.dart';

void main() {
  testWidgets('uses white, untinted surfaces for dialogs and form sheets',
      (tester) async {
    final theme = buildAppTheme();

    expect(theme.dialogTheme.backgroundColor, AppPalette.surface);
    expect(theme.dialogTheme.surfaceTintColor, Colors.transparent);
    expect(theme.dialogTheme.shape, isA<RoundedRectangleBorder>());
    expect(
      (theme.dialogTheme.shape as RoundedRectangleBorder).borderRadius,
      BorderRadius.zero,
    );
    expect(theme.bottomSheetTheme.backgroundColor, AppPalette.surface);
    expect(theme.bottomSheetTheme.modalBackgroundColor, AppPalette.surface);
    expect(theme.bottomSheetTheme.surfaceTintColor, Colors.transparent);
    expect(
      (theme.bottomSheetTheme.shape as RoundedRectangleBorder).borderRadius,
      BorderRadius.zero,
    );
    expect(theme.cardTheme.shape, isA<RoundedRectangleBorder>());
    expect(
      (theme.cardTheme.shape as RoundedRectangleBorder).borderRadius,
      BorderRadius.zero,
    );
    expect(
      (theme.filledButtonTheme.style!.shape!.resolve({})
              as RoundedRectangleBorder)
          .borderRadius,
      BorderRadius.zero,
    );
    expect(
      (theme.outlinedButtonTheme.style!.shape!.resolve({})
              as RoundedRectangleBorder)
          .borderRadius,
      BorderRadius.zero,
    );
    expect(
      (theme.chipTheme.shape as RoundedRectangleBorder).borderRadius,
      BorderRadius.zero,
    );
    expect(
      (theme.inputDecorationTheme.border as OutlineInputBorder).borderRadius,
      BorderRadius.zero,
    );
    expect(
      (theme.popupMenuTheme.shape as RoundedRectangleBorder).borderRadius,
      BorderRadius.zero,
    );
    expect(
      (theme.menuTheme.style!.shape!.resolve({}) as RoundedRectangleBorder)
          .borderRadius,
      BorderRadius.zero,
    );
    expect(theme.datePickerTheme.shape, isA<RoundedRectangleBorder>());
    expect(
      (theme.datePickerTheme.shape as RoundedRectangleBorder).borderRadius,
      BorderRadius.zero,
    );
    expect(
      (theme.datePickerTheme.rangePickerShape as RoundedRectangleBorder)
          .borderRadius,
      BorderRadius.zero,
    );
    expect(
      (theme.datePickerTheme.dayShape!.resolve({}) as RoundedRectangleBorder)
          .borderRadius,
      BorderRadius.zero,
    );
    expect(
      (theme.datePickerTheme.yearShape!.resolve({}) as RoundedRectangleBorder)
          .borderRadius,
      BorderRadius.zero,
    );
    expect(
      (theme.timePickerTheme.shape as RoundedRectangleBorder).borderRadius,
      BorderRadius.zero,
    );
    expect(
      (theme.timePickerTheme.dayPeriodShape as RoundedRectangleBorder)
          .borderRadius,
      BorderRadius.zero,
    );
    expect(
      (theme.timePickerTheme.hourMinuteShape as RoundedRectangleBorder)
          .borderRadius,
      BorderRadius.zero,
    );
    expect(
      (theme.searchBarTheme.shape!.resolve({}) as RoundedRectangleBorder)
          .borderRadius,
      BorderRadius.zero,
    );
    expect(
      (theme.searchViewTheme.shape as RoundedRectangleBorder).borderRadius,
      BorderRadius.zero,
    );
  });

  testWidgets('rejects cached offline restoration before opening the POS',
      (tester) async {
    final api = _FakeOfflineRestoreApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [posApiClientProvider.overrideWithValue(api)],
        child: const HalloKafeinApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(api.clearSessionCalls, 1);
    expect(find.text('Masuk ke POS'), findsOneWidget);
    expect(find.text('Akun POS wajib terhubung ke server.'), findsOneWidget);
    expect(find.text('Katalog menu'), findsNothing);
    expect(
        find.byKey(const ValueKey('server-connection-required')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('respects reduced-motion preferences for animated feedback',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: Column(
              children: [
                MotionEntrance(
                  delay: const Duration(seconds: 5),
                  child: const Text('Pesanan muncul'),
                ),
                MotionPressable(
                  onTap: () {},
                  child: const Text('Tekan'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
        1);
    expect(find.text('Pesanan muncul'), findsOneWidget);
    expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).duration,
        Duration.zero);
  });

  testWidgets('shows the responsive cashier shell on tablet and phone',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          posApiClientProvider.overrideWithValue(_FakeOwnerModeApi()),
          posOrderRepositoryProvider.overrideWith((ref) {
            final repository =
                DriftPosOrderRepository(AppDatabase(NativeDatabase.memory()));
            ref.onDispose(repository.close);
            return repository;
          }),
        ],
        child: const HalloKafeinApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Katalog menu'), findsOneWidget);
    expect(find.text('Kasir'), findsOneWidget);
    await tester.tap(find.text('Antrean'), warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final branchEntrance = tester.widget<FadeTransition>(
      find.byKey(const ValueKey('branch-entry-fade')),
    );
    expect(branchEntrance.opacity.value, greaterThan(0));
    expect(branchEntrance.opacity.value, lessThan(1));
    expect(branchEntrance.opacity.value, lessThan(.5));
    await tester.pumpAndSettle();
    expect(find.text('Antrean racik'), findsOneWidget);
    expect(find.text('Pesanan yang sedang menunggu tangan barista.'),
        findsNothing);
    expect(find.text('Semua pesanan selesai'), findsNothing);
    expect(find.text('Pesanan baru akan muncul di sini setelah dicatat.'),
        findsNothing);
    expect(
      tester
          .widget<Semantics>(find.byKey(
            const ValueKey('desktop-nav-semantic-Antrean'),
          ))
          .properties
          .selected,
      isTrue,
    );
    await tester.tap(find.text('Kasir'));
    await tester.pumpAndSettle();
    expect(find.text('Katalog menu'), findsOneWidget);
    expect(find.text('Hallo.Kafein'), findsWidgets);
    expect(find.bySemanticsLabel('Logo kucing Hallo.Kafein'), findsOneWidget);
    expect(find.text('POINT OF SALE'), findsNothing);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byKey(const ValueKey('desktop-sidebar')), findsOneWidget);
    expect(find.text('Kasir'), findsWidgets);
    final underlineFinder =
        find.byKey(const ValueKey('desktop-nav-underline-Kasir'));
    final underline = tester.widget<AnimatedContainer>(underlineFinder);
    final underlineDecoration = underline.decoration! as BoxDecoration;
    expect(underline.constraints?.maxWidth, 156);
    expect(underline.constraints?.maxHeight, 2);
    expect(underlineDecoration.color, AppPalette.roast);
    final underlineRect = tester.getRect(
      find.byKey(const ValueKey('desktop-nav-underline-Kasir')),
    );
    expect(
      underlineRect.left,
      closeTo(tester.getRect(find.text('Kasir').last).left, 0.1),
      reason: 'active underline starts flush with its label',
    );
    expect(
      underlineRect.width,
      greaterThan(tester.getSize(find.text('Kasir').last).width),
    );
    final desktopSidebar = tester.widget<Container>(
      find.byKey(const ValueKey('desktop-sidebar')),
    );
    expect(desktopSidebar.decoration, isA<BoxDecoration>());
    expect((desktopSidebar.decoration! as BoxDecoration).color,
        AppPalette.surface);
    expect(
      tester
          .widget<Semantics>(find.byKey(
            const ValueKey('desktop-nav-semantic-Kasir'),
          ))
          .properties
          .selected,
      isTrue,
    );

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile-navigation-bar')), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(
      tester
          .widget<Semantics>(find.byKey(
            const ValueKey('mobile-nav-semantic-Kasir'),
          ))
          .properties
          .selected,
      isTrue,
    );
    expect(find.text('Inventory'), findsOneWidget,
        reason:
            'authenticated owner sessions expose the inventory destination');
    await tester.tap(find.text('Laporan').last);
    await tester.pumpAndSettle();
    expect(find.text('Business Intelligence'), findsNothing);
    expect(find.text('Laporan').first, findsOneWidget);
    expect(
      tester
          .widget<Semantics>(find.byKey(
            const ValueKey('mobile-nav-semantic-Laporan'),
          ))
          .properties
          .selected,
      isTrue,
    );
    final mobileNavBar = tester.widget<Container>(
      find.byKey(const ValueKey('mobile-navigation-bar')),
    );
    final navDecoration = mobileNavBar.decoration! as BoxDecoration;
    expect(
      navDecoration.color,
      AppPalette.roastDeep.withValues(alpha: .84),
    );
    expect(navDecoration.borderRadius, isNull);
    final activeUnderline = tester.widget<AnimatedContainer>(
      find.byKey(const ValueKey('mobile-nav-underline-Laporan')),
    );
    expect(
      activeUnderline.constraints?.constrainWidth(double.infinity),
      26,
    );
    expect(
      (activeUnderline.decoration! as BoxDecoration).color,
      AppPalette.turquoise,
    );
    final inactiveUnderline = tester.widget<AnimatedContainer>(
      find.byKey(const ValueKey('mobile-nav-underline-Kasir')),
    );
    expect(
      inactiveUnderline.constraints?.constrainWidth(double.infinity),
      0,
    );
    expect(find.text('Bahan Baku'), findsOneWidget);
    expect(find.text('Pemakaian & riwayat stok'), findsOneWidget,
        reason: 'authenticated sessions can view server inventory history');
    expect(find.text('Penjualan'), findsOneWidget);
    expect(find.text('Transaksi'), findsNothing,
        reason: 'transaction history is embedded under the sales report');
    expect(find.text('Analisis BI'), findsNothing);
    expect(find.text('HPP & Harga'), findsNothing,
        reason: 'margin and HPP are configured inside each recipe');
    expect(find.text('Stok & Resep'), findsNothing);
    expect(find.text('Inventory'), findsOneWidget);
    tester.view.physicalSize = const Size(320, 400);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Antrean'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Laporan'));
    await tester.pumpAndSettle();
    expect(find.text('Inventory'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Kasir'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(280, 320);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('authenticated Barista can open and use Inventory from POS',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    final api = _FakeBaristaInventoryApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          posApiClientProvider.overrideWithValue(api),
          posOrderRepositoryProvider.overrideWith((ref) {
            final repository =
                DriftPosOrderRepository(AppDatabase(NativeDatabase.memory()));
            ref.onDispose(repository.close);
            return repository;
          }),
        ],
        child: const HalloKafeinApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('desktop-nav-Inventory')), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('desktop-nav-Inventory')),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(find.text('Biji kopi'), findsOneWidget,
        reason: 'desktop Inventory selection must navigate to branch 3');
    await tester.tap(find.byKey(const ValueKey('desktop-nav-Kasir')));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();

    expect(find.byTooltip('Keluar dari akun (Barista)'), findsOneWidget);
    expect(find.byTooltip('Buka mode Owner'), findsNothing);
    expect(find.text('Inventory'), findsOneWidget,
        reason: 'connected accounts keep a separate Inventory destination');
    expect(
      tester
          .getCenter(find.byKey(const ValueKey('mobile-nav-semantic-Antrean')))
          .dx,
      lessThan(
        tester
            .getCenter(
                find.byKey(const ValueKey('mobile-nav-semantic-Inventory')))
            .dx,
      ),
      reason: 'Inventory appears immediately after Antrean in the navigation',
    );
    expect(
      tester
          .getCenter(
              find.byKey(const ValueKey('mobile-nav-semantic-Inventory')))
          .dx,
      lessThan(
        tester
            .getCenter(
                find.byKey(const ValueKey('mobile-nav-semantic-Laporan')))
            .dx,
      ),
    );
    await tester.tap(find.text('Inventory').last);
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();

    expect(find.text('Biji kopi'), findsOneWidget);
    expect(find.text('1000 g'), findsOneWidget);
    expect(find.text('Stok masuk'), findsNothing);
    expect(find.text('Biaya rata-rata / g'), findsNothing);
    expect(find.text('Stok masuk'), findsNothing);
    expect(find.text('Sesuaikan'), findsNothing);
    expect(find.text('Batas restock'), findsNothing);
    expect(find.text('Tambah bahan'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('inventory-item-beans')));
    await tester.pumpAndSettle();
    expect(find.text('Biaya bahan rata-rata / g'), findsOneWidget);
    expect(find.text('Stok masuk'), findsOneWidget);
    expect(find.text('Sesuaikan'), findsOneWidget);
    expect(find.text('Batas restock'), findsNWidgets(2));
    await tester.tap(find.text('Tutup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bahan Baku'));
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
    expect(find.text('Nama bahan'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama bahan'), 'Susu Barista');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Kategori bahan'), 'Susu');
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-label')), 'box');
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-quantity')), '1000');
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('inventory-package-count')), '1');
    await tester.enterText(
        find.byKey(const ValueKey('inventory-opening-unit-cost')), '36000');
    await tester.tap(find.byKey(const ValueKey('inventory-save')));
    await tester.pumpAndSettle();
    expect(api.createdItems, ['Susu Barista']);

    await tester.tap(find.text('Resep & Menu'));
    await tester.pumpAndSettle();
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
    expect(find.text('Nama resep'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama resep'), 'Latte Barista');
    await tester.tap(find.byType(DropdownButtonFormField<String?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Latte').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('beans:')), findsNothing);
    await tester.ensureVisible(
        find.byKey(const ValueKey('recipe-add-ingredient-')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('recipe-add-ingredient-')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('recipe-pick-beans')));
    await tester.pumpAndSettle();
    final quantity = find.byKey(const ValueKey('beans:'));
    await tester.ensureVisible(quantity);
    await tester.enterText(quantity, '18');
    await tester.pump();
    final saveRecipe = find.widgetWithText(FilledButton, 'Simpan resep');
    expect(tester.widget<FilledButton>(saveRecipe).onPressed, isNotNull,
        reason: 'a named recipe with an entered ingredient must be saveable');
    await tester.ensureVisible(saveRecipe);
    await tester.tap(saveRecipe);
    await tester.pumpAndSettle();
    expect(api.createdRecipes, ['Latte Barista']);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('opens Owner PIN keypad responsively and unlocks Owner mode',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    final api = _FakeOwnerModeApi();
    final previousFilePicker = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _OwnerWorkbookPicker();
    addTearDown(() => FilePickerPlatform.instance = previousFilePicker);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          posApiClientProvider.overrideWithValue(api),
          posOrderRepositoryProvider.overrideWith((ref) {
            final repository =
                DriftPosOrderRepository(AppDatabase(NativeDatabase.memory()));
            ref.onDispose(repository.close);
            return repository;
          }),
        ],
        child: const HalloKafeinApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Buka mode Owner'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Buka mode Owner'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Masukkan PIN'), findsOneWidget);
    expect(find.text('PIN Owner diperlukan untuk membuka mode admin'),
        findsOneWidget);
    expect(find.byKey(const ValueKey('owner-pin-digit-9')), findsOneWidget);
    expect(find.text('Jualan jadi lebih mudah'), findsOneWidget,
        reason: 'wide screens show the welcome and PIN panels side by side');
    expect(
        tester
            .widget<FilledButton>(find.byKey(
              const ValueKey('owner-pin-submit'),
            ))
            .onPressed,
        isNull);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(1024, 768);
    await tester.pumpAndSettle();
    expect(find.text('Jualan jadi lebih mudah'), findsOneWidget,
        reason: 'landscape tablets retain the split-screen layout');
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(320, 360);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(320, 520);
    await tester.pumpAndSettle();

    for (var index = 0; index < 13; index++) {
      await tester.tap(find.byKey(const ValueKey('owner-pin-digit-0')));
    }
    await tester.pumpAndSettle();
    expect(find.text('+6'), findsOneWidget,
        reason: 'PIN entry stops at the server-supported 12 digits');
    await tester.tap(find.byKey(const ValueKey('owner-pin-clear')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.byKey(
            const ValueKey('owner-pin-submit'),
          ))
          .onPressed,
      isNull,
      reason: 'clear resets the PIN and disables submission',
    );

    await tester.tap(find.byKey(const ValueKey('owner-pin-digit-1')));
    await tester.tap(find.byKey(const ValueKey('owner-pin-digit-2')));
    await tester.tap(find.byKey(const ValueKey('owner-pin-digit-3')));
    await tester.tap(find.byKey(const ValueKey('owner-pin-digit-4')));
    await tester.tap(find.byKey(const ValueKey('owner-pin-digit-5')));
    await tester.tap(find.byKey(const ValueKey('owner-pin-digit-9')));
    await tester.tap(find.byKey(const ValueKey('owner-pin-delete')));
    await tester.tap(find.byKey(const ValueKey('owner-pin-digit-6')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.byKey(
            const ValueKey('owner-pin-submit'),
          ))
          .onPressed,
      isNotNull,
      reason: 'submit activates after six PIN digits are entered',
    );
    await tester.tap(find.byKey(const ValueKey('owner-pin-submit')));

    await tester.pumpAndSettle();
    expect(api.unlockCalls, 1);
    expect(find.byTooltip('Kunci mode Owner'), findsOneWidget);
    expect(find.text('Inventory'), findsWidgets,
        reason:
            'connected Owner sessions have a distinct Inventory destination');
    expect(find.text('Laporan'), findsWidgets,
        reason: 'reporting stays available separately from Inventory');
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(320, 720);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Inventory').last);
    await tester.pumpAndSettle();
    expect(find.text('Inventory'), findsWidgets);
    expect(find.text('Tambah bahan'), findsOneWidget);
    expect(find.text('Inventory tersedia saat akun terhubung ke server.'),
        findsNothing);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Laporan').last);
    await tester.pumpAndSettle();
    expect(find.text('Hubungkan akun server untuk melihat laporan stok.'),
        findsNothing);
    expect(find.text('HPP & Harga'), findsNothing,
        reason: 'price setting belongs to each recipe, not reporting');
    await tester.scrollUntilVisible(
      find.text('Data outlet'),
      200,
      scrollable: find.descendant(
        of: find.byKey(const PageStorageKey<String>('business-intelligence')),
        matching: find.byType(Scrollable).first,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Data outlet'));
    await tester.pumpAndSettle();
    expect(find.text('Backup dan pindah data outlet'), findsOneWidget);
    expect(find.text('Outlet tujuan dari sesi aktif: Test Outlet'),
        findsOneWidget);
    await tester.tap(find.text('Pilih workbook'));
    await tester.pumpAndSettle();
    final importButton =
        find.text('Tinjau & impor ke Test Outlet', skipOffstage: false);
    await tester.ensureVisible(importButton);
    await tester.pumpAndSettle();
    expect(importButton, findsOneWidget);
    expect(find.text('Catatan impor', skipOffstage: false), findsOneWidget);
    expect(
        find.textContaining('Supplier tidak disertakan.', skipOffstage: false),
        findsOneWidget);
    await tester.tap(importButton);
    await tester.pumpAndSettle();
    expect(find.text('Terapkan ke outlet ini?'), findsOneWidget);
    expect(find.textContaining('tidak dihapus'), findsOneWidget);
    await tester.tap(find.text('Konfirmasi impor'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Impor selesai: 3 ditambahkan, 1 diperbarui'),
        findsOneWidget);
    expect(tester.takeException(), isNull);

    final inventoryLabels = find.descendant(
      of: find.byKey(const PageStorageKey<String>('business-intelligence')),
      matching: find.text('Inventory'),
    );
    expect(inventoryLabels, findsNothing,
        reason: 'Inventory is a standalone destination, not a BI tab');
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('locks the local Owner interface while server request is pending',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 600);
    final api = _FakeOwnerModeApi()..lockPending = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          posApiClientProvider.overrideWithValue(api),
          posOrderRepositoryProvider.overrideWith((ref) {
            final repository =
                DriftPosOrderRepository(AppDatabase(NativeDatabase.memory()));
            ref.onDispose(repository.close);
            return repository;
          }),
        ],
        child: const HalloKafeinApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Buka mode Owner'));
    await tester.pumpAndSettle();
    for (final digit in '123456'.split('')) {
      await tester.tap(find.byKey(ValueKey('owner-pin-digit-$digit')));
    }
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.byKey(
            const ValueKey('owner-pin-submit'),
          ))
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.byKey(const ValueKey('owner-pin-submit')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Kunci mode Owner'), findsOneWidget);

    await tester.tap(find.byTooltip('Kunci mode Owner'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Buka mode Owner'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('explains when the API does not expose Owner mode yet',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 600);
    final api = _FakeOwnerModeApi(unlockStatusCode: 404);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          posApiClientProvider.overrideWithValue(api),
          posOrderRepositoryProvider.overrideWith((ref) {
            final repository =
                DriftPosOrderRepository(AppDatabase(NativeDatabase.memory()));
            ref.onDispose(repository.close);
            return repository;
          }),
        ],
        child: const HalloKafeinApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Buka mode Owner'));
    await tester.pumpAndSettle();
    for (final digit in '123456'.split('')) {
      await tester.tap(find.byKey(ValueKey('owner-pin-digit-$digit')));
    }
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.byKey(
            const ValueKey('owner-pin-submit'),
          ))
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.byKey(const ValueKey('owner-pin-submit')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text(
        'Endpoint Owner mode tidak ditemukan. Restart API terbaru dan periksa alamat server.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('owner can export filtered BI analysis to CSV', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    String? copiedCsv;
    final reportApi = _WidgetOwnerReportApi();
    addTearDown(reportApi.close);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedCsv =
              (call.arguments as Map<Object?, Object?>)['text'] as String;
        }
        return null;
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          posControllerProvider.overrideWith(MockBaristaController.new),
          posSessionProvider.overrideWith(_WidgetOwnerReportSession.new),
          posApiClientProvider.overrideWithValue(reportApi),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: BusinessIntelligenceScreen(isOwner: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Analisis BI'), findsNothing);
    await tester.ensureVisible(find.text('Penjualan'));
    await tester.tap(find.text('Penjualan'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Ringkasan finansial server'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('bi-period-last7Days')));
    await tester.pumpAndSettle();
    final exportButton = find.byKey(const ValueKey('bi-export-menu'));
    await tester.ensureVisible(exportButton);
    await tester.pumpAndSettle();
    expect(tester.getRect(exportButton).bottom,
        lessThanOrEqualTo(tester.view.physicalSize.height));
    await tester.tap(exportButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salin transaksi CSV'));
    await tester.pumpAndSettle();

    final preview = tester
        .widget<SelectableText>(find.byKey(const ValueKey('bi-csv-preview')))
        .data!;
    expect(RegExp(r'barista-\d{2}').allMatches(preview).length, 28);
    expect(preview, contains('Waktu transaksi (UTC)'));
    expect(
      RegExp(r'\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?Z')
          .hasMatch(preview),
      isTrue,
      reason: 'transaction timestamps are ISO 8601 UTC instants ending in Z',
    );
    expect(preview, isNot(contains('Waktu lokal (device)')));
    expect(preview, contains('barista-00'));
    expect(preview, contains('barista-06'));
    expect(preview, isNot(contains('barista-07')));

    await tester.tap(find.byKey(const ValueKey('bi-csv-copy')));
    await tester.pumpAndSettle();
    expect(copiedCsv, preview);
    final businessIntelligence =
        find.byKey(const PageStorageKey<String>('business-intelligence'));
    final verticalBi = find.descendant(
      of: businessIntelligence,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    );
    tester.state<ScrollableState>(verticalBi.first).position.jumpTo(0);
    await tester.pumpAndSettle();
    final horizontalPeriodScrollables = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.right,
    );
    final periodPosition = tester
        .state<ScrollableState>(horizontalPeriodScrollables.last)
        .position;
    periodPosition.jumpTo(periodPosition.maxScrollExtent);
    await tester.pumpAndSettle();
    final customPeriod = find.byKey(const ValueKey('bi-period-custom'));
    await tester.tap(customPeriod);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Switch to input'));
    await tester.pumpAndSettle();
    final dateFields = find.byType(TextField);
    expect(dateFields, findsNWidgets(2));
    final today = DateTime.now();
    String dateInput(DateTime date) => '${date.month}/${date.day}/${date.year}';
    await tester.enterText(
      dateFields.at(0),
      dateInput(today.subtract(const Duration(days: 2))),
    );
    await tester.enterText(dateFields.at(1), dateInput(today));
    await tester.tap(find.byType(TextButton).last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('bi-export-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bi-export-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salin transaksi CSV'));
    await tester.pumpAndSettle();
    final customPreview = tester
        .widget<SelectableText>(find.byKey(const ValueKey('bi-csv-preview')))
        .data!;
    expect(customPreview, contains('barista-00'));
    expect(customPreview, contains('barista-01'));
    expect(customPreview, contains('barista-02'));
    expect(customPreview, isNot(contains('barista-03')));
    expect(RegExp(r'barista-\d{2}').allMatches(customPreview).length, 12);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();

    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('barista can scroll through cashier, queue, and BI transactions',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 600);
    final api = _FakeBaristaInventoryApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          posControllerProvider.overrideWith(MockBaristaController.new),
          posApiClientProvider.overrideWithValue(api),
          posOrderRepositoryProvider.overrideWith((ref) {
            final repository = MemoryPosOrderRepository(api: api);
            ref.onDispose(repository.close);
            return repository;
          }),
        ],
        child: const HalloKafeinApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cari kopi favorit…'), findsOneWidget);
    final lastMenu = find.text('Strawberry Matcha');
    await tester.ensureVisible(lastMenu);
    await tester.pumpAndSettle();
    expect(tester.getRect(lastMenu).bottom,
        lessThanOrEqualTo(tester.view.physicalSize.height));

    await tester.tap(find.text('Antrean'));
    await tester.pumpAndSettle();
    expect(find.text('Antrean racik'), findsOneWidget);
    final lastQueueOrder = find.text('#barista-17');
    await tester.scrollUntilVisible(
      lastQueueOrder,
      420,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(lastQueueOrder).bottom,
        lessThanOrEqualTo(tester.view.physicalSize.height));

    await tester.tap(find.text('Laporan'));
    await tester.pumpAndSettle();
    expect(find.text('Business Intelligence'), findsNothing);
    expect(find.text('Laporan').first, findsOneWidget);
    expect(find.text('Inventory'), findsOneWidget,
        reason: 'authenticated Barista sessions can view outlet inventory');
    expect(find.text('Bahan & Stok'), findsNothing);
    expect(find.text('Stok & Resep'), findsNothing);
    expect(find.text('Penjualan'), findsOneWidget);
    expect(find.text('Laporan'), findsWidgets);
    expect(find.text('Penjualan'), findsOneWidget);
    await tester.ensureVisible(find.text('Penjualan'));
    await tester.tap(find.text('Penjualan'));
    await tester.pumpAndSettle();
    expect(find.text('Catatan penjualan'), findsOneWidget);
    expect(find.text('Transaksi'), findsOneWidget,
        reason: 'the Barista report retains its read-only transaction list');
    expect(find.text('Analisis BI'), findsNothing);
    expect(find.text('HPP & Harga'), findsNothing);
    expect(find.text('Catatan penjualan'), findsOneWidget);
    expect(find.text('TOTAL PEMBAYARAN TERCATAT'), findsOneWidget);
    expect(find.text('Tunai'), findsWidgets);
    expect(find.text('QRIS · manual'), findsOneWidget);
    expect(find.byKey(const ValueKey('barista-transaction-count')),
        findsOneWidget);

    expect(find.text('18 transaksi server dalam periode ini'), findsOneWidget);
    await tester
        .ensureVisible(find.byKey(const ValueKey('bi-period-last7Days')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bi-period-last7Days')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('7 transaksi server dalam periode ini'), findsOneWidget);
    expect(api.salesReportRequests.last, {
      'from': _dateLabel(DateTime.now().subtract(const Duration(days: 6))),
      'to': _dateLabel(DateTime.now()),
      'allHistory': false,
      'ownerAnalysis': false,
    });
    expect(find.byKey(const ValueKey('sales-trend-chart')), findsOneWidget);
    expect(find.text('7 transaksi · data server tersinkron'), findsOneWidget);
    expect(find.textContaining('Tren penjualan harian'), findsOneWidget);
    expect(find.text('Menu terjual'), findsOneWidget);
    expect(find.text('Latte'), findsOneWidget);
    expect(find.text('14 unit'), findsNWidgets(2));

    final selectedDayBefore = tester
        .widget<Text>(find.byKey(const ValueKey('sales-trend-selected-day')))
        .data;
    final chartInteraction =
        find.byKey(const ValueKey('sales-trend-interaction'));
    await tester.ensureVisible(chartInteraction);
    final interactionSemantics = tester.widget<Semantics>(chartInteraction);
    expect(
        interactionSemantics.properties.label, 'Grafik tren penjualan harian');
    expect(interactionSemantics.properties.hint,
        'Geser grafik untuk memilih periode');
    expect(interactionSemantics.properties.onIncrease, isNotNull);
    expect(interactionSemantics.properties.onDecrease, isNotNull);
    interactionSemantics.properties.onIncrease!();
    await tester.pumpAndSettle();
    final selectedDayAfter = tester
        .widget<Text>(find.byKey(const ValueKey('sales-trend-selected-day')))
        .data;
    expect(selectedDayAfter, isNot(selectedDayBefore),
        reason: 'accessible graph actions can change the selected day');
    expect(find.text('Menu terjual'), findsOneWidget,
        reason: 'the report ranks products using server aggregates');

    expect(find.byKey(const ValueKey('bi-export-menu')), findsNothing,
        reason: 'Barista sessions must not expose Owner report exports');

    final biScroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('business-intelligence')),
      matching: find.byType(Scrollable),
    );
    tester.state<ScrollableState>(biScroll.first).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Penjualan'));
    await tester.tap(find.text('Penjualan'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('bi-period-today')));
    await tester.tap(find.byKey(const ValueKey('bi-period-today')));
    await tester.pumpAndSettle();
    expect(find.text('1 transaksi server dalam periode ini'), findsOneWidget);
    expect(api.salesReportRequests.last, {
      'from': _dateLabel(DateTime.now()),
      'to': _dateLabel(DateTime.now()),
      'allHistory': false,
      'ownerAnalysis': false,
    });
    await tester.ensureVisible(find.byKey(const ValueKey('bi-period-all')));
    await tester.tap(find.byKey(const ValueKey('bi-period-all')));
    await tester.pumpAndSettle();
    expect(find.text('18 transaksi server dalam periode ini'), findsOneWidget);

    final biScrollState = tester.state<ScrollableState>(biScroll.first);
    final offsetBefore = biScrollState.position.pixels;
    await tester.drag(find.text('Catatan penjualan'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(biScrollState.position.pixels, greaterThan(offsetBefore),
        reason: 'BI header, tabs, and report must share one vertical scroll');

    expect(find.text('Catatan penjualan'), findsOneWidget);
    expect(find.text('Transaksi'), findsOneWidget);
    expect(find.text('18 transaksi server dalam periode ini'), findsOneWidget);

    expect(api.salesReportRequests.last, containsPair('allHistory', true));
    expect(api.salesReportRequests.last, containsPair('ownerAnalysis', false));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('shows an empty state when the server catalog has no menu',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 400);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          menuProvider.overrideWith((ref) => const <Product>[]),
          posControllerProvider.overrideWith(MockPosController.new),
          posOrderRepositoryProvider.overrideWith((ref) {
            final repository =
                DriftPosOrderRepository(AppDatabase(NativeDatabase.memory()));
            ref.onDispose(repository.close);
            return repository;
          }),
        ],
        child: const MaterialApp(
          home: Scaffold(body: OwnerPricingScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Katalog menu belum tersedia'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('calculates recipe HPP and applies recommended owner price',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          posOrderRepositoryProvider.overrideWith((ref) {
            final repository =
                DriftPosOrderRepository(AppDatabase(NativeDatabase.memory()));
            ref.onDispose(repository.close);
            return repository;
          }),
        ],
        child: const MaterialApp(
          home: Scaffold(body: OwnerPricingScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Catat bahan pertama'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tambah bahan'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Nama bahan'), 'Biji kopi');
    await tester.enterText(
        find.widgetWithText(TextField, 'Isi kemasan'), '1000');
    await tester.enterText(
        find.widgetWithText(TextField, 'Harga beli per kemasan'), '85000');
    final unitDropdown = tester.widget<DropdownButtonFormField<String>>(
        find.byType(DropdownButtonFormField<String>));
    expect(unitDropdown.initialValue, 'g');
    await tester.tap(find.text('Simpan bahan'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Tambah bahan ke resep'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Takaran per porsi'), '18');
    await tester.tap(find.text('Simpan takaran'));
    await tester.pumpAndSettle();
    expect(find.text('HPP hasil resep'), findsOneWidget);
    expect(find.text('Rp1.530'), findsWidgets);
    expect(find.text('Selisih kotor/porsi'), findsOneWidget);

    final controller = tester.element(find.byType(OwnerPricingScreen));
    final posController = ProviderScope.containerOf(controller, listen: false)
        .read(posControllerProvider.notifier);
    await posController.saveIngredient(const Ingredient(
      id: 'ing-missing',
      name: 'Bahan hilang',
      packageQuantity: 100,
      packagePrice: 5000,
      unit: 'g',
    ));
    await posController.saveRecipeLines('aren-latte', const [
      RecipeLine(
          productId: 'aren-latte', ingredientId: 'ing-missing', quantity: 5),
    ]);
    expect(
      () => posController.saveRecipeLines('aren-latte', const [
        RecipeLine(
            productId: 'aren-latte', ingredientId: 'unknown', quantity: 2),
      ]),
      throwsArgumentError,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Terapkan harga'), findsOneWidget);
    await posController.saveIngredient(const Ingredient(
      id: 'ing-missing',
      name: 'Bahan hilang',
      packageQuantity: 100,
      packagePrice: 100,
      unit: 'g',
    ));
    await tester.pumpAndSettle();
    final saveButton = find.text('Terapkan harga Rp13');
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pumpAndSettle();
    expect(find.textContaining('Harga Kopi Susu Gula Aren diterapkan'),
        findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('avoids app bar overflow on a narrow screen', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(280, 520);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          posApiClientProvider.overrideWithValue(_FakeOwnerModeApi()),
          posOrderRepositoryProvider.overrideWith((ref) {
            final repository =
                DriftPosOrderRepository(AppDatabase(NativeDatabase.memory()));
            ref.onDispose(repository.close);
            return repository;
          }),
        ],
        child: const HalloKafeinApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Buka mode Owner'));
    await tester.pumpAndSettle();

    expect(find.byType(IconButton), findsWidgets);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(240, 520);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('owner-pin-clear')), findsOneWidget);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(240, 320);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets(
      'shows the receipt after completing the order and offers a print placeholder',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    final repository = MemoryPosOrderRepository();
    final container = ProviderContainer(
      overrides: [posOrderRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    addTearDown(repository.close);
    await container.read(posControllerProvider.future);
    container
        .read(posControllerProvider.notifier)
        .addToCart(demoProducts[6], const []);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => CashierScreen(
              onCheckout: () {},
              onCompleteOrder: (method, amountReceived) =>
                  completeOrderAndShowReceipt(
                context: context,
                ref: ref,
                method: method,
                amountReceived: amountReceived,
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Cash'), findsOneWidget);
    expect(find.text('QRIS'), findsOneWidget);
    expect(find.text('Complete Order'), findsOneWidget);
    await tester.tap(find.text('Uang pas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Complete Order'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Pratinjau struk'), findsNothing);
    expect(await repository.watchOrders().first, hasLength(1),
        reason: 'completing an order saves it before showing the receipt');
    expect(find.text('Struk pesanan'), findsOneWidget);
    expect(find.text('STRUK PEMBAYARAN'), findsOneWidget);
    expect(find.textContaining('1× Espresso Tonic'), findsOneWidget);
    expect(find.byKey(const ValueKey('print-order-receipt')), findsOneWidget);
    expect(find.byKey(const ValueKey('done-order-receipt')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('print-order-receipt')));
    await tester.pump();
    expect(find.text('Fitur cetak struk belum terhubung.'), findsOneWidget);
    expect(find.text('Struk pesanan'), findsOneWidget,
        reason: 'the placeholder print button must not dismiss the receipt');
    await tester.tap(find.byKey(const ValueKey('done-order-receipt')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final savedOrders = await repository.watchOrders().first;
    expect(savedOrders, hasLength(1));
    expect(savedOrders.single.paymentMethod, PaymentMethod.cash);
    expect(savedOrders.single.fulfillmentStatus, FulfillmentStatus.completed);
    expect(savedOrders.single.amountReceived, savedOrders.single.total);
    expect(savedOrders.single.change, 0);
    expect(container.read(posControllerProvider).requireValue.cart, isEmpty);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets(
      'the detailed checkout records QRIS without claiming payment verification',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    final api = _CheckoutAckApi();
    final repository = MemoryPosOrderRepository(api: api);
    final container = ProviderContainer(
      overrides: [
        posControllerProvider.overrideWith(MockCheckoutController.new),
        posOrderRepositoryProvider.overrideWithValue(repository),
        posApiClientProvider.overrideWithValue(api),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(repository.close);
    addTearDown(api.close);
    await api.setSessionToken('checkout-test-token');
    await container.read(posControllerProvider.future);
    Future<PosOrder?>? checkoutResult;

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              key: const ValueKey('open-detailed-checkout'),
              onPressed: () {
                checkoutResult = showModalBottomSheet<PosOrder>(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  backgroundColor: Colors.transparent,
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * .94,
                  ),
                  builder: (_) => const CheckoutScreen(),
                );
              },
              child: const Text('Open checkout'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const ValueKey('open-detailed-checkout')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('QRIS'));
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('qris-manual-payment-note')), findsOneWidget);
    expect(find.text('Kirim QRIS ke server'), findsOneWidget);
    await tester.tap(find.text('Kirim QRIS ke server'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('BUKTI PENCATATAN PESANAN'), findsOneWidget);
    expect(find.text('QRIS · dicatat manual'), findsOneWidget);
    expect(find.textContaining('Belum diverifikasi oleh aplikasi'),
        findsOneWidget);
    expect(find.text('Simpan catatan QRIS'), findsNothing);
    expect(find.text('Cetak struk'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final checkoutResponse = await checkoutResult!;
    final saved = (await repository.watchOrders().first).single;
    expect(api.createOrderCalls, 1);
    expect(checkoutResponse?.paymentMethod, PaymentMethod.qris);
    expect(saved.paymentMethod, PaymentMethod.qris);
    expect(saved.fulfillmentStatus, FulfillmentStatus.completed);
    expect(saved.amountReceived, isNull);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets(
      'edits order items before completion and then shows the QRIS receipt',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    final repository = MemoryPosOrderRepository();
    final container = ProviderContainer(
      overrides: [
        posControllerProvider.overrideWith(MockCheckoutController.new),
        posOrderRepositoryProvider.overrideWithValue(repository),
        menuProvider.overrideWithValue([
          Product(
            id: 'latte',
            name: 'Latte',
            category: 'Kopi',
            description: 'Espresso dan susu',
            price: 28000,
            accent: 0xff315b49,
            modifierGroups: const [],
          ),
        ]),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(repository.close);
    await container.read(posControllerProvider.future);
    Future<PosOrder?>? checkoutResult;

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Scaffold(
          body: Builder(
            builder: (context) => Consumer(
              builder: (context, ref, _) => CashierScreen(
                onCheckout: () {
                  checkoutResult = showModalBottomSheet<PosOrder>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    backgroundColor: Colors.transparent,
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * .94,
                    ),
                    builder: (_) => const CheckoutScreen(),
                  );
                },
                onCompleteOrder: (method, amountReceived) =>
                    completeOrderAndShowReceipt(
                  context: context,
                  ref: ref,
                  method: method,
                  amountReceived: amountReceived,
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Lihat pesanan'), findsOneWidget);
    await tester.tap(find.text('Lihat pesanan'));
    await tester.pumpAndSettle();
    expect(find.text('1× Latte'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('checkout-increase-latte:hot')));
    await tester.pumpAndSettle();
    expect(
      container.read(posControllerProvider).requireValue.cart.single.quantity,
      2,
    );
    await tester.tap(find.byKey(const ValueKey('checkout-decrease-latte:hot')));
    await tester.pumpAndSettle();
    expect(
      container.read(posControllerProvider).requireValue.cart.single.quantity,
      1,
    );
    await tester.tap(find.byKey(const ValueKey('checkout-increase-latte:hot')));
    await tester.pumpAndSettle();
    expect(
      container.read(posControllerProvider).requireValue.cart.single.quantity,
      2,
    );

    await tester.ensureVisible(find.text('QRIS'));
    await tester.tap(find.text('QRIS'));
    await tester.pumpAndSettle();
    expect(find.text('Kirim QRIS ke server'), findsOneWidget);
    expect(find.byKey(const ValueKey('cash-received-field')), findsNothing);
    expect(
        find.byKey(const ValueKey('qris-manual-payment-note')), findsOneWidget);
    await tester.tap(find.text('Kirim QRIS ke server'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('BUKTI PENCATATAN PESANAN'), findsOneWidget);
    expect(find.text('2× Latte'), findsOneWidget);
    expect(find.text('QRIS · dicatat manual'), findsOneWidget);
    expect(find.text('Simpan catatan QRIS'), findsNothing);
    expect(find.text('Cetak struk'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(find.textContaining('Belum diverifikasi oleh aplikasi'),
        findsOneWidget);
    expect(await repository.watchOrders().first, hasLength(1));

    await tester.tap(find.text('Done'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final completedOrder = await checkoutResult!;

    final saved = (await repository.watchOrders().first).single;
    expect(completedOrder?.lines.single.quantity, 2);
    expect(saved.paymentMethod, PaymentMethod.qris);
    expect(saved.fulfillmentStatus, FulfillmentStatus.completed);
    expect(saved.amountReceived, isNull);
    expect(saved.change, isNull);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('keeps checkout scrollable on a short phone screen',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 520);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          posControllerProvider.overrideWith(MockCheckoutController.new),
          posOrderRepositoryProvider.overrideWith((ref) {
            final repository =
                DriftPosOrderRepository(AppDatabase(NativeDatabase.memory()));
            ref.onDispose(repository.close);
            return repository;
          }),
        ],
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(body: CheckoutScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Tunai'), findsOneWidget);
    expect(find.text('QRIS'), findsOneWidget);
    expect(find.text('Hitung kembalian'), findsNothing);
    expect(find.text('Catat manual'), findsNothing);
    expect(find.textContaining('payment gateway'), findsNothing);

    final scrollable = find.byType(SingleChildScrollView).first;
    await tester.drag(scrollable, const Offset(0, -450));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('formats the received-cash field while typing', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 1000);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          posControllerProvider.overrideWith(MockCheckoutController.new),
          posOrderRepositoryProvider.overrideWith((ref) {
            final repository =
                DriftPosOrderRepository(AppDatabase(NativeDatabase.memory()));
            ref.onDispose(repository.close);
            return repository;
          }),
        ],
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(body: CheckoutScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '1000000');
    await tester.pump();

    expect(find.byType(TextField), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '1.000.000');
    expect(find.text('Subtotal'), findsOneWidget);
    expect(find.text('Diskon (0%)'), findsOneWidget);
    expect(find.text('Biaya layanan (5%)'), findsNothing);
    expect(find.text('Pajak (11%)'), findsOneWidget);
    expect(find.text('Total tagihan'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('keeps full product names visible on compact cards',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          posControllerProvider.overrideWith(MockPosController.new),
          posOrderRepositoryProvider.overrideWith((ref) {
            final repository =
                DriftPosOrderRepository(AppDatabase(NativeDatabase.memory()));
            ref.onDispose(repository.close);
            return repository;
          }),
        ],
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: CashierScreen(
              onCheckout: () {},
              onCompleteOrder: (_, __) async => null,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final name = tester.widget<Text>(find.text('Butterscotch Sea Salt'));
    expect(name.maxLines, 2);
    expect(name.overflow, isNull);
    expect(find.text('Espresso, butterscotch, sea salt'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('cashier charges the selected size price step', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    final container = ProviderContainer(
      overrides: [
        posControllerProvider.overrideWith(SizedCatalogPosController.new),
        posOrderRepositoryProvider.overrideWith((ref) {
          final repository =
              DriftPosOrderRepository(AppDatabase(NativeDatabase.memory()));
          ref.onDispose(repository.close);
          return repository;
        }),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: CashierScreen(
              onCheckout: () {},
              onCompleteOrder: (_, __) async => null,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Latte Ukuran'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cashier-size-large')));
    await tester.pumpAndSettle();
    expect(find.text('Tambah · Rp31.000'), findsOneWidget);
    await tester.tap(find.text('Tambah · Rp31.000'));
    await tester.pumpAndSettle();

    final cart = container.read(posControllerProvider).requireValue.cart;
    expect(cart.single.sizeVariant?.id, 'large');
    expect(cart.single.unitPrice, 31000);
    expect(cart.single.lineTotal, 31000);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('adds a configured drink to the cart', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          posControllerProvider.overrideWith(MockPosController.new),
          posOrderRepositoryProvider.overrideWith((ref) {
            final repository =
                DriftPosOrderRepository(AppDatabase(NativeDatabase.memory()));
            ref.onDispose(repository.close);
            return repository;
          }),
        ],
        child: MaterialApp.router(
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xff315b49),
            ),
            useMaterial3: true,
          ),
          routerConfig: GoRouter(
            routes: [
              GoRoute(
                path: '/',
                builder: (_, __) => Scaffold(
                  body: CashierScreen(
                    onCheckout: () {},
                    onCompleteOrder: (_, __) async => null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Kopi Susu Gula Aren'));
    await tester.pumpAndSettle();
    expect(find.text('Sajikan'), findsOneWidget);
    expect(find.text('PILIH 1–1'), findsNWidgets(2));
    expect(find.text('BOLEH DILEWATI'), findsOneWidget);

    final panasChoice = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == 'Panas',
    );
    final dinginChoice = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == 'Dingin',
    );
    expect(tester.widget<Semantics>(dinginChoice).properties.selected, isTrue);
    await tester.tap(find.text('Panas'));
    await tester.pumpAndSettle();
    expect(tester.widget<Semantics>(panasChoice).properties.selected, isTrue);
    expect(tester.widget<Semantics>(dinginChoice).properties.selected, isFalse);

    await tester.tap(find.text('Tambah · Rp28.000'));
    await tester.pumpAndSettle();

    expect(find.text('Pesanan baru'), findsOneWidget);
    final cardControl = find.byKey(
      const ValueKey('product-card-quantity-aren-latte'),
    );
    expect(find.descendant(of: cardControl, matching: find.text('1')),
        findsOneWidget);
    await tester.ensureVisible(find.byKey(
      const ValueKey('product-card-quantity-aren-latte'),
    ));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: cardControl, matching: find.byIcon(Icons.add)),
    );
    await tester.pumpAndSettle();
    expect(find.descendant(of: cardControl, matching: find.text('2')),
        findsOneWidget);
    await tester.tap(
      find.descendant(of: cardControl, matching: find.byIcon(Icons.remove)),
    );
    await tester.pumpAndSettle();
    expect(find.descendant(of: cardControl, matching: find.text('1')),
        findsOneWidget);

    expect(find.text('Subtotal'), findsOneWidget);
    expect(find.text('Biaya layanan (5%)'), findsNothing);
    expect(find.text('Pajak (11%)'), findsOneWidget);
    expect(find.text('Total tagihan'), findsOneWidget);
    expect(find.text('Rp31.000'), findsWidgets);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

class _FakeOfflineRestoreApi extends PosApiClient {
  _FakeOfflineRestoreApi() : super(baseUrl: 'https://pos.example.test');

  int clearSessionCalls = 0;

  @override
  Future<bool> checkConnection() async => true;

  @override
  bool get isOfflineSession => true;

  @override
  Future<Map<String, dynamic>?> restoreSession() async => {
        'accessToken': 'cached-token',
        'expiresAt': DateTime.now()
            .add(const Duration(days: 1))
            .toUtc()
            .toIso8601String(),
        'offline': true,
        'ownerModeExpiresAt': null,
        'user': {
          'id': 'owner-id',
          'email': 'owner@example.test',
          'name': 'Cached Owner',
          'role': 'BARISTA',
          'accountRole': 'OWNER',
          'outletId': 'outlet-id',
          'outletName': 'Test Outlet',
        },
      };

  @override
  Future<void> clearSession() async {
    clearSessionCalls += 1;
  }
}

class _FakeBaristaInventoryApi extends PosApiClient {
  _FakeBaristaInventoryApi() : super(baseUrl: 'https://pos.example.test');

  @override
  Future<bool> checkConnection() async => true;

  final List<String> createdItems = [];
  final List<String> createdRecipes = [];
  final List<Map<String, Object?>> salesReportRequests = [];

  @override
  Future<Map<String, dynamic>> fetchSalesReport({
    String? from,
    String? to,
    bool allHistory = false,
    bool ownerAnalysis = false,
  }) async {
    salesReportRequests.add({
      if (from != null) 'from': from,
      if (to != null) 'to': to,
      'allHistory': allHistory,
      'ownerAnalysis': ownerAnalysis,
    });
    final today = DateTime.now();
    final start = allHistory || from == null
        ? today.subtract(const Duration(days: 17))
        : DateTime.parse(from);
    final end = to == null ? today : DateTime.parse(to);
    final days = end.difference(start).inDays + 1;
    final count = allHistory ? 18 : days.clamp(1, 18);
    final trend = List<Map<String, Object>>.generate(count, (index) {
      final date = start.add(Duration(days: index));
      final label =
          '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
      return {
        'date': label,
        'label': label,
        'transactions': 1,
        'units': 2,
      };
    });
    return {
      'period': {
        'from': start.toUtc().toIso8601String(),
        'toExclusive':
            end.add(const Duration(days: 1)).toUtc().toIso8601String(),
        'timezone': 'Asia/Jakarta',
        'localFrom': trend.first['date'],
        'localTo': trend.last['date'],
      },
      'summary': {
        'transactions': count,
        'payments': {
          'total': count * 1000,
          'cash': {'count': count, 'amount': count * 1000},
          'qris': {
            'count': 0,
            'amount': 0,
            'label': 'QRIS dicatat manual — belum terverifikasi',
          },
        },
      },
      'dataQuality': {'timezoneWarning': null},
      'operational': {
        'trendInterval': 'day',
        'trend': trend,
        'products': [
          {'productId': 'latte', 'name': 'Latte', 'units': count * 2},
        ],
      },
    };
  }

  @override
  Future<Map<String, dynamic>?> restoreSession() async => {
        'accessToken': 'barista-token',
        'expiresAt': DateTime.now()
            .add(const Duration(days: 1))
            .toUtc()
            .toIso8601String(),
        'user': {
          'id': 'barista-id',
          'email': 'barista@example.test',
          'name': 'Test Barista',
          'role': 'BARISTA',
          'accountRole': 'BARISTA',
          'outletId': 'outlet-id',
          'outletName': 'Test Outlet',
        },
      };

  @override
  Future<List<Product>> fetchMenu() async => const [
        Product(
          id: 'latte',
          name: 'Latte',
          category: 'Kopi',
          description: '',
          price: 20000,
          accent: 0xffb8865a,
          modifierGroups: [],
        ),
      ];

  @override
  Future<List<Map<String, dynamic>>> fetchDiscountPresets() async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchModifierGroups() async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchInventoryItems() async => [
        {
          'id': 'beans',
          'name': 'Biji kopi',
          'category': 'Kopi',
          'baseUnit': 'GRAM',
          'onHand': '1000',
          'reorderLevel': '100',
          'averageUnitCost': '3',
          'isActive': true,
        },
      ];

  @override
  Future<Map<String, dynamic>> createInventoryItem({
    String? code,
    required String name,
    required String baseUnit,
    required double reorderLevel,
    double initialStock = 0,
    int initialPackageCount = 0,
    int? initialUnitCost,
    int? initialPackageCost,
    String? category,
    String? packageLabel,
    double? packageQuantity,
    int? openedShelfLifeDays,
    Map<String, Object?>? nutrition,
    String type = 'UNCATEGORIZED',
  }) async {
    createdItems.add(name);
    return {'id': 'created-item'};
  }

  @override
  Future<List<Map<String, dynamic>>> fetchInventoryRecipes() async => [];

  @override
  Future<Map<String, dynamic>> createInventoryRecipe({
    required String name,
    required String category,
    String? menuCode,
    int? targetMarginPercent,
    int? salePrice,
    bool createMenu = false,
    required List<Map<String, Object?>> lines,
    List<Map<String, Object?>> components = const [],
    List<Map<String, Object?>> modifierGroups = const [],
    List<Map<String, Object?>> sizeVariants = const [],
  }) async {
    createdRecipes.add(name);
    return {'id': 'created-recipe'};
  }

  @override
  Future<List<Map<String, dynamic>>> fetchInventoryMovements({
    String? inventoryItemId,
    DateTime? from,
    DateTime? to,
  }) async =>
      [];
}

String _dateLabel(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

class _OwnerWorkbookPicker extends FilePickerPlatform
    with MockPlatformInterfaceMixin {
  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async =>
      [_OwnerPickedWorkbook()];
}

base class _OwnerPickedWorkbook extends PlatformFile {
  @override
  String get name => 'outlet-backup.xlsx';
  @override
  Uri get uri => Uri.parse('memory://outlet-backup.xlsx');
  @override
  XFile get xFile => XFile.fromData(
        Uint8List.fromList([80, 75, 3, 4]),
        name: name,
      );
  @override
  int? lengthSync() => 4;
  @override
  Future<int?> length() async => 4;
  @override
  Future<Uint8List> readAsBytes() async => Uint8List.fromList([80, 75, 3, 4]);
  @override
  Stream<Uint8List> readAsByteStream() =>
      Stream.value(Uint8List.fromList([80, 75, 3, 4]));
}

class _WidgetOwnerReportApi extends PosApiClient {
  _WidgetOwnerReportApi() : super(baseUrl: 'https://pos.example.test');

  @override
  bool get isOfflineSession => false;

  @override
  Future<Map<String, dynamic>> fetchSalesReport({
    String? from,
    String? to,
    bool allHistory = false,
    bool ownerAnalysis = false,
  }) async =>
      _report(ownerAnalysis);

  Map<String, dynamic> _report(bool includeOwner) => {
        'period': {
          'from': '2026-10-01T00:00:00.000Z',
          'toExclusive': '2026-10-08T00:00:00.000Z',
          'timezone': 'Asia/Jakarta',
          'localFrom': '2026-10-01',
          'localTo': '2026-10-07',
        },
        'summary': {
          'transactions': 7,
          'payments': {
            'total': 1000000,
            'cash': {'count': 4, 'amount': 500000},
            'qris': {
              'count': 3,
              'amount': 500000,
              'label': 'QRIS dicatat manual — belum terverifikasi',
            },
          },
        },
        'dataQuality': {'timezoneWarning': null},
        'operational': {
          'daily': const [],
          'products': const [],
          'categories': const [],
          'hours': const [],
          'weekdays': const [],
        },
        if (includeOwner)
          'owner': {
            'revenue': {
              'gross': 1000000,
              'refunds': 0,
              'net': 1000000,
              'voided': 0
            },
            'averageOrderValue': 100000,
            'growth': {'percent': 10, 'note': null},
            'categories': const [],
            'products': const [],
            'hours': const [],
            'weekdays': const [],
            'payments': {
              'cash': {'count': 4, 'amount': 500000},
              'qris': {'count': 3, 'amount': 500000},
              'qrisNote': 'QRIS dicatat manual — belum terverifikasi.',
            },
            'profitabilityCoverage': {
              'ratio': 1,
              'hppLines': 0,
              'lines': 0,
            },
            'inventoryVsSales': const [],
          },
      };
}

class _WidgetOwnerReportSession extends PosSessionNotifier {
  @override
  PosSession? build() => PosSession(
        accessToken: 'owner-report-token',
        email: 'owner@example.test',
        name: 'Owner',
        role: 'OWNER',
        accountRole: 'OWNER',
        ownerModeExpiresAt: DateTime.now().add(const Duration(minutes: 15)),
        outletId: 'outlet-id',
        outletName: 'Outlet',
        expiresAt: DateTime.now().add(const Duration(days: 1)),
      );
}

class _FakeOwnerModeApi extends PosApiClient {
  _FakeOwnerModeApi({this.unlockStatusCode})
      : super(baseUrl: 'https://pos.example.test');

  @override
  Future<bool> checkConnection() async => true;

  final int? unlockStatusCode;
  bool lockPending = false;

  int unlockCalls = 0;

  @override
  Future<Map<String, dynamic>?> restoreSession() async => {
        'accessToken': 'test-token',
        'expiresAt': DateTime.now()
            .add(const Duration(days: 1))
            .toUtc()
            .toIso8601String(),
        'user': {
          'id': 'owner-id',
          'email': 'owner@example.test',
          'name': 'Test Owner',
          'role': 'OWNER',
          'accountRole': 'OWNER',
          'outletId': 'outlet-id',
          'outletName': 'Test Outlet',
        },
      };

  @override
  Future<List<Map<String, dynamic>>> fetchInventoryItems() async => [];

  @override
  Future<List<Map<String, dynamic>>> fetchInventoryRecipes() async => [];

  @override
  Future<List<Map<String, dynamic>>> fetchMonthlyStocktakes() async => [];

  @override
  Future<List<Product>> fetchMenu() async => [];

  @override
  Future<List<Map<String, dynamic>>> fetchInventoryMovements({
    String? inventoryItemId,
    DateTime? from,
    DateTime? to,
  }) async =>
      [];

  @override
  Future<Map<String, dynamic>> unlockOwnerMode(String pin) async {
    unlockCalls += 1;
    expect(pin, '123456');
    if (unlockStatusCode != null) {
      final request = RequestOptions(path: '/api/v1/auth/owner-mode/unlock');
      throw DioException(
        requestOptions: request,
        response: Response<Map<String, dynamic>>(
          requestOptions: request,
          statusCode: unlockStatusCode,
        ),
      );
    }
    return {
      'role': 'OWNER',
      'ownerModeExpiresAt': DateTime.now()
          .add(const Duration(minutes: 20))
          .toUtc()
          .toIso8601String(),
    };
  }

  @override
  Future<void> lockOwnerMode() async {
    if (lockPending) return Completer<void>().future;
  }

  @override
  Future<Uint8List> exportOutletWorkbook() async =>
      Uint8List.fromList([80, 75]);

  @override
  Future<Map<String, dynamic>> previewOutletWorkbook(Uint8List bytes) async => {
        'format': 'hallo-kafein-outlet-v1',
        'rows': 4,
        'additions': 3,
        'updates': 1,
        'unchanged': 0,
        'conflicts': const <String>[],
        'warnings': const <String>['Supplier tidak disertakan.'],
        'safeToImport': true,
      };

  @override
  Future<Map<String, dynamic>> importOutletWorkbook(Uint8List bytes) async => {
        'imported': 4,
        'additions': 3,
        'updates': 1,
        'unchanged': 0,
        'warnings': const <String>[],
      };

  @override
  Future<Map<String, dynamic>> recordOwnerActivity() async => {
        'role': 'OWNER',
        'ownerModeExpiresAt': DateTime.now()
            .add(const Duration(minutes: 20))
            .toUtc()
            .toIso8601String(),
      };
}

class MockBaristaController extends PosController {
  @override
  Future<PosState> build() async => PosState(
        orders: List<PosOrder>.generate(
          18,
          (index) => PosOrder(
            id: 'barista-${index.toString().padLeft(2, '0')}',
            createdAt: DateTime.now().subtract(Duration(days: index)),
            lines: List<OrderLineSnapshot>.generate(
              4,
              (lineIndex) => OrderLineSnapshot(
                productId: 'espresso-tonic',
                name: 'Pesanan racik ${index + 1} item ${lineIndex + 1}',
                quantity: 2,
                unitPrice: 31000,
                total: 62000,
                options: const ['Dingin', 'Susu segar', 'Less sugar'],
              ),
            ),
            total: 248000,
            paymentMethod:
                index.isEven ? PaymentMethod.cash : PaymentMethod.qris,
            fulfillmentStatus: FulfillmentStatus.processing,
            syncStatus: SyncStatus.pending,
            amountReceived: index.isEven ? 300000 : null,
            change: index.isEven ? 52000 : null,
          ),
        ),
      );
}

class _CheckoutAckApi extends PosApiClient {
  _CheckoutAckApi()
      : super(
          baseUrl: 'https://pos.example.test',
          storage: _InMemoryTokenStorage(),
        );

  int createOrderCalls = 0;

  @override
  bool get isOfflineSession => false;

  @override
  Future<PosOrder> createOrder(PosOrder order) async {
    createOrderCalls += 1;
    return order.copyWith(syncStatus: SyncStatus.synced);
  }

  @override
  Future<List<PosOrder>> fetchOrders({DateTime? from, DateTime? to}) async =>
      const <PosOrder>[];
}

class _InMemoryTokenStorage implements PosTokenStorage {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

class MockCheckoutController extends PosController {
  @override
  Future<PosState> build() async => PosState(
        cart: [
          CartLine(
            id: 'latte:hot',
            product: Product(
              id: 'latte',
              name: 'Latte',
              category: 'Kopi',
              description: 'Espresso dan susu',
              price: 28000,
              accent: 0xff315b49,
              modifierGroups: const [],
            ),
            options: const [],
            quantity: 1,
          ),
        ],
      );
}

class SizedCatalogPosController extends PosController {
  @override
  Future<PosState> build() async => PosState(
        usesServerCatalog: true,
        serverMenu: [sizedLatteForTest],
      );
}

const sizedLatteForTest = Product(
  id: 'sized-latte',
  name: 'Latte Ukuran',
  category: 'Kopi',
  description: 'Uji ukuran',
  price: 25000,
  accent: 0xff315b49,
  modifierGroups: [],
  sizeVariants: [
    MenuSizeVariant(id: 'regular', name: 'Regular', hpp: 4000, priceAdjustment: 0),
    MenuSizeVariant(id: 'medium', name: 'Medium', hpp: 5000, priceAdjustment: 3000),
    MenuSizeVariant(id: 'large', name: 'Large', hpp: 9000, priceAdjustment: 6000),
  ],
);

class MockPosController extends PosController {
  @override
  Future<PosState> build() async => const PosState();

  @override
  Future<PosOrder?> checkout({
    required PaymentMethod method,
    int? amountReceived,
    String? discountPresetId,
    int discountAmount = 0,
  }) async =>
      null;
}
