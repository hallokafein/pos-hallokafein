# Perintah server: pull → seed → hapus

Lembar perintah copy-paste. Penjelasan dan alasan tiap langkah ada di
[seed-demo-outlet-runbook.md](seed-demo-outlet-runbook.md).

Isi dulu nilai berikut di shell server; semua blok di bawah memakainya:

```bash
export APP_DIR=/opt/hallo-kafein/app
export COMPOSE_DIR=/opt/hallo-kafein
export DB_CONTAINER=hallo-kafein-db-1
export API_CONTAINER=hallo-kafein-api-1
export NAMA_DATABASE=hallo_kafein
export OUTLET_ID='<UUID_OUTLET_DEMO>'
export EMAIL_OWNER_DEMO='<EMAIL_OWNER_DEMO>'
export NAMA_OUTLET_PERSIS='Hallo.Kafein Demo'
```

Untuk staging, ganti tiga nilai pertama:

```bash
export APP_DIR=/opt/hallo-kafein-staging/app
export COMPOSE_DIR=/opt/hallo-kafein-staging
export DB_CONTAINER=$(cd "$COMPOSE_DIR" && sudo docker compose ps -q db | xargs sudo docker inspect --format '{{.Name}}' | sed 's#^/##')
export API_CONTAINER=$(cd "$COMPOSE_DIR" && sudo docker compose ps -q api | xargs sudo docker inspect --format '{{.Name}}' | sed 's#^/##')
```

---

## 1. Pull kode

```bash
cd "$APP_DIR"
git status --short
git fetch origin
git pull --ff-only origin main
git log --oneline -1
```

## 2. Backup database

```bash
cd "$COMPOSE_DIR"
sudo docker exec "$DB_CONTAINER" sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
  | gzip > ~/backup-pre-seed-$(date +%F-%H%M).sql.gz
gzip -t ~/backup-pre-seed-*.sql.gz && echo BACKUP_OK
```

## 3. Rebuild API dan cek build

```bash
cd "$COMPOSE_DIR"
sudo docker compose build api
sudo docker compose up -d api
sudo docker inspect --format '{{.State.Health.Status}}' "$API_CONTAINER"
sudo docker compose exec api node apps/api/dist/cli/delete-test-outlet.js --help \
  | grep -q 'Setiap tabel yang ikut dihapus diperiksa' && echo CLI_BARU_OK
```

Jika `git pull` juga membawa migrasi baru:

```bash
sudo docker compose run --rm migrate
```

## 4. Pastikan nama database

```bash
cd "$COMPOSE_DIR"
sudo docker compose exec api node -e \
  "console.log(new URL(process.env.DATABASE_URL).pathname.slice(1))"
```

Samakan hasilnya dengan `$NAMA_DATABASE`. Jika berbeda, perbaiki variabel itu
sebelum lanjut.

## 5. Buat outlet demo dan Owner

```bash
cd "$COMPOSE_DIR"
sudo docker compose exec api node apps/api/dist/cli/create-outlet.js
```

Simpan UUID yang tercetak ke `$OUTLET_ID`, lalu lanjut.

## 6. Seed 120 hari

Database bersuffix `_staging`/`_stage`/`_test`/`_dev`:

```bash
cd "$COMPOSE_DIR"
sudo docker compose exec api \
  node apps/api/dist/cli/forecast-scenario-seed.js \
  --outlet "$OUTLET_ID" \
  --user "$EMAIL_OWNER_DEMO" \
  --confirm-database "$NAMA_DATABASE"
```

Database produksi (nama tanpa suffix) — override harus sebelum nama service `api`:

```bash
cd "$COMPOSE_DIR"
sudo docker compose exec \
  -e DEPLOYMENT_ENVIRONMENT=staging \
  -e FORECAST_SEED_ALLOWED_DATABASES="$NAMA_DATABASE" \
  api node apps/api/dist/cli/forecast-scenario-seed.js \
  --outlet "$OUTLET_ID" \
  --user "$EMAIL_OWNER_DEMO" \
  --confirm-database "$NAMA_DATABASE"
```

Tunggu sampai muncul ringkasan `Transaksi`, `Katalog`, `Warehouse`, dan daftar
`inventoryItemId`.

## 7. Verifikasi

