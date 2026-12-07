# Mesin Prediksi Hallo.Kafein

Dokumen ini menjelaskan mesin prediksi **sebagaimana yang benar-benar ada di kode** per 12 November 2026: dari transaksi POS sampai angka yang dilihat Owner. Semua rumus di bawah bisa ditelusuri ke file yang disebut di bagian 15.

Ada tiga mesin yang saling melengkapi dan sering tertukar saat dibicarakan:

| Mesin | Sifat | Sumber angka | Keluaran |
| --- | --- | --- | --- |
| **Forecast pemakaian bahan** | Random Forest + baseline rata-rata bergerak | `stock_movements` jenis `SALE_CONSUMPTION` lewat warehouse | Pemakaian 14 hari ke depan per bahan |
| **Forecast penjualan menu** | Random Forest + baseline yang sama, target berbeda | `analytics.fact_sale_line` | Unit terjual 14 hari ke depan per menu terlaris |
| **Saran restock** | Aturan tetap (bukan ML) | Stok saat ini + pemakaian 28 hari | Daftar bahan yang perlu dibeli dan jumlahnya |

Kalimat penting untuk siapa pun yang membaca angka ini: **semuanya estimasi advisory**. Tidak ada yang membuat purchase order, mengubah stok, atau mengklaim permintaan pelanggan yang sebenarnya.

---

## 1. Peta komponen

```
Transaksi POS
  └─ resep memotong stok → stock_movements (SALE_CONSUMPTION, quantity_delta < 0)
        └─ ETL `analytics:etl` → analytics.fact_stock_movement (local_day outlet)
              └─ view analytics.v_stock_consumption_daily → consumed_quantity > 0

Transaksi POS
  └─ order_lines + orders → ETL → analytics.fact_sale_line (local_day, units)
        └─ view harian per menu (VOID dikecualikan)

API NestJS (apps/api)
  ├─ forecast.service.ts        → seri bahan 120 hari → POST ML /evaluate
  ├─ sales-forecast.service.ts  → seri unit menu 120 hari → POST ML /evaluate
  ├─ restock.service.ts         → aturan stok, tanpa ML
  └─ forecast-client.ts         → satu jalur HTTP ke layanan Python

Layanan Python (apps/ml-forecast/forecast_rf.py)
  └─ RandomForestRegressor + baseline MA-7/MA-28 + walk-forward evaluation
```

**Pemanggilan ML tidak dilakukan saat kasir bekerja.** Endpoint forecast hanya dibuka Owner, dan setiap permintaan menjalankan pelatihan ulang di memori layanan Python.

---

## 2. Dari transaksi ke deret harian

### 2.1 Target pemakaian bahan

Setiap penjualan memotong bahan sesuai resep. Pengurangan dicatat sebagai `stock_movements` bertanda negatif dengan `kind = 'SALE_CONSUMPTION'`. ETL menyalinnya ke `analytics.fact_stock_movement` dan mengubah `created_at` menjadi tanggal lokal outlet:

```sql
(sm.created_at AT TIME ZONE ou.timezone)::date
```

View `analytics.v_stock_consumption_daily` membalik tanda agar menjadi pemakaian positif:

```
y(outlet, item, hari) = −Σ quantity_delta
                        untuk semua SALE_CONSUMPTION
                        pada outlet, item, dan local_day tersebut
```

Satuan tetap **unit dasar bahan** (gram, ml, `EACH`, dst.), bukan unit resep atau unit pembelian.

### 2.2 Target penjualan menu

`analytics.fact_sale_line` menyimpan satu baris per order line yang diterima, dengan `quantity` sebagai unit. Seri harian per menu:

```
units(menu, hari) = Σ quantity
                    dari semua baris menu itu pada local_day tersebut
                    dengan order yang tidak punya event VOID
```

Order yang di-void dikecualikan lewat subquery `NOT EXISTS (... event_type = 'VOID')`, sama seperti view penjualan lain. Refund tidak menghapus baris, karena barang tetap keluar dari dapur.

### 2.3 Pemadatan deret (sparse → kontigu)

