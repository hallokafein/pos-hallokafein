# Architecture — Hallo.Kafein POS

- **Status:** dokumentasi kondisi implementasi dan batas arsitektur saat ini; usulan masa depan diberi label. Diperiksa ulang 8 Oktober 2026.
- **Platform produk utama:** Android Flutter. Web bukan target POS produksi dan demo web menggunakan repository in-memory.
- **Backend:** NestJS REST API, Prisma, PostgreSQL.
- **Rujukan:** [PRD](PRD.md), [roadmap data](ROADMAP-DATA-COFFEE-SHOPS.md), [schema Prisma](../apps/api/prisma/schema.prisma), [database design v1](../apps/api/docs/database-design.md).

## 1. Gambaran sistem

```text
Android app (Flutter)
  ├─ Material 3 UI + go_router
  ├─ Riverpod state / controller
  ├─ Dio API client + secure session token
  └─ Drift + SQLite (native): outlet-scoped local data dan order outbox
                       │ HTTPS/REST JSON (wajib produksi)
                       ▼
NestJS API (/api/v1)
  ├─ Auth, owner-mode, menu, orders, inventory modules
  ├─ DTO validation, guards, rate limits, outlet-scoped business logic
  └─ Prisma Client + PostgreSQL adapter
                       │
                       ▼
PostgreSQL (server source of truth)
```

API, PostgreSQL, migrasi produksi, hosting, analytics warehouse, pipeline ETL, CI/CD, dan backup managed tidak otomatis disediakan oleh aplikasi Flutter. Konfigurasi operasional perlu dilakukan terpisah.

## 2. Komponen implementasi

### Android/mobile

- Flutter stable + Dart; Material 3, Riverpod, `go_router`, Dio.
- `main.dart` membangun provider/repository, memulihkan sesi, dan mengatur shell Kasir/Antrean/BI.
- `PosController` mengatur state POS dan interaksi repository.
- `PosApiClient` menangani autentikasi, menu, order, API dan token secure storage.
- `PosOrderRepository` mengabstraksikan repository native Drift dan memory demo; implementasi native menyimpan order di SQLite dan mengirim pending outbox saat online.
- `AppDatabase` memakai Drift/SQLite. Database transaksi server dipilih berdasarkan outlet; demo memakai database terpisah. Web demo memakai memory repository dan datanya tidak persisten setelah reload.
- Android backup dinonaktifkan untuk mencegah secure storage key terpisah dari data terenkripsi.

### API

- NestJS di `apps/api`, global prefix `/api/v1`, REST JSON, validation pipe whitelist/forbid non-whitelisted.
- Modul utama: auth, menu, orders, inventory dan Prisma.
- Auth session token hanya disimpan sebagai hash di server; outlet/role diperoleh dari identitas sesi.
- Order dihargai oleh server dari menu/modifier server; nilai harga klien tidak dipercaya. Order ID/idempotency key unik per outlet.
- Prisma schema menaruh `outletId` pada entitas utama dan menggunakan foreign key gabungan di sejumlah relasi agar referensi lintas outlet tertolak.
- Inventory API mencakup item, resep, receipt manual/supplier, adjustment, mutasi, paket tersegel/terbuka, serta supplier; Flutter Inventory screen tersedia bagi Owner dan Barista untuk item, stok, biaya/HPP, resep, supplier, receipt dan adjustment. Staff-management UI masih belum lengkap/API-only.
- Resep dapat ditautkan ke menu lama atau disimpan bersamaan dengan menu baru; API merekomendasikan harga dari HPP pada margin default 60%. Hanya Owner dapat menetapkan margin/harga menu.

### PostgreSQL

- Source of truth untuk akun, katalog server, order, order lines, status events, bahan/resep, penerimaan dan stock movements.
- Migrasi bersifat append-only. Deploy skema menggunakan `npm run db:deploy`, bukan `migrate dev` pada produksi.
- Tes integrasi PostgreSQL menggunakan database khusus disposable dan membuat schema sementara; jangan gunakan URL produksi.

## 3. Batas tenant dan identitas

Database v1 dapat memuat beberapa outlet independen; setiap sesi POS terautentikasi beroperasi dalam satu `outletId` yang berasal dari sesi server, bukan request client. Ini belum mendefinisikan organisasi/grup usaha atau hak akun untuk mengelola beberapa outlet.

