# Laporan Implementasi: Lapisan 2 (Analytics Warehouse) dan Lapisan 4 (Saran Restock)

Dokumen ini merangkum apa yang diimplementasikan, cara verifikasinya, batasan yang diketahui, dan langkah deploy di VPS.

## 1. Ringkasan

| Lapisan | Isi | Status |
| --- | --- | --- |
| 2. Analytics warehouse | Schema `analytics` (dimensi, fakta, watermark, view OLAP), ETL SQL idempoten per outlet, endpoint OLAP khusus Owner, CLI `analytics:etl`, ETL terjadwal 30 menit (nonaktif default, dengan advisory lock) | Terimplementasi; tes unit lulus; migrasi, ETL, dan view diuji di PostgreSQL 18 lokal (data uji), termasuk run ulang idempoten. Belum diuji di staging/VPS |
| 4. Saran restock | Aturan berbasis stok, reorder level, dan pemakaian resep 28 hari; endpoint read-only khusus Owner | Terimplementasi; termasuk dalam 26/26 tes analytics yang lulus |

Saran restock bersifat **advisory**. Endpoint tidak membuat purchase order dan tidak mengubah stok.

## 2. File yang Ditambahkan atau Diubah

Migrasi:
- `apps/api/prisma/migrations/20261021100000_bi_analytics_warehouse/migration.sql` (schema `analytics`, tabel, index, view)

Modul analytics (`apps/api/src/analytics/`):
- `analytics-etl.ts`: ETL SQL idempoten per outlet dengan watermark dan lookback 2 hari
- `analytics.service.ts`: query OLAP ke view analytics dan validasi rentang tanggal
- `analytics.controller.ts`: endpoint `/api/v1/analytics/*` (Owner)
- `analytics.module.ts`, `analytics.dto.ts`
- `analytics-etl.scheduler.ts`: ETL terjadwal setiap 30 menit (`@nestjs/schedule`), dengan advisory lock PostgreSQL antar-instance
- `restock-rules.ts`: aturan murni (tanpa I/O)
- `restock.service.ts`: mengumpulkan stok dan pemakaian, lalu memanggil aturan
- Tes: `restock-rules.spec.ts`, `analytics.service.spec.ts`, `analytics.controller.spec.ts`, `analytics-etl.scheduler.spec.ts`

Lainnya:
- `apps/api/src/cli/analytics-etl.ts`: CLI ETL
- `apps/api/package.json`: script `analytics:etl`
- `apps/api/src/app.module.ts`: mendaftarkan `ScheduleModule` dan `AnalyticsModule`

## 3. Desain Lapisan 2

**Schema `analytics`** terpisah dari schema `public`. `schema.prisma` tidak memakai `multiSchema` maupun `schemas`, jadi Prisma hanya mengelola `public`. Tetap jalankan `npm run db:migrate` di staging untuk memastikan `prisma migrate dev` tidak melaporkan drift.

- `etl_watermark`: high-water mark per outlet (`loaded_through`).
- `dim_inventory_item`: snapshot bahan baku, di-refresh setiap run.
- `fact_sale_line`: satu baris per order line. Upsert berdasarkan `order_line_id`. Nilai dalam IDR integer. `hpp_amount` NULL jika HPP belum diketahui.
- `fact_financial_event`: event VOID/REFUND, dihitung ke hari lokal outlet.
- `fact_stock_movement`: pergerakan stok ledger dengan hari lokal outlet.

**View OLAP:**
- `v_sales_daily`: transaksi, unit, bruto, diskon, HPP yang diketahui, dan jumlah baris tanpa HPP per hari. Order yang di-VOID dikeluarkan.
- `v_menu_monthly`: penjualan per produk per bulan. Order VOID dikeluarkan.
- `v_refund_daily`: total dan jumlah refund per hari.
- `v_stock_consumption_daily`: konsumsi bahan per hari (`SALE_CONSUMPTION`).

**ETL:**
- Setiap outlet diproses dalam satu transaksi (timeout 120 detik).
- Scheduler berjalan setiap 30 menit, hanya jika `ANALYTICS_ETL_SCHEDULE_ENABLED=true`. Ia memakai advisory lock `pg_try_advisory_xact_lock` sehingga hanya satu instance API yang menjalankan ETL pada satu waktu. Jadwal yang bertabrakan dilewati dan dicatat di log.
- Batas bawah = watermark − 2 hari. Lookback ini menangkap order yang di-commit terlambat.
- Batas atas = waktu run. Watermark diperbarui di transaksi yang sama.
- Parameter waktu dikirim sebagai ISO string dengan cast `::timestamptz`. Sebelumnya `Date` dikirim langsung, dan uji lokal menunjukkan batas atas bergeser beberapa jam. Akibatnya order baru terlewat dan watermark tersimpan salah. Bug ini sudah diperbaiki dan diuji ulang.
- Semua insert memakai `ON CONFLICT DO UPDATE`, sehingga run ulang aman.
- Run pertama (tanpa watermark) memuat seluruh riwayat.

