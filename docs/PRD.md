# Product Requirements Document — Hallo.Kafein POS

- **Status:** PRD produk untuk ditinjau dan menjadi acuan pengembangan.
- **Tanggal:** 3 Oktober 2026; status implementasi diverifikasi ulang 8 Oktober 2026.
- **Status produk:** dokumen ini mendefinisikan sasaran/kriteria MVP; bagian “kondisi implementasi” membedakan fitur yang telah dibuat dari sasaran produk berikutnya.
- **Platform utama:** Android (ponsel dan tablet); Flutter.
- **Pengguna sasaran:** coffee shop independen yang mengelola pembelian bahan sendiri.
- **Prinsip produk:** kasir yang tetap dapat mencatat transaksi ketika internet tidak stabil; data tersinkron dengan aman; analitik ditingkatkan setelah ada data nyata yang berkualitas.
- **Referensi:** [roadmap pengumpulan data](ROADMAP-DATA-COFFEE-SHOPS.md), [desain UI kasir](superpowers/specs/2026-10-01-kasir-mvp-frontend-design.md), [arsitektur](Architecture.md), [Design System](DESIGN-SYSTEM.md).

## 1. Ringkasan produk

Hallo.Kafein POS adalah aplikasi kasir Android untuk coffee shop. Produk membantu staf mencatat pesanan dan pembayaran secara operasional, mengelola antrean minuman, serta menyimpan transaksi secara lokal ketika jaringan tidak tersedia. Ketika koneksi kembali, transaksi dapat dikirim ke server tanpa membuat duplikasi.

Produk **bukan** payment gateway, ERP/procurement purchase-order, sistem akuntansi, atau aplikasi forecasting pada tahap MVP. Coffee shop tetap membeli bahan sendiri. POS sudah menyertakan Inventory operasional bahan/resep untuk outlet; itu bukan pengelolaan PO atau pembelian otomatis. Forecasting dan rekomendasi lintas outlet baru dipertimbangkan setelah data transaksi dikumpulkan dengan izin dan kualitas yang terukur. Harga rekomendasi resep dari HPP (margin default 60%) adalah fitur operasional lokal; perubahan harga/margin menu dilakukan Owner.

## 2. Masalah yang diselesaikan

Coffee shop membutuhkan alur pencatatan penjualan yang cepat dan dapat diandalkan di jam ramai, termasuk ketika internet terputus. Pencatatan lokal yang tidak tersinkron dengan baik berisiko kehilangan atau menggandakan order; laporan yang mencampur transaksi tertunda dengan data server dapat menyesatkan. Aplikasi menyediakan satu alur kasir, antrean, penyimpanan lokal, serta status sinkronisasi yang jelas.

## 3. Sasaran dan bukan sasaran

### Sasaran MVP

1. Memungkinkan kasir memilih menu, opsi/modifier, kuantitas, dan mencatat order.
2. Mencatat metode pembayaran **Tunai** atau **QRIS secara manual** tanpa mengklaim konfirmasi provider.
3. Mendukung pencatatan order lokal ketika offline dan retry sinkronisasi idempoten ketika online.
4. Mengelola status antrean Diproses/Selesai dan melihat transaksi/laporan yang tersedia.
5. Menyediakan akses Owner/Barista sesuai kemampuan server dan batas akses yang ditampilkan aplikasi.
6. Menyiapkan data operasional minimum yang dapat direkonsiliasi dan, setelah kebijakan disetujui, dapat dipakai dalam pilot analitik.

### Bukan sasaran MVP

- Integrasi payment gateway, QRIS dinamis, settlement otomatis atau penyimpanan data kartu.
- Pengelolaan pemasok, purchase order, atau kewajiban mencatat kepada siapa coffee shop berbelanja.
- Forecasting, rekomendasi harga/stok, keputusan otomatis, atau klaim ML sebelum data cukup.
- CRM atau profil pelanggan; jangan kumpulkan identitas pelanggan kecuali ada kebutuhan produk yang disepakati terpisah.
- SaaS multi-merchant/grup multi-outlet sebelum model organisasi, akses, isolasi dan persetujuan dirancang.
- Menganggap rancangan konseptual di diagram sebagai fitur yang sudah tersedia.

