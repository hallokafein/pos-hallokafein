# Mesin Prediksi Hallo.Kafein — Referensi Lengkap (Kode + Rumus)

Dokumen ini menjelaskan **seluruh** fitur prediksi di Hallo.Kafein sebagaimana kode yang berjalan pada commit `2549e25` (13 November 2026): dari transaksi kasir, ke warehouse analitik, ke model Random Forest, sampai angka yang dilihat Owner di tab Laporan.

Dokumen pendamping:

| Dokumen | Isi |
| --- | --- |
| **`prediction-engine-lengkap.md`** (ini) | Semua kode sumber, rumus, kontrak HTTP, dan contoh hitung |
| [`prediction-engine.md`](./prediction-engine.md) | Ringkasan konsep dan rumus tanpa kutipan kode |
| [`forecasting-implementation-plan.md`](./forecasting-implementation-plan.md) | Rencana awal dan metodologi |

Semua potongan kode di bawah adalah **kutipan asli** dari repo. Bagian yang dipangkas ditandai `// …` atau `# …`. Setiap kutipan menyebutkan file asalnya.

---

## 0. Ringkasan dalam satu halaman

Ada tiga keluaran berbeda. Ketiganya **advisory**: tidak membuat purchase order, tidak mengubah stok, tidak mengklaim permintaan pelanggan yang sebenarnya.

| Keluaran | Mesin | Sumber angka | Endpoint |
| --- | --- | --- | --- |
| Pemakaian bahan 14 hari ke depan | Random Forest + baseline MA | `stock_movements` `SALE_CONSUMPTION` → warehouse | `GET /analytics/forecast` |
| Unit menu terjual 14 hari ke depan | Random Forest + baseline MA (model sama, target beda) | `analytics.fact_sale_line` | `GET /analytics/sales-forecast` |
| Saran restock | Aturan tetap, **tanpa ML** | stok saat ini + pemakaian 28 hari | `GET /analytics/restock-suggestions` |

Rumus inti:

```
Target bahan:   y_d = −Σ quantity_delta(SALE_CONSUMPTION pada local_day = d)
Target menu:    u_d = Σ quantity(order tanpa VOID pada local_day = d)
Deret padat:    hari tanpa baris = 0 (bukan data hilang)

Fitur:          X_t = [weekday_t, y_(t−1), mean7_t, mean28_t],   t ≥ 28
Model:          ŷ_t = max(0, mean dari 200 pohon regresi)
Baseline:       MA_w(t) = (1/w) · Σ_(i=t−w..t−1) y_i,           w ∈ {7, 28}

Forecast:       rekursif 14 langkah, model dilatih sekali
Validasi:       walk-forward K = 3 fold × H = 14 hari
Metrik:         MAE, RMSE, MAPE (hari aktual 0 dilewati)

Anomali:        |y_t − mean_28| ≥ max(1, 2σ), minimal 14 hari aktif
Proyeksi stok:  coverDays = available / mean(forecast 14)
Restock:        URGENT bila coverDays < 7; REORDER bila available ≤ reorderLevel
Saran beli:     max(0, rata_harian × 30 − available)
```

---

## 1. Peta alur data

```
  POS (Flutter)
     │  POST /orders
     ▼
  public.orders, public.order_lines
  public.stock_movements            ← resep memotong stok (kind='SALE_CONSUMPTION')
  public.order_financial_events     ← VOID / REFUND
     │
     │  npm run analytics:etl  (idempoten, per outlet, watermark)
     ▼
  schema analytics
     ├─ fact_sale_line            (satu baris per order line, local_day outlet)
     ├─ fact_financial_event      (VOID / REFUND)
     ├─ fact_stock_movement       (ledger stok, local_day outlet)
     ├─ dim_inventory_item        (snapshot bahan)
     ├─ etl_watermark             (high-water mark per job+outlet)
     └─ view: v_stock_consumption_daily, v_sales_daily, v_menu_monthly, v_refund_daily
     │
     ▼
  API NestJS (apps/api/src/analytics)
     ├─ analytics.service.ts        → baca view, hasilkan deret sparse
     ├─ forecast.service.ts         → deret bahan 120 hari + insight + stok
     ├─ sales-forecast.service.ts   → deret unit menu 120 hari, pilih top menu
     ├─ restock.service.ts          → aturan restock + item-usage
     ├─ forecast-baseline.ts        → padding deret, MA, evaluasi MA
     └─ forecast-client.ts          → satu jalur HTTP ke layanan Python
     │  POST /evaluate  {"days": [...], "quantities": [...]}
     ▼
  Layanan Python (apps/ml-forecast/forecast_rf.py)
     └─ RandomForestRegressor(200 pohon) + MA-7/MA-28 + walk-forward + metrik
     │
     ▼
  Mobile (apps/mobile/lib/features/pos)
     ├─ pos_api_client.dart      → fetchForecast / fetchSalesForecast / fetchItemUsage / fetchRestockSuggestions
     ├─ queue_history_screen.dart→ kartu prediksi (dimuat atas permintaan)
     └─ forecast_chart.dart      → grafik aktual + RF putus-putus + MA-7 + MA-28
```

Versi gambar: [`diagrams/prediction-engine-hallo-kafein.drawio`](../../../diagrams/prediction-engine-hallo-kafein.drawio) — lima lajur (sumber data, warehouse/ETL, API NestJS, layanan Python, kontrak HTTP & konsumen) dengan panah alur dan konstanta kunci di bagian bawah.

Catatan penting: **tidak ada pemanggilan ML saat kasir melayani transaksi**. Semua endpoint prediksi di balik `AuthGuard` + `OwnerGuard`, dan pelatihan ulang terjadi di memori layanan Python pada setiap permintaan.

---

## 2. Lapisan warehouse

### 2.1 Tabel fakta dan dimensi

`apps/api/prisma/migrations/20261021100000_bi_analytics_warehouse/migration.sql`:

```sql
CREATE SCHEMA IF NOT EXISTS analytics;

-- Per-outlet high-water mark for incremental ETL runs.
CREATE TABLE analytics.etl_watermark (
    job_name        TEXT        NOT NULL,
    outlet_id       UUID        NOT NULL REFERENCES outlets (id) ON DELETE RESTRICT,
    loaded_through  TIMESTAMPTZ NOT NULL,
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (job_name, outlet_id)
);

-- Dimension: inventory item snapshot, refreshed on every run.
CREATE TABLE analytics.dim_inventory_item (
    outlet_id          UUID        NOT NULL REFERENCES outlets (id) ON DELETE RESTRICT,
    inventory_item_id  UUID        NOT NULL,
    code               TEXT        NOT NULL,
    name               TEXT        NOT NULL,
    category           TEXT,
    base_unit          TEXT        NOT NULL,
    is_active          BOOLEAN     NOT NULL,
    refreshed_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (outlet_id, inventory_item_id)
);

-- Fact: one row per accepted order line. Upserted by order_line_id, so re-running is safe.
CREATE TABLE analytics.fact_sale_line (
    order_line_id   UUID        PRIMARY KEY,
    outlet_id       UUID        NOT NULL REFERENCES outlets (id) ON DELETE RESTRICT,
    order_id        UUID        NOT NULL,
    local_day       DATE        NOT NULL,
    local_hour      SMALLINT    NOT NULL,
    product_id      TEXT        NOT NULL,
    product_name    TEXT        NOT NULL,
    category        TEXT        NOT NULL,
    payment_method  TEXT        NOT NULL,
    quantity        INTEGER     NOT NULL,
    gross_amount    BIGINT      NOT NULL,
    discount_amount BIGINT      NOT NULL,
    hpp_amount      BIGINT,
    loaded_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Fact: inventory ledger movements, with the local day in the outlet timezone.
CREATE TABLE analytics.fact_stock_movement (
    movement_id       UUID          PRIMARY KEY,
    outlet_id         UUID          NOT NULL REFERENCES outlets (id) ON DELETE RESTRICT,
    inventory_item_id UUID          NOT NULL,
    kind              TEXT          NOT NULL,
    quantity_delta    NUMERIC(14,3) NOT NULL,
    value_delta       NUMERIC(14,2) NOT NULL,
    local_day         DATE          NOT NULL,
    created_at        TIMESTAMPTZ   NOT NULL,
    loaded_at         TIMESTAMPTZ   NOT NULL DEFAULT now()
);
```

### 2.2 View yang dibaca model

```sql
-- Target pemakaian bahan. Tanda dibalik: movement negatif → pemakaian positif.
CREATE VIEW analytics.v_stock_consumption_daily AS
SELECT
    m.outlet_id,
    m.local_day,
    m.inventory_item_id,
    d.code          AS item_code,
    d.name          AS item_name,
    d.base_unit     AS base_unit,
    -SUM(m.quantity_delta) AS consumed_quantity,
    -SUM(m.value_delta)    AS consumed_value
FROM analytics.fact_stock_movement m
LEFT JOIN analytics.dim_inventory_item d
       ON d.outlet_id = m.outlet_id AND d.inventory_item_id = m.inventory_item_id
WHERE m.kind = 'SALE_CONSUMPTION'
GROUP BY m.outlet_id, m.local_day, m.inventory_item_id, d.code, d.name, d.base_unit;
```

