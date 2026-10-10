# Hallo.Kafein POS — Tech Stack

Dokumen ini mencatat teknologi yang dipakai oleh scaffold Hallo.Kafein POS saat ini, peran setiap teknologi, dan alasan pemilihannya. Ini mendokumentasikan fondasi proyek, bukan berarti seluruh fitur POS sudah diimplementasikan.

## Ringkasan arsitektur

```text
Aplikasi Flutter (Android / iOS / Web)
  ├─ Riverpod       : state dan dependency management
  ├─ go_router      : navigasi
  ├─ Dio            : komunikasi HTTP ke API
  └─ Drift + SQLite : cache dan antrean transaksi offline
                │ REST / JSON
                ▼
NestJS 12 + TypeScript API
  ├─ class-validator + class-transformer : validasi dan transformasi request
  └─ Prisma Client + PostgreSQL adapter  : akses data bertipe
                │
                ▼
PostgreSQL 18 — sumber data utama
```

- **Sumber kebenaran:** PostgreSQL di backend. SQLite di perangkat untuk data lokal/outbox, bukan pengganti database pusat.
- **Sinkronisasi offline:** scaffold menyimpan antrean order dengan idempotency key agar retry tidak menciptakan transaksi ganda. Backend tetap harus memvalidasi harga, stok, otorisasi, dan pembayaran saat menerima sinkronisasi.
- **Workspace:** `apps/mobile` berisi aplikasi Flutter, `apps/api` berisi API NestJS.

## Aplikasi mobile

| Teknologi | Peran | Alasan dipilih |
|---|---|---|
| **Flutter + Dart** | Aplikasi mobile lintas platform; scaffold menargetkan Android dan iOS serta menyertakan web. | Satu codebase dapat dipakai lintas perangkat, cocok untuk POS yang perlu berjalan di ponsel/tablet dan memungkinkan UI konsisten. |
| **Material 3** | Sistem komponen dan tema UI Flutter. | Menyediakan komponen aksesibel dan pola desain konsisten, serta dapat dikustomisasi mengikuti identitas visual Hallo.Kafein. |
| **Riverpod (`flutter_riverpod`)** | State management dan dependency injection. | Memisahkan state dari widget, memudahkan pengujian, serta cocok untuk state koneksi, keranjang, sesi kasir, dan sinkronisasi. |
| **go_router** | Routing / navigasi aplikasi. | Mendukung deklarasi route dan deep link dengan integrasi Flutter, sehingga alur seperti kasir, riwayat, dan pengaturan lebih mudah diatur. |
| **Dio** | HTTP client untuk REST API. | Menyediakan konfigurasi terpusat, interceptor, timeout, dan dukungan pembatalan request—berguna untuk autentikasi dan retry sinkronisasi. |
| **Drift + SQLite (`drift_flutter`)** | Database lokal terstruktur, termasuk tabel outbox order. | SQLite tersedia lokal di perangkat sehingga draft/transaksi tertunda dapat bertahan saat jaringan putus; Drift memberi query dan skema bertipe serta code generation. |

Dependency Flutter dicatat di [pubspec.yaml](../apps/mobile/pubspec.yaml). Implementasi awal database lokal ada di [app_database.dart](../apps/mobile/lib/data/local/app_database.dart); generator menghasilkan file pendampingnya.

## Backend API

