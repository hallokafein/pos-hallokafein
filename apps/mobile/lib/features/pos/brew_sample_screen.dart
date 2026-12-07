import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/app_theme.dart';
import 'pos_api_client.dart';
import 'pos_models.dart';

/// Pencatatan sampel seduh dan penilaian panelis.
///
/// Satu sampel menyimpan dosis, yield, ukuran sajian, setelan grinder, waktu
/// ekstraksi, dan modifier yang aktif. Skor 1-5 diisi setiap panelis pada
/// perangkatnya sendiri; label kelas ditetapkan server dari median skor.
class BrewSampleScreen extends ConsumerStatefulWidget {
  const BrewSampleScreen({super.key});

  @override
  ConsumerState<BrewSampleScreen> createState() => _BrewSampleScreenState();
}

class _BrewSampleScreenState extends ConsumerState<BrewSampleScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _samples = const [];
  List<Map<String, dynamic>> _beans = const [];
  List<Product> _menus = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(posApiClientProvider);
      final results = await Future.wait([
        api.fetchBrewSamples(),
        api.fetchInventoryItems(),
        api.fetchMenu(),
      ]);
      if (!mounted) return;
      final items = results[1] as List<Map<String, dynamic>>;
      setState(() {
        _samples = results[0] as List<Map<String, dynamic>>;
        _beans = items
            .where((item) =>
                (item['beanSpecies'] as String?)?.isNotEmpty == true &&
                item['isActive'] != false)
            .toList(growable: false);
        _menus = results[2] as List<Product>;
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

  Future<void> _addSample() async {
    if (_beans.isEmpty) {
      _notify('Tandai dulu profil biji kopi pada bahan baku.');
      return;
    }
    if (_menus.isEmpty) {
      _notify('Belum ada menu yang bisa dipilih.');
      return;
    }
    final draft = await showDialog<_BrewDraft>(
      context: context,
      builder: (_) => _BrewSampleDialog(menus: _menus, beans: _beans),
    );
    if (draft == null || !mounted) return;
    try {
      await ref.read(posApiClientProvider).createBrewSample(
            menuItemId: draft.menuItemId,
            beanItemId: draft.beanItemId,
            doseGram: draft.doseGram,
            yieldMl: draft.yieldMl,
            servingMl: draft.servingMl,
            grindSetting: draft.grindSetting,
            brewSeconds: draft.brewSeconds,
            modifierCodes: draft.modifierCodes,
            sessionId: draft.sessionId,
            notes: draft.notes,
          );
      await _load();
    } catch (error) {
      _notify(_messageOf(error));
    }
  }

  Future<void> _rate(Map<String, dynamic> sample) async {
    final result = await showDialog<({int score, String? notes})>(
      context: context,
      builder: (_) => const _BrewRatingDialog(),
    );
    if (result == null || !mounted) return;
    try {
      await ref
          .read(posApiClientProvider)
          .submitBrewRating(sample['id'] as String,
              score: result.score, notes: result.notes);
      await _load();
    } catch (error) {
      _notify(_messageOf(error));
    }
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppPalette.canvas,
      appBar: AppBar(
        title: const Text('Sampel seduh'),
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _loading ? null : _addSample,
        icon: const Icon(Icons.local_cafe_outlined),
        label: const Text('Catat sampel'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _ErrorState(message: _error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
                    children: [
                      _SummaryCard(samples: _samples),
                      const SizedBox(height: 12),
                      if (_samples.isEmpty)
                        const _EmptyState()
                      else
                        for (final sample in _samples) ...[
                          _SampleCard(
                            sample: sample,
                            onRate: () => _rate(sample),
                          ),
                          const SizedBox(height: 10),
                        ],
                    ],
                  ),
                ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.samples});

  final List<Map<String, dynamic>> samples;

  int _count(String label) => samples
      .where((sample) => sample['label']?.toString() == label)
      .length;

  @override
  Widget build(BuildContext context) {
    final scored = samples
        .where((sample) => (sample['ratingCount'] as num? ?? 0) > 0)
        .length;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        border: Border.all(color: AppPalette.line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Rekap penilaian panel',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: AppPalette.ink,
              )),
          const SizedBox(height: 8),
          Wrap(
            spacing: 18,
            runSpacing: 8,
            children: [
              _Metric(label: 'Sampel', value: '${samples.length}'),
              _Metric(label: 'Sudah dinilai', value: '$scored'),
              _Metric(label: 'Soft', value: '${_count('SOFT')}'),
              _Metric(label: 'Medium', value: '${_count('MEDIUM')}'),
              _Metric(label: 'Strong', value: '${_count('STRONG')}'),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Kelas ditetapkan dari median skor tiga panelis: 1-2 soft, 3 medium, 4-5 strong.',
            style: TextStyle(fontSize: 10.5, color: AppPalette.inkFaint),
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppPalette.roast,
              fontFeatures: [FontFeature.tabularFigures()],
            )),
        Text(label,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: AppPalette.inkFaint,
            )),
      ],
    );
  }
}