Artinya:

```
y(outlet, item, hari) = −Σ quantity_delta
                        untuk kind = 'SALE_CONSUMPTION'
                        pada outlet, item, dan local_day tersebut
```

`v_sales_daily` dan `v_menu_monthly` sama-sama mengecualikan order yang punya event `VOID`:

```sql
WHERE NOT EXISTS (
    SELECT 1
    FROM analytics.fact_financial_event e
    WHERE e.outlet_id = f.outlet_id
      AND e.order_id = f.order_id
      AND e.event_type = 'VOID'
)
```

Refund **tidak** menghapus baris penjualan: barang tetap keluar dari dapur, jadi tetap dihitung sebagai pemakaian dan unit.

---

## 3. ETL: dari transaksi ke warehouse

`apps/api/src/analytics/analytics-etl.ts`

### 3.1 Konstanta

```ts
export const SALES_WAREHOUSE_JOB = 'sales_warehouse';

// Re-read this much history before the watermark so orders committed late
// (after a previous run passed their created_at) are still picked up.
export const ETL_LOOKBACK_MS = 2 * 24 * 60 * 60 * 1000; // 2 hari
```

### 3.2 Rentang inkremental

```ts
const watermark = await loadedThroughFor(tx, outletId);
const from = watermark
  ? new Date(watermark.getTime() - ETL_LOOKBACK_MS)
  : EPOCH;
```

- Run pertama: dari epoch (seluruh riwayat).
- Run berikutnya: dari `loaded_through − 2 hari`, sehingga order yang commit terlambat tetap ikut.
- Idempoten: setiap insert memakai `ON CONFLICT … DO UPDATE`, jadi aman diulang.

### 3.3 Pemetaan waktu lokal

```sql
INSERT INTO analytics.fact_stock_movement (
  movement_id, outlet_id, inventory_item_id, kind, quantity_delta,
  value_delta, local_day, created_at
)
SELECT
  sm.id, sm.outlet_id, sm.inventory_item_id, sm.kind::text,
  sm.quantity_delta, sm.value_delta,
  (sm.created_at AT TIME ZONE ou.timezone)::date,   -- ← hari lokal outlet
  sm.created_at
FROM stock_movements sm
JOIN outlets ou ON ou.id = sm.outlet_id
WHERE sm.outlet_id = ${outletId}::uuid
  AND sm.created_at >= ${fromParam}::timestamptz
  AND sm.created_at <  ${toParam}::timestamptz
ON CONFLICT (movement_id) DO UPDATE SET …;
```

Timestamp di-bind sebagai string ISO eksplisit lalu di-cast `::timestamptz`, bukan objek `Date`, supaya tidak bergeser oleh timezone server (komentar kode menyebut ini pernah membuat watermark salah).

### 3.4 Watermark

```sql
INSERT INTO analytics.etl_watermark (job_name, outlet_id, loaded_through, updated_at)
VALUES (${SALES_WAREHOUSE_JOB}, ${outletId}::uuid, ${toParam}::timestamptz, now())
ON CONFLICT (job_name, outlet_id) DO UPDATE SET
  loaded_through = EXCLUDED.loaded_through,
  updated_at = now();
```

Karena itu `GET /analytics/freshness` bisa melaporkan `loadedThrough` dan `lastRunAt`:

```ts
const rows = await this.prisma.$queryRaw<{ loaded_through: Date; updated_at: Date }[]>`
  SELECT loaded_through, updated_at
  FROM analytics.etl_watermark
  WHERE job_name = ${SALES_WAREHOUSE_JOB} AND outlet_id = ${outletId}::uuid`;
return {
  job: SALES_WAREHOUSE_JOB,
  loadedThrough: row?.loaded_through.toISOString() ?? null,
  lastRunAt: row?.updated_at.toISOString() ?? null,
};
```

Jika warehouse belum dimuat sampai kemarin, forecast otomatis memakai data lebih pendek — cek freshness sebelum menyalahkan model.

---

## 4. Deret sparse → deret padat

View hanya menyimpan hari yang punya angka. Model butuh tanggal kontigu, karena **hari sepi adalah nol nyata**, bukan data hilang.

`apps/api/src/analytics/forecast-baseline.ts`

```ts
export function toDailySeries(
  rows: { day: string; quantity: number }[],
  fromDay: string,
  toDay: string,
): number[] {
  const byDay = new Map<string, number>();
  for (const row of rows) {
    byDay.set(row.day, (byDay.get(row.day) ?? 0) + row.quantity);
  }
  return isoDaysBetween(fromDay, toDay).map((day) => byDay.get(day) ?? 0);
}

export function isoDaysBetween(fromDay: string, toDay: string): string[] {
  const days: string[] = [];
  const cursor = new Date(`${fromDay}T00:00:00Z`);
  const end = new Date(`${toDay}T00:00:00Z`);
  while (cursor <= end) {
    days.push(cursor.toISOString().slice(0, 10));
    cursor.setUTCDate(cursor.getUTCDate() + 1);
  }
  return days;
}
```

Aritmetika memakai `Date.UTC`, jadi tidak bergeser oleh DST di mesin mana pun.

---

## 5. Kalender, timezone, dan jendela 120 hari

`apps/api/src/analytics/local-day.ts`

```ts
export const DEFAULT_OUTLET_TIMEZONE = 'Asia/Jakarta';

export function resolveTimeZone(timeZone: string | null | undefined): string {
  return timeZone && isValidTimeZone(timeZone)
    ? timeZone
    : DEFAULT_OUTLET_TIMEZONE;
}

/** Tanggal kalender (YYYY-MM-DD) dari sebuah instan pada timezone tertentu. */
export function localIsoDay(instant: Date, timeZone: string): string { … }

/** Instan UTC saat hari `isoDay` dimulai (00:00) di timezone tersebut. */
export function zonedDayStart(isoDay: string, timeZone: string): Date { … }

/** Geser tanggal ISO sejumlah hari tanpa terpengaruh timezone. */
export function addIsoDays(isoDay: string, days: number): string {
  const date = new Date(`${isoDay}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() + days);
  return date.toISOString().slice(0, 10);
}
```

`zonedDayStart` memakai dua iterasi offset agar tetap benar saat dinding jam bergeser (DST):

```ts
const utcMidnight = Date.UTC(year, month - 1, day);
let guess = utcMidnight;
for (let attempt = 0; attempt < 2; attempt += 1) {
  guess = utcMidnight - zoneOffsetMs(new Date(guess), zone);
}
return new Date(guess);
```

### Jendela waktu forecast

`apps/api/src/analytics/forecast.service.ts`

```ts
export const FORECAST_HISTORY_DAYS = 120;
export const FORECAST_PATTERN_DAYS = 28;

const timeZone = resolveTimeZone(outlet?.timezone);
// Hari berjalan belum lengkap: riwayat berakhir di hari lokal terakhir yang
// utuh supaya model tidak belajar dari pemakaian setengah hari.
const historyEnd = addIsoDays(localIsoDay(now, timeZone), -1);
const range: AnalyticsRange = {
  from: addIsoDays(historyEnd, -(FORECAST_HISTORY_DAYS - 1)),
  to: historyEnd,
};
```

| Aturan | Nilai | Alasan |
| --- | --- | --- |
| Panjang riwayat | 120 hari kalender | Cukup untuk 3 fold evaluasi + fitur 28 hari |
| Akhir riwayat | kemarin, waktu lokal outlet | Hari berjalan belum lengkap |
| Awal forecast | hari ini (lokal) | Riwayat berakhir kemarin |
| Horizon | 14 hari, tetap | Belum dapat dikonfigurasi klien |
| Timezone | `outlets.timezone`, fallback `Asia/Jakarta` | Sama dengan `local_day` di warehouse |

---

## 6. Fitur dan matriks pelatihan

`apps/ml-forecast/forecast_rf.py`

```python
LONG_WINDOW = 28
SHORT_WINDOW = 7
DEFAULT_HORIZON = 14
DEFAULT_FOLDS = 3
RANDOM_STATE = 42

def features_for(days: list[str], quantities: list[float], t: int) -> list[float]:
    """Fitur untuk hari t. Hanya membaca quantities[:t]; t harus >= LONG_WINDOW."""
    if t < LONG_WINDOW:
        raise ValueError(f"t harus >= {LONG_WINDOW} agar fitur lengkap")
    history = quantities[:t]
    weekday = date.fromisoformat(days[t]).weekday()
    return [
        float(weekday),          # 0 = Senin … 6 = Minggu
        history[-1],             # lag1
        _mean(history[-SHORT_WINDOW:]),   # mean7
        _mean(history[-LONG_WINDOW:]),    # mean28
    ]
