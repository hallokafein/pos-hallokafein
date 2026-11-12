import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/app_theme.dart';
import 'inventory_format.dart';
import 'pos_api_client.dart';
import 'pos_models.dart';
import 'pos_session.dart';

/// Sesi Owner yang sudah membuka Owner Mode; endpoint analytics menolak selain ini.
bool _ownerModeActive(PosSession? session) =>
    session?.role == 'OWNER' &&
    session?.ownerModeExpiresAt?.isAfter(DateTime.now()) == true;

class InventoryStockReportTab extends ConsumerStatefulWidget {
  const InventoryStockReportTab({super.key});

  @override
  ConsumerState<InventoryStockReportTab> createState() =>
      _InventoryStockReportTabState();
}

mixin _InventoryReportState<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  bool busy = false;
  bool loading = true;
  String? error;
  List<Map<String, dynamic>> items = const [];
  List<Map<String, dynamic>> movements = const [];
  List<Map<String, dynamic>> stocktakes = const [];
  Map<String, dynamic>? cogsReport;
  Map<String, dynamic>? restockReport;
  String selectedPeriod =
      '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}';
  String? stocktakeError;
  bool stocktakeBusy = false;
  String? selectedItemId;
  DateTime? from;
  DateTime? to;
  int requestRevision = 0;

  bool get canManage {
    final session = ref.read(posSessionProvider);
    return session != null && const ['OWNER', 'BARISTA'].contains(session.role);
  }

  double number(Object? value) => inventoryNumber(value);

  String unitLabel(Object? unit) => inventoryUnitLabel(unit);

  String quantity(Object? value) {
    final amount = number(value);
    final normalized = amount == amount.roundToDouble()
        ? amount.toStringAsFixed(0)
        : amount
            .toStringAsFixed(3)
            .replaceFirst(RegExp(r'0+$'), '')
            .replaceFirst(RegExp(r'\.$'), '');
    final parts = normalized.split('.');
    final groupedInteger = parts.first.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => '.',
    );
    return parts.length == 1 ? groupedInteger : '$groupedInteger,${parts.last}';
  }

  Future<void> refresh({bool includeMovements = false}) async {
    final revision = ++requestRevision;
    if (!mounted) return;
    final session = ref.read(posSessionProvider);
    final api = ref.read(posApiClientProvider);
    if (session == null) {
      setState(() {
        items = const [];
        movements = const [];
        busy = false;
        error = null;
      });
      return;
    }
    setState(() {
      busy = true;
      loading = items.isEmpty;
      error = null;
    });
    try {
      final loadedItems = await api.fetchInventoryItems();
      final loadedMovements = includeMovements
          ? await api.fetchInventoryMovements(
              inventoryItemId: selectedItemId,
              from: from,
              to: to,
            )
          : movements;
      final loadedStocktakes = await api.fetchMonthlyStocktakes();
      // Kasir tidak boleh memanggil endpoint analytics; kartunya juga tidak
      // dirender untuk sesi itu.
      Map<String, dynamic>? loadedRestock;
      if (_ownerModeActive(session)) {
        try {
          loadedRestock = await api.fetchRestockSuggestions();
        } catch (_) {
          loadedRestock = null;
        }
      }
      Map<String, dynamic>? loadedCogs;
      if (loadedStocktakes.any((row) =>
          row['periodKey'] == selectedPeriod && row['status'] == 'APPROVED')) {
        try {
          loadedCogs = await api.fetchMonthlyCogsReport(selectedPeriod);
        } catch (_) {
          loadedCogs = null;
        }
      }
      if (!mounted || revision != requestRevision) return;
      setState(() {
        items = loadedItems;
        movements = loadedMovements;
        stocktakes = loadedStocktakes;
        cogsReport = loadedCogs;
        restockReport = loadedRestock;
      });
    } catch (exception) {
      if (mounted && revision == requestRevision) {
        setState(() => error = exception is DioException
            ? 'Gagal memuat laporan. Periksa koneksi dan akses akun.'
            : 'Terjadi kesalahan saat memuat laporan.');
      }
    } finally {
      if (mounted && revision == requestRevision) {
        setState(() {
          busy = false;
          loading = false;
        });
      }
    }
  }

  Future<void> refreshStocktake() async {
    if (!mounted || !canManage) return;
    setState(() {
      stocktakeBusy = true;
      stocktakeError = null;
    });
    try {
      final api = ref.read(posApiClientProvider);
      final loaded = await api.fetchMonthlyStocktakes();
      final approved = loaded.any((row) =>
          row['periodKey'] == selectedPeriod && row['status'] == 'APPROVED');
      final report =
          approved ? await api.fetchMonthlyCogsReport(selectedPeriod) : null;
      if (!mounted) return;
      setState(() {
        stocktakes = loaded;
        cogsReport = report;
      });
    } catch (_) {
      if (mounted) {
        setState(() => stocktakeError = 'Gagal memuat data opname dan biaya.');
      }
    } finally {
      if (mounted) setState(() => stocktakeBusy = false);
    }
  }

  Future<void> createStocktake() async {
    setState(() {
      stocktakeBusy = true;
      stocktakeError = null;
    });
    try {
      await ref
          .read(posApiClientProvider)
          .createMonthlyStocktake(periodKey: selectedPeriod);
      await refreshStocktake();
    } catch (exception) {
      if (mounted) {
        setState(() => stocktakeError = exception is DioException
            ? exception.response?.data is Map
                ? ((exception.response!.data as Map)['message']?.toString() ??
                    'Gagal membuat draft opname.')
                : 'Gagal membuat draft opname.'
            : 'Gagal membuat draft opname.');
      }
    } finally {
      if (mounted) setState(() => stocktakeBusy = false);
    }
  }

  Future<void> updateCount(
      String stocktakeId, Map<String, dynamic> line) async {
    final controller =
        TextEditingController(text: line['physicalQuantity']?.toString() ?? '');
    final unit = unitLabel(line['baseUnitSnapshot']);
    final value = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Hitung ${line['itemNameSnapshot']}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration:
              InputDecoration(labelText: 'Jumlah fisik', suffixText: unit),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(
                  context, double.tryParse(controller.text.trim())),
              child: const Text('Simpan hitungan')),
        ],
      ),
    );
    controller.dispose();
    if (value == null || !mounted) return;
    setState(() {
      stocktakeBusy = true;
      stocktakeError = null;
    });
    try {
      await ref.read(posApiClientProvider).updateMonthlyStocktakeCount(
            stocktakeId: stocktakeId,
            inventoryItemId: line['inventoryItemId'] as String,
            physicalQuantity: value,
          );
      await refreshStocktake();
    } catch (exception) {
      if (mounted) {
        setState(() => stocktakeError =
            exception is DioException && exception.response?.data is Map
                ? ((exception.response!.data as Map)['message']?.toString() ??
                    'Gagal menyimpan hitungan.')
                : 'Gagal menyimpan hitungan.');
      }
    } finally {
      if (mounted) setState(() => stocktakeBusy = false);
    }
  }

  Future<void> approveStocktake(String stocktakeId) async {
    setState(() {
      stocktakeBusy = true;
      stocktakeError = null;
    });
    try {
      await ref.read(posApiClientProvider).approveMonthlyStocktake(stocktakeId);
      await refreshStocktake();
    } catch (exception) {
      if (mounted) {
        setState(() => stocktakeError =
            exception is DioException && exception.response?.data is Map
                ? ((exception.response!.data as Map)['message']?.toString() ??
                    'Gagal menyetujui opname.')
                : 'Gagal menyetujui opname.');
      }
    } finally {
      if (mounted) setState(() => stocktakeBusy = false);
    }
  }

  Future<void> reopenStocktake(String stocktakeId) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (context) {
        final controller = TextEditingController();
        return AlertDialog(
          title: const Text('Buka ulang opname'),
          content: TextField(
              controller: controller,
              maxLength: 500,
              decoration: const InputDecoration(labelText: 'Alasan wajib')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Batal')),
            FilledButton(
                onPressed: () => Navigator.pop(context, controller.text.trim()),
                child: const Text('Buka ulang')),
          ],
        );
      },
    );
    if (reason == null || reason.length < 3 || !mounted) return;
    setState(() {
      stocktakeBusy = true;
      stocktakeError = null;
    });
    try {
      await ref
          .read(posApiClientProvider)
          .reopenMonthlyStocktake(stocktakeId: stocktakeId, reason: reason);
      await refreshStocktake();
    } catch (exception) {
      if (mounted) {
        setState(() => stocktakeError =
            exception is DioException && exception.response?.data is Map
                ? ((exception.response!.data as Map)['message']?.toString() ??
                    'Gagal membuka ulang opname.')
                : 'Gagal membuka ulang opname.');
      }
    } finally {
      if (mounted) setState(() => stocktakeBusy = false);
    }
  }

  String rupiah(Object? value) => 'Rp ${quantity(value).replaceAll('.', '.')}';

  Widget stocktakeSection() {
    final ownerMode = _ownerModeActive(ref.watch(posSessionProvider));
    final current = stocktakes
        .where((row) =>
            row['periodKey'] == selectedPeriod && row['status'] != 'SUPERSEDED')
        .firstOrNull;
    final lines = current?['lines'] is List
        ? (current!['lines'] as List)
            .whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row))
            .toList()
        : <Map<String, dynamic>>[];
    final summary = current?['summary'] as Map?;
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: BorderSide(color: AppPalette.line)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Opname & biaya bulanan',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: TextFormField(
              key: const ValueKey('stocktake-period'),
              initialValue: selectedPeriod,
              decoration: const InputDecoration(labelText: 'Periode (YYYY-MM)'),
              onFieldSubmitted: (value) {
                if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(value)) return;

                setState(() {
                  selectedPeriod = value;
                  stocktakes = const [];
                  cogsReport = null;
                });
                refreshStocktake();
              },
            )),
            const SizedBox(width: 8),
            if (canManage && current == null)
              OutlinedButton(
                  onPressed: stocktakeBusy ? null : createStocktake,
                  child: const Text('Buat draft')),
          ]),
          if (stocktakeError != null) ...[
            const SizedBox(height: 6),
            Text(stocktakeError!,
                style: const TextStyle(color: AppPalette.danger, fontSize: 12)),
            TextButton(
                onPressed: stocktakeBusy ? null : refreshStocktake,
                child: const Text('Coba lagi')),
          ],
          if (stocktakeBusy) const LinearProgressIndicator(minHeight: 2),
          if (current == null && !stocktakeBusy)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text('Belum ada draft atau penutupan untuk periode ini.',
                  style: TextStyle(fontSize: 12, color: AppPalette.inkFaint)),
            ),
          if (current != null) ...[
            const SizedBox(height: 8),
            Text(
                '${current['status']} · Revisi ${current['revision']} · ${summary?['counted'] ?? 0}/${summary?['itemCount'] ?? lines.length} bahan dihitung'),
            for (final line in lines)
              _stocktakeLine(current['id'] as String, line,
                  current['status'] == 'DRAFT' && canManage),
            if (current['status'] == 'DRAFT' && ownerMode)
              Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: stocktakeBusy ||
                            ((summary?['uncounted'] as num?) ?? 0) > 0
                        ? null
                        : () => approveStocktake(current['id'] as String),
                    child: const Text('Setujui & posting'),
                  )),
            if (current['status'] == 'APPROVED' && ownerMode)
              Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: stocktakeBusy
                        ? null
                        : () => reopenStocktake(current['id'] as String),
                    child: const Text('Buka ulang dengan alasan'),
                  )),
          ],
          if (stocktakes.any((row) =>
                  row['periodKey'] == selectedPeriod &&
                  row['status'] == 'APPROVED') &&
              cogsReport == null &&
              !stocktakeBusy)
            TextButton.icon(
                onPressed: refreshStocktake,
                icon: const Icon(Icons.refresh),
                label: const Text('Muat ulang laporan biaya')),
          if (cogsReport != null) _cogsSummary(cogsReport!),
        ]),
      ),
    );
  }

  Widget _stocktakeLine(
      String stocktakeId, Map<String, dynamic> line, bool editable) {
    final count = line['physicalQuantity'];
    final book = number(line['bookQuantity']);
    final variance = count == null ? null : number(count) - book;
    return ListTile(
      key: ValueKey('stocktake-line-${line['inventoryItemId']}'),
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(line['itemNameSnapshot']?.toString() ?? 'Bahan'),
      subtitle: Text(
          'Tercatat ${quantity(book)} ${unitLabel(line['baseUnitSnapshot'])}${variance == null ? ' · Belum dihitung' : ' · Selisih ${variance > 0 ? '+' : ''}${quantity(variance)}'}'),
      trailing: editable
          ? TextButton(
              onPressed:
                  stocktakeBusy ? null : () => updateCount(stocktakeId, line),
              child: Text(count == null ? 'Hitung' : quantity(count)),
            )
          : count == null
              ? null
              : Text(quantity(count)),
    );
  }

  Widget _cogsSummary(Map<String, dynamic> report) {
    final totals = report['totals'] as Map? ?? const {};
    final coverage = report['coverage'] as Map? ?? const {};
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Divider(),
        Text('Biaya bahan ${report['periodKey'] ?? ''}',
            style: const TextStyle(fontWeight: FontWeight.w800)),
        Text(
            'Stok awal ${totals['openingValue'] == null ? 'belum tersedia (perlu data awal)' : rupiah(totals['openingValue'])}'),
        Text('Penerimaan ${rupiah(totals['receiptsValue'])}'),
        Text('Stok akhir ${rupiah(totals['closingValue'])}'),
        Text(
            'Biaya bahan aktual ${totals['cogsActual'] == null ? 'belum final — biaya/stok awal belum lengkap' : rupiah(totals['cogsActual'])}'),
        Text(
            'Estimasi harga pokok ${rupiah(totals['theoreticalHpp'])} · tercatat ${coverage['hppLines'] ?? 0} dari ${coverage['salesLines'] ?? 0} baris'),
        Text(report['note']?.toString() ?? '',
            style: const TextStyle(fontSize: 10, color: AppPalette.inkFaint)),
      ]),
    );
  }

  Future<void> selectDateRange() async {
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final start = from ?? today.subtract(const Duration(days: 6));
    final end = to?.subtract(const Duration(days: 1)) ?? today;
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(today.year, today.month, today.day),
      initialDateRange: DateTimeRange(start: start, end: end),
      helpText: 'Filter riwayat stok',
      saveText: 'Terapkan',
    );
    if (selected == null || !mounted) return;
    setState(() {
      from = DateTime.utc(
        selected.start.year,
        selected.start.month,
        selected.start.day,
      );
      to = DateTime.utc(
        selected.end.year,
        selected.end.month,
        selected.end.day,
      ).add(const Duration(days: 1));
    });
    await refresh(includeMovements: true);
  }

  String dateLabel(DateTime? date) => date == null
      ? ''
      : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  Widget loadingOrError({required Widget child}) {
    final session = ref.watch(posSessionProvider);
    if (session == null) {
      return _reportMessage(Icons.cloud_off_outlined,
          'Masuk ke akun untuk melihat laporan stok.');
    }
    if (error != null && items.isEmpty) {
      return Column(children: [
        _reportMessage(Icons.cloud_off_outlined, error!),
        TextButton.icon(
          onPressed: busy ? null : () => refresh(includeMovements: true),
          icon: const Icon(Icons.refresh),
          label: const Text('Coba lagi'),
        ),
      ]);
    }
    if (loading && items.isEmpty) return const _InventoryReportSkeleton();
    return LayoutBuilder(builder: (context, constraints) {
      final status = <Widget>[
        if (error != null) _reportMessage(Icons.cloud_off_outlined, error!),
        if (busy) const LinearProgressIndicator(minHeight: 2),
      ];
      if (!constraints.hasBoundedHeight) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [...status, child],
        );
      }
      return Column(
        children: [...status, Expanded(child: child)],
      );
    });
  }

  Widget _reportMessage(IconData icon, String message) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppPalette.surfaceSoft,
          borderRadius: BorderRadius.zero,
        ),
        child: Row(children: [
          Icon(icon, color: AppPalette.inkFaint),
          const SizedBox(width: 10),
          Expanded(child: Text(message, style: const TextStyle(fontSize: 12))),
        ]),
      );
}

