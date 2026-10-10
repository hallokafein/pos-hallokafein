import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../shared/app_theme.dart';
import 'pos_models.dart';

class InventoryRecipeDraft {
  const InventoryRecipeDraft({
    required this.name,
    required this.category,
    required this.menuCode,
    required this.targetMarginPercent,
    required this.lines,
    required this.components,
    required this.createMenu,
  });

  final String name;
  final String category;
  final String? menuCode;
  final int targetMarginPercent;
  final List<Map<String, Object?>> lines;
  final List<Map<String, Object?>> components;
  final bool createMenu;
}

class InventoryRecipeEditor extends StatefulWidget {
  const InventoryRecipeEditor({
    super.key,
    required this.items,
    required this.menuItems,
    required this.availableSubrecipes,
    required this.canSetMenuPrice,
    this.recipe,
  });

  final List<Map<String, dynamic>> items;
  final List<Product> menuItems;
  final List<Map<String, dynamic>> availableSubrecipes;
  final bool canSetMenuPrice;
  final Map<String, dynamic>? recipe;

  @override
  State<InventoryRecipeEditor> createState() => _InventoryRecipeEditorState();
}

class _InventoryRecipeEditorState extends State<InventoryRecipeEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _category;
  late final Map<String, double> _quantities;
  late final Set<String> _selectedIngredients;
  late final Map<String, double> _componentQuantities;
  String? _menuCode;
  bool _createMenu = true;
  String? _lineLimitError;
  late int _margin;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.recipe?['name'] as String?);
    _menuCode = widget.recipe?['menuCode'] as String?;
    _createMenu =
        widget.recipe == null ? true : widget.recipe?['isSubrecipe'] != true;
    final linkedMenu =
        widget.menuItems.where((item) => item.id == _menuCode).firstOrNull;
    _category = TextEditingController(
      text: (widget.recipe?['category'] as String?) ??
          linkedMenu?.category ??
          'Menu',
    );
    _margin = (_number(widget.recipe?['targetMarginPercent'] ?? 60)
            .round()
            .clamp(0, 99))
        .toInt();
    _quantities = {
      for (final line in widget.recipe?['lines'] as List<dynamic>? ?? const [])
        _key(line['inventoryItemId'] as String,
            (line['modifierId'] as String?) ?? ''): _number(line['quantity']),
    };
    _selectedIngredients = _quantities.keys.toSet();
    _componentQuantities = {
      for (final component
          in widget.recipe?['components'] as List<dynamic>? ?? const [])
        component['recipeId'] as String: _number(component['quantity']),
    };
  }

  @override
  void dispose() {
    _name.dispose();
    _category.dispose();
    super.dispose();
  }

  double _number(Object? value) => value is num
      ? value.toDouble()
      : double.tryParse(value?.toString() ?? '') ?? 0;

  String _key(String itemId, String modifierId) => '$itemId:$modifierId';

  String _unit(Object? value) => switch (value) {
        'GRAM' => 'g',
        'MILLILITER' => 'ml',
        'EACH' => 'pcs',
        _ => value?.toString() ?? '',
      };

  double get _hpp =>
      _quantities.entries.fold<double>(0, (sum, entry) {
        if (entry.value <= 0 || entry.key.split(':').last.isNotEmpty) {
          return sum;
        }
        final itemId = entry.key.substring(0, entry.key.lastIndexOf(':'));
        final item = widget.items.firstWhere(
          (row) => row['id'] == itemId,
          orElse: () => const {},
        );
        return sum + entry.value * _number(item['averageUnitCost']);
      }) +
      _componentQuantities.entries.fold<double>(0, (sum, entry) {
        final recipe = _availableSubrecipes.firstWhere(
          (row) => row['id'] == entry.key,
          orElse: () => const {},
        );
        return sum + entry.value * _number(recipe['hpp']);
      });

  int? get _salePrice => recommendedSalePrice(
        hpp: _hpp.round(),
        targetMarginPercent: _margin,
      );

  List<Map<String, dynamic>> get _availableSubrecipes =>
      widget.availableSubrecipes
          .where((row) => row['id'] != widget.recipe?['id'])
          .where((row) =>
              row['components'] is! List || (row['components'] as List).isEmpty)
          .where((row) {
        final lines = row['lines'];
        return lines is List &&
            lines.isNotEmpty &&
            lines.every((line) {
              if (line is! Map) return false;
              final item = line['inventoryItem'];
              return ((line['modifierId'] as String?) ?? '').isEmpty &&
                  item is Map &&
                  item['isActive'] == true;
            });
      }).toList(growable: false);

  List<Map<String, dynamic>> _itemsFor(String modifierId) {
    final selected = widget.items
        .where((item) => item['isActive'] == true)
        .toList(growable: false);
    if (modifierId.isEmpty) return selected;
    final selectedMenu =
        widget.menuItems.where((item) => item.id == _menuCode).firstOrNull;
    if (selectedMenu == null) return const [];
    final allowed = selectedMenu.modifierGroups
        .expand((group) => group.options)
        .map((option) => option.id)
        .toSet();
    return allowed.contains(modifierId) ? selected : const [];
  }

  String _selectedUnitCost(Map<String, dynamic> item) {
    final cost = _number(item['averageUnitCost']);
    if (cost <= 0) return 'Biaya belum tercatat';
    return '${formatRupiah(cost.round())} / ${_unit(item['baseUnit'])}';
  }

  String _ingredientCategory(Map<String, dynamic> item) {
    final value = item['category']?.toString().trim() ?? '';
    return value.isEmpty ? 'Lainnya' : value;
  }

  Future<void> _addIngredient(String modifierId) async {
    final alreadySelected = _selectedIngredients
        .where((key) => key.endsWith(':$modifierId'))
        .map((key) => key.substring(0, key.lastIndexOf(':')))
        .toSet();
    final item = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _InventoryIngredientPicker(
        items: _itemsFor(modifierId)
            .where((item) => !alreadySelected.contains(item['id']))
            .toList(growable: false),
      ),
    );
    if (item == null || !mounted) return;
    final key = _key(item['id'] as String, modifierId);
    setState(() {
      _selectedIngredients.add(key);
      _quantities.putIfAbsent(key, () => 0);
      _lineLimitError = null;
    });
  }

  Widget _ingredientSection(String modifierId, {String? title}) {
    final selected = _selectedIngredients
        .where((key) => key.endsWith(':$modifierId'))
        .map((key) => key.substring(0, key.lastIndexOf(':')))
        .map((id) => widget.items.where((item) => item['id'] == id).firstOrNull)
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);
    final available = _itemsFor(modifierId)
        .any((item) => !selected.any((chosen) => chosen['id'] == item['id']));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null) ...[
          const Divider(height: 22),
          Text(title,
              style:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
        ],
        if (selected.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Text(
              modifierId.isEmpty
                  ? 'Belum ada bahan dipilih.'
                  : 'Belum ada bahan untuk tambahan ini.',
              style: const TextStyle(color: AppPalette.inkFaint, fontSize: 11),
            ),
          )
        else
          for (final item in selected) _ingredientRow(item, modifierId),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          key: ValueKey('recipe-add-ingredient-$modifierId'),
          onPressed: available ? () => _addIngredient(modifierId) : null,
          icon: const Icon(Icons.add_rounded, size: 17),
          label: Text(
              modifierId.isEmpty ? 'Tambah bahan' : 'Tambah bahan tambahan'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(42),
            alignment: Alignment.centerLeft,
          ),
        ),
        if (!available && selected.isEmpty && modifierId.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 5),
            child: Text(
              'Tambahkan bahan aktif di Inventory terlebih dahulu.',
              style: TextStyle(color: AppPalette.inkFaint, fontSize: 10),
            ),
          ),
      ],
    );
  }

  Widget _ingredientRow(Map<String, dynamic> item, String modifierId) {
    final key = _key(item['id'] as String, modifierId);
    final quantity = _quantities[key];
    final unit = _unit(item['baseUnit']);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 32,
            height: 32,
            color: AppPalette.crema,
            alignment: Alignment.center,
            child: Icon(
              item['baseUnit'] == 'MILLILITER'
                  ? Icons.water_drop_outlined
                  : item['baseUnit'] == 'EACH'
                      ? Icons.inventory_2_outlined
                      : Icons.grain,
              size: 16,
              color: AppPalette.roast,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item['name'] as String,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700)),
                Text(
                  '${_ingredientCategory(item)} · ${_selectedUnitCost(item)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      const TextStyle(color: AppPalette.inkFaint, fontSize: 10),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 88,
            child: TextFormField(
              key: ValueKey(key),
              initialValue: quantity == null || quantity <= 0
                  ? ''
                  : _formatQuantity(quantity),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              validator: (value) {
                final text = value?.trim() ?? '';
                if (text.isEmpty) return null;
                final amount = double.tryParse(text);
                if (amount == null || amount < 0) {
                  return 'Takaran tidak valid';
                }
                if (amount > 1000000) return 'Maksimal 1.000.000 $unit';
                if (item['baseUnit'] == 'EACH' &&
                    amount != amount.roundToDouble()) {
                  return 'Takaran pcs harus bilangan bulat';
                }
                return null;
              },
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,3}')),
              ],
              textAlign: TextAlign.end,
              decoration: InputDecoration(
                hintText: 'Takaran',
                suffixText: unit,
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 10),
              ),
              onChanged: (value) {
                setState(() {
                  final amount = double.tryParse(value) ?? 0;
                  if (amount <= 0) {
                    _quantities.remove(key);
                  } else {
                    _quantities[key] = amount;
                  }
                });
              },
            ),
          ),
          SizedBox(
            width: 32,
            height: 36,
            child: IconButton(
              key: ValueKey('recipe-remove-ingredient-$key'),
              tooltip: 'Hapus ${item['name']} dari resep',
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              onPressed: () {
                setState(() {
                  _selectedIngredients.remove(key);
                  _quantities.remove(key);
                });
              },
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
          ),
        ],
      ),
    );
  }

  String _formatQuantity(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value
          .toStringAsFixed(3)
          .replaceFirst(RegExp(r'0+$'), '')
          .replaceFirst(RegExp(r'\.$'), '');

  @override
  Widget build(BuildContext context) {
    final menuGroups = widget.menuItems
        .where((item) => item.id == _menuCode)
        .expand((item) => item.modifierGroups)
        .toList(growable: false);

    return AlertDialog(
      title: Text(widget.recipe == null ? 'Buat resep' : 'Ubah resep'),
      content: SizedBox(
        width: 500,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  maxLength: 160,
                  decoration: const InputDecoration(
                    labelText: 'Nama resep',
                    hintText: 'Contoh: Latte vanilla',
                  ),
                  validator: (value) => value?.trim().isNotEmpty == true
                      ? null
                      : 'Nama resep wajib diisi',
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String?>(
                  key: ValueKey(_menuCode),
                  initialValue: _menuCode,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: widget.canSetMenuPrice
                        ? 'Menu terkait (opsional)'
                        : 'Menu terkait',
                    helperText: _menuCode == null && !_createMenu
                        ? 'Resep ini hanya dipakai sebagai komponen, tidak tampil sebagai item kasir.'
                        : 'Pilih menu yang sudah ada atau buat item kasir otomatis dari HPP.',
                  ),
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(widget.recipe?['isSubrecipe'] == true
                          ? 'Subresep / resep mandiri'
                          : 'Buat menu baru otomatis'),
                    ),
                    for (final menu in widget.menuItems)
                      DropdownMenuItem<String?>(
                        value: menu.id,
                        child: Text(menu.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (value) {
                    if (value == _menuCode) return;
                    setState(() {
                      _menuCode = value;
                      _createMenu = value == null;
                      _category.text = value == null
                          ? 'Menu'
                          : widget.menuItems
                                  .where((item) => item.id == value)
                                  .firstOrNull
                                  ?.category ??
                              'Menu';
                      _margin = value == null
                          ? 60
                          : widget.menuItems
                                  .where((item) => item.id == value)
                                  .firstOrNull
                                  ?.targetMarginPercent ??
                              60;
                      final modifierKeys = _selectedIngredients
                          .where((key) => key
                              .substring(key.lastIndexOf(':') + 1)
                              .isNotEmpty)
                          .toList(growable: false);
                      _selectedIngredients.removeAll(modifierKeys);
                      _quantities.removeWhere((key, _) =>
                          key.substring(key.lastIndexOf(':') + 1).isNotEmpty);
                    });
                  },
                ),
                if (_menuCode == null)
                  SwitchListTile.adaptive(
                    key: const ValueKey('recipe-create-menu'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                        _createMenu
                            ? 'Jual resep ini di kasir'
                            : 'Hanya subresep, tidak dijual langsung',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700)),
                    subtitle: Text(
                      _createMenu
                          ? 'Buat item menu dengan harga dari HPP.'
                          : 'Jadikan subresep; resep ini tidak tampil di kasir.',
                      style: const TextStyle(
                          fontSize: 10, color: AppPalette.inkFaint),
                    ),
                    value: _createMenu,
                    onChanged: (value) => setState(() => _createMenu = value),
                  ),
                const SizedBox(height: 10),
                TextFormField(
                  key: const ValueKey('recipe-menu-category'),
                  controller: _category,
                  textCapitalization: TextCapitalization.words,
                  maxLength: 80,
                  decoration: const InputDecoration(
                    labelText: 'Kategori menu',
                    hintText: 'Contoh: Kopi susu',
                    helperText:
                        'Kategori ini digunakan untuk filter menu kasir.',
                  ),
                  validator: (value) => value?.trim().isNotEmpty == true
                      ? null
                      : 'Kategori menu wajib diisi',
                ),
                if (!widget.canSetMenuPrice && _createMenu)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Menu baru memakai harga otomatis dari HPP dengan margin tetap 60%.',
                      style:
                          TextStyle(color: AppPalette.inkFaint, fontSize: 10),
                    ),
                  ),
                const SizedBox(height: 12),
                _ingredientSection('', title: 'Bahan utama'),
                if (_availableSubrecipes.isNotEmpty) ...[
                  const Divider(height: 22),
                  const Text('Pakai subresep',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  for (final subrecipe in _availableSubrecipes)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(subrecipe['name']?.toString() ?? 'Subresep',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700)),
                              Text(
                                  'HPP ${formatRupiah(_number(subrecipe['hpp']).round())} per porsi',
                                  style: const TextStyle(
                                      color: AppPalette.inkFaint,
                                      fontSize: 10)),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: 95,
                          child: TextFormField(
                            key:
                                ValueKey('recipe-component-${subrecipe['id']}'),
                            initialValue:
                                _componentQuantities[subrecipe['id'] as String]
                                        ?.toString() ??
                                    '',
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                                labelText: 'Takaran',
                                suffixText: 'porsi',
                                isDense: true),
                            onChanged: (value) {
                              final amount = double.tryParse(value) ?? 0;
                              setState(() {
                                if (amount <= 0) {
                                  _componentQuantities.remove(subrecipe['id']);
                                } else {
                                  _componentQuantities[
                                      subrecipe['id'] as String] = amount;
                                }
                              });
                            },
                          ),
                        ),
                      ]),
                    ),
                ],
                for (final group in menuGroups)
                  for (final option in group.options)
                    _ingredientSection(option.id,
                        title: 'Tambahan · ${option.name}'),
                if (widget.canSetMenuPrice &&
                    (_menuCode != null ||
                        _createMenu ||
                        _componentQuantities.isNotEmpty)) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 13, vertical: 11),
                    decoration: BoxDecoration(
                      color: AppPalette.cremaDark,
                      borderRadius: BorderRadius.zero,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text('HPP per porsi',
                                  style: TextStyle(
                                      color: AppPalette.roast,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700)),
                            ),
                            Text(formatRupiah(_hpp.round()),
                                style: const TextStyle(
                                    color: AppPalette.roastDeep,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                    fontFeatures: [
                                      FontFeature.tabularFigures()
                                    ])),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            const Expanded(
                              child: Text('Margin kotor yang diinginkan',
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700)),
                            ),
                            Text('$_margin%',
                                style: const TextStyle(
                                    color: AppPalette.roast,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w900)),
                          ],
                        ),
                        Slider(
                          key: const ValueKey('recipe-target-margin'),
                          value: _margin.toDouble(),
                          min: 0,
                          max: 99,
                          divisions: 99,
                          label: '$_margin%',
                          onChanged: _hpp <= 0
                              ? null
                              : (value) =>
                                  setState(() => _margin = value.round()),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                  _menuCode == null
                                      ? 'Harga menu baru'
                                      : 'Harga jual menu',
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700)),
                            ),
                            Text(
                              _salePrice == null
                                  ? '—'
                                  : formatRupiah(_salePrice!),
                              key: const ValueKey('recipe-sale-price'),
                              style: const TextStyle(
                                  color: AppPalette.roastDeep,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                            _menuCode == null && !_createMenu
                                ? 'Resep ini dapat dipakai sebagai komponen resep lain dan tidak dijual langsung.'
                                : _menuCode == null
                                    ? 'Menu baru akan dibuat saat resep disimpan dengan harga berdasarkan HPP dan margin.'
                                    : 'Harga rekomendasi dihitung dari HPP resep dan margin target.',
                            style: TextStyle(
                                color: AppPalette.inkFaint, fontSize: 10)),
                      ],
                    ),
                  ),
                ],
                if (_lineLimitError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Text(
                      _lineLimitError!,
                      style: const TextStyle(
                          color: AppPalette.danger, fontSize: 10),
                    ),
                  ),
                if (_hpp <= 0)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Isi harga beli bahan di Inventory untuk menghitung HPP.',
                      style:
                          TextStyle(color: AppPalette.inkFaint, fontSize: 10),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _quantities.values.any((quantity) => quantity > 0) ||
                  _componentQuantities.values.any((quantity) => quantity > 0)
              ? () {
                  if (!_formKey.currentState!.validate()) return;
                  final lines = _quantities.entries
                      .where((entry) => entry.value > 0)
                      .map((entry) {
                    final separator = entry.key.lastIndexOf(':');
                    final modifierId = entry.key.substring(separator + 1);
                    return <String, Object?>{
                      'inventoryItemId': entry.key.substring(0, separator),
                      if (modifierId.isNotEmpty) 'modifierId': modifierId,
                      'quantity': entry.value,
                    };
                  }).toList(growable: false);
                  if (lines.length > 100) {
                    setState(() => _lineLimitError =
                        'Maksimal 100 baris bahan dalam satu resep.');
                    return;
                  }
                  final components = _componentQuantities.entries
                      .where((entry) => entry.value > 0)
                      .map((entry) => <String, Object?>{
                            'recipeId': entry.key,
                            'quantity': entry.value,
                          })
                      .toList(growable: false);
                  if (lines.isEmpty && components.isEmpty) return;
                  Navigator.pop(
                    context,
                    InventoryRecipeDraft(
                      name: _name.text.trim(),
                      category: _category.text.trim(),
                      menuCode: _menuCode,
                      targetMarginPercent: _margin,
                      lines: lines,
                      components: components,
                      createMenu: _menuCode == null && _createMenu,
                    ),
                  );
                }
              : null,
          child: const Text('Simpan resep'),
        ),
      ],
    );
  }
}