```

| Fitur | Simbol | Rumus |
| --- | --- | --- |
| Hari dalam minggu | `weekday_t` | `date(t).weekday()` — ordinal, bukan one-hot |
| Pemakaian kemarin | `lag1_t` | `y_(t−1)` |
| Rata-rata 7 hari | `mean7_t` | `(1/7) Σ_(i=1..7) y_(t−i)` |
| Rata-rata 28 hari | `mean28_t` | `(1/28) Σ_(i=1..28) y_(t−i)` |

Matriks desain untuk deret `y_0 … y_(N−1)`:

```
X_t = [weekday_t, lag1_t, mean7_t, mean28_t]     t = 28 … N−1
Y_t = y_t
dimensi X = (N − 28) × 4
```

Riwayat 120 hari → **92 baris × 4 kolom**. Baris pertama (`t = 28`) memakai 28 hari sejarah untuk `mean28`.

Contoh dengan `y_0..y_29 = 1..30`:

| Target | `weekday` | `lag1` | `mean7` | `mean28` | `Y` |
| --- | ---: | ---: | ---: | ---: | ---: |
| `t=28` | 3 (Kamis) | 28 | 25 | 14,5 | 29 |
| `t=29` | 4 (Jumat) | 29 | 26 | 15,5 | 30 |

### Aturan anti-kebocoran

- `features_for` hanya membaca `quantities[:t]`; ada tes yang mengubah nilai `t..N` menjadi 999 dan memastikan fitur tidak berubah (`test_features_ignore_target_and_future_values`).
- Evaluasi memakai aktual sebelum hari uji; forecast masa depan memakai prediksi sendiri secara rekursif.
- Setiap fold hanya dilatih dengan baris target yang mendahului jendela uji.

Pada sisi TypeScript, indeks hari dibuat identik dengan Python:

```ts
/** Senin = 0 sampai Minggu = 6, sama seperti fitur `weekday` di layanan Python. */
const weekdayIndex = (day: string) =>
  (new Date(`${day}T00:00:00Z`).getUTCDay() + 6) % 7;
```

---

## 7. Model Random Forest

```python
model = RandomForestRegressor(
    n_estimators=200,
    min_samples_leaf=2,
    random_state=RANDOM_STATE,   # 42
)
```

Prediksi:

```
ŷ_RF(x) = (1/200) · Σ_(b=1..200) T_b(x)
```

`T_b(x)` = rata-rata target pelatihan pada leaf yang dicapai `x` di pohon ke-`b`.

| Parameter | Arti |
| --- | --- |
| `n_estimators=200` | 200 pohon; stabil untuk data ratusan baris |
| `min_samples_leaf=2` | Tiap leaf minimal 2 sampel; mencegah menghafal satu hari |
| `random_state=42` | Hasil dapat direproduksi |

Tidak ada hyperparameter tuning. Ini konfigurasi tetap, bukan hasil pencarian.

### 7.1 Forecast 14 hari rekursif

```python
rf_history = list(quantities)
ma7_history = list(quantities)
ma28_history = list(quantities)
forecast_days: list[str] = []
…
for step in range(horizon):
    target_day = (last_day + timedelta(days=step + 1)).isoformat()
    target_days = days + forecast_days + [target_day]
    rf_value = max(
        0.0,
        float(model.predict([features_for(target_days, rf_history, len(rf_history))])[0]),
    )
    ma7_value = _mean(ma7_history[-SHORT_WINDOW:])
    ma28_value = _mean(ma28_history[-LONG_WINDOW:])
    forecast_days.append(target_day)
    rf_predictions.append(rf_value)
    ma7_predictions.append(ma7_value)
    ma28_predictions.append(ma28_value)
    rf_history.append(rf_value)
    ma7_history.append(ma7_value)
    ma28_history.append(ma28_value)
```

Rumusnya, untuk langkah `h = 1..14` dengan deret diperluas `z`:

```
z_t = y_t        untuk t di masa lalu
z_t = ŷ_t        untuk t di masa depan

x_t    = [weekday_t, z_(t−1), (1/7) Σ_(j=t−7..t−1) z_j, (1/28) Σ_(j=t−28..t−1) z_j]
ŷ_RF_t = max(0, (1/200) Σ_b T_b(x_t))
```

Tiga hal yang harus dipahami:

1. Model **tidak** dilatih ulang per langkah horizon.
2. `max(0, …)` diterapkan karena pemakaian fisik tidak mungkin negatif.
3. Error terakumulasi: kesalahan hari ke-1 menjadi input hari ke-2.

---

## 8. Baseline pembanding

```
MA_w(t) = (1/w) · Σ_(i=t−w..t−1) y_i        w ∈ {7, 28}
```

Baseline wajib ada supaya Random Forest bisa dinilai jujur.

Di layanan Python, baseline untuk evaluasi memakai aktual sebelum hari uji:

```python
for t in range(test_start, test_start + horizon):
    feats = features_for(days, quantities, t)
    rf_preds.append(float(model.predict([feats])[0]))
    ma7_preds.append(feats[2])    # mean7 dari aktual sebelum t
    ma28_preds.append(feats[3])   # mean28 dari aktual sebelum t
    actuals.append(quantities[t])
```

Untuk forecast masa depan, masing-masing baseline memasukkan **prediksinya sendiri** (`ma7_history`, `ma28_history`), bukan prediksi Random Forest.

Di TypeScript ada helper yang sama untuk pemakaian lain:

```ts
export function movingAverageForecast(history: number[], window: number): number | null {
  if (!Number.isInteger(window) || window < 1) {
    throw new Error('window harus bilangan bulat >= 1');
  }
  if (history.length === 0) return null;
  const recent = history.slice(-window);
  return recent.reduce((sum, value) => sum + value, 0) / recent.length;
}

export function evaluateMovingAverage(series: number[], window: number): BaselineEvaluation {
  …
  for (let t = window; t < series.length; t++) {
    const forecast = movingAverageForecast(series.slice(0, t), window);
    if (forecast === null) continue;
    const actual = series[t];
    const error = Math.abs(actual - forecast);
    absoluteErrorSum += error;
    forecastedDays++;
    if (actual !== 0) {
      percentageErrorSum += (error / Math.abs(actual)) * 100;
      mapeDays++;
    }
  }
  return {
    forecastedDays,
    mae: forecastedDays === 0 ? 0 : absoluteErrorSum / forecastedDays,
    mape: mapeDays === 0 ? null : percentageErrorSum / mapeDays,
    mapeSkippedDays: forecastedDays - mapeDays,
  };
}
```

Catatan implementasi: metrik baseline yang dikembalikan endpoint prediksi bahan dihitung oleh **layanan Python** pada tanggal uji yang sama dengan Random Forest. `evaluateMovingAverage` di TypeScript adalah jalur paralel, dipakai untuk perbandingan/uji, dan punya rumus yang sama.

---

## 9. Validasi walk-forward

Pembagian acak tidak dipakai karena membocorkan masa depan.

```python
n = len(quantities)
# Fold pertama butuh minimal satu baris latih (t dari LONG_WINDOW).
needed = LONG_WINDOW + 1 + folds * horizon        # 28 + 1 + 3×14 = 71
if n < needed:
    raise ValueError(f"Data kurang: butuh minimal {needed} hari, ada {n}")

for k in range(folds):
    test_start = n - (folds - k) * horizon
    x_train = [features_for(days, quantities, t) for t in range(LONG_WINDOW, test_start)]
    y_train = [quantities[t] for t in range(LONG_WINDOW, test_start)]
    model = RandomForestRegressor(n_estimators=200, min_samples_leaf=2, random_state=42)
    model.fit(x_train, y_train)
    …
