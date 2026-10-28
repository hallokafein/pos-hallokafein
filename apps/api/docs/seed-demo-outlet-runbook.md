# Seed outlet demo setelah pull di server

Versi perintah copy-paste ada di
[seed-demo-outlet-commands.md](seed-demo-outlet-commands.md).

Panduan ini dijalankan **setelah** kode terbaru di-pull di server. Isinya: rebuild
image API, membuat satu outlet demo + akun Owner, mengisi 120 hari data sintetis
dengan `forecast-scenario-seed`, memverifikasinya, lalu menghapusnya kembali dengan
`delete-test-outlet`.

Berlaku untuk staging (`/opt/hallo-kafein-staging`) maupun produksi
(`/opt/hallo-kafein`). Untuk merekam video tanpa menyentuh database produksi,
pakai stack terpisah di [docs/demo-video-runbook.md](../../../docs/demo-video-runbook.md);
panduan ini untuk kasus ketika seed memang harus masuk ke database server.

> Seed menulis data sintetis ke database yang sedang ditunjuk `DATABASE_URL`.
> Pada produksi, data itu adalah baris sungguhan di tabel `orders`, `stock_movements`,
> dan `analytics.*`. Backup dulu, pakai outlet khusus demo, dan hapus setelah selesai.
> Jangan pernah menjalankan seed pada outlet yang dipakai kasir sungguhan.

## 0. Prasyarat

Saat menjalankan panduan ini di staging, ganti `/opt/hallo-kafein` dengan folder
staging (mis. `/opt/hallo-kafein-staging`) dan ganti nama container
`hallo-kafein-db-1`/`hallo-kafein-api-1` dengan nama yang tercetak pada
`sudo docker compose ps`. Semua perintah lain tetap sama.

- [ ] Perubahan lokal di server sudah di-commit atau tidak ada (`git status --short` kosong).
- [ ] Waktu dipilih saat kasir tidak sedang melayani; rebuild + restart API memutus koneksi beberapa detik.
- [ ] Ruang disk cukup untuk backup: `df -h /`.

## 1. Pull kode dan rebuild API

```bash
cd /opt/hallo-kafein/app
git status --short          # harus kosong
git fetch origin
git pull --ff-only origin main
git log --oneline -1
```

```bash
cd /opt/hallo-kafein
sudo docker compose build api
sudo docker compose up -d api
sudo docker compose ps
sudo docker inspect --format '{{.State.Health.Status}}' hallo-kafein-api-1
```

Health harus `healthy`. Perubahan ini tidak menambah migrasi database baru; kalau
`git pull` juga membawa migrasi lain, jalankan service `migrate` seperti di
[DEPLOY.md](../../../DEPLOY.md) langkah 3.

Pastikan image memuat CLI versi baru (pemeriksaan seluruh tabel):

```bash
sudo docker compose exec api node apps/api/dist/cli/delete-test-outlet.js --help \
  | grep -q 'Setiap tabel yang ikut dihapus diperiksa' && echo CLI_BARU_OK
```

Jika `CLI_BARU_OK` tidak tercetak, image masih lama — ulangi `build api`.

## 2. Backup database

```bash
cd /opt/hallo-kafein
sudo docker exec hallo-kafein-db-1 sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
  | gzip > ~/backup-pre-seed-$(date +%F-%H%M).sql.gz
gzip -t ~/backup-pre-seed-*.sql.gz && echo BACKUP_OK
```

Jangan lanjut bila `BACKUP_OK` tidak muncul.

## 3. Catat nama database yang aktif

```bash
sudo docker compose exec api node -e \
  "console.log(new URL(process.env.DATABASE_URL).pathname.slice(1))"
```

Simpan hasilnya sebagai `<NAMA_DATABASE>`. Perintah ini tidak menampilkan password.

- Berakhiran `_staging`, `_stage`, `_test`, atau `_dev` → seed diterima tanpa override.
- Nama lain (mis. `hallo_kafein` di produksi) → seed hanya menerima bila
  `DEPLOYMENT_ENVIRONMENT=staging` dan `FORECAST_SEED_ALLOWED_DATABASES` diisi
  **per perintah** seperti pada langkah 4b.

## 4. Buat outlet demo dan akun Owner

