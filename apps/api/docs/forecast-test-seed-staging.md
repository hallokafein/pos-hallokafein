# Panduan Seed Forecast di Staging

Panduan ini untuk developer/operator yang menjalankan perintah di VPS staging dan ingin memeriksa endpoint Forecast menggunakan akun Owner testing. Untuk langkah cepat tanpa penjelasan panjang, lihat [panduan singkat seed & cleanup](forecast-seed-staging-quickstart.md).

## Yang akan dibuat

Ada dua perintah seed. Gunakan **seed skenario** (bagian 3b) untuk demo atau evaluasi Forecast yang ingin terlihat seperti kedai sungguhan: 16 bahan baku dengan nama pemasok sungguhan, 13 menu aktif dengan resep, dan transaksi setiap hari. Seed fixture minimal (bagian 3) tetap tersedia untuk uji cepat satu bahan.

### Seed fixture minimal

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

Pastikan commit terbaru memuat `forecast:seed`, `forecast:scenario`, serta file `apps/api/src/cli/forecast-test-seed.ts` dan `apps/api/src/cli/forecast-scenario-seed.ts`. Seed memerlukan skema BI/analytics yang sudah dimigrasikan, termasuk tabel `analytics.*`; ini bukan perintah migrasi. Jangan menjalankan `prisma migrate dev` atau mengubah service Compose untuk seed ini.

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
# (opsional) tetap di dalam container untuk seed skenario di bagian 3b
exit
```

## 3b. Seed skenario kafe lengkap (bahan + resep + transaksi)

Perintah ini membuat satu skenario kedai 120 hari yang dipakai bersama oleh endpoint Forecast bahan dan prediksi penjualan menu:

- **16 bahan baku** dengan satuan berbeda (`GRAM`, `MILLILITER`, `EACH`) dan harga beli per satuan: biji Arabika Gayo, robusta Lampung, susu full cream, susu low fat, sirup gula aren, sirup vanila, saus karamel, matcha, cokelat bubuk, teh hitam, es batu, cup kertas 8 oz, tutup 8 oz, cup plastik 22 oz, tutup 22 oz, sedotan kertas. Setiap bahan dipakai minimal satu resep.
- **13 menu** dengan harga, kategori, deskripsi, dan resep bahan per menu: Espresso, Americano, Cafe Latte, Flat White, Cappuccino, Es Kopi Susu Gula Aren, Caramel Macchiato, Vanilla Latte, Skinny Latte, Matcha Latte, Cokelat Panas, Es Teh Manis, Kopi Tubruk. HPP menu dihitung dari resep. Menu berstatus **ACTIVE** sehingga muncul di POS outlet staging.
- **±3.700 order / ±6.000 order line / ±30.000 komponen bahan** selama 120 hari. Jumlah order per hari mengikuti hari dalam minggu (Sabtu paling ramai), tren naik perlahan, gelombang bulanan, dan satu minggu promo. Kafe buka setiap hari, jadi tidak ada hari tanpa penjualan. Isi order 1–2 menu berbeda dengan jumlah 1–2 unit.
- Sebaran menu memakai urutan berbobot yang berjalan mulus, dan derau harian hanya ±3%. Pola mingguan jadi dominan, sehingga evaluasi model menunjukkan R² yang masuk akal (bukan negatif).
- **Konsumsi bahan diturunkan dari resep**, bukan angka tetap per hari, lalu dicatat sebagai `SALE_CONSUMPTION` per order line dan bahan. Saldo pembuka dan pembelian ulang tiap 14 hari dicatat sebagai `RECEIPT`, sehingga kartu stok tidak pernah minus dan laporan stok masuk berisi pembelian yang wajar.
- Baris analytics untuk seluruh penjualan dan gerakan stok, sehingga endpoint langsung dapat dipakai tanpa menunggu ETL.

Semua kode memakai awalan `DEMO-SCN-` dan nama menu/bahan dapat dikenali pada outlet staging. Seed tidak mengubah data lain dan tetap memakai pengaman database staging yang sama. Bila outlet sudah berisi fixture skenario yang lengkap, perintah tidak menambah transaksi ganda.

Jalankan dari container API (masih di direktori yang sama seperti bagian 3):

```bash
sudo docker compose exec api node /workspace/apps/api/dist/cli/forecast-scenario-seed.js --help
sudo docker compose exec api node /workspace/apps/api/dist/cli/forecast-scenario-seed.js \
  --outlet '<OUTLET_UUID_TEST>' \
  --user 'owner-test@example.test' \
  --confirm-database 'hallo_kafein_staging'
