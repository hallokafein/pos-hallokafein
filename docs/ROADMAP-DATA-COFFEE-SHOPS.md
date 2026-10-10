# Roadmap Hallo.Kafein: MVP, pengumpulan data, dan analitik

Dokumen ini membedakan **fitur yang memang bukan sasaran sekarang** dari pekerjaan yang perlu disiapkan sebelum data beberapa coffee shop dapat dipakai untuk analitik. Ini adalah roadmap produk/teknis, bukan klaim bahwa semua tahap sudah selesai. Status implementasi di tahap 1 diverifikasi ulang pada 8 Oktober 2026; lihat PRD untuk sasaran MVP versus fitur aktif.

## Keputusan cakupan

- **Pembayaran:** tidak memakai payment gateway. MVP mencatat cara pembayaran manual (Tunai/QRIS); QRIS di sini bukan integrasi atau konfirmasi otomatis dari penyedia pembayaran.
- **Belanja bahan:** coffee shop tetap mengurus pembelian sendiri; aplikasi tidak menyediakan PO/pembelian otomatis. Implementasi saat ini memiliki pencatatan supplier dan penerimaan manual sebagai fitur Inventory operasional, bukan integrasi procurement penuh. Roadmap tidak mensyaratkan penggunaan supplier pada alur stok manual.
- **Forecasting dan rekomendasi:** belum dibangun sebagai fitur keputusan. Data operasional dikumpulkan dahulu; analitik baru dipertimbangkan setelah kelengkapan dan kualitasnya dibuktikan.
- **Data lintas coffee shop:** ini tahap produk yang berbeda dari POS untuk satu outlet. Data suatu outlet tidak boleh terlihat oleh outlet lain; penggunaan gabungan untuk analitik harus memiliki tujuan, pemberitahuan/persetujuan yang jelas, dan pengamanan yang sesuai.

## Tahap 1 — MVP kasir Android

### Sasaran

Kasir dapat mengelola menu, mencatat penjualan dengan pembayaran manual, tetap bekerja saat koneksi terputus, lalu menyinkronkan transaksi tanpa membuat order ganda. Owner mengelola kebutuhan outlet yang benar-benar dipakai.

### Kondisi kode yang tercatat saat audit

- Flutter sudah memiliki checkout Tunai/QRIS, antrean order lokal/offline, sinkronisasi, serta laporan dasar. Backend memiliki order, menu, autentikasi, dan pemisahan data berdasarkan `outletId`.
- Uji Flutter dan API otomatis sebelumnya lulus. Itu belum sama dengan uji alur lengkap di ponsel Android atau verifikasi database PostgreSQL langsung.
- Flutter menyediakan Inventory UI bersama untuk Owner dan Barista: bahan/biaya/HPP, resep, supplier, penerimaan, adjustment, paket sealed/opened dan riwayat mutasi stok. API juga menyediakan operasi tersebut. Ini status kode yang telah dibuat, bukan keputusan bahwa Inventory wajib sebagai acceptance criterion MVP.
- Resep dapat ditautkan ke menu yang sudah ada atau menyimpan resep sambil membuat menu baru tertaut. Harga rekomendasi dihitung dari HPP dengan margin default 60%; hanya Owner dapat menentukan harga/menu margin.
- Model order mencatat metode CASH/QRIS manual serta fulfillment PROCESSING/COMPLETED. QRIS tidak diverifikasi provider; payment events, refund/void, reservation/FEFO order dan purchase order tidak tersedia.
- Skema juga belum memodelkan produksi batch subresep, versioning resep/menu, data mart atau pipeline forecast/ML. Diagram konseptual terkait pada `design/pos-database-diagrams/` adalah roadmap, bukan fitur live.
- Model order menyimpan metode pembayaran, tetapi tidak memiliki event settlement/gateway. Itu sesuai keputusan untuk tidak mengintegrasikan payment gateway.

**Kriteria selesai:** APK dapat dipasang dan alur kasir penting diuji di perangkat Android; API dan migrasi berhasil berjalan pada PostgreSQL uji; transaksi offline dapat tersinkron setelah jaringan kembali; duplikasi dan kegagalan sinkronisasi terlihat/ditangani; Owner/Barista dapat menggunakan alur yang memang masuk cakupan.

## Tahap 2 — Fondasi pengumpulan data

Tahap ini sebaiknya dilakukan sebelum mengumpulkan data banyak outlet untuk analitik. Tujuannya data bisa dipercaya dan dipisahkan dengan benar, bukan mengumpulkan sebanyak mungkin informasi.

### Identitas dan isolasi

