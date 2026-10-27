# Spesifikasi Desain: Opname Bulanan dan Laporan COGS

- **Status:** Draf untuk review pemilik produk (termasuk cakupan kemasan cup/sedotan)
- **Bahasa:** Indonesia
- **Cakupan:** Inventory, stok opname, valuasi persediaan, dan laporan COGS/HPP
- **Tahap:** Diimplementasikan per 27 Oktober 2026 (model `MonthlyStocktake`, endpoint `/inventory/stocktakes`, dan tab Inventory). Dokumen ini tetap menjadi rujukan desain; perubahan perilaku harus memperbarui bagian terkait.

## 1. Ringkasan

Dokumen ini merancang alur stok opname bulanan yang disetujui Owner dan laporan yang membandingkan **COGS aktual berbasis persediaan** dengan **HPP teoritis dari resep/penjualan**, beserta rincian selisih, waste, dan penyesuaian.

Pembelian tetap dilakukan sendiri oleh pengguna. Setelah barang dibeli, penerimaan dan biaya aktual dicatat di POS. Stok opname mencatat kuantitas fisik sebagai saldo penutupan yang terverifikasi. Opname tidak boleh menimpa stok berjalan secara naif: mutasi yang terjadi sesudah waktu hitung harus tetap dipertahankan.

Laporan ditujukan untuk kontrol operasional dan analisis manajemen. Laporan ini **bukan dengan sendirinya laporan keuangan atau pernyataan kepatuhan standar akuntansi/pajak**. Biaya tenaga kerja, sewa, utilitas, pajak, biaya pengiriman/landed cost yang tidak dicatat, serta rekonsiliasi pembayaran berada di luar COGS bahan pada spesifikasi ini.

## 2. Keputusan yang telah disepakati

1. Opname dilakukan **setiap akhir bulan kalender** dengan zona waktu outlet.
2. Opname mencakup **semua item inventaris aktif pada waktu cutoff**, termasuk item yang hitungan fisiknya nol. Item yang tidak dihitung tidak boleh diam-diam dianggap nol.
3. Staf/Barista boleh menyiapkan dan mencatat hitungan. **Owner meninjau dan menyetujui** sebelum penyesuaian stok dan penutupan bulan difinalkan.
4. Sebelum persetujuan, selisih kuantitas dan dampak nilai ditampilkan untuk ditinjau. Persetujuan mem-posting koreksi persediaan dan menutup periode.
5. Periode yang disetujui dikunci. Owner dapat membuka kembali dengan alasan; semua versi, aksi, aktor, dan waktu harus dapat diaudit.
6. Laporan memperlihatkan COGS aktual, HPP teoritis, serta selisih. Rumus dasar COGS aktual yang disepakati adalah nilai stok awal + penerimaan − nilai stok akhir. Waste dan selisih opname tetap dirinci terpisah dan termasuk dalam total nilai stok yang berkurang.
7. Refund atas pesanan selesai tidak otomatis memulihkan stok/HPP. Void saat masih diproses melepas reservasi, dan bukan pemakaian penjualan.
8. Saldo awal pertama harus berasal dari baseline fisik terverifikasi; penutupan suatu bulan menjadi saldo awal bulan berikutnya.

## 3. Konteks sistem yang sudah ada

Pemeriksaan kode/schema menunjukkan fondasi berikut telah tersedia:

- `InventoryItem` menyimpan `onHand`, `reservedQuantity`, `averageUnitCost`, unit dasar `GRAM`, `MILLILITER`, atau `EACH`, dan status aktif.
- Penerimaan dan penyesuaian mengubah proyeksi stok serta menulis `StockMovement` secara transaksional. Harga pokok memakai **weighted moving average / biaya rata-rata bergerak**.
- Ledger telah membedakan `RECEIPT`, `SALE_CONSUMPTION`, `WASTE`, dan `ADJUSTMENT`, serta menyimpan kuantitas, nilai, alasan, dan waktu pencatatan.
- Saat pesanan selesai, bahan berdasarkan resep/snapshot dikonsumsi dan mutasi `SALE_CONSUMPTION` ditulis. Pesanan yang masih diproses memiliki reservasi; void yang sah melepas reservasi.
- Refund adalah event finansial dan tidak mengembalikan persediaan secara otomatis.
- Snapshot resep dan komponen transaksi dipakai untuk pemakaian teoritis historis. Laporan rekonsiliasi yang ada membedakan konsumsi aktual yang tercatat, pemakaian teoritis resep, waste, adjustment, dan penerimaan.
- Penerimaan stok manual/supplier tersedia. Purchase order yang sekadar dibuat atau dipesan bukan bukti barang sudah diterima.
- **Belum ditemukan** entitas/alur opname dengan hitungan cutoff tersimpan, persetujuan Owner, closing balance persediaan, dan penguncian periode.

Laporan rekonsiliasi mutasi yang ada bukan pengganti opname fisik. `SALE_CONSUMPTION` adalah pemakaian yang dihitung dari resep saat pesanan diselesaikan, bukan pengukuran aktual saat barista menuang bahan. Selisih kuantitas fisik terhadap saldo sistem tetap diperlukan untuk menemukan waste, salah takar, kehilangan, atau mutasi yang terlewat.

## 4. Tujuan dan bukan tujuan

### Tujuan