```

Rumus:

```
test_start_k = N − (K − k) × H
jendela uji   = [test_start_k, test_start_k + H)
data latih    = baris target t = 28 … test_start_k − 1
```

Untuk `N = 120`, `K = 3`, `H = 14`:

| Fold | Indeks hari uji | Baris latih | Ukuran `X` |
| --- | --- | ---: | ---: |
| 1 | 78–91 | 28–77 | 50 × 4 |
| 2 | 92–105 | 28–91 | 64 × 4 |
| 3 | 106–119 | 28–105 | 78 × 4 |

Total 42 prediksi uji; ketiga model dinilai pada 42 tanggal yang sama.

### Syarat data minimum layanan Python

| Kebutuhan | Titik kalender | Rumus |
| --- | ---: | --- |
| Forecast 14 hari | 29 | `28 + 1` |
| Evaluasi 3 fold | 71 | `28 + 1 + 3×14` |

API selalu mengirim 120 titik kalender yang sudah dipadatkan.

### Yang sebenarnya diukur

Evaluasi bersifat **rolling one-step-ahead**: setiap hari uji memakai aktual hari-hari sebelumnya yang sudah diketahui. Ini **bukan** simulasi 14 hari tanpa aktual baru. Forecast 14 hari yang rekursif hampir selalu lebih tidak pasti daripada angka evaluasi.

---

## 10. Metrik

```python
def _metrics(actuals: list[float], predictions: list[float]) -> dict:
    n = len(actuals)
    abs_errors = [abs(a - p) for a, p in zip(actuals, predictions)]
    sq_errors = [(a - p) ** 2 for a, p in zip(actuals, predictions)]
    pct = [
        abs(a - p) / abs(a) * 100 for a, p in zip(actuals, predictions) if a != 0
    ]
    mean_actual = sum(actuals) / n
    total_variance = sum((a - mean_actual) ** 2 for a in actuals)
    # R2 tidak terdefinisi bila seluruh aktual bernilai sama (SS_tot = 0).
    r2 = None if total_variance == 0 else 1 - sum(sq_errors) / total_variance
    return {
        "mae": sum(abs_errors) / n,
        "rmse": math.sqrt(sum(sq_errors) / n),
        "mape": sum(pct) / len(pct) if pct else None,
        "r2": r2,
        "mapeSkippedDays": n - len(pct),
        "forecastedDays": n,
    }
```

```
MAE  = (1/n) · Σ |y_i − ŷ_i|
RMSE = sqrt( (1/n) · Σ (y_i − ŷ_i)² )
MAPE = (100/m) · Σ_(i: y_i ≠ 0) |y_i − ŷ_i| / |y_i|
R²   = 1 − Σ (y_i − ŷ_i)² / Σ (y_i − ȳ)²
```

- `MAE`, `RMSE`: satuan per hari (unit dasar bahan atau unit menu).
- `MAPE`: persen; `m` = jumlah hari dengan aktual ≠ 0.
- Hari aktual nol dilewati dari MAPE; jumlahnya di `mapeSkippedDays`.
- `m = 0` → `mape = null`.
- `R²`: tanpa satuan, dihitung dari 42 prediksi uji gabungan seluruh fold; `1` = sempurna, `0` = setara menebak rata-rata, negatif = lebih buruk dari rata-rata. `ȳ` = rata-rata aktual hari uji. Jika semua aktual identik, `R² = null`.

Contoh: aktual `[0, 10, 20]`, prediksi `[2, 8, 25]`.

```
MAE  = (2 + 2 + 5) / 3 = 3
RMSE = sqrt((4 + 4 + 25) / 3) = sqrt(11) ≈ 3,317
MAPE = ((10−8)/10 + (20−25)/20) / 2 × 100 = 22,5 %
R²   = 1 − 33/200 = 0,835  (ȳ = 10, Σ(y_i − ȳ)² = 200, Σ(y_i − ŷ_i)² = 33)
mapeSkippedDays = 1        forecastedDays = 3
```

**Cara membaca:** error lebih kecil lebih baik. MAPE mudah meledak pada volume kecil (aktual 1 unit, prediksi 3 unit = 200 %). Model yang kalah dari baseline adalah temuan yang sah dan harus dilaporkan apa adanya.

---

## 11. Ambang data dan aturan skip

| Aturan | Nilai | Perilaku |
| --- | --- | --- |
| Riwayat bahan minimum | 14 tanggal dengan konsumsi dalam 120 hari | `400` "Data konsumsi belum cukup" |
| Riwayat menu minimum | 14 hari ada penjualan | masuk `skipped`, bukan dipaksa |
| Menu yang diprediksi | `limit` teratas, default **3**, rentang 1–5 | urut unit 28 hari, lalu hari aktif |
| Evaluasi Python | 71 titik kalender | `400` dari layanan |
| Forecast Python | 29 titik kalender | `400` dari layanan |
| Timeout ML | 15 detik | `503` |

```ts
if (rows.length < 14) {
  throw new BadRequestException(
    'Data konsumsi belum cukup: minimal 14 hari dengan pemakaian diperlukan.',
  );
}
```

Perhatikan: `rows` adalah baris **sparse** dari view, jadi 14 berarti 14 hari yang benar-benar ada pemakaian — bukan 14 dari 120 hari kalender.

---

## 12. Forecast pemakaian bahan (`GET /analytics/forecast`)

### 12.1 Alur service

`apps/api/src/analytics/forecast.service.ts`

```ts
async evaluateItem(outletId, inventoryItemId, now = new Date()): Promise<ForecastResponse> {
  const [item, outlet] = await Promise.all([
    this.prisma.inventoryItem.findFirst({
      where: { id: inventoryItemId, outletId },
      select: { baseUnit: true, onHand: true, reservedQuantity: true,
                reorderLevel: true, averageUnitCost: true },
    }),
    this.prisma.outlet.findUnique({ where: { id: outletId }, select: { timezone: true } }),
  ]);
  const timeZone = resolveTimeZone(outlet?.timezone);
  const historyEnd = addIsoDays(localIsoDay(now, timeZone), -1);
  const range = { from: addIsoDays(historyEnd, -(FORECAST_HISTORY_DAYS - 1)), to: historyEnd };
  if (!item) throw new NotFoundException('Bahan tidak ditemukan pada outlet ini.');

  const rows = await this.analytics.getConsumptionSeries(outletId, inventoryItemId, range);
  const days = isoDaysBetween(range.from, range.to);
  const quantities = toDailySeries(rows.map((r) => ({ day: r.day, quantity: r.quantity })),
                                   range.from, range.to);
  if (rows.length < 14) throw new BadRequestException(…);

  const result = await callForecastService({ days, quantities });
  return {
    inventoryItemId, range, historyDays: days.length,
    history: { days, quantities, unit: item.baseUnit },
    evaluation: {
      randomForest: result.randomForest,
      movingAverage7: result.movingAverage7,
      movingAverage28: result.movingAverage28,
      horizonDays: result.horizonDays,
      folds: result.folds,
    },
    forecast: result.forecast,
    insights: {
      ...this.buildPatternInsights(days, quantities),
      stock: this.buildStockInsight(item, result.forecast.randomForest, now, timeZone),
      advisory: 'Estimasi dari forecast pemakaian bahan. Bukan purchase order dan tidak mengubah stok.',
    },
  };
}
```

Query sumber seri:

```ts
async getConsumptionSeries(outletId, inventoryItemId, range) {
  const rows = await this.prisma.$queryRaw<{ day: string; consumed_quantity: number }[]>`
    SELECT to_char(v.local_day, 'YYYY-MM-DD') AS day,
           v.consumed_quantity::float8 AS consumed_quantity
    FROM analytics.v_stock_consumption_daily v
    WHERE v.outlet_id = ${outletId}::uuid
      AND v.inventory_item_id = ${inventoryItemId}::uuid
      AND v.local_day BETWEEN ${range.from}::date AND ${range.to}::date
    ORDER BY v.local_day`;
  return rows.map((row) => ({ day: row.day, quantity: row.consumed_quantity }));
}
```

### 12.2 Bentuk respons

Angka di bawah ilustratif; struktur field sesuai respons nyata.

```jsonc
{
  "inventoryItemId": "…uuid…",
  "range": { "from": "2026-07-16", "to": "2026-11-12" },
  "historyDays": 120,
  "history": { "days": ["2026-07-16", "…"], "quantities": [0, 0, 12.5, "…"], "unit": "GRAM" },
  "evaluation": {
    "randomForest":   { "mae": 4.21, "rmse": 6.87, "mape": 18.4, "r2": 0.78, "mapeSkippedDays": 9, "forecastedDays": 42 },
    "movingAverage7": { "mae": 5.02, "rmse": 7.55, "mape": 22.1, "r2": 0.66, "mapeSkippedDays": 9, "forecastedDays": 42 },
    "movingAverage28":{ "mae": 5.77, "rmse": 8.02, "mape": 25.6, "r2": 0.52, "mapeSkippedDays": 9, "forecastedDays": 42 },
    "horizonDays": 14,
    "folds": 3
  },
  "forecast": {
    "horizonDays": 14,
    "days": ["2026-11-13", "…"],
    "randomForest":    [12.9, 13.4, "…"],
    "movingAverage7":  [12.3, 12.4, "…"],
    "movingAverage28": [11.8, 11.8, "…"]
  },
  "insights": {
    "weekdayPattern": [{ "weekday": "Senin", "average": 11.2, "days": 4 }, "…"],
    "peakWeekday": "Sabtu",
    "quietWeekday": "Selasa",
    "anomalies": [{ "day": "2026-11-05", "actual": 34.0, "expected": 11.6, "direction": "SPIKE" }],
    "stock": {
      "baseUnit": "GRAM",
      "availableQuantity": 480.0,
      "reorderLevel": 500.0,
      "averageDailyForecast": 12.86,
      "coverDays": 37.324,
      "stockoutDay": "2026-12-20",
      "suggestedPurchaseQuantity": 0,
      "estimatedCost": 0,
      "targetCoverDays": 30
    },
    "advisory": "Estimasi dari forecast pemakaian bahan. Bukan purchase order dan tidak mengubah stok."
  }
}
```

`history` dikirim agar klien menggambar aktual dan prediksi dalam satu grafik tanpa panggilan kedua.

---

## 13. Insight turunan (bukan model)

Ketiganya dihitung `forecast.service.ts` dari deret aktual dan stok saat ini.

### 13.1 Pola hari dalam minggu

```ts
const windowStart = Math.max(0, days.length - FORECAST_PATTERN_DAYS); // 28 hari terakhir
const buckets = WEEKDAY_LABELS.map(() => ({ total: 0, days: 0 }));
for (let index = windowStart; index < days.length; index += 1) {
  const bucket = buckets[weekdayIndex(days[index])];
  bucket.total += quantities[index] ?? 0;
  bucket.days += 1;
}
const weekdayPattern = WEEKDAY_LABELS.map((weekday, index) => ({
  weekday,
  average: round3(buckets[index].total / Math.max(1, buckets[index].days)),
  days: buckets[index].days,
}));
const observed = weekdayPattern.filter((e) => e.days > 0 && e.average > 0);
const peak  = observed.reduce((best, e) => (best === null || e.average > best.average ? e : best), null);
const quiet = observed.reduce((best, e) => (best === null || e.average < best.average ? e : best), null);
```

```
rata_rata_d = Σ y pada semua tanggal d dalam 28 hari / jumlah tanggal d itu
peakWeekday  = rata-rata tertinggi di antara hari dengan data dan rata-rata > 0
quietWeekday = rata-rata terendah dengan syarat yang sama
```

Hari tanpa observasi tidak boleh menjadi "paling sepi" secara palsu.

### 13.2 Anomali

```ts
for (let index = FORECAST_PATTERN_DAYS; index < quantities.length; index += 1) {
  const window = quantities.slice(index - FORECAST_PATTERN_DAYS, index);
  if (window.filter((value) => value > 0).length < 14) continue;
  const expected = mean(window);
  if (expected <= 0) continue;
  const actual = quantities[index] ?? 0;
  const deviation = Math.abs(actual - expected);
  const sigma = Math.sqrt(mean(window.map((value) => (value - expected) ** 2)));
  if (deviation < Math.max(1, 2 * sigma)) continue;
  … direction: actual > expected ? 'SPIKE' : 'DROP'
}
return { …, anomalies: anomalies.slice(-ANOMALY_LIMIT).reverse() };  // 5 terbaru, terbaru dulu
```

```
window   = y_(t−28) … y_(t−1)
expected = mean(window)
σ        = sqrt( mean( (y_i − expected)² ) )      # simpangan baku populasi
lolos    = min 14 hari > 0  ∧  expected > 0  ∧  |y_t − expected| ≥ max(1, 2σ)
```

Syarat 14 hari aktif mencegah awal pemakaian bahan baru dianggap lonjakan.

### 13.3 Proyeksi stok

```ts
const availableQuantity = Math.max(0, onHand - reservedQuantity);
const averageDailyForecast = round3(mean(forecast));   // 14 nilai RF
const coverDays = averageDailyForecast > 0
  ? round3(availableQuantity / averageDailyForecast)
  : null;
