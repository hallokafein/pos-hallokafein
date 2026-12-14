import 'package:flutter/material.dart';

import '../../shared/app_theme.dart';
import '../../shared/app_type.dart';

/// Kelompok pilihan tunggal bergaya segmented.
///
/// Semua segmen tetap bisa ditekan. Segmen terpilih hanya ditandai, bukan
/// dinonaktifkan: pembaca layar menyebut "terpilih", dan ketukan pada segmen
/// terpilih tidak mengubah apa pun. Warna berubah saat jari menyentuh, bukan
/// saat jari dilepas.
class ChoiceSegments extends StatelessWidget {
  const ChoiceSegments({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.keys,
    this.dense = false,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  /// Kunci tiap segmen untuk uji ketuk, urut sama dengan [labels].
  final List<String>? keys;

  /// Tinggi 34 px untuk kelompok yang menempel pada grafik.
  final bool dense;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var index = 0; index < labels.length; index++)
            _Segment(
              segmentKey: keys != null && index < keys!.length
                  ? keys![index]
                  : 'segment-$index',
              label: labels[index],
              selected: index == selected,
              dense: dense,
              onTap: () => onSelected(index),
            ),
        ],
      );
}

class _Segment extends StatefulWidget {
  const _Segment({
    required this.segmentKey,
    required this.label,
    required this.selected,
    required this.dense,
    required this.onTap,
  });

  final String segmentKey;
  final String label;
  final bool selected;
  final bool dense;
  final VoidCallback onTap;

  @override
  State<_Segment> createState() => _SegmentState();
}

class _SegmentState extends State<_Segment> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final selected = widget.selected;
    final fill = selected
        ? ( _pressed ? AppPalette.roastDeep : AppPalette.roast)
        : (_pressed ? AppPalette.crema : AppPalette.surface);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        onTap: widget.onTap,
        child: AnimatedContainer(
          key: ValueKey(widget.segmentKey),
          duration:
              reduceMotion ? Duration.zero : const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          // Tanpa `alignment`, lebar segmen mengikuti teksnya. `alignment`
          // membuat segmen melebar penuh di dalam Wrap.
          padding: EdgeInsets.symmetric(
            horizontal: widget.dense ? 10 : 14,
            vertical: widget.dense ? 9 : 12,
          ),
          decoration: BoxDecoration(
            color: fill,
            border: Border.all(
              color: selected ? AppPalette.roast : AppPalette.line,
            ),
          ),
          child: Text(
            widget.label,
            maxLines: 1,
            style: AppType.body.copyWith(
              fontWeight: FontWeight.w700,
              color: selected ? AppPalette.surface : AppPalette.ink,
            ),
          ),
        ),
      ),
    );
  }
}
