import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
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
    if (text.contains('413')) return 'Foto terlalu besar (maksimal 900 KB).';
    return text.replaceFirst('Exception: ', '');
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _addDraft() async {
    if (_ingredients.isEmpty) {
      _notify('Tambahkan bahan aktif sebelum mulai eksperimen.');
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
            cupSize: input.cupSize.name.toUpperCase(),
            targetMarginPercent: input.targetMarginPercent,
            notes: input.notes,
            lines: input.lines,
          );
      _notify('Eksperimen tersimpan.');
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
            cupSize: input.cupSize.name.toUpperCase(),
            targetMarginPercent: input.targetMarginPercent,
            notes: input.notes,
            lines: input.lines,
          );
      _notify('Eksperimen diperbarui.');
    });
  }

  /// [source] diisi saat mengulang uji: hanya takaran yang disalin, rasa dinilai ulang.
  Future<void> _recordTrial(
    Map<String, dynamic> draft, {
    Map<String, dynamic>? source,
  }) async {
    final input = await showDialog<_TrialInput>(
      context: context,
      builder: (_) => _TrialDialog(source: source),
    );
    if (input == null || !mounted) return;
    await _run(() async {
      final api = ref.read(posApiClientProvider);
      final updated = await api.addMenuDevelopmentTrial(
        draft['id'] as String,
        doseGram: input.doseGram,
        waterMl: input.waterMl,
        brewTempC: input.brewTempC,
        brewSeconds: input.brewSeconds,
        grindSetting: input.grindSetting,
        servingMl: input.servingMl,
        score: input.score,
        aroma: input.aroma,
        acidity: input.acidity,
        body: input.body,
        sweetness: input.sweetness,
        aftertaste: input.aftertaste,
        taster: input.taster,
        nextStep: input.nextStep,
        notes: input.notes,
      );
      final trialId = updated['trialId']?.toString();
      var photoFailed = false;
      if (input.photo != null && trialId != null) {
        try {
          await api.uploadTrialPhoto(
            trialId,
            input.photo!,
            input.photoMime ?? 'image/jpeg',
          );
        } catch (_) {
          photoFailed = true;
        }
      }
      _notify(
        photoFailed
            ? 'Uji tersimpan, foto gagal diunggah. Tambah foto dari baris uji.'
            : 'Uji coba tersimpan.',
      );
    });
  }

  Future<void> _compare(Map<String, dynamic> draft) async {
    final trials = (draft['trials'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .toList(growable: false);
    await showDialog<void>(
      context: context,
      builder: (_) => _CompareDialog(trials: trials),
    );
  }

  /// Foto untuk uji yang sudah tersimpan, misalnya saat unggahan tadi gagal.
  Future<void> _attachPhoto(String trialId) async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1280,
      imageQuality: 60,
    );
    if (picked == null || !mounted) return;
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    if (bytes.length > 900 * 1024) {
      _notify('Foto terlalu besar (maksimal 900 KB).');
      return;
    }
    await _run(() async {
      await ref.read(posApiClientProvider).uploadTrialPhoto(
            trialId,
            bytes,
            picked.mimeType ?? 'image/jpeg',
          );
      _notify('Foto tersimpan.');
    });
  }

  Future<void> _showPhoto(String trialId) async {
    try {
      final bytes =
          await ref.read(posApiClientProvider).fetchTrialPhoto(trialId);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          content: Image.memory(bytes, fit: BoxFit.contain),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Tutup'),
            ),
          ],
        ),
      );
    } catch (error) {
      _notify(_messageOf(error));
    }
  }

  Future<void> _submit(Map<String, dynamic> draft) => _run(() async {
        await ref
            .read(posApiClientProvider)
            .submitMenuDevelopment(draft['id'] as String);
        _notify('Eksperimen diajukan untuk diuji.');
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
      _notify('Eksperimen ditolak.');
    });
  }

  Future<void> _delete(Map<String, dynamic> draft) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus eksperimen?'),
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
      _notify('Eksperimen dihapus.');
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
        title: const Text('Lab RnD'),
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: MediaQuery.sizeOf(context).width < 400
          ? FloatingActionButton(
              key: const ValueKey('rnd-add-draft'),
              tooltip: 'Eksperimen baru',
              onPressed: _busy ? null : _addDraft,
              backgroundColor: AppPalette.roast,
              foregroundColor: Colors.white,
              child: const Icon(Icons.add_rounded),
            )
          : FloatingActionButton.extended(
              key: const ValueKey('rnd-add-draft'),
              onPressed: _busy ? null : _addDraft,
              backgroundColor: AppPalette.roast,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Eksperimen baru'),
            ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              _Intro(drafts: _drafts),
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
                    onRepeatTrial: (trial) =>
                        _recordTrial(draft, source: trial),
                    onCompare: () => _compare(draft),
                    onPhoto: _showPhoto,
                    onAttachPhoto: _attachPhoto,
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
  const _Intro({required this.drafts});

  final List<Map<String, dynamic>> drafts;

  int _count(String status) => drafts
      .where((draft) => draft['status']?.toString() == status)
      .length;

  @override
  Widget build(BuildContext context) {
    final running = _count('DRAFT') + _count('TESTING');
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppPalette.roast,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.science_rounded, color: AppPalette.crema, size: 16),
              SizedBox(width: 7),
              Text(
                'LAB RND',
                style: TextStyle(
                  color: AppPalette.crema,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.4,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Papan eksperimen',
            style: TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              height: 1.15,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Tulis ide rasa, uji dengan beberapa takaran, lalu catat skor rasa. '
            'Menu baru masuk katalog hanya setelah eksperimennya lolos.',
            style: TextStyle(
              color: AppPalette.crema,
              fontSize: 12,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _LabStat(value: '$running', label: 'berjalan'),
              const SizedBox(width: 26),
              _LabStat(value: '${_count('APPROVED')}', label: 'lolos'),
              const SizedBox(width: 26),
              _LabStat(value: '${_count('REJECTED')}', label: 'gagal'),
            ],
          ),
        ],
      ),
    );
  }
}

