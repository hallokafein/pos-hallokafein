import 'package:flutter/material.dart';

import '../../shared/app_theme.dart';
import '../../shared/app_type.dart';
import 'dashboard_kpi.dart';
import 'revenue_target.dart';
import 'revenue_target_card.dart';

/// Baris kartu KPI. Empat kartu sejajar bila lebar cukup, 2 × 2 bila sempit.
class DashboardKpiGrid extends StatelessWidget {
  const DashboardKpiGrid({
    super.key,
    required this.omzet,
    required this.target,
    required this.kpi,
    this.periodLabel = 'hari ini',
    this.previousLabel = 'kemarin',
  });

  final int? omzet;
  final int? target;
  final DashboardKpi kpi;
  final String periodLabel;

  /// Nama pembanding pada kartu transaksi: `kemarin`, `7 hari sebelumnya`.
  final String previousLabel;

  @override
  Widget build(BuildContext context) {
    const gap = 12.0;
    return LayoutBuilder(builder: (context, constraints) {
      // Susunan baris mengikuti lebar layar, tetapi ukuran huruf mengikuti
      // lebar kartu: empat kartu sejajar selalu lebih sempit dari satu kartu
      // selebar halaman.
      final screenWidth = MediaQuery.sizeOf(context).width;
      final fourUp = screenWidth >= 700;
      final cardWidth = fourUp
          ? (constraints.maxWidth - gap * 3) / 4
          : (constraints.maxWidth - gap) / 2;
      final compact = cardWidth < 300;
      final omzetCard = RevenueTargetCard(
        omzet: omzet,
        target: target,
        compact: compact,
        delta: _omzetDelta(),
        sparkline: kpi.omzetSparkline,
        periodLabel: periodLabel,
      );
      final transactions = _KpiCard(
        cardKey: const ValueKey('kpi-transactions'),
        label: 'Transaksi',
        value: kpi.transactions?.toString() ?? '—',
        note: kpi.transactions == null
            ? null
            : transactionDelta(kpi.transactions!, kpi.transactionsPrevious,
                label: previousLabel),
        compact: compact,
      );
      final average = _KpiCard(
        cardKey: const ValueKey('kpi-average'),
        label: 'Rata-rata per transaksi',
        value: kpi.averageTicket == null
            ? '—'
            : compactRupiah(kpi.averageTicket!),
        note: _averageNote(),
        compact: compact,
      );
      final margin = _KpiCard(
        cardKey: const ValueKey('kpi-margin'),
        label: 'Margin kotor',
        value: kpi.marginPercent == null
            ? '—'
            : '${kpi.marginPercent}%${kpi.marginLinesWithoutHpp > 0 ? '*' : ''}',
        note: _marginNote(),
        compact: compact,
      );

      if (!fourUp) {
        final half = (constraints.maxWidth - gap) / 2;
        return Column(children: [
          _Row(cards: [omzetCard, transactions], half: half, gap: gap),
          const SizedBox(height: gap),
          _Row(cards: [average, margin], half: half, gap: gap),
        ]);
      }
      return _Row(
        cards: [omzetCard, transactions, average, margin],
        half: null,
        gap: gap,
      );
    });
  }

  /// Pembanding omzet terhadap kemarin, dengan aturan sama seperti kartu lain:
  /// persen bila dasar cukup, rupiah dasar saja bila transaksinya di bawah 5.
  String? _omzetDelta() {
    final today = kpi.omzet;
    final yesterday = kpi.omzetPrevious;
    final yesterdayTransactions = kpi.transactionsPrevious;
    if (today == null || yesterday == null || yesterday <= 0) return null;
    if (yesterdayTransactions == null || yesterdayTransactions < 5) {
      return 'vs $previousLabel ${compactRupiah(yesterday)}';
    }
    return '${signedPercent((today - yesterday) / yesterday * 100)} '
        'vs $previousLabel ${compactRupiah(yesterday)}';
  }

  /// Pembanding margin 28 hari, ditambah peringatan HPP yang belum lengkap.
  /// Pembanding hilang bila HPP hari ini atau HPP seluruh hari dasar tidak ada.
  String? _marginNote() {
    final parts = <String>[];
    final baseline = kpi.marginBaselinePercent;
    final margin = kpi.marginPercent;
    if (baseline != null && margin != null) {
      final diff = margin - baseline;
      parts.add('${diff >= 0 ? '+' : ''}$diff poin vs $baseline%');
    }
    if (kpi.marginLinesWithoutHpp > 0) {
      parts.add('${kpi.marginLinesWithoutHpp} baris tanpa HPP');
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// Pembanding rata-rata 28 hari, atau jumlah transaksi bila basis terlalu tipis.
  String? _averageNote() {
    final baseline = kpi.averageTicketBaseline;
    final ticket = kpi.averageTicket;
    if (baseline == null || ticket == null || baseline <= 0) return null;
    if (kpi.averageTicketBaselineTransactions < 5) {
      return 'dasar hanya ${kpi.averageTicketBaselineTransactions} transaksi';
    }
    return '${signedPercent((ticket - baseline) / baseline * 100)} '
        'vs ${compactRupiah(baseline)}';
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.cards, required this.half, required this.gap});

  final List<Widget> cards;

  /// Lebar tetap untuk susunan 2 × 2. `null` berarti bagi rata.
  final double? half;
  final double gap;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var index = 0; index < cards.length; index++) ...[
              if (index > 0) SizedBox(width: gap),
              if (half == null)
                Expanded(child: cards[index])
              else
                SizedBox(width: half, child: cards[index]),
            ],
          ],
        ),
      );
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.cardKey,
    required this.label,
    required this.value,
    required this.compact,
    this.note,
  });

  final Key cardKey;
  final String label;
  final String value;
  final String? note;
  final bool compact;

  @override
  Widget build(BuildContext context) => Container(
        key: cardKey,
        constraints: BoxConstraints(minHeight: compact ? 92 : 104),
        padding: EdgeInsets.all(compact ? 12 : 14),
        decoration: BoxDecoration(
          color: AppPalette.surface,
          border: Border.all(color: AppPalette.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, maxLines: 2, style: AppType.meta),
            const SizedBox(height: 6),
            Text(
              value,
              style: AppType.value(compact).copyWith(
                color:
                    value == '—' ? AppPalette.inkFaint : AppPalette.roastDeep,
              ),
            ),
            if (note != null && note!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(note!, maxLines: 3, style: AppType.meta),
            ],
          ],
        ),
      );
}
