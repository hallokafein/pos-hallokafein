# Rencana Implementasi: Prediksi Pemakaian Bahan Baku Kedai

Dokumen ini merencanakan fitur prediksi pemakaian bahan baku per outlet. Sebagian langkah sudah diimplementasikan: baseline rata-rata bergerak, layanan Random Forest di `apps/ml-forecast`, dan endpoint Owner read-only `GET /analytics/forecast` yang memanggil layanan itu lewat HTTP (lihat bagian 12). Versi pertama memakai satu algoritma ML, Random Forest, dan dua baseline rata-rata bergerak untuk pembanding.

## 1. Latar Belakang dan Celah Penelitian

Tiga studi yang sudah ditinjau membandingkan Random Forest dan XGBoost untuk prediksi penjualan:

| Studi | Target | Hasil utama | Celah |
| --- | --- | --- | --- |
| Warung Kopi OI (JATI, 2025) | Penjualan kedai, data Kaggle 6 bulan | Random Forest rata-rata akurasi 64%, XGBoost 62% | Target penjualan, bukan pemakaian bahan. Data bukan dari sistem POS nyata. Memakai akurasi, bukan metrik regresi |
| Rumah Madu (BITS, 2025) | Penjualan produk, 1.699 transaksi | RF MAE 24,35 vs XGBoost 25,50. R² keduanya negatif | Target penjualan, bukan bahan. Model belum mengalahkan baseline rata-rata. Tidak ada validasi multi-jendela |
| Revenue e-commerce (UMB, 2026) | Revenue harian, 1.245 hari | RF MAE Rp283.955 vs XGBoost Rp362.813 | Revenue, bukan kuantitas bahan. Tidak ada konteks outlet fisik |

**Studi tambahan yang perlu diperhitungkan:** *Implementation of XGBoost and Random Forest for Coffee Raw Material Demand Prediction in E-Commerce* (bit-Tech, 2026) memprediksi kebutuhan bahan baku kopi dengan XGBoost dan Random Forest, berdasarkan komposisi produk. Studi ini sangat dekat dengan rencana ini. Saya baru melihat cuplikan pencarian, karena halaman penuh tidak bisa dibuka (403). Bagian metodologi dan hasilnya belum saya baca.

**Celah yang diisi (disesuaikan):** studi di atas memakai data e-commerce dan komposisi produk, bukan data transaksi POS outlet fisik. Belum ada studi yang menggabungkan (a) pemakaian bahan harian per outlet yang diturunkan dari transaksi POS dan resep, (b) perbandingan dengan baseline rata-rata bergerak, dan (c) keputusan pembelian ulang yang dihitung otomatis. Klaim ini perlu dibuktikan dengan pencarian lanjutan sebelum dipakai di skripsi.

## 2. Pertanyaan Penelitian

1. Apakah Random Forest Regressor memberi error pemakaian bahan harian yang lebih kecil daripada rata-rata bergerak, pada data kedai?
2. Fitur apa yang paling berpengaruh pada pemakaian bahan (hari dalam minggu, menu terjual per jenis, promo, stok awal)?
3. Seberapa jauh prediksi bisa dipakai untuk menghitung "stok habis dalam N hari" dibanding aturan tetap yang sudah ada?

## 3. Lingkup Versi Pertama

Dibatasi supaya bisa diverifikasi:

- Satu target: pemakaian harian per bahan per outlet, diambil dari `SALE_CONSUMPTION` di `stock_movements`.
- Tiga metode yang dibandingkan: baseline rata-rata bergerak 7 hari, baseline rata-rata bergerak 28 hari, dan Random Forest Regressor. XGBoost tidak dipakai di versi pertama, supaya satu algoritma ML bisa diverifikasi lebih dulu.
- Output yang direncanakan: prediksi pemakaian harian dan estimasi hari stok habis. Implementasi saat ini mengembalikan prediksi pemakaian 14 hari; estimasi hari stok habis belum dibuat.
- Tidak termasuk: deploy otomatis, pembuatan purchase order, dan prediksi penjualan menu.

## 4. Data dan Fitur

Sumber: tabel yang sudah ada (`stock_movements`, `order_lines`, `orders`). Tidak perlu tabel baru untuk versi pertama.

Satu baris data = satu bahan, satu outlet, satu hari.

| Simbol / fitur | Rumus atau sumber | Catatan implementasi |
| --- | --- | --- |
| `y_t` | Pemakaian bahan pada hari lokal `t` | Target dalam unit dasar bahan per hari; diambil dari `v_stock_consumption_daily.consumed_quantity` |
| `weekday_t` | `date(t).weekday()` | Senin = 0, ..., Minggu = 6; tanggal berasal dari `local_day` outlet. Fitur berupa angka ordinal, bukan one-hot encoding. |
| `lag1_t` | `y_(t-1)` | Pemakaian hari sebelumnya |
| `mean7_t` | `(1/7) × Σ(i=1..7) y_(t-i)` | Rata-rata tujuh hari tepat sebelum hari target |
| `mean28_t` | `(1/28) × Σ(i=1..28) y_(t-i)` | Rata-rata 28 hari tepat sebelum hari target |
| stok, pesanan menu, hari libur/promo | Tidak menjadi fitur model | Belum tersedia di matriks versi ini |

