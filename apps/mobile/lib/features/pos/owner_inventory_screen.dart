import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';

import '../../shared/app_theme.dart';
import '../../shared/skeleton.dart';
import 'inventory_cards.dart';
import 'inventory_format.dart';
import 'inventory_recipe_editor.dart';
import 'nutrition_label_parser.dart';
import 'nutrition_ocr_service.dart';
import 'pos_api_client.dart';
import 'pos_controller.dart';
import 'pos_models.dart';
import 'pos_session.dart';
import 'rnd_screen.dart';
import 'rupiah_input_formatter.dart';

class OwnerInventoryScreen extends ConsumerStatefulWidget {
  const OwnerInventoryScreen({super.key});

  @override
  ConsumerState<OwnerInventoryScreen> createState() =>
      _OwnerInventoryScreenState();
}

class _OwnerInventoryScreenState extends ConsumerState<OwnerInventoryScreen>
    with SingleTickerProviderStateMixin {
  bool _busy = false;
  late final TabController _tabController;
  String? _error;
  int _requestRevision = 0;
  List<Map<String, dynamic>> _items = const [];
  String? _selectedInventoryCategory;
  List<Map<String, dynamic>> _recipes = const [];
  List<Map<String, dynamic>> _brewBases = const [];
  String? _selectedRecipeCategory;
  List<Product> _menuItems = const [];
  List<Map<String, dynamic>> _discountPresets = const [];
  List<Map<String, dynamic>> _modifierGroups = const [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  bool get _canManageInventory {
    final session = ref.read(posSessionProvider);
    return session != null && const ['OWNER', 'BARISTA'].contains(session.role);
  }

  double _number(Object? value) => inventoryNumber(value);

  String? _inventoryFieldError(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map && data['message'] is String) {
        return data['message'] as String;
      }
      if (data is Map && data['message'] is List) {
        return (data['message'] as List).join(' · ');
      }
    }
    return null;
  }

  String _unitLabel(Object? unit) => inventoryUnitLabel(unit);

  String _quantity(Object? value) =>
      inventoryQuantity(value, fractionDigits: 3);

  double _recipeHpp(Map<String, dynamic> recipe) {
    final direct = (recipe['lines'] as List<dynamic>? ?? const []).fold<double>(
      0,
      (total, line) {
        if ((line['modifierId'] as String?)?.isNotEmpty == true) return total;
        final item = line['inventoryItem'] as Map<String, dynamic>?;
        if (item == null) return total;
        return total +
            _number(line['quantity']) * _number(item['averageUnitCost']);
      },
    );
    final components = (recipe['components'] as List<dynamic>? ?? const [])
        .fold<double>(0, (total, component) {
      final row = Map<String, dynamic>.from(component as Map);
      final child = row['recipe'] as Map<String, dynamic>? ?? const {};
      final childCost =
          (child['lines'] as List<dynamic>? ?? const []).fold<double>(
        0,
        (sum, line) {
          if ((line['modifierId'] as String?)?.isNotEmpty == true) return sum;
          final item =
              line['inventoryItem'] as Map<String, dynamic>? ?? const {};
          return sum +
              _number(line['quantity']) * _number(item['averageUnitCost']);
        },
      );
      return total + childCost * _number(row['quantity']);
    });
    return direct + components;
  }

  int _recipeMargin(Map<String, dynamic> recipe) =>
      _number(recipe['targetMarginPercent']).round();

  double _draftHpp(InventoryRecipeDraft draft) {
    var total = 0.0;
    for (final line in draft.lines) {
      if (line['modifierId'] != null) continue;
      final item = _items.firstWhere(
        (item) => item['id'] == line['inventoryItemId'],
        orElse: () => const {},
      );
      total += _number(item['averageUnitCost']) * _number(line['quantity']);
    }
    for (final component in draft.components) {
      final recipeId = component['recipeId'];
      final subrecipe =
          _recipes.where((recipe) => recipe['id'] == recipeId).firstOrNull;
      if (subrecipe != null) {
        total += _recipeHpp(subrecipe) * _number(component['quantity']);
      }
    }
    return total.roundToDouble();
  }

  String _modifierName(Map<String, dynamic> recipe, String modifierId) {
    for (final group
        in recipe['modifierGroups'] as List<dynamic>? ?? const []) {
      if (group is! Map) continue;
      for (final option in group['options'] as List<dynamic>? ?? const []) {
        if (option is Map && option['id'] == modifierId) {
          return option['name']?.toString() ?? modifierId;
        }
      }
    }
    return modifierId;
  }

  String? _categoryOf(Map<String, dynamic> item) {
    final category = item['category'];
    if (category is! String || category.trim().isEmpty) return null;
    return category.trim();
  }

  String _normalizedInventoryCategory(Map<String, dynamic> item) =>
      (_categoryOf(item) ?? 'Lainnya')
          .split(RegExp(r'\s+'))
          .where((part) => part.isNotEmpty)
          .join(' ')
          .toLowerCase();

  Map<String, String> _inventoryCategoryLabels() {
    final categories = <String, String>{};
    for (final item in _items) {
      final label = _categoryOf(item);
      final display = label == null
          ? 'Lainnya'
          : label
              .split(RegExp(r'\s+'))
              .where((part) => part.isNotEmpty)
              .join(' ');
      categories.putIfAbsent(
        _normalizedInventoryCategory(item),
        () => display,
      );
    }
    final entries = categories.entries.toList()
      ..sort((left, right) =>
          left.value.toLowerCase().compareTo(right.value.toLowerCase()));
    return Map.fromEntries(entries);
  }

  String _normalizedRecipeCategory(Map<String, dynamic> recipe) =>
      (_categoryOf(recipe) ?? 'Lainnya')
          .split(RegExp(r'\s+'))
          .where((part) => part.isNotEmpty)
          .join(' ')
          .toLowerCase();

  Map<String, String> _recipeCategoryLabels() {
    final categories = <String, String>{};
    for (final recipe in _recipes) {
      final label = _categoryOf(recipe);
      final display = label == null
          ? 'Lainnya'
          : label
              .split(RegExp(r'\s+'))
              .where((part) => part.isNotEmpty)
              .join(' ');
      categories.putIfAbsent(_normalizedRecipeCategory(recipe), () => display);
    }
    final entries = categories.entries.toList()
      ..sort((left, right) =>
          left.value.toLowerCase().compareTo(right.value.toLowerCase()));
    return Map.fromEntries(entries);
  }

  String? _nutritionSummary(Object? value) {
    if (value is! Map) return null;
    final parts = <String>[];
    final serving = value['takaranSaji'];
    if (serving is String && serving.trim().isNotEmpty) {
      parts.add('per ${serving.trim()}');
    }
    for (final entry in value.entries) {
      if (entry.value is! String) continue;
      final text = (entry.value as String).trim();
      if (text.isEmpty) continue;
      final label = entry.key.toString();
      if (label == 'takaranSaji') continue;
      final title = switch (label) {
        'karbohidrat' => 'Karbohidrat',
        'sodium' => 'Sodium',
        'lemakJenuh' => 'Lemak jenuh',
        _ =>
          label.isEmpty ? label : label[0].toUpperCase() + label.substring(1),
      };
      parts.add('$title $text');
      if (parts.length == 4) break;
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    final revision = ++_requestRevision;
    final session = ref.read(posSessionProvider);
    final api = ref.read(posApiClientProvider);
    if (session == null || !const ['OWNER', 'BARISTA'].contains(session.role)) {
      if (mounted) {
        setState(() =>
            _error = 'Inventory hanya tersedia setelah masuk ke akun.');
      }
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final values = await Future.wait([
        api.fetchInventoryItems(),
        api.fetchInventoryRecipes(),
        api.fetchMenu(),
        api.fetchDiscountPresets(),
        api.fetchModifierGroups().catchError(
              (_) => <Map<String, dynamic>>[],
            ),
        api.listBrewBases().catchError(
              (_) => <Map<String, dynamic>>[],
            ),
      ]);
      if (!mounted || revision != _requestRevision) return;
      setState(() {
        _items = values[0] as List<Map<String, dynamic>>;
        final categoryKeys = _inventoryCategoryLabels().keys.toSet();
        if (_selectedInventoryCategory != null &&
            !categoryKeys.contains(_selectedInventoryCategory)) {
          _selectedInventoryCategory = null;
        }
        _recipes = values[1] as List<Map<String, dynamic>>;
        final recipeCategoryKeys = _recipeCategoryLabels().keys.toSet();
        if (_selectedRecipeCategory != null &&
            !recipeCategoryKeys.contains(_selectedRecipeCategory)) {
          _selectedRecipeCategory = null;
        }
        _menuItems = values[2] as List<Product>;
        _discountPresets = values[3] as List<Map<String, dynamic>>;
        _modifierGroups = values[4] as List<Map<String, dynamic>>;
        _brewBases = values[5] as List<Map<String, dynamic>>;
      });
    } catch (error) {
      if (mounted && revision == _requestRevision) {
        setState(() => _error = _inventoryFieldError(error) ?? _message(error));
      }
    } finally {
      if (mounted && revision == _requestRevision) {
        setState(() => _busy = false);
      }
    }
  }

  String _message(Object error) => error is Exception
      ? 'Tidak dapat memuat data. Periksa koneksi dan akses akun.'
      : 'Terjadi kesalahan saat memuat data.';

  Future<void> _run(
    Future<void> Function() operation, {
    bool refreshMenu = false,
  }) async {
    final session = ref.read(posSessionProvider);
    if (_busy ||
        session == null ||
        !const ['OWNER', 'BARISTA'].contains(session.role)) {
      return;
    }
    final revision = ++_requestRevision;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await operation();
      if (refreshMenu && ref.exists(posControllerProvider)) {
        await ref.read(posControllerProvider.notifier).refreshMenu();
      }
      await _refresh();
    } catch (error) {
      if (mounted && revision == _requestRevision) {
        setState(() => _error = _inventoryFieldError(error) ?? _message(error));
      }
    } finally {
      if (mounted && revision == _requestRevision) {
        setState(() => _busy = false);
      }
    }
  }

  /// Mode RnD hanya terbuka lewat PIN Owner, supaya tidak semua orang bisa
  /// membuat atau menyetujui menu baru.
  Future<void> _openRnd() async {
    final session = ref.read(posSessionProvider);
    if (session == null) return;
    final ownerMode = session.ownerModeExpiresAt;
    final unlocked = session.role == 'OWNER' &&
        ownerMode != null &&
        ownerMode.isAfter(DateTime.now());
    if (!unlocked) {
      if (session.accountRole != 'OWNER') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Mode RnD hanya bisa dibuka dari akun Owner.'),
          ),
        );
        return;
      }
      final pin = await showDialog<String>(
        context: context,
        builder: (_) => const _RndPinDialog(),
      );
      if (pin == null || pin.isEmpty || !mounted) return;
      try {
        final result = await ref.read(posApiClientProvider).unlockOwnerMode(pin);
        if (!mounted) return;
        ref.read(posSessionProvider.notifier).setOwnerMode(result);
        if (ref.exists(posControllerProvider)) {
          await ref.read(posControllerProvider.notifier).refreshMenu();
        }
      } on DioException catch (error) {
        if (!mounted) return;
        final status = error.response?.statusCode;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              status == 429
                  ? 'Terlalu banyak percobaan. Coba lagi nanti.'
                  : status == 401
                      ? 'PIN Owner salah.'
                      : 'Tidak dapat membuka Mode RnD. Periksa koneksi.',
            ),
          ),
        );
        return;
      }
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const RndScreen()),
    );
  }

  Future<void> _addInventoryItem({bool beanMode = false}) async {
    final draft = await showDialog<_NewInventoryItem>(
      context: context,
      builder: (_) => _InventoryItemDialog(
        readLabelLines: ref.read(nutritionLabelReaderProvider),
        beanMode: beanMode,
      ),
    );
    if (draft == null || !mounted) return;
    await _run(() async {
      final api = ref.read(posApiClientProvider);
      final created = await api.createInventoryItem(
        name: draft.name,
        baseUnit: draft.baseUnit,
        reorderLevel: 0,
        packageLabel: draft.packageLabel!,
        packageQuantity: draft.packageQuantity!,
        openedShelfLifeDays: draft.openedShelfLifeDays,
        type: draft.type,
        initialPackageCount: draft.initialPackageCount,
        initialPackageCost: draft.initialPackageCost,
        category: draft.category,
        nutrition: draft.nutrition.isEmpty ? null : draft.nutrition,
        nutritionSource: draft.nutritionSource,
        beanSpecies: draft.beanSpecies,
        roastLevel: draft.roastLevel,
        process: draft.process,
        altitudeMaslMin: draft.altitudeMaslMin,
        altitudeMaslMax: draft.altitudeMaslMax,
      );
      // Opening quantity, average cost, and its first stock-movement record
      // are created together by the API request.
      if (created['id'] == null) {
        throw StateError('Bahan baru tidak tersimpan. Coba lagi.');
      }
    });
  }

  static bool _hasBeanValue(Object? raw) =>
      raw != null && raw.toString().trim().isNotEmpty;

  /// Kategori berawalan Kopi, misalnya Kopi Premium, dihitung sebagai biji.
  static bool _hasBeanCategory(Object? raw) =>
      raw?.toString().trim().toLowerCase().startsWith('kopi') ?? false;

  /// Bahan dengan data profil biji atau kategori berawalan Kopi dibuka memakai
  /// form biji kopi, supaya profil biji tetap bisa diisi pada bahan lama.
  bool _isBeanItem(Map<String, dynamic> item) =>
      _hasBeanValue(item['beanSpecies']) ||
      _hasBeanValue(item['roastLevel']) ||
      _hasBeanValue(item['process']) ||
      item['altitudeMaslMin'] != null ||
      item['altitudeMaslMax'] != null ||
      _hasBeanCategory(item['category']);

  Future<void> _editInventoryItem(Map<String, dynamic> item) async {
    if (!_canManageInventory) return;
    final draft = await showDialog<_NewInventoryItem>(
      context: context,
      builder: (_) => _InventoryItemDialog(
        item: item,
        readLabelLines: ref.read(nutritionLabelReaderProvider),
        beanMode: _isBeanItem(item),
      ),
    );
    if (draft == null || !mounted) return;
    await _run(() async {
      final changes = <String, Object?>{
        'name': draft.name,
        'baseUnit': draft.baseUnit,
        'category': draft.category,
        'type': draft.type,
        if (draft.type == 'PACKAGING' && item['openedShelfLifeDays'] == null)
          'packageLabel': draft.packageLabel,
        if (item['openedShelfLifeDays'] == null) ...{
          'packageLabel': draft.packageLabel,
          'packageQuantity': draft.packageQuantity,
          'openedShelfLifeDays': draft.openedShelfLifeDays,
        },
        if (draft.clearNutrition)
          'clearNutrition': true
        else if (draft.nutrition.isNotEmpty)
          'nutrition': draft.nutrition,
        if (!draft.clearNutrition && draft.nutritionSource != null)
          'nutritionSource': draft.nutritionSource,
        'beanSpecies': draft.beanSpecies,
        'roastLevel': draft.roastLevel,
        'process': draft.process,
        'altitudeMaslMin': draft.altitudeMaslMin,
        'altitudeMaslMax': draft.altitudeMaslMax,
      };
      await ref.read(posApiClientProvider).updateInventoryItem(
            item['id'] as String,
            changes,
          );
    });
  }

  Future<void> _archiveInventoryItem(Map<String, dynamic> item) async {
    if (!_canManageInventory || item['isActive'] != true) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Arsipkan bahan baku?'),
        content: Text(
          '“${item['name']}” akan dinonaktifkan dan disembunyikan dari pemakaian baru. Riwayat tetap disimpan. Stok harus habis, bahan tidak boleh dipakai di resep, dan tidak boleh ada paket terbuka atau tersegel.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const ValueKey('inventory-archive-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Arsipkan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(() async {
      await ref.read(posApiClientProvider).archiveInventoryItem(
            item['id'] as String,
          );
    });
  }

  Future<void> _deleteInventoryItem(Map<String, dynamic> item) async {
    if (!_canManageInventory) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus bahan baku?'),
        content: Text(
          '“${item['name']}” akan dihapus permanen jika belum memiliki histori. Jika ada histori penerimaan/mutasi/paket, bahan akan tetap tersimpan sebagai nonaktif. Penghapusan ditolak bila bahan masih dipakai resep atau memiliki stok/paket aktif.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const ValueKey('inventory-delete-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus bahan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    String? resultMessage;
    await _run(() async {
      final result = await ref
          .read(posApiClientProvider)
          .deleteInventoryItem(item['id'] as String);
      resultMessage = result['message']?.toString();
    });
    if (mounted && resultMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(resultMessage!)),
      );
    }
  }

  Future<void> _reactivateInventoryItem(Map<String, dynamic> item) async {
    if (!_canManageInventory || item['isActive'] == true) return;
    await _run(() async {
      await ref.read(posApiClientProvider).updateInventoryItem(
        item['id'] as String,
        {'isActive': true},
      );
    });
  }

  Future<void> _editShelfLife(Map<String, dynamic> item) async {
    if (!_canManageInventory) return;
    final value = await showDialog<Map<String, Object?>?>(
      context: context,
      builder: (_) => _ShelfLifeDialog(
        item: item,
        unitLabel: _unitLabel(item['baseUnit']),
        currentStock: _number(item['onHand']),
      ),
    );
    if (value == null || !mounted) return;
    await _run(() async {
      await ref.read(posApiClientProvider).updateInventoryItem(
            item['id'] as String,
            value,
          );
    });
  }

  Future<void> _showInventoryDetails(Map<String, dynamic> item) async {
    await showDialog<void>(
      context: context,
      builder: (context) => _InventoryItemDetailsDialog(
        item: item,
        unitLabel: _unitLabel(item['baseUnit']),
        stockLabel: _quantity(item['onHand']),
        reorderLabel: _quantity(item['reorderLevel']),
        packageLabel: item['packageLabel']?.toString(),
        packageQuantity: item['packageQuantity'] == null
            ? null
            : _quantity(item['packageQuantity']),
        unitCostLabel: _number(item['averageUnitCost']) > 0
            ? formatRupiahDecimal(_number(item['averageUnitCost']))
            : null,
        category: _categoryOf(item),
        nutrition: _nutritionSummary(item['nutrition']),
        canManageInventory: _canManageInventory,
        isLowStock: item['isActive'] == true &&
            _number(item['reorderLevel']) > 0 &&
            _number(item['onHand']) <= _number(item['reorderLevel']),
        onReceipt: () => _showReceipt(item),
        onAdjustment: () => _showAdjustment(item),
        onReorderLevel: () => _editReorderLevel(item),
        onPackageReceipt: () => _showPackageReceipt(item),
        onOpenPackage: (id) => _openPackage(item, id),
        onDiscardPackage: (id, count) => _discardPackage(item, id, count),
        onShelfLife: () => _editShelfLife(item),
        onEdit: () => _editInventoryItem(item),
        onArchive: () => _archiveInventoryItem(item),
        onDelete: () => _deleteInventoryItem(item),
        onReactivate: () => _reactivateInventoryItem(item),
      ),
    );
  }

  Future<void> _editReorderLevel(Map<String, dynamic> item) async {
    if (!_canManageInventory) return;
    final savedLevel = await showDialog<double>(
      context: context,
      builder: (context) => _ReorderLevelDialog(
        name: item['name'] as String,
        baseUnit: item['baseUnit'] as String,
        currentStock: _number(item['onHand']),
        initialValue: _number(item['reorderLevel']),
      ),
    );
    if (savedLevel == null || !mounted) return;
    await _run(() async {
      await ref.read(posApiClientProvider).updateInventoryItem(
        item['id'] as String,
        {'reorderLevel': savedLevel},
      );
    });
  }

  Future<void> _showPackageReceipt(Map<String, dynamic> item) async {
    if (!_canManageInventory) return;
    final draft = await showDialog<_PackageReceiptInput>(
      context: context,
      builder: (_) => _PackageReceiptDialog(item: item),
    );
    if (draft == null || !mounted) return;
    await _run(() async {
      final api = ref.read(posApiClientProvider);
      final idempotencyKey = 'mobile-${DateTime.now().microsecondsSinceEpoch}';
      if (item['openedShelfLifeDays'] is num) {
        await api.receiveInventoryPackages(
          inventoryItemId: item['id'] as String,
          idempotencyKey: idempotencyKey,
          packageCount: draft.count,
          packageCost: draft.packageCost,
          supplierExpiresAt: draft.expiresAt,
          reference: draft.reference,
        );
      } else {
        await api.receiveManualStock(
          idempotencyKey: idempotencyKey,
          reference: draft.reference,
          lines: [
            {
              'inventoryItemId': item['id'] as String,
              'quantity': _number(item['packageQuantity']) * draft.count,
              'totalCost': draft.packageCost * draft.count,
            },
          ],
        );
      }
    });
  }

  Future<void> _openPackage(Map<String, dynamic> item, String lotId) async {
    if (!_canManageInventory) return;
    await _run(() async {
      await ref.read(posApiClientProvider).openInventoryPackage(
            packageLotId: lotId,
            idempotencyKey: 'mobile-${DateTime.now().microsecondsSinceEpoch}',
          );
    });
  }

  Future<void> _discardPackage(
    Map<String, dynamic> item,
    String packageId,
    int? count,
  ) async {
    if (!_canManageInventory) return;
    final packageLots = item['packageLots'] as List<dynamic>? ?? const [];
    final sealedLot = packageLots
        .whereType<Map>()
        .where((lot) => lot['id']?.toString() == packageId)
        .firstOrNull;
    final countToDiscard = sealedLot == null
        ? null
        : count ?? _number(sealedLot['sealedCount']).round();
    final quantityToDiscard = sealedLot == null
        ? _number((item['openedPackages'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .where((pkg) => pkg['id']?.toString() == packageId)
            .firstOrNull?['remainingQuantity'])
        : _number(sealedLot['packageQuantity']) * countToDiscard!;
    final unit = _unitLabel(item['baseUnit']);
    final reasonController = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Buang stok'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(sealedLot == null
                ? 'Buang sisa paket terbuka: ${_quantity(quantityToDiscard)} $unit?'
                : 'Buang $countToDiscard kemasan tersegel '
                    '(${_quantity(quantityToDiscard)} $unit)?'),
            TextField(
              controller: reasonController,
              maxLength: 300,
              decoration: const InputDecoration(labelText: 'Alasan pembuangan'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Batal')),
          FilledButton(
            onPressed: () {
              if (reasonController.text.trim().length < 3) return;
              Navigator.pop(context, reasonController.text.trim());
            },
            child: const Text('Catat waste'),
          ),
        ],
      ),
    );
    reasonController.dispose();
    if (reason == null || !mounted) return;
    await _run(() async {
      await ref.read(posApiClientProvider).discardInventoryPackage(
            packageId: packageId,
            idempotencyKey: 'mobile-${DateTime.now().microsecondsSinceEpoch}',
            packageCount: count,
            reason: reason,
          );
    });
  }

  Future<void> _showReceipt(Map<String, dynamic> item) =>
      _showQuantityDialog(item, receipt: true);

  Future<void> _showAdjustment(Map<String, dynamic> item) =>
      _showQuantityDialog(item, receipt: false);

  Future<void> _showQuantityDialog(
    Map<String, dynamic> item, {
    required bool receipt,
  }) async {
    if (!_canManageInventory) return;
    final result = await showDialog<_StockEntryInput>(
      context: context,
      builder: (context) => _StockEntryDialog(
        item: item,
        receipt: receipt,
        quantityLabel: _quantity(item['onHand']),
      ),
    );
    if (result == null || !mounted) return;
    await _run(() async {
      final api = ref.read(posApiClientProvider);
      final key = 'mobile-${DateTime.now().microsecondsSinceEpoch}';
      if (receipt) {
        await api.receiveManualStock(
          idempotencyKey: key,
          reference: result.reference,
          lines: [
            {
              'inventoryItemId': item['id'] as String,
              'quantity': result.quantity,
              'totalCost': result.totalCost!,
            }
          ],
        );
      } else {
        await api.adjustInventoryStock(
          inventoryItemId: item['id'] as String,
          idempotencyKey: key,
          quantityDelta: result.quantity,
          reason: result.reason!,
        );
      }
    });
  }

  Future<void> _deleteRecipe(Map<String, dynamic> recipe) async {
    if (!_canManageInventory) return;
    final hasMenu = recipe['menuCode'] != null;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus resep?'),
        content: Text(
          hasMenu
              ? 'Resep “${recipe['name']}” akan dihapus. Menu tertaut juga akan dihapus jika belum memiliki histori order; jika sudah pernah dipesan, menu dipertahankan sebagai nonaktif.'
              : 'Resep “${recipe['name']}” dan baris bahannya akan dihapus permanen. Histori order yang sudah tersimpan tidak berubah.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const ValueKey('inventory-recipe-delete-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus resep'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    String? resultMessage;
    await _run(() async {
      final result = await ref
          .read(posApiClientProvider)
          .deleteInventoryRecipe(recipe['id'] as String);
      resultMessage = result['message']?.toString();
    }, refreshMenu: true);
    if (mounted && resultMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(resultMessage!)),
      );
    }
  }

  Future<void> _editRecipe(Map<String, dynamic>? recipe) async {
    if (!_canManageInventory) return;
    if (_items.every((item) => item['isActive'] != true)) {
      setState(() => _error = 'Tambahkan bahan aktif sebelum membuat resep.');
      return;
    }
    final canSetMenuPrice = ref.read(posSessionProvider)?.role == 'OWNER';
    final draft = await showDialog<InventoryRecipeDraft>(
      context: context,
      builder: (_) => InventoryRecipeEditor(
        items: _items,
        menuItems: _menuItems,
        availableSubrecipes: _recipes,
        modifierGroups: _modifierGroups,
        recipe: recipe,
        canSetMenuPrice: canSetMenuPrice,
        brewBases: _brewBases,
        onCreateBrewBase: ({
          required String name,
          required String inventoryItemId,
          required double doseGram,
          required double yieldMl,
          required String method,
        }) async {
          final created = await ref.read(posApiClientProvider).createBrewBase(
                name: name,
                inventoryItemId: inventoryItemId,
                doseGram: doseGram,
                yieldMl: yieldMl,
                method: method,
              );
          if (mounted) {
            setState(() => _brewBases = [..._brewBases, created]);
          }
          return created;
        },
      ),
    );
    if (draft == null || !mounted) return;
    await _run(() async {
      final api = ref.read(posApiClientProvider);
      final menuCode = draft.menuCode;
      final targetMarginPercent = draft.targetMarginPercent;
      if (draft.createMenu && _draftHpp(draft) <= 0) {
        throw StateError(
            'Catat biaya beli semua bahan resep sebelum membuat menu otomatis.');
      }
      if (canSetMenuPrice &&
          (draft.createMenu || menuCode != null) &&
          _draftHpp(draft) <= 0) {
        throw StateError(
            'Catat biaya beli semua bahan resep sebelum menentukan harga menu.');
      }
      if (recipe == null) {
        await api.createInventoryRecipe(
          name: draft.name,
          category: draft.category,
          menuCode: menuCode,
          createMenu: draft.createMenu,
          targetMarginPercent: draft.createMenu || menuCode != null
              ? (canSetMenuPrice ? targetMarginPercent : null)
              : null,
          salePrice: canSetMenuPrice ? draft.salePrice : null,
          targetYieldMl: draft.targetYieldMl,
          brewBaseId: draft.brewBaseId,
          lines: draft.lines,
          components: draft.components,
          modifierGroups: draft.modifierAttachments,
          sizeVariants: draft.sizeVariants,
        );
      } else {
        await api.updateInventoryRecipe(
          id: recipe['id'] as String,
          name: draft.name,
          category: draft.category,
          menuCode: menuCode,
          createMenu: draft.createMenu,
          targetMarginPercent: draft.createMenu || menuCode != null
              ? (canSetMenuPrice ? targetMarginPercent : null)
              : null,
          salePrice: canSetMenuPrice ? draft.salePrice : null,
          targetYieldMl: draft.targetYieldMl,
          brewBaseId: draft.brewBaseId,
          lines: draft.lines,
          components: draft.components,
          modifierGroups: draft.modifierAttachments,
          sizeVariants: draft.sizeVariants,
        );
      }
    }, refreshMenu: true);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(posSessionProvider);
    if (session == null || !const ['OWNER', 'BARISTA'].contains(session.role)) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Inventory tersedia setelah masuk ke akun.'),
        ),
      );
    }

    final width = MediaQuery.sizeOf(context).width;
    final headerChildren = <Widget>[
      const Text(
        'OPERASIONAL  /  DAPUR',
        style: TextStyle(
          color: AppPalette.roast,
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.25,
        ),
      ),
      const SizedBox(height: 3),
      const Text(
        'Inventory',
        style: TextStyle(
          color: AppPalette.ink,
          fontSize: 28,
          fontWeight: FontWeight.w800,
          letterSpacing: -1.1,
        ),
      ),
      if (_error != null) ...[
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: AppPalette.dangerBg,
            borderRadius: BorderRadius.zero,
          ),
          child: Text(
            _error!,
            style: const TextStyle(color: AppPalette.danger, fontSize: 12),
          ),
        ),
      ],
    ];

    return NestedScrollView(
      headerSliverBuilder: (context, innerBoxIsScrolled) => [
        SliverToBoxAdapter(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 780),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  width < 380 ? 16 : 22,
                  8,
                  width < 380 ? 16 : 22,
                  6,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: headerChildren,
                ),
              ),
            ),
          ),
        ),
        SliverPersistentHeader(
          pinned: true,
          delegate: _InventoryTabsHeader(_buildTabBar(width)),
        ),
      ],
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildItemsTab(context, width),
          _buildRecipesTab(context, width),
          _buildModifierGroupsTab(context, width),
          _buildDiscountsTab(context, width),
        ],
      ),
    );
  }

  Widget _buildTabBar(double width) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: width < 380 ? 16 : 22),
            child: Material(
              color: AppPalette.surfaceSoft,
              borderRadius: BorderRadius.zero,
              child: TabBar(
                controller: _tabController,
                dividerColor: Colors.transparent,
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: const UnderlineTabIndicator(
                  borderSide: BorderSide(color: Color(0xff343a40), width: 2.5),
                ),
                labelColor: const Color(0xff212529),
                unselectedLabelColor: const Color(0xff6c757d),
                labelStyle:
                    const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                overlayColor: const WidgetStatePropertyAll(Color(0x0f343a40)),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                labelPadding: const EdgeInsets.symmetric(horizontal: 8),
                splashBorderRadius: BorderRadius.zero,
                indicatorPadding: const EdgeInsets.symmetric(horizontal: 10),
                tabs: const [
                  Tab(
                      icon: Icon(Icons.inventory_2_outlined, size: 18),
                      text: 'Bahan Baku'),
                  Tab(
                      icon: Icon(Icons.menu_book_outlined, size: 18),
                      text: 'Resep & Menu'),
                  Tab(
                      icon: Icon(Icons.tune_rounded, size: 18),
                      text: 'Tambahan'),
                  Tab(
                      icon: Icon(Icons.discount_outlined, size: 18),
                      text: 'Diskon'),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _ingredientCard(Map<String, dynamic> item) {
    final isLowStock = item['isActive'] == true &&
        _number(item['reorderLevel']) > 0 &&
        _number(item['onHand']) <= _number(item['reorderLevel']);
    final canMutate = _canManageInventory && item['isActive'] == true;
    final cost = _number(item['averageUnitCost']);
    final category = _categoryOf(item);
    final nutrition = _nutritionSummary(item['nutrition']);
    final unit = _unitLabel(item['baseUnit']);
    final shortageMenus = [
      for (final product in _menuItems)
        if (product.stockShortages.any((s) => s.name == item['name']))
          product.name,
    ];
    return InventoryIngredientCard(
      key: ValueKey('inventory-item-${item['id']}'),
      shortageMenuNames: shortageMenus,
      name: item['name'] as String,
      unitLabel: unit,
      stockLabel: _quantity(item['onHand']),
      reorderLabel: _quantity(item['reorderLevel']),
      category: category,
      nutrition: nutrition,
      typeLabel: switch (item['type']) {
        'FOOD' => 'Bahan pangan',
        'PACKAGING' => 'Kemasan',
        _ => 'Belum diklasifikasi',
      },
      unitCostLabel:
          _canManageInventory && cost > 0 ? formatRupiahDecimal(cost) : null,
      thumbnailUrl: item['imageUrl']?.toString(),
      compact: true,
      isBean: _isBeanItem(item),
      onTap: () => _showInventoryDetails(item),
      isLowStock: isLowStock,
      isActive: item['isActive'] == true,
      onReceipt: canMutate ? () => _showReceipt(item) : null,
      onAdjustment: canMutate ? () => _showAdjustment(item) : null,
      onReorderLevel: canMutate ? () => _editReorderLevel(item) : null,
    );
  }

  String? _servingsLabel(String? menuCode) {
    if (menuCode == null) return null;
    final product = _menuItems.where((p) => p.id == menuCode).firstOrNull;
    final servings = product?.maxServings;
    if (servings == null) return null;
    return 'Bisa dibuat $servings porsi';
  }

  InventoryRecipeCard _recipeCard(Map<String, dynamic> recipe) {
    final lines = (recipe['lines'] as List<dynamic>? ?? const []).map((line) {
      final item = line['inventoryItem'] as Map?;
      final modifierId = (line['modifierId'] as String?) ?? '';
      return InventoryRecipeLineView(
        name: item?['name']?.toString() ?? 'Bahan',
        quantity:
            '${_quantity(line['quantity'])} ${_unitLabel(item?['baseUnit'])}',
        modifier: modifierId.isEmpty ? null : _modifierName(recipe, modifierId),
      );
    }).toList(growable: false);
    final componentLines =
        (recipe['components'] as List<dynamic>? ?? const []).map((component) {
      final row = Map<String, dynamic>.from(component as Map);
      final child = row['recipe'] as Map<String, dynamic>? ?? const {};
      return InventoryRecipeLineView(
        name: child['name']?.toString() ?? 'Subresep',
        quantity: '${_quantity(row['quantity'])} porsi',
        modifier: 'Subresep',
      );
    });
    final allLines = [...lines, ...componentLines];
    final hpp = _recipeHpp(recipe);
    final margin = _recipeMargin(recipe);
    final recommendation = recommendedSalePrice(
      hpp: hpp.round(),
      targetMarginPercent: margin,
    );
    final currentPrice = _number(recipe['price']).round();
    return InventoryRecipeCard(
      key: ValueKey('inventory-recipe-${recipe['code']}'),
      name: recipe['name'] as String,
      isTracked: recipe['inventoryTracked'] == true,
      lines: allLines,
      lineCount: allLines.length,
      menuLabel: recipe['menuName'] as String? ??
          (recipe['isSubrecipe'] == true
              ? 'Subresep · tidak dijual langsung'
              : ''),
      hppLabel:
          _canManageInventory && hpp > 0 ? formatRupiah(hpp.round()) : null,
      servingsLabel: _servingsLabel(recipe['menuCode'] as String?),
      priceLabel: recipe['menuCode'] == null
          ? null
          : _canManageInventory
              ? recommendation == null
                  ? 'Harga belum dihitung'
                  : '${formatRupiah(currentPrice)} · margin $margin%'
              : currentPrice > 0
                  ? formatRupiah(currentPrice)
                  : null,
      onTap: _canManageInventory && !_busy ? () => _editRecipe(recipe) : null,
      onDelete:
          _canManageInventory && !_busy ? () => _deleteRecipe(recipe) : null,
    );
  }

  Widget _inventoryCategoryFilters() {
    final categories = _inventoryCategoryLabels();
    Widget filterButton(String label, String? categoryKey) => OutlinedButton(
          key: ValueKey('inventory-category-${categoryKey ?? 'all'}'),
          onPressed: () =>
              setState(() => _selectedInventoryCategory = categoryKey),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            foregroundColor: _selectedInventoryCategory == categoryKey
                ? AppPalette.roast
                : AppPalette.inkSoft,
            backgroundColor: _selectedInventoryCategory == categoryKey
                ? AppPalette.crema
                : AppPalette.surface,
            side: BorderSide(
              color: _selectedInventoryCategory == categoryKey
                  ? AppPalette.roast
                  : AppPalette.line,
            ),
            shape:
                const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
          ),
          child: Text(label,
              style:
                  const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 7),
            child: Text(
              'Filter kategori',
              style: TextStyle(
                color: AppPalette.inkSoft,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          SingleChildScrollView(
            key: const ValueKey('inventory-category-filter-scroll'),
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                filterButton('Semua', null),
                for (final entry in categories.entries) ...[
                  const SizedBox(width: 8),
                  filterButton(entry.value, entry.key),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildItemsTab(BuildContext context, double screenWidth) {
    final visibleItems = _items
        .where((item) =>
            _selectedInventoryCategory == null ||
            _normalizedInventoryCategory(item) == _selectedInventoryCategory)
        .toList(growable: false);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                screenWidth < 380 ? 16 : 22,
                17,
                screenWidth < 380 ? 16 : 22,
                0,
              ),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('Bahan baku',
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -.35)),
                  ),
                  Text('${_items.length} total',
                      style: const TextStyle(
                          color: AppPalette.inkFaint,
                          fontSize: 11,
                          fontWeight: FontWeight.w700)),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                screenWidth < 380 ? 16 : 22,
                0,
                screenWidth < 380 ? 16 : 22,
                0,
              ),
              child: _inventoryCategoryFilters(),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  key: const PageStorageKey<String>('inventory-ingredients'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    screenWidth < 380 ? 16 : 22,
                    0,
                    screenWidth < 380 ? 16 : 22,
                    28,
                  ),
                  children: [
                    for (final item in visibleItems) _ingredientCard(item),
                    if (_items.isEmpty && !_busy)
                      const _EmptyInventory(text: 'Belum ada bahan.'),
                    if (_items.isNotEmpty && visibleItems.isEmpty && !_busy)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const _EmptyInventory(
                            text: 'Tidak ada bahan pada kategori ini.',
                          ),
                          TextButton(
                            key: const ValueKey(
                                'inventory-category-empty-reset'),
                            onPressed: () => setState(
                                () => _selectedInventoryCategory = null),
                            child: const Text('Tampilkan semua bahan'),
                          ),
                        ],
                      ),
                    if (_busy && _items.isEmpty)
                      const SkeletonList(
                        rows: 3,
                        rowHeight: 84,
                        label: 'Memuat bahan baku',
                        padding: EdgeInsets.fromLTRB(0, 14, 0, 20),
                      )
                    else if (_busy)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 14),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    const SizedBox(height: 20),
                    if (_canManageInventory) ...[
                      const SizedBox(height: 12),
                      _addActionTile(
                        label: 'Tambah bahan',
                        icon: Icons.add_rounded,
                        onTap: _busy ? null : () => _addInventoryItem(),
                      ),
                      const SizedBox(height: 8),
                      _addActionTile(
                        label: 'Tambah biji kopi',
                        // Ikon cangkir sama dengan penanda biji di kartu bahan.
                        icon: Icons.coffee_rounded,
                        onTap: _busy
                            ? null
                            : () => _addInventoryItem(beanMode: true),
                      ),
                      const SizedBox(height: 8),
                      _addActionTile(
                        label: 'Mode RnD',
                        icon: Icons.science_outlined,
                        onTap: _busy ? null : _openRnd,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _recipeCategoryFilters() {
    final categories = _recipeCategoryLabels();
    Widget filterButton(String label, String? categoryKey) => OutlinedButton(
          key: ValueKey('recipe-category-${categoryKey ?? 'all'}'),
          onPressed: () =>
              setState(() => _selectedRecipeCategory = categoryKey),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            foregroundColor: _selectedRecipeCategory == categoryKey
                ? AppPalette.roast
                : AppPalette.inkSoft,
            backgroundColor: _selectedRecipeCategory == categoryKey
                ? AppPalette.crema
                : AppPalette.surface,
            side: BorderSide(
              color: _selectedRecipeCategory == categoryKey
                  ? AppPalette.roast
                  : AppPalette.line,
            ),
            shape:
                const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
          ),
          child: Text(label,
              style:
                  const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 7),
            child: Text(
              'Filter kategori',
              style: TextStyle(
                color: AppPalette.inkSoft,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          SingleChildScrollView(
            key: const ValueKey('recipe-category-filter-scroll'),
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                filterButton('Semua', null),
                for (final entry in categories.entries) ...[
                  const SizedBox(width: 8),
                  filterButton(entry.value, entry.key),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecipesTab(BuildContext context, double screenWidth) {
    final visibleRecipes = _recipes
        .where((recipe) =>
            _selectedRecipeCategory == null ||
            _normalizedRecipeCategory(recipe) == _selectedRecipeCategory)
        .toList(growable: false);
    final horizontalPadding = screenWidth < 380 ? 16.0 : 22.0;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                17,
                horizontalPadding,
                0,
              ),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('Resep',
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -.35)),
                  ),
                  Text('${_recipes.length} resep',
                      style: const TextStyle(
                          color: AppPalette.inkFaint,
                          fontSize: 11,
                          fontWeight: FontWeight.w700)),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                0,
                horizontalPadding,
                0,
              ),
              child: _recipeCategoryFilters(),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  key: const PageStorageKey<String>('inventory-recipes'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    horizontalPadding,
                    0,
                    horizontalPadding,
                    28,
                  ),
                  children: [
                    for (final recipe in visibleRecipes) _recipeCard(recipe),
                    if (_recipes.isEmpty && !_busy)
                      const _EmptyInventory(text: 'Belum ada resep.'),
                    if (_recipes.isNotEmpty && visibleRecipes.isEmpty && !_busy)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const _EmptyInventory(
                            text: 'Tidak ada resep pada kategori ini.',
                          ),
                          TextButton(
                            key: const ValueKey('recipe-category-empty-reset'),
                            onPressed: () =>
                                setState(() => _selectedRecipeCategory = null),
                            child: const Text('Tampilkan semua resep'),
                          ),
                        ],
                      ),
                    if (_busy && _recipes.isEmpty)
                      const SkeletonList(
                        rows: 3,
                        rowHeight: 84,
                        label: 'Memuat resep',
                        padding: EdgeInsets.fromLTRB(0, 14, 0, 20),
                      )
                    else if (_busy)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 14),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    const SizedBox(height: 20),
                    if (_canManageInventory) ...[
                      const SizedBox(height: 12),
                      _addActionTile(
                        label: 'Tambah resep',
                        icon: Icons.add_rounded,
                        onTap: _busy ? null : _chooseRecipe,
                      ),
                    ],
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createModifierGroup() async {
    final draft = await showModalBottomSheet<_ModifierGroupDraft>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ModifierGroupDialog(items: _items),
    );
    if (draft == null || !mounted) return;
    await _run(() async {
      await ref.read(posApiClientProvider).createModifierGroup(
            title: draft.title,
            options: draft.options,
          );
    });
  }

  Future<void> _toggleModifierGroup(Map<String, dynamic> group) async {
    await _run(() async {
      await ref.read(posApiClientProvider).updateModifierGroup(
            group['id'] as String,
            isActive: group['isActive'] != true,
          );
    }, refreshMenu: true);
  }

  Widget _buildModifierGroupsTab(BuildContext context, double screenWidth) {
    final owner = ref.watch(posSessionProvider)?.role == 'OWNER';
    return _tabList(
      screenWidth,
      key: const PageStorageKey<String>('inventory-modifiers'),
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 17, bottom: 10),
          child: Row(children: [
            const Expanded(
              child: Text('Tambahan / Opsi',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            ),
            Text('${_modifierGroups.length} grup',
                style:
                    const TextStyle(color: AppPalette.inkFaint, fontSize: 11)),
          ]),
        ),
        const Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: Text(
            'Opsi bisa ditautkan ke bahan baku agar otomatis muncul di resep menu, atau dibuat manual untuk pilihan seperti Panas/Dingin.',
            style: TextStyle(fontSize: 11, color: AppPalette.inkFaint),
          ),
        ),
        for (final group in _modifierGroups)
          Card(
            key: ValueKey('modifier-group-${group['id']}'),
            child: ListTile(
              title: Text(group['title']?.toString() ?? 'Tambahan'),
              subtitle: Text(
                (group['options'] as List<dynamic>? ?? const []).map((option) {
                      final item = (option as Map)['inventoryItem'] as Map?;
                      final name = option['name'].toString();
                      return item == null
                          ? '$name · Manual'
                          : '$name · Bahan baku';
                    }).join(' · ') +
                    ((group['menuNames'] as List<dynamic>? ?? const []).isEmpty
                        ? ''
                        : '\nDipakai: ${(group['menuNames'] as List<dynamic>).join(', ')}'),
              ),
              isThreeLine:
                  (group['menuNames'] as List<dynamic>? ?? const []).isNotEmpty,
              trailing: owner
                  ? Switch.adaptive(
                      value: group['isActive'] == true,
                      onChanged:
                          _busy ? null : (_) => _toggleModifierGroup(group),
                    )
                  : null,
            ),
          ),
        if (_modifierGroups.isEmpty && !_busy)
          const _EmptyInventory(text: 'Belum ada grup tambahan.'),
        if (owner)
          _addActionTile(
            label: 'Buat grup tambahan',
            icon: Icons.add_rounded,
            onTap: _busy ? null : _createModifierGroup,
          ),
      ],
    );
  }

  String _discountScopeLabel(Map<String, dynamic> preset) {
    final names = (preset['menuNames'] as List<dynamic>? ?? const [])
        .map((name) => name.toString())
        .toList(growable: false);
    if (names.isEmpty) return 'Semua menu';
    if (names.length <= 2) return names.join(', ');
    return '${names.length} menu';
  }

  String _discountDateRange(
    BuildContext context,
    Map<String, dynamic> preset,
  ) {
    final start = DateTime.tryParse(preset['startsAt']?.toString() ?? '');
    final end = DateTime.tryParse(preset['endsAt']?.toString() ?? '');
    if (start == null || end == null) return 'Periode tidak valid';
    final localStart = start.toLocal();
    final localEndExclusive = end.toLocal();
    final inclusiveEnd = DateTime(
      localEndExclusive.year,
      localEndExclusive.month,
      localEndExclusive.day - 1,
    );
    final localizations = MaterialLocalizations.of(context);
    return '${localizations.formatShortDate(localStart)} – ${localizations.formatShortDate(inclusiveEnd)}';
  }

  Widget _buildDiscountsTab(BuildContext context, double screenWidth) {
    final owner = ref.watch(posSessionProvider)?.role == 'OWNER';
    final presets = [..._discountPresets]..sort((a, b) =>
        (b['isActive'] == true ? 1 : 0)
            .compareTo(a['isActive'] == true ? 1 : 0));
    return _tabList(
      screenWidth,
      key: const PageStorageKey<String>('inventory-discounts'),
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 17, bottom: 8),
          child: Text('Diskon',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        ),
        if (_error != null) Text('Tidak dapat memuat diskon: $_error'),
        if (_busy && presets.isEmpty)
          const SkeletonList(
            rows: 3,
            rowHeight: 72,
            label: 'Memuat diskon',
            padding: EdgeInsets.fromLTRB(0, 14, 0, 20),
          )
        else if (_busy)
          const Center(child: CircularProgressIndicator()),
        for (final preset in presets)
          Card(
            key: ValueKey('discount-preset-${preset['id']}'),
            child: ListTile(
              title: Text(preset['name']?.toString() ?? ''),
              subtitle: Text(
                  '${preset['type'] == 'PERCENT' ? '${preset['value']}%' : formatRupiah((preset['value'] as num).toInt())} · ${_discountScopeLabel(preset)} · ${_discountDateRange(context, preset)} · ${preset['isActive'] == true ? 'Aktif' : 'Arsip'}'),
              trailing: owner && preset['isActive'] == true
                  ? IconButton(
                      tooltip: 'Arsipkan diskon',
                      icon: const Icon(Icons.archive_outlined),
                      onPressed: _busy
                          ? null
                          : () async {
                              await _run(() async {
                                await ref
                                    .read(posApiClientProvider)
                                    .archiveDiscountPreset(
                                        preset['id'].toString());
                              });
                            })
                  : null,
            ),
          ),
        if (owner)
          FilledButton.icon(
            key: const ValueKey('discount-create'),
            onPressed: _busy
                ? null
                : () async {
                    final preset = await showDialog<Map<String, Object?>>(
                      context: context,
                      builder: (context) =>
                          _DiscountPresetDialog(menuItems: _menuItems),
                    );
                    if (preset == null || !mounted) return;
                    await _run(() async {
                      await ref
                          .read(posApiClientProvider)
                          .saveDiscountPreset(preset);
                    });
                  },
            icon: const Icon(Icons.add),
            label: const Text('Tambah diskon'),
          ),
        if (!owner)
          const Text(
              'Diskon dikelola oleh Owner. Barista dapat memakainya saat checkout.'),
      ],
    );
  }

  Widget _tabList(
    double screenWidth, {
    required Key key,
    required List<Widget> children,
  }) =>
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              key: key,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(screenWidth < 380 ? 16 : 22, 0,
                  screenWidth < 380 ? 16 : 22, 28),
              children: children,
            ),
          ),
        ),
      );

  Widget _addActionTile({
    required String label,
    required IconData icon,
    required VoidCallback? onTap,
  }) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 7, 16, 9),
          child: SizedBox(
            width: double.infinity,
            height: 50,
            child: FilledButton.icon(
              onPressed: onTap,
              icon: Icon(icon, size: 20),
              label: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              style: FilledButton.styleFrom(
                backgroundColor: AppPalette.roast,
                foregroundColor: Colors.white,
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.zero,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _chooseRecipe() => _editRecipe(null);
}

class _ModifierGroupDraft {
  const _ModifierGroupDraft({required this.title, required this.options});
  final String title;
  final List<Map<String, Object?>> options;
}

class _ModifierOptionFields {
  final name = TextEditingController();
  final price = TextEditingController(text: '0');
  Map<String, dynamic>? inventoryItem;

  void dispose() {
    name.dispose();
    price.dispose();
  }
}

class _ModifierGroupDialog extends StatefulWidget {
  const _ModifierGroupDialog({required this.items});

  final List<Map<String, dynamic>> items;

  @override
  State<_ModifierGroupDialog> createState() => _ModifierGroupDialogState();
}

class _ModifierGroupDialogState extends State<_ModifierGroupDialog> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _options = <_ModifierOptionFields>[];
  String? _optionsError;

  @override
  void dispose() {
    _title.dispose();
    for (final option in _options) {
      option.dispose();
    }
    super.dispose();
  }

  void _addOption() {
    setState(() {
      _options.add(_ModifierOptionFields());
      _optionsError = null;
    });
  }

  void _removeOption(_ModifierOptionFields option) {
    setState(() {
      _options.remove(option);
      _optionsError = null;
    });
    option.dispose();
  }

  Future<void> _chooseInventory(_ModifierOptionFields option) async {
    final item = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ModifierInventoryPicker(
        items: widget.items.where((item) => item['isActive'] == true).toList(),
      ),
    );
    if (item == null || !mounted || !_options.contains(option)) return;
    setState(() {
      option.inventoryItem = item;
      option.name.text = item['name']?.toString() ?? '';
    });
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    if (_options.isEmpty) {
      setState(() => _optionsError = 'Tambahkan minimal satu opsi.');
      return;
    }
    final options = <Map<String, Object?>>[];
    for (final fields in _options) {
      final name = fields.name.text.trim();
      final price = int.tryParse(
            fields.price.text.replaceAll('.', '').replaceAll(',', ''),
          ) ??
          0;
      if (price < 0) return;
      options.add({
        'name': name,
        'priceAdjustment': price,
        if (fields.inventoryItem != null)
          'inventoryItemId': fields.inventoryItem!['id'] as String,
      });
    }
    Navigator.pop(context,
        _ModifierGroupDraft(title: _title.text.trim(), options: options));
  }

  Widget _optionForm(_ModifierOptionFields fields, int index) {
    final selectedItem = fields.inventoryItem;
    final isManual = selectedItem == null;
    final unit = switch (selectedItem?['baseUnit']) {
      'GRAM' => 'g',
      'MILLILITER' => 'ml',
      'EACH' => 'pcs',
      final value? => value.toString(),
      _ => null,
    };

    return Container(
      key: ValueKey('modifier-option-card-$index'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppPalette.surfaceSoft,
        border: Border.all(color: AppPalette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(
                'Opsi ${index + 1}',
                style: const TextStyle(
                  color: AppPalette.ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            IconButton(
              key: ValueKey('modifier-option-remove-$index'),
              tooltip: 'Hapus opsi ${index + 1}',
              visualDensity: VisualDensity.compact,
              onPressed: () => _removeOption(fields),
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          ]),
          const SizedBox(height: 6),
          SegmentedButton<bool>(
            key: ValueKey('modifier-option-mode-$index'),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment<bool>(
                value: true,
                icon: Icon(Icons.inventory_2_outlined, size: 16),
                label: Text('Bahan baku'),
              ),
              ButtonSegment<bool>(
                value: false,
                icon: Icon(Icons.edit_outlined, size: 16),
                label: Text('Manual'),
              ),
            ],
            selected: {selectedItem != null},
            onSelectionChanged: (selection) {
              if (selection.single) {
                if (selectedItem == null) _chooseInventory(fields);
              } else {
                setState(() {
                  fields.inventoryItem = null;
                  fields.name.clear();
                });
              }
            },
          ),
          const SizedBox(height: 12),
          if (isManual)
            TextFormField(
              key: ValueKey('modifier-option-name-$index'),
              controller: fields.name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Nama opsi',
                hintText: 'Contoh: Panas',
                prefixIcon: Icon(Icons.label_outline_rounded),
              ),
              validator: (value) =>
                  value?.trim().isNotEmpty == true ? null : 'Isi nama opsi',
            )
          else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppPalette.crema,
                border: Border.all(color: AppPalette.cremaDark),
              ),
              child: Row(children: [
                const Icon(Icons.inventory_2_outlined,
                    size: 18, color: AppPalette.roast),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(selectedItem['name']?.toString() ?? 'Bahan',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      if (unit != null)
                        Text(unit,
                            style: const TextStyle(
                                color: AppPalette.inkFaint, fontSize: 11)),
                    ],
                  ),
                ),
                TextButton(
                  key: ValueKey('modifier-option-source-inventory-$index'),
                  onPressed: () => _chooseInventory(fields),
                  child: const Text('Ganti'),
                ),
              ]),
            ),
          if (isManual)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: ValueKey('modifier-option-source-inventory-$index'),
                onPressed: () => _chooseInventory(fields),
                icon: const Icon(Icons.inventory_2_outlined, size: 16),
                label: const Text('Pilih bahan baku'),
              ),
            )
          else
            const Padding(
              padding: EdgeInsets.only(top: 7),
              child: Text(
                'Takaran bahan diatur nanti pada resep menu.',
                style: TextStyle(color: AppPalette.inkFaint, fontSize: 11),
              ),
            ),
          const SizedBox(height: 4),
          TextFormField(
            key: ValueKey('modifier-option-price-$index'),
            controller: fields.price,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'Harga tambahan',
              hintText: '0',
              prefixText: 'Rp ',
              prefixIcon: Icon(Icons.add_card_outlined),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final availableHeight =
        (media.size.height - media.viewInsets.bottom).clamp(0.0, 720.0);
    final sheetHeight = availableHeight.toDouble();

    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SizedBox(
            width: double.infinity,
            height: sheetHeight,
            child: Material(
              color: AppPalette.surface,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
                    child: Row(children: [
                      Container(
                        width: 34,
                        height: 4,
                        color: AppPalette.lineStrong,
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'Buat grup tambahan',
                          style: TextStyle(
                            color: AppPalette.ink,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -.4,
                          ),
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('modifier-form-close'),
                        tooltip: 'Tutup',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ]),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: Form(
                      key: _formKey,
                      child: ListView(
                        key: const ValueKey('modifier-options-scroll'),
                        padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
                        children: [
                          TextFormField(
                            key: const ValueKey('modifier-group-title'),
                            controller: _title,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'Nama grup',
                              hintText: 'Contoh: Pilihan susu',
                              prefixIcon: Icon(Icons.tune_rounded),
                            ),
                            validator: (value) =>
                                value?.trim().isNotEmpty == true
                                    ? null
                                    : 'Isi nama grup',
                          ),
                          const SizedBox(height: 22),
                          Row(children: [
                            const Expanded(
                              child: Text(
                                'PILIHAN YANG BISA DITAMBAHKAN',
                                style: TextStyle(
                                  color: AppPalette.inkFaint,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: .8,
                                ),
                              ),
                            ),
                            Text('${_options.length} opsi',
                                key: const ValueKey('modifier-option-count'),
                                style: const TextStyle(
                                    color: AppPalette.inkSoft,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700)),
                          ]),
                          const SizedBox(height: 10),
                          if (_options.isEmpty)
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: AppPalette.surfaceSoft,
                                border: Border.all(color: AppPalette.line),
                              ),
                              child: const Row(children: [
                                Icon(Icons.playlist_add_outlined,
                                    color: AppPalette.roast),
                                SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Tambahkan pilihan seperti ukuran, susu, atau suhu minuman.',
                                    style: TextStyle(
                                        color: AppPalette.inkSoft,
                                        fontSize: 12,
                                        height: 1.4),
                                  ),
                                ),
                              ]),
                            ),
                          for (var index = 0; index < _options.length; index++)
                            _optionForm(_options[index], index),
                          if (_optionsError != null) ...[
                            const SizedBox(height: 6),
                            Text(_optionsError!,
                                key: const ValueKey('modifier-options-error'),
                                style: const TextStyle(
                                    color: AppPalette.danger, fontSize: 12)),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        OutlinedButton.icon(
                          key: const ValueKey('modifier-add-option'),
                          onPressed: _options.length < 30 ? _addOption : null,
                          icon: const Icon(Icons.add_rounded),
                          label: Text(_options.length < 30
                              ? 'Tambah opsi'
                              : 'Maksimal 30 opsi'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(44),
                            foregroundColor: AppPalette.roast,
                            side: const BorderSide(color: AppPalette.roast),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(children: [
                          Expanded(
                            child: OutlinedButton(
                              key: const ValueKey('modifier-form-cancel'),
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Batal'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: FilledButton.icon(
                              key: const ValueKey('modifier-form-save'),
                              onPressed: _save,
                              icon: const Icon(Icons.check_rounded, size: 18),
                              label: const Text('Simpan grup'),
                            ),
                          ),
                        ]),
                      ]),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModifierInventoryPicker extends StatefulWidget {
  const _ModifierInventoryPicker({required this.items});

  final List<Map<String, dynamic>> items;

  @override
  State<_ModifierInventoryPicker> createState() =>
      _ModifierInventoryPickerState();
}

class _ModifierInventoryPickerState extends State<_ModifierInventoryPicker> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final items = widget.items
        .where((item) => item['name'].toString().toLowerCase().contains(query))
        .toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .72,
        child: Column(children: [
          const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Pilih bahan baku',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              key: const ValueKey('modifier-inventory-search'),
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search), hintText: 'Cari bahan'),
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                for (final item in items)
                  ListTile(
                    key: ValueKey('modifier-inventory-item-${item['id']}'),
                    title: Text(item['name'].toString()),
                    subtitle: Text(
                        '${item['category'] ?? 'Lainnya'} · ${item['baseUnit']}'),
                    onTap: () => Navigator.pop(context, item),
                  ),
                if (items.isEmpty)
                  const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Tidak ada bahan aktif.')),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class _ShelfLifeDialog extends StatefulWidget {
  const _ShelfLifeDialog({
    required this.item,
    required this.unitLabel,
    required this.currentStock,
  });

  final Map<String, dynamic> item;
  final String unitLabel;
  final double currentStock;

  @override
  State<_ShelfLifeDialog> createState() => _ShelfLifeDialogState();
}

class _ShelfLifeDialogState extends State<_ShelfLifeDialog> {
  final _formKey = GlobalKey<FormState>();
  late final bool _needsPackageSetup;
  late final TextEditingController _days;
  late final TextEditingController _packageLabel;
  late final TextEditingController _packageQuantity;

  @override
  void initState() {
    super.initState();
    _needsPackageSetup = widget.item['packageLabel'] == null ||
        widget.item['packageQuantity'] == null;
    _days = TextEditingController(
      text: widget.item['openedShelfLifeDays']?.toString() ?? '',
    );
    _packageLabel = TextEditingController(
      text: widget.item['packageLabel']?.toString() ?? '',
    );
    _packageQuantity = TextEditingController(
      text: widget.item['packageQuantity']?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _days.dispose();
    _packageLabel.dispose();
    _packageQuantity.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final daysText = _days.text.trim();
    Navigator.pop(context, {
      if (_needsPackageSetup) ...{
        'packageLabel': _packageLabel.text.trim(),
        'packageQuantity': double.parse(_packageQuantity.text.trim()),
      },
      'openedShelfLifeDays': daysText.isEmpty ? null : int.parse(daysText),
    });
  }

  @override
  Widget build(BuildContext context) {
    final content = Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_needsPackageSetup) ...[
            const Text('Lengkapi kemasan agar stok dapat dilacak per paket.'),
            TextFormField(
              controller: _packageLabel,
              maxLength: 40,
              decoration: const InputDecoration(labelText: 'Nama kemasan'),
              validator: (text) => (text ?? '').trim().isEmpty
                  ? 'Nama kemasan wajib diisi'
                  : null,
            ),
            TextFormField(
              controller: _packageQuantity,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,3}')),
              ],
              decoration: InputDecoration(
                labelText: 'Isi per kemasan',
                suffixText: widget.unitLabel,
              ),
              validator: (text) {
                final quantity = double.tryParse((text ?? '').trim());
                if (quantity == null || quantity <= 0 || quantity > 100000000) {
                  return 'Isi kemasan harus lebih dari nol';
                }
                if (widget.item['baseUnit'] == 'EACH' &&
                    quantity != quantity.roundToDouble()) {
                  return 'Isi pcs harus bilangan bulat';
                }
                return null;
              },
            ),
          ],
          TextFormField(
            controller: _days,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: 'Masa simpan (hari)',
              helperText: _needsPackageSetup
                  ? 'Wajib diisi untuk mengaktifkan pelacakan paket'
                  : 'Kosongkan untuk menonaktifkan pelacakan tanggal',
            ),
            validator: (text) {
              final daysText = (text ?? '').trim();
              if (daysText.isEmpty && _needsPackageSetup) {
                return 'Masa simpan wajib diisi';
              }
              if (daysText.isEmpty) {
                if (widget.item['openedShelfLifeDays'] != null &&
                    widget.currentStock > 0) {
                  return 'Kosongkan semua stok sebelum menonaktifkan pelacakan';
                }
                return null;
              }
              if (widget.item['openedShelfLifeDays'] == null &&
                  widget.currentStock > 0) {
                return 'Kosongkan stok lepas sebelum mengaktifkan pelacakan';
              }
              final days = int.tryParse(daysText);
              if (days == null || days < 1 || days > 3650) {
                return 'Masukkan masa simpan 1–3650 hari';
              }
              return null;
            },
          ),
        ],
      ),
    );

    return AlertDialog(
      title: const Text('Masa simpan setelah dibuka'),
      content: SingleChildScrollView(child: content),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(onPressed: _save, child: const Text('Simpan')),
      ],
    );
  }
}

