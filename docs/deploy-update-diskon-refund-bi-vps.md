# Panduan deployment update POS ke VPS

**Jenis:** How-to guide untuk operator  
**Tujuan:** Mengirim source API terbaru dari Windows/PowerShell ke VPS, membuat backup database, menerapkan migrasi Prisma, merilis API, dan memeriksa hasilnya.  
**Status:** Panduan saja. Tidak ada upload, migrasi, atau perubahan VPS yang dijalankan oleh dokumen ini.

> **Peringatan produksi:** langkah migrasi mengubah database produksi. Jalankan hanya setelah mengonfirmasi target VPS/database, backup terenkripsi berhasil dibuat, dan Anda siap melakukan rollout. Jangan pernah memakai database produksi untuk integration test.

## Perubahan yang tercakup

Source update ini mencakup:

- **Diskon outlet:** preset persentase atau nominal tetap IDR, daftar dan pengelolaan preset, validasi outlet dan masa berlaku, diskon dihitung server pada subtotal sebelum pajak, dan snapshot preset pada order. Checkout berdiskon memerlukan validasi online; checkout tanpa diskon tetap dapat menggunakan alur offline yang ada.
- **Void dan refund tercatat:** event finansial menyimpan alasan, aktor, waktu server, kunci idempotensi, dan alokasi. Void dibatasi pada order `PROCESSING` yang belum direfund; refund dibatasi pada order `COMPLETED` non-void dan sisa nilai. Refund adalah pencatatan manual, bukan bukti uang telah dikembalikan. Tidak ada pengembalian stok otomatis.
- **Data waktu/BI:** order baru menyimpan `serverReceivedAt`; baris order menyimpan snapshot kategori dan HPP bila tersedia. Workbook outlet v2 membawa timestamp, snapshot dan riwayat event finansial.
- **Aplikasi mobile:** checkout memilih preset, riwayat menampilkan tindakan finansial, dan refund kuantitas memakai ID baris order dari server. Pembaruan API saja tidak memasang versi mobile baru.

Endpoint utama (dengan prefix API `/api/v1`):

| Metode | Path | Fungsi |
|---|---|---|
| GET/POST/PATCH/DELETE | `/inventory/discount-presets` | Daftar, buat, ubah, dan arsipkan preset; perubahan dikelola Owner. |
| POST | `/orders/discount-quote` | Minta hitungan quote diskon server. |
| POST | `/orders` | Buat order dan snapshot penerimaan server. |
| POST | `/orders/:id/void` | Catat void yang memenuhi syarat. |
| POST | `/orders/:id/refunds` | Catat refund manual/parsial. |

Semua endpoint memerlukan autentikasi sesuai aturan API. QRIS tetap metode yang dicatat kasir, bukan verifikasi settlement. Laporan timezone outlet IANA dan beberapa perbandingan BI masih memiliki keterbatasan; lihat desain di [spec BI](superpowers/specs/2026-10-08-pos-bi-dashboard-design.md).

## Prasyarat

- PowerShell di Windows, OpenSSH (`ssh`, `scp`), `tar.exe`, dan file private key `.pem` yang memang berwenang mengakses VPS.
- Akses operator ke Docker Compose di VPS (akun mungkin memerlukan `sudo`). Bila SSH key ditolak, berhenti dan perbaiki akses; jangan kirim private key ke chat.
- Repo checkout produksi yang sudah ada di `~/hallo-kafein`, berisi `compose.prod.yaml` dan konfigurasi rahasia yang ada. Jangan menimpa `.env` atau file compose tersebut.
- Service Compose API dan PostgreSQL yang benar. Contoh di bawah memakai `api` dan `db`; verifikasi nama aktual dari `docker compose config --services` sebelum lanjut.
- Program `age` di VPS dan public recipient `age1...` untuk backup terenkripsi. Private identity tetap disimpan terpisah. Program `pg_restore` harus tersedia di container database untuk pemeriksaan dump. Jika syarat ini tidak tersedia, hentikan prosedur dan siapkan backup terkelola/terenkripsi yang bisa diverifikasi; jangan lanjut dengan dump plaintext.

## 1. Siapkan variabel dan uji SSH di PowerShell

Ganti lokasi `.pem` bila file berada di tempat lain. Jangan memasukkan isi key ke command atau dokumen.

```powershell
$ErrorActionPreference = 'Stop'
$Repo = 'C:\Users\ikang\Downloads\Kopi\Apps'
$Key = 'C:\Users\ikang\.ssh\hallokafein.pem' # UBAH ke path file .pem Anda
$HostName = 'hallokafein@139.190.100.236'
$Archive = Join-Path $env:TEMP 'discount-refund-bi-api.tar.gz'

if (!(Test-Path $Repo)) { throw "Repo tidak ditemukan: $Repo" }
if (!(Test-Path $Key)) { throw "Private key tidak ditemukan: $Key" }

ssh -i $Key -o IdentitiesOnly=yes -o BatchMode=yes $HostName 'echo SSH_OK'
if ($LASTEXITCODE -ne 0) {
    throw 'SSH gagal. Jangan lanjut membuat atau mengunggah release.'
}
```