class _LabStat extends StatelessWidget {
  const _LabStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w800,
            height: 1,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: const TextStyle(
            color: AppPalette.crema,
            fontSize: 10,
            fontWeight: FontWeight.w600,
            letterSpacing: .3,
          ),
        ),
      ],
    );
  }
}

class _DraftCard extends StatelessWidget {
  const _DraftCard({
    required this.draft,
    required this.busy,
    required this.onEdit,
    required this.onRecordTrial,
    required this.onRepeatTrial,
    required this.onCompare,
    required this.onPhoto,
    required this.onAttachPhoto,
    required this.onSubmit,
    required this.onApprove,
    required this.onReject,
    required this.onDelete,
  });

  final Map<String, dynamic> draft;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onRecordTrial;
  final ValueChanged<Map<String, dynamic>> onRepeatTrial;
  final VoidCallback onCompare;
  final ValueChanged<String> onPhoto;
  final ValueChanged<String> onAttachPhoto;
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
    final volume = _volumeOf(lines);
    final cup = _cupSizeFrom(draft['cupSize']);
    final latest = (draft['trials'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .firstOrNull;
    final servingMl = (latest?['servingMl'] as num?)?.toDouble() ?? 0;
    final cupOverflow = servingMl > cup.capacityMl;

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
                      '${draft['category'] ?? 'Menu'} · '
                      'Resep v${(draft['revision'] as num? ?? 1).toInt()}',
                      style: const TextStyle(
                        color: AppPalette.inkFaint,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: _CupView(size: cup, volumeMl: volume, height: 44),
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
          Wrap(
            spacing: 18,
            runSpacing: 6,
            children: [
              _Fact(label: 'HPP', value: formatRupiah(hpp.toInt())),
              _Fact(
                label: 'Harga saran ($margin%)',
                value: price > 0 ? formatRupiah(price.toInt()) : '—',
              ),
            ],
          ),
          if (cupOverflow) ...[
            const SizedBox(height: 8),
            Text(
              'Sajian terakhir ${inventoryQuantity(servingMl)} ml '
              'melebihi gelas ${cup.label} (${cup.capacityMl} ml)',
              style: const TextStyle(
                color: AppPalette.warning,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 10),
          _TrialSummary(
            draft: draft,
            onRepeat: onRepeatTrial,
            onPhoto: onPhoto,
            onAttachPhoto: onAttachPhoto,
          ),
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
            const SizedBox(height: 4),
            Text(
              draft['soldQuantity'] == null
                  ? 'Penjualan belum tercatat.'
                  : 'Terjual ${draft['soldQuantity']} porsi · '
                      '${formatRupiah((draft['soldRevenue'] as num? ?? 0).toInt())} '
                      'sejak disetujui',
              style: const TextStyle(
                color: AppPalette.inkSoft,
                fontSize: 11,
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
              if ((draft['trialCount'] as num? ?? 0) >= 2)
                OutlinedButton.icon(
                  key: ValueKey('rnd-compare-$id'),
                  onPressed: busy ? null : onCompare,
                  icon: const Icon(Icons.compare_arrows_rounded, size: 18),
                  label: const Text('Bandingkan'),
                ),
              if (status == 'DRAFT' || status == 'TESTING')
                FilledButton.tonalIcon(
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
      'TESTING' => ('Diuji', AppPalette.blue, AppPalette.blueBg),
      'APPROVED' => ('Lolos', AppPalette.success, AppPalette.successBg),
      'REJECTED' => ('Gagal', AppPalette.danger, AppPalette.dangerBg),
      _ => ('Ide', AppPalette.warning, AppPalette.warningBg),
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
  const _TrialSummary({
    required this.draft,
    required this.onRepeat,
    required this.onPhoto,
    required this.onAttachPhoto,
  });

  final Map<String, dynamic> draft;
  final ValueChanged<Map<String, dynamic>> onRepeat;
  final ValueChanged<String> onPhoto;
  final ValueChanged<String> onAttachPhoto;

  String _brew(Map trial) {
    final parts = <String>[
      if (trial['doseGram'] != null)
        '${inventoryQuantity(trial['doseGram'])} g',
      if (trial['waterMl'] != null)
        '${inventoryQuantity(trial['waterMl'])} ml',
      if (trial['ratio'] != null)
        '1:${inventoryQuantity(trial['ratio'])}',
      if (trial['brewTempC'] != null)
        '${inventoryQuantity(trial['brewTempC'])} °C',
      if (trial['brewSeconds'] != null) '${trial['brewSeconds']} dtk',
    ];
    return parts.join(' · ');
  }

  String _sensory(Map trial) {
    final parts = <String>[
      if (trial['aroma'] != null) 'A${trial['aroma']}',
      if (trial['acidity'] != null) 'K${trial['acidity']}',
      if (trial['body'] != null) 'B${trial['body']}',
      if (trial['sweetness'] != null) 'M${trial['sweetness']}',
      if (trial['aftertaste'] != null) 'L${trial['aftertaste']}',
    ];
    return parts.join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final all = (draft['trials'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .toList(growable: false);
    final trials = all.isNotEmpty
        ? all
        : [
            if (draft['latestTrial'] is Map)
              draft['latestTrial'] as Map<dynamic, dynamic>,
          ];
    final count = (draft['trialCount'] as num? ?? trials.length).toInt();
    if (count == 0 || trials.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppPalette.surfaceSoft,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppPalette.line),
        ),
        child: const Row(
          children: [
            Icon(Icons.science_outlined, size: 15, color: AppPalette.lineStrong),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Belum ada uji. Catat uji pertama, lalu bandingkan skor rasa.',
                style: TextStyle(color: AppPalette.inkFaint, fontSize: 11),
              ),
            ),
          ],
        ),
      );
    }
    final average = draft['averageScore'] as num?;
    var best = 0;
    var totalCost = 0;
    var tanpaPotong = 0;
    for (final trial in trials) {
      final score = (trial['score'] as num? ?? 0).toInt();
      if (score > best) best = score;
      totalCost += (trial['costIdr'] as num? ?? 0).toInt();
      if ((trial['stockIssue']?.toString() ?? '').isNotEmpty) tanpaPotong++;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              'CATATAN UJI',
              style: TextStyle(
                color: AppPalette.inkFaint,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: .8,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                average == null
                    ? '$count uji'
                    : '$count uji · rata-rata '
                        '${average.toStringAsFixed(1).replaceAll('.', ',')}/9',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: const TextStyle(
                  color: AppPalette.inkSoft,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        for (var index = 0; index < trials.length; index++)
          _TrialRow(
            number: count - index,
            brew: _brew(trials[index]),
            sensory: _sensory(trials[index]),
            taster: trials[index]['taster']?.toString() ?? '',
            nextStep: trials[index]['nextStep']?.toString() ?? '',
            trialId: trials[index]['id']?.toString() ?? '',
            hasPhoto: trials[index]['hasPhoto'] == true,
            stockIssue: trials[index]['stockIssue']?.toString() ?? '',
            score: (trials[index]['score'] as num? ?? 0).toInt(),
            best: (trials[index]['score'] as num? ?? 0).toInt() == best,
            onRepeat: () => onRepeat(
              Map<String, dynamic>.from(trials[index]),
            ),
            onPhoto: onPhoto,
            onAttachPhoto: onAttachPhoto,
          ),
        if (totalCost > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Biaya bahan uji ${formatRupiah(totalCost)} '
              '(${trials.length} percobaan)'
              '${tanpaPotong == 0 ? '' : ' · $tanpaPotong uji tanpa potong stok'}',
              style: TextStyle(
                color: tanpaPotong == 0
                    ? AppPalette.inkFaint
                    : AppPalette.warning,
                fontSize: 11,
                fontWeight: tanpaPotong == 0 ? FontWeight.w400 : FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }
}

class _TrialRow extends StatelessWidget {
  const _TrialRow({
    required this.number,
    required this.brew,
    required this.sensory,
    required this.taster,
    required this.nextStep,
    required this.trialId,
    required this.hasPhoto,
    required this.stockIssue,
    required this.score,
    required this.best,
    required this.onRepeat,
    required this.onPhoto,
    required this.onAttachPhoto,
  });

  final int number;
  final String brew;
  final String sensory;
  final String taster;
  final String nextStep;
  final String trialId;
  final bool hasPhoto;
  final String stockIssue;
  final int score;
  final bool best;
  final VoidCallback onRepeat;
  final ValueChanged<String> onPhoto;
  final ValueChanged<String> onAttachPhoto;

  @override
  Widget build(BuildContext context) {
    final who = [
      if (taster.isNotEmpty) taster,
      if (sensory.isNotEmpty) sensory,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 26,
            child: Text(
              '#$number',
              style: const TextStyle(
                color: AppPalette.inkFaint,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  brew.isEmpty ? 'Takaran tidak dicatat' : brew,
                  style: const TextStyle(
                    color: AppPalette.inkSoft,
                    fontSize: 11,
                  ),
                ),
                if (who.isNotEmpty)
                  Text(
                    who,
                    style: const TextStyle(
                      color: AppPalette.inkFaint,
                      fontSize: 11,
                    ),
                  ),
                if (nextStep.isNotEmpty)
                  Text(
                    '→ $nextStep',
                    style: const TextStyle(
                      color: AppPalette.roast,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                if (stockIssue.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          size: 12,
                          color: AppPalette.warning,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Stok tidak terpotong: $stockIssue',
                            style: const TextStyle(
                              color: AppPalette.warning,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (hasPhoto)
            IconButton(
              tooltip: 'Lihat foto',
              visualDensity: VisualDensity.compact,
              onPressed: () => onPhoto(trialId),
              icon: const Icon(Icons.image_outlined, size: 16),
            )
          else
            IconButton(
              key: ValueKey('rnd-attach-photo-$trialId'),
              tooltip: 'Tambah foto',
              visualDensity: VisualDensity.compact,
              onPressed: () => onAttachPhoto(trialId),
              icon: const Icon(Icons.add_a_photo_outlined, size: 16),
            ),
          IconButton(
            key: ValueKey('rnd-repeat-$trialId'),
            tooltip: 'Ulangi dengan ubahan',
            visualDensity: VisualDensity.compact,
            onPressed: onRepeat,
            icon: const Icon(Icons.replay_rounded, size: 16),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: best ? AppPalette.roast : AppPalette.surfaceSoft,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: best ? AppPalette.roast : AppPalette.line,
              ),
            ),
            child: Text(
              '$score/9',
              style: TextStyle(
                color: best ? Colors.white : AppPalette.ink,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompareDialog extends StatefulWidget {
  const _CompareDialog({required this.trials});

  final List<Map<dynamic, dynamic>> trials;

  @override
  State<_CompareDialog> createState() => _CompareDialogState();
}

class _CompareDialogState extends State<_CompareDialog> {
  late Map<dynamic, dynamic> _left;
  late Map<dynamic, dynamic> _right;

  @override
  void initState() {
    super.initState();
    _left = widget.trials[0];
    _right = widget.trials[1];
  }

  static const _scoreKeys = {
    'score',
    'aroma',
    'acidity',
    'body',
    'sweetness',
    'aftertaste',
  };

  String _cell(String key, Map<dynamic, dynamic> trial) {
    final value = trial[key];
    if (value == null) return '—';
    if (_scoreKeys.contains(key)) return '$value/9';
    if (value is num) return inventoryQuantity(value);
    return value.toString();
  }

  List<(String, String)> _rows() {
    final pairs = <(String, Object?)>[
      ('Dosis', 'doseGram'),
      ('Air', 'waterMl'),
      ('Rasio', 'ratio'),
      ('Suhu', 'brewTempC'),
      ('Waktu', 'brewSeconds'),
      ('Giling', 'grindSetting'),
      ('Sajian', 'servingMl'),
      ('Skor', 'score'),
      ('Aroma', 'aroma'),
      ('Keasaman', 'acidity'),
      ('Body', 'body'),
      ('Kemanisan', 'sweetness'),
      ('Aftertaste', 'aftertaste'),
      ('Pencicip', 'taster'),
      ('Langkah berikut', 'nextStep'),
    ];
    return [
      for (final pair in pairs)
        (
          pair.$1,
          '${_cell(pair.$2 as String, _left)}'
              '  |  '
              '${_cell(pair.$2 as String, _right)}'
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final options = widget.trials.reversed.toList(growable: false);
    int indexOf(Map<dynamic, dynamic> trial) =>
        options.indexOf(trial).clamp(0, options.length - 1);
    return AlertDialog(
      title: const Text('Bandingkan uji'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButton<int>(
                      key: const ValueKey('rnd-compare-left'),
                      isExpanded: true,
                      value: indexOf(_left),
                      items: [
                        for (var i = 0; i < options.length; i++)
                          DropdownMenuItem(
                            value: i,
                            child: Text('Uji #${options.length - i}'),
                          ),
                      ],
                      onChanged: (value) => setState(
                        () => _left = options[value ?? 0],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButton<int>(
                      key: const ValueKey('rnd-compare-right'),
                      isExpanded: true,
                      value: indexOf(_right),
                      items: [
                        for (var i = 0; i < options.length; i++)
                          DropdownMenuItem(
                            value: i,
                            child: Text('Uji #${options.length - i}'),
                          ),
                      ],
                      onChanged: (value) => setState(
                        () => _right = options[value ?? 0],
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 20),
              for (final row in _rows())
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 2,
                        child: Text(
                          row.$1,
                          style: const TextStyle(
                            color: AppPalette.inkFaint,
                            fontSize: 11,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 3,
                        child: Text(
                          row.$2,
                          style: const TextStyle(
                            color: AppPalette.ink,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Tutup'),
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
            'Belum ada eksperimen',
            style: TextStyle(
              color: AppPalette.ink,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Mulai dari ide rasa. Tekan "Eksperimen baru" di kanan bawah, '
            'lalu uji takarannya satu per satu.',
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
      title: const Text('Tolak eksperimen'),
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
    this.aroma,
    this.acidity,
    this.body,
    this.sweetness,
    this.aftertaste,
    this.taster,
    this.nextStep,
    this.photo,
    this.photoMime,
    this.notes,
  });

  final double? doseGram;
  final double? waterMl;
  final double? brewTempC;
  final int? brewSeconds;
  final String? grindSetting;
  final int? servingMl;
  final int score;
  final int? aroma;
  final int? acidity;
  final int? body;
  final int? sweetness;
  final int? aftertaste;
  final String? taster;
  final String? nextStep;
  final Uint8List? photo;
  final String? photoMime;
  final String? notes;
}

class _TrialDialog extends StatefulWidget {
  const _TrialDialog({this.source});

  /// Uji sebelumnya yang takarannya disalin saat mengulang eksperimen.
  final Map<String, dynamic>? source;

  @override
  State<_TrialDialog> createState() => _TrialDialogState();
}

class _TrialDialogState extends State<_TrialDialog> {
  late final TextEditingController _dose;
  late final TextEditingController _water;
  late final TextEditingController _temperature;
  late final TextEditingController _seconds;
  late final TextEditingController _grind;
  late final TextEditingController _serving;
  final _taster = TextEditingController();
  final _nextStep = TextEditingController();
  final _notes = TextEditingController();
  final Map<String, int?> _sensory = {};
  int? _score;
  Uint8List? _photo;
  String? _photoMime;
  String? _error;

  static const _sensoryLabels = {
    'aroma': 'Aroma',
    'acidity': 'Keasaman',
    'body': 'Body',
    'sweetness': 'Kemanisan',
    'aftertaste': 'Aftertaste',
  };

  String _prefill(String key) {
    final value = widget.source?[key];
    if (value == null) return '';
    return key == 'doseGram' || key == 'waterMl' || key == 'brewTempC'
        ? inventoryQuantity(value)
        : value.toString();
  }

  @override
  void initState() {
    super.initState();
    _dose = TextEditingController(text: _prefill('doseGram'));
    _water = TextEditingController(text: _prefill('waterMl'));
    _temperature = TextEditingController(text: _prefill('brewTempC'));
    _seconds = TextEditingController(text: _prefill('brewSeconds'));
    _grind = TextEditingController(text: _prefill('grindSetting'));
    _serving = TextEditingController(text: _prefill('servingMl'));
  }

  Future<void> _pickPhoto() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1280,
      imageQuality: 60,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    if (bytes.length > 900 * 1024) {
      setState(() => _error = 'Foto terlalu besar (maksimal 900 KB).');
      return;
    }
    setState(() {
      _photo = bytes;
      _photoMime = picked.mimeType ?? 'image/jpeg';
    });
  }

  @override
  void dispose() {
    _dose.dispose();
    _water.dispose();
    _temperature.dispose();
    _seconds.dispose();
    _grind.dispose();
    _serving.dispose();
    _taster.dispose();
    _nextStep.dispose();
    _notes.dispose();
    super.dispose();
  }

  double? _decimal(TextEditingController controller) {
    final text = controller.text.trim().replaceAll(',', '.');
    if (text.isEmpty) return null;
    return double.tryParse(text);
  }

  String _ratioPreview() {
    final dose = _decimal(_dose);
    final water = _decimal(_water);
    if (dose == null || water == null || dose <= 0) {
      return 'Isi dosis dan air untuk melihat rasio.';
    }
    return 'Rasio 1:${(water / dose).toStringAsFixed(1).replaceAll('.', ',')}';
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
        aroma: _sensory['aroma'],
        acidity: _sensory['acidity'],
        body: _sensory['body'],
        sweetness: _sensory['sweetness'],
        aftertaste: _sensory['aftertaste'],
        taster: _taster.text.trim().isEmpty ? null : _taster.text.trim(),
        nextStep: _nextStep.text.trim().isEmpty ? null : _nextStep.text.trim(),
        photo: _photo,
        photoMime: _photoMime,
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 640;
    return AlertDialog(
      title: Text(widget.source == null ? 'Uji coba' : 'Ulangi uji coba'),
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
              _FieldDuo(
                first: _TrialNumberField(
                  fieldKey: 'rnd-trial-dose',
                  controller: _dose,
                  label: 'Dosis (g)',
                  onChanged: (_) => setState(() {}),
                ),
                second: _TrialNumberField(
                  fieldKey: 'rnd-trial-water',
                  controller: _water,
                  label: 'Air (ml)',
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _ratioPreview(),
                key: const ValueKey('rnd-trial-ratio'),
                style: const TextStyle(
                  color: AppPalette.inkSoft,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              _FieldDuo(
                first: _TrialNumberField(
                  fieldKey: 'rnd-trial-temp',
                  controller: _temperature,
                  label: 'Suhu (°C)',
                  decimal: true,
                ),
                second: _TrialNumberField(
                  fieldKey: 'rnd-trial-seconds',
                  controller: _seconds,
                  label: 'Waktu (detik)',
                ),
              ),
              const SizedBox(height: 10),
              _FieldDuo(
                first: TextField(
                  key: const ValueKey('rnd-trial-grind'),
                  controller: _grind,
                  maxLength: 60,
                  decoration: const InputDecoration(
                    labelText: 'Ukuran giling',
                    border: OutlineInputBorder(),
                    isDense: true,
                    counterText: '',
                  ),
                ),
                second: _TrialNumberField(
                  fieldKey: 'rnd-trial-serving',
                  controller: _serving,
                  label: 'Sajian (ml)',
                ),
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
              const Text(
                'PENILAIAN PER ATRIBUT (OPSIONAL)',
                style: TextStyle(
                  color: AppPalette.inkFaint,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: .6,
                ),
              ),
              for (final entry in _sensoryLabels.entries)
                Row(
                  children: [
                    SizedBox(
                      width: 82,
                      child: Text(
                        entry.value,
                        style: const TextStyle(
                          color: AppPalette.inkSoft,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        key: ValueKey('rnd-trial-${entry.key}'),
                        value: (_sensory[entry.key] ?? 5).toDouble(),
                        min: 1,
                        max: 9,
                        divisions: 8,
                        label: '${_sensory[entry.key] ?? 5}',
                        onChanged: (value) => setState(
                          () => _sensory[entry.key] = value.round(),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 20,
                      child: Text(
                        _sensory[entry.key]?.toString() ?? '–',
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          color: AppPalette.ink,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('rnd-trial-taster'),
                controller: _taster,
                maxLength: 60,
                decoration: const InputDecoration(
                  labelText: 'Pencicip (opsional)',
                  hintText: 'Nama yang mencicipi',
                  border: OutlineInputBorder(),
                  isDense: true,
                  counterText: '',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('rnd-trial-next'),
                controller: _nextStep,
                maxLength: 200,
                decoration: const InputDecoration(
                  labelText: 'Langkah berikutnya (opsional)',
                  hintText: 'Contoh: giling lebih halus, kurangi air 20 ml',
                  border: OutlineInputBorder(),
                  isDense: true,
                  counterText: '',
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('rnd-trial-photo'),
                    onPressed: _pickPhoto,
                    icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                    label: Text(_photo == null ? 'Foto hasil' : 'Ganti foto'),
                  ),
                  if (_photo != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(
                        _photo!,
                        width: 56,
                        height: 56,
                        fit: BoxFit.cover,
                      ),
                    ),
                ],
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

/// Dua kolom isian. Di layar sempit kolomnya ditumpuk supaya label tidak
/// terpotong.
class _FieldDuo extends StatelessWidget {
  const _FieldDuo({required this.first, required this.second});

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 300) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, const SizedBox(height: 10), second],
          );
        }
        return Row(
          children: [
            Expanded(child: first),
            const SizedBox(width: 10),
            Expanded(child: second),
          ],
        );
      },
    );
  }
}

class _TrialNumberField extends StatelessWidget {
  const _TrialNumberField({
    required this.fieldKey,
    required this.controller,
    required this.label,
    this.decimal = false,
    this.onChanged,
  });

  final String fieldKey;
  final TextEditingController controller;
  final String label;
  final bool decimal;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: ValueKey(fieldKey),
      controller: controller,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      onChanged: onChanged,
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

// Isi gelas memakai gram sebagai mililiter; satuan pcs tidak menambah volume.
// shortcut: gram dianggap sama dengan mililiter, ganti bila perlu massa jenis.
double _volumeOf(Iterable<Map<dynamic, dynamic>> lines) {
  var total = 0.0;
  for (final line in lines) {
    final unit = line['baseUnit']?.toString();
    if (unit != 'GRAM' && unit != 'MILLILITER') continue;
    total += inventoryNumber(line['quantity']);
  }
  return total;
}

_CupSize _cupSizeFrom(Object? value) => switch (value) {
      'ESPRESSO' => _CupSize.espresso,
      'LARGE' => _CupSize.large,
      _ => _CupSize.regular,
    };

enum _CupSize {
  espresso('Espresso', 60),
  regular('Reguler', 240),
  large('Besar', 400);

  const _CupSize(this.label, this.capacityMl);

  final String label;
  final int capacityMl;

  String get volumeLabel => '$label · $capacityMl ml';
}

/// Gelas percobaan: bentuk mengikuti ukuran, isi mengikuti takaran bahan.
class _CupView extends StatelessWidget {
  const _CupView({
    super.key,
    required this.size,
    required this.volumeMl,
    this.height = 120,
  });

  final _CupSize size;
  final double volumeMl;
  final double height;

  @override
  Widget build(BuildContext context) {
    final fill = (volumeMl / size.capacityMl).clamp(0.0, 1.0);
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: fill),
      duration: still ? Duration.zero : const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) => CustomPaint(
        size: Size(height * 0.78, height),
        painter: _CupPainter(fill: value, size: size),
      ),
    );
  }
}

class _CupPainter extends CustomPainter {
  const _CupPainter({required this.fill, required this.size});

  final double fill;
  final _CupSize size;

  @override
  void paint(Canvas canvas, Size box) {
    final w = box.width;
    final h = box.height;
    // Tiap ukuran punya siluet berbeda: cangkir pendek, gelas sedang, gelas tinggi.
    final (insetTop, insetBottom, top, tall) = switch (size) {
      _CupSize.espresso => (0.16, 0.26, 0.34, 0.48),
      _CupSize.regular => (0.12, 0.22, 0.16, 0.70),
      _CupSize.large => (0.20, 0.30, 0.08, 0.84),
    };
    final left = w * insetTop;
    final right = w * (1 - insetTop);
    final topY = h * top;
    final bottomY = h * (top + tall);
    final bottomLeft = w * insetBottom;
    final bottomRight = w * (1 - insetBottom);
    final radius = w * 0.07;

    final cup = Path()
      ..moveTo(left, topY)
      ..lineTo(right, topY)
      ..lineTo(bottomRight, bottomY - radius)
      ..quadraticBezierTo(bottomRight, bottomY, bottomRight - radius, bottomY)
      ..lineTo(bottomLeft + radius, bottomY)
      ..quadraticBezierTo(bottomLeft, bottomY, bottomLeft, bottomY - radius)
      ..close();

    if (fill > 0) {
      canvas.save();
      canvas.clipPath(cup);
      final level = bottomY - (bottomY - topY) * fill;
      canvas.drawRect(
        Rect.fromLTRB(left, level, right, bottomY),
        Paint()..color = AppPalette.roast.withValues(alpha: .84),
      );
      canvas.drawRect(
        Rect.fromLTRB(left, level, right, level + 1.5),
        Paint()..color = AppPalette.crema.withValues(alpha: .9),
      );
      canvas.restore();
    }

    if (size == _CupSize.espresso) {
      canvas.drawArc(
        Rect.fromLTRB(right - w * .02, topY + h * .08, right + w * .28, topY + h * .34),
        -1.3,
        2.6,
        false,
        Paint()
          ..color = AppPalette.inkSoft
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
    }

    canvas.drawPath(
      cup,
      Paint()
        ..color = AppPalette.inkSoft
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );
  }

  @override
  bool shouldRepaint(_CupPainter oldDelegate) =>
      oldDelegate.fill != fill || oldDelegate.size != size;
}

class _DraftInput {
  const _DraftInput({
    required this.name,
    required this.category,
    required this.description,
    required this.cupSize,
    required this.targetMarginPercent,
    required this.notes,
    required this.lines,
  });

  final String name;
  final String? category;
  final String? description;
  final _CupSize cupSize;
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
    _cup = _cupSizeFrom(draft?['cupSize']);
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

  late _CupSize _cup;

  double get _volumeMl {
    var total = 0.0;
    for (final line in _lines) {
      final unit = _ingredient(line.itemId)?['baseUnit']?.toString();
      if (unit != 'GRAM' && unit != 'MILLILITER') continue;
      final quantity = double.tryParse(line.quantity.text.replaceAll(',', '.'));
      if (quantity == null) continue;
      total += quantity;
    }
    return total;
  }

  int _cupFillPercent() =>
      (_volumeMl / _cup.capacityMl * 100).round().clamp(0, 999);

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
        cupSize: _cup,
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
      title: Text(
        widget.draft == null ? 'Eksperimen baru' : 'Ubah eksperimen',
      ),
      content: SizedBox(
        width: isWide ? 520 : double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Mulai dari ide. Takaran awal boleh kasar, nanti diuji dan '
                'dibandingkan skor rasanya.',
                style: TextStyle(
                  color: AppPalette.inkFaint,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppPalette.surfaceSoft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppPalette.line),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _CupView(
                      key: const ValueKey('rnd-cup-view'),
                      size: _cup,
                      volumeMl: _volumeMl,
                      height: 116,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'UKURAN GELAS',
                            style: TextStyle(
                              color: AppPalette.inkFaint,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: .8,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final size in _CupSize.values)
                                ChoiceChip(
                                  key: ValueKey('rnd-cup-${size.name}'),
                                  label: Text(size.label),
                                  selected: _cup == size,
                                  onSelected: (_) =>
                                      setState(() => _cup = size),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${inventoryQuantity(_volumeMl)} / '
                            '${_cup.capacityMl} ml · '
                            '${_cupFillPercent()}%',
                            key: const ValueKey('rnd-cup-volume'),
                            style: const TextStyle(
                              color: AppPalette.ink,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Isi gelas bertambah saat takaran bahan diisi.',
                            style: TextStyle(
                              color: AppPalette.inkFaint,
                              fontSize: 11,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('rnd-name'),
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nama menu yang dicoba',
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