Inventory UI, supplier/penerimaan stok dan pengelolaan resep telah tersedia pada aplikasi/API saat ini, tetapi merupakan tambahan operasional yang status prioritas MVP-nya belum ditetapkan oleh PRD ini. Kehadiran implementasi bukan berarti kriteria rilis MVP berubah otomatis. Refund/void dan rekonsiliasi kas belum tersedia dan memerlukan keputusan prioritas produk tersendiri.

### Kondisi implementasi yang sudah diverifikasi (8 Oktober 2026)

- Aplikasi Flutter memiliki Inventory UI untuk Owner dan Barista: bahan/biaya/HPP, resep, supplier, penerimaan, adjustment, paket tersegel/terbuka, serta riwayat stok.
- Resep dapat dihubungkan ke menu yang ada atau menyimpan resep sekaligus membuat menu tertaut. API merekomendasikan harga dari HPP dengan target margin default 60%; hanya Owner yang dapat menetapkan margin/harga menu.
- Pembayaran QRIS dicatat manual, tidak diverifikasi oleh payment provider. Order menyimpan satu metode pembayaran dan fulfillment berstatus `PROCESSING` atau `COMPLETED`.
- Refund/void, payment ledger/multi-tender, payment-provider integration, reservations/FEFO konsumsi order, purchase order, produksi batch subresep, versioning menu/resep, dan BI/ML belum tersedia.

Inventory saat ini tersedia untuk operasi, tetapi tidak menjadi tambahan acceptance criteria rilis MVP tanpa keputusan scope produk.

## 4. Pengguna dan pekerjaan utama

### Barista/Kasir

- Masuk dengan akun yang disediakan Owner.
- Melihat katalog menu outlet dan status tersedia.
- Membuat order dengan modifier dan quantity yang benar.
- Mencatat pembayaran tunai (termasuk uang diterima/kembalian) atau QRIS manual.
- Melanjutkan operasi lokal ketika offline dan mengetahui order belum terkirim.
- Memproses antrean dan menandai pesanan selesai.

### Owner

- Masuk ke tampilan kasir dengan hak terbatas secara default; membuka fungsi Owner melalui mekanisme otorisasi yang dikonfigurasi server.
- Mengatur menu/harga dan melihat informasi bisnis sesuai otorisasi yang tersedia.
- Memantau status sinkronisasi, kegiatan outlet, dan laporan yang didukung data.
- Mengelola bahan/resep dan supplier/penerimaan pada Inventory aktif; menentukan harga menu dan margin resep hanya sebagai Owner.
- Memutuskan apakah outlet ikut pilot analitik lintas coffee shop setelah diberi penjelasan yang memadai.

### Administrator/Operator produk (masa depan)

Belum didefinisikan sebagai role aplikasi saat ini. Akses operasional terpusat ke data lintas outlet harus dirancang terpisah dengan hak minimum dan audit.

## 5. Cakupan fungsional

### 5.1 Katalog dan keranjang

- Tampilkan menu aktif yang berasal dari katalog outlet; demo lokal harus diberi label demo dan dipisah dari akun server.
- Cari/filter produk dan pilih opsi/modifier yang tersedia.
- Tambah, ubah jumlah, edit pilihan, hapus baris, dan tampilkan ringkasan harga.
- Simpan snapshot item/harga/modifier pada order agar perubahan menu di masa depan tidak mengubah histori.
- Tampilkan state loading, kosong, error dan unavailable secara eksplisit.

### 5.2 Checkout/pembayaran manual

