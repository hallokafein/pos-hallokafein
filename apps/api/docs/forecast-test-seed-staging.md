# Panduan Seed Forecast di Staging

Panduan ini untuk developer/operator yang menjalankan perintah di VPS staging dan ingin memeriksa endpoint Forecast menggunakan akun Owner testing.

## Yang akan dibuat

Seed membuat fixture sintetis untuk **satu outlet dan satu akun Owner test yang Anda tentukan**:

- 1 menu demo **nonaktif** dan 1 bahan inventaris khusus bernama `Bahan Demo Forecast (synthetic)`;
- 120 hari transaksi demo (satu order dan satu order line per hari), gerakan stok `SALE_CONSUMPTION`, serta saldo pembuka khusus bahan demo;
- 120 baris penjualan dan 121 gerakan stok ke analytics warehouse.

Setiap hari pemakaian 5, 10, atau 15 gram agar ada pola harian untuk evaluasi dan prediksi. Seluruhnya ditandai `synthetic`/`FORECAST-DEMO`. Seed **tidak mengubah transaksi, item, atau saldo stok yang sudah ada**. Dampaknya: transaksi demo akan terlihat pada laporan outlet terpilih, sehingga pakai outlet staging khusus testing.

Perintah dibatasi ke PostgreSQL dengan nama database berakhiran `_staging`, `_stage`, `_test`, atau `_dev`, dan memerlukan konfirmasi nama database secara persis. Database staging yang namanya tidak memakai suffix tersebut dapat dipakai lewat allowlist eksplisit (lihat bagian *Database staging tanpa suffix*). Seed hanya mengizinkan **satu outlet demo per database** agar ID transaksi sintetis yang stabil tidak bentrok lintas outlet. Seed aman dijalankan ulang dengan argumen tanggal yang sama. Jika fixture ditemukan setengah jadi, atau pernah dijalankan pada outlet lain di database itu, seed berhenti dan meminta pemeriksaan—jangan hapus data manual sebelum memahami sumbernya.

## Database staging tanpa suffix

Beberapa server staging memakai nama database yang sama dengan produksi (misalnya `hallo_kafein`). Seed menerima nama tanpa suffix hanya bila ketiga syarat berikut terpenuhi:

1. `DEPLOYMENT_ENVIRONMENT=staging` di-set pada proses seed;
2. nama database tercantum persis di `FORECAST_SEED_ALLOWED_DATABASES` (dipisah koma bila lebih dari satu);
3. bila `FORECAST_SEED_ALLOWED_DATABASE_HOSTS` diisi, host database (bagian `@host` pada `DATABASE_URL`, contoh `db` untuk service Compose) juga harus tercantum. Daftar host kosong berarti pengecekan host dilewati.

Contoh untuk staging dengan database `hallo_kafein` di service Compose `db`:

```bash
sudo docker compose exec api \
  -e DEPLOYMENT_ENVIRONMENT=staging \
  -e FORECAST_SEED_ALLOWED_DATABASES=hallo_kafein \
  -e FORECAST_SEED_ALLOWED_DATABASE_HOSTS=db \
  node apps/api/dist/cli/forecast-test-seed.js \
  --outlet '<OUTLET_UUID_TEST>' \
  --user 'owner-test@example.test' \
  --confirm-database 'hallo_kafein'
```

Tanpa `DEPLOYMENT_ENVIRONMENT=staging` atau tanpa nama database di allowlist, seed tetap menolak nama tanpa suffix. Jangan mengisi allowlist dengan nama database produksi; pastikan container/compose yang dijalankan memang staging.

## 1. Pull kode seed ke staging

Sesuaikan direktori dengan instalasi Anda. Jika repo staging ada di `/opt/hallo-kafein-staging/app`:

```bash
cd /opt/hallo-kafein-staging/app
git status --short
```

Jika ada perubahan lokal yang belum dipahami, berhenti dulu. Jika bersih, tarik branch deploy staging:

```bash
git fetch origin
git checkout main
git pull --ff-only origin main
git log -1 --oneline
```

Pastikan commit terbaru memuat `forecast:seed` dan `apps/api/src/cli/forecast-test-seed.ts`. Seed memerlukan skema BI/analytics yang sudah dimigrasikan, termasuk tabel `analytics.*`; ini bukan perintah migrasi. Jangan menjalankan `prisma migrate dev` atau mengubah service Compose untuk seed ini.

