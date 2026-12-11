import 'package:flutter/material.dart';

import '../../shared/app_theme.dart';
import 'revenue_target.dart';
import 'sparkline.dart';

/// Kartu omzet bersih dengan bar target. Bar dan label target hanya muncul
/// bila target sudah diisi.
class RevenueTargetCard extends StatelessWidget {
  const RevenueTargetCard({
    super.key,
    required this.omzet,
    required this.target,
    this.periodLabel = 'hari ini',
    this.compact = false,
    this.delta,
    this.sparkline = const [],
  });

  /// Omzet bersih dalam rupiah. `null` berarti belum ada data.
  final int? omzet;

  /// Target omzet untuk periode yang sama. `null` berarti target belum diisi.
  final int? target;

  final String periodLabel;

  /// Ukuran ponsel: angka 22 px, padding 12 px.
  final bool compact;

  /// Baris pembanding, misal `+7,8% vs Rp 690rb`. `null` berarti disembunyikan.
  final String? delta;

  /// Omzet 13 hari terakhir, terlama dulu. Kosong berarti garis disembunyikan.
  final List<int> sparkline;

  @override
  Widget build(BuildContext context) {
    final omzetValue = omzet;
    final progress = omzetValue == null || target == null || target! <= 0
        ? null
        : RevenueTargetProgress(omzet: omzetValue, target: target!);
    return Container(
      key: const ValueKey('dashboard-revenue-card'),
      constraints: BoxConstraints(minHeight: compact ? 92 : 104),
      padding: EdgeInsets.all(compact ? 12 : 14),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        border: Border.all(color: AppPalette.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Omzet bersih · $periodLabel',
            maxLines: 2,
            style: TextStyle(
                fontSize: compact ? 9 : 10, color: AppPalette.inkSoft)),
        const SizedBox(height: 6),
        Text(
          omzetValue == null ? '—' : compactRupiah(omzetValue),
          key: const ValueKey('dashboard-revenue-value'),
          style: TextStyle(
            fontFamily: 'Roboto',
            fontSize: compact ? 22 : 31,
            fontWeight: FontWeight.w700,
            letterSpacing: compact ? -.6 : -1.1,
            height: 1.08,
            color: omzetValue == null
                ? AppPalette.inkFaint
                : AppPalette.roastDeep,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (sparkline.length >= 2) ...[
          SizedBox(height: compact ? 6 : 8),
          Sparkline(points: sparkline, height: compact ? 20 : 26),
        ],
        if (delta != null && delta!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(delta!,
              key: const ValueKey('dashboard-revenue-delta'),
              maxLines: 2,
              style: TextStyle(
                  fontSize: compact ? 9 : 10, color: AppPalette.inkSoft)),
        ],
        if (progress != null) ...[
          const SizedBox(height: 8),
          Text(
            'dari ${compactRupiah(target!)} · '
            '${progress.reached ? 'tercapai' : 'kurang ${compactRupiah(progress.remaining)}'}',
            key: const ValueKey('revenue-target-label'),
            maxLines: 3,
            style: TextStyle(
                fontSize: compact ? 9 : 10, color: AppPalette.inkSoft),
          ),
          const SizedBox(height: 6),
          _TargetTrack(percent: progress.percent),
        ],
      ]),
    );
  }
}

/// Bar tipis 4 px. Lebar isi memakai persen bulat ke bawah, sama dengan label.
class _TargetTrack extends StatelessWidget {
  const _TargetTrack({required this.percent});

  final int percent;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Target omzet',
        value: '$percent%',
        child: ClipRect(
          child: Stack(children: [
            Container(
              key: const ValueKey('revenue-target-track'),
              height: 4,
              color: AppPalette.crema,
            ),
            FractionallySizedBox(
              widthFactor: percent / 100,
              child: Container(
                key: const ValueKey('revenue-target-fill'),
                height: 4,
                color: AppPalette.roast,
              ),
            ),
          ]),
        ),
      );
}

/// Angka omzet bersih dari baris `sales-daily`: total − refund.
int netFromSalesRow(Map<String, dynamic> row) {
  final gross = (row['grossAmount'] as num?)?.toDouble() ?? 0;
  final refund = (row['refundAmount'] as num?)?.toDouble() ?? 0;
  return (gross - refund).round();
}
