import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../shared/app_theme.dart';

/// Gaya bersama grafik laporan. Semua grafik laporan memakai `fl_chart`, jadi
/// warna, grid, dan label sumbu cukup ditulis sekali di sini.
abstract final class ReportChart {
  static const primary = AppPalette.roast;
  static const accent = AppPalette.warning;

  /// Lebar sumbu rupiah bawaan. Dipakai juga untuk memetakan ketukan ke titik
  /// pada grafik batang, supaya sentuhan dan plot memakai acuan yang sama.
  static const moneyAxisWidth = 56.0;

  /// Nama lama untuk lebar sumbu grafik batang.
  static const barAxisWidth = moneyAxisWidth;

  /// Label sumbu 11 px: terkecil yang masih terbaca di ponsel di bawah cahaya
  /// terang.
  static const axisTextStyleSmall = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 11,
    color: AppPalette.inkFaint,
  );

  static const _averageLabelStyle = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 11,
    color: AppPalette.inkFaint,
  );

  static final border = FlBorderData(show: false);
  static const clip = FlClipData.all();
  static const lineTouchOff = LineTouchData(enabled: false);
  static const barTouchOff = BarTouchData(enabled: false);

  /// Grid mendatar putus-putus, tanpa garis tepi kotak.
  static FlGridData grid({double? interval}) => FlGridData(
        show: true,
        horizontalInterval: interval,
        getDrawingHorizontalLine: (_) => FlLine(
          color: AppPalette.line,
          strokeWidth: 1,
          dashArray: const [4, 4],
        ),
      );

  static HorizontalLine averageHorizontal(double value) => HorizontalLine(
        y: value,
        color: AppPalette.roast.withValues(alpha: .5),
        strokeWidth: 1.2,
        dashArray: const [5, 4],
        label: HorizontalLineLabel(
          show: true,
          alignment: Alignment.topRight,
          style: _averageLabelStyle,
          labelResolver: (_) => 'rata-rata',
        ),
      );

  /// Label sumbu nilai rupiah ringkas, misalnya "Rp310 rb".
  ///
  /// Label nol dan label di ruang kosong atas dilewati supaya tidak
  /// bertabrakan dengan sumbu bawah.
  static SideTitles moneyTitles({
    required double maximum,
    double reservedSize = moneyAxisWidth,
  }) =>
      SideTitles(
        showTitles: true,
        reservedSize: reservedSize,
        interval: maximum <= 0 ? 1 : maximum / 2,
        getTitlesWidget: (value, meta) {
          if (value <= 0 || value > maximum + 0.0001) {
            return const SizedBox.shrink();
          }
          return SideTitleWidget(
            meta: meta,
            space: 4,
            child: Text('Rp${_compactMoney(value)}', style: axisTextStyleSmall),
          );
        },
      );

  /// Label sumbu nilai angka biasa, dipakai satuan bahan atau unit menu.
  static SideTitles numberTitles({
    required double maximum,
    int ticks = 2,
    double reservedSize = 32,
  }) =>
      SideTitles(
        showTitles: true,
        reservedSize: reservedSize,
        interval: maximum <= 0 ? 1 : maximum / (ticks - 1),
        getTitlesWidget: (value, meta) {
          if (value > maximum + 0.0001) return const SizedBox.shrink();
          return SideTitleWidget(
            meta: meta,
            space: 4,
            child: Text(_number(value), style: axisTextStyleSmall),
          );
        },
      );

  /// Label sumbu bawah dari daftar teks; teks kosong tidak digambar.
  static SideTitles textTitles(List<String> labels) => SideTitles(
        showTitles: true,
        reservedSize: 24,
        interval: 1,
        getTitlesWidget: (value, meta) {
          final index = value.round();
          if (index < 0 || index >= labels.length || labels[index].isEmpty) {
            return const SizedBox.shrink();
          }
          return SideTitleWidget(
            meta: meta,
            space: 4,
            // Label di titik terakhir/pertama duduk tepat di ujung plot, jadi
            // separuh lebarnya keluar dari kotak grafik dan terpotong di layar
            // sempit. fitInside menggesernya ke dalam sumbu.
            fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
            child: Text(labels[index],
                maxLines: 1, style: axisTextStyleSmall),
          );
        },
      );

  /// Sumbu atas dan kanan selalu kosong.
  static FlTitlesData titles({SideTitles? left, SideTitles? bottom}) =>
      FlTitlesData(
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles:
            const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        leftTitles: AxisTitles(
          sideTitles:
              left ?? const SideTitles(showTitles: false, reservedSize: 0),
        ),
        bottomTitles: AxisTitles(
          sideTitles:
              bottom ?? const SideTitles(showTitles: false, reservedSize: 0),
        ),
      );

  /// Label sumbu bawah yang hanya menampilkan tiga tanggal penting.
  static List<String> sparseLabels(List<String> labels) {
    if (labels.length <= 2) return labels;
    return [
      for (var index = 0; index < labels.length; index++)
        index == 0 || index == labels.length - 1 || index == labels.length ~/ 2
            ? labels[index]
            : '',
    ];
  }

  /// Garis utama laporan: hijau, tebal 2,4, dengan isian lembut di bawahnya.
  static LineChartBarData primaryLine(
    List<FlSpot> spots, {
    bool curved = true,
    FlDotData? dotData,
  }) =>
      LineChartBarData(
        spots: spots,
        isCurved: curved,
        curveSmoothness: .2,
        color: primary,
        barWidth: 2.4,
        isStrokeCapRound: true,
        dotData: dotData ?? const FlDotData(show: false),
        belowBarData: areaGradient(primary),
      );

  /// Isian lembut di bawah garis grafik.
  static BarAreaData areaGradient(Color color) => BarAreaData(
        show: true,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: .24), color.withValues(alpha: .01)],
        ),
      );

  static String _number(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(1).replaceAll('.', ',');
}

