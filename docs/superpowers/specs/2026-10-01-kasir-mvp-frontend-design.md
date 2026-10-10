# Spesifikasi Desain Frontend Kasir MVP — Hallo.Kafein POS

- **Status:** Rancangan untuk ditinjau; belum diimplementasikan.
- **Tanggal:** 1 Oktober 2026.
- **Platform sasaran:** Tablet dan ponsel dengan prioritas setara.
- **Teknologi UI:** Flutter dengan Material 3 dan token tema Hallo.Kafein.
- **Data tahap awal:** Mock/local data; koneksi backend penuh berada di luar cakupan desain ini.

## 1. Tujuan

Merancang pengalaman kasir MVP yang memungkinkan staf memilih produk dan modifikasinya, mencatat pembayaran tunai atau QRIS, mengelola antrean pembuatan minuman, serta meninjau transaksi tanpa menjadikan internet sebagai prasyarat untuk pencatatan lokal.

Antarmuka harus mudah dioperasikan saat jam sibuk, dapat digunakan pada ponsel maupun tablet, dan menjelaskan dengan jujur apakah sebuah transaksi hanya tersimpan di perangkat atau sudah tersinkron ke server.

## 2. Batas cakupan

### Termasuk

- Layar kasir untuk pencarian/filter produk, pemilihan varian, modifier/add-on, jumlah, dan keranjang.
- Checkout Tunai dan QRIS sebagai pencatatan metode pembayaran di aplikasi.
- Penghitungan uang diterima dan kembalian untuk pembayaran tunai.
- Antrean pesanan dengan status **Diproses** dan **Selesai**.
- Riwayat transaksi beserta metode pembayaran dan status sinkronisasi.
- Ringkasan penjualan terbatas: jumlah dan total transaksi menurut metode Tunai/QRIS.
- Status online/offline serta status transaksi yang belum tersinkron.
- Layout adaptif ponsel dan tablet dengan alur transaksi konsisten.
- Data mock/local untuk tahap UI awal.

### Tidak termasuk

- Payment gateway, QRIS dinamis, verifikasi pembayaran otomatis, atau klaim aplikasi memastikan dana QRIS sudah diterima.
- Login/autentikasi, manajemen pengguna/role, atau pengelolaan outlet.
- Tipe dine-in/takeaway, nomor meja, pajak, diskon, refund, void, split bill, dan promo.
- Pengelolaan katalog/menu, bahan baku, resep, pembelian, inventori, atau BI Owner penuh.
- Integrasi printer, scanner, laci kas, atau perangkat POS eksternal.
- Sinkronisasi/API/database produksi pada tahap frontend mock ini.

## 3. Peran dan prinsip operasi

MVP berfokus pada satu staf yang mengoperasikan fungsi kasir dan memperbarui status antrean. Pembatasan akses berdasarkan role belum menjadi bagian dari spesifikasi ini.

Prinsip pencatatan pembayaran:

- **Tunai:** kasir memilih metode tunai, memasukkan jumlah uang yang diterima, dan melihat jumlah kembalian. Aplikasi mencatat pilihan dan nominal tersebut.
- **QRIS:** kasir memilih metode QRIS dan mencatat transaksi secara manual. Tidak ada payment gateway atau konfirmasi otomatis dari penyedia.
- Pilihan metode pembayaran adalah catatan operasional. Aplikasi tidak boleh menampilkan status “QRIS terverifikasi” atau menyatakan transaksi QRIS dibayar provider.
- Internet hanya diperlukan untuk fungsi yang membutuhkan server, terutama sinkronisasi transaksi dan laporan terpusat. Internet bukan syarat untuk menyimpan transaksi ke penyimpanan lokal perangkat.

## 4. Struktur layar dan navigasi

Navigasi utama terdiri dari tiga area:

1. **Kasir** — membuat pesanan dan menjalankan checkout.
2. **Antrean** — melihat pesanan yang perlu disiapkan dan menandai penyelesaiannya.
3. **Riwayat** — melihat transaksi yang telah dicatat dan status sinkronisasinya.

Navigasi menyesuaikan ukuran perangkat:

- **Tablet:** navigation rail; layar Kasir menampilkan katalog dan keranjang berdampingan.
- **Ponsel:** bottom navigation; katalog menjadi fokus utama, dengan ringkasan/aksi keranjang yang membuka checkout atau ringkasan pesanan.
- Navigasi tidak boleh menghilangkan data keranjang yang sedang dibuat saat berpindah layar.

## 5. Alur utama

### 5.1 Membuat pesanan