class _InventoryItemDetailsDialog extends StatelessWidget {
  const _InventoryItemDetailsDialog({
    required this.item,
    required this.unitLabel,
    required this.stockLabel,
    required this.reorderLabel,
    required this.packageLabel,
    required this.packageQuantity,
    required this.unitCostLabel,
    required this.category,
    required this.nutrition,
    required this.canManageInventory,
    required this.isLowStock,
    required this.onReceipt,
    required this.onAdjustment,
    required this.onReorderLevel,
    required this.onPackageReceipt,
    required this.onOpenPackage,
    required this.onDiscardPackage,
    required this.onShelfLife,
    required this.onEdit,
    required this.onArchive,
    required this.onDelete,
    required this.onReactivate,
  });

  final Map<String, dynamic> item;
  final String unitLabel;
  final String stockLabel;
  final String reorderLabel;
  final String? packageLabel;
  final String? packageQuantity;
  final String? unitCostLabel;
  final String? category;
  final String? nutrition;
  final bool canManageInventory;
  final bool isLowStock;
  final VoidCallback onReceipt;
  final VoidCallback onAdjustment;
  final VoidCallback onReorderLevel;
  final VoidCallback onPackageReceipt;
  final ValueChanged<String> onOpenPackage;
  final void Function(String, int?) onDiscardPackage;
  final VoidCallback onShelfLife;
  final VoidCallback onEdit;
  final VoidCallback onArchive;
  final VoidCallback onDelete;
  final VoidCallback onReactivate;