Bangun ulang dan restart image API staging agar CLI terkompilasi terbaru tersedia. Jalankan dari direktori yang memuat Compose API:

```bash
cd /opt/hallo-kafein-staging
sudo docker compose config --services
sudo docker compose build api
sudo docker compose up -d --no-deps --force-recreate api
sudo docker compose ps
```

Lanjutkan hanya jika Compose menampilkan service `api` dan container API kembali sehat/berjalan. Jika tidak ada service `api`, berhenti—direktori Compose itu bukan konfigurasi API staging.

## 2. Pastikan container dan service ML tersedia

Dari direktori staging yang memiliki compose untuk API:

```bash
cd /opt/hallo-kafein-staging
sudo docker compose config --services
sudo docker compose ps
```

Pastikan API dan PostgreSQL staging sudah hidup, dan aplikasi API memiliki `ML_FORECAST_URL` yang dapat dijangkau ke layanan Python forecast (`/evaluate`). Forecast endpoint akan memberi `503` jika service ML tidak tersedia. Service ML didefinisikan sebagai service `ml` di Compose; blok YAML, env, dan cara menambahkannya ada di [forecasting-implementation-plan.md](forecasting-implementation-plan.md) bagian "Deployment container".

Cek jangkauan dari container API sebelum menyalahkan data seed — `HTTP 400` berarti layanan ML terjangkau, `UNREACHABLE` berarti `ML_FORECAST_URL` belum diarahkan ke `http://ml:8001`:

```bash
sudo docker compose exec api node -e "const u=process.env.ML_FORECAST_URL||'http://127.0.0.1:8001';fetch(u+'/evaluate',{method:'POST',headers:{'content-type':'application/json'},body:'{}'}).then(r=>console.log('HTTP',r.status)).catch(e=>console.log('UNREACHABLE',e.message))"
```

## 3. Jalankan seed dari container API

Gunakan **akun Owner testing aktif** dan outlet testing yang sesuai. Akun harus bertipe Owner; seed memverifikasi bahwa email tersebut adalah Owner aktif pada outlet yang sama. Ambil `outletId` dari administrasi/database staging yang tepercaya; jangan menebak UUID. Nama database harus cocok dengan database yang dipakai service API, bukan nama project Compose.

Jalankan CLI TypeScript hasil kompilasi di container API (contoh service `api`, dan path mengikuti Dockerfile repo ini):

```bash
sudo docker compose exec api node /workspace/apps/api/dist/cli/forecast-test-seed.js --help
```

Container runtime hanya membawa dependency production, jadi jalankan file `dist` dengan `node`, bukan `npm run forecast:seed` (script dev tersebut memakai `tsx`). Perintah help tidak memerlukan database dan tidak menulis data.

Dapatkan nama database dari environment container tanpa menampilkan password atau URL penuh. Perintah ini mencetak hanya nama database:

```bash
sudo docker compose exec api node -e 'const u = new URL(process.env.DATABASE_URL); console.log(decodeURIComponent(u.pathname.slice(1)))'
```

Gunakan nama yang tercetak sebagai nilai `--confirm-database`. Berikut contoh **jika** nama yang tampil `hallo_kafein_staging`:

```bash
sudo docker compose exec api node /workspace/apps/api/dist/cli/forecast-test-seed.js \
  --outlet '<OUTLET_UUID_TEST>' \
  --user 'owner-test@example.test' \
  --confirm-database 'hallo_kafein_staging'
```

Ganti nilai contoh dengan outlet ID, email Owner testing, dan **nama database yang benar-benar dipakai**. Jangan menyalin contoh nama database bila berbeda. Database hanya boleh berisi satu outlet yang menjalankan fixture Forecast ini. Seed secara default memasukkan hari ini (UTC) sebagai hari terakhir dan membuat 120 hari kalender inklusif. Untuk tanggal akhir tertentu, tambahkan `--through-day YYYY-MM-DD`.

Contoh hasil yang diharapkan:

```text
Seed selesai.
Database   : hallo_kafein_staging @ ...
Outlet     : ...
Akun test  : owner-test@example.test
Tanggal    : ... s.d. ... (120 hari)
Item kode  : FORECAST-DEMO-...
Item ID    : <UUID>
Forecast   : GET /api/v1/analytics/forecast?inventoryItemId=<Item ID>
BI warehouse: 120 baris penjualan dan 121 gerakan stok demo dimuat.
```