Semua tanggal harian dibangun dalam zona waktu outlet melalui `local_day`. Baris view yang tidak ada untuk suatu tanggal berarti pemakaian nol; `toDailySeries` memadatkan rentang inklusif sehingga setiap tanggal hadir sekali. Ini penting: Random Forest menerima urutan tanggal kontigu, bukan daftar transaksi yang sparse.

**Matriks fitur dan target.** Misalkan deret harian hasil pemadatan adalah `y_0, y_1, ..., y_(N-1)`. Karena jendela terpanjang 28 hari, baris training pertama dibuat untuk `t = 28`. Untuk setiap `t ∈ [28, N-1]`:

`X_t = [weekday_t, y_(t-1), mean7_t, mean28_t]`

`Y_t = y_t`

Dengan demikian matriks desain `X` berdimensi `(N - 28) × 4`, dan vektor target `Y` berdimensi `(N - 28) × 1`. Tidak ada fitur pada baris `t` yang membaca `y_t` atau nilai setelahnya.

| Baris matriks | Target hari | Kolom 1: hari | Kolom 2: lag-1 | Kolom 3: mean-7 | Kolom 4: mean-28 | Target `Y` |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `X_28` | hari ke-28 | `weekday_28` | `y_27` | `(y_21+...+y_27)/7` | `(y_0+...+y_27)/28` | `y_28` |
| `X_29` | hari ke-29 | `weekday_29` | `y_28` | `(y_22+...+y_28)/7` | `(y_1+...+y_28)/28` | `y_29` |
| `X_t` | hari ke-`t` | `weekday_t` | `y_(t-1)` | `(y_(t-7)+...+y_(t-1))/7` | `(y_(t-28)+...+y_(t-1))/28` | `y_t` |

**Contoh jumlah baris pada riwayat 120 hari:** `N = 120`, maka fit Random Forest akhir memakai `120 - 28 = 92` baris (`X` berukuran `92 × 4`, `Y` berukuran `92 × 1`). Jumlah itu bukan jumlah hari kalender yang wajib memiliki konsumsi; tanggal tanpa konsumsi ada di seri dengan `y_t = 0`.

**Contoh angka untuk membentuk baris matriks.** Anggap `y_0..y_29 = 1, 2, ..., 30` unit dan tanggal `t=0` adalah 2026-01-01. Tanggal target indeks 28 adalah Kamis (weekday 3), sedangkan indeks 29 adalah Jumat (weekday 4):

| Target | `weekday_t` | `lag1_t` | `mean7_t` | `mean28_t` | `Y_t` |
| --- | ---: | ---: | ---: | ---: | ---: |
| `t=28` (2026-01-29) | 3 | `y_27 = 28` | `(22+23+24+25+26+27+28)/7 = 25` | `(1+2+...+28)/28 = 14.5` | `y_28 = 29` |
| `t=29` (2026-01-30) | 4 | `y_28 = 29` | `(23+24+25+26+27+28+29)/7 = 26` | `(2+3+...+29)/28 = 15.5` | `y_29 = 30` |

Jadi dua baris pertama matriks (untuk contoh deret ini) adalah `X[0] = [3, 28, 25, 14.5]`, `Y[0] = 29`, lalu `X[1] = [4, 29, 26, 15.5]`, `Y[1] = 30`. Contoh hanya menjelaskan konstruksi fitur, bukan data kedai.

**Random Forest sebagai fungsi matriks.** Untuk setiap baris fitur `x_t`, regresi forest menghasilkan rata-rata prediksi dari `B=200` pohon:

`ŷ_RF(x_t) = (1/B) × Σ(b=1..B) T_b(x_t)`

`T_b(x_t)` adalah nilai rata-rata target training pada leaf pohon ke-`b` yang dicapai oleh `x_t`. Model memakai `min_samples_leaf=2` (minimal dua sampel training pada leaf), dan `random_state=42` untuk membuat proses acak dapat direproduksi. Pohon dilatih ulang pada data training di setiap fold; untuk forecast akhir satu model dilatih ulang menggunakan semua baris training.

**Aturan anti-kebocoran:** semua fitur hanya boleh memakai data sebelum tanggal target. Pada prediksi mendatang, fitur hari berikutnya menggunakan prediksi hari sebelumnya secara rekursif, bukan nilai aktual yang belum diketahui.

## 5. Validasi dan Rumus Metrik

Evaluasi memakai validasi walk-forward berbasis urutan waktu, bukan pembagian acak. Untuk konfigurasi sekarang, panjang horizon `H = 14` hari dan jumlah fold `K = 3`. Untuk seri sepanjang `N` hari, batas awal pengujian fold ke-`k` (indeks `k = 0, 1, 2`) adalah:

`test_start_k = N - (K - k) × H`

Fold menguji rentang `[test_start_k, test_start_k + H)`. Model pada fold itu hanya dilatih dari baris target `t = 28` sampai `t = test_start_k - 1`. Jadi baris validasi tidak masuk ke pelatihan model fold tersebut. Untuk setiap hari uji, fitur memakai aktual yang telah teramati sebelum hari itu; ini evaluasi rolling one-step-ahead. Berbeda dari prediksi mendatang 14 hari, yang harus memakai keluaran prediksi secara rekursif.

| Fold untuk `N=120` | Indeks hari uji | Baris target training | Ukuran matriks training `X` |
| --- | --- | --- | ---: |
| 1 | `78..91` (14 hari) | `28..77` | `50 × 4` |
| 2 | `92..105` (14 hari) | `28..91` | `64 × 4` |
| 3 | `106..119` (14 hari) | `28..105` | `78 × 4` |

Total hasil uji per model adalah `3 × 14 = 42` prediksi. Data minimum kode untuk evaluasi adalah `28 + 1 + 3×14 = 71` hari: satu baris training pertama pada indeks 28 ditambah 42 hari uji. Prediksi 14 hari mendatang sendiri membutuhkan sekurangnya `28 + 1 = 29` hari agar tersedia setidaknya satu baris training.

Untuk aktual `y_i` dan hasil prediksi `ŷ_i` pada `n` hari uji:

- **MAE**: `MAE = (1/n) × Σ(i=1..n) |y_i - ŷ_i|`.
- **RMSE**: `RMSE = sqrt((1/n) × Σ(i=1..n) (y_i - ŷ_i)^2)`.
- **MAPE**: `MAPE = (100/m) × Σ(i:y_i≠0) |(y_i - ŷ_i)/y_i|`, dengan `m` jumlah hari uji yang aktualnya bukan nol. Hari aktual nol dilewati karena pembagian dengan nol tidak terdefinisi. Jika `m=0`, MAPE dikembalikan sebagai `null`; jumlah yang dilewati dilaporkan sebagai `mapeSkippedDays`.
- **R²**: `R² = 1 - Σ(y_i - ŷ_i)² / Σ(y_i - ȳ)²`, dihitung dari 42 prediksi uji gabungan seluruh fold dengan `ȳ` rata-rata aktual pada hari uji. Nilai 1 berarti prediksi sempurna, 0 setara menebak rata-rata, dan nilai negatif berarti lebih buruk dari rata-rata. Jika seluruh aktual identik, `Σ(y_i - ȳ)² = 0` sehingga `R²` dikembalikan sebagai `null`.

**Contoh hitung metrik:** jika aktual `[0, 10, 20]` dan prediksi `[2, 8, 25]`, error absolut `[2, 2, 5]`, maka `MAE=(2+2+5)/3=3`; `RMSE=sqrt((2²+2²+5²)/3)=sqrt(11)≈3.317`. Hari pertama tidak masuk MAPE karena aktual nol. Maka `MAPE=(|10-8|/10 + |20-25|/20)/2 × 100=(20%+25%)/2=22.5%`, dan `mapeSkippedDays=1`.

MAE dan RMSE memakai unit dasar bahan per hari, MAPE dalam persen, dan R² tanpa satuan. Error yang lebih kecil dan R² yang lebih besar (mendekati 1) lebih baik; R² negatif menandakan model kalah dari tebakan rata-rata. Secara keseluruhan error yang lebih kecil lebih baik; metrik tidak membuktikan model baik jika kualitas/kuantitas data sumber buruk. Random Forest dan kedua baseline dinilai pada 42 tanggal uji yang sama. Hasil dilaporkan apa adanya, termasuk jika RF kalah dari baseline.

**Konfigurasi model:** `RandomForestRegressor(n_estimators=200, min_samples_leaf=2, random_state=42)`. Tiap fold dilatih ulang dari awal. Belum ada grid search hyperparameter; konfigurasi ini tetap/fixed dan bukan hasil optimasi.

## 6. Ambang Data

Prediksi hanya ditampilkan jika data memenuhi syarat:

- Kode API mensyaratkan minimal 14 tanggal dengan baris konsumsi (`rows.length >= 14`) dalam rentang 120 hari; jika kurang, permintaan ditolak dengan pesan data belum cukup. Syarat ini menghitung tanggal yang memiliki konsumsi tercatat, bukan jumlah seluruh hari kalender.
- Layanan Python juga mensyaratkan minimal 29 titik kalender (28 hari untuk fitur dan sedikitnya satu baris training) untuk forecast; evaluasi 3 fold × 14 hari memerlukan minimal 71 titik kalender. API mengirim 120 titik kalender yang sudah dipadatkan, tetapi data 120 hari tidak otomatis berarti ada konsumsi aktual setiap hari.
- Respons menyertakan panjang rentang kalender (`historyDays`, biasanya 120) dan batas tanggal. Ini berbeda dari jumlah tanggal dengan konsumsi (`rows.length`). Angka prediksi harus dibaca bersama cakupan data dan metrik evaluasi.

