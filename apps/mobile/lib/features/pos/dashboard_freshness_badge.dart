import 'package:flutter/material.dart';

import '../../shared/app_theme.dart';
import 'dashboard_freshness.dart';

/// Pil kecil umur data. Warna `warning` hanya bila data tertinggal; saat itu
/// ketuk berfungsi memuat ulang.
class FreshnessBadge extends StatelessWidget {
  const FreshnessBadge({
    super.key,
    required this.freshness,
    this.now,
    this.onRefresh,
  });

  final DataFreshness freshness;

  /// Waktu acuan untuk tes.
  final DateTime? now;

  /// Muat ulang. Hanya dipakai saat data tertinggal.
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final stale = freshness.isStale(now: now);
    final label = freshnessLabel(freshness, now: now);
    final pill = Container(
      key: const ValueKey('dashboard-freshness-badge'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: stale ? AppPalette.warningBg : AppPalette.cremaDark,
        border: Border.all(
          color: stale ? AppPalette.warning : AppPalette.line,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: stale ? AppPalette.warning : AppPalette.inkFaint,
        ),
      ),
    );
    if (!stale || onRefresh == null) return pill;
    return InkWell(
      key: const ValueKey('dashboard-freshness-refresh'),
      onTap: onRefresh,
      child: pill,
    );
  }
}