class _InventoryIngredientPicker extends StatefulWidget {
  const _InventoryIngredientPicker({required this.items});

  final List<Map<String, dynamic>> items;

  @override
  State<_InventoryIngredientPicker> createState() =>
      _InventoryIngredientPickerState();
}

class _InventoryIngredientPickerState
    extends State<_InventoryIngredientPicker> {
  final _search = TextEditingController();
  String? _category;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _categoryOf(Map<String, dynamic> item) {
    final category = item['category']?.toString().trim() ?? '';
    return category.isEmpty ? 'Lainnya' : category;
  }

  String _unitCost(Map<String, dynamic> item) {
    final cost = item['averageUnitCost'];
    final amount =
        cost is num ? cost.toDouble() : double.tryParse('$cost') ?? 0;
    final unit = switch (item['baseUnit']) {
      'GRAM' => 'g',
      'MILLILITER' => 'ml',
      'EACH' => 'pcs',
      _ => item['baseUnit']?.toString() ?? '',
    };
    return amount <= 0
        ? 'Biaya belum tercatat'
        : '${formatRupiahDecimal(amount)} / $unit';
  }

  @override
  Widget build(BuildContext context) {
    final categories = widget.items.map(_categoryOf).toSet().toList()..sort();
    final query = _search.text.trim().toLowerCase();
    final filtered = widget.items.where((item) {
      final matchesCategory =
          _category == null || _categoryOf(item) == _category;
      final matchesQuery = query.isEmpty ||
          (item['name']?.toString().toLowerCase().contains(query) ?? false) ||
          _categoryOf(item).toLowerCase().contains(query);
      return matchesCategory && matchesQuery;
    }).toList(growable: false);
    final height = MediaQuery.sizeOf(context).height;

    return SafeArea(
      child: SizedBox(
        height: height * .82,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('PILIH DARI INVENTORY',
                            style: TextStyle(
                                color: AppPalette.turquoise,
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1)),
                        const SizedBox(height: 3),
                        const Text('Tambah bahan',
                            style: TextStyle(
                                color: AppPalette.ink,
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -.35)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tutup pilihan bahan',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 9),
              child: TextField(
                key: const ValueKey('recipe-ingredient-search'),
                controller: _search,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Cari nama atau kategori bahan',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Hapus pencarian',
                          onPressed: () {
                            _search.clear();
                            setState(() {});
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
            ),
            if (categories.length > 1)
              SizedBox(
                height: 43,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 7),
                      child: ChoiceChip(
                        label: const Text('Semua'),
                        selected: _category == null,
                        onSelected: (_) => setState(() => _category = null),
                      ),
                    ),
                    for (final category in categories)
                      Padding(
                        padding: const EdgeInsets.only(right: 7),
                        child: ChoiceChip(
                          label: Text(category),
                          selected: _category == category,
                          onSelected: (_) =>
                              setState(() => _category = category),
                        ),
                      ),
                  ],
                ),
              ),
            const Divider(height: 1),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          widget.items.isEmpty
                              ? 'Belum ada bahan aktif. Tambahkan bahan di Inventory terlebih dahulu.'
                              : 'Bahan tidak ditemukan. Coba kata pencarian lain.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: AppPalette.inkFaint, fontSize: 12),
                        ),
                      ),
                    )
                  : ListView.separated(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) =>
                          const Divider(height: 1, indent: 44),
                      itemBuilder: (context, index) {
                        final item = filtered[index];
                        final unit = item['baseUnit'];
                        final icon = unit == 'MILLILITER'
                            ? Icons.water_drop_outlined
                            : unit == 'EACH'
                                ? Icons.inventory_2_outlined
                                : Icons.grain;
                        return ListTile(
                          key: ValueKey('recipe-pick-${item['id']}'),
                          contentPadding: EdgeInsets.zero,
                          leading: Container(
                            width: 34,
                            height: 34,
                            color: AppPalette.crema,
                            alignment: Alignment.center,
                            child:
                                Icon(icon, size: 17, color: AppPalette.roast),
                          ),
                          title: Text(item['name']?.toString() ?? 'Bahan',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w700)),
                          subtitle: Text(
                              '${_categoryOf(item)} · ${_unitCost(item)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: AppPalette.inkFaint, fontSize: 10)),
                          trailing: const Icon(Icons.add_circle_outline_rounded,
                              color: AppPalette.roast, size: 20),
                          onTap: () => Navigator.pop(context, item),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