## 4. Desain Lapisan 4 (Aturan Restock)

Aturan dievaluasi berurutan untuk setiap bahan aktif:

1. `availableQuantity = onHand − reservedQuantity`
2. `averageDailyUsage = konsumsi 28 hari / 28`
3. `coverDays = available / averageDailyUsage` (null jika tidak ada pemakaian)
4. **URGENT** jika `coverDays < lead time (7 hari)`.
5. **REORDER** jika `available ≤ reorderLevel`. Jika kedua aturan cocok, status tetap URGENT dan alasan keduanya ditampilkan.
6. `suggestedQuantity` menaikkan stok ke target cover 30 hari (1 bulan). Jika tidak ada pemakaian, targetnya reorder level. Item `EACH` dibulatkan ke atas.
7. `estimatedCost = suggestedQuantity × averageUnitCost`.

Pembacaan konsumsi dilakukan langsung dari `stock_movements` (bukan dari warehouse), sehingga saran selalu terkini tanpa menunggu ETL.

## 5. Endpoint (Owner mode wajib)

Semua endpoint memakai `AuthGuard` + `OwnerGuard` dan membaca outlet dari sesi. Prefix `/api/v1`.

| Method | Path | Query | Keterangan |
| --- | --- | --- | --- |
| GET | `/analytics/sales-daily` | `from`, `to` (YYYY-MM-DD) | Default 30 hari terakhir, maksimal 366 hari |
| GET | `/analytics/menu-monthly` | `from`, `to` | Dibulatkan ke awal bulan |
| GET | `/analytics/stock-consumption` | `from`, `to` | |
| GET | `/analytics/freshness` | - | `loadedThrough` dan `lastRunAt` dari ETL |
| GET | `/analytics/restock-suggestions` | - | Saran restock, read-only |

## 6. Verifikasi yang Sudah Dijalankan

- `npx tsc --noEmit -p tsconfig.json`: **lulus**
- `npx eslint src/analytics src/cli/analytics-etl.ts`: **lulus**
- `npm test -- src/analytics`: **26/26 tes lulus** dalam 4 suite (aturan restock, validasi rentang, controller, dan scheduler)

**Uji PostgreSQL (PostgreSQL 18 lokal, database uji `kafein_test`, bukan database kerja):**
- Semua migrasi Prisma diterapkan tanpa error, termasuk `bi_analytics_warehouse`.
- Data uji: 2 outlet, 4 order (5 order line), 1 order VOID, 1 refund di hari tanpa penjualan, 3 gerakan stok.
- ETL run pertama memuat 5 penjualan, 2 event, 3 gerakan stok. Run kedua tidak mengubah isi view.
- `v_sales_daily` mengecualikan order VOID. `v_menu_monthly` total sama dengan penjualan harian.
- `sales-daily` (FULL OUTER JOIN) menampilkan refund pada hari tanpa penjualan.
- Yang belum diuji: endpoint HTTP dengan sesi Owner, dan restock terhadap data nyata.

Uji ini memakai skrip di luar repo dan tidak menyentuh database yang sudah ada. Verifikasi di staging tetap wajib sebelum deploy (lihat bagian 8 dan 10).

## 7. Batasan yang Diketahui

- `dim_inventory_item` tidak menghapus baris bahan yang sudah dihapus dari sumber. Bahan yang nonaktif tetap ada dengan `is_active = false`.
- Run pertama memuat seluruh riwayat dalam satu transaksi per outlet. Untuk data besar, jalankan sekali di luar jam sibuk.
- Restock memakai pemakaian 28 hari. Outlet baru dengan riwayat pendek akan menghasilkan saran yang kurang akurat.
- ETL terjadwal dinonaktifkan secara default. Aktifkan dengan `ANALYTICS_ETL_SCHEDULE_ENABLED=true` setelah verifikasi di staging.
- Saran hanya berlaku untuk bahan dengan `reorderLevel` atau pemakaian yang tercatat.

## 8. Langkah di VPS

Asumsi: repo ada di `/opt/hallo-kafein`, API dijalankan sebagai service `hallo-kafein-api` (systemd), dan `apps/api/.env` berisi `DATABASE_URL`. Sesuaikan path dan nama service dengan setup server Anda.