- Menyimpan saldo fisik dan nilai persediaan pada cutoff bulanan.
- Menghasilkan penyesuaian stok yang aman, dapat diaudit, dan tidak menghapus pergerakan setelah cutoff.
- Menyediakan laporan outlet per bulan yang bisa ditelusuri sampai item, penerimaan, konsumsi, waste, adjustment, dan hitungan fisik.
- Membandingkan COGS/penurunan nilai persediaan dengan HPP teoritis dari transaksi yang selesai.
- Memastikan cup dan sedotan (bila stoknya dikelola aplikasi) tercatat sebagai item inventaris, pembelian per pak dikonversi ke satuan dasar, dan biaya masuk ke HPP menu yang memakai kemasan tersebut.
- Menandai periode atau item yang datanya belum lengkap alih-alih menampilkan angka seolah-olah pasti.

### Bukan tujuan versi awal

- Otomatis membeli bahan, menghubungkan supplier/e-commerce, atau membayar invoice. Pengguna berbelanja sendiri dan memasukkan penerimaan.
- Menghitung labor cost, sewa, listrik, biaya operasional lain, pajak, atau profit bersih.
- Mengklaim kepatuhan penuh pada SAK/IFRS/PSAK, pajak, atau kebijakan akuntansi tertentu.
- Mendukung multi-gudang, transfer antar outlet, lot valuation/FEFO lengkap, atau alokasi ongkos angkut/bea masuk ke item, kecuali ditambahkan dalam spesifikasi lanjutan.
- Menganggap variance opname sebagai waste yang pasti. Variance adalah sinyal untuk ditelusuri; penyebabnya belum tentu diketahui.
- Mengubah kebijakan refund atau mengembalikan stok otomatis.

## 5. Definisi dan istilah

| Istilah | Definisi dalam fitur ini |
| --- | --- |
| Cutoff | Satu waktu penutupan bulan dalam zona waktu outlet; kuantitas/nilai opname berlaku pada waktu tersebut. |
| Saldo buku | Kuantitas dan nilai yang diproyeksikan sistem dari saldo sebelumnya ditambah/dikurangi ledger sampai cutoff. |
| Hitungan fisik | Kuantitas nyata yang dicatat petugas opname untuk satu item pada cutoff. Nol harus dimasukkan secara eksplisit. |
| Saldo penutupan | Kuantitas fisik dan nilai yang disetujui Owner sebagai saldo akhir bulan. |
| COGS aktual / penurunan nilai persediaan | Nilai persediaan awal ditambah penerimaan bersih dan penambahan non-pembelian yang relevan, dikurangi saldo akhir terverifikasi. Total ini dapat mencakup bahan terjual, waste, dan selisih lain; rincian wajib menyatakan komponennya. |
| HPP teoritis penjualan | HPP per porsi yang tersimpan pada snapshot order × jumlah unit menu yang diselesaikan, memakai komposisi resep historis pada transaksi. |
| Variance fisik | Selisih nilai/kuantitas antara stok buku pada cutoff dan hitungan fisik. Variance tidak mengidentifikasi penyebab dengan sendirinya. |
| Waste tercatat | Stok yang secara eksplisit dikeluarkan melalui gerakan `WASTE`, misalnya kedaluwarsa atau dibuang. |

## 6. Aturan waktu, cutoff, dan kalender

- Periode adalah bulan kalender lokal outlet, dari awal bulan inklusif sampai awal bulan berikutnya eksklusif. Snapshot menyimpan zona waktu outlet serta timestamp cutoff yang setara UTC.
- Contoh: untuk outlet `Asia/Jakarta`, penutupan Oktober berlaku sampai 31 Oktober 23:59:59.999 lokal; batas eksklusif periode berikutnya adalah 1 November 00:00 lokal.
- Penerimaan dihitung pada saat barang diterima/dicatat sebagai receipt, bukan saat purchase order dibuat. Purchase order `DRAFT`, `ORDERED`, atau barang yang belum diterima tidak menambah saldo persediaan aktual.
- Pergerakan setelah cutoff tidak boleh masuk ke saldo penutupan periode yang sama. Pergerakan tersebut harus tetap memengaruhi stok berjalan dan periode berikutnya.
- Draft opname dapat dikerjakan setelah cutoff. Setiap draft merekam `cutoffAt`, `countStartedAt`/waktu hitung per item bila diperlukan, dan aktor agar jelas tanggal ekonomi saldo yang dihitung.
- Daftar item opname harus mencerminkan inventaris aktif pada cutoff. Pilihan implementasi yang disarankan: draft/roster disiapkan sebelum atau tepat pada cutoff; bila draft baru dibuat setelah cutoff, sistem harus dapat merekonstruksi status item pada cutoff. Schema saat ini hanya memiliki `isActive` terkini (tanpa riwayat status), sehingga item yang diarsipkan setelah cutoff berisiko hilang dari roster historis. Jangan mengecualikan item tersebut diam-diam; simpan snapshot roster saat cutoff atau tambahkan jejak lifecycle yang diperlukan.
- Jika persetujuan terlambat, sistem menghitung selisih terhadap saldo buku pada cutoff, lalu menerapkan selisih itu pada saldo live dengan mempertahankan net movement setelah cutoff. Bentuk dasarnya:

  `adjustmentQty = countedQtyAtCutoff - bookQtyAtCutoff`

  `liveQtyAfterApproval = currentLiveQty + adjustmentQty`

  Ini ekuivalen dengan `countedQtyAtCutoff + netMovementsAfterCutoff`, selama tidak ada konflik/ledger yang hilang. Persetujuan memakai transaksi serializable/locking atau mekanisme konsistensi setara.
