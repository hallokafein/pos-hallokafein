# -*- coding: utf-8 -*-
"""Mengganti label aktivitas yang teknis menjadi kalimat kerja sehari-hari.

Dipakai untuk:
  - activity-hallo-kafein.drawio          (26 halaman laporan)
  - figures-bab4/*-aktivitas.drawio       (9 gambar Bab 4)
Layout, id, dan geometri tidak diubah; hanya teks di dalam kotak.
"""
import glob
import os
import re
import shutil
import tempfile
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
BAK = os.path.join(tempfile.gettempdir(), "kopi-activity-teks-lama")

# --------------------------------------------------------------- label kotak
MAP = {
    # UC1
    "Buka aplikasi": "Membuka aplikasi",
    "Tampilkan halaman masuk": "Menampilkan halaman masuk",
    "Isi email & kata sandi": "Mengisi email dan kata sandi",
    "Kirim POST /auth/login": "Mengirim email dan kata sandi",
    "Kredensial benar?": "Email dan kata sandi benar?",
    "Tampilkan pesan gagal masuk": "Menampilkan pesan gagal masuk",
    "Simpan token (14 hari)": "Menyimpan sesi masuk",
    "Muat katalog & antrean": "Memuat daftar menu dan antrean",
    "Memeriksa sesi tersimpan (GET /auth/session)": "Memeriksa sesi tersimpan",
    "Mencocokkan kata sandi (POST /auth/login)": "Mencocokkan email dan kata sandi",
    "Menyimpan token dan data pengguna pada secure storage": "Menyimpan sesi masuk",
    "Membuka menu Owner": "Membuka mode owner",
    "Mencocokkan PIN (POST /auth/owner-mode/unlock)": "Mencocokkan PIN",
    "Menandai mode Owner aktif (berakhir setelah 20 menit)": "Mengaktifkan mode owner selama 20 menit",
    # UC2
    "Buka tab Kasir": "Membuka halaman kasir",
    "Muat katalog dari server": "Memuat daftar menu dari server",
    "Server dapat dihubungi?": "Server terhubung?",
    "Pakai katalog cache lokal": "Memakai daftar menu tersimpan",
    "Tampilkan grid menu": "Menampilkan daftar menu",
    "Cari nama / filter kategori": "Mencari nama atau menyaring kategori",
    # UC3
    "Pilih menu": "Memilih menu",
    "Pilih ukuran (bila ada varian)": "Memilih ukuran (bila ada)",
    "Pilih tambahan wajib / opsional": "Memilih tambahan wajib atau pilihan",
    "Syarat tambahan terpenuhi?": "Tambahan wajib sudah dipilih?",
    "Nonaktifkan tombol Tambah": "Menonaktifkan tombol tambah",
    "Tekan Tambah": "Menekan tombol tambah",
    "Masukkan ke keranjang": "Memasukkan ke keranjang",
    "Memilih menu dan jumlah": "Memilih menu dan jumlah",
    "Menambahkan pilihan tambahan": "Menambahkan pilihan tambahan",
    # UC4
    "Buka keranjang": "Membuka keranjang",
    "Ubah jumlah atau hapus baris": "Mengubah jumlah atau menghapus baris",
    "Hitung ulang subtotal & total": "Menghitung ulang subtotal dan total",
    "Tampilkan total terbaru": "Menampilkan total terbaru",
    # UC5
    "Pilih metode bayar (tunai / QRIS)": "Memilih cara bayar (tunai atau QRIS)",
    "Isi nominal diterima (tunai)": "Mengisi uang yang diterima",
    "Nominal cukup?": "Uang yang diterima cukup?",
    "Tampilkan pesan nominal kurang": "Menampilkan pesan uang kurang",
    "Hitung ulang harga, diskon, pajak, pembulatan": "Menghitung ulang harga, diskon, dan pajak",
    "Reservasi stok bahan": "Menyiapkan stok bahan",
    "Tampilkan pesan stok kurang (409)": "Menampilkan pesan stok kurang",
    "Simpan order + reservasi (idempoten)": "Menyimpan pesanan dan pemakaian stok",
    "Tampilkan struk & kembalian": "Menampilkan struk dan kembalian",
    "Mengirim pesanan (POST /orders, kunci idempotensi)": "Mengirim pesanan ke server",
    # UC6
    "Buka tab Antrean": "Membuka halaman antrean",
    "Pilih pesanan berstatus PROCESSING": "Memilih pesanan yang sedang dibuat",
    "Tekan tombol Selesai": "Menekan tombol selesai",
    "Kirim PATCH /orders/:id/fulfillment": "Mengirim status pesanan selesai",
    "Konsumsi stok (SALE_CONSUMPTION)": "Mengurangi stok sesuai resep",
    "Perbarui daftar antrean": "Memperbarui daftar antrean",
    # UC7
    "Buka riwayat transaksi": "Membuka riwayat transaksi",
    "Pilih rentang tanggal": "Memilih rentang tanggal",
    "Ambil daftar pesanan": "Mengambil daftar pesanan",
    "Tampilkan daftar & ringkasan": "Menampilkan daftar dan ringkasan",
    "Buka detail pesanan": "Membuka rincian pesanan",
    # UC8
    "Tekan tombol mode owner": "Menekan tombol mode owner",
    "Masukkan PIN": "Memasukkan PIN",
    "Kirim POST /auth/owner-mode/unlock": "Mengirim PIN",
    "Tampilkan sisa percobaan": "Menampilkan sisa percobaan",
    "Set ownerModeExpiresAt (+20 menit)": "Mengaktifkan mode owner selama 20 menit",
    "Tampilkan tab owner": "Menampilkan halaman owner",
    "Perpanjang masa aktif tiap aktivitas": "Memperpanjang masa aktif setiap aktivitas",
    # UC9
    "Buka tab Menu": "Membuka halaman menu",
    "Tambah / ubah menu": "Menambah atau mengubah menu",
    "Periksa kode menu unik": "Memeriksa kode menu",
    "Kode tersedia?": "Kode menu belum dipakai?",
    "Tampilkan pesan kode sudah dipakai (409)": "Menampilkan pesan kode sudah dipakai",
    "Simpan menu & harga": "Menyimpan menu dan harga",
    "Catat riwayat harga": "Mencatat riwayat harga",
    "Perbarui katalog kasir": "Memperbarui daftar menu kasir",
    "Menyimpan menu (POST /menu)": "Menyimpan menu",
    "Menyimpan ketersediaan menu (PATCH /menu/:id/availability)": "Menyimpan ketersediaan menu",
    "Membuka daftar menu": "Membuka daftar menu",
    "Menampilkan daftar menu dan harga": "Menampilkan daftar menu dan harga",
    "Memilih menu yang diubah atau membuat menu baru": "Memilih menu atau membuat menu baru",
    "Mengisi nama, harga, dan deskripsi menu": "Mengisi nama, harga, dan keterangan menu",
    "Mengatur pilihan tambahan dan harganya": "Mengatur pilihan tambahan dan harganya",
    "Mengatur diskon menu": "Mengatur diskon menu",
    "Menandai menu tersedia atau habis": "Menandai menu tersedia atau habis",
    # UC10
    "Buka tab Tambahan": "Membuka halaman tambahan",
    "Buat / ubah grup tambahan": "Membuat atau mengubah grup tambahan",
    "Isi opsi & selisih harga": "Mengisi pilihan dan selisih harga",
    "Grup wajib punya opsi?": "Grup wajib sudah punya pilihan?",
    "Tampilkan pesan kesalahan validasi": "Menampilkan pesan kesalahan",
    "Tautkan grup ke menu": "Menautkan grup ke menu",
    "Simpan": "Menyimpan",
    # UC11
    "Buka tab Diskon": "Membuka halaman diskon",
    "Buat preset (persen / nominal)": "Membuat aturan diskon",
    "Pilih menu yang berlaku": "Memilih menu yang berlaku",
    "Atur masa berlaku": "Mengatur masa berlaku",
    "Masa berlaku valid?": "Masa berlaku sudah benar?",
    "Simpan preset": "Menyimpan aturan diskon",
    # UC12
    "Buka tab Bahan Baku": "Membuka halaman bahan baku",
    "Tambah / ubah bahan": "Menambah atau mengubah bahan",
    "Validasi nama, satuan, biaya": "Memeriksa nama, satuan, dan biaya",
    "Simpan bahan & stok minimum": "Menyimpan bahan dan stok minimum",
    "Tautkan ke resep yang memakai": "Menautkan ke resep yang memakai",
    "Hitung ulang HPP menu terkait": "Menghitung ulang biaya bahan menu",
    "Membuka daftar bahan baku": "Membuka daftar bahan baku",
    "Menampilkan daftar bahan dan stok": "Menampilkan daftar bahan dan stok",
    "Menambahkan bahan baru atau memperbarui data bahan": "Menambah atau mengubah data bahan",
    "Menyimpan bahan, satuan, harga beli, dan batas stok minimum": "Menyimpan bahan, satuan, dan batas stok",
    "Mencatat penerimaan bahan": "Mencatat penerimaan bahan",
    "Menambah stok dan mencatat mutasi masuk": "Menambah stok dan mencatat mutasi masuk",
    "Menghitung nilai persediaan rata-rata tertimbang": "Menghitung nilai persediaan",
    # UC13
    "Buka tab Resep & Menu": "Membuka halaman resep dan menu",
    "Tambah bahan & takaran": "Menambah bahan dan takaran",
    "Pakai varian ukuran?": "Ada varian ukuran?",
    "Tambah subresep bila ada": "Menambah subresep bila ada",
    "Hitung HPP dari biaya bahan": "Menghitung biaya bahan per porsi",
    "Bahan sudah terisi?": "Bahan sudah terisi?",
    "Tampilkan peringatan HPP 0": "Menampilkan peringatan biaya kosong",
    "Tentukan margin / harga jual": "Menentukan margin dan harga jual",
    "Simpan resep & harga": "Menyimpan resep dan harga",
    "Memilih menu yang akan diberi resep": "Memilih menu yang akan diberi resep",
    "Menambahkan bahan baku dan takaran per porsi": "Menambah bahan dan takaran per porsi",
    "Mengisi takaran untuk setiap ukuran sajian": "Mengisi takaran untuk setiap ukuran",
    "Menyimpan komposisi resep (POST /inventory/recipes)": "Menyimpan susunan resep",
    "Menghitung biaya bahan per porsi (harga rata-rata tertimbang)": "Menghitung biaya bahan per porsi",
    "Menghitung HPP per menu": "Menghitung biaya bahan per menu",
    "Menampilkan rekomendasi harga jual berdasarkan margin target": "Menampilkan saran harga jual",
    "Menetapkan harga jual": "Menetapkan harga jual",
    "Menyimpan harga jual menu": "Menyimpan harga jual menu",
    # UC14
    "Pilih bahan": "Memilih bahan",
    "Pilih aksi (terima / buka / buang paket)": "Memilih tindakan",
    "Isi jumlah, biaya, kedaluwarsa": "Mengisi jumlah, biaya, dan kedaluwarsa",
    "Jumlah melebihi sisa?": "Jumlah melebihi sisa paket?",
    "Simpan pergerakan stok": "Menyimpan perubahan stok",
    "Perbarui lot & sisa paket": "Memperbarui sisa paket",
    # UC15
    "Pilih bahan baku": "Memilih bahan baku",
    "Isi jumlah penyesuaian (+/-)": "Mengisi jumlah penyesuaian",
    "Isi alasan penyesuaian": "Mengisi alasan penyesuaian",
    "Validasi jumlah & alasan": "Memeriksa jumlah dan alasan",
    "Simpan StockMovement (ADJUSTMENT)": "Menyimpan penyesuaian stok",
    "Perbarui on_hand bahan": "Memperbarui stok bahan",
    "Hitung ulang HPP rata-rata": "Menghitung ulang biaya rata-rata",
    # UC16
    "Buka periode opname": "Membuka periode hitung stok",
    "Isi hitungan fisik per bahan": "Mengisi hitungan fisik setiap bahan",
    "Simpan draf & hitung selisih": "Menyimpan draf dan menghitung selisih",
    "Hitungan lengkap & stok konsisten?": "Hitungan lengkap dan stok sesuai?",
    "Tolak & minta periksa ulang": "Menolak dan meminta periksa ulang",
    "Setujui opname": "Menyetujui hitung stok",
    "Catat APPROVED + StocktakeEvent": "Mencatat persetujuan hitung stok",
    "Sesuaikan stok & nilai persediaan": "Menyesuaikan stok dan nilai persediaan",
    "Tampilkan ringkasan selisih": "Menampilkan ringkasan selisih",
    # UC17
    "Buka riwayat & pilih pesanan": "Membuka riwayat dan memilih pesanan",
    "Pilih Void (PROCESSING) / Refund (COMPLETED)": "Memilih pembatalan atau pengembalian dana",
    "Isi alasan (refund: nominal / baris)": "Mengisi alasan dan nominal",
    "Validasi status & sisa nominal": "Memeriksa status dan sisa nominal",
    "Tolak & tampilkan pesan kesalahan": "Menolak dan menampilkan pesan kesalahan",
    "Simpan OrderFinancialEvent": "Menyimpan catatan pembatalan",
    "Lepas reservasi (Void) / tanpa ubah stok (Refund)": "Melepas stok pesanan yang dibatalkan",
    # UC18
    "Buka tab Data outlet": "Membuka halaman data outlet",
    "Pilih ekspor atau impor": "Memilih ekspor atau impor",
    "Mode impor?": "Impor data?",
    "Unduh berkas .xlsx": "Mengunduh berkas Excel",
    "Pilih berkas & kirim pratinjau": "Memilih berkas dan mengirim pratinjau",
    "Tampilkan pesan format / versi": "Menampilkan pesan format atau versi",
    "Tampilkan ringkasan & peringatan": "Menampilkan ringkasan dan peringatan",
    "Konfirmasi impor": "Mengonfirmasi impor",
    "Ada konflik data?": "Ada data yang bentrok?",
    "Tampilkan daftar konflik": "Menampilkan daftar bentrok",
    "Terapkan data dalam transaksi": "Menerapkan data sekaligus",
    # UC19
    "Buka tab Penjualan": "Membuka halaman penjualan",
    "Pilih periode (maks 366 hari)": "Memilih periode",
    "Validasi rentang periode": "Memeriksa rentang periode",
    "Tampilkan pesan rentang tidak valid": "Menampilkan pesan rentang tidak valid",
    "Ambil ringkasan, tren, produk, transaksi": "Mengambil ringkasan, tren, dan transaksi",
    "Muat analisis owner (bila mode owner)": "Memuat analisis owner",
    "Tampilkan grafik & tabel": "Menampilkan grafik dan tabel",
    "Ekspor CSV (opsional)": "Mengekspor CSV bila perlu",
    "Membuka menu laporan": "Membuka halaman laporan",
    "Memilih rentang tanggal": "Memilih rentang tanggal",
    "Mengambil pesanan yang sudah dibayar": "Mengambil pesanan yang sudah dibayar",
    "Mengelompokkan laporan harian dan bulanan": "Mengelompokkan laporan harian dan bulanan",
    "Menghitung jumlah transaksi, omzet, dan menu terjual": "Menghitung transaksi, omzet, dan menu terjual",
    "Menghitung kontribusi tiap menu": "Menghitung kontribusi tiap menu",
    "Menampilkan laporan penjualan": "Menampilkan laporan penjualan",
    # UC20
    "Muat saran belanja & kesegaran": "Memuat saran belanja dan kesegaran bahan",
    "Tampilkan penjelasan data kurang": "Menampilkan penjelasan data kurang",
    "Urutkan bahan di bawah stok minimum": "Mengurutkan bahan di bawah stok minimum",
    "Tandai bahan mendekati kedaluwarsa": "Menandai bahan mendekati kedaluwarsa",
    "Tampilkan daftar saran": "Menampilkan daftar saran",
    # UC21
    "Buka tab Prediksi": "Membuka halaman prediksi",
    "Pilih bahan / menu": "Memilih bahan atau menu",
    "Minta prakiraan ke API": "Meminta prakiraan ke server",
    "Layanan ML hidup?": "Layanan prediksi tersedia?",
    "Tampilkan pesan 503": "Menampilkan pesan layanan tidak tersedia",
    "Tampilkan grafik & metrik": "Menampilkan grafik dan penilaian",
    # UC22
    "Panggil GET /auth/staff": "Membuka daftar akun staf",
    "Kirim data akun Barista (POST)": "Mengirim data akun barista",
    "Email sudah dipakai?": "Email sudah terdaftar?",
    "Tampilkan pesan 409": "Menampilkan pesan email sudah dipakai",
    "Akun Barista aktif": "Mengaktifkan akun barista",
    "PATCH /auth/staff/:id untuk menonaktifkan": "Menonaktifkan akun staf",
    "Target staf aktif?": "Staf masih aktif?",
    "Tampilkan pesan 404": "Menampilkan pesan staf tidak ditemukan",
    "Cabut sesi staf": "Mengakhiri sesi staf",
    # UC23
    "Pilih jenis data": "Memilih jenis data",
    "Isi formulir": "Mengisi formulir",
    "Simpan data perencanaan": "Menyimpan data perencanaan",
    # UC24
    "Penjadwal 30 menit berjalan": "Menjalankan penjadwal setiap 30 menit",
    "Ambil advisory lock": "Mengunci proses agar tidak ganda",
    "Lock didapat?": "Kunci didapat?",
    "Lewati putaran ini": "Melewati putaran ini",
    "Baca watermark per outlet": "Membaca penanda data terakhir",
    "Ambil transaksi sejak watermark dikurangi 48 jam": "Mengambil transaksi baru sejak penanda",
    "Upsert dimensi & fakta": "Memperbarui tabel ringkasan",
    "Simpan watermark baru": "Menyimpan penanda baru",
    "Lepas lock": "Melepas kunci",
    "Menjalankan ETL setiap 30 menit": "Menyalin data transaksi setiap 30 menit",
    "Memindahkan data transaksi ke skema analitik": "Memindahkan data ke tabel ringkasan",
    "Menghitung omzet, transaksi, menu terlaris, dan konsumsi bahan": "Menghitung omzet, transaksi, dan menu terlaris",
    "Membuka dashboard": "Membuka dashboard",
    "Memilih periode": "Memilih periode",
    "Mengambil data analitik teragregasi": "Mengambil ringkasan penjualan",
    "Menampilkan indikator dashboard": "Menampilkan indikator dashboard",
    # UC25
    "API menerima permintaan prediksi": "Menerima permintaan prediksi",
    "Susun deret harian dari analytics": "Menyusun data harian dari tabel ringkasan",
    "Kembalikan 400 data belum cukup": "Mengembalikan pesan data belum cukup",
    "POST /evaluate ke layanan ML": "Meminta perhitungan ke layanan prediksi",
    "Hitung prediksi + MAE/RMSE/MAPE": "Menghitung perkiraan dan tingkat kesalahan",
    "Layanan prediksi": "Menjalankan layanan prediksi",
    "Mengirim permintaan perkiraan": "Mengirim permintaan perkiraan",
    "Memperkirakan permintaan 14 hari ke depan": "Memperkirakan permintaan 14 hari ke depan",
    "Menampilkan HTTP 503": "Menampilkan pesan layanan tidak tersedia",
    "Menghitung saran pengadaan (lead time 7, konsumsi 28, target 30 hari)": "Menghitung saran pembelian",
    "Membandingkan posisi stok dengan ROP": "Membandingkan stok dengan batas aman",
    "Menampilkan prediksi dan saran pengadaan": "Menampilkan prediksi dan saran pembelian",
    # UC26
    "Aplikasi meminta /health": "Meminta status layanan",
    "API cek koneksi basis data": "Memeriksa koneksi basis data",
    "Basis data terjangkau?": "Basis data terhubung?",
    "Tampilkan layar kunci koneksi": "Menampilkan layar kunci koneksi",
    "Kembalikan status 200": "Mengembalikan status siap",
}

