# Implementation Plan: Loading dan Skeleton untuk Layar Data Utama

- **Status:** Draf untuk review; belum diimplementasikan
- **Cakupan awal:** Flutter POS, layar inventaris, laporan/riwayat data server
- **Tujuan:** Menjelaskan bahwa data sedang dimuat dan menghindari kesan daftar kosong atau layar macet saat respons server menunggu.
- **Bukan tujuan:** Mempercepat API, menambahkan cache/offline sync, atau mengganti semua indikator proses global.

## Rekomendasi

Skeleton diperlukan untuk **first-load** layar berbasis daftar/kartu yang mengambil data dari server karena layout kontennya diketahui dan pengguna tidak perlu melihat area kosong sambil menunggu. Terapkan secara selektif pada Inventory, laporan/riwayat stok, serta layar opname/COGS ketika fitur tersebut dibangun.

Tidak semua operasi perlu skeleton:

- Saat **refresh** jika data lama tersedia: pertahankan konten dan tampilkan indikator ringan (mis. linear progress atau refresh indicator).
- Saat **aksi tunggal** seperti simpan, arsip, approve, atau unduh: tampilkan progress pada kontrol yang sedang beroperasi dan cegah pengiriman ganda.
- Untuk **request singkat/non-list** atau formulir: gunakan indikator yang sudah sesuai, bukan skeleton generik.
- Skeleton bukan indikator kegagalan dan bukan pengganti state error/offline/empty.

## Prinsip UX

1. Bedakan state **initial loading**, **refreshing with existing data**, **empty success**, **error**, **offline**, dan **action in progress**.
2. Jangan tampilkan empty-state sebelum initial request selesai dengan sukses.
3. Jika refresh gagal tetapi data lama sudah tersedia, pertahankan data dan beri pesan/banner kegagalan serta aksi retry; jangan ganti daftar menjadi kosong.
4. Jika first-load gagal, tampilkan error yang menjelaskan masalah dan tombol retry; jangan biarkan skeleton terus berjalan.
5. Jika sesi offline/tidak tersedia, gunakan pesan koneksi yang sesuai dan tidak mengirim request seolah-olah sedang loading.
6. Skeleton meniru bentuk dan kepadatan konten aktual (kartu bahan, baris mutasi, ringkasan laporan), memakai token warna/spacing existing; hindari shimmer berat atau dependency baru kecuali ada justifikasi terukur.
7. Animasi menghormati preferensi reduced motion/platform accessibility; sediakan semantic label “Memuat …” dan jangan membuat setiap placeholder diumumkan screen reader sebagai konten nyata.
8. Peralihan skeleton → konten tidak mengubah scroll/tab/selection yang sudah digunakan pengguna.

## Fase implementasi

### Fase 0 — Audit state dan persetujuan scope

**Tindakan:**
- Inventaris seluruh screen server-backed: Inventory, tab stok/mutasi, Queue/riwayat, Sales Report, serta opname/COGS pada implementasi mendatang.
- Petakan tiap layar ke initial load, refresh, error, offline, empty, dan action loading.
- Cari request state yang saat ini memakai boolean `_busy` untuk fetch sekaligus mutation; pisahkan hanya bila diperlukan untuk mencegah skeleton mengambil alih tampilan selama operasi simpan.
- Bekukan prioritas awal: Inventory item/recipe, Inventory stock report/movement, Queue/history/server report; layar opname/COGS mengikuti fitur opname.

**Gate:** Satu inventaris layar dan state diterima; tidak membuat loading global untuk seluruh aplikasi.

### Fase 1 — Kontrak state loading dan komponen reusable

**Kemungkinan file:**
- `apps/mobile/lib/features/pos/` component kecil untuk placeholder, atau file lokal per screen jika reuse belum terbukti
- `apps/mobile/lib/shared/` hanya jika beberapa screen berbeda membutuhkan komponen visual yang sama dan konvensi repo mendukungnya
- `apps/mobile/lib/features/pos/pos_controller.dart`/provider hanya jika state global perlu diperjelas