- Jika ada penerimaan/penjualan/adjustment bersamaan saat Owner menyetujui dan ledger berubah, sistem harus menghitung ulang dan meminta review ulang bila variance berubah; jangan melakukan overwrite diam-diam.

## 7. Alur stok opname bulanan

### 7.1 Buat draft

1. Pengguna yang berwenang memilih periode bulan dan outlet (outlet tetap berasal dari sesi terautentikasi, tidak dipercaya dari payload).
2. Sistem membuat satu draft per outlet/periode, dengan idempotensi dan constraint agar tidak ada dua opname aktif yang dapat menutup periode sama.
3. Baris dibuat dari seluruh inventaris aktif pada cutoff, menyimpan identitas/kode/nama/unit sebagai snapshot. Item yang baru dibuat atau dinonaktifkan kemudian tetap diperlakukan sesuai statusnya **pada cutoff**.
4. Setiap baris menunjukkan saldo buku cutoff, biaya/unit yang digunakan untuk estimasi nilai, kolom jumlah fisik, variance unit/nilai, dan kelengkapan biaya.
5. Item dengan shelf-life/package tracking dihitung dalam unit dasar yang sama seperti resep (gram/ml/pcs), menjumlah isi stok terbuka dan tersegel tanpa double-count antara paket dan unit dasar. Stok yang kedaluwarsa/tidak layak tetapi masih secara fisik ada harus dapat ditandai terpisah sebagai tidak layak jual/waste; perlakuan nilai dan approval akhirnya perlu disetujui sebelum implementasi.
6. Baris belum dihitung tetap berstatus belum lengkap; tidak diubah menjadi nol otomatis.

### 7.2 Masukkan dan tinjau hitungan

- Staf/Barista dapat memasukkan atau memperbarui hitungan pada draft. Sistem mencatat siapa dan kapan melakukan perubahan.
- Validasi mengikuti unit dasar item: `EACH` harus bilangan bulat; `GRAM`/`MILLILITER` menerima presisi desimal yang didukung model.
- Sistem menghitung variance kuantitas (`fisik - buku`) dan dampak nilai. Nilai dampak harus memakai biaya unit pada cutoff, bukan harga beli saat ini yang mungkin berubah setelah cutoff.
- Owner melihat ringkasan jumlah item, belum dihitung, variance positif/negatif, biaya tak diketahui, nilai perubahan stok, dan alasan/keterangan staf.
- Nilai biaya nol/tidak diketahui atau item yang tidak punya saldo awal valid tidak boleh dianggap gratis. Draft tetap menampilkan status biaya belum lengkap.

### 7.3 Persetujuan dan penyesuaian

- Hanya Owner dengan akses Owner yang aktif dapat menyetujui atau membuka kembali periode.
- Owner tidak dapat menyetujui sebelum semua baris roster memiliki hitungan fisik eksplisit (termasuk nol). Baris yang tidak relevan tidak dihapus; bila item ternyata tidak ada/diarsipkan, hal itu harus tetap dapat ditelusuri melalui snapshot roster dan catatan.
- Persetujuan atomik: validasi ulang ledger dan cutoff, buat mutasi adjustment untuk selisih, simpan snapshot jumlah/nilai/unitCost per item, simpan aktor/waktu/alasan, dan kunci periode.
- Jangan membuat adjustment bernilai ganda: operation key/idempotency harus mengidentifikasi periode, revisi, dan item.
- Koreksi hitungan tidak mengubah mutasi lama. Setelah Owner membuka periode dengan alasan, buat revisi baru dan adjustment kompensasi/penyesuaian yang dapat ditelusuri; jangan menghapus audit trail.
- Jika periode lama dibuka kembali setelah periode selanjutnya disetujui, tandai periode berikutnya sebagai perlu ditinjau/dihitung ulang. Jangan otomatis mengubah laporan yang telah disetujui tanpa revisi/audit.

## 8. Valuasi persediaan dan rumus laporan

### 8.1 Metode biaya

- V1 mengikuti nilai `averageUnitCost` dari **weighted moving average** yang ada pada setiap penerimaan/penambahan biaya.
- Snapshot opname harus membekukan unit cost dan nilai stok pada cutoff. Tidak boleh menghitung ulang laporan historis memakai `averageUnitCost` terkini.
- Penerimaan yang dihitung adalah kuantitas dan `valueDelta` ledger receipt yang berhasil diposting dalam rentang cutoff. Jika ongkos kirim/biaya landed tidak dialokasikan ke item di aplikasi, laporan tidak boleh mengklaim biaya pembelian fully landed.
- Semua kalkulasi internal memakai decimal sesuai presisi persistence (biaya unit dua angka desimal dan kuantitas tiga desimal); total IDR ditampilkan dengan aturan pembulatan yang konsisten, didokumentasikan, dan diuji. Hindari floating point sebagai sumber nilai akuntansi final.

### 8.2 Saldo awal dan nilai akhir