### 8.1 Ambil kode dan pasang dependensi

```bash
cd /opt/hallo-kafein
git pull
cd Apps/apps/api
npm ci
```

### 8.2 Pastikan konfigurasi database

```bash
# Pastikan DATABASE_URL terisi (jangan tampilkan nilainya di log)
grep -c '^DATABASE_URL=' .env || echo "DATABASE_URL belum diatur"
```

### 8.3 Backup database sebelum migrasi

```bash
# Ganti kredensial dan nama database sesuai server
pg_dump "$(grep '^DATABASE_URL=' .env | cut -d= -f2-)" \
  -Fc -f /var/backups/kafein-$(date +%Y%m%d-%H%M).dump
ls -lh /var/backups/kafein-*.dump | tail -n 1
```

### 8.4 Terapkan migrasi dan generate client

```bash
npm run db:deploy
npm run db:generate
```

Cek bahwa schema dan view sudah ada:

```bash
psql "$(grep '^DATABASE_URL=' .env | cut -d= -f2-)" -c "\dv analytics.*"
```

Output harus memuat `v_sales_daily`, `v_menu_monthly`, `v_refund_daily`, dan `v_stock_consumption_daily`.

### 8.5 Build dan jalankan ETL pertama

```bash
npm run build
npm run analytics:etl
```

Output berupa satu baris per outlet dengan jumlah baris yang dimuat. Jalankan ulang untuk memastikan hasilnya tidak berubah (idempoten).

### 8.6 Jadwalkan ETL

Ada dua pilihan. Pilih salah satu, jangan keduanya:

- **Terjadwal oleh API (disarankan):** set `ANALYTICS_ETL_SCHEDULE_ENABLED=true` di `apps/api/.env`, lalu restart API di 8.7. ETL berjalan setiap 30 menit.
- **Cron sistem:** biarkan `ANALYTICS_ETL_SCHEDULE_ENABLED` kosong atau `false`, lalu jalankan `crontab -e` dan tambahkan:

```cron
*/15 * * * * cd /opt/hallo-kafein/Apps/apps/api && /usr/bin/npm run analytics:etl >> /var/log/kafein-analytics-etl.log 2>&1
```

Jika memakai cron, pastikan file log bisa ditulis:

```bash
sudo touch /var/log/kafein-analytics-etl.log && sudo chown "$USER" /var/log/kafein-analytics-etl.log
```

### 8.7 Restart API

```bash
sudo systemctl restart hallo-kafein-api
sudo systemctl status hallo-kafein-api --no-pager | head -n 5
journalctl -u hallo-kafein-api -n 50 --no-pager
```

### 8.8 Verifikasi endpoint

Login sebagai Owner dengan mode Owner aktif, lalu gunakan token sesi (header `Authorization: Bearer <token>`). Ganti `<token>` dan host sesuai server.

```bash
TOKEN='<token-sesi-owner>'
BASE='http://127.0.0.1:3000/api/v1'

curl -s -H "Authorization: Bearer $TOKEN" "$BASE/analytics/freshness"; echo
curl -s -H "Authorization: Bearer $TOKEN" "$BASE/analytics/sales-daily?from=2026-10-01&to=2026-10-21" | head -c 800; echo
curl -s -H "Authorization: Bearer $TOKEN" "$BASE/analytics/restock-suggestions" | head -c 800; echo
```

Pastikan:
- Akses tanpa token atau tanpa Owner mode ditolak (401/403).
- `freshness` menampilkan `loadedThrough` yang baru.
- Rentang lebih dari 366 hari ditolak (400).

### 8.9 Pemantauan

```bash
tail -n 20 /var/log/kafein-analytics-etl.log
```

Jika `loadedThrough` tertinggal lebih dari 1 jam, periksa log cron dan koneksi database.

## 9. Rollback

- Hentikan cron ETL (hapus baris cron).
- Hapus schema warehouse jika diperlukan: `DROP SCHEMA analytics CASCADE;` (hanya setelah backup dari 8.3). Tindakan ini tidak memengaruhi data operasional.
- Revert kode lalu restart API.

## 10. Langkah Verifikasi Lanjutan (sebelum deploy)

Jalankan di lingkungan staging yang memiliki PostgreSQL:

```bash
cd Apps/apps/api
POSTGRES_TEST_DATABASE_URL='postgresql://...staging...' npm run db:deploy
npm run analytics:etl
```

Lalu verifikasi bahwa view menghasilkan angka yang sesuai dengan data sampel, dan bahwa order yang di-VOID tidak muncul di `sales-daily`.
