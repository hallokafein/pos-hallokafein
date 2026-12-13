# Daftar Use Case Hallo.Kafein

Tiga belas use case, labelnya sama dengan diagram use case (Gambar 4.3). Urutan
ini bisa dipakai untuk menyusun diagram urutan sendiri.

| No | Use case (label diagram) | Aktor | Inti |
|---|---|---|---|
| 1 | Login | Barista, Owner | Masuk dengan email dan kata sandi, lalu sesi disimpan. |
| 2 | Membuka mode Owner dengan PIN | Owner | Membuka fitur pengelolaan selama 20 menit dengan PIN. |
| 3 | Mencatat transaksi penjualan | Barista, Owner | Memilih menu, ukuran, dan tambahan, lalu menyimpan pesanan. |
| 4 | Melakukan pembayaran (tunai/QRIS) | Barista, Owner | Membayar dengan uang tunai atau QRIS dan menampilkan kembalian. |
| 5 | Menyelesaikan antrean & riwayat | Barista, Owner | Menandai pesanan selesai dan membuka riwayat pesanan. |
| 6 | Melihat laporan penjualan | Barista, Owner | Memilih periode dan melihat ringkasan serta tren penjualan. |
| 7 | Mengelola menu, ukuran tambahan & diskon | Owner | Menambah menu, grup tambahan, dan preset diskon. |
| 8 | Mengelola bahan baku, resep & HPP | Owner | Mengisi bahan, takaran resep, dan harga jual dari HPP. |
| 9 | Menyesuaikan stok & opname bulanan | Owner | Mencatat penerimaan, pemakaian, penyesuaian, dan hitung stok. |
| 10 | Membatalkan / refund pesanan | Owner | Menyimpan pembatalan atau pengembalian dana tanpa menghapus transaksi. |
| 11 | Melihat dashboard BI | Owner | Melihat indikator dari gudang data analitik. |
| 12 | Melihat prediksi & saran pengadaan | Owner | Melihat perkiraan pemakaian 14 hari dan saran pengadaan. |
| 13 | Ekspor & impor data outlet | Owner | Mengunduh workbook, lalu mengimpor data setelah pratinjau. |

Catatan:

- Barista hanya membuka use case 1, 3, 4, 5, dan 6. Use case 6 untuk Barista
  terbatas pada ringkasan dasar.
- Owner membuka semua use case, tetapi 2, 7, 8, 9, 10, 11, 12, dan 13 hanya
  setelah mode Owner aktif.
- Use case 2 memperluas Login; Login menjadi syarat semua use case lain.
- Di diagram use case, aktor sudah memakai bentuk aktor (gambar orang), bukan
  kotak.