# --------------------------------------------------------------- catatan
NOTE_MAP = {
    "Catatan: Kata sandi salah: server membalas 401 dan aplikasi menampilkan pesan gagal masuk.":
        "Catatan: Bila kata sandi salah, server menolak dan aplikasi menampilkan pesan gagal masuk.",
    "Catatan: Server tidak terjangkau: katalog dibaca dari cache Drift dan diberi penanda offline.":
        "Catatan: Bila server tidak terjangkau, daftar menu dibaca dari penyimpanan lokal dan diberi penanda offline.",
    "Catatan: Stok kurang: server membalas 409, keranjang dipertahankan. Timeout: pengguna diarahkan cek riwayat.":
        "Catatan: Bila stok kurang, server menolak dan keranjang dipertahankan. Bila waktu habis, pengguna diarahkan memeriksa riwayat.",
    "Catatan: Gagal kirim: status tetap PROCESSING dan tombol Selesai dapat ditekan ulang.":
        "Catatan: Bila pengiriman gagal, pesanan tetap berstatus sedang dibuat dan tombol selesai dapat ditekan ulang.",
    "Catatan: PIN salah: 401 dengan sisa percobaan; percobaan berlebih: 429. Mode owner berakhir setelah 20 menit idle.":
        "Catatan: PIN salah menampilkan sisa percobaan; percobaan berlebih ditolak. Mode owner berakhir setelah 20 menit tanpa aktivitas.",
    "Catatan: Kode menu duplikat: 409 dan perubahan dibatalkan. Menu juga bisa ditutup sementara lewat PATCH /menu/:id/availability.":
        "Catatan: Bila kode menu sudah dipakai, perubahan dibatalkan. Menu juga dapat ditutup sementara.",
    "Catatan: Bahan kosong: HPP 0 dan aplikasi menampilkan peringatan sebelum harga disimpan.":
        "Catatan: Bila bahan kosong, biaya bahan menjadi nol dan aplikasi menampilkan peringatan sebelum harga disimpan.",
    "Catatan: Nominal refund melebihi total: validasi menolak. Laporan menyesuaikan setelah ETL berjalan.":
        "Catatan: Bila nominal pengembalian melebihi total, permintaan ditolak. Laporan menyesuaikan setelah penyalinan data berjalan.",
    "Catatan: Layanan ML mati: 503 dengan pesan. Riwayat kurang dari 28 hari: 400 data belum cukup.":
        "Catatan: Bila layanan prediksi mati, aplikasi menampilkan pesan. Bila riwayat kurang dari 28 hari, aplikasi menampilkan pesan data belum cukup.",
    "Catatan: Dijalankan lewat klien API/CLI, bukan layar aplikasi. Email duplikat: 409; target bukan Barista aktif: 404.":
        "Catatan: Dijalankan lewat alat bantu admin, bukan layar aplikasi. Email yang sudah terdaftar ditolak; staf yang tidak aktif tidak ditemukan.",
    "Catatan: Jenis data: purchase order, hari libur, biaya operasional, dan penutupan menu sementara.":
        "Catatan: Jenis data: rencana pembelian, hari libur, biaya operasional, dan penutupan menu sementara.",
    "Catatan: Lock tidak didapat: putaran dilewati. Gagal di tengah: log dicatat dan watermark tidak maju.":
        "Catatan: Bila kunci tidak didapat, putaran dilewati. Bila gagal di tengah, kejadian dicatat dan penanda tidak maju.",
    "Catatan: Layanan ML mati: API mengembalikan 503 dan fitur prediksi di UI menampilkan pesan.":
        "Catatan: Bila layanan prediksi mati, aplikasi menampilkan pesan tanpa angka perkiraan.",
}