1. Pertahankan ID outlet yang stabil dan ditentukan dari sesi server. Jangan menerima identitas outlet dari payload transaksi sebagai dasar otorisasi.
2. Database v1 dapat menyimpan beberapa outlet independen, tetapi setiap sesi POS terikat pada satu outlet; model grup usaha, akses satu pemilik ke beberapa outlet, dan SaaS multi-merchant belum ditetapkan. Jika dibutuhkan, tentukan relasi usaha–outlet, hak akses owner, dan agregasi lintas outlet secara eksplisit sebelum membangunnya.
3. Uji isolasi lintas outlet untuk order, menu, staf, ekspor, laporan, bahan dan resep. Dataset analitik gabungan hanya boleh diakses layanan analitik dengan hak minimum, bukan lewat endpoint kasir umum.

### Data minimum yang berguna

| Data | Yang perlu dicatat | Mengapa |
|---|---|---|
| Penjualan | ID order/line stabil, outlet, item/menu ID, kuantitas, harga snapshot, modifier, diskon/biaya/pajak yang berlaku, metode pembayaran manual, status dan waktu kejadian | Membentuk fakta penjualan tanpa mengubah makna transaksi lama ketika katalog berubah. |
| Waktu dan sinkronisasi | Waktu kejadian dari perangkat, waktu diterima server, zona waktu outlet, tanggal bisnis, ID idempotensi dan hasil/percobaan sinkronisasi | Membedakan transaksi terlambat/offline dari transaksi baru serta mendeteksi jam perangkat yang keliru. |
| Katalog | ID menu yang tidak berubah, kategori, status tersedia, harga dan perubahan harga/menu dengan waktu efektif | Mencegah rename, harga baru, atau menu nonaktif mengubah interpretasi data historis. |
| Ketersediaan | Perubahan tersedia/habis dan waktu mulai/akhir; jam buka/tutup bila diperlukan | Penjualan nol saat menu tidak tersedia bukan bukti permintaan nol. |
| Stok dan resep (jika analitik stok direncanakan) | Item dan unit dasar, resep yang berlaku saat order, penerimaan/penyesuaian/pemakaian, waste dan waktu perubahan | Menghubungkan permintaan menu ke kebutuhan bahan dan membedakan stok habis dari penjualan rendah. Pembelian dapat dicatat sendiri tanpa data pemasok. |
| Konteks operasional (opsional, bertahap) | Promo, perubahan jam operasi, hari tutup, dan event lokal yang relevan | Membantu menjelaskan lonjakan/perubahan permintaan; jangan mewajibkan input yang belum sanggup dilakukan outlet. |

Jangan menganggap setiap percobaan melihat menu sebagai permintaan. Jika kelak ingin mencatat *lost demand*, definisikan sinyal yang benar-benar bermakna, batasi data yang direkam, dan tandai bahwa sinyal tersebut bukan transaksi atau pendapatan.

### Catatan teknis yang perlu ditutup

- API order sekarang memakai `createdAt` yang dikirim klien sebagai waktu order di database. Untuk analisis lintas outlet, tambahkan waktu penerimaan server yang tidak dapat ditimpa klien, dan dokumentasikan mana waktu transaksi, waktu sinkron, serta zona waktu/tanggal bisnis yang dipakai laporan.
- Skema operasional order saat ini hanya memiliki status fulfillment `PROCESSING`/`COMPLETED`; belum ada event void/refund. Selama itu belum ada, laporan tidak boleh diklaim sebagai penjualan bersih setelah refund/void. Tambahkan event pembatalan/refund hanya bila diperlukan oleh proses bisnis; gateway tidak diperlukan untuk mencatatnya.
- Metode QRIS yang tercatat tidak membuktikan pembayaran berhasil. Jika diperlukan, sediakan konfirmasi manual kasir/Owner atau rekonsiliasi laporan QRIS, bukan mengklaim status settlement otomatis.
- Tetapkan perubahan skema melalui migrasi append-only dan verifikasi dengan database PostgreSQL uji sebelum mengumpulkan data operasional.

## Privasi dan tata kelola

Terapkan prinsip minimisasi: **jangan kumpulkan nama, nomor telepon, atau identitas pelanggan** bila laporan dan analitik bisa berjalan dari data transaksi tanpa identitas tersebut. Pisahkan data identitas akun staf dari dataset analitik; untuk analitik, gunakan ID outlet pseudonim dan agregasi yang tidak membuka performa outlet tertentu kepada outlet lain.

Sebelum pilot lintas coffee shop:

- jelaskan data apa yang dikumpulkan, tujuan (operasional POS vs analitik gabungan), pihak yang dapat mengakses, masa simpan, serta cara meminta ekspor/penghapusan sesuai kebijakan produk;
- dapatkan persetujuan/otorisasi yang sesuai dari coffee shop untuk penggunaan analitik lintas outlet; jangan menganggap pemasangan aplikasi otomatis mengizinkan penggunaan sekunder;
- batasi akses berbasis kebutuhan, amankan koneksi dan kredensial, enkripsi backup, catat akses administratif, dan uji backup/restore;
- tetapkan masa retensi dan prosedur insiden; jangan menaruh rahasia, token sesi, data pelanggan, atau data produksi di log dan dataset pengembangan;
- tinjau kewajiban hukum dan kontrak yang berlaku sebelum peluncuran. Daftar ini adalah kontrol produk/teknis, bukan nasihat hukum.

## Tahap 3 — Pilot pengumpulan data dan BI deskriptif

Mulai terbatas dengan outlet yang bersedia, pantau kualitas data, dan verifikasi hasil terhadap laporan kasir/outlet. Jangan langsung melatih model. Buat metrik dasar terlebih dahulu: transaksi dan unit per menu per jam/hari, proporsi data tertunda/gagal sinkron, kelengkapan katalog, dan interval menu tidak tersedia.

Quality gate minimum yang perlu disepakati dari hasil pilot:

- ID outlet/order/line stabil, tidak ada duplikasi setelah retry, dan setiap line mengarah ke menu yang dapat diidentifikasi;
- kuantitas/harga/total lolos aturan bisnis dan total agregat bisa direkonsiliasi dengan sumber operasional;
- waktu klien, waktu server, zona waktu, jam buka, serta tanggal bisnis dapat dibedakan;
- perubahan menu/harga dan periode tidak tersedia tidak hilang;
- data offline yang terlambat, gagal, atau belum tersinkron dapat dikenali, bukan dianggap penjualan yang tidak pernah terjadi;
- definisi penjualan, refund/void, dan pajak konsisten atau secara eksplisit diberi label belum lengkap. Tidak ada service charge dalam kebijakan checkout saat ini.

Ambang kelulusan dan periode pilot jangan ditebak di muka: tentukan setelah kebutuhan laporan dan variasi operasional outlet diketahui. Lama data yang dibutuhkan juga tergantung horizon prediksi; data beberapa minggu tidak otomatis cukup untuk menyimpulkan pola musiman tahunan.

## Tahap 4 — Forecasting dan rekomendasi setelah data siap

1. Pilih kasus penggunaan yang sempit terlebih dahulu (misalnya perkiraan jumlah menu per hari atau kebutuhan bahan), pengguna yang mengambil keputusan, dan tindakan yang boleh/tidak boleh diotomatisasi.
2. Bangun baseline sederhana dan uji secara temporal: latih dari masa lampau, evaluasi pada periode yang lebih baru, bandingkan dengan baseline, dan pisahkan outlet/menu yang kualitas datanya buruk. Jangan bocorkan informasi masa depan ke fitur model.
3. Ukur kesalahan serta dampak operasional, bukan hanya menampilkan grafik prediksi. Catat versi metode, cutoff data, horizon, hasil evaluasi, dan keterbatasan.
4. Tampilkan sebagai saran dengan alasan/kualitas data dan pilihan Owner untuk menerima atau mengabaikan. Jangan otomatis mengubah harga, membeli barang, atau mengubah menu.
5. Mulai dari BI deskriptif; forecasting/ML bukan syarat untuk meluncurkan MVP dan tidak perlu dibangun sebelum kebutuhan serta data tervalidasi.

Tidak ada jumlah outlet atau jumlah bulan universal yang menjamin model siap. Kesiapan bergantung pada target prediksi, cakupan jam/hari/musim, ketersediaan historis, konsistensi pencatatan, dan hasil evaluasi terhadap baseline.

## Urutan kerja yang disarankan

1. Kunci cakupan MVP Android dan uji transaksi online/offline di perangkat serta PostgreSQL uji.
2. Putuskan apakah tahap awal hanya satu outlet per coffee shop atau langsung perlu grup/multi-outlet.
3. Tetapkan kontrak data, waktu server vs waktu perangkat, ketersediaan menu, kebijakan privasi/retensi dan proses persetujuan.
4. Pilot pencatatan dengan outlet yang setuju; rekonsiliasi dan perbaiki kualitas sebelum agregasi lintas outlet.
5. Rilis BI deskriptif yang transparan; setelah cukup data untuk kasus penggunaan tertentu, uji forecast/rekomendasi secara offline sebelum pilot saran.

## Acuan proyek saat ini

- [README setup dan batasan v1](../README.md)
- [Skema PostgreSQL yang diimplementasikan](../apps/api/prisma/schema.prisma)
- [Dokumentasi database v1](../apps/api/docs/database-design.md) — menyatakan batasan isolasi outlet dan skema saat ini
- [Rancangan konseptual BI/ML](design/pos-database-diagrams/data-flow-bi-ml.mmd) — konsep masa depan, bukan bukti tabel atau pipeline itu sudah diimplementasikan
