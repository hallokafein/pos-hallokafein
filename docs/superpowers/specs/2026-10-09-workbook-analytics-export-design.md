# Desain export Excel analitik outlet

**Status:** Revisi draft untuk ditinjau  
**Tujuan:** Pisahkan file backup/import dari laporan stok terpakai yang mudah dibaca dan dianalisis, sambil mempertahankan kontrak backup lama.

## Latar belakang

Export saat ini berisi 11 sheet data (`Outlet`, `Menu`, `Inventory`, `Recipes`, `RecipeLines`, `Orders`, `OrderLines`, `OrderStatusEvents`, `OrderFinancialEvents`, `DiscountPresets`, `StockMovements`) serta `_meta`. Workbook cocok sebagai snapshot/transfer data, tetapi bukan laporan siap baca: tabel resep dan bahan terpisah, movement hanya menampilkan sebagian relasi dengan ID/kode, dan beberapa nilai berupa string/JSON yang perlu ditafsirkan.

Operasional saat ini mengurangi stok resep ketika order berubah ke `COMPLETED`. Sistem membuat `StockMovement` dengan kind `SALE_CONSUMPTION`, `orderLineId`, kuantitas negatif, snapshot biaya per unit, serta nilai biaya negatif. Snapshot resep order line menyimpan kode/nama bahan, unit, dan kuantitas per menu pada saat order dibuat. Karena itu laporan historis dapat menampilkan resep yang digunakan ketika order dibuat, sementara kuantitas dan nilai terpakai harus diambil dari movement nyata.

## Keputusan produk: dua export dengan tujuan berbeda

UI menampilkan dua aksi yang jelas dan menghasilkan dua file berbeda:

1. **Unduh backup** berada di tab `Data outlet`, dekat alur pilih/preview/import workbook. File ini mempertahankan persis kontrak backup/import: 11 sheet inti (`Outlet`, `Menu`, `Inventory`, `Recipes`, `RecipeLines`, `Orders`, `OrderLines`, `OrderStatusEvents`, `OrderFinancialEvents`, `DiscountPresets`, `StockMovements`) beserta `_meta`, nama/urutan/header yang telah ada. Sheet laporan tidak ditambahkan ke backup. Alur impor tetap di tab ini.
2. **Unduh laporan stok terpakai** berada di tab `Penjualan`, dekat laporan penjualan. Mengunduh XLSX read-only terpisah berisi seluruh histori yang tersedia untuk outlet, bukan hanya periode filter UI/cached orders. Laporan mengambil data outlet dari API server sehingga tidak kehilangan transaksi akibat cache lokal atau status offline.

Laporan stok XLSX berisi:

- `PemakaianDetail` — satu baris per stock movement `SALE_CONSUMPTION`, nama menu/bahan, order dan metrik pemakaian aktual; movement legacy tanpa order-line relation disertakan sebagai `UNLINKED_LEGACY` tanpa tebakan.
- `RekapPemakaianHarian` — seluruh histori diagregasi menurut tanggal lokal outlet, menu, bahan, unit dan status link.
- `KamusData` — tipe/nilai null, required/optional, PK/FK/natural key, relasi, definisi metrik, serta batasan akurasi/import.

File laporan tidak dapat diimpor sebagai workbook outlet dan tidak mengubah data. Keputusan memisahkan file menjaga backup tetap ringkas dan backward-compatible, menghindari tercampurnya data analitik yang diturunkan ke proses import, serta memisahkan izin/niat pembaca laporan dan operasi pindah data. Kedua aksi hanya tersedia bagi Owner online; export laporan seluruh histori harus memvalidasi peran Owner dan scope outlet server-side. Nama file disarankan `hallo-kafein-backup-outlet.xlsx` dan `hallo-kafein-laporan-stok-terpakai.xlsx`.

## Kontrak backup/import