Simpan `Item ID` yang dicetak. Jika hasil menyebut fixture sudah lengkap, seed tidak menambahkan transaksi ganda dan ID item yang tercetak tetap dipakai.

Keluar dari container:

```bash
exit
```

## 4. Panggil endpoint Forecast dengan token Owner

Gunakan token sesi yang masih aktif dan sudah dibuka ke **Owner Mode**. Endpoint dilindungi `AuthGuard` dan `OwnerGuard`; token login yang masih berada pada mode kasir/barista akan mendapat `403`.

Jalankan dari VPS staging. Masukkan token tanpa mencetaknya ke terminal/log/history. Gunakan Bash (misalnya masuk dahulu dengan `sudo -s` bila perlu), lalu minta token secara tersembunyi:

```bash
read -r -s -p 'Bearer token Owner aktif: ' TOKEN; echo
BASE='http://127.0.0.1:3001/api/v1'
ITEM_ID='<UUID_ITEM_DARI_OUTPUT_SEED>'
curl --fail-with-body -sS --config - <<EOF
url = "$BASE/analytics/forecast?inventoryItemId=$ITEM_ID"
header = "Authorization: Bearer $TOKEN"
EOF
unset TOKEN
```

Ubah `BASE` sesuai port host staging. Jika API hanya dapat dijangkau dari jaringan Compose, jalankan tes dari shell/container yang dapat menjangkau API. Config `curl` dibaca dari standard input; token tidak ditempel ke argumen proses ataupun disimpan dalam shell history.

Respons sukses adalah JSON yang memuat:

- `range` dan `historyDays` (120 hari kalender);
- `evaluation` untuk Random Forest, baseline moving average 7 hari dan 28 hari, termasuk MAE/RMSE/MAPE dan jumlah fold;
- `forecast` untuk 14 hari mendatang, dengan deret prediksi ketiga metode.

Konsumsi sintetis akan membentuk pola 5/10/15 gram. MAPE dapat bernilai `null` untuk hari uji yang aktualnya nol, sesuai perlakuan metrik yang direncanakan.

## 5. Verifikasi analytics dan error umum

Untuk memastikan warehouse mempunyai data demo, panggil endpoint konsumsi bahan dengan token aktif. Minta ulang token di sini karena contoh pemanggilan sebelumnya sudah menjalankan `unset TOKEN`:

```bash
read -r -s -p 'Bearer token Owner aktif: ' TOKEN; echo
curl --fail-with-body -sS --config - <<EOF
url = "$BASE/analytics/stock-consumption?from=<YYYY-MM-DD_MULAI>&to=<YYYY-MM-DD_AKHIR>"
header = "Authorization: Bearer $TOKEN"
EOF
unset TOKEN
```

Untuk forecast, status yang umum:

- `200`: respons forecast dan evaluasi tersedia.
- `400`: `inventoryItemId` tidak valid atau data historis belum memenuhi minimum tanggal konsumsi. Pastikan ID dari seed dan warehouse memuat seluruh fixture.
- `401`: token tidak valid/kedaluwarsa.
- `403`: akun belum berada dalam Owner Mode aktif atau token berasal dari outlet lain.
- `503`: API tidak dapat menjangkau layanan ML, service gagal memproses, atau timeout. Periksa log API dan ML serta `ML_FORECAST_URL`.

Jika hasil tidak sesuai, jangan jalankan seed berulang dengan tanggal berbeda: tanggal mengubah kumpulan ID transaksi dan dapat menambah fixture kedua. Kirim output seed (tanpa token/secret), status HTTP, dan pesan error agar bisa diperiksa.

## Catatan penting

- Jangan gunakan database produksi. CLI menolak nama database yang tidak berakhiran suffix aman kecuali diizinkan lewat `DEPLOYMENT_ENVIRONMENT=staging` + allowlist, dan menuntut konfirmasi nama database. Tetap pastikan Anda berada di server dan compose staging yang benar.
- Forecast memakai warehouse, bukan pembacaan langsung ledger saat endpoint dipanggil. Data transaksi POS asli baru terlihat di BI setelah ETL; CLI seed menulis fixture warehouse secara langsung agar 120 hari sintetis langsung bisa dipakai untuk test.
- Seed **belum diuji terhadap database staging aktual** dalam sesi pengembangan ini. Build, tes unit guard/data fixture, lint, serta help CLI sudah diverifikasi. Jalankan lebih dahulu hanya di staging dan periksa jumlah baris sebelum demonstrasi.
