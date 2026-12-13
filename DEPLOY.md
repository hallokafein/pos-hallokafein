# Deploy produksi (VPS)

Panduan ini hanya dijalankan **setelah staging lulus** dan Anda menyetujui deploy. Commit yang dideploy: `3521240` (rilis 27 Oktober 2026, `origin/main`). Isinya: perbaikan agregasi per hari pada laporan Owner (`3106599`), 8 commit yang dirapikan per topik (termasuk perbaikan nama ukuran, migrasi varian ukuran, modul analytics/ETL, dan perubahan inventory dari `e14fe25`), serta dua perbaikan gate — pembersihan `SHEET_NAMES_V7` (`9812500`) dan migrasi `RadioListTile` ke `RadioGroup` (`3521240`).

## Kondisi server (diperbarui 2026-10-27)

- Compose produksi: `/opt/hallo-kafein/compose.yml`, project `hallo-kafein`. Konfigurasi dan secret ada di `/opt/hallo-kafein/.env`. Jangan tampilkan isinya.
- Service: `db` (container `hallo-kafein-db-1`, tidak membuka port ke host), `migrate` (menjalankan `db:deploy` lalu berhenti), dan `api` (port `127.0.0.1:3000`).
- Kode berada di `/opt/hallo-kafein/app`, saat ini di commit `3521240` (rilis 27 Oktober 2026). Commit produksi sebelumnya adalah `5705081`.
- Container `hallo-kafein-api-1` adalah satu-satunya API yang berjalan. Proses `node apps/api/dist/main.js` yang terlihat di `ps` adalah proses di dalam container itu, bukan API kedua.
- Staging (`/opt/hallo-kafein-staging`) memakai database di `127.0.0.1:5434` dan tidak menyentuh produksi.

## Prasyarat

- [ ] Staging dengan commit `3521240` lulus: migrasi selesai, API staging merespons, pesanan uji berhasil.
- [ ] Anda sudah menyetujui deploy produksi.
- [ ] Ruang disk cukup untuk backup: `df -h /`.
- [ ] Waktu deploy dipilih saat kasir tidak sedang melayani. API akan restart dan terputus beberapa detik.

## 1. Backup database produksi

Jalankan dari folder produksi. Skrip ini hanya ada setelah repo produksi di-pull ke commit yang memuat `scripts/backup-db.sh`. Jika belum ada, pakai perintah manual di bawah.

```bash
cd /opt/hallo-kafein
sudo docker exec hallo-kafein-db-1 sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB"' | gzip > ~/backup-pre-deploy-$(date +%F-%H%M).sql.gz
gzip -t ~/backup-pre-deploy-*.sql.gz && echo OK
ls -lh ~/backup-pre-deploy-*.sql.gz
```

Jangan lanjut jika `gzip -t` tidak menampilkan `OK` atau ukuran file terlalu kecil.

## 2. Ambil kode commit 3521240

```bash
cd /opt/hallo-kafein/app
git status --short
git fetch origin
git checkout 3521240
git log --oneline -1
```

Hasil yang benar: `3521240 Let a RadioGroup own cashier size selection...`.

Jika `git status --short` menampilkan perubahan lokal, berhenti dan periksa dulu. Jangan menimpa perubahan yang tidak dikenal.

## 3. Build image dan jalankan migrasi produksi

Migrasi dijalankan oleh service `migrate` di compose, dengan env dari `.env`. Jangan jalankan `prisma migrate dev`.

```bash
cd /opt/hallo-kafein
sudo docker compose build migrate api
sudo docker compose run --rm migrate
```

Hasil yang benar pada akhir output: `No pending migrations to apply` atau `All migrations have been successfully applied`. Jika ada error, berhenti dan jangan lanjut ke langkah 4.

Periksa tidak ada migrasi yang belum selesai atau di-rollback:

```bash
sudo docker exec hallo-kafein-db-1 sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "select migration_name, finished_at, rolled_back_at from _prisma_migrations where finished_at is null and rolled_back_at is null;"'
```

Hasil yang benar: 0 baris.

