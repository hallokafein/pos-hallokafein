import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:dio/dio.dart';

import '../../shared/app_theme.dart';
import '../../shared/motion.dart';
import '../../shared/skeleton.dart';
import 'forecast_chart.dart';
import 'inventory_format.dart';
import 'inventory_report_tabs.dart';
import 'pos_api_client.dart';
import 'pos_controller.dart';
import 'pos_session.dart';
import 'pos_models.dart';

class QueueScreen extends ConsumerWidget {
  const QueueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = ref.watch(posControllerProvider).value ?? const PosState();
    final orders = pos.orders
        .where((order) =>
            order.fulfillmentStatus == FulfillmentStatus.processing &&
            order.financialDisposition != 'VOID')
        .toList();
    return _pageFrame(
      eyebrow: 'BAR · SAAT INI',
      title: 'Antrean racik',
      child: orders.isEmpty
          ? (pos.syncingOrders
              ? const SkeletonList(
                  rows: 3,
                  label: 'Memuat transaksi dari server',
                )
              : const SizedBox.expand())
          : ListView.separated(
              key: const PageStorageKey<String>('queue-orders'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(top: 18, bottom: 20),
              itemCount: orders.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, index) => MotionEntrance(
                key: ValueKey(orders[index].id),
                delay: Duration(milliseconds: (index * 35).clamp(0, 210)),
                child: _OrderCard(
                  order: orders[index],
                  actionLabel: 'Tandai selesai',
                  onAction: () => ref
                      .read(posControllerProvider.notifier)
                      .markCompleted(orders[index]),
                ),
              ),
            ),
    );
  }
}

enum _BiPeriod { all, today, last7Days, last30Days, custom }

TextStyle _ledgerLabelStyle({double fontSize = 10}) => TextStyle(
      fontSize: fontSize,
      color: AppPalette.inkSoft,
      letterSpacing: .15,
    );

TextStyle _ledgerSectionStyle({double fontSize = 14}) => TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w800,
      color: AppPalette.ink,
      letterSpacing: -.2,
    );

TextStyle _ledgerFigureStyle({double fontSize = 31}) => TextStyle(
      fontFamily: 'Roboto',
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
      color: AppPalette.roastDeep,
      letterSpacing: -1.1,
      height: 1.08,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

class _OutletDataTransferTab extends ConsumerStatefulWidget {
  const _OutletDataTransferTab();

  @override
  ConsumerState<_OutletDataTransferTab> createState() =>
      _OutletDataTransferTabState();
}

class _OutletDataTransferTabState
    extends ConsumerState<_OutletDataTransferTab> {
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _preview;
  Uint8List? _workbookBytes;
  String? _fileName;

  Future<void> _export() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bytes = await ref.read(posApiClientProvider).exportOutletWorkbook();
      final saved = await FilePicker.saveFile(
        fileName: 'hallo-kafein-backup-outlet.xlsx',
        bytes: bytes,
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        dialogTitle: 'Simpan data outlet',
        type: FileType.custom,
        allowedExtensions: const ['xlsx'],
      );
      if (saved != null && mounted) {
        _showMessage('Backup outlet berhasil diunduh.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseWorkbook() async {
    if (_busy) return;
    try {
      final files = await FilePicker.pickFiles(
        dialogTitle: 'Pilih workbook outlet',
        type: FileType.custom,
        allowedExtensions: const ['xlsx'],
      );
      if (files.isEmpty) return;
      final file = files.single;
      final size = await file.length();
      if (size != null && size > 20 * 1024 * 1024) {
        throw const FormatException('Ukuran workbook maksimal 20 MB.');
      }
      final bytes = await file.readAsBytes();
      if (bytes.length > 20 * 1024 * 1024) {
        throw const FormatException('Ukuran workbook maksimal 20 MB.');
      }
      setState(() {
        _workbookBytes = bytes;
        _fileName = file.name;
        _preview = null;
        _error = null;
      });
      await _previewImport();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    }
  }

  Future<void> _previewImport() async {
    final bytes = _workbookBytes;
    if (bytes == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final preview =
          await ref.read(posApiClientProvider).previewOutletWorkbook(bytes);
      if (mounted) setState(() => _preview = preview);
    } catch (error) {
      if (mounted) {
        setState(() {
          _preview = null;
          _error = _message(error);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmImport() async {
    final bytes = _workbookBytes;
    final preview = _preview;
    if (bytes == null ||
        preview == null ||
        preview['safeToImport'] != true ||
        _busy) {
      return;
    }
    final session = ref.read(posSessionProvider);
    if (session == null) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Terapkan ke outlet ini?'),
        content: Text(
            'Workbook “${_fileName ?? 'outlet.xlsx'}” akan digabung ke ${session.outletName}. Data yang cocok dapat diperbarui; data dan transaksi yang tidak ada di workbook tidak dihapus. Stok saat ini tetap mengikuti snapshot yang telah divalidasi.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Konfirmasi impor')),
        ],
      ),
    );
    if (accepted != true || !mounted) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result =
          await ref.read(posApiClientProvider).importOutletWorkbook(bytes);
      if (!mounted) return;
      setState(() {
        _preview = null;
        _workbookBytes = null;
        _fileName = null;
      });
      _showMessage(
          'Impor selesai: ${result['additions'] ?? 0} ditambahkan, ${result['updates'] ?? 0} diperbarui, ${result['unchanged'] ?? 0} sudah sama.');
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _message(Object error) {
    if (error is DioException) {
      final body = error.response?.data;
      if (body is Map && body['message'] is String) {
        return body['message'] as String;
      }
      if (body is Map && body['message'] is List) {
        return (body['message'] as List).join(' · ');
      }
    }
    if (error is FormatException) return error.message;
    if (error is StateError) return error.message;
    return 'Transfer gagal. Periksa koneksi, hak akses Owner, dan format workbook.';
  }

  void _showMessage(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Widget _countCard(String title, Object? value, IconData icon) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: AppPalette.surfaceSoft, borderRadius: BorderRadius.zero),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 17, color: AppPalette.roast),
            const SizedBox(height: 9),
            Text('${value ?? 0}',
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            Text(title,
                style:
                    const TextStyle(fontSize: 10, color: AppPalette.inkFaint)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(posSessionProvider);
    final ownerUnlocked = session?.role == 'OWNER';
    if (!ownerUnlocked) {
      return const Padding(
        padding: EdgeInsets.all(22),
        child: _EmptyPanel(
          icon: Icons.lock_outline,
          title: 'Buka mode Owner',
          detail:
              'Transfer data memerlukan koneksi server dan Owner mode yang aktif.',
        ),
      );
    }
    final preview = _preview;
    final conflicts = (preview?['conflicts'] as List<dynamic>? ?? const [])
        .map((item) => item.toString())
        .toList();
    final warnings = (preview?['warnings'] as List<dynamic>? ?? const [])
        .map((item) => item.toString())
        .toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Backup dan pindah data outlet',
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 5),
          Text('Outlet tujuan dari sesi aktif: ${session!.outletName}',
              style: const TextStyle(color: AppPalette.inkSoft, fontSize: 12)),
          const SizedBox(height: 15),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: AppPalette.crema, borderRadius: BorderRadius.zero),
            child: const Text(
                'Backup ini untuk menyimpan atau memindahkan data outlet, bukan laporan manajemen. Memuat menu, stok, resep, transaksi, dan riwayat stok; akun, PIN, sesi, dan supplier tidak disertakan.',
                style: TextStyle(
                    fontSize: 11, height: 1.45, color: AppPalette.inkSoft)),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
                child: OutlinedButton.icon(
                    onPressed: _busy ? null : _export,
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('Unduh backup'))),
            const SizedBox(width: 9),
            Expanded(
                child: FilledButton.icon(
                    onPressed: _busy ? null : _chooseWorkbook,
                    icon: const Icon(Icons.upload_file_outlined),
                    label: const Text('Pilih workbook'))),
          ]),
          if (_busy)
            const Padding(
                padding: EdgeInsets.all(18),
                child: Center(child: CircularProgressIndicator())),
          if (_fileName != null)
            Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text('File dipilih: $_fileName',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700))),
          if (preview != null) ...[
            const SizedBox(height: 15),
            Row(children: [
              _countCard('Baris', preview['rows'], Icons.table_rows_outlined),
              const SizedBox(width: 7),
              _countCard(
                  'Tambah', preview['additions'], Icons.add_circle_outline),
              const SizedBox(width: 7),
              _countCard('Perbarui', preview['updates'], Icons.sync),
              const SizedBox(width: 7),
              _countCard(
                  'Sama', preview['unchanged'], Icons.check_circle_outline),
            ]),
            if (warnings.isNotEmpty) ...[
              const SizedBox(height: 13),
              const Text('Catatan impor',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
              for (final warning in warnings)
                Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text('• $warning',
                        style: const TextStyle(
                            fontSize: 11, color: AppPalette.inkSoft))),
            ],
            if (conflicts.isNotEmpty) ...[
              const SizedBox(height: 13),
              const Text('Konflik — belum ada data yang diubah',
                  style: TextStyle(
                      color: AppPalette.danger,
                      fontWeight: FontWeight.w800,
                      fontSize: 12)),
              for (final conflict in conflicts.take(12))
                Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('• $conflict',
                        style: const TextStyle(
                            fontSize: 11, color: AppPalette.danger))),
              if (conflicts.length > 12)
                Text('dan ${conflicts.length - 12} konflik lainnya',
                    style: const TextStyle(
                        fontSize: 11, color: AppPalette.danger)),
            ],
            const SizedBox(height: 14),
            SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _busy || preview['safeToImport'] != true
                      ? null
                      : _confirmImport,
                  icon: const Icon(Icons.merge_type),
                  label: Text(conflicts.isEmpty
                      ? 'Tinjau & impor ke ${session.outletName}'
                      : 'Selesaikan konflik untuk melanjutkan'),
                )),
          ],
          if (_error != null)
            Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!,
                    style: const TextStyle(
                        color: AppPalette.danger, fontSize: 12))),
        ]),
      ),
    );
  }
}

class BusinessIntelligenceScreen extends ConsumerStatefulWidget {
  const BusinessIntelligenceScreen({super.key, required this.isOwner});

  final bool isOwner;

  @override
  ConsumerState<BusinessIntelligenceScreen> createState() =>
      _BusinessIntelligenceScreenState();
}

