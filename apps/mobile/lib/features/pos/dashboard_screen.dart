import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/app_theme.dart';
import '../../shared/app_type.dart';
import 'choice_segments.dart';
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
  static const _rangeDays = [1, 7, 30];

  bool _loading = true;
  bool _failed = false;
  // Satu bagian selain omzet gagal dimuat. Bagian lain tetap tampil, dan
  // pengguna diberi tahu supaya tidak menyangka datanya memang kosong.
  bool _partialFailure = false;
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
        _partialFailure = false;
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

  /// Prediksi dan umur data menjelaskan keadaannya sendiri di kartu, jadi
  /// kegagalannya tidak ikut ditandai "sebagian data gagal dimuat".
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
      _partialFailure = true;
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
      _partialFailure = true;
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
      _partialFailure = true;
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
      _partialFailure = true;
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
      _partialFailure = true;
      return const [];
    }
  }

  /// Indeks rentang terpilih pada [ChoiceSegments].
  int get _rangeIndex {
    final index = _rangeDays.indexOf(_windowDays);
    return index < 0 ? 0 : index;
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
    final kpi = DashboardKpi.fromRows(
      _rows,
      today: _today,
      windowDays: _windowDays,
      comparison: _comparison,
    );
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(builder: (context, constraints) {
      // Lebar halaman dipakai untuk susunan besar. Tiap kartu tetap mengukur
      // ruangnya sendiri, jadi kolom sempit tidak memakai ukuran layar lebar.
      final width = constraints.maxWidth;
      final wide = width >= 1000;
      final compact = width < 1000;
      final chips = width < 700;
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('RINGKASAN · ${_periodLabel.toUpperCase()}',
              style: AppType.sectionLabel),
          const SizedBox(height: 7),
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            const Expanded(
              child: Text('Ringkasan outlet', style: AppType.screenTitle),
            ),
            if (_freshness != null)
              FreshnessBadge(freshness: _freshness!, onRefresh: _load),
          ]),
          const SizedBox(height: 12),
          ChoiceSegments(
            labels: const ['Hari ini', '7 hari', '30 hari'],
            keys: const ['range-today', 'range-7', 'range-30'],
            selected: _rangeIndex,
            onSelected: (index) =>
                setState(() => _windowDays = _rangeDays[index]),
          ),
          const SizedBox(height: 12),
          if (_loading)
            const _DashboardSkeleton()
          else if (_failed)
            _ErrorPanel(onRetry: _load)
          else ...[
            if (_partialFailure) ...[
              _PartialNotice(onRetry: _load),
              const SizedBox(height: 12),
            ],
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
                  (compact) => RevenueChartCard(
                      series: kpi.revenueSeries, compact: compact),
                  (compact) => HoursCard(
                        totals: hourTotals(
                          _hourly,
                          day: _hourWindow == 1 ? _today : null,
                        ),
                        closedHours: _closedHours(),
                        windowDays: _hourWindow,
                        onChanged: (days) =>
                            setState(() => _hourWindow = days),
                        compact: compact,
                      ),
                  (compact) => WeekdayCard(
                        bars: _weekdayBars,
                        busiest: busiestWeekday(_weekdayBars),
                        quietest: quietestWeekday(_weekdayBars),
                        compact: compact,
                      ),
                  (compact) =>
                      MenuCard(menus: topMenus(_menus), compact: compact),
                  (compact) =>
                      PaymentCard(shares: _paymentShares, compact: compact),
                ],
                right: [
                  (compact) => AttentionCard(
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
                  (compact) =>
                      StockCard(items: _restock, compact: compact),
                  (compact) => PredictionCard(
                        forecast: menuForecast(_forecast),
                        reason: forecastEmptyReason(_forecast),
                        compact: compact,
                      ),
                  (compact) => AnomalyCard(
                        items: salesAnomalies(_rows, today: _today),
                        compact: compact,
                      ),
                ],
              )
            else ...[
              if (chips) ...[
                ReportSectionChips(
                  labels: const ['Penjualan', 'Menu', 'Operasional'],
                  selected: _section,
                  onSelected: (index) => setState(() => _section = index),
                ),
                const SizedBox(height: 12),
                AnimatedSwitcher(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: (child, animation) =>
                      FadeTransition(opacity: animation, child: child),
                  child: _CardStack(
                    key: ValueKey('dashboard-section-$_section'),
                    builders: _cardsFor(_section, kpi),
                    compact: compact,
                  ),
                ),
              ] else
                _CardStack(
                  builders: [
                    for (var section = 0; section < 3; section++)
                      ..._cardsFor(section, kpi),
                  ],
                  compact: compact,
                ),
            ],
          ],
        ]),
      );
    });
  }

  /// Kartu untuk satu kategori. Layar ponsel menampilkan satu kategori,
  /// layar lebar menampilkannya semua.
  List<_CardBuilder> _cardsFor(int section, DashboardKpi kpi) =>
      switch (section) {
        1 => [
            (compact) =>
                MenuCard(menus: topMenus(_menus), compact: compact),
            (compact) =>
                PaymentCard(shares: _paymentShares, compact: compact),
          ],
        2 => [
            (compact) => AttentionCard(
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
            (compact) => StockCard(items: _restock, compact: compact),
            (compact) => AnomalyCard(
                  items: salesAnomalies(_rows, today: _today),
                  compact: compact,
                ),
            (compact) => PredictionCard(
                  forecast: menuForecast(_forecast),
                  reason: forecastEmptyReason(_forecast),
                  compact: compact,
                ),
          ],
        _ => [
            (compact) => RevenueChartCard(
                series: kpi.revenueSeries, compact: compact),
            (compact) => HoursCard(
                  totals: hourTotals(
                    _hourly,
                    day: _hourWindow == 1 ? _today : null,
                  ),
                  closedHours: _closedHours(),
                  windowDays: _hourWindow,
                  onChanged: (days) => setState(() => _hourWindow = days),
                  compact: compact,
                ),
            (compact) => WeekdayCard(
                  bars: _weekdayBars,
                  busiest: busiestWeekday(_weekdayBars),
                  quietest: quietestWeekday(_weekdayBars),
                  compact: compact,
                ),
          ],
      };
}

