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

## Fitur saat ini

- Login/bootstrap akun Owner memakai API; identitas dan peran dipulihkan melalui sesi server. Token disimpan dengan secure storage platform, dan Android backup dinonaktifkan agar key terenkripsi tidak terpisah dari data.
- Role dan outlet berasal dari identitas server, bukan pilihan peran lokal. Data Drift pengguna server dipisahkan per outlet; database demo tetap berbeda dan cache lama tidak dihapus saat berganti akun.
- Katalog mock Hallo.Kafein, cari/filter kategori, produk tersedia/habis, serta pilihan ukuran/suhu, susu, tingkat gula, extra shot dan add-on.
- Checkout manual **Tunai** dan **QRIS**. Tidak ada service charge atau payment gateway. Pajak sementara 11% dikenakan atas subtotal setelah diskon. Tunai menerima input nominal dan menghitung kembalian.
- Order lokal langsung masuk ke antrean/outbox Drift, memakai ID perangkat sebagai idempotency key, dan disinkronkan ke API tanpa duplikasi. Perubahan status fulfillment untuk order server disimpan sebagai retryable PATCH terpisah dari pembuatan order.
- Tab BI mengelompokkan Analisis, Laporan Penjualan, Transaksi, dan HPP & Harga. Inventory berdiri sebagai menu navigasi tersendiri untuk sesi server Owner dan Barista; keduanya memiliki tampilan dan kemampuan yang sama untuk mengelola bahan, biaya/HPP, resep, stok, batas restock, supplier, dan riwayat. Mode demo/offline tidak membuka Inventory. HPP dihitung dari bahan, isi/harga kemasan, dan takaran resep dengan rekomendasi harga berdasar target margin kotor (`HPP ÷ (1 − margin)`). Perubahan resep atau harga bahan memperbarui HPP; harga jual tetap diubah melalui fitur pengaturan menu tersendiri. Item yang sudah di keranjang mempertahankan harga lama; transaksi menyimpan snapshot harga.
- SQLite via Drift menyimpan transaksi/outbox dan cache server, bahan, resep, serta pengaturan HPP/harga pada aplikasi native. BI/report/CSV membaca gabungan order outlet yang tersimpan lokal dan yang berhasil diambil dari server. Demo web memakai repository memori; datanya hilang saat reload.
- Tombol Online/Offline memicu antrean sync saat online; order lokal tetap dapat dicatat ketika server tidak tersedia. Jangan pakai HTTP pada produksi; gunakan HTTPS.

## Cek kualitas

```bash
dart run build_runner build
flutter analyze
flutter test
flutter build web --debug
flutter build apk --debug
```

`flutter test --platform chrome` saat ini tidak didukung: widget/integration tests memakai `drift/native` (`NativeDatabase.memory()`), yang menarik `dart:ffi` dan gagal dikompilasi ke JavaScript. Ini berbeda dari aplikasi web; `main.dart` memilih repository memori pada web, dan `flutter build web --debug` berhasil. Web demo tidak persisten dan datanya hilang saat reload. Jalankan widget tests dengan `flutter test` pada VM/native.

- Build Windows perlu komponen **C++ ATL** dari Visual Studio Build Tools (error `atlstr.h` jika belum terpasang). Build Android/iOS perlu toolchain platform terkait.
- Integrasi API/PostgreSQL telah dijalankan pada database uji disposable yang terpisah; database lokal aplikasi tidak dipakai oleh tes.