- Saldo awal bulan adalah closing snapshot yang disetujui untuk bulan sebelumnya. Untuk bulan pertama, Owner membuat baseline fisik terverifikasi sebelum/di awal bulan pertama. Tanpa baseline, nilai COGS aktual diberi status **belum tersedia**, bukan dihitung dari nol.
- Stok akhir adalah kuantitas fisik yang disetujui × biaya per unit pada cutoff. Perhitungan perlu memperhitungkan saldo dan biaya rata-rata historis sampai cutoff.
- Item yang tidak punya cost yang diketahui/positif, snapshot historis, atau saldo awal yang dapat dipertanggungjawabkan ditandai sebagai coverage tidak lengkap; total yang terpengaruh ditandai provisional atau tidak ditampilkan sebagai angka final.
- Perlu ditetapkan cara menilai stok negatif/selisih fisik sebelum periode pertama: rekomendasi adalah jangan menyetujui nilai final jika unit cost tidak dapat dipertanggungjawabkan, dan minta Owner meninjau biaya/baseline dahulu.

### 8.3 COGS aktual

Rumus tampilan utama per outlet/periode:

```text
Nilai stok awal
+ nilai penerimaan barang yang benar-benar diterima selama periode
+ penambahan persediaan non-pembelian yang disetujui (jika ada)
- nilai stok akhir fisik yang disetujui
= nilai persediaan yang berkurang / COGS aktual operasional
```

- Formula ini menangkap total penurunan persediaan, sehingga dapat mencakup bahan yang dipakai untuk penjualan, waste, dan kehilangan/variance yang belum teridentifikasi. Karena itu, laporan juga harus memisahkan komponen yang tercatat: konsumsi penjualan, waste eksplisit, adjustment, dan selisih opname.
- Penambahan adjustment positif (misalnya stok ditemukan) harus mengurangi total depletion melalui komponen penambahan non-pembelian; jangan dilabeli sebagai pembelian.
- Nilai penerimaan bersih dan nilai penambahan/penyesuaian dipresentasikan terpisah agar pengguna dapat menelusuri rekonsiliasi saldo.
- Label “COGS aktual” harus disertai catatan “biaya bahan/persediaan operasional berdasarkan saldo opname; bukan full product cost atau laporan akuntansi tersertifikasi”.

### 8.4 HPP teoritis penjualan

```text
HPP teoritis penjualan = Σ (HPP snapshot per menu pada transaksi × kuantitas menu yang selesai)
```

- Gunakan HPP dan komposisi resep snapshot historis transaksi, bukan master recipe atau biaya bahan yang sekarang.
- Pesanan yang masih `PROCESSING` dan berhasil di-void sebelum selesai tidak masuk pemakaian penjualan.
- Pesanan `COMPLETED` tetap memiliki HPP jika kemudian direfund; refund uang tidak mengembalikan bahan yang telah dibuat/digunakan.
- HPP snapshot yang null/tidak lengkap tetap dihitung sebagai coverage tidak lengkap; jangan menggantinya dengan HPP saat ini.
- Modifiers/subresep yang dipilih pada transaksi harus mengikuti transaction components historis. Perbandingan recipe-theoretical vs `SALE_CONSUMPTION` saat ini memvalidasi resep terhadap konsumsi ledger; itu tidak membuktikan takaran fisik aktual.
- Cup (dan tutup jika akan dikelola) dimasukkan sebagai bahan resep wajib untuk menu/ukuran yang benar-benar menggunakannya. Cup dengan ukuran berbeda adalah item inventaris berbeda agar biaya tidak tercampur.
- Sedotan masuk HPP dan mengurangi stok hanya jika kebijakan layanan menyatakan selalu diberikan atau pilihan sedotan direkam sebagai modifier/opsi pesanan. Rekomendasi awal: sedotan opsional bila pelanggan dapat menolak; keputusan ini masih perlu dikonfirmasi. Jangan mengurangi sedotan otomatis berdasarkan asumsi yang tidak tercatat.
- Karena biaya menu mungkin termasuk pajak/discount/service-charge policy, gross profit bukan bagian dari angka final COGS dalam versi awal. Jika laporan menampilkan net sales atau margin, definisikan secara eksplisit apakah pendapatan mengecualikan pajak, diskon, refund, service charge dan rounding; jangan mencampurnya dengan total tender.

### 8.5 Kemasan per porsi (cup dan sedotan)