class _BusinessIntelligenceScreenState
    extends ConsumerState<BusinessIntelligenceScreen> {
  int _selectedTab = 0;
  _BiPeriod _period = _BiPeriod.all;
  DateTimeRange? _customRange;
  bool _exportingUsageReport = false;
  int _salesReportRetry = 0;
  String? _salesReportCacheKey;
  Future<Map<String, dynamic>>? _salesReportFuture;
  String? _analyticsCacheKey;
  Future<Map<String, dynamic>>? _analyticsFuture;

  Future<void> _exportUsageReport() async {
    if (_exportingUsageReport) return;
    DateTimeRange? range;
    final period = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Periode laporan'),
        content: const Text(
          'Waktu transaksi, pemakaian bahan, dan refund/void memakai UTC. Stok dan resep selalu snapshot terkini.',
        ),
        actions: [
          TextButton(
            key: const ValueKey('report-all-history'),
            onPressed: () => Navigator.pop(dialogContext, 'all'),
            child: const Text('Semua histori'),
          ),
          FilledButton(
            key: const ValueKey('report-custom-range'),
            onPressed: () => Navigator.pop(dialogContext, 'range'),
            child: const Text('Pilih rentang tanggal'),
          ),
        ],
      ),
    );
    if (period == null || !mounted) return;
    if (period == 'range') {
      range = await showDateRangePicker(
        context: context,
        firstDate: DateTime.utc(2000),
        lastDate: DateTime.utc(2100),
        helpText: 'Pilih rentang tanggal UTC',
        saveText: 'Gunakan rentang',
      );
      if (range == null || !mounted) return;
    }
    setState(() => _exportingUsageReport = true);
    try {
      final from = range == null ? null : _utcDateLabel(range.start);
      final to = range == null ? null : _utcDateLabel(range.end);
      final bytes = await ref.read(posApiClientProvider).exportStockUsageReport(
            from: from,
            to: to,
          );
      final saved = await FilePicker.saveFile(
        fileName: 'hallo-kafein-laporan-lengkap.xlsx',
        bytes: bytes,
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        dialogTitle: 'Simpan laporan lengkap',
        type: FileType.custom,
        allowedExtensions: const ['xlsx'],
      );
      if (saved != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Laporan lengkap berhasil diunduh.')),
        );
      }
    } catch (error) {
      if (mounted) {
        final message = error is DioException && error.response?.data is Map
            ? ((error.response!.data as Map)['message']?.toString() ??
                'Gagal mengunduh laporan lengkap.')
            : error is StateError || error is FormatException
                ? error.toString().replaceFirst('Bad state: ', '')
                : 'Gagal mengunduh laporan lengkap. Periksa koneksi dan akses Owner.';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _exportingUsageReport = false);
    }
  }

  String _utcDateLabel(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final tabs = widget.isOwner
        ? const ['Bahan Baku', 'Penjualan', 'Forecast', 'Data outlet']
        : const ['Bahan Baku', 'Penjualan'];
    final selectedIndex = _selectedTab.clamp(0, tabs.length - 1);
    final showPeriodFilter = tabs[selectedIndex] == 'Penjualan';
    final session = ref.watch(posSessionProvider);
    final pos = ref.watch(posControllerProvider).value ?? const PosState();
    final orders = _filterOrders(pos.orders);
    final ownerModeActive = widget.isOwner &&
        session?.role == 'OWNER' &&
        session!.ownerModeExpiresAt != null &&
        session.ownerModeExpiresAt!.isAfter(DateTime.now());
    final reportBounds = _selectedDateBounds();
    final shouldLoadSalesReport = tabs[selectedIndex] == 'Penjualan';
    final ownerAnalysisRequest = ownerModeActive && shouldLoadSalesReport;
    final allHistory = _period == _BiPeriod.all;
    final reportKey = shouldLoadSalesReport
        ? '${reportBounds?.$1 ?? (allHistory ? 'all-history' : 'default')}:${reportBounds?.$2 ?? 'default'}:$ownerAnalysisRequest:$_salesReportRetry'
        : null;
    if (reportKey != null && reportKey != _salesReportCacheKey) {
      _salesReportCacheKey = reportKey;
      _salesReportFuture = ref.read(posApiClientProvider).fetchSalesReport(
            from: reportBounds?.$1,
            to: reportBounds?.$2,
            allHistory: allHistory,
            ownerAnalysis: ownerAnalysisRequest,
          );
    }
    final reportRequest =
        _salesReportFuture ?? Future<Map<String, dynamic>>.value(const {});
    final analyticsBounds = reportBounds;
    if (shouldLoadSalesReport && analyticsBounds != null && ownerModeActive) {
      final analyticsKey =
          '${analyticsBounds.$1}:${analyticsBounds.$2}:$_salesReportRetry';
      if (analyticsKey != _analyticsCacheKey) {
        _analyticsCacheKey = analyticsKey;
        _analyticsFuture = ref.read(posApiClientProvider).fetchAnalyticsReport(
              from: analyticsBounds.$1,
              to: analyticsBounds.$2,
            );
      }
    }
    final analyticsRequest = _analyticsFuture;
    final selectedContent = switch (tabs[selectedIndex]) {
      'Bahan Baku' => const InventoryStockReportTab(),
      'Forecast' => _ForecastReportTab(available: ownerModeActive),
      'Data outlet' => const _OutletDataTransferTab(),
      _ => _SalesReportTab(
          orders: orders,
          onOpenOrder: _showOrderDetails,
          onExportUsageReport: _exportUsageReport,
          exportingUsageReport: _exportingUsageReport,
          reportAvailable: ownerModeActive,
          reportRequest: reportRequest,
          analyticsRequest: analyticsRequest,
          onRetryReport: () => setState(() => _salesReportRetry++),
          ownerModeActive: ownerModeActive,
        ),
    };

    return CustomScrollView(
      key: const PageStorageKey<String>('business-intelligence'),
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Laporan',
                    style: TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.6)),
                const SizedBox(height: 4),
                Text(
                  widget.isOwner
                      ? 'Stok, pergerakan, penjualan, dan data outlet.'
                      : 'Stok, pergerakan, penjualan, dan transaksi.',
                  style:
                      const TextStyle(fontSize: 12, color: AppPalette.inkFaint),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: _BusinessIntelligenceTabs(
            labels: tabs,
            selectedIndex: selectedIndex,
            onSelected: (index) => setState(() => _selectedTab = index),
          ),
        ),
        if (showPeriodFilter)
          SliverToBoxAdapter(
            child: _PeriodSelector(
              selected: _period,
              customRange: _customRange,
              onSelected: _selectPeriod,
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: selectedContent,
          ),
        ),
      ],
    );
  }

  (String, String)? _selectedDateBounds() {
    final today = DateTime.now();
    final todayOnly = DateTime(today.year, today.month, today.day);
    final DateTimeRange? range = switch (_period) {
      _BiPeriod.all => null,
      _BiPeriod.today => DateTimeRange(start: todayOnly, end: todayOnly),
      _BiPeriod.last7Days => DateTimeRange(
          start: todayOnly.subtract(const Duration(days: 6)), end: todayOnly),
      _BiPeriod.last30Days => DateTimeRange(
          start: todayOnly.subtract(const Duration(days: 29)), end: todayOnly),
      _BiPeriod.custom => _customRange,
    };
    if (range == null) return null;
    return (_dateQueryLabel(range.start), _dateQueryLabel(range.end));
  }

  String _dateQueryLabel(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

  List<PosOrder> _filterOrders(List<PosOrder> orders) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final DateTimeRange? range = switch (_period) {
      _BiPeriod.all => null,
      _BiPeriod.today =>
        DateTimeRange(start: today, end: today.add(const Duration(days: 1))),
      _BiPeriod.last7Days => DateTimeRange(
          start: today.subtract(const Duration(days: 6)),
          end: today.add(const Duration(days: 1))),
      _BiPeriod.last30Days => DateTimeRange(
          start: today.subtract(const Duration(days: 29)),
          end: today.add(const Duration(days: 1))),
      _BiPeriod.custom => _customRange == null
          ? null
          : DateTimeRange(
              start: DateTime(_customRange!.start.year,
                  _customRange!.start.month, _customRange!.start.day),
              end: DateTime(_customRange!.end.year, _customRange!.end.month,
                      _customRange!.end.day)
                  .add(const Duration(days: 1))),
    };
    if (range == null) return [...orders];
    return orders.where((order) {
      final createdAt = order.createdAt.toLocal();
      return !createdAt.isBefore(range.start) && createdAt.isBefore(range.end);
    }).toList(growable: false);
  }

  Future<void> _selectPeriod(_BiPeriod period) async {
    if (period != _BiPeriod.custom) {
      setState(() => _period = period);
      return;
    }
    final today = DateTime.now();
    final initial = _customRange ??
        DateTimeRange(
          start: DateTime(today.year, today.month, today.day)
              .subtract(const Duration(days: 6)),
          end: DateTime(today.year, today.month, today.day),
        );
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(today.year, today.month, today.day),
      initialDateRange: initial,
      helpText: 'Pilih periode laporan',
      saveText: 'Terapkan',
    );
    if (range != null && mounted) {
      setState(() {
        _period = _BiPeriod.custom;
        _customRange = range;
      });
    }
  }

  Future<void> _showOrderDetails(PosOrder order) => showDialog<void>(
        context: context,
        builder: (context) => _OrderDetailsDialog(order: order),
      );
}

class _PeriodSelector extends StatelessWidget {
  const _PeriodSelector({
    required this.selected,
    required this.customRange,
    required this.onSelected,
  });

  final _BiPeriod selected;
  final DateTimeRange? customRange;
  final ValueChanged<_BiPeriod> onSelected;

  String _date(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';

  @override
  Widget build(BuildContext context) {
    final customLabel = customRange == null
        ? 'Pilih tanggal'
        : '${_date(customRange!.start)} - ${_date(customRange!.end)}';
    final options = <(_BiPeriod, String)>[
      (_BiPeriod.all, 'Semua'),
      (_BiPeriod.today, 'Hari ini'),
      (_BiPeriod.last7Days, '7 hari'),
      (_BiPeriod.last30Days, '30 hari'),
      (_BiPeriod.custom, customLabel),
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      decoration: const BoxDecoration(
        color: AppPalette.canvas,
        border: Border(bottom: BorderSide(color: AppPalette.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 3),
            child: Text('Periode laporan', style: _ledgerLabelStyle()),
          ),
          SingleChildScrollView(
            key: const ValueKey('bi-period-selector'),
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final option in options)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      key: ValueKey('bi-period-${option.$1.name}'),
                      label: Text(option.$2),
                      selected: selected == option.$1,
                      onSelected: (_) => onSelected(option.$1),
                      visualDensity: VisualDensity.compact,
                      labelStyle: TextStyle(
                        fontSize: 10,
                        fontWeight: selected == option.$1
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: selected == option.$1
                            ? AppPalette.roastDeep
                            : AppPalette.inkSoft,
                      ),
                      selectedColor: AppPalette.crema,
                      side: BorderSide(
                        color: selected == option.$1
                            ? AppPalette.roast.withValues(alpha: .55)
                            : AppPalette.line,
                      ),
                      showCheckmark: false,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BusinessIntelligenceTabs extends StatelessWidget {
  const _BusinessIntelligenceTabs({
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppPalette.line)),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              for (var index = 0; index < labels.length; index++)
                Semantics(
                  button: true,
                  selected: index == selectedIndex,
                  child: InkWell(
                    onTap: () => onSelected(index),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 13, 14, 11),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: index == selectedIndex
                                ? AppPalette.roast
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                      child: Text(
                        labels[index],
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: index == selectedIndex
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: index == selectedIndex
                              ? AppPalette.roast
                              : AppPalette.inkSoft,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
}

Widget _pageHeading({
  required String eyebrow,
  required String title,
  String? subtitle,
}) =>
    Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(eyebrow,
              style: const TextStyle(
                  fontSize: 9,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w800,
                  color: AppPalette.inkFaint)),
          const SizedBox(height: 7),
          Text(title,
              style: const TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.6)),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(subtitle,
                style:
                    const TextStyle(fontSize: 12, color: AppPalette.inkFaint)),
          ],
        ],
      ),
    );

Widget _pageFrame({
  required String eyebrow,
  required String title,
  String? subtitle,
  required Widget child,
}) =>
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _pageHeading(
          eyebrow: eyebrow,
          title: title,
          subtitle: subtitle,
        ),
        Expanded(
          child: Scrollbar(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: child,
            ),
          ),
        ),
      ],
    );

class _SalesTrend extends StatefulWidget {
  const _SalesTrend({
    required this.data,
    required this.owner,
    required this.periodLabel,
  });

  final Map<String, dynamic> data;
  final bool owner;
  final String periodLabel;

  @override
  State<_SalesTrend> createState() => _SalesTrendState();
}

class _SalesTrendState extends State<_SalesTrend> {
  int _selectedIndex = 0;

  void _select(int index, int length) {
    final next = index.clamp(0, length - 1);
    if (next == _selectedIndex) return;
    HapticFeedback.selectionClick();
    setState(() => _selectedIndex = next);
  }

  @override
  Widget build(BuildContext context) {
    final rows = (widget.data['trend'] as List? ?? const []).cast<Map>();
    final interval = widget.data['trendInterval']?.toString() ?? 'day';
    final values = rows
        .map((row) =>
            ((widget.owner ? row['net'] : row['units']) as num?)?.toInt() ?? 0)
        .toList(growable: false);
    final maximum = values.fold<int>(0, (a, b) => a > b ? a : b);
    final safeIndex =
        rows.isEmpty ? 0 : _selectedIndex.clamp(0, rows.length - 1);
    final selected = rows.isEmpty ? null : rows[safeIndex];
    final products = (widget.data['products'] as List? ?? const []).cast<Map>();
    final totalUnits = products.fold<num>(
        0, (sum, item) => sum + ((item['units'] as num?) ?? 0));
    final intervalLabel = switch (interval) {
      'month' => 'bulanan',
      'week' => 'mingguan',
      _ => 'harian',
    };
    final trendLabels = rows
        .map((row) {
          final date = row['date']?.toString() ?? '';
          final short = _shortTrendLabel(date);
          return short.isNotEmpty ? short : row['label']?.toString() ?? '';
        })
        .toList(growable: false);
    String labelAt(int index) => index >= 0 && index < trendLabels.length
        ? trendLabels[index]
        : '';
    final maxLabel = widget.owner ? formatRupiah(maximum) : '$maximum unit';
    final valueLabel = selected == null
        ? ''
        : widget.owner
            ? formatRupiah((selected['net'] as num? ?? 0).round())
            : '${(selected['units'] as num? ?? 0).toInt()} unit';
    return Container(
      key: const ValueKey('sales-ledger-trend-section'),
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        border: Border.all(color: AppPalette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Tren penjualan $intervalLabel · ${widget.periodLabel}',
              style: _ledgerSectionStyle()),
          const SizedBox(height: 3),
          Text(
              widget.owner
                  ? 'Penjualan bersih per periode · ketuk grafik untuk rincian.'
                  : 'Unit terjual per periode · ketuk grafik untuk rincian.',
              style: _ledgerLabelStyle(fontSize: 10)),
          const SizedBox(height: 10),
          Container(
            key: const ValueKey('sales-trend-chart'),
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
            decoration: const BoxDecoration(
              color: AppPalette.surface,
              border: Border(top: BorderSide(color: AppPalette.line)),
            ),
            child: Column(children: [
              if (rows.isNotEmpty)
                Row(
                  key: const ValueKey('sales-trend-scale'),
                  children: [
                    Text('0', style: _ledgerLabelStyle(fontSize: 9)),
                    const Spacer(),
                    Text('Tertinggi $maxLabel',
                        style: _ledgerLabelStyle(fontSize: 9)),
                  ],
                ),
              const SizedBox(height: 2),
              SizedBox(
                height: 152,
                width: double.infinity,
                child: LayoutBuilder(builder: (context, constraints) {
                  if (rows.isEmpty) {
                    return const Center(
                        child: Text('Belum ada tren untuk periode ini.'));
                  }
                  return Semantics(
                    key: const ValueKey('sales-trend-interaction'),
                    label: 'Grafik tren penjualan $intervalLabel',
                    hint: 'Geser grafik untuk memilih periode',
                    onIncrease: () => _select(_selectedIndex + 1, rows.length),
                    onDecrease: () => _select(_selectedIndex - 1, rows.length),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (details) => _select(
                          ((details.localPosition.dx / constraints.maxWidth) *
                                  rows.length)
                              .floor(),
                          rows.length),
                      onHorizontalDragUpdate: (details) => _select(
                          ((details.localPosition.dx / constraints.maxWidth) *
                                  rows.length)
                              .floor(),
                          rows.length),
                      child: CustomPaint(
                        size: Size(constraints.maxWidth, constraints.maxHeight),
                        painter: _SalesTrendPainter(
                            values: values,
                            selectedIndex: safeIndex,
                            maximum: maximum,
                            selectedValueLabel: valueLabel,
                            color: AppPalette.roast,
                            gridColor: AppPalette.line),
                      ),
                    ),
                  );
                }),
              ),
              if (rows.isNotEmpty) ...[
                const SizedBox(height: 4),
                Row(
                  key: const ValueKey('sales-trend-axis'),
                  children: [
                    Text(labelAt(0), style: _ledgerLabelStyle(fontSize: 9)),
                    if (rows.length > 2) ...[
                      const Spacer(),
                      Text(labelAt(rows.length ~/ 2),
                          style: _ledgerLabelStyle(fontSize: 9)),
                    ],
                    const Spacer(),
                    Text(labelAt(rows.length - 1),
                        style: _ledgerLabelStyle(fontSize: 9)),
                  ],
                ),
                const SizedBox(height: 4),
              ],
              if (rows.isNotEmpty)
                Text(
                    '${selected?['label'] ?? selected?['date']} · ${selected?['transactions']} transaksi · ${selected?['units']} unit${widget.owner ? ' · ${formatRupiah((selected?['net'] as num? ?? 0).round())}' : ''}',
                    key: const ValueKey('sales-trend-selected-day'),
                    textAlign: TextAlign.center,
                    style: _ledgerLabelStyle(fontSize: 11).copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppPalette.ink,
                    )),
            ]),
          ),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
                child: Text('Menu terjual',
                    style: _ledgerSectionStyle(fontSize: 13))),
            Text('${totalUnits.toInt()} unit',
                style:
                    const TextStyle(fontSize: 10, color: AppPalette.inkSoft)),
          ]),
          const SizedBox(height: 8),
          if (products.isEmpty) ...[
            const _LedgerEmptyMenuPanel(),
          ] else
            for (var index = 0; index < products.length.clamp(0, 6); index++)
              _SoldMenuCard(
                  index: index,
                  item: products[index],
                  totalUnits: totalUnits.toDouble()),
        ],
      ),
    );
  }
}

class _LedgerEmptyMenuPanel extends StatelessWidget {
  const _LedgerEmptyMenuPanel();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Row(
          children: [
            Icon(
              Icons.local_cafe_outlined,
              color: AppPalette.success.withValues(alpha: .8),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Belum ada menu terjual. Menu akan muncul setelah transaksi tercatat pada periode ini.',
                style: _ledgerLabelStyle(fontSize: 11),
              ),
            ),
          ],
        ),
      );
}

