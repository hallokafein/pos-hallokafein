# Rencana Implementasi Frontend Kasir MVP — Hallo.Kafein POS

- **Status:** Rencana implementasi; belum dijalankan.
- **Tanggal:** 1 Oktober 2026.
- **Spesifikasi sumber:** [Desain Frontend Kasir MVP](../specs/2026-10-01-kasir-mvp-frontend-design.md).
- **Target:** Flutter Android tablet dan ponsel, dengan layout web/desktop berguna untuk preview dan pengujian responsif.
- **Strategi data:** katalog dari repository mock; order, pembayaran, antrean, dan riwayat disimpan lokal terlebih dahulu. Integrasi backend dan gateway tidak termasuk.

## Tujuan implementasi

Membangun frontend kasir yang berfungsi untuk memilih produk beserta modifier/add-on, memproses pencatatan Tunai atau QRIS, menghitung kembalian Tunai, menyimpan transaksi lokal meski offline, menampilkan antrean/riwayat, serta menyediakan layout adaptif ponsel dan tablet.

Aplikasi harus tetap menyebut QRIS sebagai **metode yang dicatat operator**, bukan pembayaran yang diverifikasi provider. Status sinkronisasi mock tidak boleh disalahartikan sebagai status server nyata.

## Keputusan implementasi

- Pakai Flutter Material 3 dan ThemeData; jangan menambahkan Tailwind atau package styling utility.
- Pertahankan Riverpod untuk provider/state dan go_router untuk navigasi.
- Gunakan Drift/SQLite untuk ketahanan order lokal. Katalog serta simulasi koneksi/sinkron dapat memakai repository mock.
- Uang disimpan/dihitung sebagai integer rupiah; hindari `double` untuk nilai transaksi.
- Pisahkan UI, model/domain, repository, dan penyimpanan supaya implementasi API kelak dapat mengganti repository tanpa menulis ulang layar.
- Untuk tahap ini, sinkronisasi hanya disimulasikan. Tidak ada request ke API/Prisma/PostgreSQL.

## Tahap 0 — Persiapan dan batas data

### Tugas 0.1 — Tetapkan struktur modul frontend

- Periksa file dan konvensi Flutter yang sudah ada sebelum memindahkan kode.
- Siapkan batas folder fitur yang sederhana, misalnya `lib/features/cashier`, `lib/features/queue`, `lib/features/history`, dan `lib/shared`.
- Tentukan model untuk `Product`, pilihan modifier, `CartLine`, `PaymentRecord`, `Order`, status antrean, dan status sinkronisasi.
- Gunakan nama/status domain yang tunggal; UI menerjemahkannya ke label Bahasa Indonesia.
- Tetapkan bahwa snapshot order memuat nama produk, opsi, harga satuan final, jumlah, total, metode pembayaran, waktu, dan identitas lokal stabil.

**Kriteria selesai:** struktur dan model cukup untuk tiga layar tanpa mengikatnya ke widget atau database tertentu.

**Verifikasi:** `flutter analyze`.

## Tahap 1 — Design tokens, app shell, dan navigasi adaptif

### Tugas 1.1 — Ekstrak token visual Hallo.Kafein ke tema Flutter

- Perbarui tema yang sekarang inline di [main.dart](../../../apps/mobile/lib/main.dart) menjadi theme extension/file shared bila perlu.
- Petakan warna, tipografi, radius, surface, warning/error/success dari [prototype desain](../../design/pos-design-system-sample.html).
- Terapkan Material 3, fokus state, kontras, dan ukuran kontrol yang nyaman untuk layar sentuh.
- Jangan menyalin struktur CSS/HTML sebagai dependency; gunakan widget Flutter.

**Kriteria selesai:** komponen mendapat style konsisten dari ThemeData/token dan tampil sebagai Hallo.Kafein.

### Tugas 1.2 — Shell responsif untuk Kasir, Antrean, Riwayat

- Ganti placeholder saat ini dengan shell aplikasi dan route bernama menggunakan go_router.
- Di lebar tablet, gunakan navigation rail dan area konten lebar.
- Di lebar ponsel, gunakan bottom navigation.
- Pertahankan state keranjang lintas perpindahan tab/route.
- Tambahkan header outlet/identitas demo serta indikator online/offline yang jelas; jangan tampilkan identitas outlet/kasir sebagai data nyata.

