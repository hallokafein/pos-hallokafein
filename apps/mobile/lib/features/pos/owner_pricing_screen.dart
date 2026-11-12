import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/app_theme.dart';
import '../../shared/motion.dart';
import 'pos_controller.dart';
import 'pos_models.dart';
import 'pos_session.dart';
import 'pos_repository.dart';
import 'rupiah_input_formatter.dart';

class OwnerPricingScreen extends ConsumerStatefulWidget {
  const OwnerPricingScreen({super.key, this.scrollable = true});

  final bool scrollable;

  @override
  ConsumerState<OwnerPricingScreen> createState() => _OwnerPricingScreenState();
}

class _OwnerPricingScreenState extends ConsumerState<OwnerPricingScreen> {
  String _selectedProductId = demoProducts.first.id;
  int _margin = 60;
  bool _saving = false;
  bool _recipeBusy = false;
  bool _dirty = false;
  String? _loadedProductId;
  final _manualHppController = TextEditingController();
  int? _loadedMargin;

  @override
  Widget build(BuildContext context) {
    final pos = ref.watch(posControllerProvider).value ?? const PosState();
    final products = ref.watch(menuProvider);
    if (products.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppPalette.surface,
              border: Border.all(color: AppPalette.line),
              borderRadius: BorderRadius.zero,
            ),
            child: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.menu_book_outlined,
                    size: 28, color: AppPalette.inkFaint),
                SizedBox(height: 9),
                Text('Katalog menu belum tersedia',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w700)),
                SizedBox(height: 4),
                Text(
                  'Harga pokok dapat diatur setelah menu tersedia.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppPalette.inkFaint, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final readyCount =
        pos.recipeLines.map((line) => line.productId).toSet().length;
    final selected = products.firstWhere(
      (product) => product.id == _selectedProductId,
      orElse: () => products.first,
    );
    if (!_dirty &&
        (_loadedProductId != selected.id ||
            _loadedMargin != selected.targetMarginPercent)) {
      _loadProduct(selected);
    }
    final recipeLines = pos.recipeLines
        .where((line) => line.productId == selected.id)
        .toList(growable: false);
    final hpp = calculateRecipeHpp(
      recipeLines: recipeLines,
      ingredients: pos.ingredients,
    );
    final manualHpp = _parseManualHpp();
    final effectiveHpp = manualHpp ??
        (recipeLines.isEmpty ||
                recipeCostBreakdown(
                            recipeLines: recipeLines,
                            ingredients: pos.ingredients)
                        .isComplete ==
                    false
            ? null
            : hpp);
    final recommended = effectiveHpp == null
        ? null
        : recommendedSalePrice(
            hpp: effectiveHpp,
            targetMarginPercent: _margin,
          );
    final wide = MediaQuery.sizeOf(context).width >= 900;

    final content = Padding(
      padding: EdgeInsets.fromLTRB(wide ? 22 : 16, 18, wide ? 22 : 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('OWNER · HARGA MENU',
                      style: TextStyle(
                        fontSize: 9,
                        letterSpacing: 1.25,
                        fontWeight: FontWeight.w800,
                        color: AppPalette.inkFaint,
                      )),
                  SizedBox(height: 6),
                  Text('Harga dari harga pokok',
                      style: TextStyle(
                        fontSize: 23,
                        height: 1.1,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.65,
                      )),
                  SizedBox(height: 5),
                  Text('Catat harga bahan dan takaran per porsi.',
                      style:
                          TextStyle(fontSize: 11, color: AppPalette.inkFaint)),
                ],
              ),
            ),
            if (wide) _configuredCount(readyCount, products.length),
          ]),
          const SizedBox(height: 16),
          if (!wide) ...[
            _configuredCount(readyCount, products.length),
            const SizedBox(height: 12),
            SizedBox(
              height: 106,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: products.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) => SizedBox(
                  width: 162,
                  child: _MenuChoice(
                    product: products[index],
                    selected: products[index].id == selected.id,
                    compact: true,
                    onTap: () => _selectProduct(products[index]),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 13),
            _editor(selected, recommended, pos),
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 250,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(bottom: 9),
                        child: Text('MENU',
                            style: TextStyle(
                              fontSize: 9,
                              letterSpacing: 1,
                              fontWeight: FontWeight.w800,
                              color: AppPalette.inkFaint,
                            )),
                      ),
                      for (final product in products) ...[
                        _MenuChoice(
                          product: product,
                          selected: product.id == selected.id,
                          onTap: () => _selectProduct(product),
                        ),
                        const SizedBox(height: 7),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(child: _editor(selected, recommended, pos)),
              ],
            ),
        ],
      ),
    );
    if (!widget.scrollable) return content;
    return Scrollbar(
      thumbVisibility: wide,
      child: SingleChildScrollView(child: content),
    );
  }

  Widget _configuredCount(int configured, int total) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: AppPalette.surface,
          border: Border.all(color: AppPalette.line),
          borderRadius: BorderRadius.zero,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.price_change_outlined,
              size: 14, color: AppPalette.roast),
          const SizedBox(width: 6),
          Text('Resep siap · $configured/$total menu',
              style: const TextStyle(
                  fontSize: 10,
                  color: AppPalette.inkSoft,
                  fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _recipeEditor(Product product, PosState pos) {
    final recipeLines = pos.recipeLines
        .where((line) => line.productId == product.id)
        .toList(growable: false);
    final breakdown = recipeCostBreakdown(
      recipeLines: recipeLines,
      ingredients: pos.ingredients,
    );
    final hpp = calculateRecipeHpp(
      recipeLines: recipeLines,
      ingredients: pos.ingredients,
    );

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppPalette.surfaceSoft,
        border: Border.all(color: AppPalette.line),
        borderRadius: BorderRadius.zero,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(
            child: Text('Resep per porsi',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          ),
          TextButton.icon(
            onPressed: _recipeBusy ? null : () => _manageIngredients(pos),
            icon: const Icon(Icons.inventory_2_outlined, size: 15),
            label: const Text('Bahan', style: TextStyle(fontSize: 10)),
            style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8)),
          ),
          IconButton(
            onPressed: _recipeBusy ||
                    pos.ingredients.isEmpty ||
                    recipeLines.length == pos.ingredients.length
                ? null
                : () => _addRecipeLine(product, pos),
            icon: const Icon(Icons.add_circle_outline_rounded, size: 19),
            tooltip: 'Tambah bahan ke resep',
            visualDensity: VisualDensity.compact,
          ),
        ]),
        if (recipeLines.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 4, 2, 2),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.soup_kitchen_outlined,
                  size: 17, color: AppPalette.inkFaint),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  pos.ingredients.isEmpty
                      ? 'Catat bahan dan harga belinya dulu, lalu masukkan ke resep ini.'
                      : 'Tambahkan bahan yang dipakai untuk satu porsi minuman ini.',
                  style: const TextStyle(
                      color: AppPalette.inkFaint, fontSize: 10, height: 1.4),
                ),
              ),
            ]),
          )
        else ...[
          for (final line in breakdown.lines)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Row(children: [
                Expanded(
                  child: Text(
                    '${line.ingredient.name} · ${_quantityLabel(line.quantity)} ${line.ingredient.unit}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: AppPalette.inkSoft, fontSize: 10),
                  ),
                ),
                Text(formatRupiah(line.cost),
                    style: const TextStyle(
                        color: AppPalette.ink,
                        fontSize: 10,
                        fontWeight: FontWeight.w700)),
                IconButton(
                  onPressed: _recipeBusy
                      ? null
                      : () => _editRecipeLine(
                          product, pos, line.ingredient.id, line.quantity),
                  icon: const Icon(Icons.edit_outlined, size: 14),
                  tooltip: 'Ubah takaran ${line.ingredient.name}',
                  visualDensity: VisualDensity.compact,
                  constraints:
                      const BoxConstraints(minWidth: 29, minHeight: 29),
                ),
                IconButton(
                  onPressed: _recipeBusy
                      ? null
                      : () =>
                          _removeRecipeLine(product, pos, line.ingredient.id),
                  icon: const Icon(Icons.close_rounded, size: 14),
                  tooltip: 'Hapus ${line.ingredient.name} dari resep',
                  visualDensity: VisualDensity.compact,
                  constraints:
                      const BoxConstraints(minWidth: 29, minHeight: 29),
                ),
              ]),
            ),
          if (breakdown.missingIngredientCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${breakdown.missingIngredientCount} bahan resep tidak ditemukan; buka Bahan untuk memeriksa.',
                style: const TextStyle(color: AppPalette.danger, fontSize: 9),
              ),
            ),
          const Divider(height: 18),
          Row(children: [
            const Expanded(
              child: Text('Harga pokok resep',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
            ),
            AnimatedSwitcher(
              duration: MotionDuration.resolve(context, MotionDuration.state),
              child: Text(formatRupiah(hpp),
                  key: ValueKey(hpp),
                  style: const TextStyle(
                      color: AppPalette.roast,
                      fontSize: 12,
                      fontWeight: FontWeight.w900)),
            ),
          ]),
        ],
        if (pos.ingredients.isEmpty) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _recipeBusy ? null : () => _manageIngredients(pos),
              icon: const Icon(Icons.add_rounded, size: 15),
              label: const Text('Catat bahan pertama',
                  style: TextStyle(fontSize: 10)),
            ),
          ),
        ] else if (recipeLines.isNotEmpty) ...[
          const SizedBox(height: 5),
          const Text(
            'Harga pokok = takaran resep × biaya per satuan (harga kemasan ÷ isi kemasan).',
            style: TextStyle(color: AppPalette.inkFaint, fontSize: 9),
          ),
          const SizedBox(height: 3),
          Text(
            '${pos.ingredients.length} bahan tercatat · harga bahan terbaru memperbarui harga pokok resep.',
            style: const TextStyle(color: AppPalette.inkFaint, fontSize: 9),
          ),
        ],
      ]),
    );
  }

  Future<void> _manageIngredients(PosState pos) async {
    var updated = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Bahan & harga beli'),
        content: SizedBox(
          width: 430,
          child: pos.ingredients.isEmpty
              ? const Text(
                  'Belum ada bahan. Catat nama bahan, jumlah dalam kemasan, dan harga beli kemasan tersebut.')
              : SizedBox(
                  height: math.min(pos.ingredients.length * 72.0, 360),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final ingredient in pos.ingredients)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(ingredient.name,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 13)),
                          subtitle: Text(
                            '${formatRupiah(ingredient.packagePrice)} / ${_quantityLabel(ingredient.packageQuantity)} ${ingredient.unit} kemasan',
                            style: const TextStyle(fontSize: 10),
                          ),
                          trailing: IconButton(
                            onPressed: () async {
                              Navigator.pop(dialogContext);
                              updated =
                                  await _editIngredient(ingredient) ?? false;
                            },
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            tooltip: 'Ubah ${ingredient.name}',
                          ),
                        ),
                    ],
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Tutup'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(dialogContext);
              _editIngredient(null);
            },
            icon: const Icon(Icons.add_rounded, size: 17),
            label: const Text('Tambah bahan'),
          ),
        ],
      ),
    );
    if (updated && mounted) setState(() {});
  }

  Future<bool?> _editIngredient(Ingredient? existing) async {
    final nameController = TextEditingController(text: existing?.name ?? '');
    final packageController = TextEditingController(
      text: existing == null ? '' : _quantityLabel(existing.packageQuantity),
    );
    final priceController = TextEditingController(
      text: existing == null
          ? ''
          : formatRupiahInput(existing.packagePrice.toString()),
    );
    var unit = existing?.unit ?? 'g';
    var saving = false;
    final unitInUse = existing != null &&
        (ref.read(posControllerProvider).value ?? const PosState())
            .recipeLines
            .any((line) => line.ingredientId == existing.id);

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => _DialogControllerOwner(
        controllers: [nameController, packageController, priceController],
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'Tambah bahan' : 'Ubah bahan'),
            content: SizedBox(
              width: 400,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(
                    controller: nameController,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'Nama bahan'),
                  ),
                  const SizedBox(height: 10),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: packageController,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9,.]'))
                        ],
                        decoration: const InputDecoration(
                            labelText: 'Isi kemasan', hintText: '1000'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: unit,
                        decoration: const InputDecoration(labelText: 'Satuan'),
                        items: const [
                          DropdownMenuItem(value: 'g', child: Text('g')),
                          DropdownMenuItem(value: 'ml', child: Text('ml')),
                          DropdownMenuItem(value: 'pcs', child: Text('pcs')),
                        ],
                        onChanged: unitInUse
                            ? null
                            : (value) {
                                if (value != null) {
                                  setDialogState(() => unit = value);
                                }
                              },
                      ),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  TextField(
                    controller: priceController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      RupiahInputFormatter()
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Harga beli per kemasan',
                      prefixText: 'Rp ',
                      hintText: 'Contoh: 85.000',
                    ),
                  ),
                  if (unitInUse)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                            'Satuan tidak bisa diganti selama bahan dipakai resep.',
                            style: TextStyle(
                                color: AppPalette.inkFaint, fontSize: 10)),
                      ),
                    ),
                ]),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        final quantity = _parseQuantity(packageController.text);
                        final price = parseRupiahInput(priceController.text);
                        if (nameController.text.trim().isEmpty ||
                            quantity == null ||
                            quantity <= 0 ||
                            price == null ||
                            price <= 0) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text(
                                    'Lengkapi nama, isi, dan harga bahan.')),
                          );
                          return;
                        }
                        setDialogState(() => saving = true);
                        try {
                          await ref
                              .read(posControllerProvider.notifier)
                              .saveIngredient(
                                Ingredient(
                                  id: existing?.id ??
                                      'ing-${DateTime.now().microsecondsSinceEpoch}',
                                  name: nameController.text.trim(),
                                  packageQuantity: quantity,
                                  packagePrice: price,
                                  unit: unit,
                                ),
                              );
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext, true);
                          }
                        } catch (_) {
                          if (dialogContext.mounted) {
                            setDialogState(() => saving = false);
                            ScaffoldMessenger.of(dialogContext).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Bahan belum tersimpan. Coba lagi.',
                                ),
                              ),
                            );
                          }
                        }
                      },
                child: Text(saving ? 'Menyimpan…' : 'Simpan bahan'),
              ),
            ],
          ),
        ),
      ),
    );
    return saved;
  }

  Future<void> _addRecipeLine(Product product, PosState pos) async {
    if (pos.ingredients.isEmpty || _recipeBusy) return;
    await _editRecipeLine(product, pos, null, 1);
  }

  Future<void> _editRecipeLine(
    Product product,
    PosState pos,
    String? ingredientId,
    double quantity,
  ) async {
    if (pos.ingredients.isEmpty || _recipeBusy) return;
    final recipeIngredientIds = pos.recipeLines
        .where((line) => line.productId == product.id)
        .map((line) => line.ingredientId)
        .toSet();
    final availableIngredients = ingredientId == null
        ? pos.ingredients
            .where((ingredient) => !recipeIngredientIds.contains(ingredient.id))
            .toList(growable: false)
        : pos.ingredients;
    if (availableIngredients.isEmpty) return;
    var selectedIngredientId = ingredientId ?? availableIngredients.first.id;
    final quantityController =
        TextEditingController(text: _quantityLabel(quantity));
    var saving = false;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => _DialogControllerOwner(
        controllers: [quantityController],
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(
                ingredientId == null ? 'Tambah ke resep' : 'Takaran resep'),
            content: SizedBox(
              width: 380,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedIngredientId,
                  decoration: const InputDecoration(labelText: 'Bahan'),
                  items: [
                    for (final ingredient in availableIngredients)
                      DropdownMenuItem(
                          value: ingredient.id,
                          child: Text(ingredient.name,
                              overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: ingredientId == null
                      ? (value) {
                          if (value != null) {
                            setDialogState(() => selectedIngredientId = value);
                          }
                        }
                      : null,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: quantityController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9,.]'))
                  ],
                  decoration: InputDecoration(
                    labelText: 'Takaran per porsi',
                    suffixText: pos.ingredients
                        .firstWhere((item) => item.id == selectedIngredientId)
                        .unit,
                    hintText: 'Contoh: 18',
                  ),
                ),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: saving ? null : () => Navigator.pop(dialogContext),
                  child: const Text('Batal')),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        final amount = _parseQuantity(quantityController.text);
                        if (amount == null || amount <= 0) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('Takaran harus lebih dari nol.')),
                          );
                          return;
                        }
                        final selectedIngredient = pos.ingredients.firstWhere(
                            (item) => item.id == selectedIngredientId);
                        if (amount > selectedIngredient.packageQuantity) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Takaran melebihi isi kemasan (${_quantityLabel(selectedIngredient.packageQuantity)} ${selectedIngredient.unit}).',
                              ),
                            ),
                          );
                          return;
                        }
                        final next = [
                          ...pos.recipeLines.where((line) =>
                              line.productId != product.id ||
                              line.ingredientId != selectedIngredientId),
                          RecipeLine(
                              productId: product.id,
                              ingredientId: selectedIngredientId,
                              quantity: amount),
                        ];
                        setDialogState(() => saving = true);
                        setState(() => _recipeBusy = true);
                        try {
                          await ref
                              .read(posControllerProvider.notifier)
                              .saveRecipeLines(product.id, next);
                          if (mounted) {
                            setState(() {});
                          }
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext, true);
                          }
                        } catch (_) {
                          if (dialogContext.mounted) {
                            setDialogState(() => saving = false);
                            ScaffoldMessenger.of(dialogContext).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Resep belum tersimpan. Coba lagi.',
                                ),
                              ),
                            );
                          }
                        } finally {
                          if (mounted) setState(() => _recipeBusy = false);
                        }
                      },
                child: Text(saving ? 'Menyimpan…' : 'Simpan takaran'),
              ),
            ],
          ),
        ),
      ),
    );
    if (saved == true && mounted) setState(() {});
  }

  Future<void> _removeRecipeLine(
      Product product, PosState pos, String ingredientId) async {
    if (_recipeBusy) return;
    setState(() => _recipeBusy = true);
    try {
      final next = pos.recipeLines
          .where((line) =>
              line.productId != product.id || line.ingredientId != ingredientId)
          .toList(growable: false);
      await ref
          .read(posControllerProvider.notifier)
          .saveRecipeLines(product.id, next);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Resep belum tersimpan. Coba lagi.')),
        );
      }
    } finally {
      if (mounted) setState(() => _recipeBusy = false);
    }
  }

  double? _parseQuantity(String value) =>
      double.tryParse(value.trim().replaceAll(',', '.'));

  String _quantityLabel(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : '$value';

  Widget _editor(Product product, int? recommended, PosState pos) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 520;
          return Container(
            decoration: BoxDecoration(
                color: AppPalette.surface,
                border: Border.all(color: AppPalette.line),
                borderRadius: BorderRadius.zero),
            child: Padding(
              padding: EdgeInsets.all(compact ? 15 : 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(product.category.toUpperCase(),
                                style: const TextStyle(
                                    color: AppPalette.inkFaint,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1)),
                            const SizedBox(height: 4),
                            Text(product.name,
                                style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -.4)),
                          ]),
                    ),
                    const Icon(Icons.tune_rounded,
                        size: 19, color: AppPalette.roast),
                  ]),
                  const SizedBox(height: 17),
                  _recipeEditor(product, pos),
                  const SizedBox(height: 17),
                  TextField(
                    controller: _manualHppController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (_) => setState(() => _dirty = true),
                    decoration: const InputDecoration(
                      labelText: 'Harga pokok manual (opsional)',
                      helperText: 'Kosongkan untuk memakai harga pokok dari resep.',
                    ),
                  ),
                  const SizedBox(height: 17),
                  Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                    const Expanded(
                        child: Text('Target margin kotor',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700))),
                    AnimatedSwitcher(
                      duration:
                          MotionDuration.resolve(context, MotionDuration.state),
                      transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child:
                              ScaleTransition(scale: animation, child: child)),
                      child: Text('$_margin%',
                          key: ValueKey(_margin),
                          style: const TextStyle(
                              color: AppPalette.roast,
                              fontSize: 16,
                              fontWeight: FontWeight.w900)),
                    ),
                  ]),
                  Slider(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    value: _margin.toDouble(),
                    min: 30,
                    max: 85,
                    divisions: 55,
                    label: '$_margin%',
                    activeColor: AppPalette.roast,
                    onChanged: (value) => setState(() {
                      _margin = value.round();
                      _dirty = true;
                    }),
                  ),
                  const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 3),
                      child: Row(children: [
                        Text('30%', style: _hintStyle),
                        Spacer(),
                        Text('85%', style: _hintStyle)
                      ])),
                  const SizedBox(height: 15),
                  _recommendation(product, recommended,
                      effectiveHpp: _effectiveHpp(product, pos)),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 46,
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: recommended == null || _saving
                          ? null
                          : () => _save(product, recommended),
                      icon: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.check_rounded, size: 18),
                      label: Text(
                          recommended == null
                              ? 'Tambahkan bahan resep untuk melihat rekomendasi'
                              : 'Terapkan harga ${formatRupiah(recommended)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w700)),
                      style: FilledButton.styleFrom(
                          backgroundColor: AppPalette.roast,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.zero)),
                    ),
                  ),
                  if (_effectiveHpp(product, pos) != null && !_dirty) ...[
                    const SizedBox(height: 9),
                    Center(
                        child: Text(
                            'Harga saat ini ${formatRupiah(product.price)}',
                            style: const TextStyle(
                                color: AppPalette.inkFaint, fontSize: 10))),
                  ],
                ],
              ),
            ),
          );
        },
      );

  int? _effectiveHpp(Product product, PosState pos) {
    final manualHpp = _parseManualHpp();
    if (manualHpp != null) return manualHpp;
    final recipe = pos.recipeLines
        .where((line) => line.productId == product.id)
        .toList(growable: false);
    if (recipe.isEmpty ||
        !recipeCostBreakdown(recipeLines: recipe, ingredients: pos.ingredients)
            .isComplete) {
      return null;
    }
    return calculateRecipeHpp(
        recipeLines: recipe, ingredients: pos.ingredients);
  }

  Widget _recommendation(Product product, int? recommended,
      {required int? effectiveHpp}) {
    final hpp = effectiveHpp ?? 0;
    final profit = recommended == null ? null : recommended - hpp;
    final currentPrice = product.price;
    return AnimatedContainer(
      duration: MotionDuration.resolve(context, MotionDuration.state),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
          color: AppPalette.roast, borderRadius: BorderRadius.zero),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.coffee_rounded, color: Colors.white70, size: 15),
          const SizedBox(width: 7),
          const Expanded(
              child: Text('HARGA REKOMENDASI',
                  style: TextStyle(
                      color: Colors.white70,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1))),
          Text('MARGIN $_margin%',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 9,
                  fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(height: 6),
        AnimatedSwitcher(
          duration: MotionDuration.resolve(context, MotionDuration.state),
          transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                  position: Tween<Offset>(
                          begin: const Offset(0, .08), end: Offset.zero)
                      .animate(animation),
                  child: child)),
          child: Text(recommended == null ? '—' : formatRupiah(recommended),
              key: ValueKey(recommended),
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  height: 1.15,
                  letterSpacing: -.8,
                  fontWeight: FontWeight.w900)),
        ),
        const SizedBox(height: 12),
        Container(height: 1, color: Colors.white.withValues(alpha: .18)),
        const SizedBox(height: 10),
        Wrap(spacing: 15, runSpacing: 7, children: [
          _Breakdown(
              label: 'Harga pokok',
              value: effectiveHpp == null ? '—' : formatRupiah(hpp)),
          _Breakdown(
              label: 'Selisih kotor/porsi',
              value: profit == null ? '—' : formatRupiah(profit)),
          if (effectiveHpp != null)
            _Breakdown(
                label: 'Harga sekarang', value: formatRupiah(currentPrice)),
        ]),
        const SizedBox(height: 9),
        Text(
            effectiveHpp == null
                ? 'Harga tampil setelah resep per porsi dicatat.'
                : 'Rumus: harga pokok resep ÷ (1 − margin). Belum termasuk biaya operasional.',
            style: const TextStyle(color: Colors.white70, fontSize: 9)),
      ]),
    );
  }

  @override
  void dispose() {
    _manualHppController.dispose();
    super.dispose();
  }

  void _selectProduct(Product product) {
    setState(() {
      _selectedProductId = product.id;
      _loadProduct(product);
    });
  }

  void _loadProduct(Product product) {
    _loadedProductId = product.id;
    _loadedMargin = product.targetMarginPercent;
    _margin = product.targetMarginPercent.clamp(30, 85);
    _manualHppController.text =
        product.manualHpp == null ? '' : '${product.manualHpp}';
    _dirty = false;
  }

  int? _parseManualHpp() {
    final value = int.tryParse(
        _manualHppController.text.replaceAll(RegExp(r'[^0-9]'), ''));
    return value != null && value > 0 ? value : null;
  }

  Future<void> _save(Product product, int salePrice) async {
    final pos = ref.read(posControllerProvider).value ?? const PosState();
    final recipeLines = pos.recipeLines
        .where((line) => line.productId == product.id)
        .toList(growable: false);
    final manualHpp = _parseManualHpp();
    if (manualHpp == null &&
        (recipeLines.isEmpty ||
            !recipeCostBreakdown(
                    recipeLines: recipeLines, ingredients: pos.ingredients)
                .isComplete)) {
      return;
    }
    final hpp = manualHpp ??
        calculateRecipeHpp(
            recipeLines: recipeLines, ingredients: pos.ingredients);
    if (hpp <= 0) return;
    setState(() => _saving = true);
    try {
      final session = ref.read(posSessionProvider);
      if (session != null) {
        await ref.read(posControllerProvider.notifier).saveMenuCatalogItem(
              product: product.copyWith(
                  targetMarginPercent: _margin,
                  manualHpp: manualHpp,
                  clearManualHpp: manualHpp == null),
              salePrice: salePrice,
            );
      }
      await ref.read(posControllerProvider.notifier).saveMenuPricing(
          product: product,
          hpp: hpp,
          targetMarginPercent: _margin,
          manualHpp: manualHpp);
      if (!mounted) return;
      setState(() => _dirty = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Harga ${product.name} diterapkan: ${formatRupiah(salePrice)}.')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
          'Penyimpanan harga belum dipastikan selesai. Periksa katalog dan harga pokok sebelum mencoba lagi.',
        ),
      ));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

