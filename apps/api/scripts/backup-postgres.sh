#!/usr/bin/env bash
set -Eeuo pipefail

: "${DATABASE_URL:?Set DATABASE_URL via the hosting platform secret manager}"
BACKUP_DIR="${BACKUP_DIR:-./backups}"
BACKUP_RETENTION_DAYS="${BACKUP_RETENTION_DAYS:-30}"
BACKUP_AGE_RECIPIENT="${BACKUP_AGE_RECIPIENT:?Set BACKUP_AGE_RECIPIENT to the public age recipient string}"

command -v pg_dump >/dev/null || { echo 'pg_dump is required' >&2; exit 1; }
command -v pg_restore >/dev/null || { echo 'pg_restore is required' >&2; exit 1; }
command -v age >/dev/null || { echo 'age is required for encrypted backups' >&2; exit 1; }
[[ "$BACKUP_RETENTION_DAYS" =~ ^[1-9][0-9]*$ ]] || { echo 'BACKUP_RETENTION_DAYS must be a positive integer' >&2; exit 1; }

umask 077
mkdir -p "$BACKUP_DIR"
timestamp="$(date -u +%Y%m%dT%H%M%SZ)"
archive="$BACKUP_DIR/hallo-kafein-$timestamp.dump.age"
tmp_archive="$(mktemp "$BACKUP_DIR/.hallo-kafein-$timestamp.XXXXXX.dump")"
tmp_encrypted="$(mktemp "$BACKUP_DIR/.hallo-kafein-$timestamp.XXXXXX.age")"
source "$(dirname "${BASH_SOURCE[0]}")/pg-service.sh"
export PGSERVICEFILE="$(mktemp "${TMPDIR:-/tmp}/hallo-kafein-pgservice.XXXXXX")"
chmod 600 "$PGSERVICEFILE"
cleanup() { rm -f "$tmp_archive" "$tmp_encrypted" "$PGSERVICEFILE"; }
trap cleanup EXIT
write_pg_service "$DATABASE_URL" "backup-source"

pg_dump "service=backup-source" --format=custom --no-owner --no-acl --file="$tmp_archive"
pg_restore --list "$tmp_archive" >/dev/null
age --encrypt --armor --recipient "$BACKUP_AGE_RECIPIENT" --output "$tmp_encrypted" "$tmp_archive"
test -s "$tmp_encrypted"
mv "$tmp_encrypted" "$archive"
chmod 600 "$archive"
sha256sum "$archive" > "$archive.sha256"
chmod 600 "$archive.sha256"
find "$BACKUP_DIR" -type f -name 'hallo-kafein-*.dump.age' -mtime "+$BACKUP_RETENTION_DAYS" -delete
find "$BACKUP_DIR" -type f -name 'hallo-kafein-*.dump.age.sha256' -mtime "+$BACKUP_RETENTION_DAYS" -delete
printf 'Backup created and pg_restore archive-check passed: %s\n' "$archive"