## 7. Keluaran untuk Pemilik

- Pemakaian harian yang diprediksi per bahan.
- Estimasi hari stok habis, dihitung dari prediksi dibagi stok tersisa.
- Rentang error dari validasi (misalnya MAPE hasil cross-validation), supaya pemilik tahu seberapa bisa dipercaya.
- Feature importance dalam bahasa sederhana, misalnya "pemakaian susu naik pada hari Sabtu". Ini tahap lanjut.

## 8. Tahapan Pengerjaan

1. **Ekstraksi dataset (offline).** Buat skrip yang membangun tabel fitur dari data historis. Verifikasi jumlah baris dan tidak ada kebocoran tanggal.
2. **Baseline.** Hitung MAE dan MAPE rata-rata bergerak 7 dan 28 hari. Ini menjadi patokan.
3. **Latih Random Forest.** Jalankan grid search dan validasi time series. Catat hasilnya.
4. **Bandingkan dengan baseline.** Jika Random Forest mengalahkan baseline dengan error lebih kecil, pakai itu. Jika tidak, laporkan sebagai temuan.
5. **Integrasi.** Sajikan hasil lewat endpoint Owner read-only `GET /analytics/forecast?inventoryItemId=...`, mengikuti pola `/analytics/restock-suggestions`. Layanan Python dipanggil lewat HTTP (`ML_FORECAST_URL`, default `http://127.0.0.1:8001`).
6. **Uji.** Tes unit untuk fitur dan validasi, plus uji endpoint dengan sesi Owner.

## 9. Risiko

- **Data sedikit.** Banyak bahan mungkin belum punya 14 hari data. Ambang di bagian 6 mencegah angka yang menyesatkan.
- **Model tidak mengalahkan baseline.** Ini mungkin terjadi, sama seperti Rumah Madu. Rencana ini menerimanya sebagai hasil yang valid.
- **Kebocoran data.** Fitur yang memakai data masa depan akan membuat hasil terlihat terlalu bagus. Bagian 4 dan 5 mengatur ini.
- **Konsumsi tidak sama dengan permintaan.** Pemakaian bisa dipengaruhi stok opname atau pembuangan. Versi pertama tidak memisahkan ini.

## 9A. Kebaruan dari Sisi BI

Data warehouse dan ETL idempoten bukan kebaruan. Kebaruannya ada pada rantai dari transaksi POS sampai keputusan beli bahan:

1. **Pemakaian bahan turunan resep di warehouse.** Konsumsi per bahan dihitung dari komposisi menu tiap order, lalu disimpan sebagai fakta harian per outlet dan per bahan (`v_stock_consumption_daily` sudah ada sebagai dasar). Target prediksi tidak butuh input manual.
2. **Keluaran yang langsung bisa diverifikasi pemilik.** Hasil BI berupa saran beli dengan alasan dan estimasi biaya, bukan hanya grafik. Saran restock berbasis aturan sudah ada di `restock-rules.ts` dan bisa dijadikan baseline.
3. **Evaluasi pada data outlet nyata.** Penelitian yang ditemukan memakai data Kaggle, simulasi, atau e-commerce. Data POS nyata lebih kuat, meski jumlahnya terbatas.

**Pembanding BI yang ditemukan:**
- *Perancangan Dashboard BI Power BI untuk Tren Penjualan (Coffee Shop XYZ)*, JCSAI 2026. Deskriptif, data Kaggle, tanpa prediksi dan tanpa bahan baku.
- *Implementasi Data Warehouse dan BI untuk industri restoran*, UPJ 2026. Belum bisa dibuka (error 523).

**Batasan:** kebaruan belum diuji. Pencarian dilakukan terbatas, dan dua penelitian pembanding belum dibaca utuh. Restock saat ini berbasis aturan, sehingga perbandingan model ML harus memakai aturan ini sebagai baseline.

## 10. Catatan untuk Penulisan

- Sebutkan bahwa Warung Kopi OI memakai data Kaggle.
- Jangan menulis bahwa salah satu algoritma "terbukti lebih baik". Hasil ketiga studi berbeda dan selisihnya kecil.
- Thesis Mercu Buana baru dibaca dari abstrak. Bab metodologi perlu dibaca sebelum dikutip.

## 11. Daftar Referensi dan Status Pembacaan

Status ini berlaku per tanggal penyusunan dokumen. **Tidak ada jurnal yang sudah diunduh ke repo.** Semua klaim yang merujuk referensi di bawah ini harus diverifikasi terhadap isi lengkap sebelum dikutip.

