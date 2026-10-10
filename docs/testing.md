# Panduan Testing Hallo.Kafein POS

Dokumen ini menjelaskan pengujian yang sudah ada pada aplikasi Flutter POS dan API NestJS/PostgreSQL, alasan setiap lapisan dipakai, perilaku yang diperiksa, dan cara menjalankannya. Tujuan testing adalah menangkap regresi lebih dekat ke sumbernya: logika bisnis diuji cepat secara terisolasi, alur UI/API diuji di batas antarkomponen, dan penyimpanan diuji terhadap PostgreSQL sungguhan. Catatan hasil run black-box dan white-box terakhir, beserta HTTP smoke-test yang bisa diulang, ada di [testing-blackbox-whitebox.md](testing-blackbox-whitebox.md).

## Ringkasan lapisan pengujian

| Jenis | Yang diuji | Mengapa digunakan |
|---|---|---|
| Unit test | Fungsi/model, service, controller dengan dependency palsu (mock) | Cepat dan terarah; memudahkan memeriksa aturan bisnis serta kasus gagal tanpa perlu server/database. |
| UI/widget test | Tampilan Flutter dan interaksi pengguna pada widget tree | Memeriksa apa yang benar-benar terlihat/terjadi saat kasir atau Owner menekan tombol, memasukkan data, dan berpindah ukuran layar. |
| Kontrak API di mobile | Serialisasi request, parsing response, header, cursor, dan pemetaan model menggunakan transport palsu | Menangkap ketidakcocokan format mobile–server tanpa bergantung pada jaringan atau server aktif. |
| Integrasi mobile | Beberapa bagian mobile bersama-sama, termasuk controller, repository, SQLite/Drift, dan pemulihan offline | Memeriksa perilaku lintas-lapisan seperti outbox setelah aplikasi dibuka ulang, bukan hanya fungsi tunggal. |
| E2E HTTP API | Endpoint NestJS melalui HTTP in-process dengan Supertest | Memeriksa rute, status/response, DTO validation, guard, dan cara controller memanggil service dari perspektif klien API. Beberapa suite memakai service/database mock; ini bukan klaim bahwa server produksi sedang diuji. |
| Integrasi PostgreSQL | Migrasi Prisma dan alur API/service terhadap PostgreSQL nyata pada schema sementara | Memverifikasi SQL/migrasi, transaksi, persistensi, isolasi outlet, stok, dan idempotensi yang tidak dapat dibuktikan oleh mock. |
| Analisis, lint, dan build | Pemeriksaan statis Dart/TypeScript serta kompilasi | Menangkap kesalahan tipe/sintaks dan masalah kualitas sebelum atau di luar eksekusi tes. Ini pemeriksaan kualitas, bukan pengganti test perilaku. |
| Manual smoke test | Aplikasi dan API yang dijalankan lokal pada perangkat/desktop target | Memeriksa konfigurasi runtime, konektivitas jaringan, dan perilaku platform yang tidak dicakup widget/unit test. Checklist ada di bawah; langkah manual tidak dihitung sebagai tes otomatis. |

## Flutter — aplikasi mobile

Semua tes Flutter berada di `apps/mobile/test/` dan dijalankan dengan `flutter_test`. Fake HTTP adapter digunakan agar tes tidak memerlukan API yang hidup. Database lokal untuk tes menggunakan Drift/SQLite sementara atau in-memory, bukan database produksi.

### 1. Unit test model dan aturan hitung

**File:** `pos_models_test.dart`, `rupiah_input_formatter_test.dart`, `pos_outlet_scope_test.dart`.

Yang diperiksa:
- Harga modifier, jumlah baris keranjang, format dan pembulatan Rupiah.
- Perhitungan HPP resep, biaya bahan yang hilang/tidak valid, dan rekomendasi harga jual berdasarkan margin.
- Pajak dan total tagihan.
- Format input angka saat mengetik/menempel serta posisi caret.
- Encode/decode snapshot pesanan dan pemetaan ID outlet ke nama database yang stabil dan terpisah.

**Alasan:** perhitungan uang dan serialisasi merupakan aturan deterministik yang sering dipakai banyak bagian; unit test menjaga hasil tepat tanpa perlu membuka UI atau server.

Contoh dari pola test model:

```dart
expect(recommendedSalePrice(hpp: 8000, targetMarginPercent: 60), 20000);
expect(formatRupiahInput('1000000'), '1.000.000');
```