| Teknologi | Peran | Alasan dipilih |
|---|---|---|
| **Node.js** | Runtime JavaScript untuk menjalankan API dan tooling backend. | Ekosistem TypeScript/Node yang luas dan cocok untuk API I/O-bound yang melayani aplikasi mobile. |
| **TypeScript** | Bahasa backend dengan tipe statis di atas JavaScript. | Membantu menangkap kesalahan tipe lebih awal dan menjaga kontrak antara controller, service, dan model data. |
| **NestJS 12** | Framework REST API dan struktur modul backend. | Memberi pola module/controller/provider yang konsisten, dependency injection, lifecycle hooks, dan mudah dikembangkan ketika domain POS bertambah. |
| **Express melalui `@nestjs/platform-express`** | HTTP platform adapter NestJS. | Adapter yang matang dan umum untuk endpoint REST, middleware, CORS, serta pengujian HTTP. |
| **class-validator** | Validasi DTO dan input request berbasis decorator. | Membantu menolak request tidak valid sebelum masuk ke business logic. |
| **class-transformer** | Transformasi payload menjadi DTO/class dan konversi tipe. | Bekerja bersama `ValidationPipe` NestJS agar validasi dan transformasi request terpusat. |
| **RxJS** | Primitive Observable yang digunakan ekosistem NestJS. | Menjaga kompatibilitas dengan pola dan API framework NestJS, terutama bila endpoint/asinkronisasi berkembang. |
| **CORS + ValidationPipe NestJS** | Pengaturan akses lintas origin dan validasi request global. | Menyediakan baseline API: whitelist properti yang diterima, menolak field asing, dan membatasi origin sesuai konfigurasi. |

API menggunakan REST dengan prefix `/api/v1`. Bootstrap ada di [main.ts](../apps/api/src/main.ts), dan health endpoint awal menjadi pemeriksaan dasar layanan.

## Database dan akses data

| Teknologi | Peran | Alasan dipilih |
|---|---|---|
| **PostgreSQL 18** | Database relasional pusat. | Mendukung transaksi, constraint, indeks, dan relasi yang dibutuhkan untuk konsistensi order, outlet, staf, dan menu. |
| **Prisma ORM 7** | Definisi schema, migrasi, dan ORM/type-safe client. | Schema terdeklarasi dan client bertipe mengurangi query yang tidak konsisten; tool migrasi membantu perubahan struktur database secara terkontrol. Prisma 7 dipatok karena versi 8 masih diperlakukan sebagai release candidate saat stack ini ditetapkan. |
| **`@prisma/adapter-pg` + `pg`** | Adapter Prisma dan driver koneksi PostgreSQL untuk Node. | Memungkinkan Prisma memakai driver PostgreSQL dan connection string yang eksplisit pada konfigurasi API. |
| **Prisma Client hasil generate** | API akses database yang dibuat dari schema Prisma. | Tipe model dan query mengikuti schema proyek; perlu dijalankan ulang setelah schema berubah. |
| **Docker Compose** | Konfigurasi opsional layanan PostgreSQL lokal. | Menyamakan cara developer menyalakan database lokal dan memudahkan setup tanpa instalasi PostgreSQL manual; Docker belum tersedia di lingkungan saat dokumentasi dibuat. |

Schema awal ada di [schema.prisma](../apps/api/prisma/schema.prisma), konfigurasi Prisma di [prisma.config.ts](../apps/api/prisma.config.ts), dan layanan database lokal didefinisikan di [docker-compose.yml](../docker-compose.yml).

### Model Prisma yang diimplementasikan

Schema saat ini mencakup 16 model operasional: `Outlet`, `User`, `MenuItem`, `AuthSession`, `Order`, `OrderLine`, `OrderStatusEvent`, `InventoryItem`, `InventoryPackageLot`, `OpenedInventoryPackage`, `InventoryRecipe`, `RecipeLine`, `Supplier`, `GoodsReceipt`, `GoodsReceiptLine`, dan `StockMovement`, dengan enum status/role/unit terkait.

Schema ini memodelkan katalog/order, snapshot recipe, inventory, penerimaan/supplier, paket, serta ledger mutasi dasar; ia belum menjadi ERP lengkap. Tidak ada payment/refund ledger, payment provider, purchase order, reservations/FEFO order, production batch, menu/resep versioning, atau BI/ML data mart. Lihat [schema Prisma](../apps/api/prisma/schema.prisma) untuk sumber kebenaran dan [ERD implemented v1](design/pos-database-diagrams/erd-implemented-v1.mmd) untuk ringkasan.