- Cup dan sedotan adalah `InventoryItem` biasa dengan unit dasar `EACH`; ukur/simpan dalam pcs, bukan dalam unit pak. Gunakan item terpisah untuk ukuran/jenis berbeda, misalnya `Cup 12 oz` dan `Cup 16 oz`.
- Pembelian per pak/karton harus dikonversi saat penerimaan menjadi kuantitas unit dasar. Contoh: 5 pak × 100 cup/pak = 500 pcs. Total harga pembelian dibukukan sekali; biaya rata-rata per cup menjadi total nilai persediaan dibagi unit yang diterima sesuai metode moving average. Jangan membukukan nilai pembelian sekali sebagai paket lalu sekali lagi sebagai pcs.
- Penerimaan yang dicatat sendiri oleh Owner/Barista tetap merupakan sumber transaksi; fitur tidak membuat PO atau belanja otomatis. Jika UI menerima jumlah pak, wajib menampilkan konversi jumlah pcs dan total biaya sebelum posting.
- Cup harus ditambahkan ke resep menu/varian ukuran yang menggunakannya dengan kuantitas yang benar per porsi (umumnya 1 pcs). Tidak setiap menu harus memakai SKU cup yang sama.
- Sedotan hanya dikaitkan ke resep jika selalu diberikan. Bila opsional, kaitkan dengan pilihan/modifier seperti “pakai sedotan” dan pastikan modifier yang terpilih tersimpan di order snapshot serta hanya pemilihan tersebut yang mengurangi satu pcs sedotan.
- Opname menghitung stok kemasan dalam pcs; jumlah paket tersegel dapat dimasukkan sebagai konversi ke pcs, dengan sisa kemasan terbuka ikut dihitung. Paket yang sudah dikonversi tidak boleh dihitung lagi sebagai kuantitas tambahan.
- Jika cup/sedotan terdaftar tapi belum dipakai di resep, nilainya tetap tercakup pada nilai persediaan aktual dan opname, namun tidak muncul pada HPP teoritis penjualan. Laporan menunjukkan coverage agar item inventaris yang belum diresepkan terlihat.

### 8.6 Variance dan analisis

Laporan harus membedakan setidaknya dua makna “selisih”:

1. **Variance opname fisik**: `hitungan fisik - saldo buku pada cutoff`, dalam unit dan nilai. Ini menangkap perbedaan nyata inventaris terhadap catatan.
2. **Variance konsumsi teoritis vs ledger**: perbandingan antara kuantitas resep historis dan mutasi `SALE_CONSUMPTION`. Ini menguji konsistensi snapshot/reservasi/ledger, bukan ketepatan takaran nyata saat produksi.

Laporan bulanan menyandingkan nilai COGS aktual dengan HPP teoritis penjualan. Selisih nilainya berguna sebagai sinyal investigasi, tetapi tidak boleh diberi label waste secara otomatis: perbedaan waktu cutoff, item tanpa resep, resep tidak lengkap, data lama, item non-menu, waste, koreksi, atau biaya tidak lengkap dapat menjelaskannya.

## 9. Refund, void, waste, dan penerimaan

- **Void `PROCESSING`:** lepaskan reservation; tidak ada `SALE_CONSUMPTION`; tidak masuk HPP teoritis penjualan final. Jika pesanan ternyata sudah dibuat secara fisik sebelum void, kejadian itu harus dicatat sebagai waste/adjustment operasional terpisah.
- **Refund `COMPLETED`:** event finansial menurunkan penerimaan/net sales sesuai alokasi refund. HPP dan stok tidak dibalik otomatis karena produk diasumsikan telah diproduksi/diberikan.
- **Refund barang belum dibuat/dikembalikan layak jual:** belum ada alur khusus yang mengaitkan refund dengan penerimaan stok. Petugas wajib melakukan adjustment stok eksplisit dengan alasan sampai fitur reason-coded return diputuskan/dibangun. Jangan gunakan refund saja sebagai bukti stok kembali.
- **Waste:** gerakan `WASTE` mengurangi stok dengan alasan dan nilainya; tetap bagian dari total depletion COGS operasional dan disajikan sebagai baris/komponen tersendiri.
- **Penerimaan:** hanya barang yang benar-benar diterima dan diposting masuk. Pengguna memasukkan kuantitas diterima dan total/biaya; aplikasi memperbarui average cost sebagaimana alur yang ada. Untuk kemasan yang dibeli per pak, jumlah pak × pcs per pak harus diubah menjadi pcs dan ditinjau sebelum posting.
- **Kemasan per porsi:** cup/sedotan tidak memperoleh jalur stok terpisah; keduanya memakai inventory ledger dan unit dasar yang sama agar masuk opname bulanan. Biayanya masuk HPP teoritis hanya pada resep/modifier menu yang memakainya.

## 10. Spesifikasi keluaran laporan

### 10.1 Ringkasan bulanan

Tampilkan:

- Outlet, periode lokal, zona waktu, cutoff, waktu pembuatan laporan, status (draft/provisional/final/reopened), revisi, dan siapa yang menyiapkan/menyetujui.
- Coverage opname: jumlah item aktif pada cutoff, item dihitung, belum dihitung, item tanpa cost valid.
- Nilai stok awal, nilai penerimaan, penambahan non-pembelian, nilai stok akhir, COGS aktual operasional.
- HPP teoritis penjualan dan coverage HPP. Net sales/refund dapat disertakan sebagai konteks terpisah setelah definisi revenue/tax/refund disepakati; gross profit/margin bukan angka final dalam versi awal.
- Waste tercatat, adjustment bersih, variance opname kuantitas/nilai, dan selisih COGS aktual versus HPP teoritis.
- Peringatan bahwa COGS operasional meliputi waste/selisih dan tidak mencakup labor/overhead/landed cost yang tidak dicatat.

### 10.2 Rincian per item inventaris

Satu baris per item dengan:

- ID/kode/nama historis, kategori, unit dasar.
- Kuantitas dan nilai stok awal.
- Penerimaan kuantitas/nilai dan perubahan biaya rata-rata.
- Untuk kemasan, konversi pak-ke-pcs dan pemakaian penjualan teoritis/aktual jika tersedia.
- Pemakaian penjualan teoritis dan aktual tercatat jika tersedia.
- Waste tercatat, adjustment tambah/kurang, book quantity di cutoff.
- Hitungan fisik, selisih kuantitas, biaya/unit cutoff, nilai selisih, nilai stok akhir.
- Alasan variance/adjustment dan coverage/status data.

### 10.3 Audit/detail transaksi

- Ekspor detail opname per item, aktor dan waktu, perubahan draft, keputusan Owner, alasan persetujuan/pembukaan kembali, versi snapshot, dan mutasi koreksi terkait.
- Ekspor detail receipts, `SALE_CONSUMPTION`, `WASTE`, `ADJUSTMENT`, transaksi/refund terkait, serta formula agregat yang dapat direkonsiliasi.
- Ekspor harus memakai snapshot periode yang disetujui; bukan mengambil nilai master terkini untuk merekonstruksi angka final.
- Batas ukuran/pagination/unduhan mengikuti pola export yang ada. Tidak boleh memotong baris secara diam-diam; tampilkan kegagalan yang jelas jika batas dilampaui.

## 11. Alur layar/API konseptual

Ini kontrak konseptual untuk dirinci saat implementation planning; nama final endpoint/DTO/schema belum dibekukan.

1. **Owner/Inventory → Opname Bulanan:** pilih periode, lihat atau mulai draft.
2. **Daftar item:** cari/filter, input hitungan fisik, tandai nol dengan eksplisit, simpan draft dan lanjutkan belakangan.
3. **Review Owner:** ringkasan variance, nilai, biaya tidak diketahui, item belum dihitung, pergerakan sejak cutoff, catatan staf.
4. **Approve close:** konfirmasi tindakan irreversibel untuk revisi tersebut; tulis snapshot, adjustment, audit event, dan saldo penutupan secara atomik.
5. **Buka kembali:** hanya Owner; wajib alasan; membuat revisi baru atau status revisi yang jelas.
6. **Laporan COGS:** pilih bulan; status/coverage terlihat; tampilkan ringkasan, per-item, rekonsiliasi dan ekspor.
7. Endpoint baca/tulis mengikat outlet dari identitas sesi. Barista tidak dapat memanggil API persetujuan atau membuka periode walaupun mengubah request client.

## 12. Data dan audit yang diperlukan

Entitas baru yang mungkin diperlukan (nama ilustratif, bukan keputusan schema final):

- `MonthlyStocktake`: outlet, periode lokal, zona waktu, cutoff, status, revision, baseline/prior close reference, prepared/approved/reopened actor/timestamp/reason, idempotency.
- `MonthlyStocktakeLine`: snapshot item/kategori/unit, book quantity/value at cutoff, counted quantity, unit cost at cutoff, variance quantity/value, cost completeness, count actor/time/note.
- Event/audit immutable untuk submit/approve/reopen/revise dan koreksi terkait; atau mekanisme append-only yang memenuhi jejak setara.
- Snapshot nilai penutupan per item diperlukan untuk laporan historis yang stabil dan untuk saldo awal periode berikutnya.

Kebutuhan integritas:

- Unik per outlet, bulan, dan revisi aktif; mencegah dua close final yang bersaing.
- Foreign key outlet-scoped dan idempotensi pada approval/posting.
- Approval serta stock adjustments dan closing snapshots berada pada satu batas transaksi yang konsisten.
- Jangan menghapus/rewrite movement yang sudah diposting; koreksi harus berupa event baru.
- Siapkan strategi ledger yang berubah setelah cutoff dan laporan yang diminta untuk periode historis.

## 13. Akses dan kontrol

| Aksi | Barista/staf | Owner mode |
| --- | --- | --- |
| Membaca daftar/opname | Ya, outlet sendiri | Ya |
| Membuat/mengisi draft | Ya, outlet sendiri | Ya |
| Melihat rincian variance | Ya, untuk membantu pemeriksaan | Ya |
| Menyetujui/finalisasi close | Tidak | Ya |
| Membuka kembali periode | Tidak | Ya, alasan wajib |
| Mengedit snapshot final tanpa revisi | Tidak | Tidak |

Semua aksi mencatat aktor dari sesi server, bukan nilai actor dari payload. Kebutuhan izin ini lebih ketat daripada inventaris saat ini (Owner dan Barista sama-sama dapat mencatat receipt/adjustment), jadi endpoint opname baru wajib menegakkan pemisahan tugas di API.

## 14. Penanganan data tidak lengkap dan error

- Tanpa baseline awal terverifikasi: status COGS aktual “belum tersedia”. Jangan memakai nol sebagai saldo awal.
- Ada item aktif belum dihitung: opname belum dapat difinalisasi; tampilkan daftar item.
- Cost tidak diketahui/tidak positif atau snapshot historis tidak ada: status coverage parsial/provisional; tampilkan item dan nilai yang terdampak.
- Movement sesudah cutoff: jangan hilangkan. Gunakan perhitungan cutoff dan pertahankan net movement untuk stok live; berikan preview kepada Owner sebelum approve.
- Stok negatif, nilai tidak konsisten, reserved quantity yang melampaui fisik, atau pergerakan concurrent: tolak finalisasi dengan pesan yang dapat ditindaklanjuti; jangan memaksa close dengan nilai rekaan.
- Duplikasi request approval: idempotent, tidak menggandakan adjustment.
- Periode sudah locked: permintaan edit biasa ditolak. Buka kembali dengan alasan dan audit event.
- Refund tanpa alokasi kuantitas tidak mengubah stok. Data refund lama yang alokasi kuantitasnya tidak lengkap tidak dipakai untuk menginferensikan stok.