class _SoldMenuCard extends StatelessWidget {
  const _SoldMenuCard(
      {required this.index, required this.item, required this.totalUnits});
  final int index;
  final Map item;
  final double totalUnits;

  @override
  Widget build(BuildContext context) {
    final units = (item['units'] as num?)?.toDouble() ?? 0;
    final share = totalUnits == 0 ? 0.0 : (units / totalUnits).clamp(0.0, 1.0);
    return Container(
      key: ValueKey('sales-menu-card-$index'),
      margin: const EdgeInsets.only(bottom: 0),
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppPalette.line)),
      ),
      child: Row(children: [
        Container(
            width: 28,
            height: 34,
            alignment: Alignment.centerLeft,
            color: Colors.transparent,
            child: Text('${index + 1}'.padLeft(2, '0'),
                style: const TextStyle(
                    fontFamily: 'Roboto',
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.roast))),
        const SizedBox(width: 10),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(item['name']?.toString() ?? 'Menu',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppPalette.ink,
                fontSize: 13,
              )),
          const SizedBox(height: 6),
          ClipRRect(
              borderRadius: BorderRadius.zero,
              child: LinearProgressIndicator(
                  value: share,
                  minHeight: 3,
                  backgroundColor: AppPalette.line,
                  color: AppPalette.roast)),
        ])),
        const SizedBox(width: 12),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('${units.toInt()} unit',
              style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppPalette.roastDeep,
                  fontFeatures: [FontFeature.tabularFigures()])),
          Text('${(share * 100).toStringAsFixed(0)}%',
              style: _ledgerLabelStyle(fontSize: 9)),
        ]),
      ]),
    );
  }
}

class _SalesTrendPainter extends CustomPainter {
  const _SalesTrendPainter({
    required this.values,
    required this.selectedIndex,
    required this.maximum,
    required this.selectedValueLabel,
    required this.color,
    required this.gridColor,
  });

  final List<int> values;
  final int selectedIndex;
  final int maximum;
  final String selectedValueLabel;
  final Color color;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.isEmpty) return;
    const left = 5.0;
    const right = 5.0;
    const top = 8.0;
    const bottom = 12.0;
    final chart =
        Rect.fromLTRB(left, top, size.width - right, size.height - bottom);
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var row = 0; row < 3; row++) {
      final y = chart.top + chart.height * row / 2;
      canvas.drawLine(Offset(chart.left, y), Offset(chart.right, y), gridPaint);
    }
    final points = <Offset>[];
    for (var index = 0; index < values.length; index++) {
      final x = values.length == 1
          ? chart.center.dx
          : chart.left + chart.width * index / (values.length - 1);
      final fraction = maximum == 0 ? .025 : values[index] / maximum;
      final y = chart.bottom - (chart.height * fraction).clamp(0, chart.height);
      points.add(Offset(x, y));
    }
    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (var index = 1; index < points.length; index++) {
      final previous = points[index - 1];
      final current = points[index];
      final middle = (previous.dx + current.dx) / 2;
      line.cubicTo(
          middle, previous.dy, middle, current.dy, current.dx, current.dy);
    }
    final area = Path.from(line)
      ..lineTo(chart.right, chart.bottom)
      ..lineTo(chart.left, chart.bottom)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: .22), color.withValues(alpha: .01)],
        ).createShader(chart),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    final selected = points[selectedIndex.clamp(0, points.length - 1)];
    canvas.drawLine(
      Offset(selected.dx, chart.top),
      Offset(selected.dx, chart.bottom),
      Paint()
        ..color = color.withValues(alpha: .4)
        ..strokeWidth = 1,
    );
    canvas.drawCircle(selected, 5, Paint()..color = color);
    canvas.drawCircle(selected, 2, Paint()..color = AppPalette.surface);
    if (selectedValueLabel.isNotEmpty) {
      final label = TextPainter(
        text: TextSpan(
          text: selectedValueLabel,
          style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: AppPalette.surface,
              fontFeatures: [FontFeature.tabularFigures()]),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final width = label.width + 14;
      final height = label.height + 8;
      final left = (selected.dx - width / 2)
          .clamp(chart.left, chart.right - width)
          .toDouble();
      final top = (selected.dy - height - 10)
          .clamp(chart.top, chart.bottom - height)
          .toDouble();
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(left, top, width, height), const Radius.circular(6)),
        Paint()..color = color,
      );
      label.paint(canvas, Offset(left + 7, top + 4));
    }
  }

  @override
  bool shouldRepaint(covariant _SalesTrendPainter oldDelegate) =>
      values != oldDelegate.values ||
      selectedIndex != oldDelegate.selectedIndex ||
      maximum != oldDelegate.maximum ||
      selectedValueLabel != oldDelegate.selectedValueLabel ||
      color != oldDelegate.color ||
      gridColor != oldDelegate.gridColor;
}

class _ForecastReportTab extends ConsumerStatefulWidget {
  const _ForecastReportTab({required this.available});

  final bool available;

  @override
  ConsumerState<_ForecastReportTab> createState() => _ForecastReportTabState();
}

class _ForecastReportTabState extends ConsumerState<_ForecastReportTab> {
  final Map<String, Future<Map<String, dynamic>>> _details = {};
  Future<Map<String, dynamic>>? _salesFuture;
  Future<Map<String, dynamic>>? _usageFuture;
  String? _expandedItemId;

  @override
  void initState() {
    super.initState();
    final api = ref.read(posApiClientProvider);
    final session = ref.read(posSessionProvider);
    if (widget.available && session != null) {
      _usageFuture = api.fetchItemUsage();
    }
  }

  void _toggleItem(String itemId) {
    setState(() {
      if (_expandedItemId == itemId) {
        _expandedItemId = null;
        return;
      }
      _expandedItemId = itemId;
    });
  }

  void _retryItem(String itemId) {
    setState(() {
      _details.remove(itemId);
    });
  }