Lanjut hanya jika terminal menampilkan `SSH_OK`. Jika OpenSSH menolak permission `.pem`, atur ACL file melalui Windows Properties → Security agar hanya akun Windows Anda yang dapat membaca key; jangan mengendurkan pemeriksaan host key.

## 2. Buat arsip source, pastikan tidak ada rahasia, unggah, lalu verifikasi checksum

Arsip hanya memuat manifests root dan `apps/api`; hasil build/generated Prisma akan dibuat saat build image di VPS. Perintah berhenti jika menemukan `.env`, dependency, atau output build di dalam arsip.

```powershell
$ErrorActionPreference = 'Stop'
$Repo = 'C:\Users\ikang\Downloads\Kopi\Apps'
$Key = 'C:\Users\ikang\.ssh\hallokafein.pem' # Path yang sama dengan langkah 1
$HostName = 'hallokafein@139.190.100.236'
$Archive = Join-Path $env:TEMP 'discount-refund-bi-api.tar.gz'

Push-Location $Repo
try {
    $TarArgs = @(
        '-czf', $Archive,
        '--exclude=.env*',
        '--exclude=apps/api/.env*',
        '--exclude=apps/api/node_modules',
        '--exclude=apps/api/dist',
        '--exclude=apps/api/src/generated/prisma',
        '-C', $Repo,
        'package.json',
        'package-lock.json',
        'apps/api'
    )
    & tar.exe @TarArgs
    if ($LASTEXITCODE -ne 0) { throw 'Gagal membuat arsip source.' }

    $Entries = & tar.exe -tzf $Archive
    if ($LASTEXITCODE -ne 0) { throw 'Gagal membaca daftar isi arsip.' }
    $Unsafe = $Entries | Where-Object {
        $_ -match '(^|/)\.env([^/]*)(/|$)|(^|/)node_modules(/|$)|(^|/)dist(/|$)|(^|/)src/generated/prisma(/|$)'
    }
    if ($Unsafe) { throw "Arsip mengandung file yang harus dikecualikan: $Unsafe" }

    ssh -i $Key -o IdentitiesOnly=yes $HostName 'mkdir -p ~/releases/discount-refund-bi'
    if ($LASTEXITCODE -ne 0) { throw 'Gagal menyiapkan folder release di VPS.' }

    scp -i $Key -o IdentitiesOnly=yes $Archive "${HostName}:/tmp/discount-refund-bi-api.tar.gz"
    if ($LASTEXITCODE -ne 0) { throw 'Upload SCP gagal.' }

    $LocalHash = (Get-FileHash $Archive -Algorithm SHA256).Hash.ToLowerInvariant()
    $RemoteLine = ssh -i $Key -o IdentitiesOnly=yes $HostName 'sha256sum /tmp/discount-refund-bi-api.tar.gz'
    if ($LASTEXITCODE -ne 0) { throw 'Gagal mengambil checksum file di VPS.' }
    $RemoteHash = ($RemoteLine -split '\s+')[0].ToLowerInvariant()
    if ($LocalHash -ne $RemoteHash) { throw 'Checksum tidak cocok; jangan ekstrak atau deploy.' }

    Write-Host "Upload dan checksum sukses: $LocalHash"
}
finally {
    Pop-Location
}
```

Jangan menganggap upload berhasil tanpa hash lokal dan remote yang sama.

## 3. Buka sesi VPS, ekstrak release, dan periksa services

```powershell
ssh -i 'C:\Users\ikang\.ssh\hallokafein.pem' -o IdentitiesOnly=yes hallokafein@139.190.100.236
```

Kemudian di shell VPS:

```bash
set -Eeuo pipefail

ARCHIVE=/tmp/discount-refund-bi-api.tar.gz
RELEASE="$HOME/releases/discount-refund-bi/api-source"
test -s "$ARCHIVE"
mkdir -p "$RELEASE"
tar -tzf "$ARCHIVE" >/dev/null
tar -xzf "$ARCHIVE" -C "$RELEASE"
test -f "$RELEASE/apps/api/Dockerfile"
test -f "$RELEASE/apps/api/prisma/schema.prisma"
test -f "$RELEASE/apps/api/prisma/migrations/20261008130000_discount_refund_bi_foundation/migration.sql"

cd "$HOME/hallo-kafein"
sudo docker compose -f compose.prod.yaml config --services
sudo docker compose -f compose.prod.yaml ps
```