class _InventoryReportSkeleton extends StatelessWidget {
  const _InventoryReportSkeleton();

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Memuat data stok',
        liveRegion: true,
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _SkeletonBlock(width: 170, height: 20),
                const SizedBox(height: 8),
                const _SkeletonBlock(width: 235, height: 12),
                const SizedBox(height: 18),
                for (var index = 0; index < 4; index++) ...[
                  const _SkeletonBlock(width: double.infinity, height: 104),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
        ),
      );
}

class _SkeletonBlock extends StatelessWidget {
  const _SkeletonBlock({required this.width, required this.height});
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: width,
          height: height,
          decoration: const BoxDecoration(color: AppPalette.surfaceSoft),
        ),
      );
}

class _InventoryStockReportTabState
    extends ConsumerState<InventoryStockReportTab>
    with _InventoryReportState<InventoryStockReportTab> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => refresh(includeMovements: true));
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
        child: loadingOrError(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Expanded(
                    child: Text('Stok bahan baku',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800)),
                  ),
                  Text('${items.length} bahan',
                      style: const TextStyle(
                          fontSize: 11, color: AppPalette.inkFaint)),
                ]),
                const SizedBox(height: 4),
                const Text('Jumlah dihitung dari isi kemasan yang diatur.',
                    style: TextStyle(fontSize: 11, color: AppPalette.inkFaint)),
                if (_ownerModeActive(ref.watch(posSessionProvider))) ...[
                  const SizedBox(height: 12),
                  _restockSection(),
                ],
                const SizedBox(height: 12),
                if (items.isEmpty)
                  _reportMessage(Icons.inventory_2_outlined,
                      'Belum ada bahan baku di outlet ini.'),
                for (final item in items) _stockCard(item),
                const SizedBox(height: 18),
                stocktakeSection(),
                const SizedBox(height: 16),
                _buildStockHistory(),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => context.go('/inventory'),
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: const Text('Kelola bahan & resep'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _restockSection() {
    final suggestions = (restockReport?['suggestions'] as List? ?? const [])
        .cast<Map>()
        .where((row) => number(row['suggestedQuantity']) > 0)
        .toList(growable: false);
    final totalCost = suggestions.fold<double>(
      0,
      (sum, row) => sum + number(row['estimatedCost']),
    );
    return Card(
      key: const ValueKey('restock-section'),
      margin: const EdgeInsets.only(bottom: 9),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: const BorderSide(color: AppPalette.line),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Expanded(
                  child: Text('Rekomendasi restock',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.2)),
                ),
                if (suggestions.isNotEmpty)
                  Text('${suggestions.length} bahan',
                      style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: AppPalette.inkFaint)),
              ],
            ),
            const SizedBox(height: 3),
            const Text(
                'Target 30 hari pemakaian · saran saja, tidak membuat pembelian.',
                style: TextStyle(
                    fontSize: 10, height: 1.35, color: AppPalette.inkFaint)),
            const SizedBox(height: 12),
            if (restockReport == null)
              const Text('Saran restock belum dapat dimuat.',
                  style: TextStyle(fontSize: 11, color: AppPalette.inkFaint))
            else if (suggestions.isEmpty)
              const Text('Tidak ada bahan yang perlu di-restock.',
                  style: TextStyle(fontSize: 11, color: AppPalette.inkFaint))
            else ...[
              for (final row in suggestions) _restockRow(row),
              Container(
                  height: 1, width: double.infinity, color: AppPalette.line),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Expanded(
                    child: Text('Estimasi total belanja',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800)),
                  ),
                  Text(
                    formatRupiah(totalCost.round()),
                    key: const ValueKey('restock-total-cost'),
                    style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.2,
                        fontFeatures: [FontFeature.tabularFigures()]),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _restockRow(Map row) {
    final urgent = row['status']?.toString() == 'URGENT';
    final coverDays = row['coverDays'];
    final cover = coverDays == null
        ? ''
        : ' · cukup ${number(coverDays).toStringAsFixed(1).replaceAll('.', ',')} hari';
    return Padding(
      key: ValueKey('restock-row-${row['code']}'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 3,
            height: 34,
            margin: const EdgeInsets.only(right: 10),
            color: urgent ? AppPalette.warning : AppPalette.blue,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(
                    child: Text(row['name']?.toString() ?? 'Bahan',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 6),
                  Text(urgent ? 'MENDESAK' : 'BELI ULANG',
                      style: TextStyle(
                          fontSize: 9,
                          letterSpacing: .6,
                          fontWeight: FontWeight.w800,
                          color:
                              urgent ? AppPalette.warning : AppPalette.blue)),
                ]),
                const SizedBox(height: 2),
                Text(
                  'Beli ${quantity(row['suggestedQuantity'])} ${unitLabel(row['baseUnit'])}$cover',
                  style:
                      const TextStyle(fontSize: 11, color: AppPalette.inkSoft),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(formatRupiah(number(row['estimatedCost']).round()),
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()])),
        ],
      ),
    );
  }

  Widget _stockCard(Map<String, dynamic> item) {
    final onHand = number(item['onHand']);
    final reorderLevel = number(item['reorderLevel']);
    final low =
        item['isActive'] == true && reorderLevel > 0 && onHand <= reorderLevel;
    final depleted = onHand <= 0;
    final packageQuantity = number(item['packageQuantity']);
    final packageLabel = item['packageLabel']?.toString().trim() ?? '';
    final baseUnit = unitLabel(item['baseUnit']);
    final packageSummary = packageQuantity > 0 && packageLabel.isNotEmpty
        ? _packageSummary(onHand, packageQuantity, packageLabel, baseUnit)
        : '${quantity(onHand)} $baseUnit';
    final status = !item.containsKey('isActive') || item['isActive'] != true
        ? 'NONAKTIF'
        : depleted
            ? 'HABIS'
            : low
                ? 'SEGERA RESTOCK'
                : 'STOK TERSEDIA';
    final color = depleted || low
        ? AppPalette.warning
        : item['isActive'] == true
            ? AppPalette.success
            : AppPalette.inkFaint;
    final canConfigure = canManage && item['isActive'] == true;
    return Card(
      key: ValueKey('stock-report-${item['id']}'),
      margin: const EdgeInsets.only(bottom: 9),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: const BorderSide(color: AppPalette.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item['name']?.toString() ?? 'Bahan',
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w800)),
                    if ((item['category'] as String?)?.trim().isNotEmpty ==
                        true)
                      Text(item['category'] as String,
                          style: const TextStyle(
                              fontSize: 10, color: AppPalette.inkFaint)),
                  ]),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: depleted || low
                    ? AppPalette.warningBg
                    : AppPalette.successBg,
                borderRadius: BorderRadius.zero,
              ),
              child: Text(status,
                  style: TextStyle(
                      color: color, fontSize: 9, fontWeight: FontWeight.w800)),
            ),
          ]),
          const SizedBox(height: 11),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: depleted || low
                  ? AppPalette.warningBg
                  : AppPalette.surfaceSoft,
              borderRadius: BorderRadius.zero,
            ),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('STOK TERSISA',
                  style: TextStyle(
                      fontSize: 9,
                      letterSpacing: .7,
                      color: AppPalette.inkFaint,
                      fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              Text(packageSummary,
                  key: ValueKey('stock-quantity-${item['id']}'),
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: depleted || low
                          ? AppPalette.warning
                          : AppPalette.ink)),
              if (packageQuantity > 0 && packageLabel.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                    '${quantity(onHand)} $baseUnit total · 1 $packageLabel = ${quantity(packageQuantity)} $baseUnit',
                    style: const TextStyle(
                        fontSize: 10, color: AppPalette.inkFaint)),
              ],
              if (reorderLevel > 0) ...[
                const SizedBox(height: 3),
                Text('Batas restock ${quantity(reorderLevel)} $baseUnit',
                    style: const TextStyle(
                        fontSize: 10, color: AppPalette.inkSoft)),
              ],
            ]),
          ),
          if (canConfigure) ...[
            const SizedBox(height: 5),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: ValueKey('stock-package-edit-${item['id']}'),
                onPressed: () => _editPackage(item),
                icon: const Icon(Icons.inventory_2_outlined, size: 15),
                label:
                    const Text('Atur kemasan', style: TextStyle(fontSize: 10)),
              ),
            ),
          ],
        ]),
      ),
    );
  }

  String _packageSummary(
      double stock, double packageQuantity, String packageLabel, String unit) {
    final stockMilliunits = (stock * 1000).round();
    final packageMilliunits = (packageQuantity * 1000).round();
    final packageCount = stockMilliunits ~/ packageMilliunits;
    final remainderMilliunits = stockMilliunits % packageMilliunits;
    final roundedRemainder = remainderMilliunits / 1000;
    final packageText = '$packageCount $packageLabel';
    if (roundedRemainder <= 0) return packageText;
    return '$packageText + ${quantity(roundedRemainder)} $unit';
  }

  Future<void> _editPackage(Map<String, dynamic> item) async {
    final result = await showDialog<({String? label, double? quantity})>(
      context: context,
      builder: (_) => _PackageSettingsDialog(item: item),
    );
    if (result == null || !mounted) return;
    final id = item['id'] as String;
    final api = ref.read(posApiClientProvider);
    await api.updateInventoryItem(id, {
      'packageLabel': result.label,
      'packageQuantity': result.quantity,
    });
    await refresh();
  }

  Widget _buildStockHistory() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.history_rounded,
                size: 17, color: AppPalette.roast),
            const SizedBox(width: 7),
            const Expanded(
              child: Text('Pemakaian & riwayat stok',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            Text('${movements.length} catatan',
                style:
                    const TextStyle(fontSize: 10, color: AppPalette.inkFaint)),
          ]),
          const SizedBox(height: 4),
          const Text(
            'Untuk stok yang dipakai resep, nama menu dan bahan aktual ditampilkan bersama. Waktu ditulis dalam UTC.',
            style: TextStyle(fontSize: 11, color: AppPalette.inkFaint),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 7, runSpacing: 5, children: [
            SizedBox(
              width: 140,
              child: DropdownButton<String?>(
                key: const ValueKey('report-stock-item-filter'),
                isExpanded: true,
                value: selectedItemId,
                hint: const Text('Semua bahan'),
                items: [
                  const DropdownMenuItem<String?>(
                      value: null, child: Text('Semua bahan')),
                  for (final item in items)
                    DropdownMenuItem<String?>(
                      value: item['id'] as String,
                      child: Text(item['name']?.toString() ?? 'Bahan'),
                    ),
                ],
                onChanged: busy
                    ? null
                    : (value) async {
                        setState(() => selectedItemId = value);
                        await refresh(includeMovements: true);
                      },
              ),
            ),
            OutlinedButton.icon(
              onPressed: busy ? null : selectDateRange,
              icon: const Icon(Icons.calendar_today_outlined, size: 15),
              label: Text(from == null
                  ? 'Pilih tanggal'
                  : '${dateLabel(from)} – ${dateLabel(to!.subtract(const Duration(days: 1)))}'),
            ),
            if (selectedItemId != null || from != null)
              TextButton(
                onPressed: busy
                    ? null
                    : () async {
                        setState(() {
                          selectedItemId = null;
                          from = null;
                          to = null;
                        });
                        await refresh(includeMovements: true);
                      },
                child: const Text('Hapus filter'),
              ),
          ]),
          const SizedBox(height: 8),
          if (busy) const LinearProgressIndicator(minHeight: 2),
          if (movements.isEmpty && !busy)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Belum ada pergerakan stok pada filter ini.',
                style:
                    const TextStyle(fontSize: 12, color: AppPalette.inkFaint),
              ),
            ),
          for (final movement in movements) _movementCard(movement),
          if (movements.length >= 500)
            const Text('500 pergerakan terbaru ditampilkan.',
                style: TextStyle(fontSize: 10, color: AppPalette.inkFaint)),
        ],
      );

  Widget _movementCard(Map<String, dynamic> movement) {
    final item = movement['inventoryItem'] as Map?;
    final delta = number(movement['quantityDelta']);
    final kind = movement['kind'];
    final label = switch (kind) {
      'RECEIPT' => 'Stok masuk',
      'SALE_CONSUMPTION' => 'Pemakaian penjualan',
      'ADJUSTMENT' => delta < 0 ? 'Stok keluar / koreksi' : 'Penyesuaian stok',
      'WASTE' => 'Stok dibuang / kedaluwarsa',
      _ => kind?.toString() ?? 'Pergerakan stok',
    };
    final date = DateTime.tryParse(movement['createdAt']?.toString() ?? '')
        ?.toUtc()
        .toIso8601String();
    final orderLine = movement['orderLine'] as Map?;
    final menuName = orderLine?['name']?.toString();
    final hasLinkedMenu = kind == 'SALE_CONSUMPTION' &&
        orderLine != null &&
        (menuName?.isNotEmpty ?? false);
    final recipeSnapshot = orderLine?['recipeSnapshot'];
    final recipeIngredients = recipeSnapshot is List
        ? recipeSnapshot
            .whereType<Map>()
            .map((line) =>
                '${line['name'] ?? line['code'] ?? 'Bahan'} · ${quantity(line['quantity'])} ${unitLabel(line['baseUnit'])}')
            .join('、 ')
        : '';
    final currentIngredientName = item?['name']?.toString();
    final actualIngredientInRecipe = recipeSnapshot is List &&
        recipeSnapshot.whereType<Map>().any((line) =>
            (line['inventoryItemId'] != null &&
                line['inventoryItemId'] == movement['inventoryItemId']) ||
            (line['code'] != null && line['code'] == item?['code']));
    final menuQuantity = number(orderLine?['quantity']);
    final actualUsagePerMenu =
        menuQuantity > 0 ? delta.abs() / menuQuantity : 0.0;
    final timestamp = date == null ? 'Waktu tidak tersedia' : '$date UTC';
    final reason = movement['reason']?.toString();
    return Card(
      key: ValueKey('stock-movement-${movement['id']}'),
      margin: const EdgeInsets.only(bottom: 7),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: const BorderSide(color: AppPalette.line),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              kind == 'RECEIPT'
                  ? Icons.add_circle_outline
                  : kind == 'SALE_CONSUMPTION'
                      ? Icons.local_cafe_outlined
                      : kind == 'WASTE'
                          ? Icons.delete_outline_rounded
                          : Icons.tune,
              color: AppPalette.roast,
              size: 19,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: const TextStyle(
                          fontSize: 11, color: AppPalette.inkFaint)),
                  if (hasLinkedMenu)
                    Text('Menu/resep: $menuName',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w800)),
                  Text(
                    'Bahan keluar: ${currentIngredientName ?? 'Tidak diketahui'} · ${quantity(delta.abs())} ${unitLabel(item?['baseUnit'])}',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  if (hasLinkedMenu)
                    Text(
                      actualIngredientInRecipe
                          ? 'Terpakai per menu: ${quantity(actualUsagePerMenu)} ${unitLabel(item?['baseUnit'])} × ${quantity(menuQuantity)} menu'
                          : 'Bahan ini tidak ada di resep saat transaksi; cek riwayat resep.',
                      style: const TextStyle(
                          fontSize: 10, color: AppPalette.inkSoft),
                    ),
                  if (kind == 'SALE_CONSUMPTION' && !hasLinkedMenu)
                    const Text('Transaksi lama tidak terhubung ke nama menu.',
                        style: TextStyle(
                            fontSize: 10, color: AppPalette.inkFaint)),
                  if (hasLinkedMenu && recipeIngredients.isNotEmpty)
                    Text('Komposisi resep: $recipeIngredients',
                        style: const TextStyle(
                            fontSize: 10, color: AppPalette.inkSoft)),
                  Text(
                    '$timestamp${reason == null ? '' : ' · $reason'}',
                    style: const TextStyle(
                        fontSize: 9, color: AppPalette.inkFaint),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${delta > 0 ? '+' : ''}${quantity(delta)} ${unitLabel(item?['baseUnit'])}',
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: delta < 0 ? AppPalette.danger : AppPalette.success),
            ),
          ],
        ),
      ),
    );
  }
}

