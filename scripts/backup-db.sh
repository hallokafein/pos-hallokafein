#!/usr/bin/env bash
# Backup database PostgreSQL di dalam container Docker.
# Dipakai di VPS, dijalankan oleh cron sebagai root.
#
# Pemakaian:
#   sudo ./backup-db.sh
# Variabel opsional:
#   CONTAINER      nama container database (default: hallo-kafein-db-1)
#   BACKUP_DIR     folder tujuan backup (default: /var/backups/hallo-kafein)
#   RETENTION_DAYS jumlah hari backup disimpan (default: 14)

set -euo pipefail

CONTAINER="${CONTAINER:-hallo-kafein-db-1}"
BACKUP_DIR="${BACKUP_DIR:-/var/backups/hallo-kafein}"
RETENTION_DAYS="${RETENTION_DAYS:-14}"

mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

stamp="$(date +%F-%H%M%S)"
final="$BACKUP_DIR/hallo-kafein-$stamp.sql.gz"
tmp="$final.tmp"

# Hapus file sementara jika skrip berhenti karena error.
trap 'rm -f "$tmp"' EXIT

# Kredensial dibaca dari dalam container, tidak ditulis di skrip.
docker exec "$CONTAINER" sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
  | gzip > "$tmp"

# Pastikan file gzip utuh dan tidak kosong sebelum dianggap sah.
gzip -t "$tmp"
if [ "$(stat -c%s "$tmp")" -lt 1024 ]; then
  echo "Backup terlalu kecil, dibatalkan: $tmp" >&2
  exit 1
fi

mv "$tmp" "$final"
chmod 600 "$final"
echo "Backup berhasil: $final ($(stat -c%s "$final") byte)"

# Hapus backup yang lebih tua dari RETENTION_DAYS.
find "$BACKUP_DIR" -name 'hallo-kafein-*.sql.gz' -type f -mtime +"$RETENTION_DAYS" -print -delete