**Tindakan:**
- Gunakan state yang eksplisit atau derive secara aman dari state data yang ada; jangan memperkenalkan state management baru.
- Bentuk reusable placeholder hanya untuk struktur yang benar-benar dipakai berulang; pilih skeleton statis sederhana terlebih dahulu, bukan package shimmer baru.
- Tentukan jumlah skeleton placeholder yang dibatasi dan layout responsive untuk list/grid.
- Sediakan label semantic pada level container, dekoratif children dikecualikan dari semantics.

**Tes/exit criteria:** widget test komponen untuk ukuran/layout, semantic label, reduced motion, dan jumlah item placeholder yang wajar.

### Fase 2 — First-load Inventory

**Kemungkinan file:**
- `apps/mobile/lib/features/pos/owner_inventory_screen.dart`
- `apps/mobile/lib/features/pos/pos_controller.dart` hanya bila memang menjadi sumber request/state
- `apps/mobile/test/owner_inventory_screen_test.dart`

**Tindakan:**
- Ketika inventory items/recipes/presets/menu pertama kali diminta dan belum ada data, tampilkan skeleton terpisah per bagian/tab atau satu placeholder yang mencerminkan konten tab aktif.
- Pertahankan error rendering dan retry; setelah request selesai sukses dengan daftar kosong, tampilkan empty state yang sudah ada.
- Saat refresh dengan data lama, jangan ganti kartu dengan skeleton; gunakan refresh indicator/progress ringan.
- Mutation item/resep tetap menunjukkan progress pada aksi terkait, bukan memicu seluruh konten ke skeleton.

**Tes/exit criteria:** first-load tidak menunjukkan empty prematurely; sukses kosong menampilkan empty state; first-load gagal menampilkan error+retry; refresh tidak menghilangkan data; mutation menonaktifkan kontrol yang tepat.

### Fase 3 — First-load laporan dan riwayat stok

**Kemungkinan file:**
- `apps/mobile/lib/features/pos/inventory_report_tabs.dart`
- `apps/mobile/lib/features/pos/queue_history_screen.dart`
- client/controller terkait hanya bila status request tidak membedakan first load dan refresh
- test terkait `owner_inventory_screen_test.dart`, `sales_report_test.dart`, serta test widget laporan/riwayat

**Tindakan:**
- Tampilkan skeleton kartu stok/mutasi ketika data awal belum tersedia, bukan spinner kosong di tengah area daftar jika struktur final berupa kartu.
- Untuk ringkasan server Queue/Sales Report, gunakan skeleton yang meniru blok ringkasan/tabel, atau pertahankan progress bar yang sudah ada jika hasil audit menunjukkan layout tidak memperoleh manfaat dari skeleton.
- Untuk filter periode baru, pertahankan hasil sebelumnya dan tandai bahwa filter sedang diperbarui; cegah data hasil request lama menimpa pilihan filter baru dengan request revision/cancellation yang sudah digunakan.
- Empty state hanya sesudah sukses dengan nol baris.

**Tes/exit criteria:** filter/date range, empty, error, retry, stale-request guard, refresh dengan data existing, dan offline state diuji.

### Fase 4 — Layar opname/COGS saat fitur tersebut diimplementasikan

**Dependency:** Menunggu keputusan/implementasi fitur pada `apps/api/docs/monthly-stocktake-cogs-implementation-plan.md`.

**Tindakan:**
- Skeleton roster item ketika draft/line query initial load.
- Review Owner menampilkan loading report/detail, sementara count yang tersimpan tetap aman.
- Saat simpan batch/approve, gunakan progress aksi dan status idempotent; jangan menghapus count lokal selama server memproses.
- Error/retry tidak boleh membuat approval ganda atau membuat count belum tersimpan terlihat committed.

**Tes/exit criteria:** first-load roster, simpan draft pending, approval pending, timeout/retry, stale preview, empty/no period, forbidden role.

### Fase 5 — Audit, aksesibilitas, dan verifikasi final

**Tindakan dan pemeriksaan:**
- Jalankan targeted Flutter tests, `flutter analyze`, dan suite relevan.
- Jalankan pada koneksi lambat/latency terkontrol melalui test/fake client (tanpa menyebut peningkatan kecepatan); verifikasi placeholder tampak hanya selama first-load, berakhir saat response/error, dan tidak flicker pada request yang selesai cepat bila strategi threshold dipilih.
- Ukur apakah animasi memberi overhead frame; matikan animasi bila ada jank, terutama perangkat low-end.
- Verifikasi keyboard/screen reader, kontras, reduced motion, layout kecil/besar, offline, retry, dan refresh.
- Uji melalui Flutter interface yang pengguna pakai, bukan hanya build.

