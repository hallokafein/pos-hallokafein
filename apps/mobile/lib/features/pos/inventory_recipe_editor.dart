import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../shared/app_theme.dart';
import 'inventory_format.dart';
import 'pos_models.dart';

class InventoryRecipeDraft {
  const InventoryRecipeDraft({
    required this.name,
    required this.category,
    required this.menuCode,
    required this.targetMarginPercent,
    required this.lines,
    required this.components,
    required this.modifierAttachments,
    required this.sizeVariants,
    required this.createMenu,
    this.salePrice,
    this.targetYieldMl,
    this.brewBaseId,
  });

  final String name;
  final String category;
  final String? menuCode;
  final int targetMarginPercent;
  final int? salePrice;
  final double? targetYieldMl;
  final String? brewBaseId;
  final List<Map<String, Object?>> lines;
  final List<Map<String, Object?>> components;
  final List<Map<String, Object?>> modifierAttachments;
  final List<Map<String, Object?>> sizeVariants;
  final bool createMenu;
}

class InventoryRecipeEditor extends StatefulWidget {
  const InventoryRecipeEditor({
    super.key,
    required this.items,
    required this.menuItems,
    required this.availableSubrecipes,
    required this.canSetMenuPrice,
    required this.modifierGroups,
    this.recipe,
    this.brewBases = const [],
    this.onCreateBrewBase,
  });

  final List<Map<String, dynamic>> brewBases;
  final Future<Map<String, dynamic>?> Function({
    required String name,
    required String inventoryItemId,
    required double doseGram,
    required double yieldMl,
    required String method,
  })? onCreateBrewBase;

  final List<Map<String, dynamic>> items;
  final List<Product> menuItems;
  final List<Map<String, dynamic>> availableSubrecipes;
  final List<Map<String, dynamic>> modifierGroups;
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
  late final Map<String, String?> _replacements;
  late final Set<String> _selectedIngredients;
  late final Set<String> _selectedGroupIds;
  late final Set<String> _selectedOptionIds;
  late final Map<String, bool> _requiredGroups;
  late final Map<String, int> _maxSelections;
  late final Map<String, double> _componentQuantities;
  late final Map<String, int?> _priceOverrides;
  late final Map<String, TextEditingController> _sizeNames;
  late final Map<String, Map<String, double>> _sizeQuantities;
  late final Map<String, Set<String>> _sizeIngredientIds;
  late final Map<String, Map<String, double>> _sizeSubrecipeQuantities;
  late final Map<String, Set<String>> _sizeSubrecipeIds;
  late final Map<String, TextEditingController> _sizePriceAdjustments;
  late final Map<String, TextEditingController> _sizeManualHpp;
  late final Map<String, TextEditingController> _sizeServingMl;
  String? _menuCode;

