# Project-wide briefing: Hallo.Kafein workspace

> Diaudit ulang 27 Oktober 2026. Ringkasan ini harus mengikuti kode; bila berbeda, kode dan `docs/AI-MEMORY.md` yang menang.

## Workspace

- Repo root: `Apps/` (monorepo-like)
- Backend: `Apps/apps/api` — NestJS 12 + Prisma 7 + PostgreSQL 18
- Mobile: `Apps/apps/mobile` — Flutter (Android utama, iOS/Windows/web ikut ter-build)
- Layanan prakiraan: `Apps/apps/ml-forecast` — Python + scikit-learn, HTTP port 8001
- Docs: `Apps/docs/`, desain database dan rencana di `Apps/apps/api/docs/`, diagram di `Apps/docs/design/pos-database-diagrams/`
- Skrip server: `Apps/scripts/` (`backup-db.sh`, `deploy-staging-seed.sh`)

## Backend — Apps/apps/api

- Prisma config: `prisma.config.ts` (membaca `.env.local` lalu `.env`), client di `src/generated/prisma`.
- Schema: `prisma/schema.prisma` — 39 model, 17 enum. Migrasi append-only (27 migrasi, terbaru `20261028100000_default_regular_size_variant`).
- Modul: `auth`, `menu`, `orders`, `inventory`, `forecasting-data`, `data-transfer`, `reports`, `analytics`, `prisma`, `cli`.
- `analytics/` berisi warehouse (`analytics.*`), ETL inkremental + scheduler, saran restock, dan klien layanan prediksi.
- `forecasting-data/` menyediakan PO manual, hari libur, biaya operasional, dan interval ketersediaan menu (Owner).
- Env penting: `DATABASE_URL`, `PORT`, `BOOTSTRAP_SECRET`, `CORS_ORIGIN`, `ML_FORECAST_URL` (default `http://127.0.0.1:8001`), `ANALYTICS_ETL_SCHEDULE_ENABLED`, `OWNER_MODE_PIN` (fallback legacy).

### Package scripts (apps/api)

- `build` → `nest build`; `start:prod` → `node dist/main.js`
- `db:generate`, `db:migrate`, `db:deploy`, `db:studio`
- `outlet:create`, `user:deactivate:test`, `analytics:etl`
- `forecast:seed`, `forecast:scenario`, `forecast:cleanup`
- `test`, `test:integration:postgres`, `test:integration:inventory`, `test:integration:pricing`

Root `package.json` meneruskan perintah workspace untuk build/test/lint/db/outlet. `analytics:etl` dan perintah forecast hanya ada di paket API, jadi pakai `--workspace @hallo-kafein/api`.

## Data dan analytics

- Sumber kebenaran: PostgreSQL schema `public`.
- Turunan: schema `analytics` (`etl_watermark`, `dim_inventory_item`, `fact_sale_line`, `fact_financial_event`, `fact_stock_movement`). Boleh dibangun ulang dari `public`.
- ETL menyalin order, financial event, dan stock movement per outlet memakai watermark + lookback 48 jam. Manual: `npm run analytics:etl --workspace @hallo-kafein/api`. Terjadwal 30 menit bila `ANALYTICS_ETL_SCHEDULE_ENABLED=true`, dilindungi advisory lock PostgreSQL.
- Endpoint `/analytics/*`: `sales-daily`, `menu-monthly`, `stock-consumption`, `freshness`, `restock-suggestions`, `sales-forecast`, `forecast` (Auth + Owner).
- Saran restock murni aturan: URGENT bila cover time < lead time 7 hari, REORDER bila ≤ reorder level, target cover 30 hari, jendela pemakaian 28 hari. Tidak menulis stok/PO.
- Prakiraan: Random Forest di `apps/ml-forecast`, 3 fold temporal, baseline MA7/MA28, horizon 14 hari, fitur anti-kebocoran. Menu butuh ≥ 14 hari penjualan agar diprakirakan.
- Kegagalan layanan prediksi → HTTP 503, tidak ada angka default.

## Seeding

- Tidak ada `prisma db:seed` bisnis yang dipakai untuk deploy.
- **Forecast test seed**: `npm run forecast:seed --workspace @hallo-kafein/api` (riwayat sintetis 120 hari untuk satu outlet + owner). Ditolak bila nama database tidak berakhiran `_staging`/`_stage`/`_test`/`_dev`, kecuali `DEPLOYMENT_ENVIRONMENT=staging` + `FORECAST_SEED_ALLOWED_DATABASES` (+ host allowlist opsional).
- `forecast:cleanup` menghapus data seed tersebut.
- Bootstrap produksi memakai `BOOTSTRAP_SECRET` sekali untuk outlet pertama, bukan seed massal.

## Model deploy

- VPS Ubuntu, 2 vCPU / 4 GB / 60 GB; domain sendiri.
- Dua compose project terpisah:
  - Produksi `/opt/hallo-kafein` — `api` di `127.0.0.1:3000`, DB tanpa port publik.
  - Staging `/opt/hallo-kafein-staging` — `api` di `127.0.0.1:3001`, DB di `127.0.0.1:5434`.
- UFW hanya membuka 22/80/443; staging tidak diekspos lewat domain.
- HTTPS diterminasi reverse proxy (nginx/certbot), bukan oleh container API.
- Deploy: backup → ambil commit → build image → `db:deploy` lewat service `migrate` → restart API → verifikasi health dan alur kasir.
- Layanan prakiraan berjalan sebagai container terpisah (`apps/ml-forecast/Dockerfile`) dan diakses API lewat `ML_FORECAST_URL`.

## Batas yang masih terbuka

- Belum ada CI/CD otomatis; deploy masih manual lewat runbook.
- Belum ada layar Flutter untuk PO manual, hari libur, dan biaya operasional (API-only).
- Belum ada konsolidasi lintas outlet, consent management, atau data mart terkurasi terpisah.
- Prakiraan belum dipakai untuk reorder point; saran restock masih berbasis aturan.
- Akun staf dikelola tim developer lewat API (`/auth/staff`) sebagai alat internal, bukan fitur Owner di aplikasi kasir; reset password self-service tidak ada.
- Pajak 11% masih hardcoded; QRIS tidak diverifikasi provider.
- Image API belum diberi tag per environment/commit; rollback masih mengandalkan checkout commit lama.
