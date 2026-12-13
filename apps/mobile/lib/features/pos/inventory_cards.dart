import 'package:flutter/material.dart';

import '../../shared/app_theme.dart';

/// Inventory cards use the cafe palette and keep the same stock-first hierarchy
/// for both Owner and Barista views.
abstract final class _InventoryCardPalette {
  static const ink = AppPalette.ink;
  static const graphite = AppPalette.roastDeep;
  static const secondary = AppPalette.inkFaint;
  static const tile = AppPalette.surfaceSoft;
  static const border = AppPalette.line;
}

class InventoryIngredientCard extends StatelessWidget {
  const InventoryIngredientCard({
    super.key,
    required this.name,
    required this.unitLabel,
    required this.stockLabel,
    required this.reorderLabel,
    required this.category,
    required this.nutrition,
    required this.isLowStock,
    required this.isActive,
    this.typeLabel,
    this.unitCostLabel,
    this.thumbnailUrl,
    this.compact = false,
    this.isBean = false,
    this.onTap,
    this.onReceipt,
    this.onAdjustment,
    this.onReorderLevel,
    this.shortageMenuNames = const [],
  });

  final String name;
  final String unitLabel;
  final String stockLabel;
  final String reorderLabel;
  final String? category;
  final String? nutrition;
  final String? unitCostLabel;
  final String? thumbnailUrl;
  final bool compact;

  /// Menandai bahan berupa biji kopi supaya mudah dibedakan di daftar.
  final bool isBean;
  final VoidCallback? onTap;
  final bool isLowStock;
  final bool isActive;
  final String? typeLabel;
  final VoidCallback? onReceipt;
  final VoidCallback? onAdjustment;
  final VoidCallback? onReorderLevel;

  /// Menus that cannot be made for one serving because of this ingredient.
  final List<String> shortageMenuNames;

