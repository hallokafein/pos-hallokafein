# Black-box & white-box test record

Tanggal pelaksanaan: **6 Oktober 2026**. Semua test otomatis di bawah dijalankan di workspace lokal pada database uji sekali pakai, bukan database produksi atau VPS.

## Hasil singkat

| Jenis | Jalur yang diuji | Hasil |
|---|---|---:|
| White-box API | Build, ESLint, Jest unit + HTTP/in-memory E2E | Build/lint lulus; **69 lulus, 14 dilewati** dari 83 test Jest |
| White-box PostgreSQL | Migrasi lengkap + transaksi order, inventory, pricing/auth API | **14 lulus** (3 + 8 + 3), tidak ada yang dilewati pada tiga suite terpilih |
| White-box Flutter | Analyze, seluruh `flutter test` | Analyze bersih; **58 lulus** |
| Black-box HTTP API | HTTP ke container API production image, database PostgreSQL uji yang baru | **36 dari 36 pemeriksaan lulus** |
| Black-box dari aplikasi mobile nyata | Perangkat fisik/emulator melawan staging melalui HTTPS | **Belum dijalankan**; tidak ada staging endpoint/perangkat yang dikonfigurasi |

`POSTGRES_TEST_DATABASE_URL` diatur khusus untuk tiga suite PostgreSQL. Hasil 14 test yang dilewati pada `npm run test:api` adalah suite integrasi otomatis yang mensyaratkan URL tersebut; suite integrasi dijalankan terpisah dan lulus. Jangan menyamakan test HTTP ke container lokal dengan pengujian staging/VPS.

## Definisi lapisan

- **White-box:** memeriksa implementasi internal—aturan service, DTO/guard, perubahan database, transaksi, dan alur kode dengan mock atau fixture yang diketahui. Hasil lulus membuktikan skenario yang diuji, bukan semua kemungkinan.
- **Black-box:** mengirim request HTTP seperti klien ke API yang sedang hidup, memeriksa status, body, dan efek persisten tanpa memanggil service dari dalam proses. Smoke test di bawah memakai API NestJS production image dan database PostgreSQL disposable.
- Widget/API contract tests Flutter menggunakan fake transport; itu white-box/contract test untuk client, **bukan** bukti koneksi perangkat ke API remote berhasil.

## Apa yang dijalankan

### White-box API: build, lint, unit dan HTTP tests

Dari root repository:

```bash
npm run build:api
npm run lint:api
npm run test:api
```

Hasil run: build sukses, ESLint sukses, Jest **69 passed / 14 skipped**. Unit tests memeriksa logika autentikasi, menu, order, inventory, impor/ekspor workbook, rate limit, dan CLI. HTTP E2E in-process memakai Supertest untuk health, session, DTO, guard, rate-limit, dan transfer. Sebagian dependency/mock digunakan pada suite ini.

### White-box PostgreSQL: migrasi, order, inventory, dan pricing/auth

Database disposable khusus test disediakan lokal bernama `hallo_kafein_blackbox_wb_test` di PostgreSQL Docker Compose. Ketiga suite membuat schema acak, menerapkan seluruh migrasi di schema itu, lalu menghapus schema saat teardown. Perintah dan hasil:

```bash
POSTGRES_TEST_DATABASE_URL='postgresql://pos:***@127.0.0.1:5433/hallo_kafein_blackbox_wb_test?schema=public' npm run test:integration:postgres
POSTGRES_TEST_DATABASE_URL='postgresql://pos:***@127.0.0.1:5433/hallo_kafein_blackbox_wb_test?schema=public' npm --workspace @hallo-kafein/api run test:integration:inventory
POSTGRES_TEST_DATABASE_URL='postgresql://pos:***@127.0.0.1:5433/hallo_kafein_blackbox_wb_test?schema=public' npm --workspace @hallo-kafein/api run test:integration:pricing
```

Hasil: `postgres.integration.spec.ts` **3/3**, `inventory-reorder.integration.spec.ts` **8/8**, `pricing-policy.integration.spec.ts` **3/3**.

Cakupan mencakup deployment migrasi, harga yang dihitung server, penolakan snapshot harga palsu tanpa write parsial, idempotensi order/receipt, pemakaian stok tepat satu kali saat fulfillment selesai, penerimaan stok dan average cost, akses Owner/Barista, autentikasi, provisioning outlet dan isolasi tenant.

> Suite membuat dan menghapus schema dengan `DROP SCHEMA ... CASCADE`. URL wajib menuju database testing disposable dan role khusus. Jangan pernah mengarahkannya ke database produksi. Role Compose lokal di lingkungan ini adalah superuser development; gunakan database/role terpisah berizin minimum pada lingkungan tim.

### White-box Flutter: analyze, seluruh test, dan integrasi offline

Dari `apps/mobile`:

```bash
flutter analyze
flutter test
```

Hasil run: analyzer **No issues found**, Flutter test **58 lulus**. Seluruh folder test mencakup model/uang, auth dan sesi, API contract/client, controller, UI/widget, checkout, inventory, transfer outlet, scope outlet, serta pemulihan SQLite/outbox setelah restart. Test memakai transport palsu; ia tidak memanggil API yang hidup.

Subset kontrak dan integrasi offline juga dijalankan terpisah: 20 test lulus.

