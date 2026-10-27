#!/usr/bin/env bash
# Verifikasi stack demo sebelum merekam video.
#
# Yang diperiksa:
#   1. service Compose demo berjalan (db, api, ml) dan layanan ML terjangkau dari API
#   2. API sehat dan login Owner + Owner Mode berhasil
#   3. seed 120 hari benar-benar ada: hari transaksi, baris penjualan, katalog
#   4. GET /analytics/forecast mengembalikan 200 dengan evaluation, history, forecast
#   5. GET /analytics/sales-forecast mengembalikan 200 dengan daftar menu
#
# Pemakaian (dari folder compose demo, mis. /opt/hallo-kafein-demo):
#   sudo ./verify-demo-seed.sh
#   ./verify-demo-seed.sh --help
#
# Env opsional:
#   COMPOSE_DIR   folder compose demo     (default: /opt/hallo-kafein-demo)
#   API_BASE      alamat API dari host    (default: http://127.0.0.1:3002)
#   OWNER_EMAIL / OWNER_PASSWORD / OWNER_PIN  dilewati bila sudah di-set,
#                 supaya bisa dijalankan non-interaktif
#
# Skrip tidak menampilkan password, PIN, atau token. Keluar dengan kode 1 bila
# ada pemeriksaan yang gagal, sehingga bisa dipakai sebagai gerbang sebelum rekaman.

set -euo pipefail

COMPOSE_DIR="${COMPOSE_DIR:-/opt/hallo-kafein-demo}"
API_BASE="${API_BASE:-http://127.0.0.1:3002}"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

PASS=0
FAIL=0

usage() {
  sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'
}

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  usage
  exit 0
fi

ok() {
  PASS=$((PASS + 1))
  printf '  OK   %s\n' "$1"
}

bad() {
  FAIL=$((FAIL + 1))
  printf '  GAGAL %s\n' "$1"
}

section() {
  printf '\n%s\n' "$1"
}

if [[ ! -f "$COMPOSE_DIR/compose.yml" ]]; then
  echo "compose.yml tidak ditemukan di $COMPOSE_DIR. Set COMPOSE_DIR ke folder compose demo." >&2
  exit 1
fi

cd "$COMPOSE_DIR"

COMPOSE=(docker compose)
if ! "${COMPOSE[@]}" ps >/dev/null 2>&1; then
  COMPOSE=(sudo docker compose)
  if ! "${COMPOSE[@]}" ps >/dev/null 2>&1; then
    echo "Tidak bisa menjalankan 'docker compose' di $COMPOSE_DIR (perlu sudo?)." >&2
    exit 1
  fi
fi

run_sql() {
  "${COMPOSE[@]}" exec -T db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -tAc "$1"' _ "$1" 2>/dev/null | tr -d '[:space:]'
}

check_equal() {
  local label="$1" actual="$2" expected="$3"
  if [[ "$actual" == "$expected" ]]; then
    ok "$label ($actual)"
  else
    bad "$label (dapat '$actual', harusnya '$expected')"
  fi
}

check_at_least() {
  local label="$1" actual="$2" minimum="$3"
  if [[ "$actual" =~ ^[0-9]+$ ]] && ((actual >= minimum)); then
    ok "$label ($actual >= $minimum)"
  else
    bad "$label (dapat '${actual:-kosong}', minimal $minimum)"
  fi
}

http_status() {
  local url="$1" out="$2"
  shift 2
  curl -sS -o "$out" -w '%{http_code}' "$url" "$@" || echo '000'
}

section '1. Service dan layanan ML'

RUNNING="$("${COMPOSE[@]}" ps --services --status running 2>/dev/null | sort | tr '\n' ' ')"
for service in db api ml; do
  if [[ " $RUNNING " == *" $service "* ]]; then
    ok "service $service berjalan"
  else
    bad "service $service tidak berjalan (docker compose ps)"
  fi
done

ML_PROBE="$("${COMPOSE[@]}" exec -T api node -e "const u=process.env.ML_FORECAST_URL||'http://127.0.0.1:8001';fetch(u+'/evaluate',{method:'POST',headers:{'content-type':'application/json'},body:'{}'}).then(r=>console.log('HTTP',r.status)).catch(e=>console.log('UNREACHABLE'))" 2>/dev/null | tr -d '\r')"
if [[ "$ML_PROBE" == 'HTTP 400' ]]; then
  ok 'ML terjangkau dari container API (HTTP 400 pada body uji)'
else
  bad "ML tidak terjangkau dari API (dapat '${ML_PROBE:-kosong}')"
fi

section '2. Login Owner dan Owner Mode'

HEALTH_STATUS="$(http_status "$API_BASE/api/v1/health" "$TMP_DIR/health.json")"
check_equal 'GET /health' "$HEALTH_STATUS" '200'
if grep -q '"status":"ok"' "$TMP_DIR/health.json"; then
  ok 'health body status=ok'
else
  bad 'health body tidak memuat status=ok'
fi

if [[ -z "${OWNER_EMAIL:-}" ]]; then read -rp 'Email Owner demo : ' OWNER_EMAIL; fi
if [[ -z "${OWNER_PASSWORD:-}" ]]; then read -rsp 'Password Owner   : ' OWNER_PASSWORD; echo; fi
if [[ -z "${OWNER_PIN:-}" ]]; then read -rsp 'PIN Owner        : ' OWNER_PIN; echo; fi

LOGIN_STATUS="$(http_status "$API_BASE/api/v1/auth/login" "$TMP_DIR/login.json" \
  -X POST -H 'content-type: application/json' \
  -d "{\"email\":\"$OWNER_EMAIL\",\"password\":\"$OWNER_PASSWORD\"}")"