class _PackageSettingsDialog extends StatefulWidget {
  const _PackageSettingsDialog({required this.item});

  final Map<String, dynamic> item;

  @override
  State<_PackageSettingsDialog> createState() => _PackageSettingsDialogState();
}

class _PackageSettingsDialogState extends State<_PackageSettingsDialog> {
  late final TextEditingController _label;
  late final TextEditingController _quantity;
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _label = TextEditingController(
        text: widget.item['packageLabel']?.toString() ?? 'box');
    _quantity = TextEditingController(
        text: widget.item['packageQuantity']?.toString() ?? '');
  }

  @override
  void dispose() {
    _label.dispose();
    _quantity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final unit = switch (widget.item['baseUnit']) {
      'GRAM' => 'g',
      'MILLILITER' => 'ml',
      'EACH' => 'pcs',
      _ => '',
    };
    return AlertDialog(
      title: Text('Kemasan · ${widget.item['name']}'),
      content: Form(
        key: _formKey,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextFormField(
            key: const ValueKey('report-package-label'),
            controller: _label,
            maxLength: 40,
            decoration: const InputDecoration(labelText: 'Nama kemasan'),
            validator: (value) {
              final labelSet = (value ?? '').trim().isNotEmpty;
              final quantitySet = _quantity.text.trim().isNotEmpty;
              return labelSet == quantitySet
                  ? null
                  : 'Isi keduanya atau kosongkan keduanya';
            },
          ),
          TextFormField(
            key: const ValueKey('report-package-quantity'),
            controller: _quantity,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,3}')),
            ],
            decoration: InputDecoration(
              labelText: 'Isi per kemasan',
              suffixText: unit,
            ),
            validator: (value) {
              final text = (value ?? '').trim();
              final labelSet = _label.text.trim().isNotEmpty;
              if (labelSet != text.isNotEmpty) {
                return 'Isi keduanya atau kosongkan keduanya';
              }
              if (text.isEmpty) return null;
              final amount = double.tryParse(text);
              if (amount == null || amount <= 0 || amount > 100000000) {
                return 'Isi harus lebih dari nol';
              }
              if (widget.item['baseUnit'] == 'EACH' &&
                  amount != amount.roundToDouble()) {
                return 'Isi pcs harus bilangan bulat';
              }
              return null;
            },
          ),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal')),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop(context, (
              label: _label.text.trim().isEmpty ? null : _label.text.trim(),
              quantity: _quantity.text.trim().isEmpty
                  ? null
                  : double.parse(_quantity.text.trim()),
            ));
          },
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