### Black-box API: smoke test HTTP yang reusable

Script baru: [blackbox-smoke.mjs](../apps/api/scripts/blackbox-smoke.mjs).

Script memakai `fetch` ke URL API yang dipanggil lewat HTTP. Ia tidak mengimpor controller/service NestJS. Skenario: health, validasi bootstrap, bootstrap Owner pertama, restore sesi, akses menu tanpa/dengan token, login, penutupan bootstrap, penolakan outlet ID buatan, harga dan pajak order oleh server, retry idempotent, penolakan harga klien palsu, daftar order per sesi, fulfillment ID tidak dikenal, stok awal, penerimaan manual + retry, koreksi stok, histori, dan logout/revokasi sesi.

Pada run ini, image production API dijalankan di container lokal dan diarahkan ke database disposable dengan migrasi sudah diterapkan. Hasil aktual: **36/36 lulus**. Owner PIN unlock tidak termasuk karena bootstrap HTTP tidak mengeluarkan PIN; PIN dibuat/diberikan melalui provisioning CLI. Database uji di-reset sebelum run supaya bootstrap dimulai dari kosong.

Contoh menjalankan pada mesin lokal setelah menyiapkan API + database uji kosong:

```bash
BLACKBOX_API_BASE_URL='http://127.0.0.1:3000' \
BLACKBOX_BOOTSTRAP_SECRET="$BLACKBOX_TEST_BOOTSTRAP_SECRET" \
node apps/api/scripts/blackbox-smoke.mjs
```

Script menolak host remote kecuali URL HTTPS dan `BLACKBOX_ALLOW_REMOTE=YES` diberikan secara eksplisit. Hanya jalankan terhadap staging disposable yang mengizinkan pembuatan akun uji; smoke test membuat outlet, owner, transaksi, dan data inventory, dan tidak menghapus data di API sesudah selesai. Jangan gunakan endpoint production atau secret production.

Untuk URL HTTPS staging yang memang disetujui untuk tes:

```bash
BLACKBOX_API_BASE_URL='https://staging.example.com' \
BLACKBOX_ALLOW_REMOTE=YES \
BLACKBOX_BOOTSTRAP_SECRET="$BLACKBOX_TEST_BOOTSTRAP_SECRET" \
node apps/api/scripts/blackbox-smoke.mjs
```

Jalankan hanya jika endpoint bootstrap staging masih terbuka/kosong. Bootstrap yang sudah dipakai akan menolak pembuatan Owner pertama dan smoke test berhenti. Untuk uji ulang pada staging yang sudah punya data, gunakan database/instance staging yang dapat di-reset secara aman, atau jalankan rangkaian black-box dengan kredensial akun uji yang disiapkan oleh operator.

## Catatan penyetelan skenario

Saat menguji endpoint order, gunakan semua pilihan menu wajib. Contoh `aren-latte` harus menyertakan modifier `iced`/`hot` dan `fresh-milk`/`oat-milk`; request tanpa pilihan wajib memang ditolak dengan `409`. Order tunai juga harus mengirim `amountReceived` setidaknya sebesar total server.

Inventory `GET /inventory/items` mengembalikan item + kuantitas + reorder level; flag `isLowStock` tidak dihitung oleh API. Karena itu smoke test memeriksa balance/reorder level langsung dan bukan field yang tidak ada.

## Batasan dan tindak lanjut sebelum rilis

1. **Belum ada black-box mobile-to-staging.** Perlu endpoint HTTPS staging, build Android dengan `POS_API_BASE_URL` staging, perangkat/emulator dan akun test. Tidak ada akses/otorisasi staging endpoint pada run ini.
2. **PIN provisioning di luar bootstrap HTTP.** Smoke test tidak menguji PIN unlock. Pengujian itu memerlukan PIN uji yang dibuat operator lewat proses provisioning; jangan taruh PIN riil di log/dokumen.
3. Test belum mencakup beban tinggi, multi-kasir serentak dalam jaringan kedai, pemulihan backup, TLS certificate pada Android, printer fisik, rekonsiliasi settlement QRIS, atau legalitas pajak. Itu perlu test staging/manual dan keputusan operasional.
4. Smoke test menciptakan data uji di database target dan tidak menghapusnya. Gunakan database staging disposable dan lakukan reset hanya sesuai prosedur operator.

## Perintah ulang yang disarankan

```bash
# White-box API
npm run build:api && npm run lint:api && npm run test:api

# PostgreSQL integration — hanya disposable DB
export POSTGRES_TEST_DATABASE_URL='postgresql://pos_test:***@localhost:5433/hallo_kafein_test?schema=public'
npm run test:integration:postgres
npm --workspace @hallo-kafein/api run test:integration:inventory
npm --workspace @hallo-kafein/api run test:integration:pricing

# White-box Flutter
(cd apps/mobile && flutter analyze && flutter test)

# Black-box HTTP terhadap target yang diotorisasi dan aman
BLACKBOX_API_BASE_URL='https://staging.example.com' \
BLACKBOX_ALLOW_REMOTE=YES \
BLACKBOX_BOOTSTRAP_SECRET="$BLACKBOX_TEST_BOOTSTRAP_SECRET" \
node apps/api/scripts/blackbox-smoke.mjs
```