  @override
  Widget build(BuildContext context) {
    final statusColor = isLowStock
        ? AppPalette.warning
        : isActive
            ? AppPalette.success
            : _InventoryCardPalette.secondary;
    if (compact) {
      return Card(
        margin: const EdgeInsets.only(bottom: 7),
        elevation: 0,
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: const BorderSide(color: _InventoryCardPalette.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
            child: Row(
              children: [
                _IngredientThumbnail(
                  name: name,
                  unitLabel: unitLabel,
                  imageUrl: thumbnailUrl,
                  accent: statusColor,
                  lowStock: isLowStock,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _InventoryCardPalette.ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -.15,
                        ),
                      ),
                      if (isBean || typeLabel != null)
                        Text(
                          [
                            if (isBean) 'BIJI KOPI',
                            if (typeLabel != null) typeLabel!,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isBean
                                ? AppPalette.roast
                                : _InventoryCardPalette.secondary,
                            fontSize: 10,
                            fontWeight:
                                isBean ? FontWeight.w800 : FontWeight.w400,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  '$stockLabel $unitLabel',
                  style: TextStyle(
                    color: isLowStock
                        ? AppPalette.warning
                        : _InventoryCardPalette.graphite,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: const BorderSide(color: _InventoryCardPalette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _MaterialGlyph(unitLabel: unitLabel, color: statusColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 7,
                        runSpacing: 4,
                        children: [
                          Text(name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _InventoryCardPalette.ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -.25,
                              )),
                          if (typeLabel != null)
                            _StatusPill(
                              label: typeLabel!.toUpperCase(),
                              icon: Icons.category_outlined,
                              color: AppPalette.roast,
                              background: AppPalette.crema,
                            ),
                          if (shortageMenuNames.isNotEmpty)
                            _StatusPill(
                              label: 'KURANG UNTUK ${shortageMenuNames.first.toUpperCase()}${shortageMenuNames.length > 1 ? ' +${shortageMenuNames.length - 1}' : ''}',
                              icon: Icons.error_outline,
                              color: AppPalette.danger,
                              background: AppPalette.dangerBg,
                            ),
                          if (isLowStock)
                            _StatusPill(
                              label: 'STOK RENDAH',
                              icon: Icons.warning_amber_rounded,
                              color: AppPalette.warning,
                              background: AppPalette.warningBg,
                            )
                          else if (isActive)
                            const _StatusPill(
                              label: 'AKTIF',
                              icon: Icons.check_circle_outline,
                              color: AppPalette.success,
                              background: AppPalette.successBg,
                            ),
                          if (!isActive)
                            const _StatusPill(
                              label: 'NONAKTIF',
                              icon: Icons.pause_circle_outline,
                              color: _InventoryCardPalette.secondary,
                              background: _InventoryCardPalette.tile,
                            ),
                        ],
                      ),
                      if (category != null && category!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(category!,
                            style: const TextStyle(
                              color: _InventoryCardPalette.secondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            )),
                      ],
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 9),
                        decoration: BoxDecoration(
                          color: isLowStock
                              ? AppPalette.warningBg
                              : _InventoryCardPalette.tile,
                          borderRadius: BorderRadius.zero,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('STOK TERSISA',
                                      style: TextStyle(
                                        color: _InventoryCardPalette.secondary,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: .7,
                                      )),
                                  const SizedBox(height: 2),
                                  Text('$stockLabel $unitLabel',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: isLowStock
                                            ? AppPalette.warning
                                            : _InventoryCardPalette.ink,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures()
                                        ],
                                      )),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text('Batas $reorderLabel $unitLabel',
                                  textAlign: TextAlign.end,
                                  style: const TextStyle(
                                    color: _InventoryCardPalette.secondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  )),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (unitCostLabel != null || nutrition != null) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 11),
                child: Divider(height: 1, color: _InventoryCardPalette.border),
              ),
              if (unitCostLabel != null)
                _InfoLine(
                  icon: Icons.payments_outlined,
                  label: 'Biaya bahan rata-rata / $unitLabel',
                  value: unitCostLabel!,
                ),
              if (nutrition != null) ...[
                if (unitCostLabel != null) const SizedBox(height: 7),
                _InfoLine(
                  icon: Icons.science_outlined,
                  label: 'Label nutrisi',
                  value: nutrition!,
                ),
              ],
            ],
            if (onReceipt != null ||
                onAdjustment != null ||
                onReorderLevel != null) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 11),
                child: Divider(height: 1, color: _InventoryCardPalette.border),
              ),
              LayoutBuilder(
                builder: (context, constraints) {
                  final actions = [
                    if (onReceipt != null)
                      _CardAction(
                        icon: Icons.add_box_outlined,
                        label: 'Stok masuk',
                        onPressed: onReceipt!,
                      ),
                    if (onAdjustment != null)
                      _CardAction(
                        icon: Icons.tune_rounded,
                        label: 'Sesuaikan',
                        onPressed: onAdjustment!,
                      ),
                    if (onReorderLevel != null)
                      _CardAction(
                        icon: Icons.notifications_active_outlined,
                        label: 'Stok minimum',
                        onPressed: onReorderLevel!,
                      ),
                  ];
                  if (constraints.maxWidth < 360) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var index = 0;
                            index < actions.length;
                            index++) ...[
                          if (index > 0) const SizedBox(height: 7),
                          actions[index],
                        ],
                      ],
                    );
                  }
                  return Wrap(
                    spacing: 8,
                    runSpacing: 7,
                    children: actions,
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class InventoryRecipeLineView {
  const InventoryRecipeLineView({
    required this.name,
    required this.quantity,
    this.modifier,
  });

  final String name;
  final String quantity;
  final String? modifier;
}

class InventoryRecipeCard extends StatelessWidget {
  const InventoryRecipeCard({
    super.key,
    required this.name,
    required this.isTracked,
    required this.lines,
    required this.lineCount,
    required this.menuLabel,
    this.hppLabel,
    this.priceLabel,
    this.servingsLabel,
    this.onTap,
    this.onDelete,
  });

  final String name;
  final bool isTracked;
  final List<InventoryRecipeLineView> lines;
  final int lineCount;
  final String menuLabel;
  final String? hppLabel;
  final String? priceLabel;
  final String? servingsLabel;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        elevation: 0,
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: const BorderSide(color: _InventoryCardPalette.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _RecipeGlyph(lineCount: lineCount),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 7,
                        runSpacing: 4,
                        children: [
                          Text(name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _InventoryCardPalette.ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -.25,
                              )),
                          _StatusPill(
                            label: isTracked ? 'RESEP AKTIF' : 'BELUM DIATUR',
                            icon: isTracked
                                ? Icons.check_circle_outline
                                : Icons.pending_outlined,
                            color: isTracked
                                ? AppPalette.success
                                : _InventoryCardPalette.secondary,
                            background: isTracked
                                ? AppPalette.successBg
                                : _InventoryCardPalette.tile,
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      if (menuLabel.isNotEmpty)
                        Row(
                          children: [
                            const Icon(Icons.link_outlined,
                                size: 13,
                                color: _InventoryCardPalette.secondary),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text('Menu: $menuLabel',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: _InventoryCardPalette.secondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  )),
                            ),
                          ],
                        ),
                      const SizedBox(height: 9),
                      if (lines.isNotEmpty)
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final line in lines.take(3))
                              _IngredientChip(line: line),
                            if (lineCount > 3) _CountChip(count: lineCount - 3),
                          ],
                        ),
                      if (servingsLabel != null)
                        _InfoLine(
                          icon: Icons.local_cafe_outlined,
                          label: 'Stok',
                          value: servingsLabel!,
                        ),
                      if (hppLabel != null || priceLabel != null) ...[
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 11),
                          child: Divider(
                              height: 1, color: _InventoryCardPalette.border),
                        ),
                        if (hppLabel != null)
                          _InfoLine(
                            icon: Icons.calculate_outlined,
                            label: 'Harga pokok per porsi',
                            value: hppLabel!,
                          ),
                        if (priceLabel != null) ...[
                          if (hppLabel != null) const SizedBox(height: 7),
                          _InfoLine(
                            icon: Icons.sell_outlined,
                            label: 'Harga menu',
                            value: priceLabel!,
                            valueColor: AppPalette.success,
                          ),
                        ],
                      ],
                      if (onTap != null || onDelete != null)
                        Padding(
                          padding: EdgeInsets.only(top: 9),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              if (onTap != null)
                                const Icon(
                                  Icons.edit_outlined,
                                  size: 16,
                                  color: _InventoryCardPalette.graphite,
                                ),
                              if (onDelete != null) ...[
                                if (onTap != null) const SizedBox(width: 8),
                                IconButton(
                                  key:
                                      const ValueKey('inventory-recipe-delete'),
                                  tooltip: 'Hapus resep',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: onDelete,
                                  icon: const Icon(Icons.delete_outline_rounded,
                                      size: 18),
                                ),
                              ],
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _IngredientThumbnail extends StatelessWidget {
  const _IngredientThumbnail({
    required this.name,
    required this.unitLabel,
    required this.imageUrl,
    required this.accent,
    required this.lowStock,
  });

  final String name;
  final String unitLabel;
  final String? imageUrl;
  final Color accent;
  final bool lowStock;

  @override
  Widget build(BuildContext context) {
    final hasImage = imageUrl != null && imageUrl!.trim().isNotEmpty;
    return SizedBox.square(
      dimension: 38,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: lowStock ? AppPalette.warningBg : AppPalette.crema,
          border: Border.all(color: _InventoryCardPalette.border),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (hasImage)
              Image.network(
                imageUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _IngredientPlaceholder(
                  name: name,
                  unitLabel: unitLabel,
                  accent: accent,
                ),
              )
            else
              _IngredientPlaceholder(
                name: name,
                unitLabel: unitLabel,
                accent: accent,
              ),
            Positioned(
              right: 2,
              bottom: 2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                color: accent,
                child: Text(
                  unitLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 8,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IngredientPlaceholder extends StatelessWidget {
  const _IngredientPlaceholder({
    required this.name,
    required this.unitLabel,
    required this.accent,
  });

  final String name;
  final String unitLabel;
  final Color accent;

  IconData get _icon {
    final normalized = name.toLowerCase();
    if (normalized.contains('kopi') || normalized.contains('coffee')) {
      return Icons.coffee_rounded;
    }
    if (normalized.contains('susu') || normalized.contains('milk')) {
      return Icons.water_drop_rounded;
    }
    if (normalized.contains('gula') || normalized.contains('syrup')) {
      return Icons.local_drink_rounded;
    }
    if (unitLabel == 'pcs') return Icons.inventory_2_outlined;
    return Icons.grain_rounded;
  }

  @override
  Widget build(BuildContext context) => Icon(
        _icon,
        size: 21,
        color: accent,
      );
}

class _MaterialGlyph extends StatelessWidget {
  const _MaterialGlyph({required this.unitLabel, required this.color});

  final String unitLabel;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 52,
        height: 52,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              decoration: BoxDecoration(
                color: _InventoryCardPalette.tile,
                borderRadius: BorderRadius.zero,
                border: Border.all(color: _InventoryCardPalette.border),
              ),
              child: const Center(
                child: Icon(Icons.inventory_2_outlined,
                    size: 31, color: _InventoryCardPalette.graphite),
              ),
            ),
            Positioned(
              bottom: 4,
              right: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.zero,
                ),
                child: Text(unitLabel,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 8,
                      fontWeight: FontWeight.w800,
                    )),
              ),
            ),
          ],
        ),
      );
}