## 15. Kriteria penerimaan

### Kemasan cup/sedotan

- [ ] Kemasan yang dipilih terdaftar sebagai inventory dengan unit dasar `EACH`; SKU beda ukuran/jenis tidak tercampur.
- [ ] Penerimaan input pak/isi per pak/total biaya menampilkan konversi pcs dan harga satuan sebelum diposting; ledger dan moving average hanya bertambah sekali.
- [ ] Cup ditautkan hanya ke resep menu/ukuran yang memakai SKU tersebut, sehingga HPP dan pemakaian stok per transaksi sesuai kuantitas pcs.
- [ ] Jika sedotan opsional, transaksi tanpa pilihan sedotan tidak mengurangi stok atau HPP; pilihan sedotan yang diambil tersimpan di snapshot dan mengurangi satuan yang benar.
- [ ] Opname menghitung kemasan dalam pcs dan menangani pak tersegel serta sisa pak terbuka tanpa double count.

### Opname

- [ ] Membuat satu draft bulan outlet mengikut zona waktu outlet dan menyimpan cutoff.
- [ ] Draft berisi semua item yang aktif pada cutoff, termasuk item yang akan dihitung nol; item tak terhitung terlihat dan tidak otomatis dianggap nol.
- [ ] Kuantitas mengikuti presisi/unit; `EACH` hanya menerima bilangan bulat.
- [ ] Preview menunjukkan book quantity, physical count, variance quantity/value, biaya cutoff, coverage, dan gerakan setelah cutoff.
- [ ] Barista dapat menyimpan hitungan draft tetapi API menolak approve/reopen.
- [ ] Owner hanya dapat approve jika kelengkapan dan validitas lolos; approval atomik dan idempotent.
- [ ] Approval menyesuaikan stok tanpa menghapus movement sejak cutoff dan menyimpan saldo penutupan historis.
- [ ] Close terkunci; reopen perlu alasan dan membuat revisi/audit yang dapat ditelusuri.
- [ ] Reopen periode lama menandai close berikut yang bergantung padanya untuk review.

### Laporan

- [ ] Periode memakai batas kalender lokal yang benar dan timestamp/zone tercantum.
- [ ] Rumus nilai stok awal + receipt aktual + penambahan non-pembelian − stok akhir dapat direkonsiliasi per item dan total.
- [ ] Purchase order yang belum diterima tidak dihitung sebagai receipt.
- [ ] HPP teoritis menggunakan snapshot transaksi/recipe historis dan hanya completion yang benar; komponen kemasan historis ikut terhitung bila tercatat di resep/pilihan transaksi.
- [ ] Refund completion tidak otomatis mengurangi HPP/menambah stok; void processing tidak dihitung sebagai konsumsi final.
- [ ] Waste, signed adjustment, variance opname, theoretical usage, dan sale consumption dibedakan.
- [ ] Laporan historis tidak berubah setelah perubahan recipe/harga bahan sekarang; perubahan karena reopen menghasilkan revisi yang jelas.
- [ ] Coverage tidak lengkap tidak dilaporkan sebagai angka final tanpa penanda.
- [ ] Ekspor tidak memotong data diam-diam dan dapat dipakai menelusuri agregat.

### Verifikasi teknis

- [ ] Unit tests untuk rumus desimal, baseline, receipt, waste, adjustments positif/negatif, dan nilai penutupan.
- [ ] Tests untuk mutasi setelah cutoff, approval concurrency, idempotensi, reopen/revision, dan role access.
- [ ] Integration tests PostgreSQL untuk transaksi/constraint/ledger dan isolation antar outlet.
- [ ] API/controller tests untuk validasi DTO, authorization, timezone/periode, dan ekspor.
- [ ] Build, lint, seluruh test relevan, lalu pemeriksaan penggunaan melalui API/UI opname dan report.

## 16. Contoh rekonsiliasi ilustratif

Contoh sederhana satu item (angka untuk ilustrasi; belum termasuk pembulatan teknis):

- Saldo awal: 10 kg, nilai Rp1.000.000.
- Penerimaan yang benar-benar diterima: 5 kg, nilai Rp600.000.
- Stok fisik akhir yang disetujui: 6 kg, nilai Rp720.000.
- Nilai persediaan berkurang/COGS aktual operasional: Rp1.000.000 + Rp600.000 − Rp720.000 = **Rp880.000**.
- Jika HPP teoritis bahan terjual adalah Rp800.000, selisih Rp80.000 harus dijelaskan dari rincian waste, adjustment, perbedaan resep/porsi, cutoff, biaya, atau variance lain. Jangan menyebut seluruh Rp80.000 sebagai waste jika tidak ada bukti.

## 17. Rollout dan migrasi data