**File sasaran awal:** [main.dart](../../../apps/mobile/lib/main.dart), file baru pada `lib/shared` dan folder fitur terkait.

**Kriteria selesai:** ketiga area dapat dinavigasi; breakpoint dapat diuji di viewport ponsel dan tablet; shell tidak overflow.

**Verifikasi:** widget test shell pada lebar ponsel/tablet; `flutter analyze` dan `flutter test`.

## Tahap 2 — Model, provider, dan repository mock

### Tugas 2.1 — Definisikan model domain/UI serta perhitungan harga

- Buat model immutable untuk produk, modifier group/option, baris keranjang, order, pembayaran, antrean, dan sync state.
- Harga dasar dan add-on memakai integer IDR.
- Hitung harga final item, subtotal baris, total order, uang diterima, dan kembalian pada fungsi murni yang dapat diuji.
- Simpan salinan/snapshot produk dan opsi pada order agar riwayat tidak berubah mengikuti katalog baru.

### Tugas 2.2 — Implementasikan repository katalog mock dan state Riverpod

- Sediakan dataset demo yang memuat kategori, ketersediaan, produk dengan modifier wajib/opsional, dan add-on.
- Buat provider untuk katalog, pencarian/filter, cart, koneksi simulasi, dan daftar order lokal.
- UI berkomunikasi melalui provider/repository, bukan mengakses list demo secara langsung.
- Beri label yang konsisten bahwa data merupakan demo/mock.

**File sasaran:** `lib/features/*/domain`, `data`, `application` atau pemisahan setara yang tetap sederhana; tes unit pada model/perhitungan.

**Kriteria selesai:** katalog mock dapat disediakan provider; perhitungan harga tidak bergantung Flutter widget.

**Verifikasi:** unit test harga dasar + add-on, pilihan required/optional, kuantitas, subtotal, total, serta snapshot order; `flutter analyze`.

## Tahap 3 — Katalog dan keranjang

### Tugas 3.1 — Layar katalog kasir

- Tampilkan pencarian, filter kategori, kartu produk, harga, dan status tidak tersedia.
- Pada tablet, katalog menjadi kolom utama; pada ponsel, gunakan grid yang cukup lebar dan mudah disentuh.
- Sediakan empty state saat pencarian tidak menemukan produk.

### Tugas 3.2 — Dialog/lembar pemilih modifier dan add-on

- Menampilkan grup opsi yang diperlukan produk, pilihan wajib, pilihan tambahan, dan penyesuaian jumlah.
- Mencegah item dimasukkan jika opsi wajib belum dipilih.
- Tampilkan perubahan harga sebelum konfirmasi.
- Gunakan modal/bottom sheet yang beradaptasi dengan ukuran layar dan dapat ditutup tanpa menambahkan item.

### Tugas 3.3 — Keranjang adaptif dan interaksi item

- Tablet menampilkan keranjang berdampingan dengan katalog.
- Ponsel menunjukkan ringkasan jumlah/total dan tombol untuk membuka ringkasan checkout tanpa menutupi katalog.
- Dukung tambah/kurang kuantitas, edit modifier, hapus item, empty cart, dan total yang terbarui.
- Jangan hilangkan keranjang saat pindah tab.

**Kriteria selesai:** alur pilih produk → modifier → keranjang berjalan dengan mock data di ponsel dan tablet.

**Verifikasi:** widget tests untuk pencarian/filter, produk tidak tersedia, modifier wajib, perubahan harga, tambah/edit/hapus baris, total, empty state, dan ketahanan keranjang lintas navigasi.

## Tahap 4 — Checkout Tunai dan QRIS

### Tugas 4.1 — Checkout dan pemilihan metode

- Ringkas item, total, dan tombol metode **Tunai** / **QRIS**.
- Tunai menampilkan input nominal uang diterima, nominal cepat yang praktis, total, kembalian, atau kekurangan.
- Nonaktifkan konfirmasi jika nominal tunai kurang dari total atau form belum valid.
- QRIS menampilkan total dan aksi eksplisit untuk mencatat metode QRIS secara manual.
- Tidak ada QR generator, gateway, network request, atau label verifikasi QRIS.

### Tugas 4.2 — Konfirmasi dan pencatatan lokal idempotent

