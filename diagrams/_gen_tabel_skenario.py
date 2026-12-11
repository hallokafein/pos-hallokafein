# -*- coding: utf-8 -*-
"""Tabel penjelasan aktor + tabel penjelasan setiap use case (docx + markdown).

Sumber: diagram use case pada laporan (8 use case + Login + Mode Owner),
Apps/ARCHITECTURE-UML.md bagian 8.1/17, dan apps/api/src/auth/owner.guard.ts.
"""
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent.parent / "Laporan"))
import bab4_docx_lib as lib  # noqa: E402

INTRO = (
    "Gambar 4.3 memuat delapan use case yang dijalankan oleh dua aktor, ditambah Login "
    "dan Mode Owner sebagai use case pendukung. Tabel 4.x menjelaskan siapa aktornya, "
    "sedangkan Tabel 4.y menjelaskan maksud setiap use case beserta skenario yang "
    "dijalankan."
)

# ---------------------------------------------------------------- tabel aktor
AKTOR_HEAD = ["Aktor", "Deskripsi", "Cara masuk", "Use case yang dilayani", "Batasan"]
AKTOR_W = [2.2, 4.6, 3.0, 3.0, 3.1]
AKTOR_ROWS = [
    ("Barista",
     "Karyawan yang melayani pesanan pada jam operasional kedai. Bekerja dengan ritme "
     "cepat sehingga membutuhkan layar kasir yang sederhana dan responsif.",
     "Login dengan email dan kata sandi.",
     "UC-01 transaksi kasir, UC-04 laporan penjualan dasar, UC-08 login.",
     "Tidak dapat membuka fitur pengelolaan; permintaan ke endpoint pengelolaan "
     "ditolak 403."),
    ("Owner",
     "Pemilik atau pengelola kedai. Tidak selalu berada di kedai, sehingga membutuhkan "
     "akses data penjualan, persediaan, dan perencanaan pengadaan dari mana saja.",
     "Login, lalu membuka mode Owner dengan PIN; berlaku 20 menit dan dapat dikunci "
     "manual.",
     "Seluruh use case Barista ditambah UC-02, UC-03, UC-05, UC-06, UC-07, dan UC-09.",
     "Tindakan sensitif (harga, resep, stok, void/refund, prediksi) hanya terbuka saat "
     "mode Owner aktif."),
]

# ---------------------------------------------------------------- tabel use case
UC_HEAD = ["Kode", "Use case", "Aktor", "Penjelasan", "Skenario normal",
           "Skenario alternatif"]
UC_W = [1.2, 2.6, 1.7, 4.1, 4.3, 2.0]

UC_ROWS = [
    ("UC-01", "Melakukan transaksi kasir", "Barista, Owner",
     "Mengubah pesanan pelanggan menjadi transaksi yang memotong stok sesuai resep dan "
     "menambah antrean produksi.",
     "Pilih menu, ukuran, dan tambahan → keranjang → Checkout → pilih Tunai atau QRIS. "
     "Server menghitung ulang harga, diskon, dan PPN 11%, memotong stok, lalu menyimpan "
     "pesanan. Hasil: pesanan PAID, nomor antrean tampil, stok dan kartu stok berkurang.",
     "Stok tidak cukup: 409 dan pesanan tidak disimpan. Koneksi putus: pesanan masuk "
     "antrean lokal dan dikirim ulang."),

    ("UC-02", "Menambahkan bahan baku, modifier dan diskon", "Owner",
     "Menyiapkan data katalog dan persediaan yang menjadi dasar harga serta pilihan "
     "pada layar kasir.",
     "Mode Owner aktif → tambah bahan (satuan, biaya, stok minimum) → buat grup "
     "modifier dan opsi → tetapkan preset diskon pada menu. Hasil: katalog dan harga "
     "dasar transaksi berikutnya mengikuti data baru.",
     "Nama atau kode duplikat: 409. Tanpa mode Owner: 403."),

    ("UC-03", "Membuat resep", "Owner",
     "Menghubungkan menu dengan bahan baku sehingga HPP dan saran harga jual dapat "
     "dihitung.",
     "Mode Owner aktif → pilih menu → isi bahan dan takaran per porsi → varian ukuran "
     "dan subresep. Sistem menghitung HPP rata-rata tertimbang dan menampilkan saran "
     "harga jual. Hasil: resep tersimpan sebagai versi baru; transaksi lama tidak "
     "berubah.",
     "Bahan belum terdaftar: HPP 0 dan muncul peringatan."),

    ("UC-04", "Melihat laporan", "Barista (dasar), Owner (lengkap)",
     "Menyajikan rekapitulasi penjualan per periode sebagai dasar evaluasi kinerja "
     "kedai.",
     "Pilih rentang tanggal → sistem menampilkan jumlah transaksi, omzet, menu terjual, "
     "dan kontribusi tiap menu; hasil dapat diekspor CSV. Hasil: laporan tampil sesuai "
     "periode.",
     "Rentang lebih dari 366 hari ditolak. Data analitik tertinggal maksimal satu "
     "siklus ETL."),

    ("UC-05", "Melakukan refund / void", "Owner",
     "Membatalkan atau mengembalikan dana pesanan tanpa menghapus riwayat transaksi.",
     "Mode Owner aktif → buka detail pesanan → isi alasan (dan nominal bila refund "
     "sebagian) → konfirmasi. Sistem mencatat peristiwa keuangan dan mengubah status "
     "pesanan. Hasil: omzet dan laporan menyesuaikan.",
     "Nominal refund melebihi total pesanan ditolak validasi. Tanpa mode Owner: 403."),

    ("UC-06", "Melihat prediksi penggunaan bahan baku", "Owner",
     "Memperkirakan pemakaian bahan 14 hari ke depan, lalu menerjemahkannya menjadi "
     "status pemesanan ulang dan saran pengadaan.",
     "Mode Owner aktif, riwayat minimal 28 hari, layanan prediksi hidup → pilih bahan "
     "atau menu. API meneruskan deret data ke layanan prediksi. Hasil: ramalan 14 hari, "
     "metrik evaluasi, status REORDER/URGENT, dan saran pengadaan sampai target 30 hari.",
     "Riwayat kurang dari 28 hari: 400 dengan pesan data kurang. Layanan prediksi mati: "
     "503 tanpa angka perkiraan."),

    ("UC-07", "Melihat dashboard", "Owner",
     "Menampilkan indikator kinerja kedai dari gudang data analitik, bukan dari tabel "
     "transaksi.",
     "Pilih periode → dashboard membaca skema analytics hasil ETL dan menampilkan omzet, "
     "jumlah transaksi, rata-rata nilai transaksi, menu terlaris, dan konsumsi bahan. "
     "Hasil: ringkasan periode tampil.",
     "ETL belum berjalan: indikator kosong dengan keterangan. Angka tertinggal paling "
     "lama 30 menit."),

    ("UC-08", "Login", "Barista, Owner",
     "Memverifikasi identitas pengguna dan membuka sesi; menjadi syarat seluruh use "
     "case lain (include).",
     "Isi email dan kata sandi → server memverifikasi dan membuat sesi 14 hari → token "
     "disimpan di secure storage. Saat aplikasi dibuka, sesi tersimpan diperiksa lebih "
     "dahulu. Hasil: layar kasir terbuka.",
     "Salah kata sandi lima kali dalam 15 menit: 429. Sesi kedaluwarsa: kembali ke layar "
     "masuk."),

    ("UC-09", "Mode owner", "Owner",
     "Membuka hak pengelolaan untuk sementara melalui PIN agar tindakan sensitif tetap "
     "terkendali (extend dari Login).",
     "Buka menu Owner → masukkan PIN → server menandai mode Owner aktif 20 menit. Status "
     "ini menjadi syarat UC-02, UC-03, UC-05, dan UC-06. Hasil: fitur pengelolaan "
     "terbuka sampai dikunci manual atau waktu habis.",
     "PIN salah: 401 dengan sisa percobaan. Tidak ada aktivitas 20 menit: terkunci "
     "otomatis."),
]