- Tunai: input nominal diterima, hitung kembalian, dan jangan izinkan nominal kurang dari total.
- QRIS: simpan metode yang dipilih operator. UI tidak boleh menampilkan seolah QRIS diverifikasi otomatis.
- Harga dan total harus dihitung/diperiksa server untuk order online; input harga dari klien tidak dipercaya sebagai sumber harga.
- Pajak 11% saat ini dihitung dari subtotal setelah diskon (tanpa service charge); validasi kebijakan pajak dan rounding dengan pemilik bisnis sebelum transaksi produksi.
- Tidak menyimpan kredensial pembayaran atau data kartu.

### 5.3 Order, antrean, dan riwayat

- Order memiliki ID stabil/idempotency key per outlet dan menyimpan snapshot item serta total.
- Order lokal harus bertahan melewati restart aplikasi dan menunjukkan status pending/synced/failed.
- Retry aman dan tidak menggandakan order; kegagalan server ditampilkan dengan aksi pemulihan yang sesuai.
- Antrean menampilkan item, modifier, waktu, metode pembayaran, dan status fulfillment.
- Riwayat/laporan membedakan data lokal tertunda dari data yang sudah dikonfirmasi server.
- Status fulfillment saat ini terbatas `PROCESSING` dan `COMPLETED`; void/refund tidak dianggap tersedia sampai ada alur dan event eksplisit.

### 5.4 Akun dan batas akses

- Identitas role/outlet berasal dari sesi server, bukan pilihan role bebas di request.
- Pemisahan data server menggunakan outlet yang berasal dari sesi autentikasi.
- Owner-only data harus tersembunyi sekaligus ditolak API untuk Barista.
- Logout harus menghapus akses lokal segera, walaupun pencabutan sesi server gagal karena jaringan.

### 5.5 Data, laporan, dan analitik bertahap

- Fase pertama menyediakan laporan deskriptif atas data yang telah tersimpan, dengan rentang dan freshness yang jelas.
- Catat waktu transaksi perangkat dan waktu penerimaan server secara terpisah sebelum analitik lintas outlet; gunakan zona waktu/tanggal bisnis yang eksplisit.
- Simpan hanya data yang diperlukan. Jangan menambahkan identitas pelanggan tanpa kebutuhan dan persetujuan yang disepakati.
- Forecasting/rekomendasi bukan acceptance criterion MVP. Keputusan implementasinya bergantung pada kualitas pilot, kasus pakai dan evaluasi terhadap baseline.

## 6. Kebutuhan nonfungsional

- **Konsistensi:** idempotensi order mencegah duplikasi akibat retry; server memvalidasi katalog dan nominal.
- **Offline:** penyimpanan lokal native harus persisten; status “lokal” tidak boleh disamakan dengan “tersimpan di server”.
- **Keamanan:** HTTPS di produksi, secret di konfigurasi server, token sesi disimpan melalui secure storage platform, akses API outlet-scoped, dan tidak ada secret di client.
- **Privasi:** minimisasi data, pemisahan data tenant, tujuan penggunaan yang transparan, masa retensi, kontrol akses, prosedur ekspor/penghapusan sesuai kebijakan, serta persetujuan sebelum analitik lintas outlet.
- **Auditabilitas:** perubahan penting dan event transaksi tidak boleh mengubah arti snapshot penjualan sebelumnya.
- **Kegunaan:** UI adaptif untuk ponsel/tablet, target sentuh nyaman, empty/error/offline state jelas, aksesibilitas tidak bergantung pada warna saja.
- **Kualitas:** analyzer, unit/widget/API tests, uji migrasi pada PostgreSQL disposable, dan pengujian end-to-end Android pada perangkat/emulator sebelum rilis.

## 7. Alur inti dan acceptance criteria MVP

### A. Checkout online

- Menu dan harga berasal dari outlet yang sedang terautentikasi.
- Kasir dapat membuat order, menghitung tunai/kembalian, atau memilih pencatatan QRIS manual.
- Order tersimpan server sekali; retry dengan idempotency key sama tidak menggandakan data.
- Riwayat menunjukkan metode, snapshot order, total, waktu, dan status.

### B. Checkout offline dan pemulihan

