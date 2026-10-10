# Desain laporan outlet lengkap dengan waktu UTC

**Status:** Desain untuk ditinjau pengguna sebelum implementasi  
**Tujuan:** Mengganti ekspor stok terpakai yang sulit dibaca dengan satu workbook berbahasa Indonesia yang memuat bahan baku, resep, penjualan, konsumsi aktual, dan event finansial tanpa menyamarkan batas data historis.

## Masalah dan batas data

Ekspor saat ini hanya menyajikan detail pemakaian stok, rekap dengan tanggal zona outlet, dan sheet `KamusData` yang berisi istilah teknis. Workbook tidak menyajikan snapshot stok/resep terkini atau laporan penjualan yang mudah dibaca. Timestamp juga tidak konsisten dengan permintaan menggunakan UTC.

Sistem menyimpan stok dan resep master saat ini; tidak ada riwayat saldo stok atau versi resep. Sistem menyimpan order dengan `createdAt` (waktu transaksi menurut kasir), `serverReceivedAt` (waktu server menerima/sinkronisasi; dapat kosong), order lines termasuk snapshot nama/harga/resep, konsumsi stok sebagai `StockMovement`, dan `OrderFinancialEvent` dengan waktu `occurredAt`. Laporan tidak boleh mengarang saldo/resep pada tanggal lampau atau menyebut refund tercatat sebagai pembayaran kembali.

## Bentuk file dan navigasi

Tetap ada dua tujuan yang berbeda:

- Backup/impor tetap ada pada tab Data outlet dan mempertahankan format workbook/kontrak import tanpa sheet analitik.
- Aksi laporan di tab Penjualan menghasilkan satu file XLSX baca-saja: `hallo-kafein-laporan-lengkap.xlsx`. Pemilik dapat memilih **Semua histori** atau **Rentang tanggal**.

Satu workbook berisi tujuh sheet berikut, dengan nama dan judul kolom yang mudah dipahami dalam bahasa Indonesia:

1. **Ringkasan** — outlet, waktu dibuat, cakupan tanggal UTC, jumlah order, jumlah item, total transaksi tercatat, jumlah refund tercatat, biaya bahan terpakai yang tercatat, dan penjelasan bahwa stok/resep merupakan snapshot saat file dibuat. Tampilkan total kategori secara terpisah; jangan menamai total transaksi dikurangi refund sebagai uang diterima/penjualan bersih.
2. **Bahan Baku** — satu baris per bahan saat ini: nama, kode, kategori, satuan dasar, saldo stok sekarang, batas stok minimum, harga pokok rata-rata per satuan saat ini, jumlah terpakai dalam rentang, serta biaya pemakaian aktual dari ledger. Harga adalah biaya per satuan dasar, bukan harga satu paket. Untuk pilihan tanggal, nilai stok dan harga tetap snapshot terbaru; kolom pemakaian mengikuti rentang yang dipilih.
3. **Resep Menu** — satu baris per bahan pada resep master saat ini: nama/kode menu dan status/harga jual, nama/kode bahan, satuan, takaran resep per unit menu, modifier bila ada, biaya bahan per baris memakai harga pokok saat ini, serta nama resep. Menu yang belum memiliki resep tetap dicantumkan dengan kolom bahan kosong atau ditandai belum ada resep. Ini bukan resep historis transaksi.
4. **Penjualan** — satu baris per order: ID/kunci transaksi yang dapat dicari, waktu transaksi UTC, waktu diterima server UTC (kosong bila belum tersinkron), status, metode bayar yang dicatat, subtotal, diskon, pajak, total, diterima, dan kembalian. Angka finansial tidak diulang pada sheet item.
5. **Rincian Penjualan** — satu baris per item order: ID order, waktu transaksi UTC, waktu diterima server UTC, menu/kategori dari snapshot transaksi, jumlah, harga satuan, diskon baris, total baris, modifier, dan HPP snapshot bila tersedia.
6. **Pemakaian Bahan** — satu baris per gerakan `SALE_CONSUMPTION`: waktu stok benar-benar dipotong UTC, order/item/menu terkait bila ada, nama/kode bahan (pakai snapshot resep transaksi jika tersedia, jika tidak pakai nama sekarang dengan status nama historis tidak tersedia), jumlah terpakai positif, satuan historis/tersedia, biaya pokok per satuan dari gerakan, dan nilai biaya pemakaian positif. Tidak menebak tautan order/menu untuk data legacy.
7. **Refund-Void** — satu baris per event refund/void: waktu event UTC, ID/kunci event, ID order, jenis event, jumlah, mata uang, alasan, metode bila ada, dan alokasi baris bila tersedia. Refund adalah event yang dicatat saja—bukan bukti dana dikembalikan atau perubahan stok. Void dan refund tidak dilipat ke total penjualan.

