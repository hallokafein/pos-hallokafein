import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:file_picker/file_picker.dart';
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:cross_file/cross_file.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:hallo_kafein_pos/features/pos/pos_api_client.dart';
import 'package:hallo_kafein_pos/features/pos/queue_history_screen.dart';
import 'package:hallo_kafein_pos/features/pos/pos_order_repository.dart';
import 'package:hallo_kafein_pos/features/pos/pos_session.dart';
import 'package:hallo_kafein_pos/main.dart';

void main() {
  late _FilePicker mockPicker;
  late _TransferApi api;

  setUp(() {
    mockPicker = _FilePicker();
    FilePickerPlatform.instance = mockPicker;
    api = _TransferApi();
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 900);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        posApiClientProvider.overrideWithValue(api),
        posSessionProvider.overrideWith(PosSessionNotifier.new),
        posOrderRepositoryProvider.overrideWith((ref) {
          final repository = MemoryPosOrderRepository();
          ref.onDispose(repository.close);
          return repository;
        }),
      ],
      child: const MaterialApp(
        home: Scaffold(body: BusinessIntelligenceScreen(isOwner: true)),
      ),
    ));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(BusinessIntelligenceScreen)),
      listen: false,
    );
    container.read(posSessionProvider.notifier).setSession({
      'accessToken': 'owner-token',
      'expiresAt':
          DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
      'ownerModeExpiresAt':
          DateTime.now().add(const Duration(minutes: 20)).toIso8601String(),
      'user': {
        'id': 'owner-id',
        'email': 'owner@example.test',
        'name': 'Owner',
        'role': 'OWNER',
        'accountRole': 'OWNER',
        'outletId': 'destination-id',
        'outletName': 'Destination Cafe',
      },
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('Data outlet'));
    await tester.pumpAndSettle();
  }

  testWidgets('Owner previews, confirms, and imports to the active outlet',
      (tester) async {
    await pumpScreen(tester);
    expect(find.text('Outlet tujuan dari sesi aktif: Destination Cafe'),
        findsOneWidget);
    await tester.tap(find.text('Pilih file Excel'));
    await tester.pumpAndSettle();
    expect(api.previewCalls, 1);
    expect(find.textContaining('Supplier master excluded.'), findsOneWidget);
    expect(find.textContaining('Tinjau & impor ke Destination Cafe'),
        findsOneWidget);
    final confirmButton =
        find.textContaining('Tinjau & impor ke Destination Cafe');
    await tester.ensureVisible(confirmButton);
    await tester.pumpAndSettle();
    await tester.tap(confirmButton);
    await tester.pumpAndSettle();
    expect(find.text('Terapkan ke outlet ini?'), findsOneWidget);
    await tester.tap(find.text('Konfirmasi impor'));
    await tester.pumpAndSettle();
    expect(api.importCalls, 1);
    expect(find.textContaining('Impor selesai: 2 ditambahkan'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Owner chooses the complete report period and downloads from Sales',
      (tester) async {
    api.usageReportCompleter = Completer<Uint8List>();
    await pumpScreen(tester);
    await tester.tap(find.text('Data outlet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Penjualan'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bi-period-selector')), findsOneWidget);
    expect(find.byKey(const ValueKey('bi-period-all')), findsOneWidget);
    final reportButton = find.byKey(const ValueKey('bi-export-menu'));
    await tester.ensureVisible(reportButton);
    await tester.pumpAndSettle();
    expect(tester.getRect(reportButton).bottom,
        lessThanOrEqualTo(tester.view.physicalSize.height));
    await tester.tap(reportButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unduh laporan lengkap'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('report-all-history')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('report-all-history')));
    await tester.pump();
    expect(api.usageReportCalls, 1);
    api.usageReportCompleter!.complete(Uint8List.fromList([80, 75]));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bi-export-menu')), findsOneWidget);
    expect(find.textContaining('Batal'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'disables import on conflicts and presents actionable conflict text',
      (tester) async {
    api.conflicts = ['Inventory beans snapshot changed.'];
    await pumpScreen(tester);
    await tester.tap(find.text('Pilih file Excel'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Inventory beans snapshot changed.'),
        findsOneWidget);
    expect(find.textContaining('Selesaikan konflik untuk melanjutkan'),
        findsOneWidget);
    expect(api.importCalls, 0);
    expect(tester.takeException(), isNull);
  });
}

class _TransferApi extends PosApiClient {
  _TransferApi() : super(baseUrl: 'https://pos.example.test');
  int previewCalls = 0;
  int importCalls = 0;
  int usageReportCalls = 0;
  String? reportFrom;
  String? reportTo;
  Completer<Uint8List>? usageReportCompleter;
  List<String> conflicts = [];

  @override
  Future<Uint8List> exportOutletWorkbook() async =>
      Uint8List.fromList([80, 75]);

  @override
  Future<Uint8List> exportStockUsageReport({String? from, String? to}) async {
    usageReportCalls++;
    reportFrom = from;
    reportTo = to;
    final completer = usageReportCompleter;
    if (completer != null) return completer.future;
    return Uint8List.fromList([80, 75]);
  }

  @override
  Future<Map<String, dynamic>> previewOutletWorkbook(Uint8List bytes) async {
    previewCalls++;
    return {
      'format': 'hallo-kafein-outlet-v1',
      'rows': 4,
      'additions': 2,
      'updates': 1,
      'unchanged': 1,
      'conflicts': conflicts,
      'warnings': ['Supplier master excluded.'],
      'safeToImport': conflicts.isEmpty,
    };
  }

  @override
  Future<Map<String, dynamic>> importOutletWorkbook(Uint8List bytes) async {
    importCalls++;
    return {'additions': 2, 'updates': 1, 'unchanged': 1};
  }
}

class _FilePicker extends FilePickerPlatform with MockPlatformInterfaceMixin {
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
      [_PickedWorkbook()];
}

base class _PickedWorkbook extends PlatformFile {
  @override
  String get name => 'outlet-backup.xlsx';
  @override
  Uri get uri => Uri.parse('memory://outlet-backup.xlsx');
  @override
  XFile get xFile =>
      XFile.fromData(Uint8List.fromList([80, 75, 3, 4]), name: name);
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