- Dengan jaringan API diputus, order tersimpan di outbox lokal native dan UI menyatakan belum tersinkron.
- Setelah jaringan pulih, retry menghasilkan tepat satu order server dan status menjadi tersinkron.
- Restart aplikasi tidak menghapus antrean tertunda.
- Konflik harga/katalog atau gagal validasi ditampilkan; sistem tidak diam-diam mengubah isi order.

### C. Otorisasi

- Barista tidak dapat membaca/mengubah endpoint Owner, termasuk dengan request API langsung.
- User outlet A tidak dapat membaca data outlet B.
- Mengunci mode Owner/logout segera mengunci UI dan membersihkan token lokal sebelum permintaan jaringan selesai.

### D. Operasi dan laporan

- Status antrean dapat diperbarui sesuai role; riwayat menunjukkan freshness dan status data.
- Bila refund/void belum tersedia, laporan secara eksplisit tidak menyatakan nilai sebagai net sales setelah refund.
- Mode demo tidak pernah tampak sebagai sumber data server.

### E. Rilis Android

- Build APK/AAB release dibuat menggunakan toolchain Android yang didukung dan dapat dipasang.
- Uji perangkat/emulator mencakup alur login, checkout, offline/retry, rotasi/ukuran layar yang didukung, storage, dan error jaringan.
- Migrasi dan API diverifikasi terhadap PostgreSQL uji; tes tidak menggunakan database produksi.
- Konfigurasi produksi memakai HTTPS, secrets yang benar, backup/restore teruji, dan persetujuan kebijakan data.

## 8. Metrik keberhasilan

Tetapkan baseline saat pilot, bukan menebak target angka terlebih dahulu:

- Rasio order yang berhasil disinkron dibanding order lokal yang memenuhi syarat.
- Jumlah order duplikat setelah retry (target: nol).
- Rasio checkout lokal gagal menyimpan dan jumlah antrean gagal/tertunda menurut umur.
- Waktu kasir menyelesaikan transaksi pada kondisi normal dan puncak.
- Selisih laporan agregat server dengan rekonsiliasi outlet.
- Kelengkapan ID menu, snapshot harga, waktu kejadian/penerimaan, dan status ketersediaan.
- Jumlah insiden akses lintas outlet atau akses tak berwenang (target: nol).
- Untuk model masa depan: galat out-of-time versus baseline dan dampak operasional; jangan hanya memakai akurasi training.

## 9. Tahapan produk

1. **MVP Android satu outlet:** stabilisasi kasir, API, penyimpanan offline, dan alur owner/barista.
2. **Validasi operasional:** PostgreSQL uji, perangkat nyata, kebijakan harga/pajak, backup dan prosedur penggunaan.
3. **Fondasi pengumpulan data:** timestamps, katalog/ketersediaan, kualitas sinkronisasi, privasi/retensi, persetujuan.
4. **Pilot dan BI deskriptif:** outlet opt-in, kualitas dan rekonsiliasi sebelum agregasi.
5. **Analitik masa depan:** forecasting/rekomendasi setelah use case spesifik dan evaluasi memadai.

## 10. Keputusan yang masih terbuka

- Apakah satu akun coffee shop dapat mengelola lebih dari satu outlet, atau satu akun = satu outlet?
- Apakah pencatatan inventori sederhana termasuk MVP; jika ya, apakah cukup penerimaan/penyesuaian manual tanpa data pemasok?
- Konfirmasi pajak 11% dan rounding serta tanggal bisnis sebelum transaksi produksi.
- Apakah laporan QRIS hanya metode yang dipilih operator atau perlu konfirmasi manual tambahan.
- Masa retensi, opt-in/opt-out, ekspor/penghapusan dan granularitas dataset analitik.
- Fitur refund/void, tutup kasir, printer dan staf mana yang perlu sebelum penggunaan komersial.

Keputusan terbuka harus dicatat sebelum dikodekan; jangan menjadikan asumsi default sebagai kebijakan bisnis.