  Widget _detailRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(label,
                  style: const TextStyle(
                      color: AppPalette.inkFaint, fontSize: 12)),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(value,
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                      color: AppPalette.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );

  void _runAction(BuildContext context, VoidCallback action) {
    Navigator.pop(context);
    action();
  }

  @override
  Widget build(BuildContext context) {
    final tracksShelfLife = item['openedShelfLifeDays'] is num;
    double number(Object? value) => inventoryNumber(value);
    final packageLots = item['packageLots'] as List<dynamic>? ?? const [];
    final openedPackages = item['openedPackages'] as List<dynamic>? ?? const [];
    final hasPackage = packageLabel != null &&
        packageLabel!.isNotEmpty &&
        packageQuantity != null &&
        packageQuantity!.isNotEmpty;

    return AlertDialog(
      backgroundColor: AppPalette.surface,
      titlePadding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      title: Row(
        children: [
          Expanded(
            child: Text(item['name']?.toString() ?? 'Bahan',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: AppPalette.ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w800)),
          ),
          IconButton(
            tooltip: 'Tutup detail',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              color: isLowStock ? AppPalette.warningBg : AppPalette.surfaceSoft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(isLowStock ? 'STOK RENDAH' : 'STOK TERSISA',
                      style: TextStyle(
                          color: isLowStock
                              ? AppPalette.warning
                              : AppPalette.inkFaint,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: .7)),
                  const SizedBox(height: 3),
                  Text('$stockLabel $unitLabel',
                      style: TextStyle(
                          color:
                              isLowStock ? AppPalette.warning : AppPalette.ink,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()])),
                ],
              ),
            ),
            const SizedBox(height: 9),
            if (category != null) _detailRow('Kategori', category!),
            _detailRow(
                'Jenis bahan',
                switch (item['type']) {
                  'FOOD' => 'Bahan pangan',
                  'PACKAGING' => 'Kemasan',
                  _ => 'Belum diklasifikasikan',
                }),
            _detailRow('Stok minimum', '$reorderLabel $unitLabel'),
            if (hasPackage)
              _detailRow(
                  'Kemasan', '$packageLabel · $packageQuantity $unitLabel'),
            if (tracksShelfLife)
              _detailRow('Masa simpan setelah dibuka',
                  '${item['openedShelfLifeDays']} hari'),
            if (tracksShelfLife) ...[
              const Divider(height: 20, color: AppPalette.line),
              Text('PAKET & TANGGAL KEDALUWARSA',
                  style: const TextStyle(
                      color: AppPalette.turquoise,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: .7)),
              for (final rawLot in packageLots)
                if (rawLot is Map) ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${rawLot['sealedCount']} kemasan tersegel'),
                    subtitle: Text(rawLot['supplierExpiresAt'] == null
                        ? 'Tanggal supplier tidak dicatat'
                        : 'Kedaluwarsa ${rawLot['supplierExpiresAt'].toString().substring(0, 10)}'),
                    trailing: Wrap(
                      spacing: 2,
                      children: [
                        TextButton(
                          onPressed: number(rawLot['sealedCount']) > 0
                              ? () => onOpenPackage(rawLot['id'].toString())
                              : null,
                          child: const Text('Buka'),
                        ),
                        TextButton(
                          onPressed: number(rawLot['sealedCount']) > 0
                              ? () =>
                                  onDiscardPackage(rawLot['id'].toString(), 1)
                              : null,
                          child: const Text('Buang'),
                        ),
                      ],
                    ),
                    onLongPress: null,
                  ),
                ],
              for (final rawPackage in openedPackages)
                if (rawPackage is Map) ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                        'Terbuka · ${rawPackage['remainingQuantity']} $unitLabel tersisa'),
                    subtitle: Text(
                        'Dibuka ${rawPackage['openedAt'].toString().substring(0, 10)} · gunakan sebelum ${rawPackage['useByAt'].toString().substring(0, 10)}'),
                    trailing: TextButton(
                      onPressed: () =>
                          onDiscardPackage(rawPackage['id'].toString(), null),
                      child: const Text('Buang'),
                    ),
                  ),
                ],
            ],
            if (unitCostLabel != null)
              _detailRow('Biaya bahan rata-rata / $unitLabel', unitCostLabel!),
            _detailRow(
                'Status', item['isActive'] == true ? 'Aktif' : 'Nonaktif'),
            if (nutrition != null) ...[
              const Divider(height: 18, color: AppPalette.line),
              Text('LABEL NUTRISI',
                  style: const TextStyle(
                      color: AppPalette.turquoise,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: .7)),
              const SizedBox(height: 5),
              Text(nutrition!,
                  style: const TextStyle(
                      color: AppPalette.ink, fontSize: 12, height: 1.4)),
            ],
            if (canManageInventory) ...[
              const Divider(height: 20, color: AppPalette.line),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const ValueKey('inventory-edit'),
                  onPressed: () => _runAction(context, onEdit),
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  label: const Text('Edit data bahan'),
                ),
              ),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const ValueKey('inventory-delete'),
                  onPressed: () => _runAction(context, onDelete),
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  label: const Text('Hapus bahan'),
                ),
              ),
              if (item['isActive'] == true) ...[
                const SizedBox(height: 7),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey('inventory-archive'),
                    onPressed: () => _runAction(context, onArchive),
                    icon: const Icon(Icons.archive_outlined, size: 17),
                    label: const Text('Arsipkan bahan'),
                  ),
                ),
              ] else ...[
                const SizedBox(height: 7),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey('inventory-reactivate'),
                    onPressed: () => _runAction(context, onReactivate),
                    icon: const Icon(Icons.unarchive_outlined, size: 17),
                    label: const Text('Aktifkan kembali'),
                  ),
                ),
              ],
              if (tracksShelfLife && item['isActive'] == true)
                for (final rawLot in packageLots)
                  if (rawLot is Map && number(rawLot['sealedCount']) > 0)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () => _runAction(
                          context,
                          () => onDiscardPackage(
                            rawLot['id'].toString(),
                            number(rawLot['sealedCount']).round(),
                          ),
                        ),
                        icon:
                            const Icon(Icons.delete_outline_rounded, size: 17),
                        label: const Text('Buang paket tersegel'),
                      ),
                    ),
              if (item['isActive'] == true) ...[
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _runAction(
                      context,
                      tracksShelfLife || hasPackage
                          ? onPackageReceipt
                          : onReceipt,
                    ),
                    icon: const Icon(Icons.add_box_outlined, size: 17),
                    label: Text(
                      tracksShelfLife || hasPackage
                          ? 'Paket masuk'
                          : 'Stok masuk',
                    ),
                  ),
                ),
                if (hasPackage && !tracksShelfLife) ...[
                  const SizedBox(height: 7),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => _runAction(context, onReceipt),
                      icon: const Icon(Icons.add_box_outlined, size: 17),
                      label: const Text('Stok masuk'),
                    ),
                  ),
                ],
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _runAction(context, onShelfLife),
                    icon: const Icon(Icons.timelapse_rounded, size: 17),
                    label: Text(
                      tracksShelfLife ? 'Ubah masa simpan' : 'Atur masa simpan',
                    ),
                  ),
                ),
                if (!tracksShelfLife) ...[
                  const SizedBox(height: 7),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => _runAction(context, onAdjustment),
                      icon: const Icon(Icons.tune_rounded, size: 17),
                      label: const Text('Sesuaikan'),
                    ),
                  ),
                ],
                const SizedBox(height: 7),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _runAction(context, onReorderLevel),
                    icon: const Icon(Icons.notifications_active_outlined,
                        size: 17),
                    label: const Text('Stok minimum'),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Tutup'),
        ),
      ],
    );
  }
}