  void _reloadUsage() {
    setState(() {
      _usageFuture = ref.read(posApiClientProvider).fetchItemUsage();
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(posSessionProvider);
    if (!widget.available || session == null) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: _EmptyPanel(
          icon: Icons.lock_outline,
          title: 'Buka mode Owner',
          detail: 'Forecast hanya tersedia saat mode Owner aktif dan online.',
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Forecast pemakaian',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text(
            'Ringkasan semua bahan aktif dari 28 hari terakhir. Ketuk satu bahan untuk melihat grafik dan evaluasi model 14 hari ke depan.',
            style: TextStyle(fontSize: 11, color: AppPalette.inkFaint),
          ),
          const SizedBox(height: 12),
          _salesForecastCard(),
          const SizedBox(height: 12),
          _itemList(),
        ],
      ),
    );
  }

  Widget _itemList() => FutureBuilder<Map<String, dynamic>>(
        future: _usageFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const LinearProgressIndicator(minHeight: 2);
          }
          if (snapshot.hasError) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _forecastMessage(
                  'Data pemakaian bahan tidak dapat dimuat. Periksa koneksi lalu muat ulang.',
                ),
                TextButton(
                  onPressed: _reloadUsage,
                  child: const Text('Muat ulang'),
                ),
              ],
            );
          }
          final usageAvailable = snapshot.data?['usageAvailable'] != false;
          final items = <Map<String, dynamic>>[
            for (final row
                in (snapshot.data?['items'] as List? ?? const [])
                    .whereType<Map>())
              Map<String, dynamic>.from(row),
          ]..sort((a, b) {
              final byUsage = _number(b['averageDailyUsage'])
                  .compareTo(_number(a['averageDailyUsage']));
              return byUsage != 0
                  ? byUsage
                  : (a['name']?.toString() ?? '')
                      .compareTo(b['name']?.toString() ?? '');
            });
          if (items.isEmpty) {
            return _forecastMessage('Belum ada bahan aktif untuk diprediksi.');
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Expanded(
                  child: Text('Semua bahan',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                ),
                Text('${items.length} bahan',
                    style: const TextStyle(
                        fontSize: 10, color: AppPalette.inkFaint)),
              ]),
              if (!usageAvailable)
                Row(children: [
                  const Expanded(
                    child: Text('Angka pemakaian belum tersedia.',
                        style: TextStyle(
                            fontSize: 10, color: AppPalette.inkFaint)),
                  ),
                  TextButton(
                    onPressed: _reloadUsage,
                    child: const Text('Muat ulang'),
                  ),
                ]),
              const SizedBox(height: 8),
              for (final item in items)
                _itemRow(item, usageAvailable: usageAvailable),
            ],
          );
        },
      );

  Widget _itemRow(Map<String, dynamic> item, {required bool usageAvailable}) {
    final itemId = item['inventoryItemId']?.toString() ?? '';
    final expanded = _expandedItemId == itemId;
    final unit = _unitLabel(item['baseUnit']);
    final unitSuffix = unit.isEmpty ? '' : ' $unit';
    final averageDailyUsage = _number(item['averageDailyUsage']);
    final coverDays = item['coverDays'];
    final atRisk = coverDays is num && coverDays < 7;
    final summary = !usageAvailable
        ? 'Data pemakaian tidak tersedia'
        : averageDailyUsage <= 0
            ? 'Belum ada pemakaian tercatat'
            : '${_formatQuantity(averageDailyUsage)}$unitSuffix/hari'
                '${coverDays == null ? '' : ' · stok cukup ${_formatQuantity(coverDays)} hari'}';
    return Card(
      key: ValueKey('forecast-item-$itemId'),
      margin: const EdgeInsets.only(bottom: 9),
      elevation: 0,
      color: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: BorderSide(color: AppPalette.line),
      ),
      child: Column(children: [
        Semantics(
          button: true,
          label: 'Buka detail forecast ${item['name'] ?? 'bahan'}',
          child: MotionPressable(
            onTap: () => _toggleItem(itemId),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              child: Row(children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item['name']?.toString() ?? 'Bahan',
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(
                        summary,
                        style: TextStyle(
                            fontSize: 10,
                            color: atRisk
                                ? AppPalette.warning
                                : AppPalette.inkFaint),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AnimatedRotation(
                  turns: expanded ? .5 : 0,
                  duration:
                      MotionDuration.resolve(context, MotionDuration.enter),
                  curve: Curves.easeOutCubic,
                  child: const Icon(Icons.expand_more_rounded,
                      size: 20, color: AppPalette.inkFaint),
                ),
              ]),
            ),
          ),
        ),
        AnimatedSize(
          duration: MotionDuration.resolve(context, MotionDuration.enter),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: expanded
              ? _ForecastDetailReveal(child: _itemDetail(itemId))
              : const SizedBox(width: double.infinity),
        ),
      ]),
    );
  }

  Widget _itemDetail(String itemId) {
    // Dibuat saat build supaya FutureBuilder sudah berlangganan sebelum
    // kegagalan cepat sempat dilaporkan sebagai error tak tertangani.
    final future = _details.putIfAbsent(
      itemId,
      () => ref.read(posApiClientProvider).fetchForecast(itemId),
    );
    return Padding(
      key: ValueKey('forecast-detail-$itemId'),
      padding: const EdgeInsets.fromLTRB(13, 0, 13, 13),
      child: FutureBuilder<Map<String, dynamic>>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: LinearProgressIndicator(minHeight: 2),
            );
          }
          if (snapshot.hasError) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _forecastMessage(_forecastError(snapshot.error)),
                TextButton.icon(
                  onPressed: () => _retryItem(itemId),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Coba lagi'),
                ),
              ],
            );
          }
          final data = snapshot.data;
          if (data == null) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _forecastChart(data),
              const SizedBox(height: 10),
              _forecastOverview(data),
              const SizedBox(height: 10),
              _forecastInsights(data),
              const SizedBox(height: 10),
              _forecastMetrics(data['evaluation'] as Map? ?? const {}),
            ],
          );
        },
      ),
    );
  }

  Widget _forecastMessage(String text) => Container(
        key: const ValueKey('forecast-message'),
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: const BoxDecoration(color: AppPalette.surfaceSoft),
        child: Text(text, style: const TextStyle(fontSize: 12)),
      );

  String _forecastError(Object? error) {
    if (error is DioException && error.response?.data is Map) {
      final status = error.response?.statusCode;
      final message = (error.response!.data as Map)['message']?.toString();
      if (status == 400) {
        return message ?? 'Data belum cukup untuk evaluasi model.';
      }
      if (status == 503) {
        return 'Layanan forecasting belum tersedia. Coba lagi nanti.';
      }
    }
    return 'Forecast tidak dapat dimuat. Periksa koneksi dan akses Owner.';
  }

  double _number(Object? value) => inventoryNumber(value);

  String _formatQuantity(Object? value) =>
      inventoryQuantity(value, fractionDigits: 2);

  String _unitLabel(Object? unit) => inventoryUnitLabel(unit);

  Widget _forecastChart(Map<String, dynamic> response) {
    final history = response['history'] is Map
        ? Map<String, dynamic>.from(response['history'] as Map)
        : const <String, dynamic>{};
    final historyList = history['quantities'] as List? ?? const [];
    const historyWindow = 28;
    final historyStart =
        historyList.length > historyWindow ? historyList.length - historyWindow : 0;
    final chartHistory =
        historyList.skip(historyStart).map(_number).toList(growable: false);
    final forecast = response['forecast'] is Map
        ? Map<String, dynamic>.from(response['forecast'] as Map)
        : const <String, dynamic>{};
    final rf = (forecast['randomForest'] as List? ?? const [])
        .map(_number)
        .toList(growable: false);
    final ma7 = (forecast['movingAverage7'] as List? ?? const [])
        .map(_number)
        .toList(growable: false);
    final ma28 = (forecast['movingAverage28'] as List? ?? const [])
        .map(_number)
        .toList(growable: false);
    if (chartHistory.isEmpty || rf.isEmpty) return const SizedBox.shrink();

    final unit = _unitLabel(history['unit']);
    final historyDayValues = history['days'] as List? ?? const [];
    final chartHistoryDays = historyDayValues.length > chartHistory.length
        ? historyDayValues
            .skip(historyDayValues.length - chartHistory.length)
            .map((day) => day.toString())
            .toList(growable: false)
        : historyDayValues
            .map((day) => day.toString())
            .toList(growable: false);
    final forecastDayLabels = (forecast['days'] as List? ?? const [])
        .map((day) => day.toString())
        .toList(growable: false);
    final total = rf.fold<double>(0, (sum, value) => sum + value);
    final average = rf.isEmpty ? 0.0 : total / rf.length;
    final forecastDays = (forecast['days'] as List? ?? const []);
    final firstDay =
        forecastDays.isEmpty ? null : forecastDays.first.toString();

    return Card(
      key: const ValueKey('forecast-chart'),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: const BorderSide(color: AppPalette.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Grafik pemakaian',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
          Text(
              '${chartHistory.length} hari aktual + ${rf.length} hari prediksi · satuan ${unit.isEmpty ? 'bahan' : unit}',
              style: const TextStyle(fontSize: 10, color: AppPalette.inkFaint)),
          const SizedBox(height: 10),
          SizedBox(
            height: 150,
            width: double.infinity,
            child: CustomPaint(
              painter: ForecastChartPainter(
                history: chartHistory,
                randomForest: rf,
                movingAverage7: ma7,
                movingAverage28: ma28,
                historyDays: chartHistoryDays,
                forecastDays: forecastDayLabels,
                gridColor: AppPalette.line,
              ),
            ),
          ),
          const SizedBox(height: 10),
          ForecastChartLegend(unitLabel: unit),
          const SizedBox(height: 8),
          Text(
              'Total prediksi ${rf.length} hari: ${_formatQuantity(total)} $unit · rata-rata ${_formatQuantity(average)} $unit/hari',
              style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppPalette.ink)),
          if (firstDay != null)
            Text('Prediksi dimulai $firstDay',
                style:
                    const TextStyle(fontSize: 10, color: AppPalette.inkFaint)),
        ]),
      ),
    );
  }

  String _overviewUnit(Map<String, dynamic> response) {
    final history = response['history'];
    if (history is! Map) return '';
    return _unitLabel(history['unit']);
  }

  Object? _menuMae(Map menu) {
    final evaluation = menu['evaluation'];
    if (evaluation is! Map) return null;
    final randomForest = evaluation['randomForest'];
    if (randomForest is! Map) return null;
    return randomForest['mae'];
  }

  Widget _insightRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
              width: 118,
              child: Text(label,
                  style: const TextStyle(
                      fontSize: 10, color: AppPalette.inkFaint))),
          Expanded(
              child: Text(value,
                  style: const TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w700))),
        ]),
      );

  Widget _forecastInsights(Map<String, dynamic> response) {
    final raw = response['insights'];
    if (raw is! Map) return const SizedBox.shrink();
    final insights = Map<String, dynamic>.from(raw);
    final stock = insights['stock'] is Map
        ? Map<String, dynamic>.from(insights['stock'] as Map)
        : null;
    final unit = _unitLabel(stock?['baseUnit']);
    final anomalies = (insights['anomalies'] as List? ?? const [])
        .whereType<Map>()
        .toList(growable: false);
    final peak = insights['peakWeekday']?.toString();
    final quiet = insights['quietWeekday']?.toString();
    if (stock == null && anomalies.isEmpty && peak == null) {
      return const SizedBox.shrink();
    }
    return Card(
      key: const ValueKey('forecast-insights'),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: const BorderSide(color: AppPalette.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Stok, pola, dan anomali',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
          if (stock != null) ...[
            _insightRow(
                'Stok tersedia',
                '${_formatQuantity(stock['availableQuantity'])} $unit '
                    '(batas restok ${_formatQuantity(stock['reorderLevel'])} $unit)'),
            _insightRow(
                'Cukup untuk',
                stock['coverDays'] == null
                    ? 'Belum ada pemakaian yang bisa diproyeksikan'
                    : '${_formatQuantity(stock['coverDays'])} hari · habis sekitar ${stock['stockoutDay'] ?? '—'}'),
            _insightRow(
                'Saran beli ${stock['targetCoverDays'] ?? 30} hari',
                '${_formatQuantity(stock['suggestedPurchaseQuantity'])} $unit '
                    '· ±${formatRupiah(_number(stock['estimatedCost']).round())}'),
          ],
          if (peak != null)
            _insightRow('Pola mingguan',
                '$peak paling ramai · ${quiet ?? '—'} paling sepi'),
          if (anomalies.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('Anomali ${anomalies.length} hari terakhir',
                style:
                    const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
            for (final row in anomalies)
              _insightRow(
                  row['day']?.toString() ?? '—',
                  '${row['direction'] == 'SPIKE' ? 'Lonjakan' : 'Penurunan'} · '
                  '${_formatQuantity(row['actual'])} $unit (biasa ${_formatQuantity(row['expected'])})'),
          ],
          if (insights['advisory'] != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(insights['advisory'].toString(),
                  style:
                      const TextStyle(fontSize: 9, color: AppPalette.inkFaint)),
            ),
        ]),
      ),
    );
  }

  Widget _salesForecastCard() {
    final future = _salesFuture;
    return Card(
      key: const ValueKey('forecast-sales'),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: const BorderSide(color: AppPalette.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Prediksi penjualan menu · 14 hari',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
          const Text(
              'Unit menu dari riwayat penjualan, bukan omzet. Menu dengan riwayat kurang dari 14 hari dilewati.',
              style: TextStyle(fontSize: 10, color: AppPalette.inkFaint)),
          const SizedBox(height: 8),
          if (future == null)
            // Pelatihan model butuh detik-detik CPU; jangan dipicu otomatis
            // saat tab dibuka agar POS tidak ikut tersendat.
            TextButton.icon(
              onPressed: _loadSalesForecast,
              icon: const Icon(Icons.insights, size: 16),
              label: const Text('Muat prediksi penjualan'),
            )
          else
            FutureBuilder<Map<String, dynamic>>(
              future: future,
              builder: (context, snapshot) {
                final menus = (snapshot.data?['menus'] as List? ?? const [])
                    .whereType<Map>()
                    .toList(growable: false);
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const LinearProgressIndicator(minHeight: 2);
                }
                if (snapshot.hasError) {
                  return Row(children: [
                    const Expanded(
                      child: Text('Prediksi penjualan tidak dapat dimuat.',
                          key: ValueKey('forecast-sales-error'),
                          style: TextStyle(fontSize: 11)),
                    ),
                    TextButton(
                      onPressed: _loadSalesForecast,
                      child: const Text('Coba lagi'),
                    ),
                  ]);
                }
                if (menus.isEmpty) {
                  return const Text(
                    'Belum ada menu dengan riwayat penjualan cukup.',
                    key: ValueKey('forecast-sales-empty'),
                    style: TextStyle(fontSize: 11),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var index = 0; index < menus.length; index++)
                      _salesMenuForecast(menus[index], index),
                  ],
                );
              },
            ),
        ]),
      ),
    );
  }

  void _loadSalesForecast() {
    setState(() {
      _salesFuture = ref.read(posApiClientProvider).fetchSalesForecast();
    });
  }

  Widget _salesMenuForecast(Map menu, int index) {
    final name = menu['productName']?.toString() ?? 'Menu';
    final code = menu['menuCode']?.toString() ?? '$index';
    final forecast = menu['forecast'] is Map
        ? Map<String, dynamic>.from(menu['forecast'] as Map)
        : const <String, dynamic>{};
    final units = (forecast['units'] as List? ?? const [])
        .map(_number)
        .toList(growable: false);
    final ma7 = (forecast['movingAverage7'] as List? ?? const [])
        .map(_number)
        .toList(growable: false);
    final ma28 = (forecast['movingAverage28'] as List? ?? const [])
        .map(_number)
        .toList(growable: false);
    final days = forecast['days'] as List? ?? const [];
    final history = menu['history'] is Map
        ? Map<String, dynamic>.from(menu['history'] as Map)
        : const <String, dynamic>{};
    final historyUnits = history['units'] as List? ?? const [];
    const historyWindow = 28;
    final historyStart =
        historyUnits.length > historyWindow ? historyUnits.length - historyWindow : 0;
    final chartHistory =
        historyUnits.skip(historyStart).map(_number).toList(growable: false);
    final historyDayValues = history['days'] as List? ?? const [];
    final chartHistoryDays = historyDayValues.length > chartHistory.length
        ? historyDayValues
            .skip(historyDayValues.length - chartHistory.length)
            .map((day) => day.toString())
            .toList(growable: false)
        : historyDayValues
            .map((day) => day.toString())
            .toList(growable: false);
    final forecastDayLabels =
        days.map((day) => day.toString()).toList(growable: false);
    final forecastPeak =
        units.fold<double>(0, (value, next) => next > value ? next : value);
    final actualPeak = chartHistory.fold<double>(
        0, (value, next) => next > value ? next : value);
    final forecastRange =
        days.isEmpty ? '${units.length} hari' : '${days.first} – ${days.last}';
    final actualRange = chartHistoryDays.isEmpty
        ? '${chartHistory.length} hari'
        : '${chartHistory.length} hari · '
            '${chartHistoryDays.first} – ${chartHistoryDays.last}';
    final captions = chartHistory.isEmpty
        ? [
            'Prediksi $forecastRange · '
                'puncak ${_formatQuantity(forecastPeak)} unit/hari',
          ]
        : [
            'Aktual $actualRange · '
                'puncak ${_formatQuantity(actualPeak)} unit/hari',
            'Prediksi $forecastRange · '
                'puncak ${_formatQuantity(forecastPeak)} unit/hari',
          ];

    return Container(
      key: ValueKey('forecast-sales-menu-$code'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: index == 0
            ? null
            : const Border(top: BorderSide(color: AppPalette.line)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w700)),
              Text(
                  'MAE ${_formatQuantity(_menuMae(menu))} unit · '
                  '${_formatQuantity(menu['averageDailyUnits'])} unit/hari',
                  style:
                      const TextStyle(fontSize: 9, color: AppPalette.inkFaint)),
            ]),
          ),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${_formatQuantity(menu['forecastTotalUnits'])} unit',
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppPalette.roastDeep)),
            const Text('total 14 hari',
                style: TextStyle(fontSize: 9, color: AppPalette.inkFaint)),
          ]),
        ]),
        if (units.isNotEmpty) ...[
          const SizedBox(height: 6),
          for (final caption in captions)
            Text(caption,
                style:
                    const TextStyle(fontSize: 9, color: AppPalette.inkFaint)),
          const SizedBox(height: 4),
          Semantics(
            label: 'Grafik penjualan $name, ${chartHistory.length} hari aktual '
                'dan ${units.length} hari prediksi',
            child: MenuForecastChart(
              key: ValueKey('forecast-sales-chart-$code'),
              history: chartHistory,
              historyDays: chartHistoryDays,
              forecastDays: forecastDayLabels,
              units: units,
              movingAverage7: ma7,
              movingAverage28: ma28,
            ),
          ),
        ] else
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('Grafik belum tersedia untuk menu ini.',
                style: TextStyle(fontSize: 10, color: AppPalette.inkFaint)),
          ),
      ]),
    );
  }

  Widget _forecastOverview(Map<String, dynamic> response) {
    final forecast = response['forecast'] as Map? ?? const {};
    final days = forecast['days'] as List? ?? const [];
    final rf = forecast['randomForest'] as List? ?? const [];
    final ma7 = forecast['movingAverage7'] as List? ?? const [];
    final ma28 = forecast['movingAverage28'] as List? ?? const [];
    return Card(
      key: const ValueKey('forecast-prediction'),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: const BorderSide(color: AppPalette.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Pemakaian yang diperkirakan · 14 hari',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
          Text(
              'Riwayat ${response['historyDays'] ?? 0} hari · ${response['range'] is Map ? (response['range'] as Map)['from'] : ''} – ${response['range'] is Map ? (response['range'] as Map)['to'] : ''}'
              '${_overviewUnit(response).isEmpty ? '' : ' · satuan ${_overviewUnit(response)}'}',
              style: const TextStyle(fontSize: 10, color: AppPalette.inkFaint)),
          const SizedBox(height: 8),
          for (var index = 0; index < days.length; index++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                Expanded(
                    child: Text(days[index].toString(),
                        style: const TextStyle(fontSize: 11))),
                Text(
                    '${_formatQuantity(rf.elementAtOrNull(index))}${_overviewUnit(response).isEmpty ? '' : ' ${_overviewUnit(response)}'}',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w800)),
                const SizedBox(width: 10),
                Text(
                    '7h ${_formatQuantity(ma7.elementAtOrNull(index))} · 28h ${_formatQuantity(ma28.elementAtOrNull(index))}',
                    style: const TextStyle(
                        fontSize: 9, color: AppPalette.inkFaint)),
              ]),
            ),
        ]),
      ),
    );
  }

  Widget _forecastMetrics(Map evaluation) {
    final modelNames = {
      'randomForest': 'Random Forest',
      'movingAverage7': 'Rata-rata 7 hari',
      'movingAverage28': 'Rata-rata 28 hari',
    };
    return Card(
      key: const ValueKey('forecast-evaluation'),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: const BorderSide(color: AppPalette.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Evaluasi historis · 3 × 14 hari',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
          const Text(
              'MAE dan RMSE lebih kecil lebih baik. MAPE mengabaikan hari dengan pemakaian aktual nol.',
              style: TextStyle(fontSize: 10, color: AppPalette.inkFaint)),
          const SizedBox(height: 8),
          for (final entry in modelNames.entries)
            if (evaluation[entry.key] is Map)
              _metricRow(entry.value, evaluation[entry.key] as Map),
        ]),
      ),
    );
  }

  Widget _metricRow(String title, Map metrics) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          Text(
              'MAE ${_formatQuantity(metrics['mae'])} · RMSE ${_formatQuantity(metrics['rmse'])} · MAPE ${metrics['mape'] == null ? '—' : '${_formatQuantity(metrics['mape'])}%'} · ${metrics['forecastedDays'] ?? 0} hari uji',
              style: const TextStyle(fontSize: 10, color: AppPalette.inkSoft)),
        ]),
      );
}

/// Isi baris masuk dengan fade dan geseran kecil supaya kartu terbaca
/// "datang", bukan melompat penuh dalam satu frame.
class _ForecastDetailReveal extends StatelessWidget {
  const _ForecastDetailReveal({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: MotionDuration.resolve(context, MotionDuration.state),
        curve: Curves.easeOutCubic,
        child: child,
        builder: (context, value, child) => Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, (1 - value) * 8),
            child: child,
          ),
        ),
      );
}

class _SalesReportTab extends StatelessWidget {
  const _SalesReportTab({
    required this.orders,
    required this.onOpenOrder,
    required this.onExportUsageReport,
    required this.exportingUsageReport,
    required this.reportAvailable,
    required this.reportRequest,
    this.analyticsRequest,
    required this.onRetryReport,
    required this.ownerModeActive,
  });