Kedua view hanya menyimpan hari yang ada angkanya. Model membutuhkan deret tanggal yang kontigu, sehingga `toDailySeries` di `forecast-baseline.ts` membuat satu nilai untuk setiap tanggal inklusif dalam rentang:

```
untuk setiap tanggal d ∈ [from, to]:
    y_d = total baris view pada d, atau 0 bila tidak ada baris
```

Hari tanpa penjualan adalah **nol nyata**, bukan data hilang. Ini penting: menghapus hari sepi akan membuat model mengira kedai selalu ramai.

### 2.4 Jendela waktu

| Aturan | Nilai | Alasan |
| --- | --- | --- |
| Panjang riwayat | **120 hari kalender** | Cukup untuk 3 fold evaluasi + 28 hari fitur |
| Akhir riwayat | **kemarin, waktu lokal outlet** | Hari berjalan belum lengkap; memakai setengah hari membuat rata-rata terlalu rendah |
| Timezone | `outlets.timezone`, fallback `Asia/Jakarta` | `local_day` di warehouse memakai timezone outlet |
| Awal forecast | hari ini (lokal) | Karena riwayat berakhir kemarin |
| Horizon | **14 hari** | Tetap, belum dapat dikonfigurasi klien |

Rentang dihitung dengan aritmetika tanggal UTC (`addIsoDays`) agar tidak bergeser oleh DST, lalu dipakai sebagai batas `local_day` outlet.

---

## 3. Fitur dan matriks pelatihan

Satu baris pelatihan = satu hari target. Untuk hari indeks `t`, empat fitur berikut dibentuk **hanya dari data sebelum `t`**:

| Fitur | Simbol | Rumus | Catatan |
| --- | --- | --- | --- |
| Hari dalam minggu | `weekday_t` | `date(t).weekday()` | Senin = 0 … Minggu = 6; ordinal, bukan one-hot |
| Pemakaian kemarin | `lag1_t` | `y_(t−1)` | — |
| Rata-rata 7 hari | `mean7_t` | `(1/7) × Σ(i=1..7) y_(t−i)` | Tujuh hari tepat sebelum target |
| Rata-rata 28 hari | `mean28_t` | `(1/28) × Σ(i=1..28) y_(t−i)` | Menangkap level jangka panjang |

Matriks desain untuk deret `y_0 … y_(N−1)`:

```
X_t = [weekday_t, lag1_t, mean7_t, mean28_t]      untuk t = 28 … N−1
Y_t = y_t
```

Dimensi: `(N − 28) × 4`. Dengan riwayat 120 hari → **92 baris × 4 kolom**. Baris pertama (`t = 28`) sudah punya 28 hari sejarah untuk `mean28`; itulah sebabnya `t` dimulai dari 28, bukan 0.

Contoh membentuk dua baris pertama, dengan `y_0..y_29 = 1..30`:

| Target | `weekday` | `lag1` | `mean7` | `mean28` | `Y` |
| --- | ---: | ---: | ---: | ---: | ---: |
| `t=28` | 3 (Kamis) | 28 | 25 | 14,5 | 29 |
| `t=29` | 4 (Jumat) | 29 | 26 | 15,5 | 30 |

### Aturan anti-kebocoran

- Fitur hari `t` tidak boleh menyentuh `y_t` atau nilai setelahnya.
- Pada evaluasi, fitur memakai **aktual** yang sudah teramati sebelum hari uji.
- Pada forecast masa depan, fitur memakai **prediksi** hari sebelumnya secara rekursif.
- Pelatihan di setiap fold hanya memakai baris target yang mendahului jendela uji.

Melanggar aturan ini membuat metrik terlihat bagus padahal tidak bisa dipakai.

---

## 4. Model Random Forest

Konfigurasi di `apps/ml-forecast/forecast_rf.py` — tetap, bukan hasil tuning:

```python
RandomForestRegressor(
    n_estimators=200,
    min_samples_leaf=2,
    random_state=42,
)
```

Prediksi adalah rata-rata 200 pohon regresi:

```
ŷ_RF(x) = (1/200) × Σ(b=1..200) T_b(x)
```

`T_b(x)` = rata-rata target pelatihan pada leaf yang dicapai `x` di pohon ke-`b`.