class _SampleCard extends StatelessWidget {
  const _SampleCard({required this.sample, required this.onRate});

  final Map<String, dynamic> sample;
  final VoidCallback onRate;

  static String _number(Object? raw, {int digits = 1}) {
    final value = raw is num ? raw.toDouble() : double.tryParse('$raw') ?? 0;
    final text = value.toStringAsFixed(digits);
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }

  static String _stamp(DateTime value) {
    String two(int part) => part.toString().padLeft(2, '0');
    return '${value.day}/${value.month}/${value.year} · '
        '${two(value.hour)}:${two(value.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final menu = sample['menu'] as Map<String, dynamic>? ?? const {};
    final bean = sample['bean'] as Map<String, dynamic>? ?? const {};
    final ratings = sample['ratings'] as List<dynamic>? ?? const [];
    final label = sample['label']?.toString();
    final median = sample['medianScore'];
    final brewedAt = DateTime.tryParse('${sample['brewedAt']}')?.toLocal();
    final modifierCodes = sample['modifierCodes'] as List<dynamic>? ?? const [];

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        border: Border.all(color: AppPalette.line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  menu['name']?.toString() ?? 'Menu',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: AppPalette.ink,
                  ),
                ),
              ),
              if (label != null) _LabelChip(label: label),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '${bean['name'] ?? 'Biji'}'
            '${bean['species'] == null ? '' : ' · ${bean['species']}'}'
            '${bean['roastLevel'] == null ? '' : ' · ${bean['roastLevel']}'}',
            style: const TextStyle(fontSize: 11, color: AppPalette.inkFaint),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              _Fact('Dosis', '${_number(sample['doseGram'])} g'),
              _Fact('Yield', '${_number(sample['yieldMl'])} ml'),
              _Fact('Rasio', _number(sample['ratio'], digits: 2)),
              _Fact('Shot', '${sample['shotCount']}'),
              _Fact('Sajian', '${_number(sample['servingMl'], digits: 0)} ml'),
              if (sample['grindSetting'] != null)
                _Fact('Grinder', '${sample['grindSetting']}'),
              if (sample['brewSeconds'] != null)
                _Fact('Ekstraksi', '${_number(sample['brewSeconds'])} s'),
            ],
          ),
          if (modifierCodes.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Modifier: ${modifierCodes.join(', ')}',
                style: const TextStyle(
                    fontSize: 10.5, color: AppPalette.inkFaint)),
          ],
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: Text(
                  ratings.isEmpty
                      ? 'Belum ada penilaian panelis'
                      : '${ratings.length} penilai'
                          '${median == null ? '' : ' · median ${_number(median, digits: 1)}'}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.inkFaint,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: onRate,
                icon: const Icon(Icons.star_outline_rounded, size: 17),
                label: const Text('Nilai'),
              ),
            ],
          ),
          if (brewedAt != null)
            Text(
              _stamp(brewedAt),
              style: const TextStyle(fontSize: 10, color: AppPalette.inkFaint),
            ),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return RichText(
      text: TextSpan(
        style: const TextStyle(fontSize: 11, color: AppPalette.ink),
        children: [
          TextSpan(
            text: '$label ',
            style: const TextStyle(
                color: AppPalette.inkFaint, fontWeight: FontWeight.w700),
          ),
          TextSpan(
            text: value,
            style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontFeatures: [FontFeature.tabularFigures()]),
          ),
        ],
      ),
    );
  }
}