### 2. Test client dan kontrak API

**File:** `pos_api_client_test.dart`, `pos_api_contract_test.dart`.

Yang diperiksa:
- Restore sesi, pengiriman token `Bearer`, logout/pencabutan sesi, dan penghapusan token lokal saat respons kedaluwarsa atau malformed.
- Pengambilan halaman pesanan berikutnya memakai cursor dari server.
- Parsing menu dan batasan pilihan modifier.
- Payload pembuatan pesanan mengirim ID produk/modifier dan jumlah, bukan harga/total yang dapat dimanipulasi dari klien.

**Alasan:** tes ini menjaga kontrak antara Flutter dan REST API sambil tetap deterministik ketika tidak ada koneksi jaringan.

Contoh asersi kontrak payload:

```dart
expect(line['productId'], 'espresso');
expect(line['quantity'], 1);
expect(line.containsKey('unitPrice'), isFalse);
expect(payload!.containsKey('total'), isFalse);
```

### 3. Test controller dan alur offline

**File:** `pos_controller_test.dart`, `offline_recovery_integration_test.dart`.

Yang diperiksa:
- Checkout memakai katalog cache ketika offline dan pesanan disimpan sebagai pending tanpa mencoba mengirimnya.
- Perhitungan jumlah dibayar/kembalian, metode QRIS, validasi uang tunai yang kurang, dan status pemenuhan.
- Perubahan status pesanan yang sudah ada masuk antrean sinkronisasi durable.
- Bahan/resep/HPP dan harga Owner memengaruhi produk/pesanan selanjutnya, bukan mengubah snapshot pesanan lama.
- Pesanan offline bertahan setelah file SQLite dibuka ulang, diunggah satu kali saat online, dan pesanan dari server yang tidak ada di outbox lokal direkonsiliasi.

**Alasan:** aplikasi POS harus tetap dapat dipakai saat jaringan putus; pengujian ini mengecek koordinasi controller–repository–SQLite dan mencegah pesanan ganda/hilang.

Contoh yang memperlihatkan sifat integrasi offline:

```dart
repository.setOnline(true);
await repository.syncPendingOrders();
expect(createCalls, 1);
await repository.syncPendingOrders();
expect(createCalls, 1); // outbox yang sudah diakui tidak dikirim ulang
```

### 4. Widget test / test UI Flutter

**File:** `widget_test.dart`, `auth_screen_test.dart`, `owner_inventory_screen_test.dart`.

Yang diperiksa:
- Shell kasir pada layout ponsel/tablet, ukuran sempit/pendek, scrolling checkout, dan reduced motion.
- Alur buka kunci PIN Owner, status saat request tertunda, dan pesan jika endpoint belum tersedia.
- Keranjang, checkout, antrean/riwayat transaksi, BI/ekspor CSV, katalog kosong, dan kalkulasi HPP/harga pada UI.
- Bootstrap menolak secret pendek sebelum request dan menerangkan jeda setelah rate limit.
- Layar persediaan menampilkan stok/pergerakan, memfilter histori, mengubah batas restock, mencatat stok masuk/penyesuaian, serta mengganti resep dengan ID item server.

Fake API dipakai untuk memberi respons yang dapat diprediksi; jadi tes widget memvalidasi UI dan request yang dibangunnya, bukan ketersediaan API sungguhan.

Contoh gaya interaksi widget:

```dart
await tester.tap(find.text('Buat outlet dan akun owner'));
await tester.pumpAndSettle();
expect(find.text('Rahasia bootstrap harus minimal 24 karakter'), findsOneWidget);
expect(api.bootstrapCalls, 0);
```

## API — NestJS dan PostgreSQL

API menggunakan Jest, `@nestjs/testing`, dan Supertest. File `*.spec.ts` di `apps/api/src/` umumnya mengisolasi service/controller dengan mock; suite di `apps/api/test/` menguji HTTP atau integrasi database.

### 1. Unit test service/controller/CLI

**File utama:**
- `src/orders/orders.service.spec.ts`
- `src/inventory/inventory.service.spec.ts` dan `src/inventory/inventory.controller.spec.ts`
- `src/menu/menu.service.spec.ts`
- `src/auth/auth.controller.spec.ts`
- `src/cli/create-outlet.spec.ts`