```

Untuk staging yang database-nya tanpa suffix, tambahkan environment yang sama seperti contoh allowlist di atas (`-e DEPLOYMENT_ENVIRONMENT=staging -e FORECAST_SEED_ALLOWED_DATABASES=... -e FORECAST_SEED_ALLOWED_DATABASE_HOSTS=...`).

Contoh keluaran:

```text
Seed skenario selesai.
Database   : hallo_kafein_staging @ ...
Outlet     : ...
Akun test  : owner-test@example.test
Tanggal    : ... s.d. ... (120 hari)
Transaksi  : 3677 order, 6036 order line, 8763 unit menu
Katalog    : 16 bahan, 13 menu aktif dengan resep
Warehouse  : 6036 baris penjualan dan 30004 gerakan stok
Bahan untuk Forecast (inventoryItemId):
  DEMO-SCN-BEANS  GRAM        <UUID>  Biji Kopi Arabika Gayo 1 kg
  ...
Forecast   : GET /api/v1/analytics/forecast?inventoryItemId=<Item ID di atas>
Menu       : GET /api/v1/analytics/sales-forecast?limit=5
```

Angka pasti dapat berbeda bila katalog atau bobot popularitas diubah. Gunakan salah satu `inventoryItemId` yang tercetak untuk memanggil Forecast bahan; contohnya biji kopi atau susu memperlihatkan pola pemakaian yang berbeda karena resepnya berbeda.

> Menu skenario berstatus `ACTIVE` agar tampilan POS dan prediksi penjualan menu terasa nyata. Jangan menjalankan seed ini pada outlet yang dipakai uji coba lain, dan jangan gunakan database produksi.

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

## 6. Membersihkan fixture seed

Perintah cleanup menghapus **hanya baris milik fixture** (minimal, skenario, atau keduanya) dan baris analytics yang terkait. Default-nya **dry run**: perintah hanya menghitung apa yang akan dihapus. Tambahkan `--apply` untuk benar-benar menghapus.

> **Backup dulu.** Contoh di runbook backup: `pg_dump` database staging sebelum `--apply`. Penghapusan berjalan dalam satu transaksi, tetapi tetap tidak bisa dibatalkan setelah commit.

```bash
# 1. Lihat rencana tanpa mengubah data
sudo docker compose exec api node /workspace/apps/api/dist/cli/forecast-seed-cleanup.js \
  --confirm-database 'hallo_kafein_staging'

# 2. Hapus setelah yakin
sudo docker compose exec api node /workspace/apps/api/dist/cli/forecast-seed-cleanup.js \
  --confirm-database 'hallo_kafein_staging' --apply