Backup mempertahankan tepat 11 sheet inti yang sama, urutan dan nama header inti yang sama, serta `_meta`; tabel tidak digabung dan arti kolom tidak berubah. **Tipe data distandardisasi** dalam format backup baru versioned `hallo-kafein-outlet-v4`; importer tetap menerima v2/v3 legacy dan normalisasinya.

- Angka integer dan decimal memakai cell numerik Excel native; angka desimal dikembalikan ke skala schema yang telah ditetapkan.
- Timestamp memakai cell Date Excel dengan konvensi UTC yang ditulis di `_meta`/kontrak v4; importer mengubahnya menjadi instant yang sama deterministik.
- Boolean native; nullable diwakili blank, wajib divalidasi.
- Identifier/kode/enum dan JSON yang perlu round-trip tetap teks (JSON serialized satu cell), dijelaskan melalui `KamusData` pada file laporan.
- `hallo-kafein-outlet-v4` disimpan dalam `_meta` dan tidak mengubah nama/header 11 sheet inti. Formula tetap tidak diterima saat import.

Sheet report tidak pernah digunakan sebagai sumber mutasi dan bukan backup v4. Endpoint importer hanya menerima format backup yang dikenal; laporan secara eksplisit ditolak dengan pesan ramah atau gagal validasi format tanpa menulis perubahan. Export laporan tidak memodifikasi schema backup selain versi v4 serta pemetaan tipe native.

## Tipe data backup v4 dan laporan

Backup v4 (`hallo-kafein-outlet-v4`) mempertahankan sheet inti yang sama tetapi memakai serialisasi tipe native; importer tetap menerima v2/v3 yang memakai serialisasi lama. XLSX laporan read-only mempunyai versi terpisah pada metadata laporan dan tidak diterima importer backup.

- Integer IDR/count/percent diekspor sebagai angka Excel integer; decimal kuantitas/biaya sebagai angka Excel native pada skala schema (`quantity`/stok 3 desimal, unit cost 2 desimal). Importer menormalkan kembali ke skala Decimal schema. Round-trip membandingkan nilai setelah normalisasi skala tersebut—bukan menjanjikan semua pecahan binary floating-point tetap eksak.
- Timestamp inti (`createdAt`, `serverReceivedAt`, `occurredAt`, `startsAt`, `endsAt`) memakai cell Date Excel dengan konvensi UTC dalam kontrak v4; Excel sendiri tidak menyimpan timezone. Importer harus mengembalikannya ke instant UTC deterministik. ISO-8601 string v2/v3 tetap diterima.
- Boolean native; nullable berupa blank/null; blank wajib ditolak. Blank tidak sama dengan 0/false/string `null`.
- UUID, kode, enum, idempotency key, modifier ID tetap teks agar nol awal/tampilan ilmiah tidak berubah. JSON inti tetap teks JSON satu cell; KamusData menjelaskan keterbatasan parsing.
- Importer menerima tipe native v4 dan bentuk legacy v2/v3, menormalkan secara ketat per kolom, menolak formula, dan menolak seluruh import jika ada konflik.
- KamusData di file laporan mendokumentasikan tipe/relasi kedua jenis workbook; tiap file tetap menyatakan version/format sendiri dan file laporan tak dapat masuk importer.

## API dan antarmuka