```bash
sudo docker exec "$DB_CONTAINER" \
  sh -c "psql -U \"\$POSTGRES_USER\" -d \"\$POSTGRES_DB\" \
    -c \"select count(distinct local_day) as days, count(*) as orders from orders where outlet_id = '$OUTLET_ID'::uuid;\" \
    -c \"select count(*) as sale_lines from analytics.fact_sale_line where outlet_id = '$OUTLET_ID'::uuid;\" \
    -c \"select count(*) as stock_rows from analytics.fact_stock_movement where outlet_id = '$OUTLET_ID'::uuid;\""
```

Harapan: `days` = 120, `orders` > 3000, `sale_lines` > 5000, `stock_rows` > 25000.

Cek di aplikasi: login Owner demo → Owner Mode (PIN) → **Laporan → Penjualan**
(tren harian & konsumsi bahan terisi) → **Forecast** (grafik 14 hari, bukan 503) →
**Inventory → Resep & Menu** (HPP terisi).

## 8. Hapus outlet demo — dry run

```bash
cd "$COMPOSE_DIR"
sudo docker compose exec \
  -e OUTLET_DELETE_ALLOWED_DATABASE="$NAMA_DATABASE" \
  api node apps/api/dist/cli/delete-test-outlet.js \
  --outlet "$OUTLET_ID" \
  --confirm-outlet-name "$NAMA_OUTLET_PERSIS" \
  --confirm-database "$NAMA_DATABASE"
```

Lanjut hanya bila output berakhir `DRY RUN: tidak ada yang dihapus` dan **tidak**
ada baris `Outlet ini berisi data yang bukan fixture demo`.

Jika ada pelanggaran (mis. `suppliers: 1 baris`), jangan lanjut; pindahkan atau
hapus data non-demo itu dulu.

## 9. Hapus outlet demo — apply

Database produksi:

```bash
cd "$COMPOSE_DIR"
sudo docker compose exec \
  -e OUTLET_DELETE_ALLOWED_DATABASE="$NAMA_DATABASE" \
  api node apps/api/dist/cli/delete-test-outlet.js \
  --outlet "$OUTLET_ID" \
  --confirm-outlet-name "$NAMA_OUTLET_PERSIS" \
  --confirm-database "$NAMA_DATABASE" \
  --apply --confirm-production
```

Database bersuffix staging/test/dev (flag produksi tidak diperlukan):

```bash
cd "$COMPOSE_DIR"
sudo docker compose exec api \
  node apps/api/dist/cli/delete-test-outlet.js \
  --outlet "$OUTLET_ID" \
  --confirm-outlet-name "$NAMA_OUTLET_PERSIS" \
  --confirm-database "$NAMA_DATABASE" \
  --apply
```

Berhasil bila berakhir `Penghapusan selesai.` dan `Dihapus : 1 baris outlet`.

## 10. Cek sisa

```bash
sudo docker exec "$DB_CONTAINER" \
  sh -c "psql -U \"\$POSTGRES_USER\" -d \"\$POSTGRES_DB\" \
    -c \"select count(*) as outlet_tersisa from outlets where id = '$OUTLET_ID'::uuid;\" \
    -c \"select count(*) as order_tersisa from orders where outlet_id = '$OUTLET_ID'::uuid;\""
```

Keduanya harus `0`.

## Jika gagal

| Gejala | Tindakan |
|---|---|
| `CLI_BARU_OK` tidak muncul | Ulangi `sudo docker compose build api && sudo docker compose up -d api`. |
| Seed menolak database | Cek `$NAMA_DATABASE` (langkah 4); untuk nama tanpa suffix pastikan dua `-e` pada langkah 6 terisi. |
| Seed bilang fixture sudah ada | Pakai outlet baru, atau bersihkan fixture lama dengan `forecast-seed-cleanup.js --apply --outlet <UUID>`. |
| Forecast `503` | `sudo docker compose ps ml` lalu `sudo docker logs --tail 50 "$(cd "$COMPOSE_DIR" && sudo docker compose ps -q ml | xargs sudo docker inspect --format '{{.Name}}' | sed 's#^/##')"`. |
| `--confirm-production` diminta | Database tanpa suffix aman. Pastikan backup sudah ada, lalu ulangi langkah 9 dengan flag itu. |
| Salah database | Jangan `--apply`. Pulihkan dari backup langkah 2 setelah disetujui. |
