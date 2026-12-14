import 'package:flutter/material.dart';

import 'choice_segments.dart';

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
        AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, animation) =>
              FadeTransition(opacity: animation, child: child),
          child: KeyedSubtree(
            key: ValueKey('report-section-$selected'),
            child: widget.sections[selected].child,
          ),
        ),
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
  Widget build(BuildContext context) => ChoiceSegments(
        labels: labels,
        keys: [for (var index = 0; index < labels.length; index++) 'section-chip-$index'],
        selected: selected,
        onSelected: onSelected,
      );
}