- Pertahankan endpoint backup/import yang ada (`GET /api/v1/data-transfer/outlet/export`, `POST .../preview`, `POST .../import`) untuk tujuan backup/pindah data. Ubah label tombol export UI yang sekarang menjadi `Unduh backup` tanpa mengubah maksud backup/import.
- Tambahkan endpoint laporan read-only terpisah, misalnya `GET /api/v1/data-transfer/outlet/stock-usage-report`, yang hanya dapat diakses oleh sesi Owner aktif, menggunakan outlet dari identitas sesi, menghasilkan XLSX dengan content type yang benar dan nama file `hallo-kafein-laporan-stok-terpakai.xlsx`. Tidak menerima outlet ID dari query/body dan tidak menulis DB.
- Tambahkan aksi `Unduh laporan stok terpakai` di tab Penjualan, bukan tab Data outlet. Laporan selalu seluruh histori; beri helper text bahwa file memakai data server seluruh histori dan tidak terpengaruh periode tampilan/Orders cache. Nonaktifkan saat offline/loading dan tampilkan error jaringan/akses dengan jelas.
- Backup tetap berada di tab Data outlet dekat kontrol pilih/import. Beri deskripsi singkat bahwa file ini untuk backup atau transfer outlet, bukan laporan manajemen. Gunakan nama file `hallo-kafein-backup-outlet.xlsx`.
- Ukuran/row limit diterapkan pada report juga, dengan kegagalan yang aman dan pesan informatif (tidak menghasilkan file yang diam-diam terpotong). Query report outlet-scoped dan urutan stabil. Jika jumlah histori terlalu besar, kebutuhan pagination/streaming dievaluasi; jangan membawa keseluruhan data pelanggan ke client untuk menyusun file.

## Skema laporan analitik

### `PemakaianDetail`

Satu baris per movement `SALE_CONSUMPTION` yang terhubung dengan `OrderLine`. Kolom yang diusulkan:

| Kolom | Arti |
|---|---|
| `movementAtUtc` | Waktu movement stok, native Date Excel dengan konvensi UTC |
| `localDate` | Tanggal kalender di zona waktu outlet untuk pengelompokan harian |
| `outletTimezone` | Zona waktu IANA outlet |
| `orderId` | ID order stabil |
| `orderKey` | Idempotency key/order key yang dapat dicari operator |
| `orderLineId` | ID baris order sumber movement |
| `menuCode` | Kode menu dari order line |
| `menuName` | Nama menu yang tersimpan pada order line ketika transaksi |
| `menuCategory` | Snapshot kategori order line, jika tersedia |
| `menuQuantitySold` | Kuantitas menu pada order line; metrik non-additive lintas bahan |
| `inventoryCode` | Kode bahan yang dikonsumsi |
| `inventoryNameAtSale` | Nama bahan dari snapshot resep order line |
| `quantityPerMenu` | Kuantitas resep per menu pada snapshot order, bila dapat dipetakan |
| `quantityUsed` | Kuantitas positif `-StockMovement.quantityDelta` |
| `unit` | Unit historis (`GRAM`, `MILLILITER`, `EACH`) |
| `unitCostSnapshot` | Biaya/unit aktual pada movement |
| `usageCost` | Nilai positif `-StockMovement.valueDelta`, estimasi biaya ledger |
| `sourceMovementId` | ID movement untuk audit/referensi; key ke StockMovements.id |
| `linkStatus` | `LINKED` atau `UNLINKED_LEGACY`; sumber lama tak ditebak |

Jangan menyalin `orderTotal`, refund amount, atau nilai pajak ke setiap baris bahan: itu akan menggandakan metrik finansial ketika user menjumlah banyak bahan. Tender/status finansial tetap tersedia di sheet `Orders` dan `OrderFinancialEvents`, dengan relasi order ID. Laporan pemakaian ini fokus pada stock ledger.

`quantityUsed` dan `usageCost` tidak diberi tanda negatif di laporan untuk lebih mudah dibaca, tetapi nilai inti di `StockMovements` tetap bertanda sesuai ledger. Untuk baris movement yang tidak memiliki relasi order line (misalnya data historis impor), laporkan sebagai `UNLINKED_LEGACY` dengan menu/order kosong; jangan menebak menu berdasarkan nama atau waktu. Movement selain `SALE_CONSUMPTION` tidak masuk ke laporan pemakaian penjualan.

### `RekapPemakaianHarian`

Agregasi dihitung dari `PemakaianDetail`, berkelompok menurut `localDate`, `menuCode`, `menuName`, `inventoryCode`, `inventoryNameAtSale`, `unit`, serta `linkStatus`. Kolom metrik: `menuQuantitySold` (jumlah order-line unik dalam grup), `quantityUsed` (jumlah kuantitas ledger aktual), `usageCost` (jumlah biaya ledger aktual), `movementCount`, dan `orderCount` unik.