Pastikan output menampilkan service `api` dan database yang benar-benar dipakai. Set nama service yang tertera, misalnya `db`, lalu cek kesiapan PostgreSQL:

```bash
DB_SERVICE=db # GANTI bila config --services menunjukkan nama lain
sudo docker compose -f compose.prod.yaml exec -T "$DB_SERVICE" pg_isready
```

Lanjut hanya jika `pg_isready` menyatakan server menerima koneksi.

Jika nama service, file compose, project, atau database tidak sesuai dengan target yang dimaksud, berhenti. Jangan menjalankan `compose down`, apalagi `down -v`.

## 4. Buat dan verifikasi backup terenkripsi sebelum migrasi

Sediakan recipient publik `age` di environment shell VPS tanpa menuliskan nilainya ke file/riwayat perintah. Pastikan `age` terpasang. Prosedur menggunakan dump sementara berizin ketat, memvalidasi format PostgreSQL, mengenkripsi, membuat checksum, lalu menghapus dump plaintext sementara.

```bash
set -Eeuo pipefail
cd "$HOME/hallo-kafein"
: "${BACKUP_AGE_RECIPIENT:?Set recipient publik age dari sumber tepercaya terlebih dahulu}"
command -v age >/dev/null || { echo 'age tidak tersedia; berhenti sebelum migrasi.' >&2; exit 1; }

umask 077
BACKUP_DIR="$HOME/backups/discount-refund-bi"
mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
RAW="$(mktemp "$BACKUP_DIR/.pre-migration-${STAMP}.XXXXXX.dump")"
BACKUP="$BACKUP_DIR/postgres-${STAMP}.dump.age"
cleanup() { rm -f "$RAW"; }
trap cleanup EXIT
chmod 600 "$RAW"

sudo docker compose -f compose.prod.yaml exec -T "$DB_SERVICE" \
  sh -lc 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc' > "$RAW"
test -s "$RAW"
sudo docker compose -f compose.prod.yaml exec -T "$DB_SERVICE" \
  pg_restore --list < "$RAW" >/dev/null
age --encrypt --armor --recipient "$BACKUP_AGE_RECIPIENT" \
  --output "$BACKUP" "$RAW"
test -s "$BACKUP"
chmod 600 "$BACKUP"
sha256sum "$BACKUP" | tee "$BACKUP.sha256"
chmod 600 "$BACKUP.sha256"
rm -f "$RAW"
echo "Backup terenkripsi siap: $BACKUP"
```

Sebelum migrasi, verifikasi bahwa backup `.age` dan `.sha256` ada, simpan salinan terenkripsi di lokasi terpisah/off-host, dan pastikan tim memiliki private identity yang cocok untuk restore drill. Jangan menghapus backup sampai rollout disetujui.

## 5. Simpan image lama dan jalankan migrasi Prisma

Simpan tag image yang sedang berjalan sebagai jalur rollback aplikasi. Migrasi menambah kolom nullable, tabel, index dan constraint. Tetap perlakukan database sebagai produksi; jangan menjalankan perintah `migrate dev`.

```bash
set -Eeuo pipefail
cd "$HOME/hallo-kafein"
RELEASE="$HOME/releases/discount-refund-bi/api-source"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OLD_CONTAINER="$(sudo docker compose -f compose.prod.yaml ps -q api)"
test -n "$OLD_CONTAINER" || { echo 'Container api lama tidak ditemukan; berhenti.' >&2; exit 1; }
OLD_IMAGE_ID="$(sudo docker inspect --format '{{.Image}}' "$OLD_CONTAINER")"
ROLLBACK_IMAGE="hallo-kafein-api:rollback-$STAMP"
sudo docker image tag "$OLD_IMAGE_ID" "$ROLLBACK_IMAGE"
printf 'Simpan tag rollback ini: %s\n' "$ROLLBACK_IMAGE"
```

Buat Compose override sementara untuk migrasi. File ini berada di direktori release; compose production dan `.env` yang ada tidak ditimpa.

```bash
cat > "$RELEASE/compose.api-migrate.yaml" <<EOF
services:
  api:
    build:
      context: "$RELEASE"
      dockerfile: apps/api/Dockerfile
      target: build
EOF

sudo docker compose -f compose.prod.yaml \
  -f "$RELEASE/compose.api-migrate.yaml" config --services

sudo docker compose -f compose.prod.yaml \
  -f "$RELEASE/compose.api-migrate.yaml" build api

sudo docker compose -f compose.prod.yaml \
  -f "$RELEASE/compose.api-migrate.yaml" \
  run --rm --no-deps api \
  npm run db:deploy --workspace @hallo-kafein/api
```