```

Pilihan cakupan:

```bash
--seed minimal     # hanya fixture 1 bahan/1 order per hari
--seed scenario    # hanya 16 bahan + 13 menu + resep + transaksi
--seed all         # default
--outlet <UUID>    # batasi ke satu outlet
```

Contoh keluaran dry run:

```text
Mode       : DRY RUN
Database   : hallo_kafein_staging @ ...
Seed       : minimal, scenario
Ditemukan  : 3677 order, 6036 order line, 29860 komponen, 30004 gerakan stok
Katalog    : 16 bahan, 13 menu, 13 resep (61 baris resep)
Warehouse  : 6036 baris penjualan, 30004 gerakan stok, 16 dimensi bahan
DRY RUN: tidak ada yang dihapus. Jalankan ulang dengan --apply (backup database lebih dulu).
```

Dengan `--apply`, keluaran menambahkan blok `Penghapusan selesai.` dan jumlah yang dihapus. Perintah aman dijalankan ulang: setelah bersih, hitungannya `0`.

Cleanup **membatalkan diri tanpa perubahan** bila menemukan data lain yang memakai fixture, misalnya:

- penjualan nyata atas menu demo (order line di luar prefix fixture);
- gerakan stok non-fixture atas bahan demo (adjustment, waste, penerimaan);
- resep/versi resep lain yang memakai bahan demo;
- purchase order, goods receipt, package lot, kemasan terbuka, stocktake, reservasi, atau modifier yang menunjuk ke bahan demo.

Selesaikan referensi tersebut secara manual (atau pakai `--outlet`/`--seed` untuk mempersempit cakupan), lalu jalankan ulang. Pesan blokir menyebutkan jenis dan jumlahnya, sehingga tidak ada penghapusan sebagian.

### 6b. Menghapus outlet demo beserta akunnya

Cleanup di atas hanya menghapus baris fixture; outlet dan akun Owner test tetap ada. Bila tujuannya membuang seluruh outlet demo, gunakan CLI `delete-test-outlet.js`.

CLI ini memeriksa setiap tabel yang akan dihapus. Tabel berfixture harus dapat dilacak ke penanda demo (`forecast-scenario-v1:`/`forecast-demo-v1:` untuk order, `DEMO-SCN-`/`FORECAST-DEMO-` untuk kode bahan, `DEMO-`/`FORECAST-DEMO-` untuk kode menu; order line, gerakan stok, resep, dan baris `analytics.*` diperiksa lewat relasi ke order/bahan/menu itu). Tabel yang tidak pernah diisi seed — supplier, purchase order, goods receipt, stocktake, kemasan, biaya operasional, hari libur, diskon, modifier, varian/versi resep — harus kosong. Satu baris non-demo pada tabel mana pun membatalkan seluruh transaksi. Hanya `users`, `auth_sessions`, dan `analytics.etl_watermark` yang dikecualikan karena merupakan baris turunan outlet tanpa penanda. Pola pemakaian: dry run dulu, lalu `--apply`.

```bash
sudo docker compose exec api \
  -e OUTLET_DELETE_ALLOWED_DATABASE='hallo_kafein_staging' \
  node /workspace/apps/api/dist/cli/delete-test-outlet.js \
  --outlet '<OUTLET_UUID_TEST>' \
  --confirm-outlet-name '<NAMA_OUTLET_PERSIS>' \
  --confirm-database 'hallo_kafein_staging'
```

Untuk database dengan suffix `_staging`/`_stage`/`_test`/`_dev`, env `OUTLET_DELETE_ALLOWED_DATABASE` tidak diperlukan. Untuk nama lain, env itu wajib dan nilainya harus sama dengan nama database — ini yang mencegah penghapusan di database produksi menjadi perintah sekali jalan. Pada database tanpa suffix aman, `--apply` juga mencetak `PERINGATAN` ke stderr dan baru berjalan bila `--confirm-production` ditambahkan.

Setiap penghapusan berjalan dalam satu transaksi: outlet, pengguna dan sesinya, menu/resep/varian, bahan dan ledger stok, order beserta komponen dan event, supplier/PO/penerimaan, stocktake, biaya, kalender libur, dan baris `analytics.*` outlet itu. Sebelum baris outlet dihapus, CLI memindai ulang setiap tabel yang punya kolom `outlet_id`; bila ada sisa, transaksi dibatalkan. Backup database lebih dulu.

## Catatan penting

- Jangan gunakan database produksi. CLI menolak nama database yang tidak berakhiran suffix aman kecuali diizinkan lewat `DEPLOYMENT_ENVIRONMENT=staging` + allowlist, dan menuntut konfirmasi nama database. Tetap pastikan Anda berada di server dan compose staging yang benar.
- Forecast memakai warehouse, bukan pembacaan langsung ledger saat endpoint dipanggil. Data transaksi POS asli baru terlihat di BI setelah ETL; CLI seed menulis fixture warehouse secara langsung agar 120 hari sintetis langsung bisa dipakai untuk test.
- Seed **belum diuji terhadap database staging aktual** dalam sesi pengembangan ini. Build, tes unit guard/data fixture, lint, serta help CLI sudah diverifikasi. Jalankan lebih dahulu hanya di staging dan periksa jumlah baris sebelum demonstrasi.