`menuQuantitySold` bukan additive melintasi bahan: menu latte yang memakai tiga bahan dapat muncul pada tiga baris rekap. Nama kolom/kamus menandai batas ini. Jumlah unit berbeda tidak pernah dijumlahkan bersama. Movement tak tertaut masuk grup `UNLINKED_LEGACY`, tidak memiliki menu/order. Rekap terbitkan baris `UNLINKED_LEGACY` terpisah per tanggal, bahan, unit.

## Relasi dan kamus data

`KamusData` memuat satu baris per kolom dalam file backup maupun laporan, sekurang-kurangnya: `sheetName`, `columnName`, `dataType`, `required`, `nullable`, `keyRole`, `references`, `description`, `nullPolicy`, dan `importBehavior`. Definisi harus lengkap—bukan hanya contoh—untuk seluruh header 11 sheet inti yang dipertahankan dan semua kolom laporan. Kolom inti tidak diganti namanya.

Relasi kunci yang dinyatakan:

- `Outlet`: PK `id`.
- `Menu`: PK `id`; unique `(outlet, code)`—outlet tidak menjadi kolom karena workbook hanya satu outlet.
- `Inventory`: PK `id`; unique `(outlet, code)`.
- `Recipes`: PK `id`; FK nullable `menuCode -> Menu.code`.
- `RecipeLines`: PK `id`; FK `recipeId -> Recipes.id`, `inventoryCode -> Inventory.code`, nullable/logical `menuCode -> Menu.code`; `modifierId` mengidentifikasi bahan dasar (`''`) atau modifier.
- `Orders`: PK `id`; unique `idempotencyKey` dalam outlet; nullable `discountPresetId` berelasi ke `DiscountPresets.id`.
- `OrderLines`: PK `id`; FK `orderId -> Orders.id`, nullable `menuItemId -> Menu.id`; `productCode -> Menu.code` adalah kunci bisnis/sumber yang digunakan saat import.
- `OrderStatusEvents`: PK `id`; FK `orderId -> Orders.id`; `fromStatus` nullable pada event awal.
- `OrderFinancialEvents`: PK `id`; FK `orderId -> Orders.id`; `actorUserId` nullable/ID sumber karena sheet Users sengaja tidak diekspor. Saat import lintas outlet, actor user source ID tetap referensi historis dan tidak dipetakan ke akun lain.
- `DiscountPresets`: PK `id`; `menuCodes` adalah array kode menu dalam JSON, bukan FK per baris.
- `StockMovements`: PK `id`; FK `inventoryCode -> Inventory.code`, nullable `sourceOrderLineId -> OrderLines.id`; nullable `sourceReceiptId -> GoodsReceipt.id` mengarah ke tabel yang memang tidak disertakan dalam 11 sheet. Di workbook, source IDs tetap teks. Pada import lintas outlet saat ini `sourceOrderLineId` dan receipt relation tidak direkonstruksi; sumber dipertahankan sebagai catatan referensi dan report menandai movement tersebut `UNLINKED_LEGACY`. `KamusData.importBehavior` harus menyebut batas ini eksplisit. `SALE_CONSUMPTION`, `WASTE`, dan adjustment mengikuti enum schema; source line kosong berarti tidak tertaut, bukan boleh ditebak.
- `PemakaianDetail`: PK laporan `sourceMovementId`; FK `sourceMovementId -> StockMovements.id`, `orderLineId -> OrderLines.id` bila tertaut, `orderId -> Orders.id` bila tertaut.
- `RekapPemakaianHarian`: hasil turunan tanpa ID sumber; natural key adalah gabungan kolom grouping dan `linkStatus`.
- `KamusData`: dokumentasi dalam file laporan berdasarkan `(sheetName, columnName)`; bukan sumber import.