  bool _createMenu = true;
  String? _lineLimitError;
  late int _margin;
  late final TextEditingController _typedSalePriceController;
  late final TextEditingController _targetYieldMl;
  late final TextEditingController _baseName;
  late final TextEditingController _baseDose;
  late List<Map<String, dynamic>> _brewBases;
  String? _brewBaseId;
  String? _baseBeanId;
  String _baseMethod = 'NORMALE';
  bool _baseBusy = false;
  String? _baseError;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.recipe?['name'] as String?);
    _menuCode = widget.recipe?['menuCode'] as String?;
    _createMenu =
        widget.recipe == null ? true : widget.recipe?['isSubrecipe'] != true;
    final linkedMenu =
        widget.menuItems.where((item) => item.id == _menuCode).firstOrNull;
    _typedSalePriceController = TextEditingController(
      text: linkedMenu == null ? '' : '${linkedMenu.price}',
    );
    _targetYieldMl = TextEditingController(
      text: widget.recipe?['targetYieldMl']?.toString() ?? '',
    );
    _baseName = TextEditingController();
    _baseDose = TextEditingController();
    _brewBases = List<Map<String, dynamic>>.from(widget.brewBases);
    _brewBaseId = widget.recipe?['brewBaseId'] as String?;
    _category = TextEditingController(
      text: (widget.recipe?['category'] as String?) ??
          linkedMenu?.category ??
          'Menu',
    );
    _margin = (_number(widget.recipe?['targetMarginPercent'] ?? 60)
            .round()
            .clamp(0, 99))
        .toInt();
    final recipeLines = widget.recipe?['lines'] as List<dynamic>? ?? const [];
    _quantities = {
      for (final line in recipeLines)
        _key(line['inventoryItemId'] as String,
            (line['modifierId'] as String?) ?? ''): _number(line['quantity']),
    };
    _replacements = {
      for (final line in recipeLines)
        if (line['replacesInventoryItemId'] != null)
          _key(line['inventoryItemId'] as String,
                  (line['modifierId'] as String?) ?? ''):
              line['replacesInventoryItemId'] as String,
    };
    _selectedIngredients = _quantities.keys.toSet();
    for (final group in widget.modifierGroups) {
      for (final rawOption in group['options'] as List<dynamic>? ?? const []) {
        if (rawOption is! Map || rawOption['isActive'] != true) continue;
        final modifierId = rawOption['id'] as String?;
        final inventoryItemId = rawOption['inventoryItemId'] as String?;
        if (modifierId == null || inventoryItemId == null) continue;
        final key = _key(inventoryItemId, modifierId);
        _selectedIngredients.add(key);
        _quantities.putIfAbsent(key, () => 0);
      }
    }
    final linkedModifiers =
        linkedMenu?.modifierGroups ?? const <ModifierGroup>[];
    _selectedGroupIds = linkedModifiers.map((group) => group.id).toSet();
    _selectedOptionIds = {
      for (final group in linkedModifiers)
        ...group.options.map((option) => option.id),
    };
    _addDefaultModifierIngredients(_selectedOptionIds);
    _priceOverrides = {
      for (final group in linkedModifiers)
        for (final option in group.options)
          option.id: option.priceAdjustmentOverride,
    };
    for (final group in widget.modifierGroups) {
      final groupId = group['id']?.toString();
      if (groupId == null) continue;
      for (final rawOption in group['options'] as List<dynamic>? ?? const []) {
        if (rawOption is Map && rawOption['id'] is String) {
          _priceOverrides.putIfAbsent(
            rawOption['id'] as String,
            () => (rawOption['priceAdjustmentOverride'] as num?)?.toInt(),
          );
        }
      }
    }
    _requiredGroups = {
      for (final group in linkedModifiers) group.id: group.required,
    };
    _maxSelections = {
      for (final group in linkedModifiers) group.id: group.maxSelections,
    };
    _componentQuantities = {
      for (final component
          in widget.recipe?['components'] as List<dynamic>? ?? const [])
        component['recipeId'] as String: _number(component['quantity']),
    };
    final sizes = widget.recipe?['sizeVariants'] as List<dynamic>? ??
        (widget.recipe == null
            ? const <Map<String, Object?>>[
                {'name': 'Reguler', 'priceAdjustment': 0, 'lines': []},
              ]
            : const <Map<String, Object?>>[]);
    _sizeNames = {
      for (var index = 0; index < sizes.length; index++)
        'size-$index': TextEditingController(
          text: (sizes[index] as Map)['name']?.toString() ?? '',
        ),
    };
    _sizePriceAdjustments = {
      for (var index = 0; index < sizes.length; index++)
        'size-$index': TextEditingController(
          text: ((sizes[index] as Map)['priceAdjustment'] as num? ?? 0)
              .toInt()
              .toString(),
        ),
    };
    _sizeManualHpp = {
      for (var index = 0; index < sizes.length; index++)
        'size-$index': TextEditingController(
          text: (sizes[index] as Map)['manualHpp']?.toString() ?? '',
        ),
    };
    _sizeServingMl = {
      for (var index = 0; index < sizes.length; index++)
        'size-$index': TextEditingController(
          text: (sizes[index] as Map)['servingMl']?.toString() ?? '',
        ),
    };
    _sizeQuantities = {
      for (var index = 0; index < sizes.length; index++)
        'size-$index': {
          for (final line
              in (sizes[index] as Map)['lines'] as List<dynamic>? ?? const [])
            if ((line as Map)['inventoryItemId'] != null)
              line['inventoryItemId'] as String: _number(line['quantity']),
        },
    };
    _sizeIngredientIds = {
      for (final entry in _sizeQuantities.entries)
        entry.key: entry.value.keys.toSet(),
    };
    _sizeSubrecipeQuantities = {
      for (var index = 0; index < sizes.length; index++)
        'size-$index': {
          for (final line
              in (sizes[index] as Map)['lines'] as List<dynamic>? ?? const [])
            if ((line as Map)['componentRecipeId'] != null)
              line['componentRecipeId'] as String: _number(line['quantity']),
        },
    };
    _sizeSubrecipeIds = {
      for (final entry in _sizeSubrecipeQuantities.entries)
        entry.key: entry.value.keys.toSet(),
    };
  }

  @override
  void dispose() {
    _name.dispose();
    _category.dispose();
    _typedSalePriceController.dispose();
    _targetYieldMl.dispose();
    for (final controller in _sizeServingMl.values) {
      controller.dispose();
    }
    for (final controller in _sizeManualHpp.values) {
      controller.dispose();
    }
    for (final controller in _sizeNames.values) {
      controller.dispose();
    }
    for (final controller in _sizePriceAdjustments.values) {
      controller.dispose();
    }
    super.dispose();
  }

  double _number(Object? value) => inventoryNumber(value);

  String _quantityText(double value) =>
      value % 1 == 0 ? value.toStringAsFixed(0) : value.toString();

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

  int? get _typedSalePrice {
    final value = int.tryParse(
        _typedSalePriceController.text.replaceAll(RegExp(r'[^0-9]'), ''));
    return value != null && value > 0 ? value : null;
  }

  int? get _salePrice => _typedSalePrice ??
      recommendedSalePrice(
        hpp: _hpp.round(),
        targetMarginPercent: _margin,
      );

  int? get _marginFromTypedPrice {
    final hpp = _hpp.round();
    final price = _typedSalePrice;
    if (hpp <= 0 || price == null || price <= hpp) return null;
    return ((price - hpp) * 100 / price).round();
  }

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

  bool _isBaseIngredient(String itemId) =>
      _selectedIngredients.contains(_key(itemId, ''));

  double _baseQuantityOf(String itemId) => _quantities[_key(itemId, '')] ?? 0;

  void _addSize() {
    final id = 'size-${DateTime.now().microsecondsSinceEpoch}';
    setState(() {
      _sizeNames[id] = TextEditingController();
      _sizePriceAdjustments[id] = TextEditingController();
      _sizeManualHpp[id] = TextEditingController();
      _sizeServingMl[id] = TextEditingController();
      _sizeQuantities[id] = {};
      _sizeIngredientIds[id] = {};
      _sizeSubrecipeQuantities[id] = {};
      _sizeSubrecipeIds[id] = {};
    });
  }

  List<Map<String, dynamic>> _selectedSizeSubrecipes(String sizeId) =>
      _availableSubrecipes
          .where((row) => _sizeSubrecipeIds[sizeId]?.contains(row['id']) == true)
          .toList(growable: false);

  void _addSizeSubrecipe(String sizeId, String recipeId) {
    setState(() {
      _sizeSubrecipeIds[sizeId]!.add(recipeId);
      _sizeSubrecipeQuantities[sizeId]!.putIfAbsent(recipeId, () => 1.0);
    });
  }

  void _removeSizeSubrecipe(String sizeId, String recipeId) {
    setState(() {
      _sizeSubrecipeIds[sizeId]?.remove(recipeId);
      _sizeSubrecipeQuantities[sizeId]?.remove(recipeId);
    });
  }

  void _removeSize(String id) {
    setState(() {
      _sizeNames.remove(id)?.dispose();
      _sizePriceAdjustments.remove(id)?.dispose();
      _sizeManualHpp.remove(id)?.dispose();
      _sizeServingMl.remove(id)?.dispose();
      _sizeQuantities.remove(id);
      _sizeIngredientIds.remove(id);
      _sizeSubrecipeQuantities.remove(id);
      _sizeSubrecipeIds.remove(id);
    });
  }

  List<Map<String, dynamic>> _selectedSizeItems(String sizeId) => widget.items
      .where((item) =>
          _isBaseIngredient(item['id'] as String) ||
          _sizeIngredientIds[sizeId]?.contains(item['id']) == true)
      .toList(growable: false);

  Future<void> _addSizeIngredient(String sizeId) async {
    final selected = _sizeIngredientIds[sizeId] ??= <String>{};
    final baseIds = widget.items
        .where((item) => _isBaseIngredient(item['id'] as String))
        .map((item) => item['id'] as String)
        .toSet();
    final item = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _InventoryIngredientPicker(
        items: widget.items
            .where((item) =>
                item['isActive'] == true &&
                !selected.contains(item['id']) &&
                !baseIds.contains(item['id']))
            .toList(growable: false),
      ),
    );
    if (item == null || !mounted) return;
    final itemId = item['id'] as String;
    setState(() {
      selected.add(itemId);
      _sizeQuantities[sizeId]!.putIfAbsent(
        itemId,
        () => item['baseUnit'] == 'EACH' ? 1.0 : 0.0,
      );
    });
  }

  void _removeSizeIngredient(String sizeId, String itemId) {
    setState(() {
      _sizeIngredientIds[sizeId]?.remove(itemId);
      _sizeQuantities[sizeId]?.remove(itemId);
    });
  }

  Future<void> _saveBrewBase() async {
    final handler = widget.onCreateBrewBase;
    if (handler == null) return;
    final name = _baseName.text.trim();
    final dose = double.tryParse(_baseDose.text.trim());
    final yieldMl = double.tryParse(_targetYieldMl.text.trim());
    final beanId = _baseBeanId;
    if (name.isEmpty || beanId == null || dose == null || yieldMl == null) {
      setState(() => _baseError = 'Isi biji, dosis, hasil, dan nama base.');
      return;
    }
    setState(() {
      _baseBusy = true;
      _baseError = null;
    });
    try {
      final created = await handler(
        name: name,
        inventoryItemId: beanId,
        doseGram: dose,
        yieldMl: yieldMl,
        method: _baseMethod,
      );
      if (!mounted) return;
      setState(() {
        if (created != null) {
          _brewBases = [..._brewBases, created];
          _brewBaseId = created['id'] as String?;
        }
        _baseName.clear();
        _baseBusy = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _baseBusy = false;
        _baseError = error.toString();
      });
    }
  }

  List<Map<String, dynamic>> _itemsFor(String modifierId) {
    final selected = widget.items
        .where((item) => item['isActive'] == true)
        .toList(growable: false);
    if (modifierId.isEmpty) return selected;
    final allowed = _groupsForMenu()
        .where((group) => _selectedGroupIds.contains(group['id']))
        .expand((group) => group['options'] as List<dynamic>? ?? const [])
        .map((option) => (option as Map)['id'] as String)
        .where(_selectedOptionIds.contains)
        .toSet();
    final legacyAllowed = widget.menuItems
        .where((item) => item.id == _menuCode)
        .expand((item) => item.modifierGroups)
        .expand((group) => group.options)
        .map((option) => option.id)
        .toSet();
    return allowed.contains(modifierId) || legacyAllowed.contains(modifierId)
        ? selected
        : const [];
  }

  List<Map<String, dynamic>> _groupsForMenu() => widget.modifierGroups
      .where((group) => group['isActive'] == true)
      .toList(growable: false);

  List<Map<String, Object?>> _modifierAttachments() {
    if (_menuCode == null && !_createMenu) return const [];
    return _groupsForMenu()
        .where((group) => _selectedGroupIds.contains(group['id']))
        .map((group) {
          final options = (group['options'] as List<dynamic>? ?? const [])
              .where((option) => option is Map && option['isActive'] == true)
              .map((option) => (option as Map)['id'] as String)
              .where(_selectedOptionIds.contains)
              .toList(growable: false);
          if (options.isEmpty) return null;
          final maxSelection =
              (_maxSelections[group['id']] ?? 1).clamp(1, options.length);
          final required = _requiredGroups[group['id']] ?? false;
          final overrides = <Map<String, Object?>>[];
          final resetIds = <String>[];
          for (final modifierId in options) {
            final value = _priceOverrides[modifierId];
            final original = widget.menuItems
                .where((item) => item.id == _menuCode)
                .expand((item) => item.modifierGroups)
                .expand((modifierGroup) => modifierGroup.options)
                .where((option) => option.id == modifierId)
                .firstOrNull
                ?.priceAdjustmentOverride;
            if (value == original) continue;
            if (value == null) {
              if (original != null) resetIds.add(modifierId);
            } else {
              overrides.add({
                'modifierId': modifierId,
                'priceAdjustmentOverride': value,
              });
            }
          }
          final mapping = <String, Object?>{
            'groupId': group['id'] as String,
            'modifierIds': options,
            'required': required,
            'minSelections': required ? 1 : 0,
            'maxSelections': maxSelection,
          };
          if (widget.canSetMenuPrice) {
            if (overrides.isNotEmpty) mapping['priceOverrides'] = overrides;
            if (resetIds.isNotEmpty) {
              mapping['priceOverrideModifierIds'] = resetIds;
            }
          }
          return mapping;
        })
        .whereType<Map<String, Object?>>()
        .toList(growable: false);
  }

  Widget _modifierMappingStep() {
    if ((_menuCode == null && !_createMenu) || !widget.canSetMenuPrice) {
      return const SizedBox.shrink();
    }
    final groups = _groupsForMenu();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 24),
        const Text('Pilihan tambahan',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
        const Padding(
          padding: EdgeInsets.only(top: 4, bottom: 8),
          child: Text(
              'Pilih master grup untuk menu ini, lalu atur aturan pilihan.',
              style: TextStyle(fontSize: 10, color: AppPalette.inkFaint)),
        ),
        if (groups.isEmpty)
          const Text('Buat grup tambahan dulu di tab Tambahan.',
              style: TextStyle(fontSize: 11, color: AppPalette.inkFaint)),
        for (final group in groups)
          Column(
            children: [
              CheckboxListTile(
                key: ValueKey('recipe-modifier-group-${group['id']}'),
                contentPadding: EdgeInsets.zero,
                title: Text(group['title']?.toString() ?? 'Tambahan'),
                subtitle: Text(
                    '${(group['options'] as List<dynamic>? ?? const []).length} opsi'),
                value: _selectedGroupIds.contains(group['id']),
                onChanged: (selected) => setState(() {
                  final groupId = group['id'] as String;
                  final optionIds =
                      (group['options'] as List<dynamic>? ?? const [])
                          .where((option) =>
                              option is Map && option['isActive'] == true)
                          .map((option) => (option as Map)['id'] as String);
                  if (selected == true) {
                    _selectedGroupIds.add(groupId);
                    _selectedOptionIds.addAll(optionIds);
                    _addDefaultModifierIngredients(optionIds);
                    _maxSelections.putIfAbsent(groupId, () => 1);
                    final currentOptions =
                        (group['options'] as List<dynamic>? ?? const [])
                            .where((option) =>
                                option is Map && option['isActive'] == true)
                            .length;
                    _maxSelections[groupId] =
                        _maxSelections[groupId]!.clamp(1, currentOptions);
                  } else {
                    _selectedGroupIds.remove(groupId);
                    _selectedOptionIds.removeAll(optionIds);
                    for (final key in _selectedIngredients.where(
                        (key) => optionIds.any((id) => key.endsWith(':$id')))) {
                      _quantities.remove(key);
                      _replacements.remove(key);
                    }
                    _selectedIngredients.removeWhere(
                        (key) => optionIds.any((id) => key.endsWith(':$id')));
                  }
                }),
              ),
              if (_selectedGroupIds.contains(group['id'])) ...[
                for (final option
                    in (group['options'] as List<dynamic>? ?? const []).where(
                        (option) =>
                            option is Map && option['isActive'] == true))
                  CheckboxListTile(
                    key: ValueKey(
                        'recipe-modifier-option-${(option as Map)['id']}'),
                    contentPadding: const EdgeInsets.only(left: 18),
                    dense: true,
                    title: Text(option['name']?.toString() ?? 'Opsi'),
                    subtitle: Text(
                      'Harga global ${formatRupiah((option['priceAdjustment'] as num?)?.toInt() ?? 0)}${_priceOverrides[option['id']] == null ? '' : ' · khusus menu ${formatRupiah(_priceOverrides[option['id']!]!)}'}',
                    ),
                    value: _selectedOptionIds.contains(option['id']),
                    onChanged: (selected) => setState(() {
                      if (selected == true) {
                        _selectedOptionIds.add(option['id'] as String);
                        _addDefaultModifierIngredients(
                            [option['id'] as String]);
                      } else {
                        _priceOverrides.remove(option['id']);
                        _selectedOptionIds.remove(option['id']);
                        for (final key in _selectedIngredients
                            .where((key) => key.endsWith(':${option['id']}'))) {
                          _quantities.remove(key);
                          _replacements.remove(key);
                        }
                        _selectedIngredients.removeWhere(
                            (key) => key.endsWith(':${option['id']}'));
                      }
                    }),
                  ),
                Padding(
                  padding: const EdgeInsets.only(left: 12, bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Wajib dipilih',
                              style: TextStyle(fontSize: 11)),
                          value: _requiredGroups[group['id']] ?? false,
                          onChanged: (value) => setState(() =>
                              _requiredGroups[group['id'] as String] = value),
                        ),
                      ),
                      const SizedBox(width: 8),
                      DropdownButton<int>(
                        value: (_maxSelections[group['id']] ?? 1).clamp(
                            1, (group['options'] as List<dynamic>).length),
                        items: [
                          for (var count = 1;
                              count <=
                                  (group['options'] as List<dynamic>).length;
                              count++)
                            DropdownMenuItem(
                                value: count, child: Text('Maks $count')),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() =>
                                _maxSelections[group['id'] as String] = value);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
      ],
    );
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

  void _addDefaultModifierIngredients(Iterable<String> modifierIds) {
    for (final group in widget.modifierGroups) {
      for (final rawOption in group['options'] as List<dynamic>? ?? const []) {
        if (rawOption is! Map || !modifierIds.contains(rawOption['id'])) {
          continue;
        }
        final inventoryItemId = rawOption['inventoryItemId'] as String?;
        final modifierId = rawOption['id'] as String?;
        if (inventoryItemId == null || modifierId == null) continue;
        final key = _key(inventoryItemId, modifierId);
        _selectedIngredients.add(key);
        _quantities.putIfAbsent(key, () => 0);
      }
    }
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

  Widget _sizeVariantSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 22),
          const Text('Ukuran menu',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          const SizedBox(height: 5),
          const Text(
            'Isi tambahan bahan tiap ukuran di atas takaran default bahan utama. HPP ukuran = bahan dasar + tambahan, dibulatkan ke rupiah. Kasir wajib memilih ukuran.',
            style: TextStyle(color: AppPalette.inkFaint, fontSize: 10),
          ),
          const SizedBox(height: 8),
          for (final entry in _sizeNames.entries)
            Container(
              key: ValueKey('recipe-size-${entry.key}'),
              margin: const EdgeInsets.only(bottom: 9),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppPalette.surfaceSoft,
                border: Border.all(color: AppPalette.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                      child: TextFormField(
                        controller: entry.value,
                        key: ValueKey('recipe-size-name-${entry.key}'),
                        decoration: const InputDecoration(
                          labelText: 'Nama ukuran',
                          hintText: 'Contoh: Small / Regular / Large',
                          isDense: true,
                        ),
                        validator: (value) => value?.trim().isNotEmpty == true
                            ? null
                            : 'Nama ukuran wajib diisi',
                      ),
                    ),
                    IconButton(
                      tooltip: 'Hapus ukuran ${entry.value.text}',
                      onPressed: () => _removeSize(entry.key),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ]),
                  TextFormField(
                    key: ValueKey('recipe-size-price-${entry.key}'),
                    controller: _sizePriceAdjustments[entry.key],
                    onChanged: (_) => setState(() {}),
                    keyboardType: const TextInputType.numberWithOptions(),
                    decoration: InputDecoration(
                      labelText: 'Tambahan harga (Rp, opsional)',
                      helperText: _sizeRecommendedPrice(entry.key) == null
                          ? 'Kosongkan untuk otomatis. Rekomendasi belum tersedia.'
                          : 'Kosongkan untuk otomatis: ${formatRupiah(_sizeRecommendedPrice(entry.key)!)}',
                      isDense: true,
                    ),
                  ),
                  TextFormField(
                    key: ValueKey('recipe-size-manual-hpp-${entry.key}'),
                    controller: _sizeManualHpp[entry.key],
                    onChanged: (_) => setState(() {}),
                    keyboardType: const TextInputType.numberWithOptions(),
                    decoration: const InputDecoration(
                      labelText: 'Tambahan HPP manual (Rp, opsional)',
                      helperText:
                          'Kosongkan untuk hitung otomatis dari tambahan bahan.',
                      isDense: true,
                    ),
                  ),
                  TextFormField(
                    key: ValueKey('recipe-size-serving-${entry.key}'),
                    controller: _sizeServingMl[entry.key],
                    keyboardType: const TextInputType.numberWithOptions(),
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Volume sajian (ml, opsional)',
                      helperText:
                          'Isi cangkir saat disajikan, termasuk es. Dipakai menghitung proporsi susu.',
                      isDense: true,
                    ),
                  ),
                  if (_selectedSizeItems(entry.key).isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                          'Belum ada bahan utama. Tambahkan bahan utama di atas dulu.',
                          style: TextStyle(
                              color: AppPalette.inkFaint, fontSize: 10)),
                    ),
                  for (final item in _selectedSizeItems(entry.key))
                    Row(children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item['name']?.toString() ?? 'Bahan',
                                style: const TextStyle(fontSize: 10)),
                            Text(
                              _isBaseIngredient(item['id'] as String)
                                  ? 'Default ${_quantityText(_baseQuantityOf(item['id'] as String))} ${_unit(item['baseUnit'])}'
                                  : _selectedUnitCost(item),
                              style: const TextStyle(
                                  color: AppPalette.inkFaint, fontSize: 9),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 92,
                        child: TextFormField(
                          key: ValueKey(
                              'recipe-size-quantity-${entry.key}-${item['id']}'),
                          initialValue:
                              (_sizeQuantities[entry.key]![item['id']] ?? 0) <=
                                      0
                                  ? ''
                                  : _quantityText(
                                      _sizeQuantities[entry.key]![item['id']]!),
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                                RegExp(r'^\d*\.?\d{0,3}')),
                          ],
                          decoration: InputDecoration(
                            labelText: 'Tambah',
                            suffixText: _unit(item['baseUnit']),
                            hintText: '0',
                            isDense: true,
                          ),
                          validator: (value) {
                            final text = value?.trim() ?? '';
                            if (text.isEmpty) return null;
                            final amount = double.tryParse(text);
                            if (amount == null ||
                                amount < 0 ||
                                amount > 1000000) {
                              return 'Takaran tidak valid';
                            }
                            if (item['baseUnit'] == 'EACH' &&
                                amount != amount.roundToDouble()) {
                              return 'Pcs bilangan bulat';
                            }
                            return null;
                          },
                          onChanged: (value) => setState(() {
                            final amount = double.tryParse(value) ?? 0;
                            if (amount <= 0) {
                              _sizeQuantities[entry.key]!.remove(item['id']);
                            } else {
                              _sizeQuantities[entry.key]![
                                  item['id'] as String] = amount;
                            }
                          }),
                        ),
                      ),
                      SizedBox(
                        width: 32,
                        child: _isBaseIngredient(item['id'] as String)
                            ? const SizedBox.shrink()
                            : IconButton(
                                tooltip: 'Hapus ${item['name']} dari ukuran',
                                onPressed: () => _removeSizeIngredient(
                                    entry.key, item['id'] as String),
                                icon: const Icon(Icons.close_rounded, size: 17),
                              ),
                      ),
                    ]),
                  for (final subrecipe in _selectedSizeSubrecipes(entry.key))
                    Row(children: [
                      Expanded(
                        child: Text(
                          '${subrecipe['name']} · subresep',
                          style: const TextStyle(fontSize: 10),
                        ),
                      ),
                      SizedBox(
                        width: 84,
                        child: TextFormField(
                          key: ValueKey(
                              'recipe-size-subrecipe-quantity-${entry.key}-${subrecipe['id']}'),
                          initialValue: _quantityText(_sizeSubrecipeQuantities[
                                  entry.key]![subrecipe['id']] ??
                              1),
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'porsi',
                            isDense: true,
                          ),
                          onChanged: (value) => setState(() {
                            final amount = double.tryParse(value) ?? 0;
                            if (amount <= 0) {
                              _sizeSubrecipeQuantities[entry.key]!
                                  .remove(subrecipe['id']);
                            } else {
                              _sizeSubrecipeQuantities[entry.key]![
                                  subrecipe['id'] as String] = amount;
                            }
                          }),
                        ),
                      ),
                      SizedBox(
                        width: 32,
                        child: IconButton(
                          tooltip: 'Hapus ${subrecipe['name']} dari ukuran',
                          onPressed: () => _removeSizeSubrecipe(
                              entry.key, subrecipe['id'] as String),
                          icon: const Icon(Icons.close_rounded, size: 17),
                        ),
                      ),
                    ]),
                  if (_availableSubrecipes.isNotEmpty)
                    OutlinedButton.icon(
                      key: ValueKey('recipe-size-add-subrecipe-${entry.key}'),
                      onPressed: () async {
                        final picked = await showModalBottomSheet<String>(
                          context: context,
                          builder: (sheetContext) => SafeArea(
                            child: ListView(
                              shrinkWrap: true,
                              children: [
                                for (final row in _availableSubrecipes.where(
                                    (row) =>
                                        _sizeSubrecipeIds[entry.key]
                                            ?.contains(row['id']) !=
                                        true))
                                  ListTile(
                                    title: Text(
                                        row['name']?.toString() ?? 'Subresep'),
                                    onTap: () => Navigator.pop(
                                        sheetContext, row['id'] as String),
                                  ),
                              ],
                            ),
                          ),
                        );
                        if (picked != null && mounted) {
                          _addSizeSubrecipe(entry.key, picked);
                        }
                      },
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('Tambah subresep ukuran'),
                    ),
                  OutlinedButton.icon(
                    key: ValueKey('recipe-size-add-ingredient-${entry.key}'),
                    onPressed: () => _addSizeIngredient(entry.key),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Tambah bahan ukuran'),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'HPP ukuran: ${formatRupiah((_hpp + _sizeHpp(entry.key)).round())} · tambahan ${formatRupiah(_sizeHpp(entry.key).round())}${(_sizeManualHpp[entry.key]?.text.trim().isNotEmpty ?? false) ? ' (manual)' : ''}',
                    style: const TextStyle(
                        color: AppPalette.roast,
                        fontSize: 11,
                        fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ),
          OutlinedButton.icon(
            key: const ValueKey('recipe-add-size'),
            onPressed: _addSize,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Tambah ukuran'),
          ),
        ],
      );

  double _sizeHpp(String sizeId) {
    final manual = int.tryParse(_sizeManualHpp[sizeId]?.text.trim() ?? '');
    return manual?.toDouble() ?? _autoSizeHpp(sizeId);
  }

  double _autoSizeHpp(String sizeId) =>
      (_sizeQuantities[sizeId]?.entries.fold<double>(0, (total, entry) {
            final item = widget.items.firstWhere(
              (item) => item['id'] == entry.key,
              orElse: () => const {},
            );
            return total + entry.value * _number(item['averageUnitCost']);
          }) ??
          0) +
      (_sizeSubrecipeQuantities[sizeId]?.entries.fold<double>(0,
              (total, entry) {
            final recipe = _availableSubrecipes.firstWhere(
              (row) => row['id'] == entry.key,
              orElse: () => const {},
            );
            return total + entry.value * _number(recipe['hpp']);
          }) ??
          0);

  // Tambahan harga ukuran = HPP bahan ukuran itu sendiri, tanpa margin.
  // Harga dasar resep sudah memakai margin, jadi margin tidak diterapkan lagi.
  int? _sizeRecommendedPrice(String sizeId) {
    final hpp = _sizeHpp(sizeId).round();
    return hpp > 0 ? hpp : null;
  }

  Widget _replacementSelector(String modifierId, String optionName) {
    final ingredientKeys = _selectedIngredients
        .where((key) => key.endsWith(':'))
        .toList(growable: false);
    if (ingredientKeys.isEmpty) return const SizedBox.shrink();
    final current = _selectedIngredients
        .where((key) => key.endsWith(':$modifierId'))
        .map((key) => _replacements[key])
        .whereType<String>()
        .firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: DropdownButtonFormField<String?>(
        key: ValueKey('recipe-replaces-$modifierId'),
        initialValue: current,
        decoration: InputDecoration(
          labelText: 'Ganti bahan dasar (opsional) · $optionName',
          isDense: true,
        ),
        items: [
          const DropdownMenuItem<String?>(
              value: null, child: Text('Tidak mengganti')),
          for (final key in ingredientKeys)
            DropdownMenuItem<String?>(
              value: key.substring(0, key.length - 1),
              child: Text(_itemName(key.substring(0, key.length - 1))),
            ),
        ],
        onChanged: (value) => setState(() {
          for (final key in _selectedIngredients
              .where((key) => key.endsWith(':$modifierId'))) {
            if (value == null) {
              _replacements.remove(key);
            } else {
              _replacements[key] = value;
            }
          }
        }),
      ),
    );
  }

  String _itemName(String id) =>
      widget.items
          .where((item) => item['id'] == id)
          .map((item) => item['name']?.toString() ?? 'Bahan')
          .firstOrNull ??
      'Bahan';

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
          const SizedBox(width: 4),
          SizedBox(
            width: 68,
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
            height: 40,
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

  String _formatQuantity(double value) => inventoryQuantity(value);

  @override
  Widget build(BuildContext context) {
    final menuGroups = _groupsForMenu()
        .where((group) => _selectedGroupIds.contains(group['id']))
        .map((group) => ModifierGroup.fromJson({
              'id': group['id'],
              'title': group['title'],
              'required': _requiredGroups[group['id']] ?? false,
              'minSelections': (_requiredGroups[group['id']] ?? false) ? 1 : 0,
              'maxSelections': (_maxSelections[group['id']] ?? 1)
                  .clamp(1, (group['options'] as List<dynamic>).length),
              'options': [
                for (final option
                    in (group['options'] as List<dynamic>? ?? const []).where(
                        (option) =>
                            option is Map &&
                            option['isActive'] == true &&
                            _selectedOptionIds.contains(option['id'])))
                  option,
              ],
            }))
        .toList(growable: false);

    final viewportWidth = MediaQuery.sizeOf(context).width;
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
      title: Text(widget.recipe == null ? 'Buat resep' : 'Ubah resep'),
      content: SizedBox(
        width: (viewportWidth - 48).clamp(240.0, 500.0),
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
                        ? 'Resep ini hanya dipakai sebagai komponen, tidak tampil sebagai item kasir.': 'Pilih menu yang sudah ada atau buat item kasir otomatis dari harga pokok.',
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
                      final linkedGroupIds = widget.menuItems
                          .where((item) => item.id == value)
                          .expand((item) => item.modifierGroups)
                          .map((group) => group.id)
                          .toSet();
                      _selectedGroupIds
                        ..clear()
                        ..addAll(linkedGroupIds);
                      final linkedGroups = widget.menuItems
                          .where((item) => item.id == value)
                          .expand((item) => item.modifierGroups);
                      _requiredGroups
                        ..clear()
                        ..addEntries(linkedGroups.map(
                            (group) => MapEntry(group.id, group.required)));
                      _maxSelections
                        ..clear()
                        ..addEntries(linkedGroups.map((group) =>
                            MapEntry(group.id, group.maxSelections)));
                      _selectedOptionIds
                        ..clear()
                        ..addAll(linkedGroups.expand((group) =>
                            group.options.map((option) => option.id)));
                      _addDefaultModifierIngredients(_selectedOptionIds);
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
                          ? 'Buat item menu dengan harga dari harga pokok.'
                          : 'Jadikan subresep; resep ini tidak tampil di kasir.',
                      style: const TextStyle(
                          fontSize: 10, color: AppPalette.inkFaint),
                    ),
                    value: _createMenu,
                    onChanged: (value) => setState(() => _createMenu = value),
                  ),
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
                      'Menu baru memakai harga otomatis dari harga pokok dengan margin tetap 60%.',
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
                                  'Harga pokok ${formatRupiah(_number(subrecipe['hpp']).round())} per porsi',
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
                  for (final option in group.options) ...[
                    if (widget.canSetMenuPrice)
                      Padding(
                        padding: const EdgeInsets.only(left: 14, bottom: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Harga khusus ${option.name}',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                            SizedBox(
                              width: 112,
                              child: TextFormField(
                                key: ValueKey('modifier-price-${option.id}'),
                                initialValue:
                                    _priceOverrides[option.id]?.toString() ??
                                        '',
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                decoration: const InputDecoration(
                                  prefixText: 'Rp ',
                                  hintText: 'Global',
                                  isDense: true,
                                ),
                                onChanged: (value) => setState(() {
                                  _priceOverrides[option.id] =
                                      value.trim().isEmpty
                                          ? null
                                          : int.tryParse(value);
                                }),
                              ),
                            ),
                          ],
                        ),
                      ),
                    _ingredientSection(option.id,
                        title: 'Resep · ${option.name}'),
                    _replacementSelector(option.id, option.name),
                  ],
                _modifierMappingStep(),
                if (_menuCode != null || _createMenu) ...[
                  const SizedBox(height: 10),
                  _sizeVariantSection(),
                ],
                const SizedBox(height: 10),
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
                              child: Text('Harga pokok per porsi',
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
                        TextField(
                          controller: _typedSalePriceController,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          onChanged: (_) => setState(() {
                            final margin = _marginFromTypedPrice;
                            if (margin != null) _margin = margin;
                          }),
                          decoration: const InputDecoration(
                            labelText: 'Harga jual (opsional)',
                            helperText:
                                'Isi untuk menghitung margin kotor dari harga pokok per porsi.',
                          ),
                        ),
                        TextField(
                          controller: _targetYieldMl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText:
                                'Target yield espresso (ml, opsional)',
                            helperText:
                                'Volume espresso yang ditargetkan per porsi. Dipakai menghitung rasio seduh.',
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text('Base seduh',
                            style: TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        DropdownButtonFormField<String>(
                          key: const ValueKey('recipe-brew-base'),
                          initialValue: _brewBaseId ?? '',
                          decoration: const InputDecoration(
                            labelText: 'Base seduh terpakai',
                            helperText:
                                'Memilih base mengisi target yield dari hasil seduhannya.',
                          ),
                          items: [
                            const DropdownMenuItem(
                                value: '', child: Text('Tanpa base')),
                            for (final base in _brewBases)
                              DropdownMenuItem(
                                value: base['id'] as String,
                                child: Text(
                                    "${base['name']} · ${base['ratioLabel'] ?? '-'}"),
                              ),
                          ],
                          onChanged: (value) {
                            final id =
                                (value == null || value.isEmpty) ? null : value;
                            setState(() {
                              _brewBaseId = id;
                              final base = _brewBases
                                  .where((item) => item['id'] == id)
                                  .firstOrNull;
                              if (base != null) {
                                _targetYieldMl.text =
                                    _number(base['yieldMl']).toStringAsFixed(1);
                                _baseMethod =
                                    base['method']?.toString() ?? 'NORMALE';
                              }
                            });
                          },
                        ),
                        if (widget.onCreateBrewBase != null) ...[
                          const SizedBox(height: 10),
                          DropdownButtonFormField<String>(
                            key: const ValueKey('recipe-brew-base-bean'),
                            initialValue: _baseBeanId,
                            decoration: const InputDecoration(
                              labelText: 'Biji untuk base baru',
                              helperText:
                                  'Hanya bahan yang punya profil biji yang muncul.',
                            ),
                            items: [
                              for (final item in widget.items)
                                if ((item['beanSpecies'] as String?)
                                        ?.isNotEmpty ==
                                    true)
                                  DropdownMenuItem(
                                    value: item['id'] as String,
                                    child: Text(item['name']?.toString() ?? ''),
                                  ),
                            ],
                            onChanged: (value) =>
                                setState(() => _baseBeanId = value),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            key: const ValueKey('recipe-brew-base-dose'),
                            controller: _baseDose,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Dosis biji (g)',
                              helperText:
                                  'Rasio mengisi target yield: hasil = rasio × dosis.',
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final ratio in const <(String, double, String)>[
                                ('1:1', 1.0, 'RISTRETTO'),
                                ('1:2,1', 2.1, 'NORMALE'),
                                ('1:3', 3.0, 'LUNGO'),
                              ])
                                ChoiceChip(
                                  key: ValueKey(
                                      'recipe-brew-base-ratio-${ratio.$1}'),
                                  label: Text(ratio.$1),
                                  selected: _baseMethod == ratio.$3,
                                  onSelected: (_) {
                                    final dose = double.tryParse(
                                        _baseDose.text.trim());
                                    setState(() {
                                      _baseMethod = ratio.$3;
                                      if (dose != null && dose > 0) {
                                        _targetYieldMl.text =
                                            (dose * ratio.$2).toStringAsFixed(1);
                                      }
                                    });
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const ValueKey('recipe-brew-base-name'),
                                  controller: _baseName,
                                  decoration:
                                      const InputDecoration(labelText: 'Nama base'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonal(
                                onPressed: _baseBusy ? null : _saveBrewBase,
                                child: Text(
                                    _baseBusy ? 'Menyimpan…' : 'Simpan base'),
                              ),
                            ],
                          ),
                          if (_baseError != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(_baseError!,
                                  style: TextStyle(
                                      fontSize: 10,
                                      color:
                                          Theme.of(context).colorScheme.error)),
                            ),
                        ],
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
                              : (value) => setState(() {
                                    _margin = value.round();
                                    final price = recommendedSalePrice(
                                      hpp: _hpp.round(),
                                      targetMarginPercent: _margin,
                                    );
                                    _typedSalePriceController.text =
                                        price == null ? '' : '$price';
                                  }),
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
                                    ? 'Menu baru akan dibuat saat resep disimpan dengan harga berdasarkan harga pokok dan margin.'
                                    : 'Harga rekomendasi dihitung dari harga pokok resep dan margin target.',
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
                      'Isi harga beli bahan di Inventory untuk menghitung harga pokok.',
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
                  _componentQuantities.values.any((quantity) => quantity > 0) ||
                  _menuCode != null
              ? () {
                  if (!_formKey.currentState!.validate()) return;
                  final lines = _quantities.entries
                      .where((entry) => entry.value > 0)
                      .where((entry) {
                    final modifierId =
                        entry.key.substring(entry.key.lastIndexOf(':') + 1);
                    return modifierId.isEmpty ||
                        _selectedOptionIds.contains(modifierId);
                  }).map((entry) {
                    final separator = entry.key.lastIndexOf(':');
                    final modifierId = entry.key.substring(separator + 1);
                    return <String, Object?>{
                      'inventoryItemId': entry.key.substring(0, separator),
                      if (modifierId.isNotEmpty &&
                          _selectedOptionIds.contains(modifierId))
                        'modifierId': modifierId,
                      if (_replacements[entry.key] != null)
                        'replacesInventoryItemId': _replacements[entry.key],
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
                  final sizeVariants = _sizeNames.entries
                      .map((entry) {
                        final ownLines = [
                          ..._sizeQuantities[entry.key]!
                              .entries
                              .where((line) => line.value > 0)
                              .map((line) => <String, Object?>{
                                    'inventoryItemId': line.key,
                                    'quantity': line.value,
                                  }),
                          ..._sizeSubrecipeQuantities[entry.key]!
                              .entries
                              .where((line) =>
                                  line.value > 0 &&
                                  (_sizeSubrecipeIds[entry.key]
                                          ?.contains(line.key) ??
                                      false))
                              .map((line) => <String, Object?>{
                                    'recipeId': line.key,
                                    'quantity': line.value,
                                  }),
                        ];
                        // Reguler baru memakai bahan resep dasar jika tidak diubah.
                        final sizeLines = ownLines.isEmpty &&
                                widget.recipe == null &&
                                entry.key == 'size-0'
                            ? [
                                for (final line in lines)
                                  if (line['modifierId'] == null)
                                    <String, Object?>{
                                      'inventoryItemId':
                                          line['inventoryItemId'],
                                      'quantity': line['quantity'],
                                    },
                                for (final component in components)
                                  <String, Object?>{
                                    'recipeId': component['recipeId'],
                                    'quantity': component['quantity'],
                                  },
                              ]
                            : ownLines;
                        if (sizeLines.isEmpty) {
                          setState(() => _lineLimitError =
                              'Setidaknya satu bahan wajib di setiap ukuran.');
                          return null;
                        }
                        return <String, Object?>{
                          'name': entry.value.text.trim(),
                          'priceAdjustment': int.tryParse(
                                  _sizePriceAdjustments[entry.key]?.text
                                          .trim() ??
                                      '') ??
                              _sizeRecommendedPrice(entry.key) ??
                              0,
                          if (int.tryParse(
                                  _sizeManualHpp[entry.key]?.text.trim() ??
                                      '') !=
                              null)
                            'manualHpp': int.parse(
                                _sizeManualHpp[entry.key]!.text.trim()),
                          'servingMl': int.tryParse(
                              _sizeServingMl[entry.key]?.text.trim() ?? ''),
                          'lines': sizeLines,
                        };
                      })
                      .whereType<Map<String, Object?>>()
                      .toList(growable: false);
                  if (sizeVariants.length != _sizeNames.length) return;
                  if (lines.isEmpty &&
                      components.isEmpty &&
                      _modifierAttachments().isEmpty) {
                    return;
                  }

                  Navigator.pop(
                    context,
                    InventoryRecipeDraft(
                      name: _name.text.trim(),
                      category: _category.text.trim(),
                      menuCode: _menuCode,
                      targetMarginPercent: _margin,
                      salePrice: _typedSalePrice,
                      lines: lines,
                      components: components,
                      modifierAttachments: _modifierAttachments(),
                      sizeVariants: sizeVariants,
                      targetYieldMl:
                          double.tryParse(_targetYieldMl.text.trim()),
                      brewBaseId: _brewBaseId,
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