| # | Referensi | Sumber | Status baca |
| --- | --- | --- | --- |
| 1 | Perancangan Dashboard BI Power BI untuk Analisis Tren Penjualan (Coffee Shop XYZ), JCSAI 2026 | https://ruangjurnal.or.id/index.php/jcsai/article/view/285 | Hanya abstrak |
| 2 | Implementasi BI Berbasis Data Warehouse dan OLAP, Jumek 2026 | https://ukitoraja.id/index.php/jumek/article/view/787 | Hanya cuplikan pencarian |
| 3 | Implementasi Data Warehouse dan BI untuk industri restoran, UPJ 2026 | https://eprints.upj.ac.id/id/eprint/13148/ | Gagal dibuka (error 523) |
| 4 | Perancangan Data Mart untuk Manajemen Data Penjualan, INTECOM 2024 | https://journal.ipm2kpe.or.id/index.php/INTECOM/article/view/12875 | Hanya cuplikan pencarian |
| 5 | M. Huang, G. P. Insany, A. Fergina, Implementation of XGBoost and Random Forest for Coffee Raw Material Demand Prediction in E-Commerce, bit-Tech 9(1), 2026, hlm. 495–506, doi:10.32877 | https://jurnal.kdi.or.id/index.php/bt/article/view/3925 | Judul, sitasi, dan cuplikan. Halaman penuh diblokir (403) |
| 6 | Integrating Forecasting and Inventory Decisions at IKEA Food, INFORMS Interfaces, 2025/2026 | https://pubsonline.informs.org/doi/10.1287/inte.2025.0307 | Hanya abstrak. Halaman diblokir (403) |

Catatan:
- Referensi 5 dan 6 adalah pembanding terkuat untuk klaim kebaruan di bagian 1 dan 9A. Keduanya perlu dibaca penuh sebelum klaim dipertahankan.
- Referensi 1 sampai 4 hanya relevan untuk bagian BI. Referensi 1 dan 3 paling dekat dengan UMKM dan restoran.
- Sistem komersial (Strong, Altametrics, Supy, Meez) bukan referensi akademik, tetapi menunjukkan bahwa prediksi bahan dari POS dan resep sudah dipakai di industri.

## 12. Status Implementasi Forecasting

Baseline, ekstraksi deret, evaluasi historis, prediksi 14 hari mendatang, endpoint Owner, dan layar Forecast Flutter telah diimplementasikan. Validasi database nyata dan evaluasi dengan data outlet nyata masih belum dilakukan.

**Yang ada di kode**
- `apps/api/src/analytics/forecast-baseline.ts`: fungsi murni, tanpa I/O.
  - `movingAverageForecast(history, window)`: rata-rata `window` hari terakhir. Jika riwayat lebih pendek, memakai seluruh riwayat. Mengembalikan null jika riwayat kosong.
  - `evaluateMovingAverage(series, window)`: walk-forward. Prediksi hari `t` hanya memakai `series[0..t-1]`, sehingga tidak ada kebocoran. Mengembalikan `forecastedDays`, `mae`, `mape`, dan `mapeSkippedDays`.
- MAPE melewati hari dengan pemakaian aktual 0, karena persentase tidak terdefinisi. Jika semua aktual nol, MAPE bernilai null.
  - `toDailySeries(rows, fromDay, toDay)`: mengubah baris sparse dari view menjadi deret harian lengkap. Hari tanpa baris dianggap 0, karena view hanya mencatat hari dengan konsumsi.
- `apps/api/src/analytics/forecast-baseline.spec.ts`: 10 tes dengan nilai yang bisa dihitung tangan.
- `analytics.service.ts`: `getConsumptionSeries(outletId, inventoryItemId, range)` membaca deret pemakaian per bahan dari `v_stock_consumption_daily`. Hasilnya sparse dan perlu diisi dengan `toDailySeries`. Tesnya memakai mock Prisma di `analytics.service.spec.ts`.

**Verifikasi**
- `npm test -- src/analytics/forecast-baseline`: 10/10 lulus, exit 0.
- `npx tsc --noEmit -p tsconfig.json`: exit 0.
- `npx eslint` pada dua file baru: exit 0.