`required` menggambarkan kewajiban nilai untuk row valid; `nullable` menggambarkan izin null database. Satu kolom dapat wajib ada di header tetapi nullable per row. Kolom JSON harus menyatakan tipe logis dan representasi cell teks JSON. Field sensitif akun/password/token tidak dimasukkan.

## Aturan konsistensi dan semantik bisnis

Validasi diterapkan ke kolom inti yang menjadi sumber kebenaran ketika preview/import. Data analitik dihitung dari nilai inti yang sudah tervalidasi; sheet analitik tidak bisa dipakai untuk mengubah angka inti.

- **Stok:** `Inventory.onHand` adalah saldo snapshot; enum movement yang valid mengikuti schema (`RECEIPT`, `ADJUSTMENT`, `SALE_CONSUMPTION`, `WASTE`). `RECEIPT` harus menaikkan kuantitas/nilai; `SALE_CONSUMPTION` dan `WASTE` harus mengurangi; `ADJUSTMENT` dapat menaikkan atau menurunkan stok dengan alasan. Kuantitas dan nilai tidak boleh bertanda berlawanan; saldo snapshot tidak boleh negatif. Tambahkan `WASTE` ke validator import (validator yang ada hanya menerima receipt/adjustment/sale-consumption walau schema dan layanan menghasilkan WASTE). Import histori movement tidak memutar ulang delta. Relasi FK sumber diverifikasi bila tersedia di workbook; jika import lintas outlet sengaja tidak membangun kembali FK sumber, simpan source ID sebagai teks referensi dan tandai tidak tertaut, jangan klaim relasi dipertahankan.
- **HPP:** `OrderLines.hppSnapshot` adalah snapshot biaya/HPP menu saat order, bukan nilai yang dihitung ulang memakai biaya bahan sekarang. `PemakaianDetail.usageCost` bersumber dari nilai `StockMovement.valueDelta` saat stok benar-benar dikonsumsi.
- **Order/discount/tax/payment:** order ID dan idempotency key unik per outlet; kuantitas, harga unit, total baris, subtotal, alokasi diskon, service charge, pajak dan total harus konsisten dengan snapshot transaksi serta kebijakan server. Kebijakan kode saat ini adalah service charge 0, discount dasar 0 (discount preset menghasilkan snapshot/alokasi sendiri), pajak 11% atas subtotal setelah diskon, dan `total = subtotal - discount + serviceCharge + tax`; angka yang disimpan historis tetap divalidasi terhadap komponennya, bukan dihitung ulang dari kebijakan terkini bila snapshot diskon lama berlaku. `CASH` harus mengikuti constraint amount received/change; `QRIS` hanya label metode pembayaran yang dicatat, bukan bukti settlement.
- **Refund/void:** event punya parent order yang valid; void hanya satu kali pada order `PROCESSING` belum direfund; refund hanya pada order `COMPLETED` non-void dan total refund tidak melebihi saldo refundable. Amount dan alokasi baris harus cocok, refer ke OrderLine milik order, dan kuantitas refund tidak melebihi kuantitas yang belum direfund. Refund yang tercatat tidak membalik konsumsi stok secara otomatis.
- **Riwayat transaksi:** relasi OrderLine → Order, event → Order, RecipeLine → Recipe/Menu/Inventory, serta StockMovement → Inventory/source wajib valid dalam batas sheet yang disertakan. Referensi ke sumber yang memang tidak diekspor (supplier/receipt/user) ditandai sebagai referensi historis eksternal/opsional, bukan FK yang bisa divalidasi terhadap workbook.
- **Snapshot resep/modifier:** laporan menggunakan `recipeSnapshot` historis di `OrderLines` dan StockMovement aktual; resep master saat ini tidak menggantikan resep historis. Jika data lama tidak punya snapshot atau modifier tidak dapat dipetakan secara pasti, tampilkan status/kolom tidak tersedia tanpa menebak; kuantitas/nilai ledger tetap bersumber dari movement.
- Jangan jumlahkan kuantitas antar unit berbeda. `menuQuantitySold` dan `orderCount` harus dihitung distinct pada grain sesuai definisi dan ditandai non-additive lintas bahan.
- Semua cek harus dilakukan sebelum commit dan mempertahankan transactional no-partial-import. Bila aturan yang ada tidak dapat dipenuhi oleh data historis, preview menyajikan konflik/peringatan yang menjelaskan baris/field dan pengguna tidak kehilangan data atau mengubah histori diam-diam.