CATATAN = (
    "Catatan: pada kode, fitur pengelolaan dijaga OwnerGuard sehingga hanya terbuka saat "
    "mode Owner aktif. Bila garis aktor Barista pada Gambar 4.3 tetap dipertahankan, "
    "garis itu perlu dihapus atau diberi keterangan bahwa aksesnya melalui mode Owner "
    "agar diagram dan tabel tidak bertentangan. Proses otomatis di luar diagram (ETL 30 "
    "menit dan layanan prediksi) tidak digambar sebagai aktor karena berjalan tanpa "
    "interaksi pengguna."
)


def build_docx(path):
    doc = lib.new_document()
    lib.body(doc, INTRO)
    lib.spacer(doc)
    lib.table(doc, "Tabel 4.x Aktor Aplikasi Hallo.Kafein",
              AKTOR_HEAD, AKTOR_ROWS, AKTOR_W, size=9)
    lib.spacer(doc)
    lib.table(doc, "Tabel 4.y Penjelasan Use Case Aplikasi Hallo.Kafein",
              UC_HEAD, UC_ROWS, UC_W, size=9)
    lib.spacer(doc)
    lib.body(doc, CATATAN)
    doc.save(path)


def build_md(path):
    out = ["# Aktor dan Use Case Aplikasi Hallo.Kafein", "", INTRO, "",
           "## Tabel 4.x Aktor Aplikasi Hallo.Kafein", "",
           "| " + " | ".join(AKTOR_HEAD) + " |",
           "|" + "|".join(["---"] * len(AKTOR_HEAD)) + "|"]
    for r in AKTOR_ROWS:
        out.append("| " + " | ".join(c.replace("|", "/") for c in r) + " |")
    out += ["", "## Tabel 4.y Penjelasan Use Case Aplikasi Hallo.Kafein", "",
            "| " + " | ".join(UC_HEAD) + " |",
            "|" + "|".join(["---"] * len(UC_HEAD)) + "|"]
    for r in UC_ROWS:
        out.append("| " + " | ".join(c.replace("|", "/") for c in r) + " |")
    out += ["", CATATAN, ""]
    path.write_text("\n".join(out), encoding="utf-8")


docx_path = HERE / "TABEL-AKTOR-DAN-USE-CASE.docx"
build_docx(str(docx_path))
build_md(HERE / "TABEL-AKTOR-DAN-USE-CASE.md")

# verifikasi
from docx import Document  # noqa: E402

d = Document(str(docx_path))
print("jumlah tabel:", len(d.tables))
for i, t in enumerate(d.tables):
    ws = [c.width.cm for c in t.rows[0].cells]
    empty = sum(1 for row in t.rows for c in row.cells if not c.text.strip())
    print(" tabel %d: %d baris x %d kolom | lebar %.1f cm | sel kosong %d"
          % (i + 1, len(t.rows), len(t.columns), sum(ws), empty))
for p in d.paragraphs:
    if p.text.strip():
        print("  p:", p.text[:60])
