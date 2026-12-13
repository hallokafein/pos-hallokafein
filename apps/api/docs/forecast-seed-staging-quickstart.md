# Panduan singkat: seed & cleanup Forecast di staging

Ringkasan langkah operasi. Detail lengkap, pengaman database, dan contoh keluaran ada di [forecast-test-seed-staging.md](forecast-test-seed-staging.md).

> Hanya untuk **staging**. Seed skenario membuat menu `ACTIVE` (muncul di POS) dan transaksi 120 hari pada outlet yang dipilih. Backup database sebelum `--apply`.

## Prasyarat

- Akses SSH ke VPS staging dan direktori Compose staging (contoh `/opt/hallo-kafein-staging`).
- `OUTLET_UUID` outlet testing dan email Owner aktif di outlet itu.
- Nama database dari container API (bukan nama project Compose).
- Service `api` dan `ml` sehat: `docker compose ps`.

```bash
cd /opt/hallo-kafein-staging
sudo docker compose ps
sudo docker compose exec api node -e 'const u=new URL(process.env.DATABASE_URL);console.log(decodeURIComponent(u.pathname.slice(1)))'
```

Simpan nama database yang tercetak sebagai `DB_NAME` untuk semua perintah berikut.

## 0. Jalankan otomatis (opsional)

Skrip `scripts/deploy-staging-seed.sh` melakukan langkah 1 dan 3 sekaligus: cek repo bersih, `git pull --ff-only`, build + recreate `api`, tunggu container siap, baca nama database dari container, lalu menjalankan seed skenario.

```bash
cd /opt/hallo-kafein-staging/app
sudo ./scripts/deploy-staging-seed.sh \
  --outlet '<OUTLET_UUID>' \
  --user 'owner-test@example.test'
```

Opsi `--through-day YYYY-MM-DD` bila perlu tanggal akhir tertentu. Bila database staging tidak berakhiran `_staging`/`_stage`/`_test`/`_dev`, set `ALLOW_UNSUFFIXED_DB=yes` **hanya setelah yakin itu database staging**; tanpa itu skrip berhenti.

Skrip **tidak** menjalankan migrasi dan **tidak** membersihkan fixture lama — gunakan langkah 2 dan 5 bila perlu. Bila file skrip belum ada di server, lakukan langkah 1 secara manual sekali agar commit yang memuatnya ikut tertarik.

## 1. Ambil kode dan rebuild API

```bash
cd /opt/hallo-kafein-staging/app
git status --short          # hentikan bila ada perubahan lokal yang tidak dipahami
git pull --ff-only origin main
git log -1 --oneline        # harus memuat commit seed skenario + cleanup
cd /opt/hallo-kafein-staging
sudo docker compose build api
sudo docker compose up -d --no-deps --force-recreate api
sudo docker compose ps
```

Lanjut hanya bila container `api` berjalan dan `ml` tidak sedang `starting`.

## 2. (Opsional) Bersihkan fixture lama

Seed lama `FORECAST-DEMO-*` tetap ada bila tidak dibersihkan. Lihat dulu rencananya:

```bash
sudo docker compose exec api node /workspace/apps/api/dist/cli/forecast-seed-cleanup.js \
  --confirm-database "$DB_NAME" --seed minimal
```

Bila hitungannya sesuai dan tidak ada blokir, hapus:

```bash
sudo docker compose exec api node /workspace/apps/api/dist/cli/forecast-seed-cleanup.js \
  --confirm-database "$DB_NAME" --seed minimal --apply
```

Untuk menghapus kedua fixture sekaligus, hilangkan `--seed minimal` (default `all`).

## 3. Jalankan seed skenario

```bash
sudo docker compose exec api node /workspace/apps/api/dist/cli/forecast-scenario-seed.js \
  --outlet '<OUTLET_UUID>' \
  --user 'owner-test@example.test' \
  --confirm-database "$DB_NAME"
```

Keluaran yang diharapkan (angka dapat sedikit berbeda):

```text
Seed skenario selesai.
Transaksi  : 3677 order, 6036 order line, 8763 unit menu
Katalog    : 16 bahan, 13 menu aktif dengan resep
Warehouse  : 6036 baris penjualan dan 30004 gerakan stok
Bahan untuk Forecast (inventoryItemId):
  DEMO-SCN-BEANS   GRAM        <UUID>  Biji Kopi Arabika Gayo 1 kg
  ...
```