Pemisahan outlet di skema bukan berarti produk sudah menjadi SaaS multi-coffee-shop, dan juga belum mendefinisikan organisasi dengan beberapa outlet. Untuk mengumpulkan data lintas coffee shop atau memberi seorang owner beberapa lokasi, perlu desain eksplisit: entitas merchant/organization, relasi merchant–outlet, role/scope, administrasi, consent untuk analitik gabungan, isolasi, migrasi dan tes adversarial lintas tenant.

Data analitik terpusat di masa depan harus menjadi consumer terpisah dengan akses minimum dan dataset pseudonim/agregat. Endpoint kasir umum tidak boleh membuka data tenant lain.

## 4. Alur request dan transaksi

### Order online

1. UI membuat order dengan ID lokal/idempotency key, snapshot item, metode pembayaran dan waktu kejadian.
2. Native repository menyimpan outbox lokal terlebih dahulu.
3. Jika online dan sesi sah, client mengirim order ke API.
4. Guard mendapatkan user/outlet dari sesi; DTO divalidasi.
5. `OrdersService` mengambil menu/modifier dari DB, menghitung harga di server dan menolak snapshot yang tidak cocok.
6. API membuat order, line, snapshot recipe dan event status di PostgreSQL.
7. Key outlet+idempotency mencegah order ganda saat retry; hasil server disimpan kembali sebagai server copy/cache lokal.

### Offline/retry

- SQLite native menyimpan payload, status sync, waktu percobaan, dan kebutuhan update fulfillment.
- Saat online, repository mengirim pending order berurutan; kegagalan tetap ditandai lokal dan dapat dicoba lagi.
- Transaksi lokal yang belum ada salinan server tidak sama dengan transaksi terkonfirmasi.
- Konflik validasi server memerlukan tindakan operator; data tidak boleh diperbaiki diam-diam.
- Repository web demo in-memory bukan jalur offline persisten untuk penggunaan nyata.

### Fulfillment/stok

- Update fulfillment ke `COMPLETED` berjalan dalam transaksi serializable dan dapat mengonsumsi resep/stok serta mencatat stock movements sesuai implementasi.
- Status sekarang terbatas `PROCESSING` dan `COMPLETED`. Pembatalan/void/refund, payment settlement ledger, multi-tender dan cash-drawer reconciliation belum menjadi model operasional. CASH/QRIS hanya metode yang dicatat; QRIS bukan provider verification.
- Inventory dan resep tersedia di API dan layar Flutter untuk Owner/Barista bersama. Supplier/receipt, adjustment dan package lifecycle juga memiliki UI operasional. Jangan menyamakan UI aktif ini dengan PO/pembelian otomatis, atau menganggapnya sebagai keputusan scope MVP.

## 5. Kontrak dan waktu data

- Harga disimpan dalam integer IDR pada order dan line; service charge tidak dikenakan. Pajak sementara 11% dari subtotal setelah diskon, dengan pembulatan ke rupiah terdekat; konfirmasi kebijakan pajak sebelum produksi.
- `createdAt` request order saat ini datang dari timestamp client dan menjadi tanggal order di API. Server perlu menambah `receivedAt`/ingestion timestamp terpisah sebelum agregasi lintas outlet atau audit keterlambatan offline.
- Tetapkan timezone dan tanggal bisnis outlet untuk laporan; jangan menyamakan waktu device, waktu server, waktu fulfillment dan tanggal settlement.
- Katalog dan order snapshot membantu histori tidak ikut berubah saat menu diperbarui, tetapi versioning katalog/resep penuh belum menjadi arsitektur historis lengkap.
- Metode `QRIS` hanya mencatat pilihan metode; tidak membuktikan dana diterima.
- Fitur Inventory yang berjalan memakai satuan GRAM/MILLILITER/EACH; resep tertaut menu menggerakkan konsumsi stok saat fulfillment. Rekomendasi menu dari resep memakai HPP dengan margin default 60%; harga/margin menu hanya dapat ditetapkan Owner.

## 6. Keamanan, privasi, dan operasi