/// Angka rupiah ringkas untuk label sumbu nilai grafik.
String _compactMoney(num value) {
  final absolute = value.abs();
  if (absolute >= 1000000000) return '${_short(value, 1000000000)} M';
  if (absolute >= 1000000) return '${_short(value, 1000000)} jt';
  if (absolute >= 1000) return '${_short(value, 1000)} rb';
  return absolute.round().toString();
}

String _short(num value, double divisor) {
  final result = value / divisor;
  return result == result.roundToDouble()
      ? result.toStringAsFixed(0)
      : result.toStringAsFixed(1).replaceAll('.', ',');
}

/// Area sentuh grafik yang hanya bereaksi pada ketukan atau geseran mendatar.
///
/// Gerakan tegak dibiarkan untuk menggulir laporan, jadi pilihan titik tidak
/// berubah saat pengguna menggulir di atas grafik.
class ChartTouchArea extends StatefulWidget {
  const ChartTouchArea({
    super.key,
    required this.onSelectAt,
    required this.child,
  });

  /// Menerima posisi mendatar sentuhan di dalam area grafik.
  final ValueChanged<double> onSelectAt;
  final Widget child;

  @override
  State<ChartTouchArea> createState() => _ChartTouchAreaState();
}

class _ChartTouchAreaState extends State<ChartTouchArea> {
  static const _verticalSlop = 12.0;
  static const _horizontalSlop = 12.0;
  static const _tapSlop = 18.0;

  Offset? _origin;
  bool _horizontal = false;
  bool _moved = false;

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (event) {
          _origin = event.localPosition;
          _horizontal = false;
          _moved = false;
        },
        onPointerMove: (event) {
          final origin = _origin;
          if (origin == null) return;
          final delta = event.localPosition - origin;
          if (delta.distance > _tapSlop) _moved = true;
          if (!_horizontal) {
            // Geseran tegak berarti pengguna menggulir, bukan memilih titik.
            if (delta.dy.abs() > _verticalSlop &&
                delta.dy.abs() >= delta.dx.abs()) {
              _origin = null;
              return;
            }
            if (delta.dx.abs() > _horizontalSlop &&
                delta.dx.abs() > delta.dy.abs() * 1.4) {
              _horizontal = true;
            }
          }
          if (_horizontal) widget.onSelectAt(event.localPosition.dx);
        },
        onPointerUp: (event) {
          final origin = _origin;
          _origin = null;
          if (origin == null || _horizontal || _moved) return;
          widget.onSelectAt(event.localPosition.dx);
        },
        onPointerCancel: (_) => _origin = null,
        child: widget.child,
      );
}