- Simpan salah satu `<UUID>` untuk uji endpoint.
- Menjalankan ulang dengan tanggal yang sama aman (“Skenario sudah lengkap”).
- **Jangan mengganti `--through-day`** setelah seed ada; ID dan hitungan akan berbeda dan seed menolak menambah fixture kedua. Bersihkan dulu bila perlu tanggal lain.

## 4. Verifikasi cepat

Cek jumlah data tanpa perlu token (memakai `pg` yang sudah ada di container API):

```bash
sudo docker compose exec -T api node - <<'NODE'
const { Client } = require('pg');
const client = new Client({ connectionString: process.env.DATABASE_URL });
client.connect()
  .then(() => client.query(`select
      (select count(*) from orders where idempotency_key like 'forecast-scenario-v1:%') as orders,
      (select count(*) from analytics.fact_sale_line where product_id like 'DEMO-%') as sale_rows,
      (select count(*) from analytics.fact_stock_movement m
         join inventory_items i on i.id = m.inventory_item_id
        where i.code like 'DEMO-SCN-%') as movement_rows`))
  .then((result) => console.log(result.rows[0]))
  .finally(() => client.end());
NODE
```

Angka harus sama dengan keluaran seed. Lalu uji endpoint dengan token Owner Mode aktif (sesuaikan port/base URL dengan staging Anda):

```bash
read -r -s -p 'Bearer token Owner: ' TOKEN; echo
curl --fail-with-body -sS --config - <<EOF
url = "http://127.0.0.1:3001/api/v1/analytics/forecast?inventoryItemId=<UUID_BAHAN>"
header = "Authorization: Bearer $TOKEN"
EOF
unset TOKEN
```

Respons `200` harus memuat `history` (120 hari), `insights`, dan `forecast` 14 hari. Prediksi penjualan menu:

```bash
curl --fail-with-body -sS -H "Authorization: Bearer $TOKEN" \
  "http://127.0.0.1:3001/api/v1/analytics/sales-forecast?limit=3"
```

## 5. Membersihkan semua fixture

```bash
# lihat rencana
sudo docker compose exec api node /workspace/apps/api/dist/cli/forecast-seed-cleanup.js \
  --confirm-database "$DB_NAME"

# hapus (backup dulu)
sudo docker compose exec api node /workspace/apps/api/dist/cli/forecast-seed-cleanup.js \
  --confirm-database "$DB_NAME" --apply
```

Cleanup menolak berjalan bila ada data non-fixture yang memakai katalog demo, misalnya penjualan nyata atas menu demo atau adjustment stok pada bahan demo. Selesaikan referensi itu dulu; pesan blokir menyebut jenis dan jumlahnya.

## 6. Jika bermasalah

| Gejala | Tindakan |
| --- | --- |
| Seed menolak database | Pastikan `DEPLOYMENT_ENVIRONMENT=staging` dan `FORECAST_SEED_ALLOWED_DATABASES`/`..._HOSTS` di-set seperti di dokumen lengkap; pastikan `--confirm-database` persis sama dengan nama DB. |
| “Fixture ditemukan tetapi tidak lengkap” | Jangan jalankan seed lagi. Periksa `orders`/`stock_movements` dengan prefix terkait, atau bersihkan dengan cleanup lalu seed ulang. |
| Cleanup menampilkan referensi lain | Selesaikan data tersebut secara manual, atau persempit dengan `--seed`/`--outlet`. Tidak ada yang dihapus saat blokir. |
| Forecast `503` | Service `ml` belum siap atau `ML_FORECAST_URL` salah. Tunggu `docker compose ps ml` → `healthy`, lalu ulangi. |
| Forecast `400` | Bahan tidak punya cukup riwayat atau ID bukan milik outlet tersebut. |
| Forecast `403` | Token belum dalam Owner Mode atau berasal dari outlet lain. |

Catat hasil seed (tanpa token/secret) dan status HTTP di catatan progres. Jangan menjalankan perintah ini pada database produksi.