check_equal 'POST /auth/login' "$LOGIN_STATUS" '200'

TOKEN="$(grep -o '"accessToken":"[^"]*"' "$TMP_DIR/login.json" 2>/dev/null | tail -1 | cut -d'"' -f4 || true)"
if [[ ${#TOKEN} -ge 20 ]]; then
  ok 'accessToken diterima'
else
  bad 'accessToken tidak ditemukan pada respons login'
fi

if [[ -n "$TOKEN" ]]; then
  UNLOCK_STATUS="$(http_status "$API_BASE/api/v1/auth/owner-mode/unlock" "$TMP_DIR/unlock.json" \
    -X POST -H "authorization: Bearer $TOKEN" -H 'content-type: application/json' \
    -d "{\"pin\":\"$OWNER_PIN\"}")"
  check_equal 'POST /auth/owner-mode/unlock' "$UNLOCK_STATUS" '200'
  if grep -q '"role":"OWNER"' "$TMP_DIR/unlock.json"; then
    ok 'sesi berada di Owner Mode'
  else
    bad 'sesi tidak berada di Owner Mode'
  fi
fi

section '3. Seed 120 hari di database demo'

check_at_least 'bahan inventaris' "$(run_sql 'select count(*) from inventory_items;')" 5
check_at_least 'menu aktif' "$(run_sql "select count(*) from menu_items where status = 'ACTIVE';")" 5
check_at_least 'resep' "$(run_sql 'select count(*) from inventory_recipes;')" 5

DAYS="$(run_sql 'select count(distinct local_day) from orders;')"
check_at_least 'hari transaksi berbeda' "$DAYS" 100
if [[ "$DAYS" =~ ^[0-9]+$ ]] && ((DAYS > 121)); then
  bad "hari transaksi melebihi 121 (dapat $DAYS) — seed mungkin dijalankan beberapa kali"
fi

check_at_least 'order' "$(run_sql 'select count(*) from orders;')" 1000
check_at_least 'baris penjualan warehouse' "$(run_sql 'select count(*) from analytics.fact_sale_line;')" 1000
check_at_least 'gerakan stok warehouse' "$(run_sql 'select count(*) from analytics.fact_stock_movement;')" 1000

ITEM_ID="$(run_sql "select inventory_item_id from analytics.fact_stock_movement where kind = 'SALE_CONSUMPTION' group by 1 order by count(*) desc limit 1;")"
if [[ "$ITEM_ID" =~ ^[0-9a-f-]{36}$ ]]; then
  ok "bahan untuk forecast dipilih ($ITEM_ID)"
else
  bad "tidak ada bahan dengan konsumsi tercatat di warehouse (dapat '${ITEM_ID:-kosong}')"
fi

section '4. Endpoint forecast bahan'

if [[ -n "$TOKEN" && -n "$ITEM_ID" ]]; then
  FORECAST_STATUS="$(http_status "$API_BASE/api/v1/analytics/forecast?inventoryItemId=$ITEM_ID" "$TMP_DIR/forecast.json" \
    -H "authorization: Bearer $TOKEN")"
  check_equal 'GET /analytics/forecast' "$FORECAST_STATUS" '200'

  for key in '"evaluation"' '"randomForest"' '"movingAverage7"' '"movingAverage28"' '"history"' '"forecast"' '"insights"'; do
    if grep -q "$key" "$TMP_DIR/forecast.json"; then
      ok "respons memuat $key"
    else
      bad "respons tidak memuat $key"
    fi
  done

  if grep -q '"horizonDays":14' "$TMP_DIR/forecast.json"; then
    ok 'horizon prediksi 14 hari'
  else
    bad 'horizon prediksi bukan 14 hari'
  fi

  HISTORY_DAYS="$(grep -o '"history":{"days":\[[^]]*\]' "$TMP_DIR/forecast.json" | grep -o '"[0-9]\{4\}-[0-9]\{2\}-[0-9]\{2\}"' | wc -l | tr -d ' ')"
  check_at_least 'hari riwayat pada respons forecast' "$HISTORY_DAYS" 100
else
  bad 'forecast bahan dilewati karena token atau ID bahan tidak tersedia'
fi

section '5. Endpoint forecast penjualan menu'

if [[ -n "$TOKEN" ]]; then
  SALES_STATUS="$(http_status "$API_BASE/api/v1/analytics/sales-forecast?limit=3" "$TMP_DIR/sales.json" \
    -H "authorization: Bearer $TOKEN")"
  check_equal 'GET /analytics/sales-forecast' "$SALES_STATUS" '200'
  if grep -q '"menus":\[{' "$TMP_DIR/sales.json"; then
    ok 'respons memuat minimal satu menu terprediksi'
  else
    bad 'respons tidak memuat menu terprediksi'
  fi
  if grep -q '"skipped"\[' "$TMP_DIR/sales.json" || grep -q '"skipped":\[\]' "$TMP_DIR/sales.json"; then
    ok 'respons memuat daftar skipped'
  else
    bad 'respons tidak memuat daftar skipped'
  fi
else
  bad 'forecast penjualan dilewati karena token tidak tersedia'
fi

section 'Ringkasan'
printf '  Lulus: %d\n  Gagal: %d\n' "$PASS" "$FAIL"

if ((FAIL > 0)); then
  echo '  Belum siap direkam. Perbaiki pemeriksaan yang GAGAL di atas.' >&2
  exit 1
fi

echo '  Data demo siap direkam.'