**Exit criteria:** semua state dapat dibedakan, tidak ada loading yang tidak berujung, refresh tidak merusak data yang tampil, dan accessibility tests/manual checklist lulus.

## Target komponen/file awal

| Area | Kandidat | Tujuan |
| --- | --- | --- |
| Inventory | `apps/mobile/lib/features/pos/owner_inventory_screen.dart` | Skeleton kartu bahan/resep saat first-load saja. |
| Laporan stok | `apps/mobile/lib/features/pos/inventory_report_tabs.dart` | Mengganti spinner area daftar kosong dengan skeleton sesuai bentuk kartu. |
| Riwayat/laporan penjualan | `apps/mobile/lib/features/pos/queue_history_screen.dart` | Audit state server summary dan riwayat; pertahankan progress bar yang sudah memadai. |
| State API | `pos_api_client.dart`, controller/provider terkait | Hanya ubah bila perlu membedakan initial load, refresh, dan mutation; tidak menambah abstraction tanpa guna. |
| Reusable skeleton | `features/pos/` atau `shared/` | Putuskan berdasarkan reuse setelah audit, minimal surface area. |
| Tests | `apps/mobile/test/*` | Widget/API state coverage untuk loading/error/empty/offline/retry. |

## Kriteria penerimaan

- [ ] Pengguna melihat skeleton yang sesuai konten pada initial load layar yang disepakati.
- [ ] Empty-state tidak muncul sebelum request awal sukses.
- [ ] Refresh dengan data lama mempertahankan konten dan memberi indikator ringan.
- [ ] Error initial load memberikan pesan dan retry; tidak ada skeleton tak berujung.
- [ ] Error refresh mempertahankan data lama serta memberi informasi/retry.
- [ ] Offline state tidak menampilkan loading palsu.
- [ ] Aksi tunggal menampilkan progress lokal dan terlindung dari tap ganda.
- [ ] Reduced motion/semantics dihormati; skeleton tidak membebani screen reader.
- [ ] UI responsive, tidak flicker berlebihan, tidak ada dependency baru tanpa kebutuhan.
- [ ] Flutter tests/analyze relevan lulus dan alur diuji melalui interface aplikasi.

## Tidak termasuk / risiko

- Skeleton tidak mengurangi waktu respons API; hanya memperbaiki umpan balik selama menunggu.
- Memasang shimmer global dapat mengganggu performa, aksesibilitas, dan pola visual tanpa nilai tambah.
- Boolean busy tunggal pada sebagian screen mungkin menggabungkan request fetch dengan submit mutation; perubahan state harus hati-hati agar mutation tidak memunculkan skeleton initial-load.
- Riverpod/provider yang sudah tersedia harus dipakai sesuai pola; jangan menambah dependency state/UI hanya untuk placeholder.
- Request yang selesai dalam beberapa milidetik dapat menyebabkan skeleton berkedip. Jika ini terlihat saat pengujian, pertimbangkan threshold singkat atau tanpa animasi; keputusan dibuat berdasarkan uji, bukan asumsi.
- Tambahan UI khusus opname/COGS dikerjakan bersama implementasi fitur tersebut, bukan sebagai prasyarat terpisah.

## Pertanyaan review

1. Apakah prioritas layar (Inventory, laporan/riwayat stok, Queue/Sales Report) sesuai, atau ada layar lain yang paling sering terasa lambat?
2. Apakah skeleton hanya untuk initial load, dengan refresh memakai indikator ringan seperti yang direkomendasikan?
3. Untuk laporan penjualan yang sudah memiliki progress bar, apakah cukup dipertahankan kecuali audit/usability test menunjukkan kebutuhan skeleton?
4. Apakah animasi shimmer memang diperlukan, atau placeholder statis dengan progress/teks memadai? Rekomendasi awal: skeleton statis atau animasi sangat ringan dan menghormati reduced motion.

**Next step:** Review plan ini. Jika disetujui, rencana ini tetap independen dari opname/COGS dan implementasinya dapat dijadwalkan setelah prioritas layar dikonfirmasi.