const stockoutDay = coverDays === null
  ? null
  : addIsoDays(localIsoDay(now, timeZone), Math.floor(coverDays));
const targetQuantity = averageDailyForecast * RESTOCK_TARGET_COVER_DAYS;   // × 30
const rawPurchase = Math.max(0, targetQuantity - availableQuantity);
const suggestedPurchaseQuantity =
  item.baseUnit === 'EACH' ? Math.ceil(rawPurchase) : round3(rawPurchase);
…
estimatedCost: Math.round(suggestedPurchaseQuantity * averageUnitCost * 100) / 100,
```

```
available      = max(0, onHand − reservedQuantity)
rata_harian    = mean(14 nilai forecast Random Forest)
coverDays      = available / rata_harian              (null bila rata_harian = 0)
stockoutDay    = hari ini (lokal) + floor(coverDays)
targetQuantity = rata_harian × 30
saranBeli      = max(0, targetQuantity − available)   (EACH → ceil, lainnya → 3 desimal)
estimasiBiaya  = round2(saranBeli × averageUnitCost)
```

`reorderLevel` dikirim di respons untuk konteks, tetapi **tidak** dipakai menentukan status di sini.

---

## 14. Saran restock berbasis aturan (`GET /analytics/restock-suggestions`)

`apps/api/src/analytics/restock-rules.ts` — sengaja tanpa ML supaya keputusan beli bisa dijelaskan.

```ts
export const RESTOCK_DEMAND_WINDOW_DAYS = 28;
export const RESTOCK_LEAD_TIME_DAYS = 7;
export const RESTOCK_TARGET_COVER_DAYS = 30;

export function buildRestockSuggestions(items: RestockInput[], options: RestockOptions = {}) {
  const isWholeUnit = (unit: string) => unit === 'EACH';
  for (const item of items) {
    if (!item.isActive) continue;

    const availableQuantity = Math.max(0, item.onHand - item.reservedQuantity);
    const averageDailyUsage = windowDays > 0 ? Math.max(0, item.consumedInWindow) / windowDays : 0;
    const coverDays = averageDailyUsage > 0 ? availableQuantity / averageDailyUsage : null;

    let status: RestockStatus | null = null;
    if (coverDays !== null && coverDays < leadTimeDays) status = 'URGENT';
    if (item.reorderLevel > 0 && availableQuantity <= item.reorderLevel) {
      status = status ?? 'REORDER';
    }
    if (status === null) continue;

    const targetQuantity = averageDailyUsage > 0
      ? averageDailyUsage * targetCoverDays
      : item.reorderLevel;
    let suggestedQuantity = Math.max(0, targetQuantity - availableQuantity);
    suggestedQuantity = isWholeUnit(item.baseUnit)
      ? Math.ceil(suggestedQuantity)
      : round3(suggestedQuantity);
    …
  }
  const order: Record<RestockStatus, number> = { URGENT: 0, REORDER: 1 };
  return suggestions.sort((a, b) => order[a.status] - order[b.status] || a.code.localeCompare(b.code));
}
```

Rumus dan urutan aturan:

```
available      = max(0, onHand − reservedQuantity)
rata_harian    = consumedInWindow / 28
coverDays      = available / rata_harian            (null bila rata_harian = 0)

1. URGENT   bila coverDays < 7          (stok habis sebelum barang datang)
2. REORDER  bila reorderLevel > 0 dan available ≤ reorderLevel
3. selain itu tidak disarankan

