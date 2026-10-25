# Deploy produksi (VPS)

Panduan ini hanya dijalankan **setelah staging lulus**. Commit yang dideploy: `e14fe25` (`origin/main`). Commit ini membawa perbaikan nama ukuran, migrasi Prisma yang tertunda, modul analytics/ETL, dan perubahan inventory.

Server: Biznet VPS, Ubuntu 26.04, IP `139.190.100.236`. Aplikasi di `/opt/hallo-kafein/app`, container `hallo-kafein-api-1` dan `hallo-kafein-db-1`. Detail lengkap ada di dokumen internal server.

## Prasyarat (cek sebelum mulai)

- [ ] Staging dengan commit `e14fe25` lulus: migrasi selesai, tidak ada baris dengan `finished_at` kosong di `_prisma_migrations`, API staging merespons, pesanan uji berhasil.
- [ ] Anda sudah menyetujui deploy produksi.
- [ ] Ada ruang disk cukup untuk backup (`df -h /`).
- [ ] Waktu deploy dipilih saat kasir tidak sedang melayani.

## 1. Backup database produksi

```bash
sudo /opt/hallo-kafein/scripts/backup-db.sh
ls -lh /var/backups/hallo-kafein/ | tail -n 3
```

Jika skrip belum dipasang, jalankan manual:

```bash
cd /opt/hallo-kafein
sudo docker exec hallo-kafein-db-1 sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB"' | gzip > ~/backup-pre-deploy-$(date +%F-%H%M).sql.gz
gzip -t ~/backup-pre-deploy-*.sql.gz && echo OK
```

Jangan lanjut jika backup gagal atau ukurannya kecil.

## 2. Ambil kode commit e14fe25

```bash
cd /opt/hallo-kafein/app
git status --short
git fetch origin
git checkout e14fe25
git log --oneline -1
```

Jika `git status` menampilkan perubahan lokal di server, berhenti dan periksa dulu. Jangan menimpa perubahan yang tidak dikenal.

## 3. Migrasi database produksi

Ambil `DATABASE_URL` dari env yang dipakai API. Jangan tampilkan nilainya di layar atau log.

```bash
cd /opt/hallo-kafein/app
npm ci
npm run db:generate
npm run db:deploy
```

Periksa hasilnya:

```bash
sudo docker exec hallo-kafein-db-1 psql -U hallo_kafein -d hallo_kafein -c "select migration_name, finished_at, rolled_back_at from _prisma_migrations where finished_at is null or rolled_back_at is not null;"
```

Hasil yang benar: 0 baris.

## 4. Build dan restart API

```bash
cd /opt/hallo-kafein
sudo docker compose up -d --build api
sudo docker compose ps
```

Jika nama service API di `compose.yml` berbeda dari `api`, sesuaikan.

## 5. Verifikasi

```bash
curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:3000/
sudo docker logs --tail 50 hallo-kafein-api-1
```

Lalu dari aplikasi kasir:
- Login sebagai owner dan kasir.
- Buat satu pesanan Latte dengan size Reguler dan satu dengan Large.
- Pastikan riwayat dan struk menampilkan nama ukuran (misalnya "1× Latte · Reguler").

## 6. Jika gagal

1. Kembalikan kode ke commit sebelumnya:
   ```bash
   cd /opt/hallo-kafein/app
   git checkout <commit-sebelumnya>
   cd /opt/hallo-kafein && sudo docker compose up -d --build api
   ```
2. Migrasi Prisma tidak otomatis bisa dibatalkan. Jika data rusak, pulihkan dari backup langkah 1 dengan persetujuan Anda dan simpan dulu data terbaru sebelum mengembalikan.

## Catatan

- Langkah 2 sampai 4 mengubah produksi. Jalankan hanya dengan persetujuan Anda setelah staging lulus.
- Kode di `e14fe25` mengubah cara ukuran disimpan. Pesanan lama tetap tanpa nama ukuran, karena datanya sudah tersimpan seperti itu.