| Parameter | Arti |
| --- | --- |
| `n_estimators=200` | 200 pohon; cukup stabil untuk data ratusan baris tanpa mahal |
| `min_samples_leaf=2` | Tiap leaf minimal 2 sampel; mencegah pohon menghafal satu hari |
| `random_state=42` | Hasil dapat direproduksi |

**Forecast 14 hari ke depan** melatih satu model dengan seluruh baris historis, lalu memprediksi secara rekursif. Untuk horizon `h = 1..14`, dengan deret diperluas `z` (`z_t = y_t` untuk masa lalu, `z_t = ŷ_t` untuk masa depan):

```
x_t   = [weekday_t, z_(t−1), (1/7)Σ(j=t−7..t−1) z_j, (1/28)Σ(j=t−28..t−1) z_j]
ŷ_RF_t = max(0, (1/200) Σ(b=1..200) T_b(x_t))
```

- Model **tidak** dilatih ulang per langkah horizon; hanya riwayat fitur yang bertambah dengan prediksi.
- `max(0, …)` karena pemakaian fisik tidak mungkin negatif.
- Error bisa terakumulasi: kesalahan hari ke-1 menjadi input hari ke-2, dan seterusnya.

---

## 5. Baseline pembanding

Dua baseline wajib ada supaya angka Random Forest bisa dinilai jujur.

```
MA_w(t) = (1/w) × Σ(i=t−w..t−1) y_i        dengan w ∈ {7, 28}
```

- Untuk evaluasi historis, `y_i` adalah aktual.
- Untuk forecast masa depan, masing-masing baseline memasukkan **prediksinya sendiri** ke langkah berikutnya (riwayat MA-7 dan MA-28 terpisah).
- MA-7 dan MA-28 **tidak** memakai prediksi Random Forest sebagai input.
- Baseline ini juga dipakai sebagai isi `movingAverage7` / `movingAverage28` pada respons.

Catatan implementasi: `evaluateMovingAverage` di TypeScript adalah helper terpisah; metrik baseline yang dikembalikan endpoint dihitung oleh layanan Python pada tanggal uji yang sama dengan Random Forest.

---

## 6. Validasi walk-forward

Pembagian acak tidak dipakai karena akan membocorkan masa depan. Yang dipakai adalah **walk-forward** dengan `K = 3` jendela uji, masing-masing `H = 14` hari.

Untuk seri panjang `N` dan fold `k = 0, 1, 2`:

```
test_start_k = N − (K − k) × H
jendela uji  = [test_start_k, test_start_k + H)
data latih   = baris target t = 28 … test_start_k − 1
```

Ilustrasi untuk `N = 120`:

| Fold | Indeks hari uji | Baris target latih | Ukuran `X` |
| --- | --- | ---: | ---: |
| 1 | 78–91 | 28–77 | 50 × 4 |
| 2 | 92–105 | 28–91 | 64 × 4 |
| 3 | 106–119 | 28–105 | 78 × 4 |

Total 42 prediksi uji per model. Ketiga model (RF, MA-7, MA-28) dinilai pada 42 tanggal yang sama.

**Syarat data minimum layanan Python:**

| Kebutuhan | Titik kalender minimum | Rumus |
| --- | ---: | --- |
| Forecast 14 hari | 29 | `28 + 1` (satu baris latih) |
| Evaluasi 3 fold | 71 | `28 + 1 + 3×14` |

API selalu mengirim 120 titik kalender yang sudah dipadatkan, jadi syarat ini terpenuhi selama ada cukup riwayat — tetapi 120 hari kalender tidak berarti 120 hari ada pemakaian.

**Yang diukur sebenarnya:** evaluasi bersifat *rolling one-step-ahead* — setiap hari uji memakai aktual hari-hari sebelumnya yang sudah diketahui. Ini **bukan** simulasi 14 hari tanpa aktual baru. Forecast 14 hari yang rekursif hampir selalu lebih tidak pasti daripada angka evaluasi.

---

## 7. Metrik

Untuk aktual `y_i` dan prediksi `ŷ_i` pada `n` hari uji:

```
MAE  = (1/n) × Σ |y_i − ŷ_i|
RMSE = sqrt( (1/n) × Σ (y_i − ŷ_i)² )
MAPE = (100/m) × Σ(i: y_i ≠ 0) |y_i − ŷ_i| / |y_i|
R²   = 1 − Σ (y_i − ŷ_i)² / Σ (y_i − ȳ)²
```

- `MAE` dan `RMSE` memakai satuan dasar bahan (atau unit menu) per hari.
- `MAPE` dalam persen; `m` = jumlah hari uji dengan aktual bukan nol.
- Hari aktual nol **dilewati** dari MAPE karena pembagian nol tidak terdefinisi; jumlahnya dilaporkan di `mapeSkippedDays`.
- Jika `m = 0`, `MAPE = null`.
- `R²` dihitung dari seluruh 42 prediksi uji yang digabung antar fold, dengan `ȳ` = rata-rata aktual pada hari uji yang sama. Nilai `1` = prediksi sempurna, `0` = setara menebak rata-rata, negatif = lebih buruk dari rata-rata. Jika semua aktual bernilai sama, `Σ(y_i − ȳ)² = 0`, sehingga `R² = null` (tidak terdefinisi).
- `forecastedDays` melaporkan berapa hari yang benar-benar dinilai.

Contoh: aktual `[0, 10, 20]`, prediksi `[2, 8, 25]`.

```
MAE  = (2 + 2 + 5) / 3 = 3
RMSE = sqrt((4 + 4 + 25)/3) = sqrt(11) ≈ 3,317
MAPE = ((|10−8|/10) + (|20−25|/20)) / 2 × 100 = 22,5%
R²   = 1 − 33/200 = 0,835    (ȳ = 10, Σ(y_i − ȳ)² = 200, Σ(y_i − ŷ_i)² = 33)
mapeSkippedDays = 1
```

**Cara membaca:** error lebih kecil lebih baik. MAPE mudah meledak pada volume kecil (aktual 1 unit, prediksi 3 unit = 200%), jadi untuk bahan jarang pakai MAE/RMSE. `R²` negatif berarti model lebih buruk daripada sekadar menebak rata-rata, dan itu wajar terjadi pada deret harian yang bervariasi besar. Model yang kalah dari baseline adalah temuan yang sah, bukan kegagalan yang perlu disembunyikan.

---

## 8. Ambang data dan aturan skip

| Aturan | Nilai | Perilaku |
| --- | --- | --- |
| Riwayat bahan minimum | **14 tanggal** dengan konsumsi tercatat dalam 120 hari | `400` — "Data konsumsi belum cukup" |
| Riwayat menu minimum | **14 hari** ada penjualan | Menu masuk `skipped`, bukan dipaksa |
| Menu yang diprediksi | `limit` teratas, default **3**, rentang 1–5 | Diurutkan unit 28 hari terakhir, lalu hari aktif |
| Evaluasi Python | 71 titik kalender | `400` dari layanan |
| Forecast Python | 29 titik kalender | `400` dari layanan |
| Timeout panggilan ML | **15 detik** | `503` bila lewat |

Pemilihan menu memakai:

```
unitsLast28Days(menu) = Σ unit menu itu pada 28 hari terakhir (inklusif)
urutkan: unitsLast28Days desc, lalu activeDays desc
```

`activeDays` = jumlah tanggal berbeda yang punya penjualan menu tersebut, bukan jumlah unit.

---

## 9. Insight yang diturunkan dari forecast bahan

Selain deret prediksi, `forecast.service.ts` menghitung empat insight dari deret aktual 120 hari dan stok saat ini.

### 9.1 Pola hari dalam minggu

Memakai 28 hari terakhir (`FORECAST_PATTERN_DAYS`). Untuk setiap hari `d` Senin–Minggu:

```
rata_rata_d = Σ y pada semua tanggal d dalam jendela / jumlah tanggal d itu
```

- `peakWeekday` = rata-rata tertinggi di antara hari yang punya data dan rata-rata > 0.
- `quietWeekday` = rata-rata terendah dengan syarat yang sama.
- Hari tanpa observasi tidak boleh menjadi "paling sepi" secara palsu.

### 9.2 Anomali

Untuk setiap indeks `t ≥ 28`:

