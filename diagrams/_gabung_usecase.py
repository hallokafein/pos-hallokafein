"""Buat diagram aktivitas dan diagram urutan lampiran: satu halaman per alur.

Sumber isi: 26 alur pada activity-hallo-kafein.drawio dan
sequence-hallo-kafein.drawio. Langkah kecil digabung per layar agar diagram
muat satu halaman A4 dan teksnya terbaca.

Keluaran: export-hd/usecase-aktivitas-01..14.png dan
export-hd/usecase-urutan-01..14.png

Usage: python _gabung_usecase.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

from _drawio import ekspor, garis, halaman, taruh

BASE = Path(__file__).resolve().parent
OUT = BASE / "export-hd"
SCALE = 3

FONT = "Helvetica"

# ---------------------------------------------------------------- activity --
# Setiap butir: (lane, jenis, teks) atau (lane, jenis, teks, kolom).
# lane 0 = pengguna, lane 1 = sistem. jenis: start, action, decision, alt, end.
# kolom 0 = kolom pertama. Butir keempat dipakai bila satu use case memuat
# beberapa alur, agar halaman tidak terlalu tinggi dan teks tetap terbaca.
ACTIVITY = [
    (
        "Login",
        [
            (0, "start", ""),
            (0, "action", "Membuka aplikasi"),
            (0, "action", "Mengisi email dan kata sandi"),
            (1, "decision", "Sesi tersimpan masih valid?"),
            (1, "action", "Memuat daftar menu dan antrean"),
            (1, "end", ""),
            (1, "action", "Mengirim email dan kata sandi"),
            (1, "decision", "Email dan kata sandi benar?"),
            (1, "alt", "Menampilkan pesan gagal masuk"),
            (1, "end", ""),
            (1, "action", "Menyimpan sesi masuk"),
            (1, "end", ""),
        ],
        [
            (0, 1, ""),
            (1, 2, ""),
            (2, 3, ""),
            (3, 4, "ya"),
            (4, 5, ""),
            (3, 6, "tidak"),
            (6, 7, ""),
            (7, 10, "ya"),
            (10, 11, ""),
            (7, 8, "tidak"),
            (8, 9, ""),
        ],
    ),
    (
        "Mode Owner",
        [
            (0, "start", ""),
            (0, "action", "Menekan tombol mode owner"),
            (0, "action", "Memasukkan PIN"),
            (1, "decision", "PIN benar?"),
            (1, "action", "Mengaktifkan mode owner selama 20 menit"),
            (1, "action", "Memperpanjang masa aktif setiap aktivitas"),
            (1, "end", ""),
            (1, "alt", "Menampilkan sisa percobaan"),
            (1, "end", ""),
        ],
        [
            (0, 1, ""),
            (1, 2, ""),
            (2, 3, ""),
            (3, 4, "ya"),
            (4, 5, ""),
            (5, 6, ""),
            (3, 7, "tidak"),
            (7, 8, ""),
        ],
    ),
    (
        "Melakukan Transaksi Kasir",
        [
            (0, "start", ""),
            (0, "action", "Membuka halaman kasir"),
            (1, "action", "Memuat daftar menu dari server"),
            (0, "action", "Memilih menu, ukuran, dan pilihan tambahan"),
            (0, "action", "Mengatur jumlah pada keranjang"),
            (0, "action", "Memilih cara bayar dan mengisi uang"),
            (1, "decision", "Uang dan stok cukup?"),
            (1, "alt", "Menampilkan pesan uang atau stok kurang"),
            (1, "end", ""),
            (1, "action", "Menyimpan pesanan dan mereservasi stok"),
            (1, "action", "Menampilkan struk dan kembalian"),
            (0, "action", "Menandai pesanan selesai pada antrean"),
            (1, "end", ""),
            # Alur melihat riwayat pesanan, diletakkan pada kolom kedua.
            (0, "start", "", 1),
            (0, "action", "Membuka riwayat pesanan dan memilih rentang tanggal", 1),
            (1, "action", "Mengambil daftar pesanan", 1),
            (1, "decision", "Ada transaksi?", 1),
            (1, "alt", "Menampilkan daftar kosong", 1),
            (1, "end", "", 1),
            (1, "action", "Menampilkan daftar dan ringkasan pesanan", 1),
            (0, "action", "Membuka rincian pesanan", 1),
            (1, "end", "", 1),
        ],
        [
            (0, 1, ""),
            (1, 2, ""),
            (2, 3, ""),
            (3, 4, ""),
            (4, 5, ""),
            (5, 6, ""),
            (6, 7, "tidak"),
            (7, 8, ""),
            (6, 9, "ya"),
            (9, 10, ""),
            (10, 11, ""),
            (11, 12, ""),
            (13, 14, ""),
            (14, 15, ""),
            (15, 16, ""),
            (16, 19, "ya"),
            (19, 20, ""),
            (20, 21, ""),
            (16, 17, "tidak"),
            (17, 18, ""),
        ],
    ),
    (
        "Menambahkan Bahan Baku, Modifier, dan Diskon",
        [
            (0, "start", ""),
            (0, "action", "Membuka halaman pengelolaan menu dan bahan"),
            (0, "action", "Mengisi data menu, tambahan, diskon, atau bahan"),
            (1, "decision", "Data valid?"),
            (1, "action", "Menyimpan data dan riwayat harga"),
            (1, "action", "Memperbarui stok, resep, dan daftar menu kasir"),
            (1, "end", ""),
            (1, "alt", "Menampilkan pesan kesalahan"),
            (1, "end", ""),
            # Alur menerima dan membuka paket bahan, kolom kedua.
            (0, "start", "", 1),
            (0, "action", "Membuka bahan baku, memilih bahan dan tindakan paket", 1),
            (0, "action", "Mengisi jumlah, biaya, dan tanggal kedaluwarsa", 1),
            (1, "decision", "Jumlah melebihi sisa paket?", 1),
            (1, "action", "Menyimpan paket dan memperbarui sisa paket", 1),
            (1, "end", "", 1),
            (1, "alt", "Menolak dan menampilkan pesan kesalahan", 1),
            (1, "end", "", 1),
            # Alur menyesuaikan stok, tetap pada kolom kedua.
            (0, "start", "", 1),
            (0, "action", "Memilih bahan dan mengisi jumlah penyesuaian", 1),
            (0, "action", "Mengisi alasan penyesuaian", 1),
            (1, "decision", "Jumlah dan alasan valid?", 1),
            (1, "action", "Menyimpan penyesuaian stok", 1),
            (1, "action", "Menghitung ulang biaya rata-rata", 1),
            (1, "end", "", 1),
            (1, "alt", "Menolak dan menampilkan pesan kesalahan", 1),
            (1, "end", "", 1),
        ],
        [
            (0, 1, ""),
            (1, 2, ""),
            (2, 3, ""),
            (3, 4, "ya"),
            (4, 5, ""),
            (5, 6, ""),
            (3, 7, "tidak"),
            (7, 8, ""),
            (9, 10, ""),
            (10, 11, ""),
            (11, 12, ""),
            (12, 13, "ya"),
            (13, 14, ""),
            (12, 15, "tidak"),
            (15, 16, ""),
            (17, 18, ""),
            (18, 19, ""),
            (19, 20, ""),
            (20, 21, "ya"),
            (21, 22, ""),
            (22, 23, ""),
            (20, 24, "tidak"),
            (24, 25, ""),
        ],
    ),
    (
        "Membuat Resep",
        [
            (0, "start", ""),
            (0, "action", "Membuka halaman resep dan menu"),
            (0, "action", "Memilih menu dan menambah bahan beserta takaran"),
            (1, "decision", "Bahan sudah terisi?"),
            (1, "alt", "Menampilkan peringatan biaya kosong"),
            (1, "action", "Menghitung biaya bahan per porsi"),
            (0, "action", "Menentukan margin dan harga jual"),
            (1, "action", "Menyimpan resep dan harga"),
            (1, "end", ""),
        ],
        [
            (0, 1, ""),
            (1, 2, ""),
            (2, 3, ""),
            (3, 4, "tidak"),
            (4, 2, ""),
            (3, 5, "ya"),
            (5, 6, ""),
            (6, 7, ""),
            (7, 8, ""),
        ],
    ),
    (
        "Melihat Laporan",
        [
            (0, "start", ""),
            (0, "action", "Membuka halaman penjualan"),
            (0, "action", "Memilih periode"),
            (1, "decision", "Periode valid?"),
            (1, "alt", "Menampilkan pesan rentang tidak valid"),
            (1, "action", "Mengambil ringkasan, tren, dan transaksi"),
            (1, "action", "Menampilkan grafik dan tabel"),
            (0, "action", "Mengekspor CSV bila perlu"),
            (1, "end", ""),
        ],
        [
            (0, 1, ""),
            (1, 2, ""),
            (2, 3, ""),
            (3, 4, "tidak"),
            (4, 2, ""),
            (3, 5, "ya"),
            (5, 6, ""),
            (6, 7, ""),
            (7, 8, ""),
        ],
    ),
    (
        "Melakukan Refund dan Void",
        [
            (0, "start", ""),
            (0, "action", "Membuka riwayat dan memilih pesanan"),
            (0, "action", "Memilih pembatalan atau pengembalian dana"),
            (0, "action", "Mengisi alasan dan nominal"),
            (1, "decision", "Data valid?"),
            (1, "alt", "Menolak dan menampilkan pesan kesalahan"),
            (1, "end", ""),
            (1, "action", "Menyimpan catatan pembatalan"),
            (1, "action", "Melepas stok pesanan"),
            (1, "end", ""),
        ],
        [
            (0, 1, ""),
            (1, 2, ""),
            (2, 3, ""),
            (3, 4, ""),
            (4, 5, "tidak"),
            (5, 6, ""),
            (4, 7, "ya"),
            (7, 8, ""),
            (8, 9, ""),
        ],
    ),
    (
        "Melihat Prediksi Penggunaan Bahan Baku",
        [
            (0, "start", ""),
            (0, "action", "Membuka halaman prediksi"),
            (0, "action", "Memilih bahan atau menu"),
            (1, "action", "Menyusun data harian dari tabel ringkasan"),
            (1, "decision", "Riwayat cukup 28 hari?"),
            (1, "alt", "Menampilkan penjelasan data kurang"),
            (1, "end", ""),
            (1, "action", "Menghitung perkiraan pada layanan prediksi"),
            (1, "action", "Menampilkan grafik dan penilaian"),
            (1, "end", ""),
        ],
        [
            (0, 1, ""),
            (1, 2, ""),
            (2, 3, ""),
            (3, 4, ""),
            (4, 5, "tidak"),
            (5, 6, ""),
            (4, 7, "ya"),
            (7, 8, ""),
            (8, 9, ""),
        ],
    ),
    (
        "Melihat Dashboard",
        [
            (1, "start", ""),
            (1, "action", "Menjalankan ETL setiap 30 menit"),
            (1, "decision", "Kunci proses didapat?"),
            (1, "alt", "Melewati putaran ini"),
            (1, "end", ""),
            (1, "action", "Mengambil transaksi baru dan memperbarui tabel ringkasan"),
            (1, "action", "Menyimpan penanda data dan melepas kunci"),
            (0, "action", "Membuka dashboard dan memilih periode"),
            (1, "action", "Menampilkan indikator dan kesegaran data"),
            (1, "end", ""),
        ],
        [
            (0, 1, ""),
            (1, 2, ""),
            (2, 3, "tidak"),
            (3, 4, ""),
            (2, 5, "ya"),
            (5, 6, ""),
            (6, 7, ""),
            (7, 8, ""),
            (8, 9, ""),
        ],
    ),
]

# ---------------------------------------------------------------- sequence --
# (lifelines, messages). Pesan: (dari, ke, teks, balasan?)
SEQUENCE = [
    (
        "Login",
        ["Barista", "AuthScreen", "PosApiClient", "AuthController", "AuthService", "PostgreSQL"],
        [
            (0, 1, "Isi email dan kata sandi", False),
            (1, 2, "login(email, password)", False),
            (2, 3, "POST /auth/login", False),
            (3, 4, "login(dto)", False),
            (4, 5, "cari pengguna berdasarkan email", False),
            (5, 4, "pengguna + passwordHash", True),
            (4, 5, "buat sesi 14 hari", False),
            (3, 2, "200 token + peran", True),
            (1, 0, "token disimpan, menu dimuat", True),
        ],
    ),
    (
        "Mode Owner",
        ["Owner", "OwnerPinDialog", "PosApiClient", "AuthController", "AuthService", "PostgreSQL"],
        [
            (0, 1, "Masukkan PIN", False),
            (1, 2, "unlockOwnerMode(pin)", False),
            (2, 3, "POST /auth/owner-mode/unlock", False),
            (3, 4, "unlockOwnerMode(userId, pin)", False),
            (4, 5, "cocokkan PIN dan status akun", False),
            (5, 4, "hasil cocok", True),
            (3, 2, "200 sesi owner", True),
            (1, 0, "mode owner aktif 20 menit", True),
        ],
    ),
    (
        "Melakukan Transaksi Kasir",
        ["Barista", "KasirScreen", "PosApiClient", "OrdersController", "OrdersService", "PostgreSQL"],
        [
            (0, 1, "Pilih menu, jumlah, dan tambahan", False),
            (1, 2, "createOrder(payload, idempotencyKey)", False),
            (2, 3, "POST /orders", False),
            (3, 4, "create(dto, user)", False),
            (4, 5, "cek idempotencyKey, reservasi stok, simpan order", False),
            (4, 3, "order tersimpan", True),
            (3, 2, "201 order + struk", True),
            (1, 0, "struk dan kembalian", True),
            (0, 1, "Tekan selesai pada antrean", False),
            (1, 2, "updateFulfillment(orderId, COMPLETED)", False),
            (2, 3, "PATCH /orders/:id/fulfillment", False),
            (3, 4, "updateFulfillment(id, dto)", False),
            (4, 5, "status event + konsumsi stok", False),
            (0, 1, "Pilih rentang tanggal riwayat", False),
            (1, 2, "fetchOrders(from, to)", False),
            (2, 3, "GET /orders?from&to", False),
            (3, 4, "list(query, user)", False),
            (4, 5, "pilih pesanan dan event keuangan", False),
            (5, 4, "baris pesanan", True),
            (3, 2, "daftar dan rincian pesanan", True),
            (1, 0, "daftar riwayat pesanan", True),
        ],
    ),
    (
        "Menambahkan Bahan Baku, Modifier, dan Diskon",
        ["Owner", "InventoryScreen", "PosApiClient", "MenuController", "InventoryController", "PostgreSQL"],
        [
            (0, 1, "Isi data menu, tambahan, diskon, atau bahan", False),
            (1, 2, "simpanMenu / simpanGrup / simpanPreset / saveIngredient", False),
            (2, 3, "POST /menu, /menu/modifier-groups, /inventory/items, /inventory/discount-presets", False),
            (3, 4, "create / saveItem(dto)", False),
            (4, 5, "cek kode unik, simpan, catat riwayat harga", False),
            (4, 3, "data tersimpan", True),
            (3, 2, "201 data tersimpan", True),
            (1, 0, "katalog terbaru", True),
            (0, 1, "Pilih tindakan paket dan isi jumlah", False),
            (1, 2, "receivePackages / openPackage / discard", False),
            (2, 3, "POST /inventory/items/:id/packages", False),
            (3, 4, "receivePackages(itemId, dto)", False),
            (4, 5, "simpan lot + StockMovement", False),
            (4, 3, "stok dan sisa paket", True),
            (3, 2, "200 stok terbaru", True),
            (0, 1, "Isi jumlah dan alasan penyesuaian", False),
            (1, 2, "adjustStock(itemId, dto)", False),
            (2, 3, "POST /inventory/items/:id/adjustments", False),
            (3, 4, "adjustStock(itemId, dto)", False),
            (4, 5, "insert StockMovement + update on_hand", False),
            (4, 3, "stok dan biaya rata-rata", True),
            (3, 2, "200 stok terbaru", True),
        ],
    ),
    (
        "Membuat Resep",
        ["Owner", "InventoryScreen", "PosApiClient", "InventoryController", "InventoryService", "PostgreSQL"],
        [
            (0, 1, "Tambah bahan dan takaran", False),
            (1, 2, "saveRecipeLines(menuCode, lines)", False),
            (2, 3, "POST /inventory/recipes", False),
            (3, 4, "saveRecipe(dto)", False),
            (4, 5, "hitung HPP dari costPerUnit", False),
            (4, 3, "HPP dan saran harga", True),
            (3, 2, "resep + varian tersimpan", True),
            (1, 0, "HPP dan harga jual", True),
        ],
    ),
    (
        "Melihat Laporan",
        ["Owner", "BusinessIntelligenceScreen", "PosApiClient", "ReportsController", "SalesReportService", "PostgreSQL"],
        [
            (0, 1, "Pilih periode", False),
            (1, 2, "exportSalesReport(params)", False),
            (2, 3, "GET /reports/sales?from&to", False),
            (3, 4, "getReport(query, user)", False),
            (4, 5, "query transaksi dan event keuangan", False),
            (4, 3, "ringkasan dan tren", True),
            (3, 2, "laporan + analisis", True),
            (1, 0, "grafik dan tabel", True),
        ],
    ),
    (
        "Melakukan Refund dan Void",
        ["Owner", "QueueScreen", "PosApiClient", "OrdersController", "OrdersService", "PostgreSQL"],
        [
            (0, 1, "Pilih pesanan, alasan, dan nominal", False),
            (1, 2, "voidOrder / refundOrder", False),
            (2, 3, "POST /orders/:id/void atau /refunds", False),
            (3, 4, "voidOrder / refund", False),
            (4, 5, "validasi status, insert ORDER_FINANCIAL_EVENT", False),
            (4, 3, "status terbaru", True),
            (3, 2, "200 status pesanan", True),
            (1, 0, "status dan stok terbaru", True),
        ],
    ),
    (
        "Melihat Prediksi Penggunaan Bahan Baku",
        ["Owner", "BusinessIntelligenceScreen", "PosApiClient", "AnalyticsController", "ForecastClient", "ml_forecast"],
        [
            (0, 1, "Pilih bahan atau menu", False),
            (1, 2, "minta prakiraan(bahan)", False),
            (2, 3, "GET /analytics/forecast", False),
            (3, 4, "evaluate(series)", False),
            (4, 5, "POST /evaluate", False),
            (4, 3, "prediksi + MAE/RMSE/MAPE", True),
            (3, 2, "prediksi + metrik", True),
            (1, 0, "grafik dan penilaian", True),
        ],
    ),
    (
        "Melihat Dashboard",
        ["Owner", "BusinessIntelligenceScreen", "PosApiClient", "AnalyticsController", "PostgreSQL"],
        [
            (0, 1, "Buka dashboard dan pilih periode", False),
            (1, 2, "minta ringkasan(periode)", False),
            (2, 3, "GET /analytics/sales-daily, menu-monthly, freshness", False),
            (3, 4, "query tabel ringkasan", False),
            (4, 3, "indikator dan kesegaran data", True),
            (3, 2, "ringkasan dashboard", True),
            (1, 0, "grafik dan tabel", True),
        ],
    ),
]

# ------------------------------------------------- proses di luar use case --
# Lima alur yang tidak termasuk sembilan use case. Tetap dipakai aplikasi,
# jadi tetap digambar sebagai bagian tersendiri pada lampiran.
ACTIVITY.extend([
    (
        "Opname bulanan",
        [
            (0, "start", ""),
            (0, "action", "Membuka periode hitung stok"),
            (0, "action", "Mengisi hitungan fisik setiap bahan"),
            (1, "action", "Menyimpan draf dan menghitung selisih"),
            (1, "decision", "Hitungan lengkap dan stok sesuai?"),
            (1, "alt", "Menolak dan meminta periksa ulang"),
            (0, "action", "Memperbaiki hitungan fisik"),
            (1, "action", "Menyetujui hitung stok"),
            (1, "action", "Menyesuaikan stok dan nilai persediaan"),
            (1, "action", "Menampilkan ringkasan selisih"),
            (1, "end", ""),
        ],
        [
            (0, 1, ""),
            (1, 2, ""),
            (2, 3, ""),
            (3, 4, ""),
            (4, 5, "tidak"),
            (5, 6, ""),
            (6, 2, ""),
            (4, 7, "ya"),
            (7, 8, ""),
            (8, 9, ""),
            (9, 10, ""),
        ],
    ),
    (
        "Ekspor dan impor workbook",
        [
            (0, "start", ""),
            (0, "action", "Membuka halaman data outlet"),
            (0, "decision", "Impor data?"),
            (1, "action", "Menyiapkan workbook Excel untuk diunduh"),
            (1, "end", ""),
            (0, "action", "Memilih berkas dan mengirim pratinjau"),
            (1, "action", "Memeriksa format dan versi berkas"),
            (1, "decision", "Berkas valid?"),
            (1, "alt", "Menampilkan pesan format atau versi"),
            (1, "end", ""),
            (1, "action", "Menampilkan ringkasan dan peringatan"),
            (1, "decision", "Ada data yang bentrok?"),
            (1, "alt", "Menampilkan daftar data yang bentrok"),
            (1, "action", "Menerapkan data sekaligus dalam transaksi"),
            (1, "end", ""),
        ],
        [
            (0, 1, ""),
            (1, 2, ""),
            (2, 3, "tidak"),
            (3, 4, ""),
            (2, 5, "ya"),
            (5, 6, ""),
            (6, 7, ""),
            (7, 8, "tidak"),
            (8, 9, ""),
            (7, 10, "ya"),
            (10, 11, ""),
            (11, 12, "ya"),
            (12, 13, ""),
            (11, 13, "tidak"),
            (13, 14, ""),
        ],
    ),
    (
        "Akun staf",
        [
            (0, "start", ""),
            (0, "action", "Membuka daftar akun staf"),
            (0, "action", "Mengisi data akun barista"),
            (1, "action", "Memeriksa email dan menyimpan akun"),
            (1, "decision", "Email sudah terdaftar?"),
            (1, "alt", "Menampilkan pesan email sudah dipakai"),
            (1, "action", "Mengaktifkan akun barista"),
            (0, "action", "Menonaktifkan akun staf"),
            (1, "decision", "Staf masih aktif?"),
            (1, "alt", "Menampilkan pesan staf tidak ditemukan"),
            (1, "action", "Mengakhiri sesi staf"),
            (1, "end", ""),
        ],
        [
            (0, 1, ""),
            (1, 2, ""),
            (2, 3, ""),
            (3, 4, ""),
            (4, 5, "ya"),
            (5, 2, ""),
            (4, 6, "tidak"),
            (6, 7, ""),
            (7, 8, ""),
            (8, 10, "ya"),
            (10, 11, ""),
            (8, 9, "tidak"),
            (9, 11, ""),
        ],
    ),
    (
        "Data perencanaan",
        [
            (0, "start", ""),
            (0, "action", "Membuka halaman data outlet"),
            (0, "action", "Memilih jenis data dan mengisi formulir"),
            (1, "decision", "Data valid?"),
            (1, "alt", "Menampilkan pesan kesalahan"),
            (1, "action", "Menyimpan data perencanaan"),
            (1, "end", ""),
        ],
        [
            (0, 1, ""),
            (1, 2, ""),
            (2, 3, ""),
            (3, 4, "tidak"),
            (4, 2, ""),
            (3, 5, "ya"),
            (5, 6, ""),
        ],
    ),
    (
        "Pemeriksaan kesehatan API",
        [
            (1, "start", ""),
            (1, "action", "Meminta status layanan ke API"),
            (1, "action", "Memeriksa koneksi basis data"),
            (1, "decision", "Basis data terhubung?"),
            (1, "alt", "Menampilkan layar kunci koneksi"),
            (1, "action", "Mengembalikan status siap"),
            (1, "end", ""),
        ],
        [
            (0, 1, ""),
            (1, 2, ""),
            (2, 3, ""),
            (3, 4, "tidak"),
            (4, 6, ""),
            (3, 5, "ya"),
            (5, 6, ""),
        ],
    ),
])

SEQUENCE.extend([
    (
        "Opname bulanan",
        ["Owner", "InventoryScreen", "PosApiClient", "StocktakeController", "StocktakeService", "PostgreSQL"],
        [
            (0, 1, "Isi hitungan fisik", False),
            (1, 2, "updateLine(stocktakeId, itemId, dto)", False),
            (2, 3, "PATCH /inventory/stocktakes/:id/lines", False),
            (3, 4, "updateLine()", False),
            (0, 1, "Setujui opname", False),
            (1, 2, "approve(stocktakeId)", False),
            (2, 3, "POST /inventory/stocktakes/:id/approve", False),
            (3, 4, "APPROVED + penyesuaian stok", False),
            (2, 1, "ringkasan selisih", True),
        ],
    ),
    (
        "Ekspor dan impor workbook",
        ["Owner", "OutletDataTab", "PosApiClient", "DataTransferController", "WorkbookService", "PostgreSQL"],
        [
            (0, 1, "Pilih berkas .xlsx", False),
            (1, 2, "previewImport(file)", False),
            (2, 3, "POST /data-transfer/preview", False),
            (3, 4, "preview(buffer, outletId)", False),
            (3, 2, "ringkasan dan peringatan", True),
            (0, 1, "Konfirmasi impor", False),
            (1, 2, "importWorkbook(file)", False),
            (2, 3, "POST /data-transfer/import", False),
            (3, 5, "terapkan dalam transaksi", False),
        ],
    ),
    (
        "Akun staf",
        ["Owner", "StaffScreen", "PosApiClient", "AuthController", "AuthService", "PostgreSQL"],
        [
            (0, 1, "Isi data akun barista", False),
            (1, 2, "createStaff(dto)", False),
            (2, 3, "POST /auth/staff", False),
            (3, 4, "createStaff(outletId, dto)", False),
            (4, 5, "cek email + hash kata sandi", False),
            (4, 3, "akun tersimpan", True),
            (3, 2, "201 akun Barista", True),
            (1, 0, "daftar akun diperbarui", True),
        ],
    ),
    (
        "Data perencanaan",
        ["Owner", "OutletDataTab", "PosApiClient", "ForecastingDataController", "PostgreSQL"],
        [
            (0, 1, "Pilih jenis data dan isi formulir", False),
            (1, 2, "simpanDataPerencanaan(dto)", False),
            (2, 3, "POST /owner/forecasting-data/purchase-orders, /holidays, /expenses", False),
            (3, 4, "insert pesanan pembelian, hari libur, atau biaya", False),
            (3, 2, "data tersimpan", True),
            (2, 1, "konfirmasi", True),
        ],
    ),
    (
        "Pemeriksaan kesehatan API",
        ["Sistem", "PosApiClient", "HealthController", "PostgreSQL"],
        [
            (0, 1, "cek koneksi berkala", False),
            (1, 2, "GET /health", False),
            (2, 3, "SELECT 1", False),
            (2, 1, "ok", True),
            (1, 0, "200 status siap", True),
        ],
    ),
])

# Ukuran gambar per butir: (kartu_w, kartu_h, belah_w, belah_h, lane_w, jarak).
# Satu kolom memakai ukuran besar; beberapa kolom memakai ukuran sempit.
UKURAN_SATU_KOLOM = (250, 44, 260, 72, 300, 26)
UKURAN_BANYAK_KOLOM = (190, 58, 190, 66, 220, 16)


def activity_page(nama, nodes, edges):
    """Susun satu halaman activity: pasangan lane, alur turun, cabang ke samping.

    Bila satu use case memuat beberapa alur, tiap alur mendapat kolom sendiri
    (butir keempat pada data node), sehingga halaman tidak terlalu tinggi.
    """
    nodes = [tuple(butir) if len(butir) == 4 else tuple(butir) + (0,) for butir in nodes]
    # Ujung jalur alternatif (mis. pesan gagal) dipindah ke sisi lain agar
    # tidak bertumpuk dengan alur utama yang lewat kolom sistem.
    for i in range(1, len(nodes)):
        lane, kind, teks, kol = nodes[i]
        sebelum = nodes[i - 1]
        if kind == "end" and sebelum[1] == "alt" and sebelum[3] == kol:
            nodes[i] = (1 - lane, kind, teks, kol)
    n = len(nodes)
    jumlah_kolom = max(butir[3] for butir in nodes) + 1
    # Bila ada beberapa kolom, kartu dan jarak dipersempit agar halaman tidak
    # terlalu lebar dan teks tetap terbaca setelah diperkecil ke lebar 14 cm.
    if jumlah_kolom > 1:
        card_w, card_h, dec_w, dec_h, lane_w, jarak = UKURAN_BANYAK_KOLOM
    else:
        card_w, card_h, dec_w, dec_h, lane_w, jarak = UKURAN_SATU_KOLOM
    lane_x0 = 20
    y = [0] * n
    kursor = [90] * jumlah_kolom
    for i, (lane, kind, text, kol) in enumerate(nodes):
        y[i] = kursor[kol]
        if kind == "decision":
            kursor[kol] += dec_h + jarak
        elif kind in ("start", "end"):
            kursor[kol] += 40 + jarak
        else:
            kursor[kol] += card_h + jarak
    tinggi = max(kursor) + 30
    kolom_w = lane_x0 + 2 * lane_w
    lebar = jumlah_kolom * kolom_w

    def lane_x(kol, lane):
        return kol * kolom_w + lane_x0 + lane * lane_w

    root, cells = halaman(nama, "a", lebar, tinggi)

    def vertex(cid, value, style, x, yy, w, h):
        return taruh(cells, cid, value, style, x, yy, w, h)

    lanegaya = "rounded=0;whiteSpace=wrap;html=1;fillColor=#FFFFFF;strokeColor=#000000;strokeWidth=1;"
    for kol in range(jumlah_kolom):
        for i in range(2):
            vertex("lane%d_%d" % (kol, i), "", lanegaya, lane_x(kol, i), 60, lane_w, tinggi - 80)
            vertex(
                "head%d_%d" % (kol, i),
                "Pengguna" if i == 0 else "Sistem",
                "rounded=0;whiteSpace=wrap;html=1;fillColor=#F0F0F0;strokeColor=#000000;fontSize=13;fontStyle=1;"
                "fontFamily=%s;fontColor=#000000;" % FONT,
                lane_x(kol, i),
                60,
                lane_w,
                44,
            )

    for i, (lane, kind, text, kol) in enumerate(nodes):
        cx = lane_x(kol, lane) + (lane_w - card_w) // 2
        tengah = lane_x(kol, lane) + lane_w // 2
        cid = "n%d" % i
        if kind == "start":
            vertex(cid, "", "ellipse;shape=startState;fillColor=#000000;strokeColor=#000000;", tengah - 20, y[i], 40, 40)
        elif kind == "end":
            vertex(cid, "", "ellipse;fillColor=#FFFFFF;strokeColor=#000000;strokeWidth=1;", tengah - 20, y[i], 40, 40)
            vertex(cid + "-dot", "", "ellipse;fillColor=#000000;strokeColor=#000000;", tengah - 10, y[i] + 10, 20, 20)
        elif kind == "decision":
            vertex(
                cid,
                text,
                "rhombus;whiteSpace=wrap;html=1;fillColor=#FFFFFF;strokeColor=#000000;fontSize=11;"
                "fontFamily=%s;fontColor=#000000;" % FONT,
                lane_x(kol, lane) + (lane_w - dec_w) // 2,
                y[i],
                dec_w,
                dec_h,
            )
        else:
            isi = "rounded=1;arcSize=16;whiteSpace=wrap;html=1;fillColor=#FFFFFF;strokeColor=#000000;"
            if kind == "alt":
                isi = "rounded=0;whiteSpace=wrap;html=1;fillColor=#FDF2E9;strokeColor=#000000;"
            vertex(cid, text, isi + 'fontSize=11;fontFamily=%s;fontColor=#000000;spacingLeft=6;spacingRight=6;' % FONT, cx, y[i], card_w, card_h)

    for k, (a, b, label) in enumerate(edges):
        style = "edgeStyle=orthogonalEdgeStyle;rounded=0;orthogonalLoop=1;jettySize=auto;html=1;"
        style += (
            "endArrow=block;endFill=1;strokeColor=#000000;fontSize=10;fontFamily=%s;fontColor=#000000;"
            "labelBackgroundColor=#FFFFFF;" % FONT
        )
        # Label hanya ditulis pada cabang yang berdekatan, agar tidak menimpa
        # kartu yang dilewati jalur panjang.
        teks = "" if label == "ya" or abs(b - a) > 2 else label
        garis(cells, "e%d" % k, teks, style, "n%d" % a, "n%d" % b)
    return root


def sequence_page(nama, lifelines, messages):
    """Susun satu halaman sequence: kepala lifeline, garis putus-putus, pesan."""
    def bungkus(nama: str) -> str:
        """Pecah nama panjang menjadi dua baris pada batas huruf besar."""
        if len(nama) <= 14:
            return nama
        bagian = re.findall(r"[A-Z][a-z0-9]*", nama) or [nama]
        tengah, kiri = len(bagian) // 2, ""
        for i, kata in enumerate(bagian):
            kiri += kata
            if i + 1 == tengah:
                kiri += "<br>"
        return kiri

    n = len(lifelines)
    jarak = 150
    head_w = 140
    lebar = 40 + (n - 1) * jarak + head_w
    tinggi = 120 + len(messages) * 46 + 40

    root, cells = halaman(nama, "s", lebar, tinggi)

    def vertex(cid, value, style, x, y, w, h):
        return taruh(cells, cid, value, style, x, y, w, h)

    xs = [40 + i * jarak + head_w // 2 for i in range(n)]
    for i, teks in enumerate(lifelines):
        vertex(
            "h%d" % i,
            bungkus(teks),
            "rounded=0;whiteSpace=wrap;html=1;fillColor=#EAF2F8;strokeColor=#000000;fontSize=11;"
            "fontStyle=1;fontFamily=%s;fontColor=#000000;" % FONT,
            xs[i] - head_w // 2,
            20,
            head_w,
            40,
        )
        # Garis lifeline: garis putus-putus dari kepala sampai dasar halaman.
        vertex("lt%d" % i, "", "ellipse;html=1;fillColor=none;strokeColor=none;", xs[i] - 1, 58, 2, 2)
        vertex("lb%d" % i, "", "ellipse;html=1;fillColor=none;strokeColor=none;", xs[i] - 1, tinggi - 20, 2, 2)
        garis(
            cells,
            "l%d" % i,
            "",
            "endArrow=none;dashed=1;html=1;strokeColor=#666666;",
            "lt%d" % i,
            "lb%d" % i,
        )

    for k, (a, b, teks, balas) in enumerate(messages):
        yy = 90 + k * 46
        # Titik jangkar pada tiap lifeline, agar pesan berada pada baris yang benar.
        for ujung, indeks in (("a", a), ("b", b)):
            vertex(
                "p%d%s" % (k, ujung),
                "",
                "ellipse;html=1;fillColor=none;strokeColor=none;fontSize=1;",
                xs[indeks] - 1,
                yy - 1,
                2,
                2,
            )
        style = (
            "endArrow=block;html=1;strokeColor=#000000;fontSize=11;fontFamily=%s;fontColor=#000000;"
            "labelBackgroundColor=#FFFFFF;verticalAlign=bottom;" % FONT
        )
        if balas:
            style += "dashed=1;"
        garis(cells, "m%d" % k, "%d: %s" % (k + 1, teks), style, "p%da" % k, "p%db" % k)

    return root


def main():
    ok = True
    for nomor, (nama, nodes, edges) in enumerate(ACTIVITY, start=1):
        tujuan = OUT / ("usecase-aktivitas-%02d.png" % nomor)
        ok &= ekspor(activity_page(nama, nodes, edges), tujuan, SCALE, 10)
    for nomor, (nama, lifelines, messages) in enumerate(SEQUENCE, start=1):
        tujuan = OUT / ("usecase-urutan-%02d.png" % nomor)
        ok &= ekspor(sequence_page(nama, lifelines, messages), tujuan, SCALE, 10)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