- Buat identitas order/idempotency key sekali per transaksi sebelum commit lokal.
- Cegah tap ganda selama penyimpanan berlangsung.
- Simpan timestamp, snapshot item/modifier/harga, total, metode, uang diterima/kembalian jika tunai, status antrean awal, dan sync state.
- Bersihkan cart dan arahkan/beri konfirmasi hanya setelah penyimpanan lokal berhasil.
- Jika simpan gagal, tampilkan error, pertahankan cart, dan jangan mengaku transaksi berhasil.

**Kriteria selesai:** tunai dan QRIS dapat dicatat tanpa jaringan; hitung kembalian akurat dan order lokal tercipta satu kali.

**Verifikasi:** unit test hitung kembalian dan validasi; widget test kedua metode, QRIS no-gateway, mencegah tap ganda, keberhasilan, dan kegagalan penyimpanan.

## Tahap 5 — Penyimpanan lokal Drift dan siklus order

### Tugas 5.1 — Rancang penyimpanan local-first

- Evaluasi tabel `PendingOrderOutbox` saat ini di [app_database.dart](../../../apps/mobile/lib/data/local/app_database.dart): tabel sekarang menyimpan payload/idempotency dan metadata retry, belum menyimpan model transaksi lengkap untuk antrean/riwayat.
- Tambahkan struktur Drift yang diperlukan untuk mempertahankan snapshot order, pembayaran, status fulfillment, dan sync state pada perangkat. Pilih satu sumber data lokal yang jelas: order ledger sebagai catatan lokal lengkap, dengan antrean sync sebagai bagian/status order atau tabel outbox terhubung melalui ID stabil; hindari dua payload yang bisa berbeda tanpa aturan konsistensi.
- Naikkan `schemaVersion` dan tulis migration Drift yang aman mempertahankan data (meskipun data saat ini masih scaffold).
- Buat DAO/repository methods untuk create order, watch/list order, filter processing/completed, update status selesai, tandai sync, dan retry.
- Jangan menyimpan data kartu/kredensial pembayaran.

### Tugas 5.2 — Antrean dan update status

- Antrean mengutamakan order **Diproses** dan menampilkan item/modifier, waktu, metode pembayaran, dan sync state.
- Aksi **Tandai selesai** mengubah status dalam database lokal; pembaruan tetap bertahan setelah aplikasi dibuka ulang.
- Tangani daftar antrean kosong dan kesalahan update.

### Tugas 5.3 — Riwayat dan ringkasan sederhana

- Riwayat membaca order yang telah dicatat dari repository lokal, bukan dataset HTML hard-coded.
- Tampilkan Tunai/QRIS, jumlah, total dan status order/sync.
- Agregasi ringkas berdasarkan data yang tersedia; offline menandai cakupan lokal dan tidak mengklaim laporan seluruh outlet.

**Kriteria selesai:** order tersimpan, dapat dibaca setelah restart, berpindah Diproses → Selesai, dan tampil konsisten di riwayat.

**Verifikasi:** database tests/DAO tests untuk create/read/update, migration, status transaksi, snapshot pembayaran, dan agregasi tunai/QRIS; widget tests layar antrean/riwayat dengan repository fake.

## Tahap 6 — Offline, status sinkronisasi simulasi, dan error states

### Tugas 6.1 — Indikator online/offline dan status lokal

- Buat provider simulasi koneksi yang dapat diubah untuk pengujian/demo.
- Saat offline, beri penjelasan transaksi tersimpan pada perangkat dan belum masuk server pusat.
- Order baru mendapat status menunggu sinkronisasi; riwayat/ringkasan memperlihatkan data lokal/cakupan waktu.

### Tugas 6.2 — Sinkron mock tanpa klaim server

- Sediakan aksi coba lagi untuk order gagal/menunggu; simulasi hasil berhasil/gagal tanpa membuat HTTP request.
- Pastikan retry memakai order ID/idempotency key yang sama.
- Label UI membedakan simulasi dari sinkronisasi server nyata.
- Sediakan konflik simulasi yang mempertahankan record dan memerlukan tindakan, tanpa mengubah harga atau item diam-diam.

### Tugas 6.3 — Lengkapi empty/loading/error/validation

- Lengkapi keadaan keranjang kosong, katalog kosong/gagal, antrean/riwayat kosong, koneksi offline, sync pending/failed, invalid modifier, uang kurang, dan local-save failure.
- Semua status memakai label/ikon, bukan warna saja.

**Kriteria selesai:** demo online/offline tidak menghapus data lokal dan memperlihatkan secara jujur batasan sinkronisasi.