**Endpoint Owner read-only**
- `GET /analytics/forecast?inventoryItemId=...` (`AuthGuard` + `OwnerGuard`, dibatasi ke outlet pengguna).
- `forecast.service.ts` mengambil deret maksimum 120 hari kalender dari `getConsumptionSeries`, mengisi hari tanpa baris menjadi nol, lalu memanggil `POST {ML_FORECAST_URL}/evaluate` (default `http://127.0.0.1:8001`). Respons menyertakan evaluasi historis 3 × 14 hari dan forecast rekursif 14 hari mendatang; prediksi Random Forest dan baseline rata-rata bergerak 7/28 hari disajikan terpisah. API juga mensyaratkan setidaknya 14 tanggal sparse dengan konsumsi tercatat sebelum request dikirim ke Python.
- Error: 400 dari layanan Python menjadi `BadRequest`; layanan tidak terjangkau atau gagal menjadi `ServiceUnavailable`.
- Layanan Python dijalankan dengan `python forecast_rf.py serve` (bind host dari `ML_FORECAST_HOST`, default `127.0.0.1`; port dari `ML_FORECAST_PORT`, default 8001). Mode stdin tetap berjalan. Layanan belum punya autentikasi; untuk deployment container set `ML_FORECAST_HOST=0.0.0.0` dan jangan pernah mempublikasikan port ini ke internet. Image-nya dibangun dari `apps/ml-forecast/Dockerfile`, dan API diarahkan lewat `ML_FORECAST_URL` (mis. `http://ml:8001`).
- Respons juga memuat `history` (`days`, `quantities`, `unit`) berisi deret aktual padat 120 hari, supaya aplikasi bisa menggambar aktual dan prediksi dalam satu grafik tanpa panggilan kedua.
- `insights` dihitung dari deret yang sama ditambah stok bahan: rata-rata per hari dalam minggu (28 hari terakhir), hari paling ramai/sepi, anomali (selisih minimal 1 unit dan 2 simpangan baku dari rata-rata bergerak 28 hari; dibutuhkan minimal 14 hari aktif agar awal pemakaian tidak dianggap anomali), serta proyeksi stok (stok tersedia, hari cakupan, perkiraan tanggal habis, saran beli ke target 30 hari, estimasi biaya). Semua bersifat advisory dan tidak menulis stok.
- `sales-forecast` (`GET /analytics/sales-forecast?limit=1..5`, default 3): prediksi unit per menu dari `analytics.fact_sale_line`, memakai layanan Python yang sama lewat `callForecastService`. Menu dengan kurang dari 14 hari penjualan masuk `skipped`, bukan dipaksa diprediksi. Satu panggilan ML per menu. Setiap menu menyertakan `history` (`days`, `units`) berisi unit aktual padat 120 hari, sehingga klien dapat membandingkan aktual dengan prediksi dalam satu grafik.
- `forecast-client.ts`: satu jalur HTTP ke layanan Python untuk kedua endpoint, termasuk pemetaan `400` → `BadRequest` dan layanan tidak terjangkau → `503`.
- `forecast.service.spec.ts`: 10 tes (deret padat, history, pola mingguan, anomali, proyeksi stok, 404 bahan, validasi, pemetaan error). `sales-forecast.service.spec.ts`: 2 tes (pemilihan menu terlaris dan aturan skip). `forecast_rf.py` punya batas evaluasi historis `LONG_WINDOW + 1 + folds * horizon` (71 hari) dan batas prediksi 29 hari, dengan tes batas untuk masing-masing.

**Tampilan Flutter**
- `forecast_chart.dart`: painter garis aktual 28 hari terakhir (area) + Random Forest putus-putus + MA-7/MA-28, legenda dan satuan, label sumbu tanggal (hari pertama, hari terakhir riwayat, hari terakhir prediksi) serta skala unit minimum/maksimum untuk grafik per menu; tanpa library chart tambahan. Caption tiap menu menyebut rentang tanggal dan puncak aktual maupun prediksi secara terpisah.
- Tab Forecast menampilkan grafik, total prediksi 14 hari dan rata-rata harian dengan satuan, kartu stok/pola/anomali, prediksi penjualan menu (setiap menu punya grafik aktual 28 hari + prediksi 14 hari, MA-7, MA-28), lalu tabel 14 hari dan metrik evaluasi.

**Belum ada**
- Verifikasi `getConsumptionSeries` terhadap PostgreSQL nyata. Query baru diuji dengan mock Prisma. Percobaan ke database uji (port 5433, sesuai README) gagal karena autentikasi ditolak dengan kredensial di README, sehingga SQL view belum dijalankan.
- Forecast bahan sudah diverifikasi di staging 2026-10-26 (HTTP 200 setelah service `ml` dijalankan). Kedua endpoint sudah diuji lewat HTTP lokal dengan PostgreSQL sementara + seed skenario + layanan ML asli, tetapi belum lewat HTTP staging dan insight belum diuji dengan data outlet nyata.
- Evaluasi pada data outlet nyata atau data uji PostgreSQL. Tes hanya memakai angka buatan.

**Layanan Random Forest (`apps/ml-forecast`)**
- `forecast_rf.py`: fitur hari dalam minggu, pemakaian kemarin, rata-rata 7 dan 28 hari. Fitur hanya memakai data sebelum hari target.
- `evaluate(days, quantities)`: walk-forward dengan 3 jendela uji, 14 hari per jendela. Model dilatih ulang di tiap jendela. Baseline 7 dan 28 hari diuji di hari yang sama, dengan metrik yang dihitung seperti di TypeScript.
- `test_forecast_rf.py`: 15 tes `unittest` (anti-kebocoran, validasi input, batas data minimum, MAPE, prediksi mendatang, dan mode HTTP). Jalankan dengan `py -3 -m unittest test_forecast_rf`. Hasil: 15/15 lulus.
- `requirements.txt`: scikit-learn 1.8.0 dan numpy 2.3.3, versi yang dipakai saat verifikasi.
- `Dockerfile`: `python:3.12-slim`, memasang `requirements.txt`, menjalankan `python forecast_rf.py serve` sebagai `nobody`, dengan `ML_FORECAST_HOST=0.0.0.0` dan `ML_FORECAST_PORT=8001`. Port tidak dipublikasikan ke host.