class _LabelChip extends StatelessWidget {
  const _LabelChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final (text, color) = switch (label) {
      'SOFT' => ('Soft', AppPalette.success),
      'MEDIUM' => ('Medium', AppPalette.blue),
      'STRONG' => ('Strong', AppPalette.roast),
      _ => (label, AppPalette.inkFaint),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(text,
          style: TextStyle(
              fontSize: 10, fontWeight: FontWeight.w800, color: color)),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        border: Border.all(color: AppPalette.line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Belum ada sampel seduh',
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: AppPalette.ink)),
          SizedBox(height: 5),
          Text(
            'Catat seduhan pertama: pilih menu dan biji, isi dosis, yield, ukuran sajian, serta setelan grinder. Setelah itu setiap panelis mengisi skor 1-5.',
            style: TextStyle(fontSize: 11, height: 1.45, color: AppPalette.inkFaint),
          ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppPalette.inkFaint)),
            const SizedBox(height: 12),
            FilledButton(onPressed: onRetry, child: const Text('Coba lagi')),
          ],
        ),
      ),
    );
  }
}

typedef _BrewDraft = ({
  String menuItemId,
  String beanItemId,
  double doseGram,
  double yieldMl,
  int servingMl,
  String? grindSetting,
  double? brewSeconds,
  List<String> modifierCodes,
  String? sessionId,
  String? notes,
});

class _BrewSampleDialog extends StatefulWidget {
  const _BrewSampleDialog({required this.menus, required this.beans});

  final List<Product> menus;
  final List<Map<String, dynamic>> beans;

  @override
  State<_BrewSampleDialog> createState() => _BrewSampleDialogState();
}

class _BrewSampleDialogState extends State<_BrewSampleDialog> {
  final _formKey = GlobalKey<FormState>();
  final _dose = TextEditingController(text: '18');
  final _yield = TextEditingController(text: '36');
  final _serving = TextEditingController(text: '40');
  final _grind = TextEditingController();
  final _seconds = TextEditingController(text: '27');
  final _modifiers = TextEditingController();
  final _session = TextEditingController();
  final _notes = TextEditingController();
  String? _menuItemId;
  String? _beanItemId;

  @override
  void initState() {
    super.initState();
    _menuItemId = widget.menus.first.id;
    _beanItemId = widget.beans.first['id'] as String?;
  }

  @override
  void dispose() {
    _dose.dispose();
    _yield.dispose();
    _serving.dispose();
    _grind.dispose();
    _seconds.dispose();
    _modifiers.dispose();
    _session.dispose();
    _notes.dispose();
    super.dispose();
  }