  final List<PosOrder> orders;
  final ValueChanged<PosOrder> onOpenOrder;
  final VoidCallback onExportUsageReport;
  final bool exportingUsageReport;
  final bool reportAvailable;
  final Future<Map<String, dynamic>> reportRequest;
  final Future<Map<String, dynamic>>? analyticsRequest;
  final VoidCallback onRetryReport;
  final bool ownerModeActive;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: reportRequest,
      builder: (context, snapshot) {
        final payload = snapshot.data;
        if (snapshot.connectionState == ConnectionState.waiting &&
            payload == null) {
          return const SkeletonList(
            rows: 4,
            rowHeight: 96,
            label: 'Memuat ringkasan penjualan',
            padding: EdgeInsets.fromLTRB(20, 22, 20, 20),
          );
        }
        final summary = payload?['summary'] is Map
            ? Map<String, dynamic>.from(payload!['summary'] as Map)
            : null;
        final payments = summary?['payments'] is Map
            ? Map<String, dynamic>.from(summary!['payments'] as Map)
            : null;
        final ownerData = reportAvailable && payload?['owner'] is Map
            ? Map<String, dynamic>.from(payload!['owner'] as Map)
            : null;
        final operational = payload?['operational'] is Map
            ? Map<String, dynamic>.from(payload!['operational'] as Map)
            : null;
        final error = snapshot.error;
        final failure = _salesReportFailure(error, reportAvailable);
        final periodLabel = payload?['period'] is Map
            ? '${(payload!['period'] as Map)['localFrom']} – ${(payload['period'] as Map)['localTo']}'
            : 'periode terpilih';
        return Container(
          key: const ValueKey('sales-ledger-report'),
          color: AppPalette.canvas,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: AppPalette.line)),
                ),
                child: Row(children: [
                  const Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text('BUKU KAS · OUTLET',
                            style: TextStyle(
                                fontSize: 9,
                                letterSpacing: 1.4,
                                fontWeight: FontWeight.w800,
                                color: AppPalette.roast)),
                        SizedBox(height: 6),
                        Text('Catatan penjualan',
                            style: TextStyle(
                                fontFamily: 'Roboto',
                                fontSize: 24,
                                fontWeight: FontWeight.w700,
                                color: AppPalette.ink,
                                letterSpacing: -.45)),
                      ])),
                  if (ownerModeActive)
                    PopupMenuButton<String>(
                      key: const ValueKey('bi-export-menu'),
                      tooltip: 'Ekspor laporan',
                      onSelected: (value) {
                        if (value == 'csv') _showCsvExport(context, orders);
                        if (value == 'xlsx') onExportUsageReport();
                      },
                      itemBuilder: (context) => const [
                        PopupMenuItem(
                            value: 'csv', child: Text('Salin transaksi CSV')),
                        PopupMenuItem(
                            value: 'xlsx',
                            child: Text('Unduh laporan lengkap')),
                      ],
                      icon: const Icon(Icons.file_download_outlined),
                    ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 5, 20, 0),
                child: Text(
                    snapshot.connectionState == ConnectionState.waiting
                        ? 'Memuat ringkasan penjualan…'
                        : snapshot.hasError
                            ? 'Ringkasan tidak dapat dimuat untuk periode ini.'
                            : 'Ringkasan · $periodLabel',
                    style: _ledgerLabelStyle(fontSize: 11)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (snapshot.connectionState == ConnectionState.waiting)
                      const LinearProgressIndicator(
                          key: ValueKey('sales-summary-loading')),
                    if (snapshot.hasError)
                      Container(
                        key: const ValueKey('sales-report-error'),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                            color: AppPalette.danger.withValues(alpha: .06),
                            border: Border.all(
                                color:
                                    AppPalette.danger.withValues(alpha: .3))),
                        child: Row(children: [
                          const Icon(Icons.cloud_off_outlined,
                              color: AppPalette.danger),
                          const SizedBox(width: 10),
                          Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                Text(failure.$1,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800)),
                                const SizedBox(height: 3),
                                Text(failure.$2,
                                    style: const TextStyle(
                                        fontSize: 11,
                                        color: AppPalette.inkSoft)),
                              ])),
                          TextButton.icon(
                              key: const ValueKey('sales-report-retry'),
                              onPressed: onRetryReport,
                              icon: const Icon(Icons.refresh),
                              label: const Text('Coba lagi')),
                        ]),
                      ),
                    if (summary != null)
                      _LedgerSummaryPanel(
                        summary: summary,
                        payments: payments,
                      ),
                    if (operational != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 18),
                        child: _SalesTrend(
                          data: operational,
                          owner: ownerData != null,
                          periodLabel: periodLabel,
                        ),
                      ),
                    if (analyticsRequest != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 18),
                        child: _AnalyticsSection(future: analyticsRequest!),
                      ),
                    if (ownerData != null) ...[
                      const SizedBox(height: 18),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: const BoxDecoration(
                          color: AppPalette.surface,
                          border: Border(
                            top: BorderSide(
                                color: AppPalette.roastDeep, width: 2),
                            bottom: BorderSide(color: AppPalette.line),
                            left: BorderSide(color: AppPalette.line),
                            right: BorderSide(color: AppPalette.line),
                          ),
                        ),
                        child: _OwnerSalesAnalysis(data: ownerData),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                              '${orders.length} transaksi dalam periode ini',
                              style: const TextStyle(
                                  fontSize: 10, color: AppPalette.inkSoft)),
                        ),
                      ],
                    ),
                    if (ownerModeActive) ...[
                      const SizedBox(height: 18),
                      const Text(
                        'Ringkasan QRIS adalah metode yang dicatat kasir, bukan rekonsiliasi pembayaran terverifikasi.',
                        style: TextStyle(
                          fontSize: 10,
                          height: 1.35,
                          color: AppPalette.inkFaint,
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                          'Hanya transaksi outlet ini yang ditampilkan.',
                          style: TextStyle(
                              fontSize: 10,
                              height: 1.4,
                              color: AppPalette.inkFaint)),
                      const SizedBox(height: 20),
                      const Text('Transaksi',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      _TransactionsTab(
                        orders: orders,
                        onOpenOrder: onOpenOrder,
                        showHeading: false,
                        allowExport: ownerModeActive,
                      ),
                    ],
                    if (!ownerModeActive && orders.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      const Text('Transaksi',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      _TransactionsTab(
                        orders: orders,
                        onOpenOrder: onOpenOrder,
                        showHeading: false,
                        allowExport: false,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LedgerSummaryPanel extends StatelessWidget {
  const _LedgerSummaryPanel({
    required this.summary,
    required this.payments,
  });

  final Map<String, dynamic> summary;
  final Map<String, dynamic>? payments;

  @override
  Widget build(BuildContext context) {
    final cash = payments?['cash'] is Map
        ? Map<String, dynamic>.from(payments!['cash'] as Map)
        : null;
    final qris = payments?['qris'] is Map
        ? Map<String, dynamic>.from(payments!['qris'] as Map)
        : null;
    final total =
        payments?['total'] is num ? (payments!['total'] as num).round() : null;
    final transactions = summary['transactions'] as num?;

    return Container(
      key: const ValueKey('sales-ledger-summary'),
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 13),
      decoration: const BoxDecoration(
        color: AppPalette.surface,
        border: Border(
          left: BorderSide(color: AppPalette.roast, width: 3),
          top: BorderSide(color: AppPalette.line),
          right: BorderSide(color: AppPalette.line),
          bottom: BorderSide(color: AppPalette.line),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('TOTAL PEMBAYARAN',
              style: _ledgerLabelStyle(fontSize: 9).copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: 1.05,
                color: AppPalette.roast,
              )),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              total == null ? '—' : formatRupiah(total),
              key: const ValueKey('barista-total'),
              maxLines: 1,
              style: _ledgerFigureStyle(fontSize: 32),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            transactions == null
                ? 'Menunggu ringkasan transaksi'
                : '${transactions.toInt()} transaksi tercatat',
            key: const ValueKey('sales-summary-server-count'),
            style: _ledgerLabelStyle(fontSize: 11).copyWith(
              fontWeight: FontWeight.w600,
              color: AppPalette.ink,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              _LedgerCountNote(
                key: const ValueKey('barista-transaction-count'),
                label: 'Jumlah transaksi',
                value: transactions == null ? '—' : '${transactions.toInt()}',
              ),
              _LedgerCountNote(
                key: const ValueKey('barista-cash-count'),
                label: 'Transaksi tunai',
                value: '${(cash?['count'] as num?)?.toInt() ?? 0}',
              ),
              _LedgerCountNote(
                key: const ValueKey('barista-qris-count'),
                label: 'Transaksi QRIS',
                value: '${(qris?['count'] as num?)?.toInt() ?? 0}',
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1, color: AppPalette.line),
          ),
          Row(
            children: [
              Expanded(
                child: _LedgerPaymentLine(
                  key: const ValueKey('barista-cash-total'),
                  label: 'Tunai',
                  count: (cash?['count'] as num?)?.toInt() ?? 0,
                  total: (cash?['amount'] as num?)?.round() ?? 0,
                  color: AppPalette.roastDeep,
                ),
              ),
              const SizedBox(width: 12),
              Container(width: 1, height: 38, color: AppPalette.line),
              const SizedBox(width: 12),
              Expanded(
                child: _LedgerPaymentLine(
                  key: const ValueKey('barista-qris-total'),
                  label: 'QRIS · manual',
                  count: (qris?['count'] as num?)?.toInt() ?? 0,
                  total: (qris?['amount'] as num?)?.round() ?? 0,
                  color: AppPalette.success,
                ),
              ),
            ],
          ),
          if (qris != null) ...[
            const SizedBox(height: 10),
            Text(
              qris['label']?.toString() ??
                  'QRIS dicatat manual — belum terverifikasi',
              key: const ValueKey('sales-qris-caveat'),
              style: _ledgerLabelStyle(fontSize: 9),
            ),
          ],
        ],
      ),
    );
  }
}

class _LedgerCountNote extends StatelessWidget {
  const _LedgerCountNote({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value,
              style: _ledgerLabelStyle(fontSize: 10).copyWith(
                fontWeight: FontWeight.w800,
                color: AppPalette.roastDeep,
              )),
          const SizedBox(width: 4),
          Flexible(
            child: Text(label, style: _ledgerLabelStyle(fontSize: 9)),
          ),
        ],
      );
}

class _LedgerPaymentLine extends StatelessWidget {
  const _LedgerPaymentLine({
    super.key,
    required this.label,
    required this.count,
    required this.total,
    required this.color,
  });

  final String label;
  final int count;
  final int total;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _ledgerLabelStyle(fontSize: 10).copyWith(
                fontWeight: FontWeight.w700,
                color: color,
              )),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(formatRupiah(total),
                maxLines: 1, style: _ledgerFigureStyle(fontSize: 16)),
          ),
          const SizedBox(height: 2),
          Text('$count transaksi', style: _ledgerLabelStyle(fontSize: 9)),
        ],
      );
}

(String, String) _salesReportFailure(Object? error, bool ownerMode) {
  if (error is StateError) {
    return (
      'Belum terhubung',
      'Masuk ke akun outlet untuk memuat laporan.'
    );
  }
  if (error is FormatException) {
    return (
      'Data laporan tidak sesuai',
      'Format laporan tidak dikenali. Coba lagi atau hubungi dukungan.'
    );
  }
  if (error is DioException) {
    if (error.response?.statusCode == 401) {
      return (
        'Sesi berakhir',
        'Masuk kembali untuk memuat laporan terbaru.'
      );
    }
    if (error.response?.statusCode == 403) {
      return ownerMode
          ? (
              'Akses Owner diperlukan',
              'Buka kembali mode Owner untuk melihat laporan ini.'
            )
          : (
              'Akses ditolak',
              'Akun ini tidak memiliki izin untuk laporan tersebut.'
            );
    }
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.connectionError) {
      return (
        'Tidak dapat terhubung',
        'Periksa koneksi internet, lalu coba lagi.'
      );
    }
    if ((error.response?.statusCode ?? 0) >= 500) {
      return (
        'Laporan sedang tidak tersedia',
        'Laporan belum dimuat. Tunggu sebentar lalu coba lagi.'
      );
    }
    final body = error.response?.data;
    if (body is Map && body['message'] != null) {
      return ('Laporan gagal dimuat', body['message'].toString());
    }
  }
  return (
    'Laporan gagal dimuat',
    'Periksa koneksi dan akses akun, lalu coba lagi.'
  );
}

class _OperationalReportCards extends StatefulWidget {
  const _OperationalReportCards({required this.data});

  final Map<String, dynamic> data;

  @override
  State<_OperationalReportCards> createState() =>
      _OperationalReportCardsState();
}

class _OperationalReportCardsState extends State<_OperationalReportCards> {
  String? _selectedDate;

  @override
  Widget build(BuildContext context) {
    final daily = (widget.data['daily'] as List? ?? const []).cast<Map>();
    final products = (widget.data['products'] as List? ?? const []).cast<Map>();
    final categories =
        (widget.data['categories'] as List? ?? const []).cast<Map>();
    final hours = (widget.data['hours'] as List? ?? const []).cast<Map>();
    final weekdays = (widget.data['weekdays'] as List? ?? const []).cast<Map>();
    final sortedProducts = [...products]
      ..sort((a, b) => ((b['units'] as num).compareTo(a['units'] as num)));
    final sortedHours = [...hours]..sort((a, b) =>
        (b['transactions'] as num).compareTo(a['transactions'] as num));
    final selected =
        daily.where((row) => row['date'] == _selectedDate).firstOrNull ??
            (daily.isEmpty ? null : daily.last);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        const Text(
          'Pola operasional · unit/transaksi, tanpa nilai per menu',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
        ),
        if (daily.isEmpty)
          const Text('Belum ada data operasional pada periode ini.'),
        if (daily.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: [
              for (final row in daily.take(14))
                ChoiceChip(
                  key: ValueKey('sales-day-${row['date']}'),
                  label: Text(
                      '${row['date']} · ${row['transactions']} transaksi'),
                  selected: selected?['date'] == row['date'],
                  onSelected: (_) => setState(
                    () => _selectedDate = row['date'] as String,
                  ),
                ),
            ],
          ),
          Semantics(
            liveRegion: true,
            child: Text(
              'Tanggal dipilih: ${selected?['date']} · ${selected?['units']} unit · ${selected?['transactions']} transaksi',
              key: const ValueKey('sales-operational-selected'),
            ),
          ),
        ],
        const SizedBox(height: 10),
        const Text('Produk terlaris · unit'),
        for (final row in sortedProducts.take(5))
          Text('${row['name']} · ${row['units']} unit'),
        const SizedBox(height: 8),
        const Text('Kategori · unit'),
        for (final row in categories)
          Text('${row['category']} · ${row['units']} unit'),
        const SizedBox(height: 8),
        const Text('Jam tersibuk · transaksi'),
        for (final row in sortedHours
            .where((row) => (row['transactions'] as num) > 0)
            .take(3))
          Text(
            '${(row['hour'] as num).toInt().toString().padLeft(2, '0')}:00 · ${row['transactions']} transaksi',
          ),
        const SizedBox(height: 8),
        const Text('Hari · transaksi'),
        for (final row in weekdays)
          Text('${row['weekday']} · ${row['transactions']} transaksi'),
      ],
    );
  }
}

String _freshnessLabel(Object? value) {
  if (value is! String || value.isEmpty) return 'belum tersedia';
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return value;
  final local = parsed.toLocal();
  final day = local.day.toString().padLeft(2, '0');
  final month = local.month.toString().padLeft(2, '0');
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '$day/$month/${local.year} $hour:$minute';
}

