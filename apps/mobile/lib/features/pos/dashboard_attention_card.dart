import 'package:flutter/material.dart';

import '../../shared/app_theme.dart';
import 'dashboard_attention.dart';

/// Blok "Perlu perhatian": maksimal lima baris, urut dari paling mendesak.
class AttentionCard extends StatelessWidget {
  const AttentionCard({
    super.key,
    required this.items,
    this.compact = false,
    this.onOpen,
  });

  final List<AttentionItem> items;
  final bool compact;

  /// Dipanggil saat baris stok atau HPP diketuk. Baris tanpa tujuan tidak
  /// bisa diketuk.
  final ValueChanged<AttentionTarget>? onOpen;

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('dashboard-attention'),
        padding: EdgeInsets.all(compact ? 12 : 14),
        decoration: BoxDecoration(
          color: AppPalette.surface,
          border: Border.all(color: AppPalette.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('Perlu perhatian',
                style: TextStyle(
                    fontSize: compact ? 9 : 10,
                    fontWeight: FontWeight.w800,
                    color: AppPalette.inkSoft)),
            if (items.isNotEmpty) ...[
              const SizedBox(width: 6),
              Text('(${items.length})',
                  key: const ValueKey('dashboard-attention-count'),
                  style: TextStyle(
                      fontSize: compact ? 9 : 10,
                      color: AppPalette.inkFaint)),
            ],
          ]),
          const SizedBox(height: 8),
          if (items.isEmpty)
            Text('Tidak ada yang mendesak',
                key: const ValueKey('dashboard-attention-empty'),
                style: TextStyle(
                    fontSize: compact ? 10 : 11,
                    color: AppPalette.inkFaint))
          else
            for (final item in items)
              _AttentionRow(
                item: item,
                compact: compact,
                onTap: onOpen == null || item.target == AttentionTarget.none
                    ? null
                    : () => onOpen!(item.target),
              ),
        ]),
      );
}

class _AttentionRow extends StatelessWidget {
  const _AttentionRow({
    required this.item,
    required this.compact,
    required this.onTap,
  });

  final AttentionItem item;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            margin: const EdgeInsets.only(top: 3, right: 8),
            width: 6,
            height: 6,
            color: switch (item.severity) {
              AttentionSeverity.urgent => AppPalette.danger,
              AttentionSeverity.reorder => AppPalette.warning,
              AttentionSeverity.info => AppPalette.inkFaint,
            },
          ),
          Expanded(
            child: Text(item.text,
                style: TextStyle(
                    fontSize: compact ? 10 : 11, color: AppPalette.ink)),
          ),
        ]),
      );
    if (onTap == null) {
      return KeyedSubtree(
        key: ValueKey('attention-${item.text}'),
        child: row,
      );
    }
    return InkWell(
      key: ValueKey('attention-${item.text}'),
      onTap: onTap,
      child: row,
    );
  }
}