Perintah `run` harus berakhir dengan exit code 0. Bila migrasi gagal atau koneksi database tidak jelas, **jangan restart API dengan source baru**. Simpan output error yang tidak berisi rahasia dan minta operator database memeriksa keadaan migrasi sebelum mencoba lagi.

## 6. Build dan restart API saja

```bash
set -Eeuo pipefail
cd "$HOME/hallo-kafein"
RELEASE="$HOME/releases/discount-refund-bi/api-source"

cat > "$RELEASE/compose.api-release.yaml" <<EOF
services:
  api:
    build:
      context: "$RELEASE"
      dockerfile: apps/api/Dockerfile
EOF

sudo docker compose -f compose.prod.yaml \
  -f "$RELEASE/compose.api-release.yaml" build api

sudo docker compose -f compose.prod.yaml \
  -f "$RELEASE/compose.api-release.yaml" \
  up -d --no-deps api
```

Compose override mengganti build context API ke source release. Perintah tidak menjalankan `down`, tidak menghapus volume, dan tidak membangun ulang service database.

## 7. Health check dan smoke test

```bash
set -Eeuo pipefail
cd "$HOME/hallo-kafein"
RELEASE="$HOME/releases/discount-refund-bi/api-source"

for attempt in {1..30}; do
  if curl -fsS http://127.0.0.1:3000/api/v1/health; then
    echo
    break
  fi
  if [ "$attempt" -eq 30 ]; then
    sudo docker compose -f compose.prod.yaml \
      -f "$RELEASE/compose.api-release.yaml" logs --tail=100 api
    echo 'Health check gagal; jangan menyatakan deploy sukses.' >&2
    exit 1
  fi
  sleep 2
done

sudo docker compose -f compose.prod.yaml \
  -f "$RELEASE/compose.api-release.yaml" ps api
```

Health endpoint adalah **liveness**, bukan bukti database readiness atau semua fitur berjalan. Dengan akun uji yang sah, lakukan smoke test melalui aplikasi/API: login dan scope outlet, daftar/pilih preset, quote diskon, order berdiskon online, arsip preset, order tanpa diskon, serta pencatatan refund/void yang sesuai status. Pastikan refund tampak sebagai tercatat/manual, bukan pembayaran balik terverifikasi. Jangan menguji dengan transaksi pelanggan nyata.

## Rollback aplikasi bila API baru gagal

Migrasi bersifat additive; rollback image API tidak otomatis membatalkan migrasi database, dan biasanya harus dibiarkan agar aman untuk data yang sudah ditulis. Gunakan image lama yang tag-nya dicatat pada langkah 5:

```bash
set -Eeuo pipefail
cd "$HOME/hallo-kafein"
ROLLBACK_IMAGE='hallo-kafein-api:rollback-GANTI_DENGAN_TAG_YANG_DICATAT'

cat > /tmp/compose.api-rollback.yaml <<EOF
services:
  api:
    image: "$ROLLBACK_IMAGE"
EOF

sudo docker compose -f compose.prod.yaml \
  -f /tmp/compose.api-rollback.yaml \
  up -d --no-deps --no-build api
curl -fsS http://127.0.0.1:3000/api/v1/health
```

Jangan menghapus migration record, menjalankan SQL `DROP`, atau restore database produksi tanpa prosedur incident/restore yang disetujui. Periksa log dan minta DBA/operator sebelum langkah pemulihan database.

## Batasan dan referensi

- Database PostgreSQL produksi belum diverifikasi oleh panduan ini. Pada saat panduan ditulis, migration/integration belum dijalankan terhadap database VPS.
- Build API tidak otomatis merilis Flutter. Untuk pengguna fitur baru, siapkan dan distribusikan binary mobile terpisah dengan konfigurasi API produksi HTTPS sesuai [runbook operasi](production-operations.md#android-production-upload-signing).
- File inti: [OrdersService](../apps/api/src/orders/orders.service.ts), [OrdersController](../apps/api/src/orders/orders.controller.ts), [InventoryController](../apps/api/src/inventory/inventory.controller.ts), [WorkbookService](../apps/api/src/data-transfer/workbook.service.ts), [migration SQL](../apps/api/prisma/migrations/20261008130000_discount_refund_bi_foundation/migration.sql), dan [Dockerfile API](../apps/api/Dockerfile).
- Desain fitur: [diskon](superpowers/specs/2026-10-08-pos-discount-management-design.md), [refund/void](superpowers/specs/2026-10-08-pos-refund-void-design.md), [timestamp BI](superpowers/specs/2026-10-08-bi-timestamp-foundation-design.md), dan [roadmap BI](superpowers/specs/2026-10-08-pos-discount-refund-bi-roadmap.md).
