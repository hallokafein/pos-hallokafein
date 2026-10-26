#!/usr/bin/env bash
# Tarik kode staging, rebuild API, lalu jalankan seed skenario Forecast.
#
# Dijalankan di VPS staging, dari direktori mana pun:
#   sudo ./deploy-staging-seed.sh --outlet <UUID> --user owner-test@example.test
#
# Opsi:
#   --through-day YYYY-MM-DD   tanggal akhir seed (default: hari ini UTC di container)
#   --help                     tampilkan bantuan
#
# Variabel lingkungan:
#   COMPOSE_DIR         direktori Compose staging (default: /opt/hallo-kafein-staging)
#   REPO_DIR            checkout repo (default: $COMPOSE_DIR/app)
#   BRANCH              branch yang di-deploy (default: main)
#   ALLOW_UNSUFFIXED_DB set "yes" bila nama database staging TIDAK berakhiran
#                       _staging/_stage/_test/_dev. Tanpa ini, seed akan menolak
#                       nama database tersebut. Hanya untuk staging sungguhan.
#
# Skrip berhenti bila ada perubahan lokal yang belum di-commit, branch tidak sesuai,
# atau container API tidak siap. Tidak menjalankan migrasi dan tidak menghapus data.

set -euo pipefail

COMPOSE_DIR="${COMPOSE_DIR:-/opt/hallo-kafein-staging}"
REPO_DIR="${REPO_DIR:-$COMPOSE_DIR/app}"
BRANCH="${BRANCH:-main}"

log() { printf '[deploy-seed] %s\n' "$*"; }
die() {
  printf '[deploy-seed] ERROR: %s\n' "$*" >&2
  exit 1
}
trap 'printf "[deploy-seed] Gagal pada baris %s.\n" "$LINENO" >&2' ERR

usage() {
  cat <<'EOF'
Pemakaian:
  deploy-staging-seed.sh --outlet <UUID> --user <email-owner> [--through-day YYYY-MM-DD]

Contoh:
  sudo ./deploy-staging-seed.sh \
    --outlet 94db91c1-3478-4b8b-a32f-46ba0f3cd426 \
    --user owner-test@example.test

Langkah: cek repo bersih -> git pull --ff-only -> build & recreate api ->
tunggu container siap -> baca nama database dari container -> jalankan seed skenario.

Variabel: COMPOSE_DIR, REPO_DIR, BRANCH, ALLOW_UNSUFFIXED_DB.
EOF
}

outlet=""
user=""
through=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --outlet | --user | --through-day)
      [ "$#" -ge 2 ] || die "Opsi $1 membutuhkan nilai."
      case "$1" in
        --outlet) outlet="$2" ;;
        --user) user="$2" ;;
        --through-day) through="$2" ;;
      esac
      shift 2
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      die "Argumen tidak dikenal: $1"
      ;;
  esac
done

[ -n "$outlet" ] || die "Wajib mengisi --outlet."
[ -n "$user" ] || die "Wajib mengisi --user."
if [[ ! "$outlet" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$ ]]; then
  die "ID outlet harus UUID yang valid."
fi
if [ -n "$through" ] && [[ ! "$through" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
  die "Tanggal --through-day harus berformat YYYY-MM-DD."
fi

command -v docker >/dev/null 2>&1 || die "docker tidak ditemukan di PATH."
[ -d "$COMPOSE_DIR" ] || die "COMPOSE_DIR tidak ditemukan: $COMPOSE_DIR"
[ -d "$REPO_DIR/.git" ] || die "REPO_DIR bukan checkout Git: $REPO_DIR"

compose_file=""
for candidate in "$COMPOSE_DIR/compose.yml" "$COMPOSE_DIR/docker-compose.yml"; do
  if [ -f "$candidate" ]; then
    compose_file="$candidate"
    break
  fi
done
[ -n "$compose_file" ] || die "compose.yml/docker-compose.yml tidak ditemukan di $COMPOSE_DIR"

# Jangan pernah menjalankan seed pada direktori Compose produksi.
prod_dir="$(realpath -m /opt/hallo-kafein)"
if [ "$(realpath -m "$COMPOSE_DIR")" = "$prod_dir" ]; then
  die "COMPOSE_DIR menunjuk direktori produksi (/opt/hallo-kafein). Skrip ini hanya untuk staging."
fi

log "Repo       : $REPO_DIR"
log "Compose    : $compose_file"
log "Branch     : $BRANCH"

cd "$REPO_DIR"
current_branch="$(git rev-parse --abbrev-ref HEAD)"
[ "$current_branch" = "$BRANCH" ] ||
  die "Checkout berada di branch '$current_branch', bukan '$BRANCH'."
if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  git status --short --untracked-files=no >&2
  die "Ada perubahan lokal yang belum di-commit. Bereskan dulu agar pull aman."
fi

log "Commit lama: $(git log -1 --oneline)"
git fetch origin "$BRANCH"
git pull --ff-only origin "$BRANCH"
log "Commit baru: $(git log -1 --oneline)"

cd "$COMPOSE_DIR"
docker compose config --services | grep -qx 'api' ||
  die "Service 'api' tidak ada pada Compose di $COMPOSE_DIR."

log "Build image api..."
docker compose build api
log "Recreate container api..."
docker compose up -d --no-deps --force-recreate api

log "Menunggu container api siap..."
ready=0
for _ in $(seq 1 60); do
  if docker compose exec -T api node -e 'process.exit(0)' >/dev/null 2>&1; then
    ready=1
    break
  fi
  sleep 2
done
[ "$ready" = "1" ] || die "Container api tidak siap setelah sekitar 120 detik. Periksa: docker compose logs --tail=80 api"

db_name="$(docker compose exec -T api node -e \
  'const u = new URL(process.env.DATABASE_URL); process.stdout.write(decodeURIComponent(u.pathname.slice(1)))' |
  tr -d '\r')"
[ -n "$db_name" ] || die "Tidak dapat membaca nama database dari container api."
log "Database   : $db_name"

seed_env=()
if [[ ! "$db_name" =~ (_staging|_stage|_test|_dev)$ ]]; then
  if [ "${ALLOW_UNSUFFIXED_DB:-}" != "yes" ]; then
    die "Nama database '$db_name' tidak berakhiran _staging/_stage/_test/_dev. Set ALLOW_UNSUFFIXED_DB=yes hanya bila Anda yakin ini database staging."
  fi
  log "Database tanpa suffix diizinkan lewat ALLOW_UNSUFFIXED_DB=yes."
  seed_env=(
    -e DEPLOYMENT_ENVIRONMENT=staging
    -e "FORECAST_SEED_ALLOWED_DATABASES=$db_name"
  )
fi

seed_args=(--outlet "$outlet" --user "$user" --confirm-database "$db_name")
if [ -n "$through" ]; then
  seed_args+=(--through-day "$through")
fi

log "Menjalankan seed skenario..."
docker compose exec -T "${seed_env[@]}" api \
  node /workspace/apps/api/dist/cli/forecast-scenario-seed.js "${seed_args[@]}"

log "Selesai. Uji endpoint dengan token Owner Mode aktif:"
log "  curl -fsS -H 'Authorization: Bearer <token>' '<BASE_URL>/analytics/forecast?inventoryItemId=<UUID_BAHAN_DARI_OUTPUT>'"
log "  curl -fsS -H 'Authorization: Bearer <token>' '<BASE_URL>/analytics/sales-forecast?limit=3'"