  double? _parse(TextEditingController controller) {
    final text = controller.text.trim().replaceAll(',', '.');
    return double.tryParse(text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Catat sampel seduh'),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _menuItemId,
                  decoration: const InputDecoration(labelText: 'Menu'),
                  items: [
                    for (final product in widget.menus)
                      DropdownMenuItem(
                          value: product.id, child: Text(product.name)),
                  ],
                  onChanged: (value) => setState(() => _menuItemId = value),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _beanItemId,
                  decoration: const InputDecoration(labelText: 'Biji kopi'),
                  items: [
                    for (final bean in widget.beans)
                      DropdownMenuItem(
                        value: bean['id'] as String,
                        child: Text(
                          '${bean['name']}'
                          '${bean['beanSpecies'] == null ? '' : ' · ${bean['beanSpecies']}'}'
                          '${bean['roastLevel'] == null ? '' : ' · ${bean['roastLevel']}'}',
                        ),
                      ),
                  ],
                  onChanged: (value) => setState(() => _beanItemId = value),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _dose,
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                            labelText: 'Dosis (g)', helperText: '14 / 18 / 22'),
                        validator: _numberValidator,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: TextFormField(
                        controller: _yield,
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                            labelText: 'Yield (ml)', helperText: '25 / 36 / 45'),
                        validator: _numberValidator,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _serving,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Ukuran sajian (ml)'),
                        validator: _numberValidator,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: TextFormField(
                        controller: _seconds,
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                            labelText: 'Waktu ekstraksi (s)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _grind,
                  maxLength: 60,
                  decoration: const InputDecoration(
                    labelText: 'Setelan grinder',
                    helperText: 'Catat per jenis biji, mis. 2.4',
                  ),
                ),
                TextFormField(
                  controller: _modifiers,
                  maxLength: 120,
                  decoration: const InputDecoration(
                    labelText: 'Modifier aktif',
                    helperText: 'Pisahkan dengan koma, mis. extra shot, less sugar',
                  ),
                ),
                TextFormField(
                  controller: _session,
                  maxLength: 60,
                  decoration: const InputDecoration(
                    labelText: 'Penanda sesi',
                    helperText: 'Mis. sesi-1-arabika',
                  ),
                ),
                TextFormField(
                  controller: _notes,
                  maxLength: 300,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Catatan penyimpangan',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            final modifiers = _modifiers.text
                .split(',')
                .map((item) => item.trim())
                .where((item) => item.isNotEmpty)
                .toList(growable: false);
            final grind = _grind.text.trim();
            final session = _session.text.trim();
            final notes = _notes.text.trim();
            Navigator.pop(context, (
              menuItemId: _menuItemId!,
              beanItemId: _beanItemId!,
              doseGram: _parse(_dose)!,
              yieldMl: _parse(_yield)!,
              servingMl: _parse(_serving)!.round(),
              grindSetting: grind.isEmpty ? null : grind,
              brewSeconds: _parse(_seconds),
              modifierCodes: modifiers,
              sessionId: session.isEmpty ? null : session,
              notes: notes.isEmpty ? null : notes,
            ));
          },
          child: const Text('Simpan sampel'),
        ),
      ],
    );
  }

  String? _numberValidator(String? value) {
    final text = value?.trim().replaceAll(',', '.') ?? '';
    if (text.isEmpty) return 'Wajib diisi';
    final parsed = double.tryParse(text);
    if (parsed == null || parsed <= 0) return 'Harus angka > 0';
    return null;
  }
}

class _BrewRatingDialog extends StatefulWidget {
  const _BrewRatingDialog();

  @override
  State<_BrewRatingDialog> createState() => _BrewRatingDialogState();
}

class _BrewRatingDialogState extends State<_BrewRatingDialog> {
  int _score = 3;
  final _notes = TextEditingController();

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  static const _scale = <int, String>{
    1: 'Sangat lembut',
    2: 'Lembut',
    3: 'Sedang',
    4: 'Kuat',
    5: 'Sangat kuat',
  };

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nilai kekuatan rasa'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Nilai tanpa melihat dosis, yield, atau jenis biji. Penilaian kedua akan menimpa penilaian sebelumnya dari akun ini.',
              style: TextStyle(fontSize: 11, color: AppPalette.inkFaint),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final entry in _scale.entries)
                  ChoiceChip(
                    selected: _score == entry.key,
                    label: Text('${entry.key} · ${entry.value}'),
                    onSelected: (_) => setState(() => _score = entry.key),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              maxLength: 200,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Catatan rasa (opsional)',
                helperText: 'Rasa pahit, kesan akhir, atau penyimpangan',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            (score: _score, notes: _notes.text.trim()),
          ),
          child: const Text('Simpan nilai'),
        ),
      ],
    );
  }
}