Flutter menyediakan Inventory UI bagi Owner dan Barista bersama: bahan, biaya/HPP, resep, supplier, penerimaan, adjustment, paket dan mutasi. Resep dapat ditautkan/menu baru dibuat saat menyimpan resep; rekomendasi harga dihitung dari HPP dengan margin default 60%, sementara harga/margin menu hanya Owner. Ini status implementasi, bukan otomatis bagian acceptance criteria MVP.

## Tooling pengembangan dan kualitas

| Teknologi | Peran | Alasan dipilih |
|---|---|---|
| **npm workspaces** | Mengelola workspace Node backend dari root proyek. | Satu lockfile dan perintah terpusat untuk backend; aplikasi Flutter tetap memakai Pub. |
| **Prisma CLI** | Validasi schema, generate client, dan migrasi database. | Menjaga workflow database dapat diulang lewat skrip npm. |
| **build_runner + drift_dev** | Menghasilkan implementasi database Drift dan kode terkait dari definisi Dart. | Mengurangi boilerplate dan menjaga kode database mengikuti deklarasi tabel. |
| **Nest CLI** | Menjalankan build dan perintah pengembangan NestJS. | Mengikuti workflow resmi NestJS; CLI/schematics saat ini versi 11 untuk kompatibilitas tooling, sedangkan framework runtime NestJS versi 12. |
| **TypeScript ESLint + ESLint** | Lint kode TypeScript backend. | Menemukan pola berisiko dan menjaga konsistensi kode secara otomatis. |
| **Jest + ts-jest + Supertest** | Unit, HTTP E2E, dan integrasi PostgreSQL API. | Unit tests memeriksa service/controller; HTTP suites memeriksa kontrak route/guard; suite terpisah dapat menerapkan migrasi pada schema sementara PostgreSQL bila database test tersedia. Lihat [panduan testing](testing.md); test bukan hanya smoke test health. |
| **Flutter analyzer + flutter_test** | Analisis statis dan widget/unit test Flutter. | Menemukan kesalahan Dart dan memverifikasi UI dasar tanpa menjalankan perangkat fisik. |
| **Prettier** | Format kode TypeScript. | Menyamakan format source agar lebih mudah dibaca dan direview. |
| **dotenv** | Memuat konfigurasi lokal dari environment file. | Memisahkan konfigurasi lokal (misalnya `DATABASE_URL`) dari source code. File `.env` tidak untuk dibagikan atau dimasukkan ke Git. |

Konfigurasi dependensi backend ada di [apps/api/package.json](../apps/api/package.json), Flutter di [pubspec.yaml](../apps/mobile/pubspec.yaml), dan skrip workspace di [package.json](../package.json).

## Versi dan status setup

- Flutter/Dart dan versi package aktual mengikuti SDK serta lockfile Pub (`pubspec.lock`).
- Backend menggunakan NestJS 12, Prisma 7.10, dan TypeScript 6; versi package dikunci melalui manifest/lockfile npm.
- Versi runtime Node.js yang sedang tersedia dan hasil pemeriksaan setup terbaru dijelaskan di [README setup](../README.md).
- Flutter analyze, widget test, build web debug, build Android debug, API build/lint/test, Prisma schema validation, dan Prisma Client generation telah berhasil dijalankan pada pemeriksaan terakhir.
- Android SDK masih melaporkan command-line tools/lisensi yang perlu dilengkapi. Docker tidak tersedia, sehingga PostgreSQL, koneksi API ke database, dan migrasi belum diuji.
- `npm audit` saat pemeriksaan setup melaporkan advisory high pada dependency tree Prisma. Evaluasi sebelum produksi; jangan jalankan perbaikan otomatis yang mengubah major version tanpa uji kompatibilitas.

## Catatan keputusan

Pilihan stack mendukung kebutuhan POS yang tetap dapat mencatat pekerjaan ketika koneksi tidak stabil: UI berjalan lokal, SQLite menyimpan outbox, lalu API memproses sinkronisasi dengan PostgreSQL sebagai sumber data utama. Outbox bukan jaminan bahwa transaksi sudah diterima server; UI perlu menampilkan status tertunda/berhasil/gagal dan backend harus idempotent.