Yang diperiksa:
- Harga dan label produk berasal dari katalog server; subtotal/pajak/total dihitung server.
- Harga snapshot palsu/kedaluwarsa, produk atau modifier tidak valid, dan pembayaran tunai kurang ditolak sebelum penyimpanan.
- Pesanan/riwayat, menu, persediaan, supplier, dan resep selalu dibatasi ke outlet pada sesi; data biaya/kontak dibatasi sesuai peran.
- Penerimaan stok idempotent hanya jika key dipakai ulang dengan payload yang sama; payload berbeda menghasilkan konflik.
- Route mutation memerlukan autentikasi/Owner dan identitas outlet/aktor berasal dari sesi tepercaya.
- Input CLI dinormalisasi/ditolak sebelum akses database dan error tidak membocorkan kredensial.

**Alasan:** mock memudahkan menguji kondisi tepi (misalnya payload manipulasi) secara cepat dan memastikan service tidak memanggil operasi tulis saat request seharusnya ditolak.

Contoh dari unit test pesanan:

```ts
await expect(service.create('outlet-id', forged)).rejects.toBeInstanceOf(
  ConflictException,
);
expect(create).not.toHaveBeenCalled();
```

### 2. E2E HTTP API tanpa PostgreSQL nyata

**File:** `test/app.e2e-spec.ts`, `test/auth-rate-limit.e2e-spec.ts`.

Yang diperiksa melalui request HTTP ke aplikasi Nest yang dibuat dalam tes:
- Health endpoint, restore identity sesi, Owner-mode unlock, autentikasi pada query transaksi, validasi DTO dan penolakan properti tambahan, serta outlet scope dari identitas sesi.
- Perlindungan brute force untuk login/bootstrap, status `429`, header `Retry-After`, dan izin mencoba kembali setelah jendela waktu berakhir.

Pada suite ini beberapa service/guard sengaja diganti dengan mock untuk mengisolasi kontrak controller/HTTP. Keamanan database dan alur persistensi dicek oleh unit/integration test lain.

Contoh pola Supertest:

```ts
await request(app.getHttpServer())
  .get('/api/v1/orders')
  .set('Authorization', 'Bearer test-token')
  .expect(200);
expect(orders.list).toHaveBeenCalledWith('outlet-id', expect.any(Object));
```

### 3. Integrasi dengan PostgreSQL nyata

**File:** `test/postgres.integration.spec.ts`, `test/inventory-reorder.integration.spec.ts`, `test/pricing-policy.integration.spec.ts`.

Yang diperiksa:
- Semua migrasi dapat diterapkan pada schema kosong dan kolom/tabel POS yang diharapkan tersedia.
- Harga menu/modifier, pajak, kembalian, snapshot resep, transaksi pesanan, dan retry memakai idempotency key menghasilkan satu hasil tersimpan.
- Harga palsu ditolak tanpa sebagian transaksi tertulis; fulfillment memicu konsumsi stok/event hanya sekali.
- API restock Owner tersimpan dan terlihat melalui GET, input negatif/presisi berlebih ditolak, Barista dilarang mengubahnya, dan Owner harus membuka Owner mode dahulu.
- Login/unlock/logout, provisioning outlet dan Owner pertama, hash kredensial, serta isolasi menu/pesanan/PIN antar-outlet.

Tes membuat schema acak di database uji, menjalankan migrasi, lalu menghapus schema itu pada teardown. Ini menguji integrasi database tanpa memakai tabel/schema aplikasi normal.

Contoh pengecekan retry idempotent pada HTTP API:

```ts
const first = await request(app.getHttpServer()).post('/api/v1/orders').send(input);
const retry = await request(app.getHttpServer()).post('/api/v1/orders').send(input);
expect(retry.body.id).toBe(first.body.id);
```

> **Peringatan:** suite PostgreSQL melakukan `CREATE SCHEMA` dan `DROP SCHEMA ... CASCADE` pada database yang ditentukan. Gunakan database uji yang disposable dan role khusus yang punya izin membuat/menghapus schema. Jangan pernah memakai URL database produksi.

## Cara menjalankan

Perintah dijalankan dari root workspace, kecuali ada `cd`.

### Flutter

```bash
cd apps/mobile
flutter pub get
flutter analyze
flutter test
```

Jalankan satu suite saat mengembangkan bagian tertentu:

```bash
flutter test test/pos_models_test.dart
flutter test test/offline_recovery_integration_test.dart
flutter test test/owner_inventory_screen_test.dart
```

Laporan coverage Flutter opsional tersedia melalui:

```bash
flutter test --coverage
```

### API (unit + HTTP suites)