VERB_PREFIX = ("Me", "Ber", "Di", "Ter")
KEEP_EXACT = {"Barista", "Sistem", "Owner", "Penjadwal 30 menit"}


def norm(s):
    s = re.sub(r"\s*<br\s*/?>\s*", " ", s or "")
    return " ".join(s.split())


def process(path):
    tree = ET.parse(path)
    root = tree.getroot()
    changed, unmapped, notverb = 0, [], []
    for d in root.findall("diagram"):
        for c in d.findall(".//mxCell"):
            if c.get("vertex") != "1":
                continue
            raw = c.get("value") or ""
            key = norm(raw)
            if not key:
                continue
            if key.startswith("Diagram Aktivitas") or key.startswith("bulat hitam"):
                continue
            if key in KEEP_EXACT:
                continue
            if key in NOTE_MAP:
                c.set("value", NOTE_MAP[key]); changed += 1; continue
            if key in MAP:
                c.set("value", MAP[key]); changed += 1; continue
            if key.startswith("Catatan"):
                notverb.append((d.get("name"), key))
            elif key.endswith("?"):
                pass      # keputusan tetap berbentuk pertanyaan
            elif not key.startswith(VERB_PREFIX):
                notverb.append((d.get("name"), key))
            elif re.match(r"^(Me\w+nya|Membuka|Memakai)\b", key) is None and "<b>" in raw:
                pass
    os.makedirs(BAK, exist_ok=True)
    shutil.copy2(path, os.path.join(BAK, os.path.basename(path)))
    tree.write(path, encoding="utf-8", xml_declaration=True)
    print("%-42s diganti %3d  belum terbaca %d" % (os.path.basename(path), changed, len(notverb)))
    for name, txt in notverb:
        print("     [%s] %s" % (name, txt))


files = [os.path.join(HERE, "activity-hallo-kafein.drawio")]
files += sorted(glob.glob(os.path.join(HERE, "figures-bab4", "*-aktivitas.drawio")))
for f in files:
    process(f)
print("cadangan teks lama:", BAK)