Semua data sheet memiliki header yang dapat difilter dan baris judul beku; angka diserialisasi sebagai angka Excel. Tidak ada `KamusData` atau `_report_meta` tersembunyi pada file laporan. Ringkasan yang terlihat menjelaskan metrik dan batas snapshot dengan bahasa sederhana.

## Semantik UTC dan rentang

Semua timestamp laporan ditulis sebagai **teks ISO 8601 UTC** yang diakhiri `Z`, contohnya `2026-10-09T03:15:00.000Z`. `Z` berarti UTC+00:00. Menggunakan teks mencegah Excel/LibreOffice mengubah instan menjadi zona lokal mesin. Data ekspor tidak memakai zona waktu outlet/perangkat untuk mengubah waktu.

Pemilihan rentang memakai tanggal kalender UTC: `from` dan `to` harus diisi berpasangan sebagai `YYYY-MM-DD`; awal tanggal mulai inklusif dan awal hari UTC setelah tanggal akhir eksklusif (tanggal akhir inklusif). Tanpa parameter, ekspor mencakup semua histori tersedia. Rentang yang sama memfilter:

- order berdasarkan `Order.createdAt` (waktu kejadian transaksi); `serverReceivedAt` ditampilkan sebagai informasi sinkronisasi dan tidak menggantikan waktu transaksi;
- pemakaian berdasarkan `StockMovement.createdAt` (waktu pengurangan stok aktual);
- refund/void berdasarkan `OrderFinancialEvent.occurredAt`.

Stok bahan dan resep master tidak difilter tanggal karena histori versinya tidak tersedia; keduanya selalu snapshot terbaru dan harus menyertakan label/waktu snapshot yang eksplisit. Untuk pilihan tanggal, ringkasan menyebut rentang itu hanya membatasi histori transaksi/pemakaian/event, bukan snapshot.

## Endpoint dan UI

- Pertahankan endpoint backup/export/import tanpa perubahan format atau arti.
- Perbarui `GET /api/v1/data-transfer/outlet/stock-usage-report` menjadi endpoint laporan lengkap, dapat menerima query opsional `from` dan `to` sesuai aturan tanggal. Tidak menerima outlet ID; outlet selalu berasal dari sesi Owner aktif. Endpoint read-only mengembalikan file XLSX dengan content type benar dan nama file tetap `hallo-kafein-laporan-lengkap.xlsx`.
- Validasi tanggal salah, satu parameter saja, tanggal kalender mustahil, rentang terbalik, dan batas ukuran/baris harus menghasilkan error yang informatif; tidak ada data yang dipotong diam-diam.
- Di tab Penjualan, label/penjelasan menyebut laporan lengkap, semua histori atau rentang tanggal UTC, dan perbedaan waktu transaksi vs diterima server. Tombol membuka pemilih **Semua histori** / **Pilih rentang tanggal**. Setelah rentang dipilih, unduh memakai query tersebut. Aksi nonaktif saat offline/loading; error ditampilkan dengan jelas.
- Scope data tetap satu outlet sesi; tidak ada mutasi DB. Laporan tidak diterima oleh importer backup.

## Aturan hitung yang tidak boleh rancu

