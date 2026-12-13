import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/app_theme.dart';
import 'inventory_format.dart';
import 'pos_api_client.dart';
import 'pos_controller.dart';
import 'pos_models.dart';

/// Mode RnD: susun menu baru, uji, lalu setujui menjadi menu + resep.
///
/// Layar ini hanya bisa dibuka setelah mode Owner dibuka dengan PIN.
class RndScreen extends ConsumerStatefulWidget {
  const RndScreen({super.key});

  @override
  ConsumerState<RndScreen> createState() => _RndScreenState();
}

class _RndScreenState extends ConsumerState<RndScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _drafts = const [];
  List<Map<String, dynamic>> _ingredients = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool showSpinner = true}) async {
    setState(() {
      _loading = showSpinner;
      _error = null;
    });
    try {
      final api = ref.read(posApiClientProvider);
      final results = await Future.wait([
        api.fetchMenuDevelopments(),
        api.fetchInventoryItems(),
      ]);
      if (!mounted) return;
      final items = results[1];
      setState(() {
        _drafts = results[0];
        _ingredients = items
            .where((item) => item['isActive'] == true)
            .toList(growable: false);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _messageOf(error);
      });
    }
  }

  String _messageOf(Object error) {
    final text = error.toString();
    return text.replaceFirst('Exception: ', '');
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _addDraft() async {
    if (_ingredients.isEmpty) {
      _notify('Tambahkan bahan aktif sebelum membuat draf menu.');
      return;
    }
    final input = await showDialog<_DraftInput>(
      context: context,
      builder: (_) => _DevelopmentDialog(ingredients: _ingredients),
    );
    if (input == null || !mounted) return;
    await _run(() async {
      await ref.read(posApiClientProvider).createMenuDevelopment(
            name: input.name,
            category: input.category,
            description: input.description,
            targetMarginPercent: input.targetMarginPercent,
            notes: input.notes,
            lines: input.lines,
          );
      _notify('Draf menu tersimpan.');
    });
  }

  Future<void> _editDraft(Map<String, dynamic> draft) async {
    final input = await showDialog<_DraftInput>(
      context: context,
      builder: (_) => _DevelopmentDialog(
        ingredients: _ingredients,
        draft: draft,
      ),
    );
    if (input == null || !mounted) return;
    await _run(() async {
      await ref.read(posApiClientProvider).updateMenuDevelopment(
            draft['id'] as String,
            name: input.name,
            category: input.category,
            description: input.description,
            targetMarginPercent: input.targetMarginPercent,
            notes: input.notes,
            lines: input.lines,
          );
      _notify('Draf menu diperbarui.');
    });
  }

  Future<void> _recordTrial(Map<String, dynamic> draft) async {
    final input = await showDialog<_TrialInput>(
      context: context,
      builder: (_) => const _TrialDialog(),
    );
    if (input == null || !mounted) return;
    await _run(() async {
      await ref.read(posApiClientProvider).addMenuDevelopmentTrial(
            draft['id'] as String,
            doseGram: input.doseGram,
            waterMl: input.waterMl,
            brewTempC: input.brewTempC,
            brewSeconds: input.brewSeconds,
            grindSetting: input.grindSetting,
            servingMl: input.servingMl,
            score: input.score,
            notes: input.notes,
          );
      _notify('Uji coba tersimpan.');
    });
  }

  Future<void> _submit(Map<String, dynamic> draft) => _run(() async {
        await ref
            .read(posApiClientProvider)
            .submitMenuDevelopment(draft['id'] as String);
        _notify('Draf diajukan untuk diuji.');
      });

  Future<void> _approve(Map<String, dynamic> draft) async {
    final name = draft['name']?.toString() ?? 'Draf ini';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Setujui jadi menu?'),
        content: Text(
          '$name akan masuk katalog sebagai menu aktif. Resep, harga jual, '
          'dan riwayat harga dibuat dari bahan draf ini.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const ValueKey('rnd-approve-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Setujui'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await _run(() async {
      final created = await ref
          .read(posApiClientProvider)
          .approveMenuDevelopment(draft['id'] as String);
      if (ref.exists(posControllerProvider)) {
        await ref.read(posControllerProvider.notifier).refreshMenu();
      }
      final price = created['menuPrice'];
      _notify(
        price == null
            ? 'Menu baru tersimpan.'
            : 'Menu tersimpan dengan harga ${formatRupiah((price as num).toInt())}.',
      );
    });
  }

  Future<void> _reject(Map<String, dynamic> draft) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _ReasonDialog(),
    );
    if (reason == null || reason.trim().isEmpty || !mounted) return;
    await _run(() async {
      await ref
          .read(posApiClientProvider)
          .rejectMenuDevelopment(draft['id'] as String, reason: reason);
      _notify('Draf ditolak.');
    });
  }

  Future<void> _delete(Map<String, dynamic> draft) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus draf?'),
        content: Text('${draft['name']} akan dihapus permanen.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const ValueKey('rnd-delete-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(() async {
      await ref
          .read(posApiClientProvider)
          .deleteMenuDevelopment(draft['id'] as String);
      _notify('Draf dihapus.');
    });
  }

  Future<void> _run(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await operation();
      await _load(showSpinner: false);
    } catch (error) {
      _notify(_messageOf(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppPalette.canvas,
      appBar: AppBar(
        backgroundColor: AppPalette.canvas,
        foregroundColor: AppPalette.ink,
        title: const Text('Mode RnD'),
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('rnd-add-draft'),
        onPressed: _busy ? null : _addDraft,
        backgroundColor: AppPalette.roast,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Draf menu'),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              const _Intro(),
              const SizedBox(height: 16),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                _ErrorCard(message: _error!, onRetry: _load)
              else if (_drafts.isEmpty)
                const _EmptyCard()
              else
                for (final draft in _drafts) ...[
                  _DraftCard(
                    draft: draft,
                    busy: _busy,
                    onEdit: () => _editDraft(draft),
                    onRecordTrial: () => _recordTrial(draft),
                    onSubmit: () => _submit(draft),
                    onApprove: () => _approve(draft),
                    onReject: () => _reject(draft),
                    onDelete: () => _delete(draft),
                  ),
                  const SizedBox(height: 12),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppPalette.line),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Riset menu baru',
            style: TextStyle(
              color: AppPalette.ink,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Susun bahan dan takaran, ajukan untuk diuji, lalu setujui. '
            'Menu baru masuk katalog beserta resepnya hanya setelah disetujui.',
            style: TextStyle(
              color: AppPalette.inkSoft,
              fontSize: 12,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _DraftCard extends StatelessWidget {
  const _DraftCard({
    required this.draft,
    required this.busy,
    required this.onEdit,
    required this.onRecordTrial,
    required this.onSubmit,
    required this.onApprove,
    required this.onReject,
    required this.onDelete,
  });

  final Map<String, dynamic> draft;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onRecordTrial;
  final VoidCallback onSubmit;
  final VoidCallback onApprove;
  final VoidCallback onReject;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final status = draft['status']?.toString() ?? 'DRAFT';
    final id = draft['id']?.toString() ?? '';
    final lines = (draft['lines'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .toList(growable: false);
    final notes = draft['notes']?.toString() ?? '';
    final decisionNote = draft['decisionNote']?.toString() ?? '';
    final hpp = draft['hpp'] as num? ?? 0;
    final price = draft['suggestedPrice'] as num? ?? 0;
    final margin = draft['targetMarginPercent'] as num? ?? 60;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppPalette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      draft['name']?.toString() ?? '',
                      style: const TextStyle(
                        color: AppPalette.ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      draft['category']?.toString() ?? 'Menu',
                      style: const TextStyle(
                        color: AppPalette.inkFaint,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              _StatusChip(status: status),
            ],
          ),
          const SizedBox(height: 12),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      line['ingredientName']?.toString() ?? '',
                      style: const TextStyle(
                        color: AppPalette.inkSoft,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  Text(
                    '${inventoryQuantity(line['quantity'])} '
                    '${inventoryUnitLabel(line['baseUnit'])}',
                    style: const TextStyle(
                      color: AppPalette.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              _Fact(label: 'HPP', value: formatRupiah(hpp.toInt())),
              const SizedBox(width: 18),
              _Fact(
                label: 'Harga saran ($margin%)',
                value: price > 0 ? formatRupiah(price.toInt()) : '—',
              ),
            ],
          ),
          const SizedBox(height: 10),
          _TrialSummary(draft: draft),
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              notes,
              style: const TextStyle(
                color: AppPalette.inkSoft,
                fontSize: 12,
                height: 1.5,
              ),
            ),
          ],
          if (status == 'APPROVED') ...[
            const SizedBox(height: 10),
            Text(
              'Menu: ${draft['menuName'] ?? '-'} · '
              '${formatRupiah((draft['menuPrice'] as num? ?? 0).toInt())}',
              style: const TextStyle(
                color: AppPalette.success,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (status == 'REJECTED' && decisionNote.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Alasan: $decisionNote',
              style: const TextStyle(
                color: AppPalette.danger,
                fontSize: 12,
                height: 1.5,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (status == 'DRAFT' || status == 'TESTING')
                OutlinedButton(
                  key: ValueKey('rnd-edit-$id'),
                  onPressed: busy ? null : onEdit,
                  child: const Text('Ubah'),
                ),
              if (status == 'DRAFT' || status == 'TESTING')
                OutlinedButton.icon(
                  key: ValueKey('rnd-trial-$id'),
                  onPressed: busy ? null : onRecordTrial,
                  icon: const Icon(Icons.science_outlined, size: 18),
                  label: const Text('Catat uji'),
                ),
              if (status == 'DRAFT')
                FilledButton.tonal(
                  key: ValueKey('rnd-submit-$id'),
                  onPressed: busy ? null : onSubmit,
                  child: const Text('Ajukan uji'),
                ),
              if (status == 'TESTING' || status == 'DRAFT')
                FilledButton(
                  key: ValueKey('rnd-approve-$id'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppPalette.roast,
                  ),
                  onPressed: busy ? null : onApprove,
                  child: const Text('Setujui jadi menu'),
                ),
              if (status == 'DRAFT' || status == 'TESTING')
                TextButton(
                  key: ValueKey('rnd-reject-$id'),
                  onPressed: busy ? null : onReject,
                  style: TextButton.styleFrom(
                    foregroundColor: AppPalette.danger,
                  ),
                  child: const Text('Tolak'),
                ),
              if (status == 'DRAFT' || status == 'REJECTED')
                TextButton.icon(
                  key: ValueKey('rnd-delete-$id'),
                  onPressed: busy ? null : onDelete,
                  style: TextButton.styleFrom(
                    foregroundColor: AppPalette.inkFaint,
                  ),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('Hapus'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, foreground, background) = switch (status) {
      'TESTING' => ('Uji', AppPalette.blue, AppPalette.blueBg),
      'APPROVED' => ('Disetujui', AppPalette.success, AppPalette.successBg),
      'REJECTED' => ('Ditolak', AppPalette.danger, AppPalette.dangerBg),
      _ => ('Draf', AppPalette.warning, AppPalette.warningBg),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: .2,
        ),
      ),
    );
  }
}

class _TrialSummary extends StatelessWidget {
  const _TrialSummary({required this.draft});

  final Map<String, dynamic> draft;

  @override
  Widget build(BuildContext context) {
    final count = (draft['trialCount'] as num? ?? 0).toInt();
    if (count == 0) {
      return const Text(
        'Belum ada uji coba. Catat minimal satu uji sebelum menyetujui.',
        style: TextStyle(color: AppPalette.inkFaint, fontSize: 11),
      );
    }
    final average = draft['averageScore'] as num?;
    final latest = draft['latestTrial'] as Map? ?? const {};
    final parts = <String>[
      if (latest['doseGram'] != null)
        '${inventoryQuantity(latest['doseGram'])} g',
      if (latest['waterMl'] != null)
        '${inventoryQuantity(latest['waterMl'])} ml',
      if (latest['ratio'] != null)
        '1:${inventoryQuantity(latest['ratio'])}',
      if (latest['brewTempC'] != null)
        '${inventoryQuantity(latest['brewTempC'])} °C',
      if (latest['brewSeconds'] != null) '${latest['brewSeconds']} dtk',
    ];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.science_outlined, size: 15, color: AppPalette.roast),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                average == null
                    ? '$count uji coba'
                    : '$count uji · rata-rata '
                        '${average.toStringAsFixed(1).replaceAll('.', ',')}/9',
                style: const TextStyle(
                  color: AppPalette.inkSoft,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (parts.isNotEmpty)
                Text(
                  'Uji terakhir: ${parts.join(' · ')}',
                  style: const TextStyle(
                    color: AppPalette.inkFaint,
                    fontSize: 11,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: AppPalette.inkFaint, fontSize: 10),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            color: AppPalette.ink,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppPalette.line),
      ),
      child: const Column(
        children: [
          Icon(Icons.science_outlined, size: 34, color: AppPalette.lineStrong),
          SizedBox(height: 12),
          Text(
            'Belum ada draf menu',
            style: TextStyle(
              color: AppPalette.ink,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Mulai dari tombol "Draf menu" di kanan bawah.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppPalette.inkFaint,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppPalette.dangerBg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppPalette.danger, fontSize: 12),
          ),
          const SizedBox(height: 10),
          TextButton(onPressed: onRetry, child: const Text('Coba lagi')),
        ],
      ),
    );
  }
}

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog();

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Tolak draf'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 300,
        maxLines: 3,
        decoration: const InputDecoration(
          labelText: 'Alasan penolakan',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: const ValueKey('rnd-reject-confirm'),
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Tolak'),
        ),
      ],
    );
  }
}

class _TrialInput {
  const _TrialInput({
    this.doseGram,
    this.waterMl,
    this.brewTempC,
    this.brewSeconds,
    this.grindSetting,
    this.servingMl,
    required this.score,
    this.notes,
  });

  final double? doseGram;
  final double? waterMl;
  final double? brewTempC;
  final int? brewSeconds;
  final String? grindSetting;
  final int? servingMl;
  final int score;
  final String? notes;
}

class _TrialDialog extends StatefulWidget {
  const _TrialDialog();

  @override
  State<_TrialDialog> createState() => _TrialDialogState();
}

class _TrialDialogState extends State<_TrialDialog> {
  final _dose = TextEditingController();
  final _water = TextEditingController();
  final _temperature = TextEditingController();
  final _seconds = TextEditingController();
  final _grind = TextEditingController();
  final _serving = TextEditingController();
  final _notes = TextEditingController();
  int? _score;
  String? _error;

  @override
  void dispose() {
    _dose.dispose();
    _water.dispose();
    _temperature.dispose();
    _seconds.dispose();
    _grind.dispose();
    _serving.dispose();
    _notes.dispose();
    super.dispose();
  }

  double? _decimal(TextEditingController controller) {
    final text = controller.text.trim().replaceAll(',', '.');
    if (text.isEmpty) return null;
    return double.tryParse(text);
  }

  int? _integer(TextEditingController controller) {
    final text = controller.text.trim();
    if (text.isEmpty) return null;
    return int.tryParse(text);
  }

  String? _badNumber(TextEditingController controller, String label) {
    if (controller.text.trim().isEmpty) return null;
    final parsed = _decimal(controller);
    if (parsed == null || parsed <= 0) return '$label harus angka lebih dari nol.';
    return null;
  }

  void _save() {
    if (_score == null) {
      setState(() => _error = 'Pilih skor rasa 1 sampai 9.');
      return;
    }
    final error = _badNumber(_dose, 'Dosis') ??
        _badNumber(_water, 'Air') ??
        _badNumber(_temperature, 'Suhu') ??
        _badNumber(_seconds, 'Waktu') ??
        _badNumber(_serving, 'Sajian');
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(
      _TrialInput(
        doseGram: _decimal(_dose),
        waterMl: _decimal(_water),
        brewTempC: _decimal(_temperature),
        brewSeconds: _integer(_seconds),
        grindSetting: _grind.text.trim().isEmpty ? null : _grind.text.trim(),
        servingMl: _integer(_serving),
        score: _score!,
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 640;
    return AlertDialog(
      title: const Text('Catat uji coba'),
      content: SizedBox(
        width: isWide ? 520 : double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Isi angka yang dipakai saat mencoba. Kosongkan yang tidak relevan.',
                style: TextStyle(color: AppPalette.inkFaint, fontSize: 12),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _TrialNumberField(
                      fieldKey: 'rnd-trial-dose',
                      controller: _dose,
                      label: 'Dosis (g)',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _TrialNumberField(
                      fieldKey: 'rnd-trial-water',
                      controller: _water,
                      label: 'Air (ml)',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _TrialNumberField(
                      fieldKey: 'rnd-trial-temp',
                      controller: _temperature,
                      label: 'Suhu (°C)',
                      decimal: true,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _TrialNumberField(
                      fieldKey: 'rnd-trial-seconds',
                      controller: _seconds,
                      label: 'Waktu (detik)',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('rnd-trial-grind'),
                      controller: _grind,
                      maxLength: 60,
                      decoration: const InputDecoration(
                        labelText: 'Ukuran giling (opsional)',
                        border: OutlineInputBorder(),
                        isDense: true,
                        counterText: '',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _TrialNumberField(
                      fieldKey: 'rnd-trial-serving',
                      controller: _serving,
                      label: 'Sajian (ml)',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                'SKOR RASA',
                style: TextStyle(
                  color: AppPalette.inkFaint,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: .6,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var score = 1; score <= 9; score++)
                    ChoiceChip(
                      key: ValueKey('rnd-trial-score-$score'),
                      label: Text('$score'),
                      selected: _score == score,
                      onSelected: (_) => setState(() {
                        _score = score;
                        _error = null;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                '1 = tidak enak, 9 = sangat enak',
                style: TextStyle(color: AppPalette.inkFaint, fontSize: 11),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('rnd-trial-notes'),
                controller: _notes,
                maxLines: 2,
                maxLength: 300,
                decoration: const InputDecoration(
                  labelText: 'Catatan (opsional)',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: const TextStyle(
                    color: AppPalette.danger,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: const ValueKey('rnd-trial-save'),
          onPressed: _save,
          child: const Text('Simpan uji'),
        ),
      ],
    );
  }
}

class _TrialNumberField extends StatelessWidget {
  const _TrialNumberField({
    required this.fieldKey,
    required this.controller,
    required this.label,
    this.decimal = false,
  });

  final String fieldKey;
  final TextEditingController controller;
  final String label;
  final bool decimal;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: ValueKey(fieldKey),
      controller: controller,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      inputFormatters: [
        FilteringTextInputFormatter.allow(
          decimal ? RegExp(r'[0-9.,]') : RegExp(r'[0-9]'),
        ),
      ],
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    );
  }
}

class _DraftInput {
  const _DraftInput({
    required this.name,
    required this.category,
    required this.description,
    required this.targetMarginPercent,
    required this.notes,
    required this.lines,
  });

  final String name;
  final String? category;
  final String? description;
  final int targetMarginPercent;
  final String? notes;
  final List<Map<String, Object?>> lines;
}

class _LineDraft {
  _LineDraft({this.itemId, String quantity = ''})
      : quantity = TextEditingController(text: quantity);

  String? itemId;
  final TextEditingController quantity;

  void dispose() => quantity.dispose();
}

class _DevelopmentDialog extends StatefulWidget {
  const _DevelopmentDialog({required this.ingredients, this.draft});

  final List<Map<String, dynamic>> ingredients;
  final Map<String, dynamic>? draft;

  @override
  State<_DevelopmentDialog> createState() => _DevelopmentDialogState();
}

class _DevelopmentDialogState extends State<_DevelopmentDialog> {
  late final TextEditingController _name;
  late final TextEditingController _category;
  late final TextEditingController _description;
  late final TextEditingController _margin;
  late final TextEditingController _notes;
  late final List<_LineDraft> _lines;
  String? _error;

  @override
  void initState() {
    super.initState();
    final draft = widget.draft;
    _name = TextEditingController(text: draft?['name']?.toString() ?? '');
    _category =
        TextEditingController(text: draft?['category']?.toString() ?? '');
    _description =
        TextEditingController(text: draft?['description']?.toString() ?? '');
    _margin = TextEditingController(
      text: (draft?['targetMarginPercent'] as num? ?? 60).toInt().toString(),
    );
    _notes = TextEditingController(text: draft?['notes']?.toString() ?? '');
    final existing = (draft?['lines'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .toList(growable: false);
    _lines = existing.isEmpty
        ? [_LineDraft()]
        : [
            for (final line in existing)
              _LineDraft(
                itemId: line['inventoryItemId']?.toString(),
                quantity: inventoryQuantity(line['quantity']),
              ),
          ];
  }

  @override
  void dispose() {
    _name.dispose();
    _category.dispose();
    _description.dispose();
    _margin.dispose();
    _notes.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic>? _ingredient(String? id) {
    for (final item in widget.ingredients) {
      if (item['id'] == id) return item;
    }
    return null;
  }

  double get _estimatedHpp {
    var total = 0.0;
    for (final line in _lines) {
      final item = _ingredient(line.itemId);
      if (item == null) continue;
      final quantity = double.tryParse(line.quantity.text.replaceAll(',', '.'));
      if (quantity == null) continue;
      total += quantity * inventoryNumber(item['averageUnitCost']);
    }
    return total;
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Nama menu wajib diisi.');
      return;
    }
    final lines = <Map<String, Object?>>[];
    final used = <String>{};
    for (final line in _lines) {
      final itemId = line.itemId;
      final quantity = double.tryParse(line.quantity.text.replaceAll(',', '.'));
      if (itemId == null) continue;
      if (quantity == null || quantity <= 0) {
        setState(() => _error = 'Takaran bahan harus lebih dari nol.');
        return;
      }
      if (!used.add(itemId)) {
        setState(() => _error = 'Bahan yang sama dipakai dua kali.');
        return;
      }
      lines.add({'inventoryItemId': itemId, 'quantity': quantity});
    }
    if (lines.isEmpty) {
      setState(() => _error = 'Isi minimal satu bahan.');
      return;
    }
    final margin = int.tryParse(_margin.text.trim());
    Navigator.of(context).pop(
      _DraftInput(
        name: name,
        category: _category.text.trim().isEmpty
            ? null
            : _category.text.trim(),
        description:
            _description.text.trim().isEmpty ? null : _description.text.trim(),
        targetMarginPercent: (margin ?? 60).clamp(0, 99),
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        lines: lines,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hpp = _estimatedHpp;
    final margin = int.tryParse(_margin.text.trim()) ?? 60;
    final price =
        hpp <= 0 || margin >= 100 ? 0.0 : (hpp * 100 / (100 - margin)).round();
    final isWide = MediaQuery.sizeOf(context).width >= 640;

    return AlertDialog(
      title: Text(widget.draft == null ? 'Draf menu baru' : 'Ubah draf menu'),
      content: SizedBox(
        width: isWide ? 520 : double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const ValueKey('rnd-name'),
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nama menu',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('rnd-category'),
                controller: _category,
                decoration: const InputDecoration(
                  labelText: 'Kategori (opsional)',
                  hintText: 'Kopi susu',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('rnd-description'),
                controller: _description,
                maxLength: 200,
                decoration: const InputDecoration(
                  labelText: 'Deskripsi (opsional)',
                  border: OutlineInputBorder(),
                ),
              ),
              TextField(
                key: const ValueKey('rnd-margin'),
                controller: _margin,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Target margin (%)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'BAHAN DAN TAKARAN',
                style: TextStyle(
                  color: AppPalette.inkFaint,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: .6,
                ),
              ),
              const SizedBox(height: 8),
              for (var index = 0; index < _lines.length; index++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: DropdownButtonFormField<String>(
                          key: ValueKey('rnd-line-item-$index'),
                          initialValue: _lines[index].itemId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          hint: const Text('Bahan'),
                          items: [
                            for (final item in widget.ingredients)
                              DropdownMenuItem(
                                value: item['id']?.toString(),
                                child: Text(
                                  item['name']?.toString() ?? '',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (value) =>
                              setState(() => _lines[index].itemId = value),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 96,
                        child: TextField(
                          key: ValueKey('rnd-line-qty-$index'),
                          controller: _lines[index].quantity,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            isDense: true,
                            border: const OutlineInputBorder(),
                            hintText: '0',
                            suffixText: inventoryUnitLabel(
                              _ingredient(_lines[index].itemId)?['baseUnit'],
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Hapus bahan',
                        onPressed: _lines.length == 1
                            ? null
                            : () => setState(() {
                                  _lines.removeAt(index).dispose();
                                }),
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                    ],
                  ),
                ),
              TextButton.icon(
                key: const ValueKey('rnd-add-line'),
                onPressed: () => setState(() => _lines.add(_LineDraft())),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Tambah bahan'),
              ),
              const SizedBox(height: 8),
              Text(
                'HPP ${formatRupiah(hpp.round())} · '
                'harga saran ${price > 0 ? formatRupiah(price.toInt()) : '—'}',
                style: const TextStyle(
                  color: AppPalette.inkSoft,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('rnd-notes'),
                controller: _notes,
                maxLines: 2,
                maxLength: 300,
                decoration: const InputDecoration(
                  labelText: 'Catatan percobaan (opsional)',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      color: AppPalette.danger,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: const ValueKey('rnd-save'),
          onPressed: _save,
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
