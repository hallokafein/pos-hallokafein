import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Blok abu-abu pengganti konten yang belum selesai dimuat.
///
/// Blok berdenyut pelan supaya pengguna tahu aplikasi masih bekerja, bukan
/// membeku. Saat pengguna meminta animasi dikurangi, blok tampil statis.
class SkeletonBlock extends StatefulWidget {
  const SkeletonBlock({
    super.key,
    required this.width,
    required this.height,
    this.borderRadius = BorderRadius.zero,
  });

  final double width;
  final double height;
  final BorderRadius borderRadius;

  @override
  State<SkeletonBlock> createState() => _SkeletonBlockState();
}

class _SkeletonBlockState extends State<SkeletonBlock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  bool _animating = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      if (_animating) {
        _controller.stop();
        _controller.value = 0;
        _animating = false;
      }
    } else if (!_animating) {
      // Denyut dibatasi beberapa siklus lalu berhenti. Skeleton normalnya hanya
      // tampil sebentar, dan animasi yang berhenti sendiri tidak menahan
      // pumpAndSettle di widget test.
      _controller.repeat(reverse: true, count: 4);
      _animating = true;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final pulse = Curves.easeInOut.transform(_controller.value);
            return Container(
              width: widget.width,
              height: widget.height,
              decoration: BoxDecoration(
                color: Color.lerp(
                  AppPalette.surfaceSoft,
                  AppPalette.line,
                  .55 * pulse,
                ),
                borderRadius: widget.borderRadius,
              ),
            );
          },
        ),
      );
}

/// Deretan kartu placeholder untuk daftar yang masih memuat data pertama kali.
class SkeletonList extends StatelessWidget {
  const SkeletonList({
    super.key,
    this.rows = 4,
    this.rowHeight = 72,
    this.label = 'Memuat data',
    this.padding = const EdgeInsets.fromLTRB(20, 16, 20, 20),
  });

  final int rows;
  final double rowHeight;
  final String label;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Semantics(
        label: label,
        liveRegion: true,
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SkeletonBlock(width: 150, height: 16),
              const SizedBox(height: 8),
              const SkeletonBlock(width: 220, height: 10),
              const SizedBox(height: 16),
              for (var index = 0; index < rows; index++) ...[
                SkeletonBlock(width: double.infinity, height: rowHeight),
                const SizedBox(height: 10),
              ],
            ],
          ),
        ),
      );
}