class _AnalyticsSection extends StatelessWidget {
  const _AnalyticsSection({required this.future});

  final Future<Map<String, dynamic>> future;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.hasError || snapshot.data == null) {
          return const Text('Data analisis harian belum dapat dimuat.');
        }
        final salesDaily = (snapshot.data!['salesDaily'] as List).cast<Map>();
        final consumption =
            (snapshot.data!['stockConsumption'] as List).cast<Map>();
        final menuMonthly =
            (snapshot.data!['menuMonthly'] as List?)?.cast<Map>() ?? const [];
        final freshness = snapshot.data!['freshness'];
        final loadedThrough =
            freshness is Map ? freshness['loadedThrough'] : null;
        final totalValue = consumption.fold<num>(
          0,
          (sum, row) => sum + (row['consumedValue'] as num),
        );
        return Column(
          key: const ValueKey('analytics-section'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Tren harian',
                style: TextStyle(fontWeight: FontWeight.w800)),
            if (salesDaily.isEmpty)
              const Text('Belum ada data harian pada periode ini.'),
            for (final row in salesDaily.take(14))
              Text(
                '${row['day']} · ${row['transactions']} transaksi · ${formatRupiah((row['grossAmount'] as num).round())}',
              ),
            const SizedBox(height: 8),
            Text(
              'Konsumsi bahan · ${formatRupiah(totalValue.round())}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            for (final row in consumption.take(5))
              Text(
                '${row['itemName'] ?? row['itemCode'] ?? 'Bahan'} · ${row['consumedQuantity']} ${row['baseUnit'] ?? ''}',
              ),
            const SizedBox(height: 10),
            const Text(
              'Menu bulanan',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            if (menuMonthly.isEmpty)
              const Text('Belum ada data menu bulanan pada periode ini.'),
            for (final row in menuMonthly.take(5))
              Text(
                '${row['monthStart']} · ${row['productName'] ?? 'Menu'} · '
                '${row['units']} unit · '
                '${formatRupiah(((row['grossAmount'] as num?) ?? 0).round())}',
              ),
            const SizedBox(height: 8),
            Text(
              loadedThrough == null
                  ? 'Kesegaran data · belum ada penanda pembaruan'
                  : 'Kesegaran data · diperbarui sampai ${_freshnessLabel(loadedThrough)}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ],
        );
      },
    );
  }
}

class _OwnerSalesAnalysis extends StatelessWidget {
  const _OwnerSalesAnalysis({required this.data});

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final revenue = Map<String, dynamic>.from(data['revenue'] as Map);
    final payments = Map<String, dynamic>.from(data['payments'] as Map);
    final products = (data['products'] as List? ?? const []).cast<Map>();
    final categories = (data['categories'] as List? ?? const []).cast<Map>();
    final hours = (data['hours'] as List? ?? const []).cast<Map>();
    final weekdays = (data['weekdays'] as List? ?? const []).cast<Map>();
    final inventory =
        (data['inventoryVsSales'] as List? ?? const []).cast<Map>();
    final coverage =
        Map<String, dynamic>.from(data['profitabilityCoverage'] as Map);
    final hourNet = {
      for (final row in hours)
        (row['hour'] as num).toInt(): (row['net'] as num?)?.toInt() ?? 0,
    };
    final weekdayNet = {
      for (final row in weekdays)
        row['weekday']?.toString() ?? '': (row['net'] as num?)?.toInt() ?? 0,
    };
    final categoryMaximum = categories.fold<double>(
      0,
      (maximum, row) => (row['net'] as num).toDouble() > maximum
          ? (row['net'] as num).toDouble()
          : maximum,
    );

    return Column(
      key: const ValueKey('owner-sales-analysis'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Ringkasan keuangan',
            style: TextStyle(fontWeight: FontWeight.w800)),
        if (data['growth'] is Map) ...[
          const SizedBox(height: 9),
          _GrowthSummary(data['growth'] as Map),
        ],
        const SizedBox(height: 12),
        LayoutBuilder(builder: (context, constraints) {
          final columns = constraints.maxWidth >= 540 ? 3 : 2;
          final gap = 8.0;
          final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              _MetricPanel(
                width: width,
                metricId: 'bruto',
                label: 'Penjualan kotor',
                hint: 'Sebelum uang kembali',
                value: formatRupiah((revenue['gross'] as num).round()),
              ),
              _MetricPanel(
                width: width,
                metricId: 'refund',
                label: 'Uang kembali',
                hint: 'Refund yang tercatat',
                value: formatRupiah((revenue['refunds'] as num).round()),
              ),
              _MetricPanel(
                width: width,
                metricId: 'neto',
                label: 'Penjualan bersih',
                hint: 'Setelah dikurangi refund',
                value: formatRupiah((revenue['net'] as num).round()),
                emphasized: true,
              ),
              _MetricPanel(
                width: width,
                metricId: 'void',
                label: 'Pesanan dibatalkan',
                hint: 'Tidak dihitung sebagai penjualan',
                value: formatRupiah((revenue['voided'] as num).round()),
              ),
              _MetricPanel(
                width: width,
                metricId: 'average',
                label: 'Rata-rata per transaksi',
                hint: 'Penjualan bersih ÷ jumlah transaksi',
                value: data['averageOrderValue'] == null
                    ? 'Tidak tersedia'
                    : formatRupiah((data['averageOrderValue'] as num).round()),
              ),
            ],
          );
        }),
        const SizedBox(height: 16),
        _AnalysisSectionTitle(
          icon: Icons.payments_outlined,
          title: 'Metode pembayaran',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _PaymentSummary(
              label: 'Tunai',
              count: (payments['cash'] as Map)['count'] as num,
              amount: (payments['cash'] as Map)['amount'] as num,
              icon: Icons.payments_outlined,
            ),
            _PaymentSummary(
              label: 'QRIS',
              count: (payments['qris'] as Map)['count'] as num,
              amount: (payments['qris'] as Map)['amount'] as num,
              icon: Icons.qr_code_2_rounded,
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 7),
          child: Text(
            payments['qrisNote']?.toString() ??
                'QRIS dicatat manual dan belum terverifikasi.',
            style: const TextStyle(
              fontSize: 10,
              height: 1.35,
              color: AppPalette.inkFaint,
            ),
          ),
        ),
        const SizedBox(height: 17),
        _AnalysisSectionTitle(
          icon: Icons.donut_small_outlined,
          title: 'Penjualan per kategori',
          detail: 'Nilai penjualan dan unit',
        ),
        const SizedBox(height: 5),
        if (categories.isEmpty)
          const _ReportEmptyNote('Belum ada penjualan per kategori.')
        else
          for (final row in categories)
            _AnalysisBarRow(
              key: ValueKey('sales-category-${row['category']}'),
              title: row['category']?.toString() ?? 'Kategori',
              detail: '${row['units']} unit',
              amount: formatRupiah((row['net'] as num).round()),
              progress: categoryMaximum == 0
                  ? 0
                  : (row['net'] as num).toDouble() / categoryMaximum,
            ),
        const SizedBox(height: 17),
        _AnalysisSectionTitle(
          icon: Icons.insights_outlined,
          title: 'Margin produk',
          detail: 'Berdasarkan harga pokok saat penjualan',
        ),
        const SizedBox(height: 8),
        _CoverageSummary(coverage: coverage),
        const SizedBox(height: 5),
        if (products.isEmpty)
          const _ReportEmptyNote('Belum ada data margin produk.')
        else
          for (final row in products.take(8)) _ProductMarginRow(row: row),
        const SizedBox(height: 17),
        _AnalysisSectionTitle(
          icon: Icons.schedule_rounded,
          title: 'Jam ramai',
          detail: 'Penjualan bersih per jam · geser untuk memilih',
        ),
        const SizedBox(height: 5),
        _TimePatternBars(
          key: const ValueKey('sales-hour-chart'),
          values: [for (var hour = 0; hour < 24; hour++) hourNet[hour] ?? 0],
          labels: [
            for (var hour = 0; hour < 24; hour++)
              '${hour.toString().padLeft(2, '0')}:00',
          ],
          semanticsLabel: 'Grafik penjualan per jam',
          hint: 'Geser grafik untuk memilih jam',
        ),
        const SizedBox(height: 17),
        _AnalysisSectionTitle(
          icon: Icons.calendar_today_outlined,
          title: 'Hari ramai',
          detail: 'Transaksi dan penjualan bersih',
        ),
        const SizedBox(height: 5),
        _TimePatternBars(
          key: const ValueKey('sales-weekday-chart'),
          values: [for (final day in _salesWeekdayOrder) weekdayNet[day] ?? 0],
          labels: _salesWeekdayLabels,
          semanticsLabel: 'Grafik penjualan per hari',
          hint: 'Geser grafik untuk memilih hari',
        ),
        const SizedBox(height: 17),
        _InventoryAnalysisPanel(rows: inventory),
        const SizedBox(height: 12),
        const Text(
          'QRIS dicatat manual; refund tercatat tidak membuktikan uang telah dikembalikan.',
          style: TextStyle(
            fontSize: 10,
            height: 1.35,
            color: AppPalette.inkFaint,
          ),
        ),
      ],
    );
  }
}

class _AnalysisSectionTitle extends StatelessWidget {
  const _AnalysisSectionTitle({
    required this.icon,
    required this.title,
    this.detail,
  });

  final IconData icon;
  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: AppPalette.roast),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w800)),
                if (detail != null) ...[
                  const SizedBox(height: 2),
                  Text(detail!,
                      style: const TextStyle(
                          fontSize: 10, color: AppPalette.inkFaint)),
                ],
              ],
            ),
          ),
        ],
      );
}

class _AnalysisBarRow extends StatelessWidget {
  const _AnalysisBarRow({
    super.key,
    required this.title,
    required this.detail,
    required this.amount,
    required this.progress,
  });

  final String title;
  final String detail;
  final String amount;
  final double progress;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(detail,
                      style: const TextStyle(
                          fontSize: 10, color: AppPalette.inkFaint)),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.zero,
                    child: LinearProgressIndicator(
                      value: progress.clamp(0.0, 1.0),
                      minHeight: 4,
                      backgroundColor: AppPalette.line,
                      color: AppPalette.turquoise,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(amount,
                textAlign: TextAlign.end,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: AppPalette.ink,
                  fontFeatures: [FontFeature.tabularFigures()],
                )),
          ],
        ),
      );
}

class _ProductMarginRow extends StatelessWidget {
  const _ProductMarginRow({required this.row});

  final Map row;

  @override
  Widget build(BuildContext context) {
    final margin = row['marginPercent'] as num?;
    final marginLabel = margin == null ? '—' : '${margin.toStringAsFixed(1)}%';
    final ratio =
        margin == null ? 0.0 : (margin.toDouble() / 100).clamp(0.0, 1.0);
    return Container(
      key: ValueKey('sales-margin-${row['name']}'),
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppPalette.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(row['name']?.toString() ?? 'Produk',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              color: AppPalette.crema,
              child: Text(marginLabel,
                  style: const TextStyle(
                      color: AppPalette.roastDeep,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()])),
            ),
          ]),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.zero,
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 4,
              backgroundColor: AppPalette.line,
              color: AppPalette.roast,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              _InlineReportValue(
                  label: '${row['units']} unit',
                  value: formatRupiah((row['net'] as num).round())),
              _InlineReportValue(
                  label: 'Laba kotor',
                  value: formatRupiah((row['grossProfit'] as num).round())),
            ],
          ),
        ],
      ),
    );
  }
}

class _InlineReportValue extends StatelessWidget {
  const _InlineReportValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => RichText(
        text: TextSpan(
          style: const TextStyle(
              fontFamily: 'Roboto', fontSize: 10, color: AppPalette.inkSoft),
          children: [
            TextSpan(text: '$label · '),
            TextSpan(
                text: value,
                style: const TextStyle(
                    color: AppPalette.ink,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()])),
          ],
        ),
      );
}

String _shortTrendLabel(String date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];
  final monthly = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(date);
  if (monthly != null) {
    return '${months[int.parse(monthly.group(2)!) - 1]} ${monthly.group(1)}';
  }
  final day = DateTime.tryParse(date);
  if (day == null) return '';
  return '${day.day} ${months[day.month - 1]}';
}

const _salesWeekdayOrder = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _salesWeekdayLabels = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];

class _TimePatternBars extends StatefulWidget {
  const _TimePatternBars({
    super.key,
    required this.values,
    required this.labels,
    required this.semanticsLabel,
    required this.hint,
  });

  final List<int> values;
  final List<String> labels;
  final String semanticsLabel;
  final String hint;

  @override
  State<_TimePatternBars> createState() => _TimePatternBarsState();
}

class _TimePatternBarsState extends State<_TimePatternBars> {
  int? _selected;

  void _select(int index) {
    final next = index.clamp(0, widget.values.length - 1);
    if (next == _selected) return;
    HapticFeedback.selectionClick();
    setState(() => _selected = next);
  }

