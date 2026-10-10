import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/app_theme.dart';
import 'pos_api_client.dart';
import 'pos_session.dart';

class InventoryStockReportTab extends ConsumerStatefulWidget {
  const InventoryStockReportTab({super.key});

  @override
  ConsumerState<InventoryStockReportTab> createState() =>
      _InventoryStockReportTabState();
}

mixin _InventoryReportState<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  bool busy = false;
  String? error;
  List<Map<String, dynamic>> items = const [];
  List<Map<String, dynamic>> movements = const [];
  String? selectedItemId;
  DateTime? from;
  DateTime? to;
  int requestRevision = 0;

  bool get canManage {
    final session = ref.read(posSessionProvider);
    return session != null &&
        const ['OWNER', 'BARISTA'].contains(session.role) &&
        !ref.read(posApiClientProvider).isOfflineSession;
  }

  double number(Object? value) => value is num
      ? value.toDouble()
      : double.tryParse(value?.toString() ?? '') ?? 0;

  String unitLabel(Object? unit) => switch (unit) {
        'GRAM' => 'g',
        'MILLILITER' => 'ml',
        'EACH' => 'pcs',
        _ => unit?.toString() ?? '',
      };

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
    if (session == null || api.isOfflineSession) {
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
      if (!mounted || revision != requestRevision) return;
      setState(() {
        items = loadedItems;
        movements = loadedMovements;
      });
    } catch (exception) {
      if (mounted && revision == requestRevision) {
        setState(() => error = exception is DioException
            ? 'Gagal memuat laporan. Periksa koneksi dan akses akun.'
            : 'Terjadi kesalahan saat memuat laporan.');
      }
    } finally {
      if (mounted && revision == requestRevision) {
        setState(() => busy = false);
      }
    }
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
    final api = ref.watch(posApiClientProvider);
    if (session == null || api.isOfflineSession) {
      return _reportMessage(Icons.cloud_off_outlined,
          'Hubungkan akun server untuk melihat laporan stok.');
    }
    if (error != null) {
      return _reportMessage(Icons.cloud_off_outlined, error!);
    }
    if (busy && items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return child;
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
                const SizedBox(height: 12),
                if (items.isEmpty)
                  _reportMessage(Icons.inventory_2_outlined,
                      'Belum ada bahan baku di outlet ini.'),
                for (final item in items) _stockCard(item),
                const SizedBox(height: 18),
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
                          : 'Bahan keluar tidak tercantum pada snapshot resep; cek riwayat resep.',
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
