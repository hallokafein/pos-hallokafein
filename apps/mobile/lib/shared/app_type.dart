import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Skala huruf untuk laporan dan dashboard: empat ukuran saja.
///
/// 11 px untuk keterangan, 12 px untuk label dan isi, 24/32 px untuk angka
/// utama. Ukuran kecil tidak dipakai lagi supaya teks tetap terbaca di layar
/// ponsel dan di bawah cahaya terang.
abstract final class AppType {
  /// Label bagian di atas judul, misalnya `RINGKASAN · HARI INI`.
  static const sectionLabel = TextStyle(
    fontSize: 11,
    height: 1.3,
    letterSpacing: .9,
    fontWeight: FontWeight.w800,
    color: AppPalette.inkFaint,
  );

  /// Judul halaman.
  static const screenTitle = TextStyle(
    fontSize: 24,
    height: 1.15,
    fontWeight: FontWeight.w800,
    letterSpacing: -.6,
    color: AppPalette.ink,
  );

  /// Judul bagian di dalam tab laporan, misalnya `Stok bahan baku`.
  static const sectionTitle = TextStyle(
    fontSize: 14,
    height: 1.25,
    fontWeight: FontWeight.w800,
    letterSpacing: -.2,
    color: AppPalette.ink,
  );

  /// Judul kartu.
  static const cardTitle = TextStyle(
    fontSize: 12,
    height: 1.3,
    fontWeight: FontWeight.w800,
    color: AppPalette.inkSoft,
  );

  /// Keterangan kecil: pembanding, satuan, ringkasan.
  static const meta = TextStyle(
    fontSize: 11,
    height: 1.35,
    color: AppPalette.inkSoft,
  );

  /// Isi baris, nama bahan, teks perhatian.
  static const body = TextStyle(
    fontSize: 12,
    height: 1.4,
    color: AppPalette.ink,
  );

  /// Teks keadaan kosong.
  static const empty = TextStyle(
    fontSize: 12,
    height: 1.4,
    color: AppPalette.inkFaint,
  );

  /// Angka utama kartu. Warna diisi pemanggil karena nilai kosong memakai abu.
  static TextStyle value(bool compact) => TextStyle(
        fontFamily: 'Roboto',
        fontSize: compact ? 24 : 32,
        fontWeight: FontWeight.w700,
        letterSpacing: compact ? -.7 : -1.1,
        height: 1.08,
        color: AppPalette.roastDeep,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
}