- Produksi wajib memakai HTTPS dan secret server di environment/secret manager; tidak menanam secret API dalam APK.
- Token client disimpan menggunakan secure storage platform; token database server berbentuk hash.
- Gunakan least privilege untuk DB/API operator, rate limits pada endpoint sensitif, validasi request dan logging tanpa secret/token.
- Jangan mengumpulkan identitas pelanggan untuk analitik jika tidak diperlukan.
- Sebelum analitik lintas outlet, publikasikan tujuan, ruang lingkup, retensi, akses, penghapusan/ekspor, dan proses persetujuan. Terapkan agregasi/pseudonimisasi tetapi jangan menganggap pseudonimisasi = anonimisasi sempurna.
- Siapkan backup terenkripsi, monitoring, restore drill, incident response, rotasi secret dan kebijakan retensi sebelum produksi.
- Hindari menguji migration/restore atau integration test terhadap database produksi.

## 7. Observabilitas dan kegagalan

Titik penting yang perlu dicatat tanpa data sensitif: request ID, outlet pseudonim bila kebijakan mengizinkan, status API, durasi, hasil sync, retry/error class, versi aplikasi dan jumlah antrean tertunda. Hindari payload order penuh, password, PIN, bearer token dan data pribadi pada log.

Perilaku kegagalan:

- API tidak tersedia: simpan order native lokal, tampilkan pending; jangan laporkan sukses server.
- Session tidak sah: lindungi endpoint dan minta sign-in sesuai alur tanpa kehilangan order lokal.
- Server menolak harga/menu: tandai konflik dan minta tindakan operator.
- DB gagal: request gagal dengan error yang dapat diamati; jangan menganggap write berhasil.
- Migrasi gagal: hentikan rilis/deploy dan perbaiki migrasi pada environment uji.

## 8. Uji dan deployment

- Flutter: `flutter analyze`, `flutter test`, lalu build APK/AAB; uji device/emulator untuk keyboard, jaringan, restart/outbox, ukuran layar, secure storage dan session.
- API: lint, build, unit/e2e test dan PostgreSQL integration suite pada database test disposable.
- Deploy API dan migration terpisah, environment staging lebih dulu; produksi memerlukan HTTPS, secret unik, backup, monitoring dan prosedur rollback yang aman untuk kompatibilitas skema.
- Build web debug bukan validasi Android; Android release build bukan bukti integrasi PostgreSQL/live runtime.
- Status aktual verifikasi harus dicatat dalam release checklist; jangan mengklaim komponen yang belum diuji sebagai production-ready.

## 9. Arsitektur masa depan — hanya setelah keputusan produk

### Pengumpulan data lintas coffee shop

1. Pertahankan API POS sebagai sumber transaksi operasional per outlet.
2. Simpan timestamp server dan client terpisah, katalog/availability history yang efektif, dan status sinkronisasi yang dapat diaudit.
3. Bangun job extract/incremental yang terpisah, memiliki watermark, row counts, quality gates, quarantine dan lineage.
4. Bentuk dataset BI yang terkurasi dan terpisah dari DB kasir; akses sesuai tujuan/consent dan retensi.
5. Mulai dari BI deskriptif, rekonsiliasi dengan outlet dan ukur missingness/late data sebelum ML.
6. Bila forecast dibutuhkan, simpan versi model, cutoff data, horizon, baseline, evaluasi temporal dan tampilkan rekomendasi sebagai advisory.

Diagram data-flow di [rancangan BI/ML](design/pos-database-diagrams/data-flow-bi-ml.mmd) adalah roadmap konseptual; pipeline itu **belum diimplementasikan**. Diagram package lain berstatus masing-masing pada [indeks diagram](design/pos-database-diagrams/README.md); `erd-implemented-v1.mmd` adalah ringkasan schema Prisma yang aktual.

### Pilihan infrastruktur

Belum ada provider cloud/warehouse dipilih. Evaluasi layanan hanya saat kebutuhan dan budget jelas; tidak ada integrasi layanan eksternal yang diasumsikan.

## 10. Referensi kode

- [Aplikasi entrypoint dan routing](../apps/mobile/lib/main.dart)
- [Database lokal Drift](../apps/mobile/lib/data/local/app_database.dart)
- [Repository order dan sync](../apps/mobile/lib/features/pos/pos_order_repository.dart)
- [Client API mobile](../apps/mobile/lib/features/pos/pos_api_client.dart)
- [Bootstrap API](../apps/api/src/main.ts)
- [Schema PostgreSQL Prisma](../apps/api/prisma/schema.prisma)
- [Order service](../apps/api/src/orders/orders.service.ts)
- [Dokumentasi database v1](../apps/api/docs/database-design.md)
