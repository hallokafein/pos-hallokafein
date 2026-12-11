import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/app_theme.dart';
import 'pos_api_client.dart';
import 'pos_models.dart';
import 'rupiah_input_formatter.dart';

const _weekdayLabels = [
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  'Jumat',
  'Sabtu',
  'Minggu',
];

/// Contoh jam yang ditampilkan saat outlet belum punya jam buka. Nilainya
/// terlihat di layar sebelum disimpan, jadi tidak ada data tersembunyi.
const _exampleOpenMinute = 7 * 60;
const _exampleCloseMinute = 22 * 60;

String _clockLabel(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}.'
    '${(minute % 60).toString().padLeft(2, '0')}';

String _isoDay(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

String _dayLabel(String iso) {
  final parts = iso.split('-');
  if (parts.length != 3) return iso;
  return '${parts[2]}/${parts[1]}/${parts[0]}';
}

class _HourDraft {
  _HourDraft({
    required this.weekday,
    required this.isClosed,
    required this.openMinute,
    required this.closeMinute,
  });

  final int weekday;
  bool isClosed;
  int openMinute;
  int closeMinute;
}

/// Setelan target omzet dan jam buka outlet. Dipakai di tab "Data outlet".
class OutletSettingsPanel extends ConsumerStatefulWidget {
  const OutletSettingsPanel({super.key});

  @override
  ConsumerState<OutletSettingsPanel> createState() =>
      _OutletSettingsPanelState();
}

class _OutletSettingsPanelState extends ConsumerState<OutletSettingsPanel> {
  final _amountController = TextEditingController();
  DateTime _targetDate = DateTime.now();
  List<Map<String, dynamic>> _targets = const [];
  List<_HourDraft> _hours = const [];
  bool _loading = true;
  bool _savingTarget = false;
  bool _savingHours = false;
  bool _exampleHours = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ref.read(posApiClientProvider).fetchOutletSettings();
      if (!mounted) return;
      final rawHours = (data['businessHours'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .toList(growable: false);
      setState(() {
        _targets = (data['revenueTargets'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row))
            .toList(growable: false);
        _hours = _draftHours(rawHours);
        _exampleHours = rawHours.isEmpty;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _message(error);
      });
    }
  }

  List<_HourDraft> _draftHours(List<Map<dynamic, dynamic>> rows) {
    final byWeekday = <int, Map<dynamic, dynamic>>{
      for (final row in rows)
        if (row['weekday'] case final num weekday) weekday.toInt(): row,
    };
    return [
      for (var weekday = 0; weekday < 7; weekday++)
        if (byWeekday[weekday] case final row?)
          _HourDraft(
            weekday: weekday,
            isClosed: row['isClosed'] == true,
            openMinute: (row['openMinute'] as num?)?.toInt() ?? 0,
            closeMinute: (row['closeMinute'] as num?)?.toInt() ?? 0,
          )
        else
          _HourDraft(
            weekday: weekday,
            isClosed: false,
            openMinute: _exampleOpenMinute,
            closeMinute: _exampleCloseMinute,
          ),
    ];
  }

  String _message(Object error) {
    if (error is DioException) {
      final body = error.response?.data;
      if (body is Map && body['message'] is String) {
        return body['message'] as String;
      }
      if (body is Map && body['message'] is List) {
        return (body['message'] as List).join(' · ');
      }
      if (error.response?.statusCode == 404) {
        return 'Setelan belum tersedia di server ini.';
      }
    }
    return 'Setelan gagal dimuat. Periksa koneksi dan mode Owner.';
  }

  void _showMessage(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _pickTargetDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _targetDate,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 1, now.month, now.day),
      helpText: 'Tanggal mulai berlaku',
    );
    if (picked != null && mounted) setState(() => _targetDate = picked);
  }

  Future<void> _saveTarget() async {
    if (_savingTarget) return;
    final amount = parseRupiahInput(_amountController.text);
    if (amount == null || amount <= 0) {
      _showMessage('Isi nilai target lebih dari nol.');
      return;
    }
    setState(() {
      _savingTarget = true;
      _error = null;
    });
    try {
      final rows = await ref.read(posApiClientProvider).putRevenueTarget(
            effectiveFrom: _isoDay(_targetDate),
            amount: amount,
          );
      if (!mounted) return;
      setState(() {
        _targets = rows;
        _amountController.clear();
      });
      _showMessage('Target ${_dayLabel(_isoDay(_targetDate))} disimpan.');
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _savingTarget = false);
    }
  }

  Future<void> _deleteTarget(String effectiveFrom) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hapus target?'),
        content: Text('Target ${_dayLabel(effectiveFrom)} akan dihapus.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    try {
      final rows = await ref
          .read(posApiClientProvider)
          .deleteRevenueTarget(effectiveFrom);
      if (!mounted) return;
      setState(() => _targets = rows);
      _showMessage('Target dihapus.');
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    }
  }

  Future<void> _pickTime(_HourDraft hour, {required bool isOpen}) async {
    final current = isOpen ? hour.openMinute : hour.closeMinute;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
      helpText: isOpen ? 'Jam buka' : 'Jam tutup',
    );
    if (picked == null || !mounted) return;
    setState(() {
      final minute = picked.hour * 60 + picked.minute;
      if (isOpen) {
        hour.openMinute = minute;
      } else {
        hour.closeMinute = minute;
      }
    });
  }

  Future<void> _saveHours() async {
    if (_savingHours) return;
    if (!_hours.any((hour) => !hour.isClosed)) {
      _showMessage('Isi minimal satu hari buka.');
      return;
    }
    setState(() {
      _savingHours = true;
      _error = null;
    });
    try {
      final rows = await ref.read(posApiClientProvider).putBusinessHours([
        for (final hour in _hours)
          {
            'weekday': hour.weekday,
            'isClosed': hour.isClosed,
            'openMinute': hour.isClosed ? 0 : hour.openMinute,
            'closeMinute': hour.isClosed ? 0 : hour.closeMinute,
          },
      ]);
      if (!mounted) return;
      setState(() {
        _hours = _draftHours(rows.whereType<Map>().toList(growable: false));
        _exampleHours = false;
      });
      _showMessage('Jam buka disimpan.');
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _savingHours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('outlet-settings-panel'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        border: Border.all(color: AppPalette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Expanded(
              child: Text('Target omzet dan jam buka',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
            ),
            if (_loading)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              IconButton(
                key: const ValueKey('outlet-settings-reload'),
                tooltip: 'Muat ulang setelan',
                visualDensity: VisualDensity.compact,
                onPressed: _load,
                icon: const Icon(Icons.refresh, size: 18),
              ),
          ]),
          const Text(
            'Target dipakai dashboard untuk menghitung sisa omzet. Jam buka memisahkan jam ramai dari jam tutup.',
            style: TextStyle(fontSize: 10, color: AppPalette.inkFaint),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!,
                  style:
                      const TextStyle(color: AppPalette.danger, fontSize: 11)),
            ),
          const SizedBox(height: 12),
          ..._targetSection(),
          const SizedBox(height: 16),
          ..._hoursSection(),
        ],
      ),
    );
  }

  List<Widget> _targetSection() => [
        const Text('Target omzet harian',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('Memuat target…',
                style: TextStyle(fontSize: 11, color: AppPalette.inkFaint)),
          )
        else if (_targets.isEmpty)
          const Text('Belum ada target.',
              style: TextStyle(fontSize: 11, color: AppPalette.inkFaint))
        else
          for (final target in _targets)
            Padding(
              key: ValueKey('outlet-target-row-${target['effectiveFrom']}'),
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                SizedBox(
                  width: 78,
                  child: Text(_dayLabel('${target['effectiveFrom']}'),
                      style: const TextStyle(
                          fontSize: 11, color: AppPalette.inkSoft)),
                ),
                Expanded(
                  child: Text(
                    formatRupiah((target['amount'] as num?)?.toInt() ?? 0),
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  key: ValueKey('outlet-target-delete-${target['effectiveFrom']}'),
                  tooltip: 'Hapus target',
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      _deleteTarget('${target['effectiveFrom']}'),
                  icon: const Icon(Icons.close, size: 16),
                ),
              ]),
            ),
        const SizedBox(height: 8),
        Row(children: [
          OutlinedButton.icon(
            key: const ValueKey('outlet-target-date'),
            onPressed: _pickTargetDate,
            icon: const Icon(Icons.event_outlined, size: 16),
            label: Text(_dayLabel(_isoDay(_targetDate)),
                style: const TextStyle(fontSize: 12)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              key: const ValueKey('outlet-target-amount'),
              controller: _amountController,
              keyboardType: TextInputType.number,
              inputFormatters: [RupiahInputFormatter()],
              style: const TextStyle(fontSize: 12),
              decoration: const InputDecoration(
                isDense: true,
                prefixText: 'Rp',
                hintText: '0',
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 10, vertical: 11),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: const ValueKey('outlet-target-save'),
            onPressed: _savingTarget ? null : _saveTarget,
            icon: const Icon(Icons.check, size: 16),
            label: Text(_savingTarget ? 'Menyimpan…' : 'Simpan target'),
          ),
        ),
      ];

  List<Widget> _hoursSection() => [
        const Text('Jam buka outlet',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(
          _exampleHours
              ? 'Belum diatur. Jam 07.00–22.00 di bawah hanya contoh. Ubah bila berbeda, lalu simpan.'
              : 'Hari tutup tidak memakai jam. Jam tutup lebih kecil dari jam buka berarti lewat tengah malam.',
          style: const TextStyle(fontSize: 10, color: AppPalette.inkFaint),
        ),
        const SizedBox(height: 8),
        if (_loading)
          const Text('Memuat jam buka…',
              style: TextStyle(fontSize: 11, color: AppPalette.inkFaint))
        else
          for (final hour in _hours)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                SizedBox(
                  width: 62,
                  child: Text(_weekdayLabels[hour.weekday],
                      style: const TextStyle(fontSize: 11)),
                ),
                Expanded(
                  child: hour.isClosed
                      ? const Text('Tutup',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppPalette.inkSoft))
                      : Row(children: [
                          _timeButton(
                            key: ValueKey('outlet-hour-open-${hour.weekday}'),
                            minute: hour.openMinute,
                            onTap: () => _pickTime(hour, isOpen: true),
                          ),
                          const Text(' – ',
                              style: TextStyle(
                                  fontSize: 11, color: AppPalette.inkFaint)),
                          _timeButton(
                            key: ValueKey('outlet-hour-close-${hour.weekday}'),
                            minute: hour.closeMinute,
                            onTap: () => _pickTime(hour, isOpen: false),
                          ),
                        ]),
                ),
                Switch(
                  key: ValueKey('outlet-hour-closed-${hour.weekday}'),
                  value: hour.isClosed,
                  onChanged: (value) => setState(() => hour.isClosed = value),
                ),
              ]),
            ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: const ValueKey('outlet-hours-save'),
            onPressed: _savingHours ? null : _saveHours,
            icon: const Icon(Icons.check, size: 16),
            label: Text(_savingHours ? 'Menyimpan…' : 'Simpan jam buka'),
          ),
        ),
      ];

  Widget _timeButton({
    required Key key,
    required int minute,
    required VoidCallback onTap,
  }) =>
      OutlinedButton(
        key: key,
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(66, 32),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          visualDensity: VisualDensity.compact,
        ),
        child: Text(_clockLabel(minute), style: const TextStyle(fontSize: 11)),
      );
}