**Deployment container (staging dan produksi)**

Service `ml` ditambahkan ke Compose yang dipakai API. Konteks build menyesuaikan folder kode di server (`./app` pada contoh ini — samakan dengan folder repo di server tersebut):

```yaml
services:
  ml:
    build:
      context: ./app/apps/ml-forecast
    restart: unless-stopped
    environment:
      ML_FORECAST_HOST: 0.0.0.0
      ML_FORECAST_PORT: "8001"
    healthcheck:
      test: ["CMD", "python", "-c", "import socket;socket.create_connection(('127.0.0.1',8001),2).close()"]
      interval: 30s
      timeout: 5s
      retries: 5
```

Service `api` harus diberi `ML_FORECAST_URL: http://ml:8001`; tanpa itu API memakai default `http://127.0.0.1:8001` yang di dalam container API menunjuk ke container API sendiri, sehingga `GET /analytics/forecast` selalu `503`.

Verifikasi bahwa API benar-benar dapat menjangkau layanan ML (respons `400` berarti terjangkau, karena body uji tidak valid; `UNREACHABLE` berarti belum terhubung):

```bash
sudo docker compose build ml && sudo docker compose up -d ml && sudo docker compose ps ml
sudo docker compose exec api node -e "const u=process.env.ML_FORECAST_URL||'http://127.0.0.1:8001';fetch(u+'/evaluate',{method:'POST',headers:{'content-type':'application/json'},body:'{}'}).then(r=>console.log('HTTP',r.status)).catch(e=>console.log('UNREACHABLE',e.message))"
```

Build memerlukan akses PyPI (scipy ~35 MB) dan hasil image sekitar 400–600 MB. Jangan pernah menambahkan `ports:` untuk service ini; API menjangkaunya lewat jaringan Compose.

**Catatan metodologi**
- Evaluasi endpoint menghitung baseline 7/28 hari pada rentang uji walk-forward yang sama dengan RF. Fungsi baseline TypeScript (`evaluateMovingAverage`) adalah helper terpisah dan saat ini bukan sumber metrik yang dikembalikan endpoint forecast.
- Verifikasi Random Forest hanya memakai data sintetis. Angkanya belum menunjukkan apa pun tentang kedai.

## 13. Rumus dan Alur Prediksi

Bagian ini menjelaskan definisi target, pembentukan matriks, evaluasi, metrik, dan prediksi ke depan dari transaksi POS sampai angka keluaran. Rumus indeks matriks memakai indeks 0-based seperti array Python. Jangka 120 hari dihitung dengan tanggal format UTC di API lalu dipakai sebagai batas `local_day` pada view outlet; dekat tengah malam UTC tanggal terakhir dapat berbeda dari tanggal kalender outlet. Uji staging perlu memastikan rentang tanggal tersebut sesuai kebutuhan operasional outlet.

**Langkah 1: Sumber pemakaian.** Setiap penjualan menurunkan bahan lewat resep. Pengurangan ini dicatat sebagai gerakan stok bertanda negatif (`quantity_delta < 0`) dengan jenis `SALE_CONSUMPTION` di `stock_movements`. ETL (`npm run analytics:etl`) menyalinnya ke `analytics.fact_stock_movement` dan mengubah timestamp ke tanggal lokal outlet. View `analytics.v_stock_consumption_daily` menghitung target positif: `y_(outlet,item,day) = -Σ quantity_delta` untuk seluruh gerakan `SALE_CONSUMPTION` pada outlet, bahan, dan `local_day` tersebut. Semua nilai tetap dalam unit dasar bahan.

**Langkah 2: Deret harian.** View hanya menyimpan hari yang ada pemakaian. `getConsumptionSeries` mengambil baris itu dari view untuk rentang 120 hari kalender, lalu `toDailySeries` (TypeScript) membuat satu nilai untuk setiap tanggal inklusif. Hari tanpa baris diisi `0`. `historyDays` adalah panjang rentang kalender (120), sedangkan `rows.length` adalah jumlah tanggal sparse dengan konsumsi tercatat dan dipakai API untuk syarat minimal 14 hari aktif. Keduanya bukan angka yang sama.

**Langkah 3: Baseline rata-rata bergerak.** Prediksi satu langkah untuk hari `t` adalah `MA_w(t) = (1/w) × Σ(i=t-w..t-1) y_i`, dengan `w ∈ {7,28}`. Untuk evaluasi historis, `y_i` adalah aktual sebelumnya. Untuk forecast mendatang, aktual diganti dengan prediksi MA-w baseline sendiri setelah melewati akhir sejarah. Baseline ini adalah pembanding wajib.

