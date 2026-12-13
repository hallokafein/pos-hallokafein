import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/app_theme.dart';
import 'dashboard_anomalies.dart';
import 'dashboard_attention.dart';
import 'dashboard_attention_card.dart';
import 'dashboard_breakdown.dart';
import 'dashboard_forecast.dart';
import 'dashboard_freshness.dart';
import 'dashboard_freshness_badge.dart';
import 'dashboard_hours.dart';
import 'dashboard_hours_cards.dart';
import 'dashboard_insight_cards.dart';
import 'dashboard_kpi.dart';
import 'dashboard_kpi_cards.dart';
import 'dashboard_prediction_card.dart';
import 'dashboard_revenue_chart.dart';
import 'pos_api_client.dart';
import 'report_sections.dart';
import 'revenue_target.dart';

/// Ringkasan dashboard dengan pemilih rentang. Omzet, transaksi, rata-rata,
/// margin, dan target dihitung ulang dari baris yang sama saat rentang
/// berganti; tidak ada permintaan ulang.
///
/// Omzet, pembanding, target, dan saran stok dimuat terpisah. Bila satu
/// permintaan gagal, bagian lain tetap tampil.
class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key, this.onOpenTab});

  /// Membuka tab Laporan lain, misalnya `Bahan Baku` atau `Penjualan`.
  final ValueChanged<String>? onOpenTab;

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  bool _loading = true;
  bool _failed = false;
  int _windowDays = 1;
  int _hourWindow = 7;
  // Kategori kartu yang tampil pada layar ponsel: 0 penjualan, 1 menu,
  // 2 operasional. Layar lebar menampilkan semuanya dalam dua kolom.
  int _section = 0;
  String _today = '';

  List<Map<String, dynamic>> _rows = const [];
  Map<String, dynamic>? _comparison;
  List<Map<String, dynamic>> _targets = const [];
  List<Map<String, dynamic>> _businessHours = const [];
  List<Map<String, dynamic>> _hourly = const [];
  List<Map<String, dynamic>> _restock = const [];
  List<Map<String, dynamic>> _payments = const [];
  List<Map<String, dynamic>> _menus = const [];
  Map<String, dynamic>? _forecast;
  DataFreshness? _freshness;

  @override
  void initState() {
    super.initState();
    _today = _todayIso();
    _load();
  }

  String _todayIso() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
  }

  Future<void> _load() async {
    final api = ref.read(posApiClientProvider);
    final day = _today;
    if (mounted) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    // 60 hari: cukup untuk 30 hari terakhir dan 30 hari pembandingnya.
    final from = shiftIsoDay(day, -59);
    final salesRequest = api.fetchSalesDailyRows(from: from, to: day);
    final hourlyRequest = _loadHourly(api, shiftIsoDay(day, -6), day);
    final comparisonRequest = _loadComparison(api, day);
    final settingsRequest = _loadSettings(api);
    final restockRequest = _loadRestock(api);
    // 30 hari: cukup untuk rentang terpanjang, dan menu memakai 28 hari
    // terakhirnya di sisi API.
    final breakdownRequest = _loadBreakdown(api, from, day);
    final forecastRequest = _loadForecast(api);
    final freshnessRequest = _loadFreshness(api);

    var rows = const <Map<String, dynamic>>[];
    Map<String, dynamic>? comparison;
    var failed = false;
    try {
      rows = await salesRequest;
      comparison = await comparisonRequest;
    } catch (_) {
      failed = true;
    }
    final hourly = await hourlyRequest;
    final settings = await settingsRequest;
    final restock = await restockRequest;
    final breakdown = await breakdownRequest;
    final forecast = await forecastRequest;
    final freshness = await freshnessRequest;

    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = failed;
      _rows = rows;
      _comparison = comparison;
      _targets = settings.targets;
      _businessHours = settings.hours;
      _hourly = hourly;
      _restock = restock;
      _payments = breakdown.payments;
      _menus = breakdown.menus;
      _forecast = forecast;
      _freshness = freshness;
    });
  }

  /// Penanda air ETL. Gagal dimuat berarti badge hilang, bukan diisi jam
  /// karangan; angka lain tetap tampil.
  Future<DataFreshness?> _loadFreshness(PosApiClient api) async {
    try {
      return parseFreshness(await api.fetchFreshness());
    } catch (_) {
      return null;
    }
  }

  /// Prediksi menu 14 hari. Gagal dimuat berarti kartu menulis alasannya,
  /// bagian lain tetap tampil.
  Future<Map<String, dynamic>?> _loadForecast(PosApiClient api) async {
    try {
      return await api.fetchSalesForecast(limit: 1);
    } catch (_) {
      return null;
    }
  }

  /// Pembayaran per hari dan menu terlaris. Gagal dimuat berarti kedua kartu
  /// kosong, bagian lain tetap tampil.
  Future<({List<Map<String, dynamic>> payments, List<Map<String, dynamic>> menus})>
      _loadBreakdown(PosApiClient api, String from, String to) async {
    try {
      final payload = await api.fetchSalesBreakdown(from: from, to: to);
      List<Map<String, dynamic>> read(String key) =>
          (payload[key] as List<dynamic>? ?? const <dynamic>[])
              .whereType<Map>()
              .map((row) => Map<String, dynamic>.from(row))
              .toList(growable: false);
      return (payments: read('payments'), menus: read('menus'));
    } catch (_) {
      return (
        payments: const <Map<String, dynamic>>[],
        menus: const <Map<String, dynamic>>[],
      );
    }
  }

  /// Saran restok yang gagal dimuat dianggap kosong: blok perhatian hanya
  /// kehilangan baris stok, bukan seluruh layar.
  Future<List<Map<String, dynamic>>> _loadRestock(PosApiClient api) async {
    try {
      final payload = await api.fetchRestockSuggestions();
      final rows = payload['suggestions'] as List<dynamic>? ?? const [];
      return rows
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  /// Pembanding hari ini dan kemarin sampai jam yang sama. Bila gagal, delta
  /// disembunyikan, bukan diganti kemarin penuh.
  Future<Map<String, dynamic>?> _loadComparison(
    PosApiClient api,
    String day,
  ) async {
    try {
      return await api.fetchSalesComparison(day: day);
    } catch (_) {
      return null;
    }
  }

  /// Target atau jam buka yang gagal dimuat dianggap kosong: bar target dan
  /// latar abu hilang, bagian lain tetap tampil.
  Future<({List<Map<String, dynamic>> targets, List<Map<String, dynamic>> hours})>
      _loadSettings(PosApiClient api) async {
    try {
      final settings = await api.fetchOutletSettings();
      List<Map<String, dynamic>> read(String key) =>
          (settings[key] as List<dynamic>? ?? const <dynamic>[])
              .whereType<Map>()
              .map((row) => Map<String, dynamic>.from(row))
              .toList(growable: false);
      final List<Map<String, dynamic>> targets = read('revenueTargets');
      final List<Map<String, dynamic>> hours = read('businessHours');
      return (targets: targets, hours: hours);
    } catch (_) {
      return (
        targets: const <Map<String, dynamic>>[],
        hours: const <Map<String, dynamic>>[],
      );
    }
  }

  /// Penjualan per jam 7 hari terakhir. Gagal dimuat berarti kartu jam kosong.
  Future<List<Map<String, dynamic>>> _loadHourly(
    PosApiClient api,
    String from,
    String to,
  ) async {
    try {
      return await api.fetchSalesHourly(from: from, to: to);
    } catch (_) {
      return const [];
    }
  }

  /// Jumlah target harian yang berlaku di rentang ini. `null` bila belum ada
  /// satu hari pun punya target.
  int? get _targetTotal {
    var total = 0;
    var any = false;
    for (var step = _windowDays - 1; step >= 0; step--) {
      final amount = targetAmountForDay(
        _targets,
        shiftIsoDay(_today, -step),
      );
      if (amount == null) continue;
      total += amount;
      any = true;
    }
    return any ? total : null;
  }

  /// Pembayaran rentang terpilih, dari baris 30 hari.
  List<PaymentShare> get _paymentShares {
    final start = shiftIsoDay(_today, -(_windowDays - 1));
    return paymentShares(_payments
        .where((row) => (row['day']?.toString() ?? '').compareTo(start) >= 0)
        .toList(growable: false));
  }

  String get _periodLabel => switch (_windowDays) {
        1 => 'hari ini',
        7 => '7 hari terakhir',
        _ => '30 hari terakhir',
      };

  String get _previousLabel => switch (_windowDays) {
        1 => 'kemarin',
        7 => '7 hari sebelumnya',
        _ => '30 hari sebelumnya',
      };

  /// Baris 7 hari terakhir, dipakai kartu hari ramai.
  List<WeekdayBar> get _weekdayBars => weekdayBars(
        _rows
            .where((row) => (row['day']?.toString() ?? '')
                .compareTo(shiftIsoDay(_today, -6)) >=
                0)
            .toList(growable: false),
        _today,
      );

  /// Jam tutup: satu hari untuk `Hari ini`, dan hanya jam yang tutup di semua
  /// hari untuk `7 hari`.
  Set<int> _closedHours() {
    if (_businessHours.isEmpty) return const {};
    if (_hourWindow == 1) {
      return closedHours(_businessHours, DateTime.parse(_today).weekday);
    }
    return closedHoursAcrossDays(_businessHours, [
      for (var step = 0; step < 7; step++)
        DateTime.parse(shiftIsoDay(_today, -step)).weekday,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    // Di bawah 1000 px satu kolom. Mulai 1000 px dua kolom: kiri 58%, kanan
    // 42%, sesuai bagian 2.1 dokumen rencana.
    final compact = width < 1000;
    final wide = !compact;
    final kpi = DashboardKpi.fromRows(
      _rows,
      today: _today,
      windowDays: _windowDays,
      comparison: _comparison,
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('RINGKASAN · ${_periodLabel.toUpperCase()}',
            style: const TextStyle(
                fontSize: 9,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w800,
                color: AppPalette.inkFaint)),
        const SizedBox(height: 7),
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          const Expanded(
            child: Text('Ringkasan outlet',
                style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.6)),
          ),
          if (_freshness != null)
            FreshnessBadge(freshness: _freshness!, onRefresh: _load),
        ]),
        const SizedBox(height: 12),
        _RangePicker(
          selected: _windowDays,
          compact: compact,
          onChanged: (days) => setState(() => _windowDays = days),
        ),
        const SizedBox(height: 12),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 26),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (_failed)
          _ErrorPanel(onRetry: _load)
        else ...[
          DashboardKpiGrid(
            omzet: kpi.omzet,
            target: _targetTotal,
            kpi: kpi,
            periodLabel: _periodLabel,
            previousLabel: _previousLabel,
          ),
          const SizedBox(height: 12),
          if (wide)
            _TwoColumns(
              left: [
                RevenueChartCard(series: kpi.revenueSeries, compact: compact),
                HoursCard(
                  totals: hourTotals(
                    _hourly,
                    day: _hourWindow == 1 ? _today : null,
                  ),
                  closedHours: _closedHours(),
                  windowDays: _hourWindow,
                  onChanged: (days) => setState(() => _hourWindow = days),
                  compact: compact,
                ),
                WeekdayCard(
                  bars: _weekdayBars,
                  busiest: busiestWeekday(_weekdayBars),
                  quietest: quietestWeekday(_weekdayBars),
                  compact: compact,
                ),
                MenuCard(menus: topMenus(_menus), compact: compact),
                PaymentCard(shares: _paymentShares, compact: compact),
              ],
              right: [
                AttentionCard(
                  items: buildAttentionItems(
                    restockSuggestions: _restock,
                    linesWithoutHpp: kpi.marginLinesWithoutHpp,
                  ),
                  compact: compact,
                  onOpen: widget.onOpenTab == null
                      ? null
                      : (target) =>
                          widget.onOpenTab!(attentionTabLabel(target)),
                ),
                StockCard(items: _restock, compact: compact),
                PredictionCard(
                  forecast: menuForecast(_forecast),
                  reason: forecastEmptyReason(_forecast),
                  compact: compact,
                ),
                AnomalyCard(
                  items: salesAnomalies(_rows, today: _today),
                  compact: compact,
                ),
              ],
            )
          else ...[
            if (width < 700) ...[
              ReportSectionChips(
                labels: const ['Penjualan', 'Menu', 'Operasional'],
                selected: _section,
                onSelected: (index) => setState(() => _section = index),
              ),
              const SizedBox(height: 12),
            ],
            for (final card in width < 700
                ? _cardsFor(_section, kpi, compact)
                : [
                    for (var section = 0; section < 3; section++)
                      ..._cardsFor(section, kpi, compact),
                  ])
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: card,
              ),
          ],
        ],
      ]),
    );
  }

  /// Kartu untuk satu kategori. Layar ponsel menampilkan satu kategori,
  /// layar lebar menampilkan semuanya.
  List<Widget> _cardsFor(int section, DashboardKpi kpi, bool compact) =>
      switch (section) {
        1 => [
            MenuCard(menus: topMenus(_menus), compact: compact),
            PaymentCard(shares: _paymentShares, compact: compact),
          ],
        2 => [
            AttentionCard(
              items: buildAttentionItems(
                restockSuggestions: _restock,
                linesWithoutHpp: kpi.marginLinesWithoutHpp,
              ),
              compact: compact,
              onOpen: widget.onOpenTab == null
                  ? null
                  : (target) => widget.onOpenTab!(attentionTabLabel(target)),
            ),
            StockCard(items: _restock, compact: compact),
            AnomalyCard(
              items: salesAnomalies(_rows, today: _today),
              compact: compact,
            ),
            PredictionCard(
              forecast: menuForecast(_forecast),
              reason: forecastEmptyReason(_forecast),
              compact: compact,
            ),
          ],
        _ => [
            RevenueChartCard(series: kpi.revenueSeries, compact: compact),
            HoursCard(
              totals: hourTotals(
                _hourly,
                day: _hourWindow == 1 ? _today : null,
              ),
              closedHours: _closedHours(),
              windowDays: _hourWindow,
              onChanged: (days) => setState(() => _hourWindow = days),
              compact: compact,
            ),
            WeekdayCard(
              bars: _weekdayBars,
              busiest: busiestWeekday(_weekdayBars),
              quietest: quietestWeekday(_weekdayBars),
              compact: compact,
            ),
          ],
      };
}