target   = rata_harian > 0 ? rata_harian × 30 : reorderLevel
suggested= max(0, target − available)              (EACH → ceil, lainnya → round3)
biaya    = round2(suggested × averageUnitCost)
```

Tanpa `reorderLevel`, sistem tidak mengarang saran hanya karena stok nol.

### Jendela pemakaian 28 hari

`apps/api/src/analytics/restock.service.ts`

```ts
const today = localIsoDay(now, timeZone);
const windowStart = zonedDayStart(addIsoDays(today, -RESTOCK_DEMAND_WINDOW_DAYS), timeZone);
const windowEnd = zonedDayStart(today, timeZone);
const consumption = await this.prisma.stockMovement.groupBy({
  by: ['inventoryItemId'],
  where: {
    outletId,
    kind: 'SALE_CONSUMPTION',
    createdAt: { gte: windowStart, lt: windowEnd },
  },
  _sum: { quantityDelta: true },
});
return new Map(consumption.map((row) => [
  row.inventoryItemId,
  -Number(row._sum.quantityDelta ?? 0),
]));
```

Perhatikan: restock membaca **`public.stock_movements` langsung**, bukan warehouse. Jendelanya 28 hari lokal penuh sampai kemarin (`today − 28` s.d. `today`, eksklusif hari ini), sehingga hari berjalan yang belum lengkap tidak menurunkan rata-rata.

### Contoh angka

```
consumedInWindow = 2.800 g dalam 28 hari → rata_harian = 100 g/hari
onHand = 500, reserved = 50            → available = 450
coverDays = 450 / 100 = 4,5 hari       → < 7  → URGENT
target    = 100 × 30 = 3.000
suggested = 3.000 − 450 = 2.550 g
estimatedCost = 2.550 × Rp12 = Rp30.600
```

---

## 15. Ringkasan pemakaian semua bahan (`GET /analytics/item-usage`)

Endpoint ini dipakai daftar forecast di mobile supaya semua bahan tampil tanpa memanggil ML berkali-kali.

```ts
async getItemUsage(outletId: string, now = new Date()): Promise<ItemUsageResponse> {
  const items = await this.loadItems(outletId);          // semua bahan aktif
  let consumedById = new Map<string, number>();
  let usageAvailable = true;
  try {
    consumedById = await this.loadConsumedById(outletId, now);
  } catch (error) {
    this.logger.warn(`Agregat pemakaian gagal dimuat: ${String(error)}`);
    usageAvailable = false;                              // UI bisa membedakan "belum ada pemakaian"
  }

  const usage = items.map((item) => {
    const available = Math.max(0, Number(item.onHand) - Number(item.reservedQuantity));
    const averageDailyUsage = Math.max(0, consumedById.get(item.id) ?? 0) / RESTOCK_DEMAND_WINDOW_DAYS;
    return {
      inventoryItemId: item.id, code: item.code, name: item.name, baseUnit: item.baseUnit,
      availableQuantity: round3(available),
      averageDailyUsage: round3(averageDailyUsage),
      coverDays: averageDailyUsage > 0 ? round2(available / averageDailyUsage) : null,
    };
  });

  return {
    generatedAt: now.toISOString(),
    demandWindowDays: RESTOCK_DEMAND_WINDOW_DAYS,
    usageAvailable,
    items: usage.sort((a, b) => a.name.localeCompare(b.name)),
  };
}
```

Perbedaan yang sering tertukar:

| Angka | Dasar rata-rata | Pembulatan |
| --- | --- | --- |
| `item-usage.averageDailyUsage` | pemakaian 28 hari ÷ 28 | `round3` |
| `item-usage.coverDays` | available ÷ rata-rata 28 hari | `round2` |
| `forecast.insights.stock.averageDailyForecast` | mean **14 hari prediksi RF** | `round3` |
| `forecast.insights.stock.coverDays` | available ÷ rata-rata **prediksi** | `round3` |

Keduanya angka yang berbeda dan tidak saling menggantikan.

---

## 16. Forecast penjualan menu (`GET /analytics/sales-forecast`)

`apps/api/src/analytics/sales-forecast.service.ts`

### 16.1 Konstanta dan jendela

```ts
export const SALES_FORECAST_HISTORY_DAYS = 120;
export const SALES_FORECAST_DEFAULT_LIMIT = 3;
/** Menu dengan riwayat lebih pendek dari ini dilewati, bukan dipaksa diprediksi. */
export const SALES_FORECAST_MIN_ACTIVE_DAYS = 14;
const RECENT_WINDOW_DAYS = 28;
```

Rentang riwayat sama persis dengan forecast bahan: 120 hari kalender, berakhir kemarin waktu lokal outlet.

### 16.2 Sumber unit per menu

```ts
SELECT
  to_char(f.local_day, 'YYYY-MM-DD') AS day,
  f.product_id AS menu_code,
  max(f.product_name) AS product_name,
  SUM(f.quantity)::float8 AS units
FROM analytics.fact_sale_line f
WHERE f.outlet_id = ${outletId}::uuid
  AND f.local_day BETWEEN ${range.from}::date AND ${range.to}::date
  AND NOT EXISTS (
    SELECT 1 FROM analytics.fact_financial_event e
    WHERE e.outlet_id = f.outlet_id
      AND e.order_id = f.order_id
      AND e.event_type = 'VOID'
  )
GROUP BY f.local_day, f.product_id
ORDER BY f.local_day, f.product_id
```

```
u(menu, hari) = Σ quantity order line menu itu pada local_day
                dengan order yang tidak punya event VOID
```

### 16.3 Pemilihan menu, sort, dan skip

```ts
const recentCutoff = addIsoDays(historyEnd, -(RECENT_WINDOW_DAYS - 1));
const series = [...byMenu.values()]
  .map((entry) => ({
    ...entry,
    unitsLast28Days: [...entry.unitsByDay.entries()]
      .filter(([day]) => day >= recentCutoff && day <= historyEnd)
      .reduce((sum, [, units]) => sum + units, 0),
  }))
  .sort((a, b) => b.unitsLast28Days - a.unitsLast28Days || b.activeDays - a.activeDays);

const eligible = series.filter((entry) => entry.activeDays >= SALES_FORECAST_MIN_ACTIVE_DAYS);
const skipped: SkippedMenu[] = series
  .filter((entry) => entry.activeDays < SALES_FORECAST_MIN_ACTIVE_DAYS)
  .map((entry) => ({
    menuCode: entry.menuCode,
    productName: entry.productName,
    activeDays: entry.activeDays,
    reason: `Riwayat menu kurang dari ${SALES_FORECAST_MIN_ACTIVE_DAYS} hari penjualan.`,
  }));
```

Urutan:

```
1. urutkan semua menu: unitsLast28Days DESC, lalu activeDays DESC
2. eligible  = activeDays ≥ 14
3. skipped   = activeDays < 14  (+ alasan)
4. ambil limit teratas dari eligible (default 3, maks 5)
```

`activeDays` = jumlah tanggal berbeda yang punya penjualan, bukan jumlah unit.

### 16.4 Satu panggilan ML per menu

```ts
for (const entry of eligible.slice(0, limit)) {
  const quantities = toDailySeries(
    [...entry.unitsByDay.entries()].map(([day, quantity]) => ({ day, quantity })),
    range.from,
    range.to,
  );
  const result = await callForecastService({ days, quantities });
  const units = result.forecast.randomForest;
  menus.push({
    menuCode: entry.menuCode,
    productName: entry.productName,
    activeDays: entry.activeDays,
    unitsLast28Days: round2(entry.unitsLast28Days),
    averageDailyUnits: round3(units.reduce((s, v) => s + v, 0) / units.length),
    forecastTotalUnits: round2(units.reduce((s, v) => s + v, 0)),
    historyDays: days.length,
    history: { days, units: quantities },
    evaluation: { randomForest: result.randomForest, movingAverage7: result.movingAverage7,
                  movingAverage28: result.movingAverage28,
                  horizonDays: result.horizonDays, folds: result.folds },
    forecast: { days: result.forecast.days, units,
                movingAverage7: result.forecast.movingAverage7,
                movingAverage28: result.forecast.movingAverage28 },
  });
}
```

`limit = 5` berarti lima pelatihan berurutan; latensi bertambah dan tiap panggilan punya timeout 15 detik sendiri.

```
forecastTotalUnits = Σ_(h=1..14) ŷ_h
averageDailyUnits  = forecastTotalUnits / 14
```

---

## 17. Kontrak HTTP

Semua endpoint di bawah `@Controller('analytics')` + `@UseGuards(AuthGuard, OwnerGuard)`, prefix global `/api/v1`, dan otomatis dibatasi ke outlet pengguna (`request.identity.outletId`).

```ts
@Controller('analytics')
@UseGuards(AuthGuard, OwnerGuard)
export class AnalyticsController {
  @Get('restock-suggestions') restockSuggestions(@Req() request) { … }
  @Get('item-usage')          itemUsage(@Req() request) { … }
  @Get('sales-forecast')      salesForecastMenus(@Req() request, @Query() query: SalesForecastQueryDto) { … }
  @Get('forecast')            forecastItem(@Req() request, @Query() query: ForecastQueryDto) { … }
}
```

### 17.1 Validasi query

`apps/api/src/analytics/analytics.dto.ts`

```ts
export class ForecastQueryDto {
  @IsUUID()
  inventoryItemId!: string;
}

export class SalesForecastQueryDto {
  @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(5)
  limit?: number;
}

export class AnalyticsRangeQueryDto {
  @IsOptional() @Matches(/^\d{4}-\d{2}-\d{2}$/) from?: string;
  @IsOptional() @Matches(/^\d{4}-\d{2}-\d{2}$/) to?: string;
}
```

### 17.2 Daftar endpoint

| Endpoint | Query | Mesin |
| --- | --- | --- |
| `GET /analytics/forecast` | `inventoryItemId` (UUID, wajib) | Random Forest bahan |
| `GET /analytics/sales-forecast` | `limit` 1–5, default 3 | Random Forest menu |
| `GET /analytics/restock-suggestions` | — | Aturan restock |
| `GET /analytics/item-usage` | — | Stok + pemakaian 28 hari |
| `GET /analytics/sales-daily`, `menu-monthly`, `stock-consumption` | `from`, `to` | Warehouse, tanpa ML |
| `GET /analytics/freshness` | — | Watermark ETL |

### 17.3 Klien ML dan pemetaan error

`apps/api/src/analytics/forecast-client.ts`

```ts
export const FORECAST_TIMEOUT_MS = 15_000;

