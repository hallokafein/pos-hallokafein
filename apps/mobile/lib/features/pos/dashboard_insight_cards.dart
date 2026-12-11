import 'package:flutter/material.dart';

import '../../shared/app_theme.dart';
import 'dashboard_anomalies.dart';
import 'dashboard_breakdown.dart';
import 'revenue_target.dart';

/// Kartu `Persediaan`: satu baris per bahan yang perlu keputusan, dengan
/// batang stok terhadap batas restok.
class StockCard extends StatelessWidget {
  const StockCard({super.key, required this.items, this.compact = false});

  /// Saran restok dari `/analytics/restock-suggestions`.
  final List<Map<String, dynamic>> items;
  final bool compact;

  static const maxRows = 5;

  bool _hasThreshold(Map<String, dynamic> row) =>
      ((row['reorderLevel'] as num?)?.toDouble() ?? 0) > 0;

  @override
  Widget build(BuildContext context) {
    final rows = items.where(_hasThreshold).take(maxRows).toList();
    return _Card(
      cardKey: 'dashboard-stock-card',
      title: 'Persediaan',
      compact: compact,
      child: rows.isEmpty
          ? Text('Belum ada bahan di bawah batas restok',
              key: const ValueKey('stock-empty'),
              style: TextStyle(
                  fontSize: compact ? 10 : 11, color: AppPalette.inkFaint))
          : Column(
              children: [
                for (final row in rows)
                  _StockRow(row: row, compact: compact),
              ],
            ),
    );
  }
}

class _StockRow extends StatelessWidget {
  const _StockRow({required this.row, required this.compact});

  final Map<String, dynamic> row;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final unit = row['baseUnit']?.toString();
    final available = (row['availableQuantity'] as num?)?.toDouble() ?? 0;
    final threshold = (row['reorderLevel'] as num?)?.toDouble() ?? 0;
    final status = row['status']?.toString();
    final color = status == 'URGENT'
        ? AppPalette.danger
        : status == 'REORDER'
            ? AppPalette.warning
            : AppPalette.roast;
    final fraction =
        threshold <= 0 ? 0.0 : (available / threshold).clamp(0.0, 1.0).toDouble();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(row['name']?.toString() ?? 'Bahan',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: compact ? 10 : 11,
                    fontWeight: FontWeight.w700)),
          ),
          Text(
            '${quantityText(available, unit)} / ${quantityText(threshold, unit)}',
            key: ValueKey('stock-${row['name']}'),
            style: TextStyle(
                fontSize: compact ? 9 : 10, color: AppPalette.inkSoft),
          ),
        ]),
        const SizedBox(height: 4),
        ClipRect(
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 4,
            backgroundColor: AppPalette.cremaDark,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ]),
    );
  }
}

/// Kartu `Menu terlaris`: lima batang mendatar, urut unit menurun.
class MenuCard extends StatelessWidget {
  const MenuCard({super.key, required this.menus, this.compact = false});

  final List<MenuShare> menus;
  final bool compact;

  @override
  Widget build(BuildContext context) => _Card(
        cardKey: 'dashboard-menu-card',
        title: 'Menu terlaris · 28 hari',
        compact: compact,
        child: menus.isEmpty
            ? Text('Belum ada menu terjual',
                key: const ValueKey('menu-empty'),
                style: TextStyle(
                    fontSize: compact ? 10 : 11, color: AppPalette.inkFaint))
            : Column(children: [
                for (final menu in menus)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Expanded(
                              child: Text(menu.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: compact ? 10 : 11,
                                      color: AppPalette.ink)),
                            ),
                            Text(
                              '${menu.units} · ${menu.percentLabel}',
                              key: ValueKey('menu-${menu.name}'),
                              style: TextStyle(
                                  fontSize: compact ? 9 : 10,
                                  color: AppPalette.inkSoft),
                            ),
                          ]),
                          const SizedBox(height: 3),
                          ClipRect(
                            child: LinearProgressIndicator(
                              value: menu.fractionOfTop,
                              minHeight: 4,
                              backgroundColor: AppPalette.cremaDark,
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                  AppPalette.roast),
                            ),
                          ),
                        ]),
                  ),
              ]),
      );
}

/// Kartu `Pembayaran`: strip 3 px dengan dua bagian, lalu keterangan.
class PaymentCard extends StatelessWidget {
  const PaymentCard({super.key, required this.shares, this.compact = false});

  final List<PaymentShare> shares;
  final bool compact;