const _hintStyle = TextStyle(fontSize: 9, color: AppPalette.inkFaint);

class _DialogControllerOwner extends StatefulWidget {
  const _DialogControllerOwner({
    required this.controllers,
    required this.child,
  });

  final List<TextEditingController> controllers;
  final Widget child;

  @override
  State<_DialogControllerOwner> createState() => _DialogControllerOwnerState();
}

class _DialogControllerOwnerState extends State<_DialogControllerOwner> {
  @override
  void dispose() {
    for (final controller in widget.controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _MenuChoice extends StatelessWidget {
  const _MenuChoice(
      {required this.product,
      required this.selected,
      required this.onTap,
      this.compact = false});
  final Product product;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MotionPressable(
        onTap: onTap,
        borderRadius: BorderRadius.zero,
        child: AnimatedContainer(
          duration: MotionDuration.resolve(context, MotionDuration.state),
          padding: EdgeInsets.all(compact ? 9 : 10),
          decoration: BoxDecoration(
              color: selected ? AppPalette.crema : AppPalette.surface,
              border: Border.all(
                  color: selected ? const Color(0xffa9c0af) : AppPalette.line,
                  width: selected ? 1.3 : 1),
              borderRadius: BorderRadius.zero),
          child: compact
              ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(Icons.local_cafe_outlined,
                        size: 15,
                        color:
                            selected ? AppPalette.roast : AppPalette.inkFaint),
                    const Spacer(),
                    if (product.hpp != null)
                      const Icon(Icons.check_circle,
                          size: 13, color: AppPalette.success)
                  ]),
                  const Spacer(),
                  Text(product.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 10, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text(
                      product.hpp == null
                          ? 'Resep belum dibuat'
                          : formatRupiah(product.price),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: AppPalette.inkFaint, fontSize: 9)),
                ])
              : Row(children: [
                  Container(
                      width: 31,
                      height: 31,
                      decoration: BoxDecoration(
                          color:
                              selected ? Colors.white : AppPalette.surfaceSoft,
                          borderRadius: BorderRadius.zero),
                      child: Icon(Icons.local_cafe_outlined,
                          size: 16,
                          color: selected
                              ? AppPalette.roast
                              : AppPalette.inkFaint)),
                  const SizedBox(width: 9),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(product.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 10, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 3),
                        Text(
                            product.hpp == null
                                ? 'Resep belum dibuat'
                                : formatRupiah(product.price),
                            style: const TextStyle(
                                color: AppPalette.inkFaint, fontSize: 9)),
                      ])),
                  if (product.hpp != null)
                    const Icon(Icons.check_circle,
                        size: 13, color: AppPalette.success),
                ]),
        ),
      );
}

class _Breakdown extends StatelessWidget {
  const _Breakdown({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 8)),
        const SizedBox(height: 2),
        Text(value,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w700)),
      ]);
}