Dari root repository:

```bash
npm run test:api
npm run lint:api
npm run build:api
```

`npm run test:api` menjalankan Jest secara serial (`--runInBand`). Tiga suite integrasi PostgreSQL dilewati bila `POSTGRES_TEST_DATABASE_URL` tidak diisi; karena itu hasil perintah ini tanpa URL **tidak** berarti integrasi PostgreSQL sudah diuji.

Coverage Jest API opsional:

```bash
npm run test:cov --workspace @hallo-kafein/api
```

### API dengan PostgreSQL (opsional tetapi dibutuhkan untuk verifikasi database)

Buat/siapkan database PostgreSQL **khusus testing** terlebih dahulu. Ganti contoh URL berikut dengan kredensial lokal yang sesuai; jangan menaruh kredensial nyata dalam dokumen, screenshot, atau commit.

Bash (Linux/macOS/Git Bash), dari root:

```bash
export POSTGRES_TEST_DATABASE_URL='postgresql://pos_test:local_test_only@localhost:5433/hallo_kafein_test?schema=public'
npm run test:integration:postgres
npm --workspace @hallo-kafein/api run test:integration:inventory
npm --workspace @hallo-kafein/api run test:integration:pricing
```

PowerShell:

```powershell
$env:POSTGRES_TEST_DATABASE_URL = 'postgresql://pos_test:local_test_only@localhost:5433/hallo_kafein_test?schema=public'
npm run test:integration:postgres
npm --workspace @hallo-kafein/api run test:integration:inventory
npm --workspace @hallo-kafein/api run test:integration:pricing
```

Port pada contoh mengikuti konfigurasi lokal Docker Compose workspace ini; sesuaikan jika PostgreSQL Anda memakai port lain. Ketiga perintah menjalankan suite terpisah. Jika ingin satu kali menjalankan keseluruhan API test beserta suite DB, jalankan `npm run test:api` dalam shell yang sama setelah mengatur `POSTGRES_TEST_DATABASE_URL`.

## Checklist smoke test manual

Langkah berikut adalah pemeriksaan manual untuk melengkapi otomasi, **bukan tes otomatis yang dijalankan oleh `flutter test`/Jest**:

1. Jalankan PostgreSQL, migrasi, dan API; cek `GET /api/v1/health` menghasilkan status HTTP 200 dan body health API yang benar.
2. Jalankan aplikasi dengan URL API yang dapat dijangkau dari perangkat/desktop target; login dengan akun uji dan pastikan sesi/outlet yang benar tampil. Untuk perangkat fisik, `localhost` biasanya menunjuk perangkat itu sendiri—gunakan alamat host API yang dapat dijangkau perangkat.
3. Tambah item/modifier, pilih pembayaran, checkout, cek nominal total/kembalian dan status transaksi.
4. Putuskan jaringan setelah katalog berhasil dimuat; buat transaksi offline, tutup/buka ulang aplikasi, pulihkan jaringan, lalu pastikan transaksi tersinkron sekali dan muncul pada daftar.
5. Coba role Barista dan Owner: pastikan navigasi Inventory, bahan, biaya/HPP, resep, stok, supplier, dan histori sama untuk kedua sesi server; pengaturan menu/harga di luar Inventory tetap mengikuti akses Owner. Pastikan data antar-outlet tidak bercampur. Mode demo/offline tidak membuka Inventory.
6. Pada Inventory sebagai Owner dan Barista, tambahkan bahan, ubah batas restock, terima stok, sesuaikan kuantitas, buat/ubah resep, dan periksa histori setelah reload.
7. Uji form pada ukuran layar target dan pastikan input nominal Rupiah, dialog, dan tombol checkout tetap dapat digunakan.

## Batas cakupan saat ini

- Suite widget/API memakai fake transport pada bagian yang memang mengisolasi jaringan; ia tidak membuktikan DNS, firewall, alamat server, TLS, atau server API yang sedang hidup dapat dijangkau perangkat.
- Integrasi PostgreSQL memvalidasi migrasi dan alur backend tertentu, tetapi bukan load test, security audit menyeluruh, atau pengujian deployment produksi.
- Tidak ada klaim angka persentase coverage di dokumen ini. Gunakan perintah coverage untuk melihat laporan aktual; coverage tinggi pun tidak otomatis menjamin semua skenario bisnis sudah benar.
- Smoke test perangkat/desktop di atas perlu dilakukan pada konfigurasi target sebelum rilis.