class _DiscountPresetDialog extends StatefulWidget {
  const _DiscountPresetDialog({required this.menuItems});

  final List<Product> menuItems;

  @override
  State<_DiscountPresetDialog> createState() => _DiscountPresetDialogState();
}

class _DiscountPresetDialogState extends State<_DiscountPresetDialog> {
  final _name = TextEditingController();
  final _value = TextEditingController();
  String _type = 'PERCENT';
  DateTime? _startDate;
  DateTime? _endDate;
  List<String> _menuCodes = const [];
  String? _error;

  DateTime _dateOnly(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  @override
  void dispose() {
    _name.dispose();
    _value.dispose();
    super.dispose();
  }

  Future<void> _chooseDate({required bool start}) async {
    final now = DateTime.now();
    final initial = start
        ? (_startDate ?? _dateOnly(now))
        : (_endDate ?? _startDate ?? _dateOnly(now));
    final selected = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: start ? 'Pilih tanggal mulai' : 'Pilih tanggal berakhir',
    );
    if (selected == null || !mounted) return;
    setState(() {
      if (start) {
        _startDate = _dateOnly(selected);
        if (_endDate != null && _endDate!.isBefore(_startDate!)) {
          _endDate = _startDate;
        }
      } else {
        _endDate = _dateOnly(selected);
      }
      _error = null;
    });
  }