**Langkah 4: Random Forest.** Untuk target hari `t`, vektor fitur adalah `X_t = [weekday_t, y_(t-1), (1/7)Σ(i=t-7..t-1)y_i, (1/28)Σ(i=t-28..t-1)y_i]`; target `Y_t = y_t`. Hari dalam minggu memakai Senin = 0 sampai Minggu = 6. Dengan riwayat 120 hari, matriks training akhir mempunyai 92 baris dan 4 kolom fitur. `RandomForestRegressor` memakai `n_estimators=200`, `min_samples_leaf=2`, dan `random_state=42`; prediksi regresi forest adalah rata-rata nilai dari 200 pohon. Fitur hanya membaca hari sebelum target, sehingga tidak ada target leakage.

**Langkah 5: Validasi walk-forward.** Data dibagi menjadi 3 jendela uji, masing-masing 14 hari, berurutan dari yang paling lama. Pada setiap jendela, model hanya dilatih dengan baris target yang mendahului jendela tersebut; untuk setiap tanggal uji, fitur menggunakan observasi aktual sebelum tanggal itu. Ini evaluasi rolling one-step-ahead, bukan simulasi prediksi 14 hari tanpa aktual baru. Pada 120 hari, indeks uji ialah 78–91, 92–105, dan 106–119. Evaluasi memerlukan minimal `28 + 1 + 3 × 14 = 71` titik kalender: satu baris training pertama pada indeks 28 ditambah 42 hari uji.

**Langkah 6: Metrik.** Ketiga model (Random Forest, rata-rata 7 hari, rata-rata 28 hari) dinilai dengan MAE, RMSE, dan MAPE pada hari uji yang sama. MAPE melewati hari dengan pemakaian aktual 0, karena persentase tidak terdefinisi. Jumlah hari yang dilewati dilaporkan terpisah.

**Prediksi masa depan 14 hari:** setelah evaluasi, layanan melatih satu model Random Forest memakai semua baris yang tersedia dari 120 hari riwayat (`X: 92 × 4`, `Y: 92 × 1` bila semua 120 tanggal dikirim). Definisikan indeks deret yang diperluas `z_0..z_(N+13)`: `z_t = y_t` untuk `0 ≤ t < N`, dan `z_t = ŷ_t` untuk prediksi pada tanggal setelah riwayat. Untuk horizon `h = 1..14`, indeks target `t = N+h-1`, tanggal target = tanggal terakhir + `h`, dan:

`x_t = [weekday_t, z_(t-1), (1/7) × Σ(j=t-7..t-1) z_j, (1/28) × Σ(j=t-28..t-1) z_j]`

`ŷ_RF_t = max(0, (1/200) × Σ(b=1..200) T_b(x_t))`

Model RF dilatih sekali pada seluruh matriks historis. Setelah memprediksi `ŷ_RF` untuk hari pertama, nilai tersebut dimasukkan ke riwayat RF dan menjadi lag/rata-rata fitur hari berikutnya. Model tidak dilatih ulang pada setiap langkah horizon; proses rekursif dapat membuat error terakumulasi.

Dua baseline dibuat dengan riwayat terpisah dan masing-masing memasukkan prediksinya sendiri ke langkah selanjutnya. Untuk `w ∈ {7,28}` dan indeks target `t = N+h-1`:

`ŷ_MA_w_t = (1/w) × Σ(j=t-w..t-1) z_(w,j)`

`z_(w,j)` adalah aktual `y_j` pada masa lalu, dan prediksi MA-w pada hari masa depan sebelumnya. MA-7 dan MA-28 tidak memakai prediksi RF sebagai input. Prediksi RF dibatasi minimum nol karena pemakaian fisik tidak negatif; baseline rata-rata juga non-negatif jika nilai historisnya non-negatif. Respons mengembalikan 14 tanggal dan tiga vektor nilai sejajar per tanggal. Ini estimasi pemakaian, bukan jumlah pembelian atau tanggal stok habis.

Evaluasi historis mengukur error pada data lampau, sedangkan forecast adalah estimasi masa depan; hasil evaluasi bukan jaminan kebutuhan aktual.

**Batasan yang harus disebutkan saat menjelaskan:**
- Kalender hari libur sudah dicatat lewat `/owner/forecasting-data/holidays`, tetapi belum dipakai sebagai fitur model. Promo belum dicatat sebagai fitur.
- Endpoint Python mengevaluasi Random Forest dan baseline 7/28 hari pada tanggal uji yang sama. Helper baseline TypeScript terpisah (`evaluateMovingAverage`) tidak dipakai untuk metrik tersebut.
- Estimasi hari stok habis belum diimplementasikan. Endpoint mengembalikan prediksi pemakaian harian 14 hari, bukan tanggal stok habis.
- Layanan Python sudah dihubungkan ke API lewat HTTP (lihat bagian 12), tetapi belum diuji end-to-end dengan database nyata.
- Angka saat ini belum berasal dari data kedai nyata, karena data warehouse baru berisi satu hari.
- Baseline ini adalah pembanding wajib. Jika model ML tidak mengalahkannya, itu tetap dilaporkan sebagai hasil.
