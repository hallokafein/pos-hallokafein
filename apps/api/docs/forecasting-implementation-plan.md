# Rencana Implementasi: Prediksi Pemakaian Bahan Baku Kedai

Dokumen ini merencanakan fitur prediksi pemakaian bahan baku per outlet. Sebagian langkah sudah diimplementasikan: baseline rata-rata bergerak, layanan Random Forest di `apps/ml-forecast`, dan endpoint Owner read-only `GET /analytics/forecast` yang memanggil layanan itu lewat HTTP (lihat bagian 12). Versi pertama hanya memakai satu model ML, yaitu Random Forest.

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
- Dua model: rata-rata bergerak 7 dan 28 hari (baseline), dan Random Forest Regressor. XGBoost tidak dipakai di versi pertama, supaya satu algoritma ML bisa diverifikasi lebih dulu.
- Output: prediksi pemakaian harian dan estimasi hari stok habis.
- Tidak termasuk: deploy otomatis, pembuatan purchase order, dan prediksi penjualan menu.

## 4. Data dan Fitur

Sumber: tabel yang sudah ada (`stock_movements`, `order_lines`, `orders`). Tidak perlu tabel baru untuk versi pertama.

Satu baris data = satu bahan, satu outlet, satu hari.

| Fitur | Sumber | Catatan |
| --- | --- | --- |
| Hari dalam minggu | tanggal | Hari lokal outlet |
| Rata-rata pemakaian 7 hari terakhir | `SALE_CONSUMPTION` | Hanya data sebelum hari target |
| Rata-rata pemakaian 28 hari terakhir | `SALE_CONSUMPTION` | Sama dengan aturan restock yang sudah ada |
| Stok awal hari itu | `stock_movements` | Saldo sebelum transaksi hari itu |
| Jumlah porsi menu yang memakai bahan | `order_lines` | Dihitung lewat resep. Fitur tahap lanjut |
| Hari libur dan promo | belum tercatat | Tidak tersedia. Tidak dipakai di versi pertama |

**Aturan anti-kebocoran:** semua fitur hanya boleh memakai data sebelum tanggal target.

## 5. Validasi

- Pembagian waktu, bukan acak. Data lama untuk latih, data terbaru untuk uji.
- Time series cross-validation dengan beberapa jendela (misalnya 3 jendela uji bergerak), supaya hasil tidak bergantung pada satu titik pemisahan. Ini pembeda dari ketiga studi.
- Metrik: MAE, RMSE, dan MAPE. Akurasi tidak dipakai.
- Setiap model harus dibandingkan dengan baseline. Jika model tidak mengalahkan rata-rata bergerak, hasilnya dilaporkan apa adanya.
- Grid search hyperparameter Random Forest dicatat, supaya perbandingan dengan baseline bisa direproduksi.

## 6. Ambang Data

Prediksi hanya ditampilkan jika data memenuhi syarat:

- Minimal 14 hari pemakaian tercatat untuk bahan tersebut. Di bawah itu, tampilkan "data belum cukup".
- Setiap angka prediksi harus disertai jumlah hari data yang dipakai, misalnya "berdasarkan 45 hari data".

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

## 12. Status Implementasi: Baseline Rata-rata Bergerak

Langkah 2 di bagian 8 sudah diimplementasikan sebagian.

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
- `forecast.service.ts` mengambil deret 120 hari dari `getConsumptionSeries`, mengisi hari kosong dengan nol, lalu memanggil `POST {ML_FORECAST_URL}/evaluate` (default `http://127.0.0.1:8001`).
- Error: 400 dari layanan Python menjadi `BadRequest`; layanan tidak terjangkau atau gagal menjadi `ServiceUnavailable`.
- Layanan Python dijalankan dengan `python forecast_rf.py serve` (port dari `ML_FORECAST_PORT`, default 8001). Mode stdin tetap berjalan. Layanan belum punya autentikasi dan hanya mendengarkan di `127.0.0.1`.
- `forecast.service.spec.ts`: 4 tes dengan `fetch` yang di-mock. `forecast_rf.py` punya batas data minimum `LONG_WINDOW + 1 + folds * horizon` (71 hari) dengan tes batas tepat.

**Belum ada**
- Verifikasi `getConsumptionSeries` terhadap PostgreSQL nyata. Query baru diuji dengan mock Prisma. Percobaan ke database uji (port 5433, sesuai README) gagal karena autentikasi ditolak dengan kredensial di README, sehingga SQL view belum dijalankan.
- Verifikasi end-to-end: API NestJS dan layanan Python belum dijalankan bersamaan dengan data nyata.
- Evaluasi pada data outlet nyata atau data uji PostgreSQL. Tes hanya memakai angka buatan.