CLI ini interaktif (password dan PIN tidak ditampilkan) dan menulis ke database
yang dipakai container `api`.

```bash
cd /opt/hallo-kafein
sudo docker compose exec api node apps/api/dist/cli/create-outlet.js
```

Isi:

- Nama outlet, mis. `Hallo.Kafein Demo`
- Nama Owner
- Email Owner khusus demo (jangan email staf sungguhan)
- Password ≥12 karakter, PIN 6–12 digit
- Ketik `BUAT` saat diminta

Simpan `Outlet ID` yang tercetak sebagai `<OUTLET_ID>`, beserta email dan PIN.

## 5. Seed 120 hari

### 5a. Database bersuffix `_staging`/`_stage`/`_test`/`_dev`

```bash
cd /opt/hallo-kafein
sudo docker compose exec api \
  node apps/api/dist/cli/forecast-scenario-seed.js \
  --outlet '<OUTLET_ID>' \
  --user '<EMAIL_OWNER_DEMO>' \
  --confirm-database '<NAMA_DATABASE>'
```

### 5b. Database produksi (nama tanpa suffix)

Override harus berada **sebelum** nama service `api`, dan nilainya harus sama
persis dengan nama database. Ini sengaja tidak bisa menjadi perintah sekali jalan:

```bash
cd /opt/hallo-kafein
sudo docker compose exec \
  -e DEPLOYMENT_ENVIRONMENT=staging \
  -e FORECAST_SEED_ALLOWED_DATABASES='<NAMA_DATABASE>' \
  api node apps/api/dist/cli/forecast-scenario-seed.js \
  --outlet '<OUTLET_ID>' \
  --user '<EMAIL_OWNER_DEMO>' \
  --confirm-database '<NAMA_DATABASE>'
```

Jika `DATABASE_URL` memakai host yang tidak standar dan
`FORECAST_SEED_ALLOWED_DATABASE_HOSTS` pernah diisi, host itu juga wajib tercantum.

Proses menulis ±25.000 baris dalam satu transaksi; beri waktu sampai 5 menit.
Output akhir mencetak jumlah order, order line, katalog, baris warehouse, dan
`inventoryItemId` per bahan. Catat 2–3 ID bahan untuk menguji Forecast.

Kalau perintah menolak dengan alasan database bukan staging, **berhenti** — jangan
menambah override baru sebelum memastikan `DATABASE_URL` memang menunjuk database
yang Anda maksud.

## 6. Verifikasi seed

Ganti `<OUTLET_ID>` dengan UUID dari langkah 4. Kutip ganda di luar dan kutip
tunggal di dalam SQL diperlukan agar variabel container tetap dibaca `sh`.

```bash
sudo docker exec hallo-kafein-db-1 \
  sh -c "psql -U \"\$POSTGRES_USER\" -d \"\$POSTGRES_DB\" -c \"select count(distinct local_day) as days, count(*) as orders from orders where outlet_id = '<OUTLET_ID>'::uuid;\" -c \"select count(*) as sale_lines from analytics.fact_sale_line where outlet_id = '<OUTLET_ID>'::uuid;\" -c \"select count(*) as stock_movements from analytics.fact_stock_movement where outlet_id = '<OUTLET_ID>'::uuid;\""
```

Angka yang diharapkan: `days` sekitar 120 (bisa 118–120 karena hari tutup),
`orders` > 2000, `sale_lines` > 4000, `stock_movements` > 20000.

Lalu dari aplikasi:

1. Login sebagai Owner demo, buka Owner Mode dengan PIN.
2. Buka **Laporan** → tab **Penjualan**: ringkasan, tren harian, dan konsumsi bahan terisi.
3. Buka tab **Forecast**: grafik riwayat + prediksi 14 hari tampil, bukan `503`.
4. Buka **Inventory → Resep & Menu**: HPP terisi dari resep.

Jika Forecast `503`, service `ml` belum siap: `sudo docker compose ps ml` lalu
`sudo docker logs --tail 50 hallo-kafein-ml-1`.

## 7. Pakai, lalu hapus

Data demo boleh dipakai selama presentasi/rekaman. Setelah selesai, hapus dengan
dry run lebih dulu:

```bash
cd /opt/hallo-kafein
sudo docker compose exec \
  -e OUTLET_DELETE_ALLOWED_DATABASE='<NAMA_DATABASE>' \
  api node apps/api/dist/cli/delete-test-outlet.js \
  --outlet '<OUTLET_ID>' \
  --confirm-outlet-name '<NAMA_OUTLET_PERSIS>' \
  --confirm-database '<NAMA_DATABASE>'
```

Periksa output:

- `Mode : DRY RUN` dan jumlah baris yang akan dihapus.
- Tidak ada baris `Outlet ini berisi data yang bukan fixture demo`.

CLI sekarang memeriksa **setiap tabel** yang akan dihapus. Tabel berfixture harus
dapat dilacak ke penanda seed; tabel yang tidak pernah diisi seed (supplier,
purchase order, goods receipt, stocktake, biaya, hari libur, diskon, modifier,
varian/versi resep) harus kosong. Jika muncul pelanggaran seperti
`suppliers: 1 baris`, itu data yang dibuat manual di outlet demo — pindahkan atau
hapus dulu, lalu ulangi dry run. Hanya `users`, `auth_sessions`, dan
`analytics.etl_watermark` yang tidak diperiksa karena turunan outlet.

Setelah dry run bersih:

```bash
cd /opt/hallo-kafein
sudo docker compose exec \
  -e OUTLET_DELETE_ALLOWED_DATABASE='<NAMA_DATABASE>' \
  api node apps/api/dist/cli/delete-test-outlet.js \
  --outlet '<OUTLET_ID>' \
  --confirm-outlet-name '<NAMA_OUTLET_PERSIS>' \
  --confirm-database '<NAMA_DATABASE>' \
  --apply \
  --confirm-production
```

Pada database tanpa suffix aman, `--apply` mencetak blok `PERINGATAN` ke stderr
(nama database, nama outlet, host, dan pengingat backup) lalu **menolak berjalan**
sampai `--confirm-production` ikut diisi. Ini hanya pengaman tambahan, bukan
pengganti backup langkah 2.

Penghapusan berjalan dalam satu transaksi: outlet, akun Owner demo beserta sesinya,
menu/resep/varian, bahan dan ledger stok, order beserta komponen dan event, serta
seluruh baris `analytics.*` outlet itu. Setelah `--apply`, outlet demo tidak ada lagi.

## 8. Jika ada yang gagal

| Gejala | Sebab dan tindakan |
|---|---|
| `CLI_BARU_OK` tidak tercetak | Image `api` belum di-build ulang. Ulangi `sudo docker compose build api` lalu `up -d api`. |
| Seed menolak database | Nama database tidak berakhiran aman dan override belum diisi. Periksa hasil langkah 3; jangan menambah allowlist permanen di `.env`. |
| Seed menyebut fixture sudah ada | Outlet itu sudah pernah di-seed. Pakai outlet baru, atau bersihkan dengan `forecast-seed-cleanup.js --apply --outlet <UUID>` untuk fixture lama. |
| Forecast `503` | Service `ml` belum siap: `sudo docker compose ps ml`, lalu periksa log-nya. |
| Dry run melaporkan pelanggaran | Ada data non-demo di outlet itu. Jangan gunakan `--apply`; pindahkan/hapus data tersebut lebih dulu. |
| `--confirm-production` diminta | Perintah `--apply` diarahkan ke database tanpa suffix aman. Periksa lagi nama database dan outlet, pastikan backup sudah ada, lalu ulangi dengan flag itu. |
| Salah database | Hentikan. Jangan jalankan `--apply`. Jika seed sudah terlanjur jalan, hapus hanya outlet demo yang baru dibuat, atau pulihkan dari backup langkah 2. |

## 9. Menjalankan tes CLI tanpa menyentuh server

Butuh database PostgreSQL khusus uji:

```bash
export POSTGRES_TEST_DATABASE_URL='postgresql://<user>:<password>@<host>:<port>/<db>_test'
npm --workspace @hallo-kafein/api run test:integration:delete-outlet
```

Suite ini membuat dua outlet sendiri di schema `public` database uji (satu demo,
satu berisi data biasa), menjalankan CLI sebagai proses terpisah, lalu memastikan
outlet demo habis dan outlet kedua utuh. Kedua outlet dibersihkan otomatis.
