import 'package:flutter/material.dart';

import '../../shared/app_theme.dart';

/// Satu bagian laporan: label pendek untuk chip dan isinya.
class ReportSection {
  const ReportSection({required this.label, required this.child});

  final String label;
  final Widget child;
}

/// Di layar ponsel hanya satu bagian tampil, dipilih lewat chip, sehingga
/// laporan tidak perlu digulir sampai bawah. Di layar lebar semua bagian
/// tampil bertumpuk seperti sebelumnya.
class ReportSections extends StatefulWidget {
  const ReportSections({super.key, required this.sections, this.gap = 12});

  final List<ReportSection> sections;
  final double gap;

  @override
  State<ReportSections> createState() => _ReportSectionsState();
}

class _ReportSectionsState extends State<ReportSections> {
  int _selected = 0;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 700;
    if (!narrow || widget.sections.length < 2) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var index = 0; index < widget.sections.length; index++) ...[
            if (index > 0) SizedBox(height: widget.gap),
            widget.sections[index].child,
          ],
        ],
      );
    }
    final selected =
        _selected < widget.sections.length ? _selected : 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReportSectionChips(
          labels: [for (final section in widget.sections) section.label],
          selected: selected,
          onSelected: (index) => setState(() => _selected = index),
        ),
        SizedBox(height: widget.gap),
        widget.sections[selected].child,
      ],
    );
  }
}

/// Baris chip kategori yang dapat digeser mendatar.
class ReportSectionChips extends StatelessWidget {
  const ReportSectionChips({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var index = 0; index < labels.length; index++) ...[
              if (index > 0) const SizedBox(width: 8),
              Semantics(
                button: true,
                selected: index == selected,
                child: OutlinedButton(
                  key: ValueKey('section-chip-$index'),
                  onPressed: index == selected ? null : () => onSelected(index),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    foregroundColor: index == selected
                        ? AppPalette.surface
                        : AppPalette.ink,
                    backgroundColor: index == selected
                        ? AppPalette.roast
                        : AppPalette.surface,
                    disabledForegroundColor: AppPalette.surface,
                    disabledBackgroundColor: AppPalette.roast,
                    side: BorderSide(
                        color: index == selected
                            ? AppPalette.roast
                            : AppPalette.line),
                    shape: const RoundedRectangleBorder(),
                    textStyle: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                  child: Text(labels[index]),
                ),
              ),
            ],
          ],
        ),
      );
}
