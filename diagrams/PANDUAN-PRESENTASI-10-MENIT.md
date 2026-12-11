# Panduan Presentasi 10 Menit — Diagram Hallo.Kafein

File diagram: `presentasi-10menit.drawio` (6 halaman, buka dengan draw.io).
Versi PNG siap tempel ke slide: `export-hd/presentasi-10menit/`.

## Kenapa 6, bukan 26

Folder ini sudah punya 26 diagram aktivitas + 26 diagram urutan, satu per use case.
Jumlah itu untuk laporan (setiap use case harus punya bukti), bukan untuk presentasi.
Untuk 10 menit, cerita cukup dibagi **4 lapis**: peta → transaksi → data → keputusan.

| # | Halaman | Jenis | Isi | Porsi waktu |
|---|---------|-------|-----|-------------|
| 1 | `00 Peta menyeluruh` | peta alur | satu transaksi mengalir ke stok, laporan, prediksi | 1:00 |
| 2 | `A1 Alur kasir` | activity (4 lane) | pesan → checkout → bayar → antrean, termasuk cabang stok kurang | 2:30 |
| 3 | `A2 Alur data & keputusan` | activity (5 lane) | ETL 30 menit → dashboard → prediksi → ROP → saran belanja | 2:00 |
| 4 | `S1 Sequence checkout` | sequence | idempotensi, harga dihitung server, potong stok atomik | 2:30 |
| 5 | `S2 Sequence prediksi` | sequence | API → layanan ML → ROP → status REORDER/URGENT | 1:30 |
| 6 | `S3 Sequence ETL & BI` | sequence (cadangan) | ETL incremental + lag 30 menit | 0:30 (bila ditanya) |

Total 9:30 + 0:30 penutup.

## Alur bicara per halaman

1. **Peta (1 menit).** "Satu transaksi kasir jadi sumber data tunggal. Empat lapis: kasir, persediaan, analitik, keputusan. Panah balik di atas adalah pembelian yang menambah stok."
2. **A1 (2,5 menit).** Tekankan tiga hal: total dihitung server, pesanan tidak tercatat dua kali saat jaringan putus, stok dikurangi sesuai resep dalam satu kali simpan. Cabang "stok cukup?" cukup disebut, jangan ditelusuri.
3. **A2 (2 menit).** Mulai dari penjadwal penyalinan data, bukan dari owner: "data disiapkan dulu, baru dibaca". Berhenti di batas aman stok (ROP = d × 7 + cadangan) dan status AMAN/REORDER/URGENT — ini novelty yang ditanyakan penguji.
4. **S1 (2,5 menit).** Telusuri 4 pesan kunci saja: `POST /orders`, `SELECT ... FOR UPDATE`, `BEGIN ... COMMIT`, `201 Created`. Kotak `alt` menunjukkan penolakan 409 tanpa menyimpan data.
5. **S2 (1,5 menit).** Soroti pemisahan layanan ML (API tetap hidup bila ML mati → 503) dan bahwa angka prakiraan baru menjadi keputusan setelah dibandingkan dengan ROP.
6. **S3 (0,5 menit, opsional).** Hanya kalau ditanya "dashboard-nya real-time?". Jawab: tidak, ada lag maksimal satu siklus 30 menit.

## Kalau waktu mepet

Buang `S3`, lalu ringkas `S2` jadi 30 detik. Jangan buang `A1` — di situlah letak kontribusi utama (harga & stok di server).

## Cara mengubah

Semua halaman dihasilkan oleh `_gen_presentasi.py`. Setelah mengubah teks atau urutan langkah:

```bash
py -3 _gen_presentasi.py
```

lalu ekspor ulang PNG lewat draw.io (`-x -f png -s 2 --page-index N`).