1. Jangan mengubah migration yang sudah diterapkan; tambah migration append-only.
2. Deploy dukungan schema/API sebelum UI menggunakan endpoint baru.
3. Sebelum baseline awal, daftar item kemasan (cup per ukuran dan sedotan sesuai kebijakan) harus dibuat dan resep menu diperbarui agar perbandingan periode pertama memasukkan biaya kemasan sejak tanggal mulai yang jelas.
4. Sebelum laporan bulan pertama ditandai final, lakukan baseline opname terverifikasi. Data `onHand` saat ini dapat ditampilkan untuk dibandingkan, tetapi tidak otomatis dipercaya sebagai baseline tanpa konfirmasi Owner.
5. Untuk data historis sebelum baseline/snapshot atau sebelum cup/sedotan masuk resep, tandai COGS bulanan belum tersedia/provisional atau coverage kemasan belum lengkap; jangan merekonstruksi pemakaian kemasan dari resep baru.
6. Jalankan opname percobaan pada outlet/test database, cocokkan ekspor, baru gunakan untuk menutup bulan operasional.
7. Pertahankan backup PostgreSQL dan uji restore di database terpisah. Jangan lakukan migrasi/test destruktif terhadap production.

## 18. Risiko, batasan, dan tindak lanjut

- **Biaya rata-rata bergerak bukan valuasi lot/FEFO penuh.** Pastikan nilainya cocok dengan kebijakan akuntansi yang dipakai usaha; konsultasikan ke akuntan bila angka dipakai untuk pembukuan resmi.
- **Receipt belum tentu mencakup seluruh landed cost.** Ongkir atau biaya pembelian lain yang tidak dialokasikan membuat nilai stok/HPP lebih rendah daripada total biaya ekonomi.
- **HPP resep bukan konsumsi fisik aktual.** Takaran berlebih, tumpahan saat produksi, konsumsi staf, dan pemberian gratis hanya tertangkap bila dicatat sebagai waste/adjustment atau mekanisme terpisah.
- **Satu biaya rata-rata per item** menyederhanakan lot berbeda dan tanggal kedaluwarsa; biaya historis cutoff harus dipreservasi.
- **Reopen bulan** dapat memengaruhi saldo awal dan laporan bulan berikutnya; chain invalidation/review harus dibuat jelas.
- **Opname kemasan** memakai unit dasar pcs dan harus menghindari double-count paket terbuka/segel. Cakupan dokumen ini mencakup pencatatan cup/sedotan serta pengaitan ke resep; keputusan tentang ukuran cup, tutup, dan sedotan opsional masih perlu dikonfirmasi sebelum implementasi.
- **Refund barang belum dibuat/dikembalikan** masih perlu proses reason-coded untuk stok kembali; jangan mengasumsikan semua refund berarti produk kembali.
- Laporan ini tidak mengalokasikan tenaga kerja, overhead, pajak, atau profit bersih.

## 19. Hal yang diminta untuk direview

1. Apakah label **“COGS aktual operasional / nilai persediaan berkurang”** cukup jelas, mengingat total mencakup waste dan variance, bukan hanya bahan yang berada di minuman terjual?
2. Apakah semua `ADJUSTMENT` positif harus dihitung sebagai penambahan non-pembelian dalam rumus, terpisah dari receipt pembelian?
3. Apakah baseline awal sebaiknya diwajibkan sebelum laporan periode pertama dapat diberi status final? Rekomendasi desain ini: ya.
4. Apakah reopening periode lama boleh dilakukan langsung, atau harus membuat periode sesudahnya terkunci sampai ditinjau ulang? Draf memilih menandai periode sesudahnya untuk review, bukan mengubahnya otomatis.
5. Apakah keluaran tahap pertama berupa ekspor Excel cukup, atau laporan juga perlu tersedia di layar/mobile?
6. Jika ada bahan kedaluwarsa/tidak layak yang masih fisik saat opname, apakah petugas harus menghitungnya terpisah sebagai waste/write-off, lalu mengeluarkannya dari stok layak jual?
7. Karena schema saat ini tidak menyimpan riwayat `isActive`, apakah opname harus disiapkan sebelum/tepat cutoff, atau Anda menginginkan kemampuan membuatnya setelah akhir bulan dengan roster historis yang tetap akurat?
8. Apakah sedotan selalu disertakan, atau opsional (dengan pilihan modifier “pakai sedotan” di POS)? Rekomendasi: opsional bila pelanggan boleh menolak.
9. Apakah tutup cup juga perlu dicatat sebagai item stok dan masuk resep, atau untuk tahap awal cukup cup dan sedotan?
10. Varian cup/gelas mana yang digunakan per menu/ukuran, dan satu pak berisi berapa pcs untuk masing-masing kemasan? Data kuantitas pak diperlukan untuk konversi saat penerimaan.
11. Apakah penerimaan perlu input jumlah pak dan harga per pak dengan preview konversi ke pcs, atau pengguna cukup mencatat total pcs dan total biaya? Rekomendasi: input jumlah pak, isi per pak, dan harga total, lalu tampilkan pcs terkonversi sebelum posting.

---

**Catatan:** Setelah dokumen disetujui, tahap berikutnya adalah membuat implementation plan terpisah, kemudian mengimplementasikan bertahap beserta migration, API, UI, audit, dan test. Tidak ada bagian dari spesifikasi ini yang mengklaim fitur telah tersedia sebelum dikembangkan dan diverifikasi.
