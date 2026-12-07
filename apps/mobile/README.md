# Hallo.Kafein — Flutter POS

Aplikasi kasir Flutter Hallo.Kafein dengan branding ilustrasi kucing transparan. UI memakai Flutter Material 3; mendukung target Windows desktop, Android, iOS, dan web.

## Jalankan

```bash
cd apps/mobile
flutter pub get
dart run build_runner build
flutter run --dart-define=POS_API_BASE_URL=http://localhost:3000
```

`POS_API_BASE_URL` harus menunjuk ke API; untuk perangkat fisik, gunakan alamat LAN server, bukan `localhost`. Sediakan API NestJS dan PostgreSQL terlebih dahulu. Akun owner pertama dibuat dari layar masuk dengan `BOOTSTRAP_SECRET` yang dikonfigurasi di API. Mode demo lokal terpisah dari akun server dan tidak melakukan sinkronisasi.

Untuk preview web:

```bash
flutter run -d chrome
```

## Jalankan di Windows desktop menuju server staging

Server staging: `https://staging.example.com`. Isi `POS_API_BASE_URL` hanya origin, karena klien menambahkan `/api/v1` sendiri.

```bash
cd apps/mobile
flutter config --enable-windows-desktop
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run -d windows --dart-define=POS_API_BASE_URL=https://staging.example.com
```

Build saja, tanpa menjalankan:

```bash
flutter build windows --debug --dart-define=POS_API_BASE_URL=https://staging.example.com
```

Prasyarat di komputer:

- Flutter SDK yang mengenali target Windows; `flutter doctor` harus menampilkan **Visual Studio - develop Windows apps** bertanda centang.
- Visual Studio 2022 atau lebih baru dengan workload **Desktop development with C++**. Bila build berhenti dengan `atlstr.h` tidak ditemukan, tambahkan komponen **C++ ATL** lewat Visual Studio Installer.
- Folder `windows/` sudah ada di repo. Jangan menjalankan `flutter create` di folder ini, karena akan menimpa runner yang sudah dipakai.

Catatan:

- Build release menolak base URL non-HTTPS; build debug menerima `http://localhost:3000`. Staging sudah HTTPS sehingga aman untuk keduanya.
- API staging harus sudah memuat migrasi `20261207150000_brew_base` (commit `5b712fd`). Bila belum, endpoint `GET /api/v1/inventory/brew-bases` membalas 404 dan bagian Base seduh pada editor resep tidak dapat dipakai.
- Login memakai akun outlet staging. Token disimpan di secure storage Windows, dan cache Drift dipisah per outlet sehingga berganti server tidak memakai data outlet lain.
- Untuk mengarahkan ke API lokal, ganti nilainya menjadi `http://localhost:3000` dan jalankan API NestJS beserta PostgreSQL.

## Fitur saat ini

- Login/bootstrap akun Owner memakai API; identitas dan peran dipulihkan melalui sesi server. Token disimpan dengan secure storage platform, dan Android backup dinonaktifkan agar key terenkripsi tidak terpisah dari data.
- Role dan outlet berasal dari identitas server, bukan pilihan peran lokal. Data Drift pengguna server dipisahkan per outlet; database demo tetap berbeda dan cache lama tidak dihapus saat berganti akun.
- Katalog mock Hallo.Kafein, cari/filter kategori, produk tersedia/habis, serta pilihan ukuran/suhu, susu, tingkat gula, extra shot dan add-on.
- Checkout manual **Tunai** dan **QRIS**. Tidak ada service charge atau payment gateway. Pajak sementara 11% dikenakan atas subtotal setelah diskon. Tunai menerima input nominal dan menghitung kembalian.
- Checkout akun server langsung dikirim ke API memakai idempotency key; cart dipertahankan ketika server gagal/tidak terjangkau dan tidak dibuat sebagai order pending lokal. Order legacy yang masih ada di outbox dipertahankan untuk recovery eksplisit dan tidak dikirim ulang otomatis. Perubahan fulfillment untuk order server dapat masuk antrean PATCH yang retryable.
- Tab BI mencakup Analisis, Laporan Penjualan, Transaksi, HPP & Harga, serta Data outlet untuk Owner; Inventory adalah navigasi tersendiri bagi sesi server Owner dan Barista. Keduanya mengelola bahan, biaya/HPP, resep, stok, restock dan riwayat; supplier belum punya layar di aplikasi (hanya `GET`/`POST /api/v1/suppliers`). Owner mode membuka pengelolaan harga/menu, grup modifier reusable (tab Modifier), preset diskon, dan transfer workbook outlet; editor resep memiliki Step 3 untuk pemetaan modifier ke menu. HPP rekomendasi menghitung bahan dasar, belum HPP tiap opsi modifier. Mode demo (katalog non-server) tidak membuka Inventory. Perubahan resep atau biaya bahan memperbarui HPP; transaksi menyimpan snapshot harga.
- SQLite via Drift menyimpan cache outlet dan salinan order server di aplikasi native; struktur outbox legacy dipertahankan untuk recovery dan perubahan fulfillment. Laporan penjualan memakai API server; data lokal tidak mengubah order menjadi penerimaan server. Demo web memakai repository memori dan datanya hilang saat reload.
- Status koneksi memperbarui kemampuan aplikasi; checkout akun server tetap membutuhkan API aktif dan cart tidak hilang bila request gagal. Gunakan HTTPS pada produksi.

## Cek kualitas

```bash
dart run build_runner build
flutter analyze
flutter test
flutter build web --debug
flutter build apk --debug --flavor production
```

Flavor Android membedakan staging dan produksi: `production` berlabel **HalloKafein** (`id.hallo.kafein.hallo_kafein_pos`), sedangkan `staging` berlabel **HalloKafein Staging** dengan package `id.hallo.kafein.hallo_kafein_pos.staging` dan versionName berakhiran `-staging`, sehingga keduanya bisa terpasang berdampingan di satu perangkat. Setelah flavor ada, perintah `flutter build apk`/`flutter build appbundle` wajib menyertakan `--flavor production` atau `--flavor staging`.

`flutter test --platform chrome` saat ini tidak didukung: widget/integration tests memakai `drift/native` (`NativeDatabase.memory()`), yang menarik `dart:ffi` dan gagal dikompilasi ke JavaScript. Ini berbeda dari aplikasi web; `main.dart` memilih repository memori pada web, dan `flutter build web --debug` berhasil. Web demo tidak persisten dan datanya hilang saat reload. Jalankan widget tests dengan `flutter test` pada VM/native.

- Build Windows perlu komponen **C++ ATL** dari Visual Studio Build Tools (error `atlstr.h` jika belum terpasang). Build Android/iOS perlu toolchain platform terkait.
- Integrasi API/PostgreSQL telah dijalankan pada database uji disposable yang terpisah; database lokal aplikasi tidak dipakai oleh tes.