  @override
  Widget build(BuildContext context) => _Card(
        cardKey: 'dashboard-payment-card',
        title: 'Pembayaran',
        compact: compact,
        child: shares.isEmpty
            ? Text('Belum ada pembayaran untuk rentang ini',
                key: const ValueKey('payment-empty'),
                style: TextStyle(
                    fontSize: compact ? 10 : 11, color: AppPalette.inkFaint))
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  height: 3,
                  child: Row(children: [
                    for (final share in shares)
                      Expanded(
                        flex: share.percentTenths.clamp(0, 1000),
                        child: ColoredBox(
                          color: share.method == 'CASH'
                              ? AppPalette.roast
                              : AppPalette.roastDeep,
                        ),
                      ),
                  ]),
                ),
                const SizedBox(height: 8),
                for (final share in shares)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Row(children: [
                      Expanded(
                        child: Text(share.label,
                            style: TextStyle(
                                fontSize: compact ? 10 : 11,
                                color: AppPalette.ink)),
                      ),
                      Text(
                        '${compactRupiah(share.amount)} · ${share.percentLabel}',
                        key: ValueKey('payment-${share.method}'),
                        style: TextStyle(
                            fontSize: compact ? 9 : 10,
                            color: AppPalette.inkSoft),
                      ),
                    ]),
                  ),
              ]),
      );
}

/// Kartu `Anomali`: daftar kejadian per hari, maksimal lima.
class AnomalyCard extends StatelessWidget {
  const AnomalyCard({super.key, required this.items, this.compact = false});

  final List<SalesAnomaly> items;
  final bool compact;

  @override
  Widget build(BuildContext context) => _Card(
        cardKey: 'dashboard-anomaly-card',
        title: 'Anomali · 14 hari',
        compact: compact,
        child: items.isEmpty
            ? Text('Tidak ada anomali omzet',
                key: const ValueKey('anomaly-empty'),
                style: TextStyle(
                    fontSize: compact ? 10 : 11, color: AppPalette.inkFaint))
            : Column(children: [
                for (final item in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            margin: const EdgeInsets.only(top: 4, right: 8),
                            width: 6,
                            height: 6,
                            color: item.isSpike
                                ? AppPalette.roast
                                : AppPalette.warning,
                          ),
                          Expanded(
                            child: Text(
                              '${dayLabel(item.day)} · ${item.label} · '
                              '${compactRupiah(item.amount)} '
                              '(biasa ${compactRupiah(item.expected)})',
                              key: ValueKey('anomaly-${item.day}'),
                              style: TextStyle(
                                  fontSize: compact ? 10 : 11,
                                  color: AppPalette.ink),
                            ),
                          ),
                        ]),
                  ),
              ]),
      );
}

/// Kerangka kartu yang sama untuk keempat kartu: putih, garis 1 px, sudut 0.
class _Card extends StatelessWidget {
  const _Card({
    required this.cardKey,
    required this.title,
    required this.child,
    required this.compact,
  });

  final String cardKey;
  final String title;
  final Widget child;
  final bool compact;

  @override
  Widget build(BuildContext context) => Container(
        key: ValueKey(cardKey),
        width: double.infinity,
        padding: EdgeInsets.all(compact ? 12 : 14),
        decoration: BoxDecoration(
          color: AppPalette.surface,
          border: Border.all(color: AppPalette.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: TextStyle(
                  fontSize: compact ? 9 : 10,
                  fontWeight: FontWeight.w800,
                  color: AppPalette.inkSoft)),
          const SizedBox(height: 8),
          child,
        ]),
      );
}

const _monthLabels = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Agu',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];

/// `2026-12-10` -> `10 Des`.
String dayLabel(String isoDay) {
  final date = DateTime.tryParse(isoDay);
  if (date == null) return isoDay;
  return '${date.day} ${_monthLabels[date.month - 1]}';
}

/// Jumlah bahan dalam satuan tampilan: ml → L, g → kg, biji tetap.
String quantityText(double value, String? baseUnit) {
  switch (baseUnit) {
    case 'MILLILITER':
      return '${_count(value / 1000)} L';
    case 'GRAM':
      return '${_count(value / 1000)} kg';
    case 'EACH':
      return '${value.round()} pcs';
    default:
      return _count(value);
  }
}

String _count(double value) {
  if ((value - value.roundToDouble()).abs() < 0.05) {
    return value.round().toString();
  }
  return value.toStringAsFixed(1).replaceAll('.', ',');
}