  @override
  Widget build(BuildContext context) {
    final values = widget.values;
    if (values.isEmpty || values.every((value) => value <= 0)) {
      return const _ReportEmptyNote('Belum ada transaksi di periode ini.');
    }
    final peak = values.indexOf(values.reduce((a, b) => a > b ? a : b));
    final index = (_selected ?? peak).clamp(0, values.length - 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 2),
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppPalette.line)),
          ),
          child: SizedBox(
            height: 104,
            width: double.infinity,
            child: LayoutBuilder(builder: (context, constraints) {
              return Semantics(
                label: widget.semanticsLabel,
                hint: widget.hint,
                onIncrease: () => _select(index + 1),
                onDecrease: () => _select(index - 1),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (details) => _select(
                      ((details.localPosition.dx / constraints.maxWidth) *
                              values.length)
                          .floor()),
                  onHorizontalDragUpdate: (details) => _select(
                      ((details.localPosition.dx / constraints.maxWidth) *
                              values.length)
                          .floor()),
                  child: CustomPaint(
                    size: Size(constraints.maxWidth, constraints.maxHeight),
                    painter: _TimePatternBarsPainter(
                      values: values,
                      labels: widget.labels,
                      selectedIndex: index,
                      color: AppPalette.roast,
                      gridColor: AppPalette.line,
                      faintColor: AppPalette.inkFaint,
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
        Text(
          '${widget.labels[index]} · ${formatRupiah(values[index])}',
          style: _ledgerLabelStyle(fontSize: 11).copyWith(
            fontWeight: FontWeight.w700,
            color: AppPalette.ink,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _TimePatternBarsPainter extends CustomPainter {
  const _TimePatternBarsPainter({
    required this.values,
    required this.labels,
    required this.selectedIndex,
    required this.color,
    required this.gridColor,
    required this.faintColor,
  });

  final List<int> values;
  final List<String> labels;
  final int selectedIndex;
  final Color color;
  final Color gridColor;
  final Color faintColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.isEmpty) return;
    final chart = Rect.fromLTRB(0, 4, size.width, size.height - 15);
    canvas.drawLine(
      Offset(chart.left, chart.bottom),
      Offset(chart.right, chart.bottom),
      Paint()
        ..color = gridColor
        ..strokeWidth = 1,
    );
    final maximum = values.reduce((a, b) => a > b ? a : b);
    if (maximum <= 0) return;
    final slot = chart.width / values.length;
    final barWidth = (slot * .56).clamp(2.0, 14.0);
    final topThree = <int>{};
    for (var rank = 0; rank < 3; rank++) {
      var best = -1;
      for (var index = 0; index < values.length; index++) {
        if (topThree.contains(index)) continue;
        if (best < 0 || values[index] > values[best]) best = index;
      }
      if (best >= 0 && values[best] > 0) topThree.add(best);
    }
    for (var index = 0; index < values.length; index++) {
      final height =
          (chart.height * values[index] / maximum).clamp(0.0, chart.height);
      final left = chart.left + slot * index + (slot - barWidth) / 2;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(left, chart.bottom - height, barWidth, height),
          topLeft: const Radius.circular(2),
          topRight: const Radius.circular(2),
        ),
        Paint()
          ..color = index == selectedIndex
              ? color
              : color.withValues(alpha: topThree.contains(index) ? .45 : .2),
      );
      if ((values.length <= 7 || index % 6 == 0) && index < labels.length) {
        final label = TextPainter(
          text: TextSpan(
              text: labels[index],
              style: TextStyle(fontSize: 8, color: faintColor)),
          textDirection: TextDirection.ltr,
        )..layout();
        final center = chart.left + slot * index + slot / 2;
        label.paint(
          canvas,
          Offset(
            (center - label.width / 2)
                .clamp(chart.left, chart.right - label.width),
            chart.bottom + 3,
          ),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TimePatternBarsPainter oldDelegate) =>
      values != oldDelegate.values ||
      labels != oldDelegate.labels ||
      selectedIndex != oldDelegate.selectedIndex ||
      color != oldDelegate.color ||
      gridColor != oldDelegate.gridColor;
}

class _CoverageSummary extends StatelessWidget {
  const _CoverageSummary({required this.coverage});

  final Map<String, dynamic> coverage;

  @override
  Widget build(BuildContext context) {
    final ratio = ((coverage['ratio'] as num) * 100).round();
    final lines = coverage['lines'] as num;
    final hppLines = coverage['hppLines'] as num;
    return Container(
      key: const ValueKey('sales-margin-coverage'),
      padding: const EdgeInsets.all(10),
      color: AppPalette.surfaceSoft,
      child: Row(children: [
        const Icon(Icons.fact_check_outlined,
            size: 17, color: AppPalette.roast),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Harga pokok tercatat untuk $hppLines dari $lines item ($ratio%)',
            style: const TextStyle(fontSize: 10, color: AppPalette.inkSoft),
          ),
        ),
        Tooltip(
          message:
              'Margin = (penjualan bersih − harga pokok) ÷ penjualan bersih.',
          child: Icon(Icons.info_outline_rounded,
              size: 16, color: AppPalette.inkFaint),
        ),
      ]),
    );
  }
}

class _PaymentSummary extends StatelessWidget {
  const _PaymentSummary({
    required this.label,
    required this.count,
    required this.amount,
    required this.icon,
  });

  final String label;
  final num count;
  final num amount;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 125),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: AppPalette.surfaceSoft,
          border: Border.all(color: AppPalette.line),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: AppPalette.roast),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$label · $count transaksi',
                style: const TextStyle(
                    fontSize: 10,
                    color: AppPalette.inkFaint,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(formatRupiah(amount.round()),
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    fontFeatures: [FontFeature.tabularFigures()])),
          ]),
        ]),
      );
}

class _InventoryAnalysisPanel extends StatefulWidget {
  const _InventoryAnalysisPanel({required this.rows});

  final List<Map> rows;

  @override
  State<_InventoryAnalysisPanel> createState() =>
      _InventoryAnalysisPanelState();
}

class _InventoryAnalysisPanelState extends State<_InventoryAnalysisPanel> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('sales-inventory-analysis'),
        decoration: BoxDecoration(
          color: AppPalette.surfaceSoft,
          border: Border.all(color: AppPalette.line),
        ),
        child: Column(
          children: [
            Material(
              color: Colors.transparent,
              child: InkWell(
                key: const ValueKey('sales-inventory-toggle'),
                onTap: () => setState(() => _expanded = !_expanded),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(children: [
                    const Icon(Icons.inventory_2_outlined,
                        color: AppPalette.roast, size: 19),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Persediaan & penjualan',
                              style: TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 2),
                          Text(
                            widget.rows.isEmpty
                                ? 'Belum ada indikator pemakaian'
                                : '${widget.rows.length} bahan · indikator operasional',
                            style: const TextStyle(
                                fontSize: 10, color: AppPalette.inkFaint),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      _expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: AppPalette.inkSoft,
                    ),
                  ]),
                ),
              ),
            ),
            if (_expanded)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Pemakaian resep bersifat teoritis, bukan audit stok fisik.',
                      style: TextStyle(
                          fontSize: 10,
                          height: 1.3,
                          color: AppPalette.inkFaint),
                    ),
                    const SizedBox(height: 7),
                    if (widget.rows.isEmpty)
                      const _ReportEmptyNote(
                          'Belum ada data persediaan pada periode ini.')
                    else
                      for (final row in widget.rows.take(5))
                        _InventoryUsageRow(row: row),
                  ],
                ),
              ),
          ],
        ),
      );
}

class _InventoryUsageRow extends StatelessWidget {
  const _InventoryUsageRow({required this.row});

  final Map row;

  @override
  Widget build(BuildContext context) => Container(
        key: ValueKey('sales-inventory-${row['inventoryItemId']}'),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppPalette.line))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(row['name']?.toString() ?? 'Bahan',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 7,
              runSpacing: 6,
              children: [
                _UsageValueChip(
                    label: 'Resep',
                    value:
                        '${_formatQuantity(row['theoreticalUsage'] as num)} ${row['unit']}'),
                _UsageValueChip(
                    label: 'Terjual',
                    value:
                        '${_formatQuantity(row['actualSaleConsumption'] as num)} ${row['unit']}'),
                _UsageValueChip(
                    label: 'Terbuang',
                    value:
                        '${_formatQuantity(row['waste'] as num)} ${row['unit']}'),
                _UsageValueChip(
                    label: 'Penyesuaian',
                    value:
                        '${_formatQuantity(row['adjustment'] as num)} ${row['unit']}'),
              ],
            ),
          ],
        ),
      );
}

String _formatQuantity(num value) =>
    inventoryQuantity(value, fractionDigits: 1);

class _UsageValueChip extends StatelessWidget {
  const _UsageValueChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        color: AppPalette.crema,
        child: Text.rich(
          TextSpan(
            style: const TextStyle(fontSize: 9, color: AppPalette.inkSoft),
            children: [
              TextSpan(text: '$label  '),
              TextSpan(
                  text: value,
                  style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppPalette.roastDeep,
                      fontFeatures: [FontFeature.tabularFigures()])),
            ],
          ),
        ),
      );
}

class _GrowthSummary extends StatelessWidget {
  const _GrowthSummary(this.growth);

  final Map growth;

  @override
  Widget build(BuildContext context) {
    final percent = growth['percent'];
    final comparable = percent is num;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      color: comparable ? AppPalette.crema : AppPalette.surfaceSoft,
      child: Row(children: [
        Icon(
          comparable ? Icons.trending_up_rounded : Icons.info_outline_rounded,
          size: 16,
          color: comparable ? AppPalette.roast : AppPalette.inkFaint,
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            comparable
                ? 'Penjualan bersih ${percent < 0 ? 'turun' : 'naik'} ${percent.abs().toStringAsFixed(1)}% dibanding periode sebelumnya'
                : 'Belum bisa dibandingkan · ${growth['note'] ?? 'data pembanding belum tersedia'}',
            style: const TextStyle(
                fontSize: 10,
                color: AppPalette.inkSoft,
                fontWeight: FontWeight.w600),
          ),
        ),
      ]),
    );
  }
}

class _TransactionsTab extends StatelessWidget {
  const _TransactionsTab({
    required this.orders,
    required this.onOpenOrder,
    this.showHeading = true,
    this.allowExport = true,
  });

  final List<PosOrder> orders;
  final ValueChanged<PosOrder> onOpenOrder;
  final bool showHeading;
  final bool allowExport;

  @override
  Widget build(BuildContext context) {
    final sortedOrders = [...orders]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showHeading)
          _pageHeading(
            eyebrow: 'TRANSAKSI · OUTLET INI',
            title: 'Riwayat transaksi',
            subtitle:
                'Rincian transaksi lokal dan tersinkron untuk outlet ini.',
          ),
        if (sortedOrders.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: SizedBox(
              height: 250,
              child: _EmptyPanel(
                icon: Icons.receipt_long_outlined,
                title: 'Belum ada transaksi',
                detail: 'Pesanan yang dicatat kasir akan muncul di sini.',
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (allowExport)
                  Align(
                    alignment: Alignment.centerRight,
                    child: _ExportCsvButton(
                      key: const ValueKey('bi-export-transactions'),
                      orders: sortedOrders,
                    ),
                  ),
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(top: 16, bottom: 20),
                  itemCount: sortedOrders.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 9),
                  itemBuilder: (context, index) => MotionEntrance(
                    key: ValueKey(sortedOrders[index].id),
                    delay: Duration(milliseconds: (index * 28).clamp(0, 168)),
                    child: _OrderCard(
                      order: sortedOrders[index],
                      onTap: () => onOpenOrder(sortedOrders[index]),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

String _ordersToCsv(List<PosOrder> orders) {
  final rows = <List<String>>[
    [
      'ID transaksi',
      'Waktu transaksi (UTC)',
      'Waktu server diterima UTC',
      'Preset diskon ID',
      'Preset diskon',
      'Kategori produk',
      'Harga pokok per unit (Rp)',
      'Alokasi refund IDR',
      'Event finansial JSON',
      'Pembayaran',
      'Status pesanan',
      'Item',
      'Jumlah',
      'Harga satuan',
      'Total item',
      'Opsi',
      'Subtotal',
      'Diskon',
      'Biaya layanan (historis)',
      'Pajak',
      'Total transaksi',
      'Uang diterima',
      'Kembalian',
      'Status sinkronisasi',
    ],
  ];
  for (final order in orders) {
    final timestamp = order.createdAt.toUtc().toIso8601String();
    final lines = order.lines.isEmpty
        ? <OrderLineSnapshot?>[null]
        : order.lines.cast<OrderLineSnapshot?>();
    for (final line in lines) {
      rows.add([
        order.id,
        timestamp,
        order.serverReceivedAt?.toUtc().toIso8601String() ?? '',
        order.discountSnapshot?['presetId']?.toString() ?? '',
        order.discountSnapshot?['name']?.toString() ?? '',
        line?.categorySnapshot ?? '',
        line?.hppSnapshot?.toString() ?? '',
        order.recordedRefundAmount.toString(),
        order.financialEvents.map((event) => jsonEncode(event)).join(' | '),
        order.paymentMethod == PaymentMethod.cash
            ? 'Tunai'
            : 'QRIS · dicatat manual',
        '${order.fulfillmentStatus == FulfillmentStatus.processing ? 'Diproses' : 'Selesai'} · ${order.financialDisposition ?? 'VALID'}',
        line?.name ?? '',
        line?.quantity.toString() ?? '',
        line?.unitPrice.toString() ?? '',
        line?.total.toString() ?? '',
        line?.options.join(', ') ?? '',
        order.subtotalAmount.toString(),
        order.discount.toString(),
        order.serviceCharge.toString(),
        order.tax.toString(),
        order.total.toString(),
        order.amountReceived?.toString() ?? '',
        order.change?.toString() ?? '',
        switch (order.syncStatus) {
          SyncStatus.pending => 'Menunggu',
          SyncStatus.synced => 'Tersinkron',
          SyncStatus.failed => 'Gagal',
        },
      ]);
    }
  }

  return rows.map((row) => row.map(_escapeCsvCell).join(',')).join('\r\n');
}

String _escapeCsvCell(String value) {
  final safeValue = RegExp(r'^\s*[=+@\-]').hasMatch(value) ? "'$value" : value;
  return '"${safeValue.replaceAll('"', '""')}"';
}

class _ExportCsvButton extends StatelessWidget {
  const _ExportCsvButton({super.key, required this.orders});

  final List<PosOrder> orders;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: () => _showCsvExport(context, orders),
        icon: const Icon(Icons.content_copy_outlined, size: 15),
        label: const Text('Salin CSV', style: TextStyle(fontSize: 10)),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppPalette.roast,
          visualDensity: VisualDensity.compact,
          side: const BorderSide(color: AppPalette.lineStrong),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        ),
      );
}

Future<void> _showCsvExport(BuildContext context, List<PosOrder> orders) async {
  final csv = _ordersToCsv(orders);
  final copied = await showDialog<bool>(
    context: context,
    builder: (context) => _CsvExportDialog(csv: csv),
  );
  if (copied == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content:
          Text('CSV laporan disalin. Tempelkan ke spreadsheet untuk dibuka.'),
    ));
  }
}

class _CsvExportDialog extends StatelessWidget {
  const _CsvExportDialog({required this.csv});

  final String csv;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Ekspor laporan CSV'),
        content: SizedBox(
          width: 520,
          height: 300,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Satu baris untuk setiap item transaksi. Data mengikuti periode yang dipilih.',
                style: TextStyle(
                    fontSize: 11, height: 1.4, color: AppPalette.inkFaint),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppPalette.surfaceSoft,
                    border: Border.all(color: AppPalette.line),
                    borderRadius: BorderRadius.zero,
                  ),
                  child: Scrollbar(
                    child: SingleChildScrollView(
                      child: SelectableText(
                        csv,
                        key: const ValueKey('bi-csv-preview'),
                        style: const TextStyle(
                            fontFamily: 'monospace', fontSize: 9, height: 1.4),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton.icon(
            key: const ValueKey('bi-csv-copy'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: csv));
              if (context.mounted) Navigator.pop(context, true);
            },
            icon: const Icon(Icons.copy_rounded, size: 15),
            label: const Text('Salin CSV'),
          ),
        ],
      );
}

class _MetricPanel extends StatelessWidget {
  const _MetricPanel({
    required this.width,
    required this.label,
    required this.value,
    this.metricId,
    this.hint,
    this.emphasized = false,
  });

  final double width;
  final String label;
  final String value;
  final String? metricId;
  final String? hint;
  final bool emphasized;