- `Bahan Baku.jumlah terpakai` dan `biaya pemakaian` bersumber dari gerakan stok `SALE_CONSUMPTION`, bukan menghitung ulang resep master. Nilai ditampilkan positif agar mudah dibaca; ledger aslinya bertanda negatif.
- Harga pokok bahan pada sheet bahan/resep memakai `InventoryItem.averageUnitCost` yang terkini. Biaya per baris resep adalah kuantitas takaran saat ini dikali biaya pokok saat ini; beri label estimasi biaya resep terkini, bukan biaya historis transaksi.
- `Rincian Penjualan` mengambil nama/harga/resep dari snapshot order; `Resep Menu` mengambil resep master saat ini. Jangan mencampur kedua sumber.
- `Penjualan.total transaksi` menjumlah `Order.totalAmount` untuk order yang ada dalam rentang, termasuk status yang masih tersimpan; status tiap order selalu tampak. Refund/void dilaporkan terpisah, tidak otomatis mengurangi angka total atau pemakaian stok.
- HPP per menu memakai `OrderLine.hppSnapshot` jika tersedia; bukan dihitung ulang dengan harga pokok bahan saat ini.
- ID/kunci transaksi tetap teks untuk pencarian. Sheet item tidak menggandakan agregat nilai order.
- Jumlah bahan tidak pernah dijumlah lintas unit berbeda.

## Pengambilan data, batas, dan keamanan

Query Prisma wajib memfilter setiap model dengan `outletId` sesi. Ambil order dan relasi lines/status/financial events untuk range yang diminta; ambil snapshot inventory dan recipes outlet; agregasikan pemakaian aktual outlet per bahan untuk periode sama. Stabilkan urutan berdasarkan timestamp lalu ID. Terapkan batas jumlah baris per sheet dan ukuran file yang ada; bila data melebihi batas, gagal eksplisit, tidak menghasilkan workbook parsial. Jangan mengubah skema DB atau membuat migrasi untuk fitur ini.

OwnerGuard dan auth tetap melindungi endpoint. Parameter tanggal tidak dapat memilih/mengakses outlet lain. Workbook tidak memuat email/password/token atau informasi pribadi yang tidak diperlukan.

## Kriteria penerimaan

1. File yang diunduh memiliki tepat tujuh sheet terlihat dengan nama: `Ringkasan`, `Bahan Baku`, `Resep Menu`, `Penjualan`, `Rincian Penjualan`, `Pemakaian Bahan`, `Refund-Void`; tidak memuat `KamusData` atau metadata tersembunyi.
2. Isi sesuai kebutuhan pengguna: stok sekarang dan jumlah/harga bahan terpakai; nama bahan dan takaran resep per menu; transaksi dan tiap menu/barisnya lengkap; waktu transaksi dan server; refund/void terpisah.
3. Seluruh waktu berasal dari instan UTC dan diformat string ISO 8601 berakhiran `Z`; tidak ada tanggal lokal outlet pada workbook.
4. Ekspor tanpa tanggal mencakup semua histori yang tersedia; rentang hanya menerima pasangan tanggal valid, inklusif secara tanggal UTC, dan membatasi order, konsumsi aktual serta financial events pada sumber timestamp masing-masing.
5. Bahan/resep snapshot ditandai jelas sebagai data terkini bahkan saat ekspor rentang tanggal dipakai. Sistem tidak mengklaim stok/resep historis yang tidak disimpan.
6. Snapshot transaksi, master resep, saldo stok, harga saat ini, biaya ledger, dan event refund tidak tertukar sumber atau dijumlahkan ganda.
7. Rentang semua histori dan tanggal spesifik menghasilkan workbook yang benar; test API membuktikan filter query outlet dan batas UTC, serta penolakan argumen salah. Workbook dibuka dan diperiksa dari aplikasi konsumen yang dipakai.
8. Build/typecheck dan tes API terpilih lulus. Tidak ada migrasi, perubahan database, build/restart VPS, atau deployment dalam scope ini.

## Di luar scope

Tidak membangun histori versi resep/stok, tidak mengubah format backup/import, tidak menyatakan refund dibayar, settlement QRIS diverifikasi, atau pajak sesuai hukum, tidak menjalankan migrasi, tidak merilis APK/API, dan tidak mengoperasikan VPS. Fitur histori snapshot dapat dirancang terpisah jika nanti diperlukan.