export async function callForecastService(body: { days: string[]; quantities: number[] }) {
  const baseUrl = process.env.ML_FORECAST_URL ?? 'http://127.0.0.1:8001';
  let response: Response;
  try {
    response = await fetch(`${baseUrl}/evaluate`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(FORECAST_TIMEOUT_MS),
    });
  } catch {
    throw new ServiceUnavailableException('Layanan prediksi tidak dapat dihubungi.');
  }

  const payload = (await response.json().catch(() => null)) as
    | { error?: string }
    | ForecastServiceResult
    | null;
  if (response.status === 400) {
    throw new BadRequestException(
      (payload as { error?: string } | null)?.error ??
        'Permintaan prediksi tidak valid.',
    );
  }
  if (!response.ok || !payload || !('randomForest' in payload) || !('forecast' in payload)) {
    throw new ServiceUnavailableException('Layanan prediksi gagal memproses data.');
  }
  return payload;
}
```

| Kondisi | Status HTTP |
| --- | --- |
| Body/parameter tidak valid, data kurang | `400` |
| Bahan tidak ada di outlet | `404` |
| ML tidak terjangkau / gagal / > 15 detik | `503` |

---

## 18. Layanan Python

`apps/ml-forecast/forecast_rf.py`

### 18.1 Endpoint

```python
class _EvaluateHandler(BaseHTTPRequestHandler):
    """POST /evaluate dengan body JSON yang sama seperti mode stdin."""

    def do_POST(self) -> None:
        if self.path != "/evaluate":
            self._send(404, {"error": "not found"})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            payload = json.loads(self.rfile.read(length) or b"{}")
            result = evaluate(payload["days"], payload["quantities"])
        except (ValueError, KeyError, TypeError) as exc:
            self._send(400, {"error": str(exc)})
            return
        self._send(200, result)
```

Mode lain, tanpa HTTP:

```python
payload = json.load(sys.stdin)
result = evaluate(payload["days"], payload["quantities"])
json.dump(result, sys.stdout, ensure_ascii=False, indent=2)
```

```bash
python forecast_rf.py < input.json
python forecast_rf.py serve       # ML_FORECAST_HOST / ML_FORECAST_PORT
```

### 18.2 Container

`apps/ml-forecast/Dockerfile`

```dockerfile
FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt
COPY forecast_rf.py ./

# Bound to all interfaces so the API container can reach it over the Compose
# network. Only publish this port inside the private network, never publicly.
ENV ML_FORECAST_HOST=0.0.0.0
ENV ML_FORECAST_PORT=8001
EXPOSE 8001
USER nobody
CMD ["python", "forecast_rf.py", "serve"]
```

| Item | Nilai |
| --- | --- |
| Port | `8001` (`ML_FORECAST_PORT`) |
| Host default | `127.0.0.1`; container `0.0.0.0` |
| Dependensi | `scikit-learn==1.8.0`, `numpy==2.3.3` (`requirements.txt`) |
| Autentikasi | tidak ada — jangan pernah dipublikasikan ke internet |
| User | `nobody` |
| Definisi service Compose | `deploy/demo/compose.yml` (root `docker-compose.yml` tidak memuat service `ml`) |

Kesalahan konfigurasi paling sering: container API memakai default `http://127.0.0.1:8001`, yang menunjuk ke container API sendiri, sehingga semua forecast `503`. Service API di Compose harus diberi `ML_FORECAST_URL: http://ml:8001`.

Di repo ini service `ml` **tidak** ada di `docker-compose.yml` root (file itu untuk pengembangan lokal, di mana layanan Python dijalankan manual). Definisi service `ml` ada di `deploy/demo/compose.yml` (`build.context` ke `apps/ml-forecast`, `ML_FORECAST_HOST=0.0.0.0`, `ML_FORECAST_PORT=8001`, healthcheck TCP port 8001), dan compose produksi/staging di VPS (`/opt/hallo-kafein/compose.yml`, di luar repo) memakai pola yang sama.

Uji cepat keterjangkauan:

```bash
# 400 = terjangkau (body kosong ditolak), 503 = API tidak bisa menghubungi ML
curl -s -o /dev/null -w '%{http_code}\n' -X POST http://127.0.0.1:3000/api/v1/analytics/forecast
```

---

## 19. Sisi mobile

### 19.1 Klien API

`apps/mobile/lib/features/pos/pos_api_client.dart`

```dart
Future<Map<String, dynamic>> fetchForecast(String inventoryItemId) async {
  final response = await _dio.get<Map<String, dynamic>>(
    '/api/v1/analytics/forecast',
    queryParameters: {'inventoryItemId': inventoryItemId},
    options: _authOptions(),
  );
  return response.data!;
}

Future<Map<String, dynamic>> fetchSalesForecast({int limit = 3}) async { … }
Future<Map<String, dynamic>> fetchItemUsage() async { … }
Future<Map<String, dynamic>> fetchRestockSuggestions() async { … }
```

### 19.2 Dimuat atas permintaan, bukan otomatis

`apps/mobile/lib/features/pos/queue_history_screen.dart`

```dart
if (future == null)
  // Pelatihan model butuh detik-detik CPU; jangan dipicu otomatis
  // saat tab dibuka agar POS tidak ikut tersendat.
  TextButton.icon(
    onPressed: _loadSalesForecast,
    icon: const Icon(Icons.insights, size: 16),
    label: const Text('Muat prediksi penjualan'),
  )
```

```dart
void _loadSalesForecast() {
  setState(() {
    _salesFuture = ref.read(posApiClientProvider).fetchSalesForecast();
  });
}
```

Detail bahan dimuat lazy per baris, dengan cache `Future` agar tidak memanggil ulang:

```dart
final future = _details.putIfAbsent(
  itemId,
  () => ref.read(posApiClientProvider).fetchForecast(itemId),
);
```

Grafik menu hanya menggambar 28 hari riwayat terakhir agar tetap terbaca:

```dart
const historyWindow = 28;
final historyStart =
    historyUnits.length > historyWindow ? historyUnits.length - historyWindow : 0;
```

### 19.3 Grafik

`apps/mobile/lib/features/pos/forecast_chart.dart`

```dart
const forecastHistoryColor = AppPalette.roast;          // aktual, garis penuh
const forecastRandomForestColor = AppPalette.roastDeep; // RF, garis putus-putus
const forecastMovingAverage7Color = AppPalette.turquoise;
const forecastMovingAverage28Color = AppPalette.blue;
```

```dart
drawSeries(movingAverage28, forecastMovingAverage28Color, 1.4);
drawSeries(movingAverage7, forecastMovingAverage7Color, 1.4);
drawSeries(randomForest, forecastRandomForestColor, 2, dashed: true);
```

- Sumbu Y diskalakan ke nilai maksimum gabungan aktual + semua prediksi.
- Garis batas vertikal memisahkan riwayat dan prediksi.
- Label sumbu X: tanggal awal, hari terakhir riwayat, hari terakhir prediksi.
- Legenda: `Aktual`, `Random Forest`, `MA 7`, `MA 28`.

---

## 20. Contoh perhitungan manual

### 20.1 Membentuk satu baris pelatihan

Deret harian `y_0 … y_34 = 1 … 35`, target `t = 28`:

```
weekday  = weekday(2026-…) = 3  (Kamis)
lag1     = y_27 = 28
mean7    = (22+23+24+25+26+27+28) / 7 = 175 / 7 = 25
mean28   = (1+2+…+28) / 28 = 406 / 28 = 14,5
Y        = y_28 = 29
```

Baris `X = [3, 28, 25, 14.5]`.

### 20.2 Forecast rekursif 2 langkah

Misalkan model dilatih penuh lalu memprediksi:

```
Hari +1: x = [weekday, y_34, mean7(28..34), mean28(7..34)]
         ŷ_35 = 12,4  → dimasukkan ke riwayat
Hari +2: x = [weekday, 12,4, mean7(29..34, 12,4), mean28(8..34, 12,4)]
         ŷ_36 = 12,9
```

Prediksi hari +2 memakai prediksi hari +1, bukan aktual — inilah sumber akumulasi error.

### 20.3 Satu fold evaluasi

`N = 120`, `K = 3`, `H = 14`, `k = 0`:

```
test_start = 120 − (3 − 0) × 14 = 78
latih      = t = 28 … 77   → 50 baris
uji        = t = 78 … 91   → 14 prediksi
```

Ketiga model (RF, MA-7, MA-28) menghasilkan 14 prediksi; setelah tiga fold total 42.

### 20.4 Metrik

Aktual `[0, 10, 20]`, prediksi `[2, 8, 25]`:

```
MAE  = (|0−2| + |10−8| + |20−25|) / 3 = 9/3 = 3
RMSE = sqrt((4 + 4 + 25)/3) = sqrt(11) ≈ 3,317
MAPE = ((|10−8|/10) + (|20−25|/20)) / 2 × 100 = (0,2 + 0,25)/2 × 100 = 22,5 %
mapeSkippedDays = 1  (hari dengan aktual 0)
```

---

## 21. Semua konstanta