**Verifikasi:** widget tests koneksi berpindah online/offline, pending → synced mock, sync failure/retry, idempotency key tidak berubah, data lokal tetap ada, serta error states.

## Tahap 7 — Responsivitas, aksesibilitas, regression, dan penutupan

### Tugas 7.1 — Uji layout dan aksesibilitas

- Uji ukuran ponsel sempit, ponsel umum, dan tablet landscape/portrait.
- Perbaiki overflow, keyboard menutupi input tunai, scroll/keyboard focus, target sentuh, semantics untuk tombol quantity/status, dan kontras.
- Pastikan tampilan tetap usable pada web preview yang sudah menjadi target scaffold, tanpa menjadikan web sebagai pengganti pengujian perangkat Android/iOS.

### Tugas 7.2 — Jalankan verifikasi keseluruhan

- Jalankan code generation Drift jika schema berubah.
- Jalankan `flutter analyze`, seluruh `flutter test`, lalu build debug web dan Android yang tersedia.
- Catat bahwa toolchain Android mengeluarkan peringatan command-line tools/lisensi bila belum diperbaiki.
- Lakukan pemeriksaan manual alur sukses/gagal dan demo offline pada ponsel/tablet atau emulator.
- Perbarui README dengan cara menjalankan frontend, keterbatasan mock sync, dan ruang lingkup belum terhubung ke API.

**Kriteria selesai:** pemeriksaan otomatis lulus, tidak ada overflow utama, dan perbedaan layout perangkat tetap mempertahankan alur transaksi yang sama.

## Verifikasi utama yang harus tersedia

### Unit test

- Perhitungan total dalam integer rupiah.
- Modifier wajib/opsional dan add-on.
- Uang tunai diterima, kembalian, nominal kurang, dan nominal pas.
- Snapshot order dan metode pembayaran.
- Agregasi jumlah/total Tunai dibanding QRIS.
- Perubahan status antrean dan identitas idempotency.

### Widget test

- Shell tablet rail dan ponsel bottom navigation.
- Pilih produk, filter, modifier sheet, cart, checkout, Tunai, QRIS.
- Validasi form dan transaksi tidak tercatat ketika simpan lokal gagal.
- Antrean Diproses/Selesai, riwayat dan status sync.
- Online/offline, empty/error/loading, tidak ada overflow pada ukuran target.

### Perintah pemeriksaan

```bash
cd apps/mobile
dart run build_runner build
flutter analyze
flutter test
flutter build web --debug
flutter build apk --debug
```

Build target native harus dijalankan setelah toolchain platform siap; build web tidak membuktikan kesiapan Android/iOS.

## Dependensi dan urutan

- Tahap 0 mendahului tahap lain.
- Tahap 1 dan 2 dapat berjalan paralel setelah batas struktur disepakati; tahap 3 butuh keduanya.
- Tahap 4 bergantung pada keranjang tahap 3 dan model tahap 2.
- Tahap 5 harus tersedia sebelum transaksi dinyatakan tersimpan/offline secara nyata; checkout tahap 4 dapat dikembangkan lebih dahulu menggunakan repository interface/fake.
- Tahap 6 bergantung pada repository lokal tahap 5.
- Tahap 7 menutup semua tahap dan memperbaiki isu lintas layar.
- Integrasi API dapat dimulai setelah kontrak order/payment dan schema server diselaraskan; itu pekerjaan terpisah dari rencana ini.

## Risiko yang perlu diperhatikan saat implementasi

- Modifier yang dapat dikonfigurasi dapat memperluas scope; gunakan data mock kecil dengan kelompok required/optional dan beberapa add-on, tanpa membangun editor menu.
- Data model API saat ini belum mencakup line items, payment record, atau model modifier lengkap. Jangan mengunci UI mock ke schema backend yang belum siap; catat gap untuk kontrak API berikutnya.
- Penyimpanan lokal harus konsisten antara order ledger dan outbox; tetapkan transaksi database dan sumber kebenaran lokal sebelum menambahkan retry.
- Build APK terakhir berhasil, tetapi Flutter Doctor masih melaporkan setup Android yang kurang lengkap. Hasil build belum menjamin toolchain stabil di mesin lain.
- QRIS dicatat manual; istilah dan tampilan tidak boleh menyatakan verifikasi atau konfirmasi provider.
- Harga dalam IDR sebaiknya diproses integer; jangan memakai floating-point untuk kalkulasi total/kembalian.