  String _formatDate(DateTime? date) => date == null
      ? 'Pilih tanggal'
      : MaterialLocalizations.of(context).formatMediumDate(date);

  Future<void> _chooseMenus() async {
    final selected = await showDialog<List<String>>(
      context: context,
      builder: (context) => _DiscountMenuPicker(
        menuItems: widget.menuItems.where((item) => item.available).toList(),
        selectedCodes: _menuCodes,
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _menuCodes = selected;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final dateRangeInvalid = _startDate != null &&
        _endDate != null &&
        _endDate!.isBefore(_startDate!);
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      title: const Text('Diskon baru'),
      content: SizedBox(
        width: size.width < 520 ? size.width * .88 : 440,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: size.height * .62),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Nama diskon',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Nama'),
                ),
                const SizedBox(height: 18),
                const Text('Nilai diskon',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _type,
                  decoration: const InputDecoration(labelText: 'Jenis'),
                  items: const [
                    DropdownMenuItem(
                        value: 'PERCENT', child: Text('Persentase')),
                    DropdownMenuItem(
                        value: 'FIXED_AMOUNT', child: Text('Nominal tetap')),
                  ],
                  onChanged: (value) =>
                      setState(() => _type = value ?? 'PERCENT'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _value,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: _type == 'PERCENT' ? 'Persen (1–100)' : 'Rupiah',
                  ),
                ),
                const SizedBox(height: 18),
                const Text('Periode',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text('Tanggal mengikuti zona waktu perangkat.'),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey('discount-start-date'),
                  onPressed: () => _chooseDate(start: true),
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text('Mulai · ${_formatDate(_startDate)}'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('discount-end-date'),
                  onPressed: () => _chooseDate(start: false),
                  icon: const Icon(Icons.event_outlined),
                  label: Text(
                      'Berakhir (termasuk tanggal ini) · ${_formatDate(_endDate)}'),
                ),
                if (dateRangeInvalid)
                  const Text(
                      'Tanggal akhir harus sama atau setelah tanggal mulai.',
                      style: TextStyle(color: AppPalette.danger)),
                const SizedBox(height: 18),
                const Text('Menu yang mendapat diskon',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey('discount-menu-picker'),
                  onPressed: _chooseMenus,
                  icon: const Icon(Icons.restaurant_menu_outlined),
                  label: Text(_menuCodes.isEmpty
                      ? 'Semua menu'
                      : '${_menuCodes.length} menu dipilih'),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!,
                      key: const ValueKey('discount-form-error'),
                      style: const TextStyle(color: AppPalette.danger)),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal')),
        FilledButton(
          key: const ValueKey('discount-save'),
          onPressed: () {
            final value = int.tryParse(_value.text.trim());
            if (_name.text.trim().isEmpty ||
                value == null ||
                value < 0 ||
                dateRangeInvalid ||
                _startDate == null ||
                _endDate == null ||
                (_type == 'PERCENT' && (value < 1 || value > 100))) {
              setState(
                  () => _error = 'Periksa nama, nilai, dan rentang tanggal.');
              return;
            }
            final start = _dateOnly(_startDate!);
            final endExclusive = DateTime(
              _endDate!.year,
              _endDate!.month,
              _endDate!.day + 1,
            );
            Navigator.pop(context, {
              'name': _name.text.trim(),
              'type': _type,
              'value': value,
              'startsAt': start.toUtc().toIso8601String(),
              'endsAt': endExclusive.toUtc().toIso8601String(),
              'menuCodes': [..._menuCodes]..sort(),
              'isActive': true,
            });
          },
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}

class _DiscountMenuPicker extends StatefulWidget {
  const _DiscountMenuPicker({
    required this.menuItems,
    required this.selectedCodes,
  });

  final List<Product> menuItems;
  final List<String> selectedCodes;

  @override
  State<_DiscountMenuPicker> createState() => _DiscountMenuPickerState();
}

class _DiscountMenuPickerState extends State<_DiscountMenuPicker> {
  final _search = TextEditingController();
  late final Set<String> _selected;
  late bool _all;

  @override
  void initState() {
    super.initState();
    _all = widget.selectedCodes.isEmpty;
    _selected = widget.selectedCodes.toSet();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final items = widget.menuItems
        .where((item) =>
            query.isEmpty ||
            item.name.toLowerCase().contains(query) ||
            item.id.toLowerCase().contains(query))
        .toList(growable: false);
    return AlertDialog(
      title: const Text('Pilih menu'),
      content: SizedBox(
        width: 420,
        height: MediaQuery.sizeOf(context).height * .55,
        child: Column(
          children: [
            TextField(
              key: const ValueKey('discount-menu-search'),
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Cari menu',
              ),
            ),
            CheckboxListTile(
              key: const ValueKey('discount-all-menus'),
              value: _all,
              title: const Text('Semua menu'),
              controlAffinity: ListTileControlAffinity.leading,
              onChanged: (_) => setState(() {
                _all = true;
                _selected.clear();
              }),
            ),
            const Divider(height: 1),
            Expanded(
              child: items.isEmpty
                  ? Center(
                      child: Text(widget.menuItems.isEmpty
                          ? 'Belum ada menu aktif.'
                          : 'Menu tidak ditemukan.'),
                    )
                  : ListView.builder(
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final item = items[index];
                        final checked = _all || _selected.contains(item.id);
                        return CheckboxListTile(
                          key: ValueKey('discount-menu-${item.id}'),
                          value: checked,
                          title: Text(item.name),
                          controlAffinity: ListTileControlAffinity.leading,
                          onChanged: (_) => setState(() {
                            if (_all) {
                              _all = false;
                              _selected
                                ..clear()
                                ..addAll(widget.menuItems
                                    .map((menu) => menu.id)
                                    .where((code) => code != item.id));
                            } else if (!_selected.add(item.id)) {
                              _selected.remove(item.id);
                            }
                            if (_selected.length == widget.menuItems.length) {
                              _all = true;
                              _selected.clear();
                            }
                          }),
                        );
                      },
                    ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(_all
                  ? 'Semua menu aktif dipilih'
                  : '${_selected.length} menu dipilih'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal')),
        FilledButton(
          key: const ValueKey('discount-menu-done'),
          onPressed: () => Navigator.pop(
            context,
            _all ? <String>[] : _selected.toList()
              ..sort(),
          ),
          child: const Text('Pilih'),
        ),
      ],
    );
  }
}

typedef _NewInventoryItem = ({
  String name,
  String baseUnit,
  String category,
  String? packageLabel,
  double? packageQuantity,
  int? openedShelfLifeDays,
  String type,
  int initialPackageCount,
  int initialPackageCost,
  Map<String, String> nutrition,
  bool clearNutrition,
  String? nutritionSource,
  String? beanSpecies,
  String? roastLevel,
  String? process,
  int? altitudeMaslMin,
  int? altitudeMaslMax,
});

class _InventoryItemDialog extends StatefulWidget {
  const _InventoryItemDialog({
    this.item,
    required this.readLabelLines,
    this.beanMode = false,
  });

  final Map<String, dynamic>? item;
  final NutritionLabelReader readLabelLines;

  /// True untuk form biji kopi: profil biji terbuka, label nutrisi disembunyikan.
  final bool beanMode;

  @override
  State<_InventoryItemDialog> createState() => _InventoryItemDialogState();
}

class _InventoryItemDialogState extends State<_InventoryItemDialog> {
  static const _mobileBreakpoint = 520.0;
  static const _nutritionFields = <(String, String, String)>[
    ('energi', 'Energi', 'kcal'),
    ('protein', 'Protein', 'g'),
    ('lemak', 'Lemak', 'g'),
    ('lemakJenuh', 'Lemak jenuh', 'g'),
    ('kolesterol', 'Kolesterol', 'mg'),
    ('kalsium', 'Kalsium', 'mg'),
    ('karbohidrat', 'Karbohidrat', 'g'),
    ('gula', 'Gula', 'g'),
    ('serat', 'Serat', 'g'),
    ('sodium', 'Sodium', 'mg'),
  ];

  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _category = TextEditingController();
  final _packageLabel = TextEditingController();
  final _packageQuantity = TextEditingController();
  final _packageCount = TextEditingController();
  final _openedShelfLifeDays = TextEditingController();
  final _servingSize = TextEditingController();
  final _initialCost = TextEditingController();
  final _process = TextEditingController();
  final _altitudeMin = TextEditingController();
  final _altitudeMax = TextEditingController();
  final _nutrition = <TextEditingController>[];
  String _unit = 'GRAM';
  bool _clearNutrition = false;
  String _type = 'UNCATEGORIZED';
  String? _beanSpecies;
  String? _roastLevel;
  bool _scanningLabel = false;
  Map<String, String> _photoValues = const {};
  String? _ocrMessage;

  @override
  void initState() {
    super.initState();
    _nutrition.addAll(_nutritionFields.map((_) => TextEditingController()));
    final item = widget.item;
    if (item == null) {
      if (widget.beanMode) {
        _category.text = 'Kopi';
        _type = 'FOOD';
      }
      return;
    }
    _name.text = item['name']?.toString() ?? '';
    _category.text = item['category']?.toString() ?? '';
    _type = item['type']?.toString() ?? 'UNCATEGORIZED';
    _unit = item['baseUnit']?.toString() ?? 'GRAM';
    _packageLabel.text = item['packageLabel']?.toString() ?? '';
    _packageQuantity.text = item['packageQuantity']?.toString() ?? '';
    _openedShelfLifeDays.text = item['openedShelfLifeDays']?.toString() ?? '';
    _beanSpecies = item['beanSpecies']?.toString();
    _roastLevel = item['roastLevel']?.toString();
    _process.text = item['process']?.toString() ?? '';
    _altitudeMin.text = item['altitudeMaslMin']?.toString() ?? '';
    _altitudeMax.text = item['altitudeMaslMax']?.toString() ?? '';
    final nutrition = item['nutrition'];
    if (nutrition is Map) {
      _servingSize.text = nutrition['takaranSaji']?.toString() ?? '';
      for (var index = 0; index < _nutritionFields.length; index++) {
        _nutrition[index].text =
            nutrition[_nutritionFields[index].$1]?.toString() ?? '';
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _category.dispose();
    _packageLabel.dispose();
    _packageQuantity.dispose();
    _packageCount.dispose();
    _openedShelfLifeDays.dispose();
    _servingSize.dispose();
    _initialCost.dispose();
    _process.dispose();
    _altitudeMin.dispose();
    _altitudeMax.dispose();
    for (final controller in _nutrition) {
      controller.dispose();
    }
    super.dispose();
  }

  double _numberForItem(Object? raw) =>
      raw is num ? raw.toDouble() : double.tryParse(raw?.toString() ?? '') ?? 0;

  String _formatInventoryQuantity(Object? raw) {
    final value = raw is num
        ? raw.toDouble()
        : double.tryParse(raw?.toString() ?? '') ?? 0;
    return value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value
            .toStringAsFixed(3)
            .replaceFirst(RegExp(r'0+$'), '')
            .replaceFirst(RegExp(r'\.$'), '');
  }

  int get _packageCountValue => int.tryParse(_packageCount.text.trim()) ?? 0;

  double get _packageQuantityValue => _type == 'PACKAGING'
      ? 1
      : double.tryParse(_packageQuantity.text.trim()) ?? 0;

  bool get _tracksOpeningPackages =>
      _openedShelfLifeDays.text.trim().isNotEmpty;

  double get _openingStockValue => _hasPackageDetails
      ? _packageCountValue * _packageQuantityValue
      : _type == 'PACKAGING'
          ? _packageCountValue.toDouble()
          : 0;

  int? get _initialPurchaseCost => parseRupiahInput(_initialCost.text);

  double? get _initialUnitCost {
    final purchaseCost = _initialPurchaseCost;
    if (purchaseCost == null || !_hasPackageDetails) return null;
    final packageQuantity = _packageQuantityValue;
    return packageQuantity <= 0 ? null : purchaseCost / packageQuantity;
  }

  int get _initialTotalCost {
    final packageCost = _initialPurchaseCost;
    if (!_hasPackageDetails || packageCost == null) return 0;
    return packageCost * _packageCountValue;
  }

  String _formatUnitCost(double amount) => formatRupiahDecimal(amount);

  String get _openingUnitCostLabel => _hasPackageDetails
      ? 'Biaya bahan per 1 $_unitLabel ≈ ${_initialUnitCost == null ? '—' : _formatUnitCost(_initialUnitCost!)}'
      : 'Biaya bahan beli per 1 $_unitLabel';

  String get _openingStockLabel {
    final value = _openingStockValue;
    return value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value
            .toStringAsFixed(3)
            .replaceFirst(RegExp(r'0+$'), '')
            .replaceFirst(RegExp(r'\.$'), '');
  }

  String get _unitLabel => _unit == 'GRAM'
      ? 'g'
      : _unit == 'MILLILITER'
          ? 'ml'
          : 'pcs';

  bool get _hasPackageDetails => _type == 'PACKAGING'
      ? _packageLabel.text.trim().isNotEmpty
      : _packageLabel.text.trim().isNotEmpty &&
          _packageQuantity.text.trim().isNotEmpty;

  Map<String, String> get _nutritionValues {
    final values = <String, String>{};
    for (var index = 0; index < _nutritionFields.length; index++) {
      final text = _nutrition[index].text.trim();
      if (text.isNotEmpty) {
        values[_nutritionFields[index].$1] = text;
      }
    }
    final servingSize = _servingSize.text.trim();
    if (servingSize.isNotEmpty) values['takaranSaji'] = servingSize;
    return values;
  }

  Widget _sectionLabel(String title, {String? trailing}) => Row(
        children: [
          Text(title,
              style: const TextStyle(
                color: AppPalette.turquoise,
                fontSize: 9,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.1,
              )),
          if (trailing != null) ...[
            const SizedBox(width: 6),
            Text(trailing,
                style: const TextStyle(
                  color: AppPalette.inkFaint,
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                )),
          ],
        ],
      );

  String _valueOf(String key) => key == 'takaranSaji'
      ? _servingSize.text.trim()
      : _nutrition[_nutritionFields.indexWhere((field) => field.$1 == key)]
          .text
          .trim();

  /// Shows "dari foto" only while the scanned value is still untouched.
  String? _photoBadge(String key) =>
      _photoValues[key] != null && _photoValues[key] == _valueOf(key)
          ? 'dari foto'
          : null;

  Future<void> _scanNutritionLabel() async {
    setState(() {
      _scanningLabel = true;
      _ocrMessage = null;
    });
    try {
      final draft = NutritionLabelParser.parse(await widget.readLabelLines());
      if (!mounted) return;
      final values = <String, String>{};
      if (draft.takaranSaji != null) {
        _servingSize.text = draft.takaranSaji!;
        values['takaranSaji'] = draft.takaranSaji!;
      }
      if (draft.gula != null) {
        values['gula'] = draft.gula!;
        _nutrition[_nutritionFields.indexWhere((field) => field.$1 == 'gula')]
            .text = draft.gula!;
      }
      setState(() {
        _scanningLabel = false;
        _photoValues = values;
        _ocrMessage = switch (draft.status) {
          NutritionDraftStatus.ok =>
            'Terisi dari foto. Periksa angkanya sebelum menyimpan.',
          NutritionDraftStatus.partial =>
            'Sebagian terisi dari foto. Lengkapi field yang masih kosong.',
          NutritionDraftStatus.ambiguous => draft.warnings.isEmpty
              ? 'Label tidak pasti. Periksa dan isi manual.'
              : 'Label tidak pasti (${draft.warnings.join('; ')}). Periksa manual.',
          NutritionDraftStatus.missing =>
            'Tabel gizi tidak terbaca. Coba foto ulang atau isi manual.',
        };
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _scanningLabel = false;
        _ocrMessage = error is UnsupportedError
            ? 'Foto label hanya tersedia di Android atau iOS.'
            : 'Foto label gagal dibaca. Coba lagi.';
      });
    }
  }

  bool get _nutritionUnchanged {
    final original = widget.item?['nutrition'];
    if (original is! Map || original.length != _nutritionValues.length) {
      return false;
    }
    for (final entry in _nutritionValues.entries) {
      if (original[entry.key]?.toString() != entry.value) return false;
    }
    return true;
  }

  String? get _nutritionSourceForSave {
    if (_clearNutrition || _nutritionValues.isEmpty) return null;
    if (_nutritionUnchanged && widget.item?['nutritionSource'] != null) {
      return widget.item!['nutritionSource'].toString();
    }
    final fromPhoto = _photoValues.entries.any(
      (entry) => _valueOf(entry.key) == entry.value,
    );
    return fromPhoto ? 'LABEL_OCR' : 'LABEL_MANUAL';
  }

  /// Bahan lama yang sudah punya label nutrisi tetap menampilkan bagian itu,
  /// termasuk pada form biji kopi, agar datanya dapat diperiksa dan diubah.
  bool get _showsStoredNutrition {
    final nutrition = widget.item?['nutrition'];
    return widget.item != null && nutrition is Map && nutrition.isNotEmpty;
  }

  String get _dialogTitle {
    if (widget.beanMode) {
      return widget.item == null ? 'Tambah biji kopi' : 'Edit biji kopi';
    }
    return widget.item == null ? 'Tambah bahan baku' : 'Edit bahan baku';
  }

  String get _saveLabel {
    if (widget.item != null) return 'Simpan perubahan';
    return widget.beanMode ? 'Simpan biji kopi' : 'Simpan bahan';
  }

  @override
  Widget build(BuildContext context) {
    final viewport = MediaQuery.sizeOf(context);
    final isEditing = widget.item != null;
    final isMobile = viewport.width < _mobileBreakpoint;
    final fields = Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionLabel('IDENTITAS BAHAN'),
          const SizedBox(height: 6),
          TextFormField(
            controller: _name,
            maxLength: 160,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Nama bahan'),
            validator: (value) => (value?.trim().isEmpty ?? true)
                ? 'Nama bahan wajib diisi'
                : null,
          ),
          const SizedBox(height: 9),
          TextFormField(
            controller: _category,
            maxLength: 80,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Kategori bahan',
              hintText: 'Contoh: Susu, kopi, sirup',
            ),
            validator: (value) => (value?.trim().isEmpty ?? true)
                ? 'Kategori bahan wajib diisi'
                : null,
          ),
          if (!widget.beanMode) ...[
            const SizedBox(height: 9),
            DropdownButtonFormField<String>(
              key: ValueKey('inventory-type-$_type'),
              initialValue: _type,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Jenis bahan'),
              items: const [
                DropdownMenuItem(value: 'FOOD', child: Text('Bahan pangan')),
                DropdownMenuItem(value: 'PACKAGING', child: Text('Kemasan')),
                DropdownMenuItem(
                  value: 'UNCATEGORIZED',
                  child: Text('Belum diklasifikasi'),
                ),
              ],
              onChanged: (value) => setState(() {
                _type = value ?? 'UNCATEGORIZED';
                if (_type == 'PACKAGING' && widget.item == null) {
                  _unit = 'EACH';
                }
              }),
              validator: (value) {
                if (value != 'PACKAGING' || widget.item == null) return null;
                if (widget.item?['openedShelfLifeDays'] != null ||
                    (widget.item?['packageLots'] as List<dynamic>? ?? const [])
                        .any((lot) =>
                            lot is Map &&
                            (lot['sealedCount'] as num? ?? 0) > 0) ||
                    (widget.item?['openedPackages'] as List<dynamic>? ??
                            const [])
                        .any((package) =>
                            package is Map && package['status'] == 'OPEN')) {
                  return 'Selesaikan pelacakan masa simpan sebelum memilih Kemasan';
                }
                return null;
              },
            ),
          ],
          const SizedBox(height: 9),
          DropdownButtonFormField<String>(
            key: ValueKey('inventory-unit-$_unit'),
            initialValue: _unit,
            decoration: const InputDecoration(labelText: 'Satuan dasar'),
            items: const [
              DropdownMenuItem(value: 'GRAM', child: Text('Gram (g)')),
              DropdownMenuItem(
                  value: 'MILLILITER', child: Text('Mililiter (ml)')),
              DropdownMenuItem(value: 'EACH', child: Text('Satuan (pcs)')),
            ],
            onChanged: (value) => setState(() => _unit = value ?? 'GRAM'),
            validator: (value) {
              if (widget.item == null || value == widget.item?['baseUnit']) {
                return null;
              }
              if (_numberForItem(widget.item?['onHand']) > 0) {
                return 'Satuan tidak bisa diubah saat stok masih ada';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          if (_type != 'PACKAGING') _sectionLabel('KEMASAN BAHAN'),
          if (_type == 'PACKAGING') _sectionLabel('SATUAN KEMASAN'),
          const SizedBox(height: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const ValueKey('inventory-package-label'),
                controller: _packageLabel,
                enabled:
                    !isEditing || widget.item?['openedShelfLifeDays'] == null,
                maxLength: 40,
                onChanged: (_) {
                  _formKey.currentState?.validate();
                  setState(() {});
                },
                decoration: InputDecoration(
                  labelText:
                      _type == 'PACKAGING' ? 'Nama unit' : 'Nama kemasan',
                  hintText: _type == 'PACKAGING'
                      ? 'cup, tutup, sedotan'
                      : 'box, botol, pack',
                  helperText: _type == 'PACKAGING'
                      ? 'Satuan stok dicatat satu per unit dasar ($_unitLabel).'
                      : null,
                ),
                validator: (value) {
                  final hasLabel = (value ?? '').trim().isNotEmpty;
                  if (!hasLabel && (_type == 'PACKAGING' || !isEditing)) {
                    return _type == 'PACKAGING'
                        ? 'Nama unit kemasan wajib diisi'
                        : 'Nama kemasan wajib diisi';
                  }
                  if (_type != 'PACKAGING' &&
                      hasLabel != _packageQuantity.text.trim().isNotEmpty) {
                    return 'Isi nama kemasan dan isinya';
                  }
                  return null;
                },
              ),
              if (_type != 'PACKAGING') ...[
                const SizedBox(height: 9),
                TextFormField(
                  key: const ValueKey('inventory-package-quantity'),
                  controller: _packageQuantity,
                  enabled:
                      !isEditing || widget.item?['openedShelfLifeDays'] == null,
                  maxLength: 14,
                  onChanged: (_) {
                    _formKey.currentState?.validate();
                    if (_openingStockValue <= 0) _initialCost.clear();
                    setState(() {});
                  },
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                        RegExp(r'^\d*\.?\d{0,3}')),
                  ],
                  decoration: InputDecoration(
                    labelText: 'Isi per kemasan',
                    suffixText: _unit == 'GRAM'
                        ? 'g'
                        : _unit == 'MILLILITER'
                            ? 'ml'
                            : 'pcs',
                  ),
                  validator: (value) {
                    final text = (value ?? '').trim();
                    final hasLabel = _packageLabel.text.trim().isNotEmpty;
                    if (_type == 'PACKAGING' && !hasLabel && text.isEmpty) {
                      return null;
                    }
                    if (!isEditing && text.isEmpty && _type != 'PACKAGING') {
                      return 'Isi per kemasan wajib diisi';
                    }
                    if (hasLabel != text.isNotEmpty) {
                      return 'Isi nama kemasan dan isinya';
                    }
                    if (text.isEmpty) return null;
                    final amount = double.tryParse(text);
                    if (amount == null || amount <= 0 || amount > 100000000) {
                      return 'Isi harus lebih dari nol';
                    }
                    if (_openingStockValue > 100000000) {
                      return 'Total stok maksimal 100.000.000';
                    }
                    if (_unit == 'EACH' && amount != amount.roundToDouble()) {
                      return 'Isi pcs harus bilangan bulat';
                    }
                    return null;
                  },
                ),
              ],
            ],
          ),
          if (_hasPackageDetails && _type != 'PACKAGING') ...[
            const SizedBox(height: 12),
            TextFormField(
              key: const ValueKey('inventory-opened-shelf-life-days'),
              controller: _openedShelfLifeDays,
              enabled:
                  !isEditing || widget.item?['openedShelfLifeDays'] == null,
              maxLength: 4,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) {
                _formKey.currentState?.validate();
                setState(() {});
              },
              decoration: InputDecoration(
                labelText: 'Masa simpan setelah dibuka (hari)',
                helperText: _tracksOpeningPackages
                    ? 'Contoh: 3 = gunakan isi kemasan dalam 3 hari setelah dibuka.'
                    : 'Opsional. Isi jika bahan punya batas masa simpan setelah dibuka.',
              ),
              validator: (value) {
                final text = (value ?? '').trim();
                if (text.isEmpty) return null;
                final days = int.tryParse(text);
                if (days == null || days < 1 || days > 3650) {
                  return 'Masukkan masa simpan 1–3650 hari';
                }
                return null;
              },
            ),
          ],
          if (isEditing && widget.item?['openedShelfLifeDays'] != null)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Ukuran kemasan dan masa simpan yang sudah dilacak tidak dapat diubah dari form ini. Gunakan menu masa simpan untuk mengubahnya dengan aman.',
                style: TextStyle(color: AppPalette.inkFaint, fontSize: 11),
              ),
            ),
          if (isEditing)
            Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 10),
              child: Text(
                'Stok dan biaya rata-rata diubah lewat stok masuk atau penyesuaian agar riwayat tetap akurat. Stok saat ini: ${_formatInventoryQuantity(widget.item?['onHand'])} $_unitLabel.',
                style:
                    const TextStyle(color: AppPalette.inkFaint, fontSize: 11),
              ),
            ),
          if (!isEditing) ...[
            const SizedBox(height: 16),
            _sectionLabel('STOK & BIAYA BELI AWAL'),
            const SizedBox(height: 6),
            if (_hasPackageDetails && _type != 'PACKAGING') ...[
              TextFormField(
                key: const ValueKey('inventory-package-count'),
                controller: _packageCount,
                maxLength: 10,
                onChanged: (_) {
                  if (_openingStockValue <= 0) _initialCost.clear();
                  _formKey.currentState?.validate();
                  setState(() {});
                },
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: _tracksOpeningPackages
                      ? 'Jumlah kemasan tersegel'
                      : 'Jumlah kemasan',
                  suffixText: _packageLabel.text.trim(),
                  helperText: _tracksOpeningPackages
                      ? 'Hitung kemasan yang masih tertutup; tidak perlu menuang atau menimbang.'
                      : 'Jumlah kemasan × isi per kemasan',
                ),
                validator: (value) {
                  final text = (value ?? '').trim();
                  if (text.isEmpty) return 'Jumlah kemasan wajib diisi';
                  final count = int.tryParse(text);
                  if (count == null || count < 1 || count > 100000000) {
                    return 'Jumlah kemasan minimal 1 dan maksimal 100.000.000';
                  }
                  if (_openingStockValue > 100000000) {
                    return 'Total stok maksimal 100.000.000';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 9),
              TextFormField(
                key: const ValueKey('inventory-opening-unit-cost'),
                controller: _initialCost,
                maxLength: 10,
                onChanged: (_) {
                  _formKey.currentState?.validate();
                  setState(() {});
                },
                keyboardType: TextInputType.number,
                inputFormatters: [RupiahInputFormatter()],
                decoration: InputDecoration(
                  labelText: 'Harga beli per ${_packageLabel.text.trim()} (Rp)',
                  helperText:
                      'Masukkan harga yang dibayar untuk satu kemasan. Contoh: 36.000',
                ),
                validator: (value) {
                  final text = value?.trim() ?? '';
                  final cost = parseRupiahInput(text);
                  if (cost == null) return 'Harga beli per kemasan wajib diisi';
                  if (cost <= 0 || cost > 2147483647) {
                    return 'Harga harus antara Rp1 dan Rp2.147.483.647';
                  }
                  if (_initialTotalCost > 999999999999) {
                    return 'Total nilai stok awal melebihi batas penyimpanan';
                  }
                  return null;
                },
              ),
              if (_initialPurchaseCost != null && _packageQuantityValue > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: Text(
                    _openingUnitCostLabel,
                    style: const TextStyle(
                      color: AppPalette.inkFaint,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Text(
                  'Stok awal $_openingStockLabel $_unitLabel${_initialPurchaseCost == null ? '' : ' · nilai ${formatRupiah(_initialTotalCost)}'}',
                  key: const ValueKey('inventory-opening-stock-preview'),
                  style: const TextStyle(
                    color: AppPalette.roast,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
            if (_type == 'PACKAGING') ...[
              TextFormField(
                key: const ValueKey('inventory-packaging-opening-count'),
                controller: _packageCount,
                maxLength: 10,
                onChanged: (_) {
                  _formKey.currentState?.validate();
                  setState(() {});
                },
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'Stok awal ($_unitLabel)',
                  suffixText: _packageLabel.text.trim(),
                  helperText: 'Jumlah unit kemasan yang tersedia saat ini.',
                ),
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.isEmpty) return null;
                  final amount = int.tryParse(text);
                  if (amount == null || amount < 0 || amount > 100000000) {
                    return 'Stok harus antara 0 dan 100.000.000';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 9),
              TextFormField(
                key: const ValueKey('inventory-packaging-opening-cost'),
                controller: _initialCost,
                maxLength: 10,
                onChanged: (_) {
                  _formKey.currentState?.validate();
                  setState(() {});
                },
                keyboardType: TextInputType.number,
                inputFormatters: [RupiahInputFormatter()],
                decoration: const InputDecoration(
                  labelText: 'Total harga beli stok awal (Rp)',
                  helperText:
                      'Harga yang dibayar untuk seluruh stok awal. Contoh: 200 cup seharga 60.000.',
                ),
                validator: (value) {
                  final count = int.tryParse(_packageCount.text.trim()) ?? 0;
                  final cost = parseRupiahInput(value ?? '');
                  if (count > 0 && (cost == null || cost <= 0)) {
                    return 'Total harga beli wajib diisi jika stok awal diisi';
                  }
                  if (cost != null && cost > 2147483647) {
                    return 'Total harga melebihi batas penyimpanan';
                  }
                  return null;
                },
              ),
              if (_initialPurchaseCost != null && _packageCountValue > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: Text(
                    'Biaya per ${_packageLabel.text.trim().isEmpty ? 'unit' : _packageLabel.text.trim()} ≈ ${formatRupiahDecimal(_initialPurchaseCost! / _packageCountValue)}',
                    style: const TextStyle(
                      color: AppPalette.inkFaint,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 16),
          ],
          if (widget.beanMode) ...[
            const SizedBox(height: 16),
            _sectionLabel('PROFIL BIJI KOPI'),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              key: const ValueKey('inventory-bean-species'),
              initialValue: _beanSpecies,
              decoration: const InputDecoration(labelText: 'Jenis biji'),
              items: const [
                DropdownMenuItem(value: 'ARABIKA', child: Text('Arabika')),
                DropdownMenuItem(value: 'ROBUSTA', child: Text('Robusta')),
                DropdownMenuItem(value: 'LIBERIKA', child: Text('Liberika')),
                DropdownMenuItem(value: 'BLEND', child: Text('Blend')),
                DropdownMenuItem(value: 'OTHER', child: Text('Lainnya')),
              ],
              onChanged: (value) => setState(() => _beanSpecies = value),
              // Hanya bahan baru yang wajib memilih jenis biji. Bahan lama
              // berkategori Kopi tetap bisa disimpan tanpa mengisinya.
              validator: (value) => widget.beanMode &&
                      widget.item == null &&
                      (value == null || value.trim().isEmpty)
                  ? 'Jenis biji wajib dipilih'
                  : null,
            ),
            const SizedBox(height: 9),
            DropdownButtonFormField<String>(
              key: const ValueKey('inventory-roast-level'),
              initialValue: _roastLevel,
              decoration: const InputDecoration(labelText: 'Tingkat sangrai'),
              items: const [
                DropdownMenuItem(value: 'LIGHT', child: Text('Light')),
                DropdownMenuItem(value: 'MEDIUM', child: Text('Medium')),
                DropdownMenuItem(value: 'DARK', child: Text('Dark')),
              ],
              onChanged: (value) => setState(() => _roastLevel = value),
            ),
            const SizedBox(height: 9),
            TextFormField(
              key: const ValueKey('inventory-bean-process'),
              controller: _process,
              maxLength: 40,
              decoration: const InputDecoration(
                labelText: 'Proses (opsional)',
                helperText: 'Natural, washed, honey',
              ),
            ),
            const SizedBox(height: 9),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    key: const ValueKey('inventory-bean-altitude-min'),
                    controller: _altitudeMin,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Ketinggian min',
                      suffixText: 'mdpl',
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: TextFormField(
                    key: const ValueKey('inventory-bean-altitude-max'),
                    controller: _altitudeMax,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Ketinggian maks',
                      suffixText: 'mdpl',
                    ),
                  ),
                ),
              ],
            ),
          ],
          if ((!widget.beanMode || _showsStoredNutrition) &&
              _type != 'PACKAGING')
            ExpansionTile(
              key: const ValueKey('inventory-nutrition-section'),
              initiallyExpanded: widget.beanMode && _showsStoredNutrition,
              shape: const Border(),
              collapsedShape: const Border(),
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(top: 4),
              title: _sectionLabel('LABEL NUTRISI', trailing: 'opsional'),
              subtitle: const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Text('Isi nilai per takaran saji sesuai label kemasan',
                    style: TextStyle(color: AppPalette.inkFaint, fontSize: 10)),
              ),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    key: const ValueKey('inventory-nutrition-ocr'),
                    onPressed: _scanningLabel ? null : _scanNutritionLabel,
                    icon: _scanningLabel
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.photo_camera_outlined, size: 18),
                    label: const Text('Foto Label Gizi'),
                  ),
                ),
                if (_ocrMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _ocrMessage!,
                      style: const TextStyle(
                        color: AppPalette.inkFaint,
                        fontSize: 10,
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: TextFormField(
                    controller: _servingSize,
                    maxLength: 80,
                    decoration: InputDecoration(
                      labelText: 'Takaran saji (contoh: 100 ml)',
                      helperText: _photoBadge('takaranSaji'),
                    ),
                  ),
                ),
                for (var row = 0; row < _nutritionFields.length; row += 2)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 9),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var index = row;
                            index < row + 2 && index < _nutritionFields.length;
                            index++) ...[
                          if (index > row) const SizedBox(width: 9),
                          Expanded(
                            child: TextFormField(
                              controller: _nutrition[index],
                              maxLength: 60,
                              decoration: InputDecoration(
                                labelText:
                                    '${_nutritionFields[index].$2} (${_nutritionFields[index].$3})',
                                helperText: _photoBadge(
                                    _nutritionFields[index].$1),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          if (isEditing && (!widget.beanMode || _showsStoredNutrition))
            CheckboxListTile(
              key: const ValueKey('inventory-clear-nutrition'),
              contentPadding: EdgeInsets.zero,
              value: _clearNutrition,
              title: const Text('Hapus semua data label nutrisi'),
              onChanged: (value) =>
                  setState(() => _clearNutrition = value == true),
            ),
        ],
      ),
    );
    final actions = [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      FilledButton.icon(
        key: const ValueKey('inventory-save'),
        onPressed: () {
          if (!_formKey.currentState!.validate()) return;
          final _NewInventoryItem draft = (
            name: _name.text.trim(),
            baseUnit: _unit,
            category: _category.text.trim(),
            packageLabel: _packageLabel.text.trim().isEmpty
                ? (_type == 'PACKAGING' ? 'unit' : null)
                : _packageLabel.text.trim(),
            packageQuantity: _type == 'PACKAGING'
                ? 1
                : _packageQuantity.text.trim().isEmpty
                    ? null
                    : double.parse(_packageQuantity.text.trim()),
            openedShelfLifeDays:
                _type == 'PACKAGING' || _openedShelfLifeDays.text.trim().isEmpty
                    ? null
                    : int.parse(_openedShelfLifeDays.text.trim()),
            type: _type,
            initialPackageCount: isEditing
                ? 0
                : _type == 'PACKAGING'
                    ? _packageCountValue
                    : _hasPackageDetails
                        ? _packageCountValue
                        : 0,
            initialPackageCost: isEditing ||
                    (_type != 'PACKAGING' && !_hasPackageDetails) ||
                    (_type == 'PACKAGING' && _packageCountValue == 0)
                ? 0
                : _type == 'PACKAGING'
                    ? (_initialPurchaseCost! / _packageCountValue).round()
                    : (_initialPurchaseCost ?? 0),
            nutrition: _nutritionValues,
            clearNutrition: _clearNutrition,
            nutritionSource: _nutritionSourceForSave,
            beanSpecies: _beanSpecies,
            roastLevel: _roastLevel,
            process: _process.text.trim(),
            altitudeMaslMin: int.tryParse(_altitudeMin.text.trim()),
            altitudeMaslMax: int.tryParse(_altitudeMax.text.trim()),
          );
          Navigator.pop(context, draft);
        },
        icon: Icon(isEditing ? Icons.save_outlined : Icons.add, size: 18),
        label: Text(_saveLabel),
      ),
    ];

    if (isMobile) {
      return Dialog.fullscreen(
        backgroundColor: AppPalette.surface,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Tutup form',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        _dialogTitle,
                        style: const TextStyle(
                          color: AppPalette.ink,
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.45,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppPalette.crema,
                        borderRadius: BorderRadius.zero,
                      ),
                      child: Text(
                        isEditing ? 'EDIT' : 'BARU',
                        style: const TextStyle(
                          color: AppPalette.roast,
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          letterSpacing: .7,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 22),
                  children: [
                    fields,
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppPalette.surface,
                    border: Border(
                      top: BorderSide(
                          color: AppPalette.line.withValues(alpha: .7)),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Row(
                      children: [
                        Expanded(child: actions[0]),
                        const SizedBox(width: 10),
                        Expanded(flex: 2, child: actions[1]),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return AlertDialog(
      title: Text(_dialogTitle),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(child: fields),
      ),
      actions: actions,
    );
  }
}

class _ReorderLevelDialog extends StatefulWidget {
  const _ReorderLevelDialog({
    required this.name,
    required this.baseUnit,
    required this.currentStock,
    required this.initialValue,
  });

  final String name;
  final String baseUnit;
  final double currentStock;
  final double initialValue;

  @override
  State<_ReorderLevelDialog> createState() => _ReorderLevelDialogState();
}

class _ReorderLevelDialogState extends State<_ReorderLevelDialog> {
  late final TextEditingController _controller;
  final _formKey = GlobalKey<FormState>();

  String get _unit => switch (widget.baseUnit) {
        'GRAM' => 'g',
        'MILLILITER' => 'ml',
        _ => 'pcs',
      };

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _format(widget.initialValue));
  }

  String _format(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toString();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 390),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: AppPalette.crema,
                            border: Border.all(color: AppPalette.line),
                          ),
                          child: const Icon(
                            Icons.notifications_active_outlined,
                            color: AppPalette.roast,
                            size: 21,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'PENGINGAT PERSEDIAAN',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppPalette.turquoise,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: .8,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                widget.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppPalette.ink,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Tutup',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close_rounded, size: 19),
                        ),
                      ],
                    ),
                    const SizedBox(height: 17),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 13, vertical: 11),
                      decoration: const BoxDecoration(
                        color: AppPalette.surfaceSoft,
                        border: Border(
                          left: BorderSide(color: AppPalette.roast, width: 3),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const Expanded(
                            child: Text(
                              'Stok saat ini',
                              style: TextStyle(
                                color: AppPalette.inkFaint,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            '${_format(widget.currentStock)} $_unit',
                            style: const TextStyle(
                              color: AppPalette.roastDeep,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 13),
                    const Text(
                      'Kamu akan mendapat peringatan saat stok mencapai angka ini.',
                      style: TextStyle(
                        color: AppPalette.inkSoft,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 9),
                    TextFormField(
                      key: const ValueKey('inventory-reorder-level-input'),
                      controller: _controller,
                      maxLength: 17,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp('[0-9.]')),
                      ],
                      decoration: InputDecoration(
                        labelText: 'Ambang stok minimum',
                        suffixText: _unit,
                        counterText: '',
                      ),
                      validator: (value) {
                        final level = double.tryParse(value ?? '');
                        if (level == null ||
                            level < 0 ||
                            level > 99999999999.999) {
                          return 'Ambang harus antara 0 dan 99.999.999.999,999';
                        }
                        final fraction = value?.split('.').last ?? '';
                        if (value?.contains('.') == true &&
                            fraction.length > 3) {
                          return 'Maksimal 3 angka desimal';
                        }
                        if (widget.baseUnit == 'EACH' &&
                            level != level.roundToDouble()) {
                          return 'Ambang satuan harus bilangan bulat';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final saveButton = FilledButton(
                          onPressed: () {
                            if (!_formKey.currentState!.validate()) return;
                            Navigator.pop(
                                context, double.parse(_controller.text));
                          },
                          child: const Text('Simpan batas'),
                        );
                        final cancelButton = TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Batal'),
                        );
                        if (constraints.maxWidth < 300) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              saveButton,
                              Align(
                                alignment: Alignment.centerRight,
                                child: cancelButton,
                              ),
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: cancelButton),
                            const SizedBox(width: 10),
                            Expanded(flex: 2, child: saveButton),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

typedef _PackageReceiptInput = ({
  int count,
  int packageCost,
  DateTime? expiresAt,
  String? reference,
});

class _PackageReceiptDialog extends StatefulWidget {
  const _PackageReceiptDialog({required this.item});
  final Map<String, dynamic> item;

  @override
  State<_PackageReceiptDialog> createState() => _PackageReceiptDialogState();
}

class _PackageReceiptDialogState extends State<_PackageReceiptDialog> {
  final _count = TextEditingController();
  final _packageCost = TextEditingController();
  final _reference = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  DateTime? _expiresAt;
  double get _packageQuantity => _number(widget.item['packageQuantity']);
  bool get _tracksShelfLife => widget.item['openedShelfLifeDays'] is num;
  int? get _cost => parseRupiahInput(_packageCost.text);
  double? get _unitCost =>
      _packageQuantity <= 0 || _cost == null ? null : _cost! / _packageQuantity;

  double _number(Object? value) => inventoryNumber(value);

  String _unitLabel(Object? value) => inventoryUnitLabel(value);

  String _formattedUnitCost(double amount) => formatRupiahDecimal(amount);

  @override
  void dispose() {
    _count.dispose();
    _packageCost.dispose();
    _reference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(_tracksShelfLife
            ? 'Terima paket tersegel'
            : 'Terima stok per kemasan'),
        content: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(
                  'Isi per paket: ${widget.item['packageQuantity']} ${_unitLabel(widget.item['baseUnit'])}'),
              TextFormField(
                key: const ValueKey('inventory-receipt-package-count'),
                controller: _count,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'Jumlah paket'),
                validator: (value) {
                  final count = int.tryParse(value ?? '');
                  return count == null || count < 1 || count > 1000000
                      ? 'Jumlah minimal 1 paket'
                      : null;
                },
              ),
              TextFormField(
                key: const ValueKey('inventory-receipt-package-cost'),
                controller: _packageCost,
                keyboardType: TextInputType.number,
                inputFormatters: [RupiahInputFormatter()],
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText:
                      'Harga beli per ${widget.item['packageLabel'] ?? 'paket'} (Rp)',
                  hintText: 'Contoh: 32.000',
                  helperText:
                      'Masukkan biaya bahan yang dibayar, bukan harga jual.',
                ),
                validator: (value) {
                  final cost = parseRupiahInput(value ?? '');
                  if (cost == null || cost <= 0) {
                    return 'Masukkan harga beli kemasan';
                  }
                  if (cost > 2147483647) {
                    return 'Harga maksimal Rp2.147.483.647';
                  }
                  final count = int.tryParse(_count.text) ?? 1;
                  if (!_tracksShelfLife &&
                      count * _packageQuantity > 100000000) {
                    return 'Jumlah stok masuk maksimal 100.000.000';
                  }
                  final totalCost = cost * count;
                  if (!_tracksShelfLife && totalCost > 2147483647) {
                    return 'Total biaya pembelian maksimal Rp2.147.483.647';
                  }
                  if (_tracksShelfLife && totalCost > 999999999999.99) {
                    return 'Total nilai paket melebihi batas penyimpanan';
                  }
                  return null;
                },
              ),
              if (_unitCost != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Biaya per ${_unitLabel(widget.item['baseUnit'])} ≈ ${_formattedUnitCost(_unitCost!)}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              if (_tracksShelfLife)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate:
                            DateTime.now().add(const Duration(days: 30)),
                        firstDate: DateTime(2000),
                        lastDate:
                            DateTime.now().add(const Duration(days: 3650)),
                      );
                      if (picked != null) setState(() => _expiresAt = picked);
                    },
                    icon: const Icon(Icons.event_outlined),
                    label: Text(_expiresAt == null
                        ? 'Tanggal kedaluwarsa (opsional)'
                        : 'Kedaluwarsa ${_expiresAt!.toIso8601String().substring(0, 10)}'),
                  ),
                ),
              TextField(
                controller: _reference,
                maxLength: 120,
                decoration:
                    const InputDecoration(labelText: 'Catatan / referensi'),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Batal')),
          FilledButton(
            onPressed: () {
              if (!_formKey.currentState!.validate()) return;
              Navigator.pop(context, (
                count: int.parse(_count.text),
                packageCost: _cost!,
                expiresAt: _expiresAt,
                reference: _reference.text.trim().isEmpty
                    ? null
                    : _reference.text.trim(),
              ));
            },
            child: const Text('Simpan paket'),
          ),
        ],
      );
}

typedef _StockEntryInput = ({
  double quantity,
  int? totalCost,
  String? reference,
  String? reason,
});

class _StockEntryDialog extends StatefulWidget {
  const _StockEntryDialog({
    required this.item,
    required this.receipt,
    required this.quantityLabel,
  });

  final Map<String, dynamic> item;
  final bool receipt;
  final String quantityLabel;

  @override
  State<_StockEntryDialog> createState() => _StockEntryDialogState();
}

class _StockEntryDialogState extends State<_StockEntryDialog> {
  final _quantity = TextEditingController();
  final _cost = TextEditingController();
  final _reference = TextEditingController();
  final _reason = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _quantity.dispose();
    _cost.dispose();
    _reference.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.receipt ? 'Catat stok masuk' : 'Penyesuaian stok'),
        content: SizedBox(
          width: 420,
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                      'Stok saat ini: ${widget.quantityLabel} ${widget.item['baseUnit']}'),
                  TextFormField(
                    controller: _quantity,
                    maxLength: 14,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true, signed: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                          RegExp(r'^-?\d*\.?\d{0,3}'))
                    ],
                    decoration: InputDecoration(
                        labelText: widget.receipt
                            ? 'Jumlah masuk'
                            : 'Perubahan jumlah (+/-)'),
                    validator: (value) {
                      final parsed = double.tryParse(value ?? '');
                      if (parsed == null ||
                          parsed == 0 ||
                          parsed.abs() > 100000000 ||
                          (widget.receipt && parsed < 0)) {
                        return 'Jumlah harus di atas 0 dan maksimal 100.000.000';
                      }
                      if (widget.item['baseUnit'] == 'EACH' &&
                          parsed != parsed.roundToDouble()) {
                        return 'Jumlah unit harus bilangan bulat';
                      }
                      return null;
                    },
                  ),
                  if (widget.receipt)
                    TextFormField(
                      controller: _cost,
                      maxLength: 14,
                      keyboardType: TextInputType.number,
                      inputFormatters: [RupiahInputFormatter()],
                      decoration: const InputDecoration(
                        labelText: 'Total biaya pembelian (Rp)',
                        hintText: 'Contoh: 125.000',
                      ),
                      validator: (value) {
                        final total = parseRupiahInput(value ?? '');
                        if (total == null || total > 2147483647) {
                          return 'Total biaya maksimal Rp2.147.483.647';
                        }
                        return null;
                      },
                    )
                  else
                    TextFormField(
                      controller: _reason,
                      maxLength: 300,
                      decoration: const InputDecoration(
                          labelText: 'Alasan penyesuaian'),
                      validator: (value) => (value?.trim().length ?? 0) < 3
                          ? 'Alasan minimal 3 karakter'
                          : null,
                    ),
                  if (widget.receipt)
                    TextFormField(
                      controller: _reference,
                      maxLength: 120,
                      decoration: const InputDecoration(
                          labelText: 'Catatan / referensi (opsional)'),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Batal')),
          FilledButton(
            onPressed: () {
              if (!_formKey.currentState!.validate()) return;
              Navigator.pop(
                context,
                (
                  quantity: double.parse(_quantity.text),
                  totalCost:
                      widget.receipt ? parseRupiahInput(_cost.text)! : null,
                  reference: widget.receipt && _reference.text.trim().isNotEmpty
                      ? _reference.text.trim()
                      : null,
                  reason: widget.receipt ? null : _reason.text.trim(),
                ),
              );
            },
            child: const Text('Simpan'),
          ),
        ],
      );
}