Catatan: baris lama dengan `rolled_back_at` terisi adalah riwayat percobaan dan memang tetap ada. Jangan dihapus.

## 4. Restart API

```bash
cd /opt/hallo-kafein
sudo docker compose up -d api
sudo docker compose ps
```

Hasil yang benar: `hallo-kafein-api-1` berstatus `running` atau `healthy`.

## 5. Verifikasi

```bash
sudo docker inspect --format '{{.State.Health.Status}}' hallo-kafein-api-1
curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:3000/
sudo docker logs --tail 50 hallo-kafein-api-1
```

Status health harus `healthy`. Kode HTTP apa pun selain `000` berarti API menjawab. Log tidak boleh berisi error berulang.

Lalu dari aplikasi kasir:
- Login sebagai owner dan kasir.
- Buat satu pesanan Latte dengan size Reguler dan satu dengan Large.
- Pastikan riwayat dan struk menampilkan nama ukuran (misalnya "1× Latte · Reguler").

## 6. Jika gagal

1. Kembalikan kode dan API ke commit produksi sebelumnya (`5705081`, rilis 14 Oktober 2026):
   ```bash
   cd /opt/hallo-kafein/app
   git checkout 5705081
   cd /opt/hallo-kafein
   sudo docker compose build api
   sudo docker compose up -d api
   ```
2. Migrasi Prisma tidak otomatis bisa dibatalkan. Kode lama biasanya masih bisa membaca skema baru, tetapi bila ada data rusak, pulihkan dari backup langkah 1 setelah Anda setujui. Simpan dulu data terbaru sebelum memulihkan.

## Volume foto RnD

Foto uji RnD disimpan di volume Docker `rnd_photos`, bukan di database. Di compose staging (`deploy/staging/compose.yml` di repo) service `api` memakai `RND_PHOTO_DIR=/data/rnd-photos` dan volume itu. Produksi memakai pengaturan yang sama; tambahkan ke compose produksi sebelum modul RnD dirilis di sana.

Saat volume pertama kali dibuat, pemiliknya `root`, sedangkan API jalan sebagai uid 1000. Tanpa langkah ini unggah foto gagal dengan `EACCES` dan API membalas 500. Jalankan sekali setelah `docker compose up -d api` yang pertama:

```bash
cd /opt/hallo-kafein-staging
sudo docker run --rm -v hallo-kafein-staging_rnd_photos:/d alpine chown -R 1000:1000 /d
sudo docker exec hallo-kafein-staging-api-1 ls -ld /data/rnd-photos
```

Hasil yang benar: pemilik `1000 1000`. Untuk produksi, ganti nama volume menjadi `hallo-kafein_rnd_photos` dan container menjadi `hallo-kafein-api-1`.

Pindahkan foto lama dari kolom `photo` ke folder (aman diulang, ada `--dry-run` dan `--limit`):

```bash
sudo docker exec -w /workspace/apps/api hallo-kafein-staging-api-1 node dist/cli/migrate-rnd-photos.js
```

Hasil yang benar: `gagal: 0` dan `sisa foto di database: 0`. Skrip menulis berkas, membaca ulang, lalu membandingkan isinya sebelum mengosongkan kolom. Jalankan berulang dengan `--limit` kecil bila jumlah foto banyak.

Periksa setelah unggah satu foto:

```bash
sudo docker exec hallo-kafein-staging-api-1 ls -lR /data/rnd-photos | head
```

Folder `/data/rnd-photos` tidak ikut `pg_dump`. Cadangkan terpisah, misalnya dengan `restic` atau `rclone`.

## Catatan

- Langkah 2 sampai 4 mengubah produksi. Jalankan hanya setelah staging lulus dan Anda menyetujuinya.
- Rilis `3521240` sudah di-deploy pada 27 Oktober 2026 (lihat `docs/progress-2026-10-27.md`). Untuk rilis berikutnya, ganti nomor commit di judul, prasyarat, dan langkah 2 dengan commit yang benar-benar diuji di staging.
- Pesanan lama tetap tanpa nama ukuran, karena datanya sudah tersimpan seperti itu. Yang baru akan memakai nama ukuran.