```
window   = y_(t−28) … y_(t−1)
expected = mean(window)
sigma    = sqrt( mean( (y_i − expected)² ) )     # simpangan baku populasi
deviasi  = |y_t − expected|
```

Aturan lolos:

- Jendela harus punya **minimal 14 hari dengan nilai > 0**; kalau tidak, dilewati. Tujuannya agar awal pemakaian baru tidak dianggap lonjakan.
- `expected > 0`.
- `deviasi ≥ max(1, 2 × sigma)`.

Arah: `SPIKE` bila `y_t > expected`, `DROP` bila lebih kecil. Hanya **5 anomali terbaru** yang dikembalikan, urut terbaru dulu.

### 9.3 Proyeksi stok

Dari stok saat permintaan dan rata-rata forecast:

```
available      = max(0, onHand − reservedQuantity)
rata_harian    = mean(14 nilai forecast Random Forest)
coverDays      = available / rata_harian            (null bila rata_harian = 0)
stockoutDay    = hari ini (lokal) + floor(coverDays)
targetQuantity = rata_harian × 30                   (RESTOCK_TARGET_COVER_DAYS)
saranBeli      = max(0, targetQuantity − available)
                 EACH → ceil, satuan lain → round3
estimasiBiaya  = round2(saranBeli × averageUnitCost)
```

Semua insight ini **tidak** menulis stok dan tidak membuat purchase order. `advisory` di respons menyatakan hal itu secara eksplisit.

---

## 10. Aturan restock (bukan ML)

`restock-rules.ts` sengaja berbasis aturan supaya keputusan beli tetap bisa dijelaskan tanpa model.

| Konstanta | Nilai | Arti |
| --- | ---: | --- |
| `RESTOCK_DEMAND_WINDOW_DAYS` | **28** | Jendela pemakaian untuk rata-rata harian |
| `RESTOCK_LEAD_TIME_DAYS` | **7** | Perkiraan waktu barang datang |
| `RESTOCK_TARGET_COVER_DAYS` | **30** | Stok yang ingin dicapai setelah pembelian |

Jendela pemakaian memakai **28 hari lokal penuh sampai kemarin** (`today − 28` s.d. `today`, eksklusif hari ini).

Per bahan aktif:

```
available      = max(0, onHand − reservedQuantity)
rata_harian    = consumedInWindow / 28
coverDays      = available / rata_harian            (null bila rata_harian = 0)
```

Status:

1. **URGENT** bila `coverDays < 7` — stok habis sebelum barang datang.
2. **REORDER** bila `reorderLevel > 0` dan `available ≤ reorderLevel`.
3. Selain itu tidak disarankan. Tanpa `reorderLevel`, sistem tidak mengarang saran hanya karena stok nol.

Jumlah yang disarankan:

```
targetQuantity = rata_harian > 0 ? rata_harian × 30 : reorderLevel
suggested      = max(0, targetQuantity − available)
                 EACH → ceil, satuan lain → round3
estimasiBiaya  = round2(suggested × averageUnitCost)
```

Urutan keluaran: `URGENT` dulu, lalu `REORDER`, lalu kode bahan. `getItemUsage` memakai jendela dan rumus rata-rata yang sama, tetapi mengembalikan **semua** bahan aktif tanpa aturan status — dipakai agar daftar forecast bisa tampil tanpa memanggil ML berkali-kali.

---

## 11. Endpoint

Semua endpoint di bawah `AuthGuard` + `OwnerGuard` dan otomatis dibatasi ke outlet pengguna. Prefix global: `/api/v1`.

| Endpoint | Query | Mesin |
| --- | --- | --- |
| `GET /analytics/forecast` | `inventoryItemId` (UUID, wajib) | RF bahan |
| `GET /analytics/sales-forecast` | `limit` 1–5, default 3 | RF menu |
| `GET /analytics/restock-suggestions` | — | Aturan restock |
| `GET /analytics/item-usage` | — | Stok + pemakaian 28 hari |
| `GET /analytics/sales-daily`, `menu-monthly`, `stock-consumption`, `freshness` | `from`, `to` | Warehouse, tanpa ML |

Bentuk respons penting:

| Field | Isi |
| --- | --- |
| `history` | `days[]`, `quantities[]`/`units[]`, `unit`; deret aktual padat 120 hari |
| `evaluation` | `randomForest`, `movingAverage7`, `movingAverage28` + `horizonDays: 14`, `folds: 3` |
| `forecast` | `days[]` 14 tanggal, `randomForest[]`, `movingAverage7[]`, `movingAverage28[]` |
| `insights` | `weekdayPattern`, `peakWeekday`, `quietWeekday`, `anomalies`, `stock`, `advisory` |
| `menus[]` (sales) | `forecastTotalUnits`, `averageDailyUnits`, `activeDays`, `history`, `evaluation`, `forecast` |
| `skipped[]` (sales) | Menu dengan riwayat < 14 hari + `reason` |

Deret `history` dikirim agar klien bisa menggambar aktual dan prediksi dalam satu grafik tanpa panggilan kedua.

### Error

| Kondisi | Status |
| --- | --- |
| Body/parameter tidak valid, data kurang | `400` |
| Bahan tidak ada di outlet | `404` |
| Layanan Python tidak terjangkau / gagal / > 15 detik | `503` |

---

## 12. Layanan Python

| Item | Nilai |
| --- | --- |
| File | `apps/ml-forecast/forecast_rf.py` |
| Endpoint | `POST /evaluate` body `{"days": [...], "quantities": [...]}` |
| Mode lain | stdin: `python forecast_rf.py < input.json` |
| Port | `8001` (`ML_FORECAST_PORT`) |
| Host | `127.0.0.1` default; container `0.0.0.0` |
| Dependensi | `scikit-learn==1.8.0`, `numpy==2.3.3`, Python 3.12 |
| Autentikasi | **tidak ada** |

API memanggilnya lewat `ML_FORECAST_URL` (default `http://127.0.0.1:8001`; di Compose harus `http://ml:8001`). Di container API, default itu menunjuk ke container API sendiri sehingga forecast selalu `503` — ini penyebab kegagalan yang paling sering.

Port ML **tidak boleh** dipublikasikan ke host/internet. Ia hanya diakses lewat jaringan Compose. Image berjalan sebagai `nobody`, dan build membutuhkan PyPI (scipy ~35 MB).

Untuk memastikan API benar-benar bisa menjangkau ML, kirim body kosong: respons `400` berarti terjangkau, `UNREACHABLE` berarti belum terhubung.

---

## 13. Data uji dan alat bantu

| Alat | Fungsi |
| --- | --- |
| `npm run analytics:etl` | Menyalin transaksi, event keuangan, dan movement ke warehouse; idempoten (upsert per ID) |
| `cli/forecast-test-seed.ts` | Mengisi data uji untuk endpoint forecast |
| `cli/forecast-scenario-seed.ts` | Skenario dengan pola/naik-turun tertentu |
| `cli/forecast-seed-cleanup.ts` | Membersihkan data uji |
| `apps/api/docs/forecast-seed-staging-quickstart.md` | Langkah seed di staging |
| `apps/api/docs/forecasting-implementation-plan.md` | Rencana awal, metodologi, dan status implementasi |

ETL memakai `analytics.etl_watermark` per outlet dan `job_name`; `GET /analytics/freshness` menampilkan `loadedThrough` dan `lastRunAt`. Jika warehouse belum dimuat sampai kemarin, forecast akan memakai data yang lebih pendek dari yang diasumsikan — cek freshness sebelum menyalahkan model.

---

## 14. Batasan yang harus disebut apa adanya