  @override
  Widget build(BuildContext context) => Container(
        key: ValueKey(
            'sales-metric-${metricId ?? label.toLowerCase().replaceAll(' ', '-')}'),
        width: width,
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: emphasized ? AppPalette.crema : AppPalette.surface,
          border: Border.all(
              color: emphasized ? AppPalette.cremaDark : AppPalette.line),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                maxLines: 2,
                style: const TextStyle(
                    fontSize: 10,
                    height: 1.2,
                    color: AppPalette.inkFaint,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value,
                  maxLines: 1,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.35,
                      color:
                          emphasized ? AppPalette.roastDeep : AppPalette.ink,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ),
            if (hint != null) ...[
              const SizedBox(height: 3),
              Text(hint!,
                  maxLines: 2,
                  style: const TextStyle(
                      fontSize: 9,
                      height: 1.25,
                      color: AppPalette.inkFaint)),
            ],
          ],
        ),
      );
}

class _ReportEmptyNote extends StatelessWidget {
  const _ReportEmptyNote(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(message,
            style: const TextStyle(fontSize: 10, color: AppPalette.inkFaint)),
      );
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({
    required this.order,
    this.actionLabel,
    this.onAction,
    this.onTap,
  });
  final PosOrder order;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final processing = order.fulfillmentStatus == FulfillmentStatus.processing;
    final method = order.paymentMethod == PaymentMethod.cash
        ? 'Tunai'
        : 'QRIS dicatat manual (belum diverifikasi)';
    final statusColor = processing ? AppPalette.warning : AppPalette.success;
    final card = AnimatedContainer(
      duration: MotionDuration.resolve(context, MotionDuration.state),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
          color: AppPalette.surface,
          border: Border.all(color: AppPalette.line),
          borderRadius: BorderRadius.zero),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text('#${order.id}',
                    style: const TextStyle(
                        fontSize: 10,
                        color: AppPalette.inkFaint,
                        fontWeight: FontWeight.w700,
                        letterSpacing: .4)),
                const SizedBox(height: 4),
                Text(_timeLabel(order.createdAt),
                    style: const TextStyle(
                        fontSize: 9, color: AppPalette.inkFaint))
              ])),
          Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                  color:
                      processing ? AppPalette.warningBg : AppPalette.successBg,
                  borderRadius: BorderRadius.zero),
              child: Text(processing ? 'DIPROSES' : 'SELESAI',
                  style: TextStyle(
                      color: statusColor,
                      fontSize: 8,
                      letterSpacing: .5,
                      fontWeight: FontWeight.w800)))
        ]),
        const SizedBox(height: 10),
        for (final line in order.lines)
          Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(children: [
                Expanded(
                    child: Text(
                        '${line.quantity}× ${line.name}${line.options.isEmpty ? '' : ' · ${line.options.join(', ')}'}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 10,
                            height: 1.35,
                            color: AppPalette.inkSoft))),
                Text(formatRupiah(line.total),
                    style: const TextStyle(
                        fontSize: 9, fontWeight: FontWeight.w600))
              ])),
        const Divider(height: 15),
        Row(children: [
          Expanded(
              child: Text(method,
                  style: const TextStyle(
                      fontSize: 9,
                      color: AppPalette.inkSoft,
                      fontWeight: FontWeight.w600))),
          Text(formatRupiah(order.total),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800))
        ]),
        if (onTap != null) ...[
          const SizedBox(height: 7),
          const Text('Ketuk untuk melihat rincian transaksi',
              style: TextStyle(fontSize: 9, color: AppPalette.roast)),
        ],
        if (actionLabel != null && onAction != null) ...[
          const SizedBox(height: 8),
          SizedBox(
              width: double.infinity,
              height: 38,
              child: OutlinedButton.icon(
                  onPressed: onAction,
                  icon: const Icon(Icons.done_rounded, size: 15),
                  label: Text(actionLabel!,
                      style: const TextStyle(
                          fontSize: 10, fontWeight: FontWeight.w700)),
                  style: OutlinedButton.styleFrom(
                      foregroundColor: AppPalette.roast,
                      side: const BorderSide(color: AppPalette.lineStrong),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.zero))))
        ],
      ]),
    );
    if (onTap == null) return card;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.zero,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.zero,
        child: card,
      ),
    );
  }

  String _timeLabel(DateTime time) {
    final local = time.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${local.day}/${local.month}/${local.year} · $hour:$minute';
  }
}

class _OrderDetailsDialog extends StatelessWidget {
  const _OrderDetailsDialog({required this.order});

  final PosOrder order;

  Future<void> _recordFinancialEvent(
    BuildContext context,
    String type,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final remaining = order.total - order.recordedRefundAmount;
    final result = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _FinancialEventDialog(
        order: order,
        type: type,
        remaining: remaining,
      ),
    );
    if (result == null || !context.mounted) return;
    try {
      final reason = result['reason']! as String;
      final amount = result['amount'] as int?;
      final lines = result['lines'] as List<Map<String, Object?>>?;
      final key =
          'pos-$type-${order.id}-${DateTime.now().microsecondsSinceEpoch}';
      final api = container.read(posApiClientProvider);
      if (type == 'VOID') {
        await api.recordVoid(order.id, reason, key);
      } else {
        await api.recordRefund(
          order.id,
          reason,
          key,
          amount: amount,
          lines: lines,
        );
      }
      await container
          .read(posControllerProvider.notifier)
          .refreshServerOrders();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(type == 'VOID'
              ? 'Void tercatat. Tidak ada pengembalian uang otomatis.'
              : 'Refund tercatat sebagai tindakan manual; pastikan uang dikembalikan di luar aplikasi.'),
        ));
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Tindakan gagal: $error')),
        );
      }
    }
  }

  String _dateTime(DateTime value) {
    final local = value.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$day/$month/${local.year} pukul $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final isCash = order.paymentMethod == PaymentMethod.cash;
    return AlertDialog(
      title: Text('Transaksi #${order.id}',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_dateTime(order.createdAt),
                  style: const TextStyle(
                      fontSize: 11, color: AppPalette.inkFaint)),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                    child: _DetailValue(
                        label: 'Pembayaran',
                        value: order.paymentMethod == PaymentMethod.cash
                            ? 'Tunai'
                            : 'QRIS · dicatat manual')),
                Expanded(
                    child: _DetailValue(
                        label: 'Status pesanan',
                        value: order.fulfillmentStatus ==
                                FulfillmentStatus.processing
                            ? 'Diproses'
                            : 'Selesai')),
              ]),
              const SizedBox(height: 10),
              const Divider(height: 22),
              const Text('Item pesanan',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              for (final line in order.lines) ...[
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${line.quantity} × ${line.name}',
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w700)),
                        if (line.options.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(line.options.join(', '),
                                style: const TextStyle(
                                    fontSize: 10, color: AppPalette.inkFaint)),
                          ),
                        Text('${formatRupiah(line.unitPrice)} / item',
                            style: const TextStyle(
                                fontSize: 9, color: AppPalette.inkFaint)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(formatRupiah(line.total),
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.w700)),
                ]),
                const SizedBox(height: 9),
              ],
              const Divider(height: 14),
              _DetailRow(label: 'Subtotal', value: order.subtotalAmount),
              if (order.discount != 0)
                _DetailRow(label: 'Diskon', value: -order.discount),
              if (order.serviceCharge != 0)
                _DetailRow(
                    label: 'Biaya layanan (historis)',
                    value: order.serviceCharge),
              if (order.tax != 0) _DetailRow(label: 'Pajak', value: order.tax),
              const SizedBox(height: 4),
              _DetailRow(
                  label: 'Total tagihan', value: order.total, strong: true),
              if (isCash) ...[
                const SizedBox(height: 9),
                _DetailRow(
                    label: 'Uang diterima', value: order.amountReceived ?? 0),
                _DetailRow(label: 'Kembalian', value: order.change ?? 0),
              ],
              if (order.recordedRefundAmount > 0) ...[
                const Divider(height: 22),
                _DetailRow(
                  label: 'Refund tercatat · manual',
                  value: order.recordedRefundAmount,
                ),
                for (final event in order.financialEvents
                    .where((event) => event['type'] == 'REFUND'))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '${event['reason'] ?? ''} · ${event['occurredAt'] ?? ''}',
                      style: const TextStyle(
                          fontSize: 9, color: AppPalette.inkFaint),
                    ),
                  ),
              ],
              if (order.financialDisposition == 'VOID')
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    'Pesanan di-void · transaksi tidak dihitung sebagai penjualan.${order.voidReason == null ? '' : ' Alasan: ${order.voidReason}'}',
                    style:
                        const TextStyle(color: AppPalette.danger, fontSize: 10),
                  ),
                ),
              if (order.paymentMethod == PaymentMethod.qris)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                      'QRIS dicatat manual, tidak melalui payment gateway.',
                      style:
                          TextStyle(fontSize: 10, color: AppPalette.inkFaint)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        if (order.syncStatus == SyncStatus.synced &&
            order.financialDisposition != 'VOID' &&
            order.fulfillmentStatus == FulfillmentStatus.processing &&
            order.recordedRefundAmount == 0)
          TextButton(
            onPressed: () => _recordFinancialEvent(context, 'VOID'),
            child: const Text('Void pesanan'),
          ),
        if (order.syncStatus == SyncStatus.synced &&
            order.financialDisposition != 'VOID' &&
            order.fulfillmentStatus == FulfillmentStatus.completed &&
            order.recordedRefundAmount < order.total)
          TextButton(
            onPressed: () => _recordFinancialEvent(context, 'REFUND'),
            child: const Text('Catat refund'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Tutup'),
        ),
      ],
    );
  }
}

class _FinancialEventDialog extends StatefulWidget {
  const _FinancialEventDialog({
    required this.order,
    required this.type,
    required this.remaining,
  });

  final PosOrder order;
  final String type;
  final int remaining;

  @override
  State<_FinancialEventDialog> createState() => _FinancialEventDialogState();
}

class _FinancialEventDialogState extends State<_FinancialEventDialog> {
  final _reason = TextEditingController();
  final _amount = TextEditingController();
  String? _error;
  final Map<String, int> _selectedQuantities = {};

  @override
  void dispose() {
    _reason.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isVoid = widget.type == 'VOID';
    return AlertDialog(
      title: Text(isVoid ? 'Void pesanan?' : 'Catat refund manual'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(isVoid
                ? 'Void hanya tersedia sebelum pesanan selesai. Ini tidak menghapus transaksi atau mengembalikan pembayaran.'
                : 'Sisa yang dapat direfund: ${formatRupiah(widget.remaining)}. Refund hanya dicatat; uang harus dikembalikan secara manual.'),
            if (!isVoid) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _amount,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Nominal parsial (kosongkan untuk refund penuh)',
                  prefixText: 'Rp ',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Pilihan jumlah per item akan menghitung nominal refund secara otomatis.',
                style:
                    const TextStyle(fontSize: 10, color: AppPalette.inkFaint),
              ),
              for (var index = 0; index < widget.order.lines.length; index++)
                Builder(builder: (context) {
                  final line = widget.order.lines[index];
                  final lineId = line.id;
                  return Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${line.name} (${line.quantity} tersedia)',
                          style: const TextStyle(fontSize: 10),
                        ),
                      ),
                      if (lineId != null) ...[
                        IconButton(
                          key: ValueKey('refund-line-decrease-$lineId'),
                          onPressed: () {
                            final current = _selectedQuantities[lineId] ?? 0;
                            if (current > 0) {
                              setState(() =>
                                  _selectedQuantities[lineId] = current - 1);
                            }
                          },
                          icon:
                              const Icon(Icons.remove_circle_outline, size: 18),
                        ),
                        Text('${_selectedQuantities[lineId] ?? 0}'),
                        IconButton(
                          key: ValueKey('refund-line-increase-$lineId'),
                          onPressed: () {
                            final current = _selectedQuantities[lineId] ?? 0;
                            if (current < line.quantity) {
                              setState(() =>
                                  _selectedQuantities[lineId] = current + 1);
                            }
                          },
                          icon: const Icon(Icons.add_circle_outline, size: 18),
                        ),
                      ] else
                        const Text(
                            'Refund kuantitas tidak tersedia untuk pesanan lama'),
                    ],
                  );
                }),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _reason,
              maxLength: 500,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Alasan wajib'),
            ),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: AppPalette.danger)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () {
            final reason = _reason.text.trim();
            final parsedAmount =
                _amount.text.isEmpty ? null : parseRupiahInput(_amount.text);
            if (reason.length < 3 ||
                (!isVoid && _amount.text.isNotEmpty && parsedAmount == null) ||
                (!isVoid &&
                    parsedAmount != null &&
                    (parsedAmount < 1 || parsedAmount > widget.remaining))) {
              setState(() => _error = 'Periksa alasan dan nominal refund.');
              return;
            }
            final selectedLines = [
              for (final entry in _selectedQuantities.entries)
                if (entry.value > 0 && !entry.key.startsWith('legacy:'))
                  <String, Object?>{
                    'orderLineId': entry.key,
                    'quantity': entry.value,
                  },
            ];
            if (!isVoid &&
                selectedLines.isNotEmpty &&
                _amount.text.isNotEmpty) {
              setState(() => _error =
                  'Pilih kuantitas atau nominal manual, jangan keduanya.');
              return;
            }
            Navigator.pop(context, <String, Object?>{
              'reason': reason,
              'amount': selectedLines.isEmpty ? parsedAmount : null,
              'lines': selectedLines.isEmpty
                  ? null
                  : selectedLines.cast<Map<String, Object?>>(),
            });
          },
          child: Text(isVoid ? 'Konfirmasi void' : 'Catat refund'),
        ),
      ],
    );
  }
}

class _DetailValue extends StatelessWidget {
  const _DetailValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 9, color: AppPalette.inkFaint)),
          const SizedBox(height: 3),
          Text(value,
              style:
                  const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
        ],
      );
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.strong = false,
  });

  final String label;
  final int value;
  final bool strong;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(
            child: Text(label,
                style: TextStyle(
                  fontSize: strong ? 12 : 10,
                  fontWeight: strong ? FontWeight.w800 : FontWeight.w500,
                )),
          ),
          Text(formatRupiah(value),
              style: TextStyle(
                fontSize: strong ? 14 : 10,
                fontWeight: strong ? FontWeight.w900 : FontWeight.w600,
              )),
        ]),
      );
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel(
      {required this.icon, required this.title, required this.detail});
  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Center(
      child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 30),
          decoration: BoxDecoration(
              color: AppPalette.surface,
              border: Border.all(color: AppPalette.line),
              borderRadius: BorderRadius.zero),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 28, color: AppPalette.roast),
            const SizedBox(height: 9),
            Text(title,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            const SizedBox(height: 4),
            Text(detail,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 10, height: 1.4, color: AppPalette.inkFaint))
          ])));
}
