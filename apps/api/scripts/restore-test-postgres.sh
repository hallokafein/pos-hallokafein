#!/usr/bin/env bash
set -Eeuo pipefail

: "${BACKUP_FILE:?Set BACKUP_FILE to an encrypted backup file}"
: "${BACKUP_ENCRYPTION_IDENTITY_FILE:?Set BACKUP_ENCRYPTION_IDENTITY_FILE to the protected age private identity file}"
: "${RESTORE_TEST_DATABASE_URL:?Set RESTORE_TEST_DATABASE_URL to a disposable test database URL}"

command -v age >/dev/null || { echo 'age is required' >&2; exit 1; }
command -v pg_restore >/dev/null || { echo 'pg_restore is required' >&2; exit 1; }
command -v psql >/dev/null || { echo 'psql is required' >&2; exit 1; }
test -r "$BACKUP_FILE" || { echo 'Backup file is not readable' >&2; exit 1; }
test -r "$BACKUP_ENCRYPTION_IDENTITY_FILE" || { echo 'Age identity file is not readable' >&2; exit 1; }

# Fail closed unless the parsed database name clearly denotes a disposable test target.
target_database="$(PG_CONNECTION_URL="$RESTORE_TEST_DATABASE_URL" python3 - <<'PY'
import os
from urllib.parse import unquote, urlsplit
url = urlsplit(os.environ['PG_CONNECTION_URL'])
database = unquote(url.path.lstrip('/'))
if url.scheme not in {'postgres', 'postgresql'} or not url.hostname or not database:
    raise SystemExit('Expected a PostgreSQL restore URL with host and database name')
if not (database.endswith('_test') or database.endswith('_restore_test')):
    raise SystemExit('Refusing restore: database name must end in _test or _restore_test')
print(database)
PY
)"
if [[ -n "${DATABASE_URL:-}" && "$RESTORE_TEST_DATABASE_URL" == "$DATABASE_URL" ]]; then
  echo 'Refusing restore: restore target must differ from source DATABASE_URL.' >&2
  exit 1
fi

umask 077
tmp_archive="$(mktemp "${TMPDIR:-/tmp}/hallo-kafein-restore.XXXXXX.dump")"
export PGSERVICEFILE="$(mktemp "${TMPDIR:-/tmp}/hallo-kafein-pgservice.XXXXXX")"
chmod 600 "$PGSERVICEFILE"
source "$(dirname "${BASH_SOURCE[0]}")/pg-service.sh"
cleanup() { rm -f "$tmp_archive" "$PGSERVICEFILE"; }
trap cleanup EXIT
write_pg_service "$RESTORE_TEST_DATABASE_URL" "restore-target"
age --decrypt --identity "$BACKUP_ENCRYPTION_IDENTITY_FILE" --output "$tmp_archive" "$BACKUP_FILE"
pg_restore --list "$tmp_archive" >/dev/null

# Caller must create an empty disposable DB. Never use --clean or production credentials.
pg_restore --no-owner --no-acl --exit-on-error --single-transaction --dbname='service=restore-target' "$tmp_archive"
restored_tables="$(psql 'service=restore-target' --no-psqlrc --tuples-only --no-align --set=ON_ERROR_STOP=1 --command \
  "SELECT count(*) FROM information_schema.tables WHERE table_schema='public' AND table_type='BASE TABLE';")"
[[ "$restored_tables" =~ ^[1-9][0-9]*$ ]] || { echo 'Restore verification failed: no application tables found' >&2; exit 1; }
psql 'service=restore-target' --no-psqlrc --set=ON_ERROR_STOP=1 --command \
  "SELECT 'restore-ok' AS status, count(*) AS outlets FROM public.outlets;" >/dev/null
printf 'Restore drill passed: %s application tables restored into disposable database (%s).\n' "$restored_tables" "$target_database"