1. **Pemakaian ≠ permintaan.** `SALE_CONSUMPTION` bisa dipengaruhi stok opname, tumpahan, atau pembuangan. Versi ini tidak memisahkan kehilangan dari penjualan.
2. **Hari libur dan promo belum menjadi fitur.** Kalender libur sudah dicatat lewat `/owner/forecasting-data/holidays`, tetapi belum dibaca model. Promo juga belum.
3. **Belum ada tuning hyperparameter.** 200 pohon, `min_samples_leaf=2`, `random_state=42` adalah konfigurasi tetap.
4. **Metrik evaluasi adalah one-step-ahead**, bukan akurasi 14 hari rekursif. Jangan mengutip MAPE evaluasi sebagai jaminan forecast 14 hari.
5. **MAPE tidak stabil pada volume rendah** dan melewati hari nol; selalu baca bersama `mapeSkippedDays`.
6. **Satu panggilan ML per menu.** `limit=5` berarti lima pelatihan berurutan; latensi bertambah dan tiap panggilan punya timeout 15 detik sendiri.
7. **Verifikasi masih sintetis.** Tes dan verifikasi yang tercatat memakai angka buatan dan data seed skenario; belum ada evaluasi pada riwayat outlet nyata yang panjang.
8. **Random Forest belum tentu menang.** Studi pembanding (Rumah Madu) menunjukkan baseline bisa mengalahkan RF. Jika itu terjadi, laporkan sebagai hasil.
9. **Tidak ada purchase order otomatis.** Restock dan saran beli hanya teks; keputusan tetap di Owner.
10. **Forecast bahan dan forecast menu memakai model yang sama**, hanya targetnya berbeda. Keduanya tidak saling mengoreksi; jumlah bahan yang diprediksi bisa tidak konsisten dengan jumlah menu yang diprediksi.

---

## 15. Peta file

| File | Isi |
| --- | --- |
| `apps/ml-forecast/forecast_rf.py` | Fitur, Random Forest, baseline, walk-forward, metrik, server HTTP |
| `apps/ml-forecast/test_forecast_rf.py` | 15 tes: anti-kebocoran, batas data, MAPE, prediksi, mode HTTP |
| `apps/api/src/analytics/forecast-baseline.ts` | `toDailySeries`, `movingAverageForecast`, `evaluateMovingAverage` |
| `apps/api/src/analytics/forecast.service.ts` | Endpoint bahan, pola mingguan, anomali, proyeksi stok |
| `apps/api/src/analytics/sales-forecast.service.ts` | Pemilihan menu, skip, seri unit, panggilan ML |
| `apps/api/src/analytics/forecast-client.ts` | Satu jalur HTTP + pemetaan error + timeout 15 detik |
| `apps/api/src/analytics/restock.service.ts` | Jendela pemakaian 28 hari, item usage |
| `apps/api/src/analytics/restock-rules.ts` | Aturan URGENT/REORDER, jumlah saran, estimasi biaya |
| `apps/api/src/analytics/local-day.ts` | Timezone outlet, `localIsoDay`, `zonedDayStart`, `addIsoDays` |
| `apps/api/src/analytics/rounding.ts` | `round2`, `round3` |
| `apps/api/src/analytics/analytics-etl.ts` | ETL idempoten + watermark |
| `apps/api/prisma/migrations/20261021100000_bi_analytics_warehouse/migration.sql` | Tabel fakta dan view konsumsi/penjualan |
| `apps/api/src/analytics/analytics.service.ts` | `getConsumptionSeries`, `getMenuDailySeries` |
| `apps/mobile/lib/features/pos/forecast_chart.dart` | Grafik aktual + RF + MA-7/MA-28 |

---

## 16. Ringkasan rumus dalam satu halaman

```
Target bahan:      y_d = −Σ quantity_delta(SALE_CONSUMPTION, local_day = d)
Target menu:       u_d = Σ quantity(order tanpa VOID, local_day = d)
Padat:             hari tanpa baris = 0

Fitur:             X_t = [weekday_t, y_(t−1), mean7_t, mean28_t],  t ≥ 28
Model:             ŷ_t = max(0, mean(200 pohon))
Baseline:          MA_w(t) = mean(y_(t−w) … y_(t−1)),  w ∈ {7, 28}
Forecast:          rekursif 14 hari, RF dilatih sekali
Validasi:          K=3 fold × H=14 hari, walk-forward
Metrik:            MAE, RMSE, MAPE (hari nol dilewati)

Anomali:           |y_t − mean28| ≥ max(1, 2σ), min 14 hari aktif
Stok:              coverDays = available / mean(forecast 14)
Restock URGENT:    coverDays < 7
Restock REORDER:   available ≤ reorderLevel (bila reorderLevel > 0)
Saran beli:        max(0, rata_harian × 30 − available)
```

Semua angka di dokumen ini mengikuti kode per **12 November 2026**. Jika konstanta berubah, perbarui tabel di sini pada commit yang sama.