/// Satu kartu; `compact` mengikuti lebar ruang yang dipakai kartu itu.
typedef _CardBuilder = Widget Function(bool compact);

/// Tumpukan kartu dengan celah 12 px.
class _CardStack extends StatelessWidget {
  const _CardStack({super.key, required this.builders, required this.compact});

  final List<_CardBuilder> builders;
  final bool compact;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var index = 0; index < builders.length; index++) ...[
            if (index > 0) const SizedBox(height: 12),
            builders[index](compact),
          ],
        ],
      );
}

/// Dua kolom tetap: kiri 58%, kanan 42%, celah 12 px. Tiap kolom mengukur
/// lebarnya sendiri sebelum memilih ukuran kartu.
class _TwoColumns extends StatelessWidget {
  const _TwoColumns({required this.left, required this.right});

  final List<_CardBuilder> left;
  final List<_CardBuilder> right;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 58,
            child: _Column(columnKey: 'dashboard-column-left', cards: left),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 42,
            child: _Column(columnKey: 'dashboard-column-right', cards: right),
          ),
        ],
      );
}

class _Column extends StatelessWidget {
  const _Column({required this.columnKey, required this.cards});

  final String columnKey;
  final List<_CardBuilder> cards;

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) {
        final compact = constraints.maxWidth < 520;
        return Column(
          key: ValueKey(columnKey),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var index = 0; index < cards.length; index++) ...[
              if (index > 0) const SizedBox(height: 12),
              cards[index](compact),
            ],
          ],
        );
      });
}

/// Kerangka kartu saat memuat: bentuk yang sama dengan isi aslinya, supaya
/// halaman tidak melompat saat data datang. Tanpa animasi berulang.
class _DashboardSkeleton extends StatelessWidget {
  const _DashboardSkeleton();

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) {
        final fourUp = constraints.maxWidth >= 620;
        Widget row(List<Widget> blocks) => Row(
              children: [
                for (var index = 0; index < blocks.length; index++) ...[
                  if (index > 0) const SizedBox(width: 12),
                  Expanded(child: blocks[index]),
                ],
              ],
            );
        return Column(
          key: const ValueKey('dashboard-skeleton'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (fourUp)
              row([
                for (var index = 0; index < 4; index++)
                  const SizedBox(height: 104, child: _SkeletonCard()),
              ])
            else ...[
              row([
                for (var index = 0; index < 2; index++)
                  const SizedBox(height: 92, child: _SkeletonCard()),
              ]),
              const SizedBox(height: 12),
              row([
                for (var index = 0; index < 2; index++)
                  const SizedBox(height: 92, child: _SkeletonCard()),
              ]),
            ],
            const SizedBox(height: 12),
            const SizedBox(height: 240, child: _SkeletonCard(lines: 4)),
          ],
        );
      });
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard({this.lines = 2});

  final int lines;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppPalette.surface,
          border: Border.all(color: AppPalette.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SkeletonBar(width: 72, height: 10),
            const SizedBox(height: 10),
            const _SkeletonBar(width: 104, height: 22),
            for (var line = 2; line < lines; line++) ...[
              const SizedBox(height: 10),
              const _SkeletonBar(width: double.infinity, height: 10),
            ],
          ],
        ),
      );
}

class _SkeletonBar extends StatelessWidget {
  const _SkeletonBar({required this.width, required this.height});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        color: AppPalette.cremaDark,
      );
}

/// Satu bagian gagal dimuat, bagian lain tetap tampil.
class _PartialNotice extends StatelessWidget {
  const _PartialNotice({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('dashboard-partial-error'),
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        decoration: BoxDecoration(
          color: AppPalette.warningBg,
          border: Border.all(color: AppPalette.warning.withValues(alpha: .35)),
        ),
        child: Row(children: [
          const Icon(Icons.error_outline, size: 16, color: AppPalette.warning),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Sebagian data gagal dimuat. Angka lain tetap tampil.',
              style: AppType.body,
            ),
          ),
          TextButton(
            key: const ValueKey('dashboard-partial-retry'),
            onPressed: onRetry,
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              textStyle: const TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w700),
            ),
            child: const Text('Muat ulang'),
          ),
        ]),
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
          const Text(
            'Omzet tidak dapat dimuat.',
            style: TextStyle(
                fontSize: 12,
                height: 1.3,
                fontWeight: FontWeight.w800,
                color: AppPalette.ink),
          ),
          const SizedBox(height: 4),
          const Text(
            'Periksa koneksi dan mode Owner, lalu coba lagi.',
            style: AppType.meta,
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const ValueKey('dashboard-retry'),
            onPressed: onRetry,
            child: const Text('Coba lagi'),
          ),
        ]),
      );
}