| Konstanta | Nilai | File |
| --- | ---: | --- |
| `FORECAST_HISTORY_DAYS` | 120 | `forecast.service.ts` |
| `FORECAST_PATTERN_DAYS` | 28 | `forecast.service.ts` |
| `ANOMALY_LIMIT` | 5 | `forecast.service.ts` |
| `SALES_FORECAST_HISTORY_DAYS` | 120 | `sales-forecast.service.ts` |
| `SALES_FORECAST_DEFAULT_LIMIT` | 3 | `sales-forecast.service.ts` |
| `SALES_FORECAST_MIN_ACTIVE_DAYS` | 14 | `sales-forecast.service.ts` |
| `RECENT_WINDOW_DAYS` | 28 | `sales-forecast.service.ts` |
| Riwayat bahan minimum | 14 hari | `forecast.service.ts` |
| `LONG_WINDOW` | 28 | `forecast_rf.py` |
| `SHORT_WINDOW` | 7 | `forecast_rf.py` |
| `DEFAULT_HORIZON` | 14 | `forecast_rf.py` |
| `DEFAULT_FOLDS` | 3 | `forecast_rf.py` |
| `RANDOM_STATE` | 42 | `forecast_rf.py` |
| `n_estimators` | 200 | `forecast_rf.py` |
| `min_samples_leaf` | 2 | `forecast_rf.py` |
| `RESTOCK_DEMAND_WINDOW_DAYS` | 28 | `restock-rules.ts` |
| `RESTOCK_LEAD_TIME_DAYS` | 7 | `restock-rules.ts` |
| `RESTOCK_TARGET_COVER_DAYS` | 30 | `restock-rules.ts` |
| `FORECAST_TIMEOUT_MS` | 15 000 | `forecast-client.ts` |
| `ETL_LOOKBACK_MS` | 2 hari | `analytics-etl.ts` |
| `DEFAULT_OUTLET_TIMEZONE` | `Asia/Jakarta` | `local-day.ts` |
| `ANALYTICS_MAX_RANGE_DAYS` | 366 | `analytics.service.ts` |

---

## 22. Batasan yang harus disebut apa adanya

1. **Pemakaian ≠ permintaan.** `SALE_CONSUMPTION` bisa terpengaruh stok opname, tumpahan, atau pembuangan; kehilangan tidak dipisahkan dari penjualan.
2. **Libur dan promo belum menjadi fitur.** Kalender libur tersimpan lewat `/owner/forecasting-data/holidays`, promo lewat data menu, tetapi model belum membacanya.
3. **Tanpa tuning hyperparameter.** 200 pohon, `min_samples_leaf=2`, `random_state=42` adalah konfigurasi tetap.
4. **Metrik adalah one-step-ahead.** Jangan mengutip MAPE evaluasi sebagai jaminan akurasi forecast 14 hari.
5. **MAPE tidak stabil pada volume rendah** dan melewati hari nol; selalu baca bersama `mapeSkippedDays`.
6. **Satu panggilan ML per menu.** `limit=5` berarti lima pelatihan berurutan; latensi bertambah dan setiap panggilan punya timeout sendiri.
7. **Verifikasi masih sintetis.** Tes dan verifikasi tercatat memakai angka buatan dan data seed skenario; belum ada evaluasi pada riwayat outlet nyata yang panjang.
8. **Random Forest belum tentu menang.** Baseline MA bisa mengalahkan RF; jika terjadi, itu hasil yang sah dan harus dilaporkan.
9. **Tidak ada purchase order otomatis.** Restock dan saran beli hanya teks; keputusan tetap di Owner.
10. **Bahan dan menu memakai model yang sama, target berbeda.** Keduanya tidak saling mengoreksi, sehingga jumlah bahan yang diprediksi bisa tidak konsisten dengan jumlah menu yang diprediksi.
11. **`limit` menu dibatasi 1–5** oleh DTO; nilai di luar rentang ditolak `400`.
12. **Timezone outlet salah → `local_day` dan batas hari bergeser**, sehingga satu hari penjualan bisa terbelah dua tanggal.

---

## 23. Peta file

| File | Isi |
| --- | --- |
| `apps/ml-forecast/forecast_rf.py` | Fitur, Random Forest, baseline, walk-forward, metrik, server HTTP |
| `apps/ml-forecast/test_forecast_rf.py` | Tes anti-kebocoran, batas data, metrik, mode HTTP |
| `apps/ml-forecast/Dockerfile` | Image Python 3.12, user `nobody`, port 8001 |
| `apps/api/src/analytics/forecast-baseline.ts` | `toDailySeries`, `isoDaysBetween`, `movingAverageForecast`, `evaluateMovingAverage` |
| `apps/api/src/analytics/forecast.service.ts` | Endpoint bahan, pola mingguan, anomali, proyeksi stok |
| `apps/api/src/analytics/sales-forecast.service.ts` | Pemilihan menu, skip, seri unit, respons |
| `apps/api/src/analytics/forecast-client.ts` | Jalur HTTP tunggal, timeout, pemetaan error |
| `apps/api/src/analytics/restock-rules.ts` | Aturan URGENT/REORDER, jumlah saran, biaya |
| `apps/api/src/analytics/restock.service.ts` | Jendela 28 hari, `getSuggestions`, `getItemUsage` |
| `apps/api/src/analytics/local-day.ts` | Timezone outlet, `localIsoDay`, `zonedDayStart`, `addIsoDays` |
| `apps/api/src/analytics/rounding.ts` | `round2`, `round3` |
| `apps/api/src/analytics/analytics-etl.ts` | ETL idempoten + watermark |
| `apps/api/src/analytics/analytics.service.ts` | `getConsumptionSeries`, `getMenuDailySeries`, `getFreshness` |
| `apps/api/src/analytics/analytics.controller.ts` | Rute dan guard |
| `apps/api/src/analytics/analytics.dto.ts` | Validasi query |
| `apps/api/prisma/migrations/20261021100000_bi_analytics_warehouse/migration.sql` | Tabel fakta, dimensi, view |
| `apps/api/src/forecasting-data/*` | Data pendukung (libur, PO, biaya) — belum dipakai model |
| `apps/api/src/cli/forecast-test-seed.ts`, `forecast-scenario-seed.ts`, `forecast-seed-cleanup.ts` | Seed & pembersihan data uji |
| `apps/mobile/lib/features/pos/pos_api_client.dart` | Pemanggilan endpoint prediksi |
| `apps/mobile/lib/features/pos/queue_history_screen.dart` | Kartu prediksi, muat atas permintaan, retry |
| `apps/mobile/lib/features/pos/forecast_chart.dart` | Grafik aktual + RF + MA-7 + MA-28 |

---

## 24. Verifikasi

```bash
# Model: fitur, batas data, metrik, server HTTP
cd apps/ml-forecast && python -m pytest -q

# API: service prediksi, baseline, controller
cd apps/api && npm test -- --runInBand analytics

# Mobile: klien dan widget prediksi
cd apps/mobile && flutter test test/pos_api_client_test.dart test/inventory_report_tabs_test.dart
```

Uji integrasi cepat di server (butuh token Owner):

```bash
# route ada dan guard aktif → 401 tanpa token
curl -s -o /dev/null -w '%{http_code}\n' https://api.example.com/api/v1/analytics/forecast

# dengan token
curl -s -H "Authorization: Bearer $TOKEN" \
  "https://api.example.com/api/v1/analytics/forecast?inventoryItemId=$ITEM_ID" | head -c 400
```

---

## 25. Ringkasan rumus (satu halaman)

```
Target bahan:      y_d = −Σ quantity_delta(SALE_CONSUMPTION, local_day = d)
Target menu:       u_d = Σ quantity(order tanpa VOID, local_day = d)
Deret padat:       toDailySeries: hari tanpa baris = 0

Fitur:             X_t = [weekday_t, y_(t−1), mean7_t, mean28_t],  t ≥ 28
Model:             ŷ_t = max(0, mean(prediksi 200 pohon))
Forecast:          rekursif 14 langkah, RF dilatih sekali
Baseline:          MA_w(t) = mean(y_(t−w) … y_(t−1)),  w ∈ {7, 28}
Validasi:          test_start_k = N − (3 − k)·14, latih t = 28 … test_start_k − 1
Metrik:            MAE = mean|y−ŷ| · RMSE = sqrt(mean((y−ŷ)²)) · MAPE hanya y ≠ 0

Pola mingguan:     rata_rata_d = Σ y tanggal d / jumlah tanggal d (28 hari)
Anomali:           |y_t − mean28| ≥ max(1, 2σ), min 14 hari aktif, 5 terbaru
Proyeksi stok:     coverDays = available / mean(forecast 14)
                   stockoutDay = hari ini + floor(coverDays)
Saran beli:        max(0, rata_harian × 30 − available)

Restock:           rata_harian = consumed_28 / 28
                   URGENT bila coverDays < 7
                   REORDER bila reorderLevel > 0 dan available ≤ reorderLevel
                   suggested = max(0, (rata_harian × 30 atau reorderLevel) − available)

Item usage:        rata_harian = consumed_28 / 28, coverDays = available / rata_harian
```

Dokumen ini mengikuti kode pada commit `2549e25`. Jika konstanta berubah, perbarui tabel bagian 21 dan ringkasan ini pada commit yang sama.