class _InventoryTabsHeader extends SliverPersistentHeaderDelegate {
  const _InventoryTabsHeader(this.child);

  final Widget child;

  @override
  double get minExtent => 72;

  @override
  double get maxExtent => 72;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) =>
      Container(
        color: AppPalette.surface,
        alignment: Alignment.topCenter,
        child: child,
      );

  @override
  bool shouldRebuild(_InventoryTabsHeader oldDelegate) =>
      child != oldDelegate.child;
}

class _EmptyInventory extends StatelessWidget {
  const _EmptyInventory({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Text(text,
            style: const TextStyle(fontSize: 12, color: AppPalette.inkFaint)),
      );
}

/// PIN untuk membuka Mode RnD. Tanpa PIN, draf menu tidak bisa disentuh.
class _RndPinDialog extends StatefulWidget {
  const _RndPinDialog();

  @override
  State<_RndPinDialog> createState() => _RndPinDialogState();
}

class _RndPinDialogState extends State<_RndPinDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Buka Mode RnD'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Masukkan PIN Owner untuk membuat dan menyetujui menu baru.',
            style: TextStyle(color: AppPalette.inkSoft, fontSize: 12),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('rnd-pin'),
            controller: _controller,
            autofocus: true,
            obscureText: true,
            keyboardType: TextInputType.number,
            maxLength: 12,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onSubmitted: (value) =>
                Navigator.of(context).pop(value.trim()),
            decoration: const InputDecoration(
              labelText: 'PIN Owner',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: const ValueKey('rnd-pin-submit'),
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Buka'),
        ),
      ],
    );
  }
}