/// Dua kolom tetap: kiri 58%, kanan 42%, celah 12 px. Tiap kolom bertumpuk
/// dengan celah 12 px. Tinggi kartu mengikuti isinya, rata atas.
class _TwoColumns extends StatelessWidget {
  const _TwoColumns({required this.left, required this.right});

  final List<Widget> left;
  final List<Widget> right;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 58,
            child: Column(
              key: const ValueKey('dashboard-column-left'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _stacked(left),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 42,
            child: Column(
              key: const ValueKey('dashboard-column-right'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _stacked(right),
            ),
          ),
        ],
      );

  static List<Widget> _stacked(List<Widget> cards) => [
        for (var index = 0; index < cards.length; index++) ...[
          if (index > 0) const SizedBox(height: 12),
          cards[index],
        ],
      ];
}

/// Tiga tombol kecil. Bawaannya `Hari ini`.
class _RangePicker extends StatelessWidget {
  const _RangePicker({
    required this.selected,
    required this.compact,
    required this.onChanged,
  });

  final int selected;
  final bool compact;
  final ValueChanged<int> onChanged;

  static const _options = [
    (days: 1, label: 'Hari ini', key: 'range-today'),
    (days: 7, label: '7 hari', key: 'range-7'),
    (days: 30, label: '30 hari', key: 'range-30'),
  ];

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final option in _options)
            OutlinedButton(
              key: ValueKey(option.key),
              onPressed:
                  selected == option.days ? null : () => onChanged(option.days),
              style: OutlinedButton.styleFrom(
                minimumSize: Size(0, 36),
                padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 14),
                foregroundColor: selected == option.days
                    ? AppPalette.surface
                    : AppPalette.ink,
                backgroundColor: selected == option.days
                    ? AppPalette.roast
                    : AppPalette.surface,
                disabledForegroundColor: AppPalette.surface,
                disabledBackgroundColor: AppPalette.roast,
                side: BorderSide(
                    color: selected == option.days
                        ? AppPalette.roast
                        : AppPalette.line),
                shape: const RoundedRectangleBorder(),
                textStyle: TextStyle(
                    fontSize: compact ? 11 : 12, fontWeight: FontWeight.w700),
              ),
              child: Text(option.label),
            ),
        ],
      );
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('dashboard-error'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppPalette.dangerBg,
          border: Border.all(color: AppPalette.danger.withValues(alpha: .3)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Omzet tidak dapat dimuat.',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text('Periksa koneksi dan mode Owner, lalu coba lagi.',
              style: TextStyle(fontSize: 10, color: AppPalette.inkSoft)),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const ValueKey('dashboard-retry'),
            onPressed: onRetry,
            child: const Text('Coba lagi'),
          ),
        ]),
      );
}