**Layanan Random Forest (`apps/ml-forecast`)**
- `forecast_rf.py`: fitur hari dalam minggu, pemakaian kemarin, rata-rata 7 dan 28 hari. Fitur hanya memakai data sebelum hari target.
- `evaluate(days, quantities)`: walk-forward dengan 3 jendela uji, 14 hari per jendela. Model dilatih ulang di tiap jendela. Baseline 7 dan 28 hari diuji di hari yang sama, dengan metrik yang dihitung seperti di TypeScript.
- `test_forecast_rf.py`: 12 tes `unittest` (anti-kebocoran, validasi input, batas data minimum, MAPE, mode HTTP). Jalankan dengan `py -3 -m unittest test_forecast_rf`. Hasil: 12/12 lulus.
- `requirements.txt`: scikit-learn 1.8.0 dan numpy 2.3.3, versi yang dipakai saat verifikasi.

**Catatan metodologi**
- Baseline TypeScript dan layanan Python sama-sama memakai 1 jendela uji per panggilan. Validasi multi-jendela (bagian 5) baru ada di sisi Python, sehingga perbandingan adil belum bisa dilakukan sampai baseline juga dijalankan dengan jendela yang sama.
- Verifikasi Random Forest hanya memakai data sintetis. Angkanya belum menunjukkan apa pun tentang kedai.

## 13. Cara Kerja Prediksi

Bagian ini menjelaskan alur dari transaksi POS sampai angka prediksi. Tujuannya agar bisa dijelaskan ulang dan direproduksi.

**Langkah 1: Sumber pemakaian.** Setiap penjualan menurunkan bahan lewat resep. Pengurangan ini dicatat sebagai gerakan stok dengan jenis `SALE_CONSUMPTION` di `stock_movements`. ETL (`npm run analytics:etl`) menyalinnya ke `analytics.fact_stock_movement`. View `analytics.v_stock_consumption_daily` lalu menjumlahkan pemakaian per outlet, per hari lokal, dan per bahan.

**Langkah 2: Deret harian.** View hanya menyimpan hari yang ada pemakaian. `getConsumptionSeries` mengambil baris itu dari view, lalu `toDailySeries` (TypeScript) mengubahnya menjadi deret harian lengkap. Hari tanpa baris diisi 0. Tanpa langkah ini, hari kosong akan terlewat dan rata-rata menjadi terlalu tinggi.

**Langkah 3: Baseline rata-rata bergerak.** Prediksi untuk hari t adalah rata-rata pemakaian `window` hari sebelumnya, dengan `window` = 7 atau 28. Baseline ini adalah pembanding wajib.

**Langkah 4: Random Forest.** Setiap hari t dijelaskan oleh empat fitur, semuanya dihitung hanya dari hari sebelum t:
- hari dalam minggu (Senin = 0)
- pemakaian hari sebelumnya
- rata-rata 7 hari terakhir
- rata-rata 28 hari terakhir

Model `RandomForestRegressor` dengan 200 pohon, `min_samples_leaf=2`, dan `random_state=42`. Targetnya adalah pemakaian hari t.

**Langkah 5: Validasi walk-forward.** Data dibagi menjadi 3 jendela uji, masing-masing 14 hari, berurutan dari yang paling lama. Untuk setiap jendela, model hanya dilatih dengan data sebelum jendela itu, lalu memprediksi setiap hari di dalamnya. Data uji tidak pernah ikut dilatih. Jumlah minimum data adalah 28 + 3 × 14 = 70 hari.

**Langkah 6: Metrik.** Ketiga model (Random Forest, rata-rata 7 hari, rata-rata 28 hari) dinilai dengan MAE, RMSE, dan MAPE pada hari uji yang sama. MAPE melewati hari dengan pemakaian aktual 0, karena persentase tidak terdefinisi. Jumlah hari yang dilewati dilaporkan terpisah.

**Frekuensi prediksi (keputusan terbuka):**
- *Evaluasi (sudah ada di kode):* prediksi dihitung per hari uji t, memakai data sampai t-1. Model dilatih ulang 3 kali, sekali per jendela uji 14 hari. Baseline rata-rata bergerak juga dihitung per hari.
- *Penggunaan nyata (belum ada):* belum diputuskan. Pilihan yang diusulkan:
  - Harian: setiap pagi, prediksi pemakaian hari itu dan estimasi hari habis, memakai data sampai kemarin.
  - Pelatihan ulang mingguan: prediksi tetap harian, tetapi model dilatih ulang seminggu sekali.
- Pilihan ini perlu diputuskan setelah ada data nyata untuk diuji.

**Batasan yang harus disebutkan saat menjelaskan:**
- Fitur hari libur dan promo belum ada, karena belum tercatat di sistem.
- Baseline TypeScript saat ini hanya dievaluasi dengan satu jendela. Random Forest memakai tiga jendela. Agar perbandingannya adil, baseline harus dijalankan dengan jendela yang sama. Ini belum dikerjakan.
- Estimasi hari stok habis belum diimplementasikan. Prediksi saat ini baru sampai pemakaian harian.
- Layanan Python sudah dihubungkan ke API lewat HTTP (lihat bagian 12), tetapi belum diuji end-to-end dengan database nyata.
- Angka saat ini belum berasal dari data kedai nyata, karena data warehouse baru berisi satu hari.
- Baseline ini adalah pembanding wajib. Jika model ML tidak mengalahkannya, itu tetap dilaporkan sebagai hasil.