1. Kasir membuka tab **Kasir**.
2. Aplikasi menampilkan katalog produk aktif, pencarian, dan filter kategori.
3. Kasir memilih produk.
4. Aplikasi menampilkan pemilih varian dan modifier/add-on yang berlaku untuk produk itu.
5. Kasir memilih opsi wajib/opsional yang tersedia, mengatur jumlah, lalu menambahkan produk ke keranjang.
6. Kasir dapat mengubah jumlah, mengedit pilihan produk, atau menghapus item dari keranjang.
7. Subtotal dan total diperbarui otomatis berdasarkan harga serta pilihan yang dipilih.
8. Produk yang tidak tersedia harus memiliki keadaan disabled/tidak bisa ditambahkan yang terlihat jelas. Penentuan stok aktual di luar mock ditangani oleh kontrak data/API mendatang.

### 5.2 Checkout tunai

1. Kasir membuka checkout dari keranjang.
2. Checkout menampilkan item dan total akhir.
3. Kasir memilih **Tunai**.
4. Kasir memasukkan nominal uang yang diterima; UI menyediakan cara cepat mengisi nominal pas dan denominasi praktis bila sesuai desain.
5. Aplikasi menampilkan uang diterima, total, dan kembalian secara langsung.
6. Kasir mengonfirmasi **Catat transaksi**.
7. Pesanan dicatat lokal dengan metode Tunai dan masuk ke antrean berstatus **Diproses**.
8. Jika nominal yang diterima lebih kecil daripada total, konfirmasi transaksi dinonaktifkan dan kekurangannya ditampilkan.

### 5.3 Checkout QRIS

1. Kasir membuka checkout dan memilih **QRIS**.
2. Aplikasi menampilkan total tagihan dan ringkasan bahwa QRIS akan dicatat secara manual, tanpa integrasi provider.
3. Kasir mengonfirmasi **Catat transaksi QRIS** sesuai prosedur operasional toko.
4. Pesanan dicatat lokal dengan metode QRIS dan masuk ke antrean berstatus **Diproses**.
5. UI hanya merekam metode yang dipilih operator; tidak menyatakan pembayaran telah diverifikasi oleh payment gateway.

### 5.4 Antrean

1. Tab **Antrean** menampilkan pesanan berstatus **Diproses** terlebih dahulu.
2. Setiap kartu pesanan menampilkan nomor/ID lokal, waktu, ringkasan item dan modifier, metode pembayaran, serta indikator sinkronisasi bila relevan.
3. Staf memilih **Tandai selesai** setelah minuman selesai disiapkan.
4. Pesanan berpindah ke status **Selesai** dan dapat ditemukan di riwayat.
5. Perubahan status ketika offline harus disimpan lokal bersama pesanan agar dapat disinkronkan kemudian.

### 5.5 Riwayat dan ringkasan metode pembayaran

Riwayat menyediakan daftar transaksi dengan sekurangnya waktu, ID lokal, total, metode Tunai/QRIS, status antrean, dan status sinkronisasi. Ringkasan sederhana memperlihatkan jumlah transaksi serta total nominal Tunai dan QRIS untuk rentang data yang tersedia. Jika offline, label periode dan cakupan data lokal harus jelas; angka tidak boleh disajikan seolah merupakan laporan pusat terbaru.

## 6. Status offline dan sinkronisasi

- Status koneksi ditampilkan konsisten pada area shell aplikasi.
- Saat offline, banner atau indikator menjelaskan bahwa transaksi tetap dicatat pada perangkat, tetapi belum masuk ke database/server pusat.
- Transaksi lokal berstatus sinkron **Menunggu sinkronisasi** atau padanan yang mudah dimengerti.
- Setelah sinkron berhasil, status berubah menjadi **Tersinkron**. Jika gagal, transaksi tetap ada secara lokal, status menjadi **Gagal disinkronkan**, dan ada aksi coba lagi.
- Retry tidak boleh membuat pesanan ganda. Implementasi nantinya harus menggunakan ID/idempotency key stabil dan perilaku backend yang idempotent.
- Jika data lokal tidak dapat disimpan, checkout tidak boleh mengaku berhasil; tampilkan kesalahan yang jelas dan pertahankan isi keranjang selama memungkinkan.
- Konflik validasi dari server setelah sinkronisasi perlu ditampilkan sebagai masalah yang memerlukan tindakan staf; aplikasi tidak boleh mengubah diam-diam jumlah, harga, atau pilihan transaksi.
- Untuk tahap mock, status online/offline dan sinkron dapat disimulasikan tanpa mengklaim koneksi server nyata.

## 7. Tata letak dan sistem visual

