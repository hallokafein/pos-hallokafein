import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Blok abu-abu pengganti konten yang belum selesai dimuat.
class SkeletonBlock extends StatelessWidget {
  const SkeletonBlock({super.key, required this.width, required this.height});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: width,
          height: height,
          decoration: const BoxDecoration(color: AppPalette.surfaceSoft),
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