class _RecipeGlyph extends StatelessWidget {
  const _RecipeGlyph({required this.lineCount});

  final int lineCount;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 52,
        height: 52,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              decoration: BoxDecoration(
                color: _InventoryCardPalette.graphite,
                borderRadius: BorderRadius.zero,
              ),
              child: const Center(
                child: Icon(Icons.local_cafe_outlined,
                    size: 31, color: Colors.white),
              ),
            ),
            Positioned(
              right: -2,
              top: -2,
              child: Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xfffdeb9e),
                  borderRadius: BorderRadius.zero,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: Text('$lineCount',
                    style: const TextStyle(
                      color: _InventoryCardPalette.ink,
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                    )),
              ),
            ),
          ],
        ),
      );
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.label,
    required this.icon,
    required this.color,
    required this.background,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.zero,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
            Text(label,
                style: TextStyle(
                  color: color,
                  fontSize: 9,
                  fontWeight: FontWeight.w900,
                  letterSpacing: .35,
                )),
          ],
        ),
      );
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor = _InventoryCardPalette.ink,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: _InventoryCardPalette.secondary),
          const SizedBox(width: 7),
          Expanded(
            child: Text(label,
                style: const TextStyle(
                  color: _InventoryCardPalette.secondary,
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                )),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(value,
                textAlign: TextAlign.end,
                style: TextStyle(
                  color: valueColor,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                )),
          ),
        ],
      );
}

class _IngredientChip extends StatelessWidget {
  const _IngredientChip({required this.line});

  final InventoryRecipeLineView line;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(maxWidth: 230),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: _InventoryCardPalette.tile,
          borderRadius: BorderRadius.zero,
        ),
        child: Text(
          '${line.name}${line.modifier == null ? '' : ' · ${line.modifier}'}  ${line.quantity}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: _InventoryCardPalette.graphite,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
}

class _CountChip extends StatelessWidget {
  const _CountChip({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: AppPalette.crema,
          borderRadius: BorderRadius.zero,
        ),
        child: Text('+$count bahan',
            style: const TextStyle(
              color: AppPalette.roastDeep,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            )),
      );
}

class _CardAction extends StatelessWidget {
  const _CardAction({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final button = OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 17),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: _InventoryCardPalette.graphite,
        side: const BorderSide(color: _InventoryCardPalette.border),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        minimumSize: const Size(48, 48),
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      ),
    );
    return button;
  }
}