- Gunakan widget Flutter dan **Material 3**, bukan Tailwind CSS.
- Ambil warna, radius, tipografi, state sukses/peringatan/error, dan gaya permukaan dari [contoh desain POS](../../design/pos-design-system-sample.html), lalu definisikan sebagai token ThemeData agar konsisten.
- Prioritaskan keterbacaan harga, total, metode pembayaran, status antrean, serta state offline.
- Kontrol penting harus nyaman disentuh pada ponsel dan tablet; state tidak boleh dibedakan hanya dengan warna, gunakan label/ikon yang jelas.
- Layout adaptif mengubah penempatan dan navigasi, bukan aturan transaksi atau istilahnya.
- Pada ponsel, jumlah ringkasan yang menetap harus tidak menutupi katalog; checkout harus mudah dibuka dan ditutup tanpa kehilangan konteks.
- Sediakan empty state untuk keranjang kosong, antrean kosong, riwayat kosong, dan hasil pencarian tanpa produk.

## 8. Keadaan UI dan penanganan kesalahan

Setiap layar relevan perlu mencakup:

- **Loading:** hanya untuk sumber data yang memang asynchronous; mock statis boleh langsung tampil.
- **Kosong:** instruksi ringkas mengenai langkah berikutnya.
- **Error:** pesan yang dapat dipahami operator dan aksi pemulihan jika tersedia.
- **Offline:** status server/laporan stale dibedakan dari kemampuan menulis ke penyimpanan lokal.
- **Belum tersinkron/gagal sinkron:** terlihat pada detail/list transaksi tanpa menghalangi transaksi lokal berikutnya kecuali penyimpanan lokal gagal.
- **Validasi checkout:** jumlah minimum item, pilihan modifier wajib, dan uang tunai diterima harus valid sebelum transaksi dapat dicatat.
- **Konfirmasi:** aksi mencatat transaksi harus memiliki affordance jelas untuk mencegah tap ganda; setelah berhasil keranjang dibersihkan hanya jika penyimpanan lokal berhasil.

## 9. Model interaksi/data UI awal

Sebelum terhubung ke API, frontend menggunakan repository/provider mock agar sumber data dapat diganti tanpa mengubah widget layar. Model tampilan minimum:

- **Product:** ID, nama, kategori, harga dasar, ketersediaan, daftar kelompok modifier/varian.
- **CartLine:** produk, pilihan modifier/add-on, kuantitas, harga satuan final, dan subtotal baris.
- **PaymentRecord:** metode (`cash`/`qris`), total, uang diterima/kembalian khusus tunai, dan waktu pencatatan lokal.
- **Order:** ID/idempotency key lokal, item snapshot, total, payment record, status antrean (`processing`/`completed`), waktu dibuat, status sinkron.

Harga dan pilihan pada order harus disimpan sebagai snapshot agar riwayat tidak berubah jika katalog diperbarui di masa depan. Perhitungan uang harus menggunakan representasi integer dalam satuan mata uang terkecil atau strategi presisi desimal yang disepakati, bukan floating-point biasa.

## 10. Kriteria penerimaan desain

- Kasir dapat menambah produk beserta varian/modifier/add-on, mengubah kuantitas, dan meninjau total.
- Checkout menyediakan Tunai dan QRIS tanpa memanggil payment gateway.
- Tunai menghitung kembalian dan mencegah konfirmasi jika uang diterima kurang dari total.
- QRIS dicatat manual sebagai metode; tidak ada status/verifikasi provider.
- Transaksi tercatat lokal saat offline, diberi status sinkron yang tepat, dan masuk antrean.
- Pesanan dapat dipindahkan dari Diproses ke Selesai; status dapat ditinjau di riwayat.
- Ringkasan transaksi memisahkan Tunai dan QRIS serta tidak mengesankan laporan pusat terkini ketika offline.
- Navigasi menggunakan rail di tablet dan bottom navigation di ponsel; struktur layar tetap dapat digunakan pada keduanya.
- Data keranjang tidak hilang ketika navigasi berubah atau dialog checkout dibuka/tutup.
- UI menyediakan empty, validation, offline, sync-pending, sync-error, dan local-save-error states.
- Seluruh data pada tahap pertama diberi batas yang jelas sebagai mock/local dan tidak ditampilkan sebagai data backend produksi.

## 11. Pendekatan implementasi yang direkomendasikan

Bangun bertahap dengan Flutter Material 3: (1) token tema dan shell responsif, (2) katalog dan keranjang memakai mock data, (3) checkout Tunai/QRIS beserta validasi, (4) antrean dan riwayat lokal, (5) state offline/sinkronisasi simulasi, lalu (6) integrasi kontrak API setelah backend siap. Setiap tahap memerlukan widget test untuk aturan yang dapat diuji, terutama kalkulasi total/kembalian, modifier, status antrean, dan state sinkronisasi.

Integrasi repository nyata, migrasi Drift untuk transaksi lengkap, sinkronisasi multi-device, dan perilaku API harus ditentukan dalam spesifikasi/pekerjaan lanjutan; dokumen ini hanya menetapkan kebutuhan pengalaman dan batas perilaku frontend MVP.