## Validasi dan uji penerimaan

1. Tombol `Unduh backup` berada di tab Data outlet dan menghasilkan tepat 11 sheet inti serta `_meta`; schema/header inti dipertahankan. Tombol `Unduh laporan stok terpakai` berada di tab Penjualan dan menghasilkan file XLSX terpisah dengan `PemakaianDetail`, `RekapPemakaianHarian`, `KamusData`; kedua jenis data tidak tercampur.
2. Backup v2/v3 tetap di-preview/import; backup v4 mempertahankan 11 sheet/header inti dengan tipe native dan mengimpor dengan hasil yang sama setelah normalisasi. File laporan tidak bisa diimpor dan tidak pernah menulis ke database.
3. Laporan mengambil seluruh histori server outlet, bukan cache lokal atau filter periode UI. Endpoint menegakkan Owner access dan outlet scope; Barista/offline tidak dapat memperoleh export.
4. Semua kolom inti backup terdaftar di kamus yang relevan dengan tipe, wajib/nullable, PK/FK/unique dan import policy; field sensitif akun/session tidak bocor ke file.
5. Semua tipe backup v4 distandardisasi sebagai angka/date/boolean native, blank nullable, teks untuk IDs/kode/enum/JSON; round-trip normalisasi aman. Legacy string format v2/v3 tetap diterima; formula ditolak.
6. Movement `WASTE` yang valid bisa diekspor dan di-preview/import bila terdapat di backup; validator tidak menolak enum schema/layanan.
7. Laporan meliputi banyak menu yang memakai bahan sama, order-line quantity >1, resep historis dan modifier, refund/void tercatat tanpa replay stok, movement historis yang tidak tertaut, unit berbeda, serta perubahan tanggal lokal di sekitar midnight UTC.
8. Detail dan rekap direkonsiliasi ke movement `SALE_CONSUMPTION`; kuantitas/nilai laporan positif sementara ledger backup bertanda negatif. Jumlah menu/order distinct tidak digandakan per bahan; unit berbeda tidak dijumlah bersama.
9. Refund dan void tetap ditampilkan sebagai event tercatat saja: refund tidak menjamin pembayaran telah kembali dan tidak memulihkan stok. QRIS tetap label tender yang dicatat, bukan bukti settlement.
10. Excel/LibreOffice membuka kedua jenis file; laporan dapat difilter dan dipivot; tipe/nullable/nama human-readable dan relasi dijelaskan.

## Risiko dan hal yang tidak termasuk

- Dokumen ini tidak menyatakan pajak/PBJT/PPN yang benar secara hukum; kebijakan pajak outlet masih perlu konfigurasi/konfirmasi bisnis terpisah.
- File laporan bersifat baca saja dan tidak diimpor; backup saja yang dapat masuk alur preview/import.
- Presisi Excel terbatas. Detail finansial/kuantitas asli tetap menjadi otoritas database; tes harus memastikan serialisasi/report tidak memberi kesan presisi di luar skala schema.
- Laporan adalah agregasi operasional pemakaian stok, bukan buku besar akuntansi, bukti refund, atau konfirmasi pembayaran QRIS.
- Dokumen ini belum mengubah implementasi. Perubahan implementasi dilakukan setelah spesifikasi direview dan disetujui, kemudian rencana implementasi disusun.
