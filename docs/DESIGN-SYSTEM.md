# Design System — Hallo.Kafein POS

- **Status:** aturan visual untuk aplikasi Flutter; token inti diimplementasikan di `apps/mobile/lib/shared/app_theme.dart`. Panduan ini memformalkan sistem dan menyebut batas yang belum tersedia.
- **Platform utama:** Android ponsel dan tablet.
- **Prinsip:** hangat, tenang, mudah dipindai saat jam sibuk, kontras jelas, status tidak hanya disampaikan melalui warna.
- **Referensi:** [spesifikasi UI kasir](superpowers/specs/2026-10-01-kasir-mvp-frontend-design.md), [file tema Flutter](../apps/mobile/lib/shared/app_theme.dart), [aset kucing](../apps/mobile/assets/brand_cat.png).

## 1. Prinsip desain

1. **Kasir dulu:** produk, jumlah, total, metode bayar, dan status antrean terlihat dengan cepat.
2. **Offline dengan jujur:** bedakan transaksi di perangkat dari transaksi yang sudah diterima server.
3. **Aksi besar, konsekuensi jelas:** checkout/selesaikan transaksi mudah disentuh; tindakan sensitif perlu label yang eksplisit.
4. **Adaptif, bukan sekadar mengecil:** layout ponsel dan tablet mengatur ulang panel/navigasi tetapi mempertahankan istilah dan logika.
5. **Aksesibel:** kontras, label, fokus, semantic label, dan ukuran tap memadai; warna selalu disertai teks/ikon.
6. **Konsisten:** pakai token tema dan komponen Material 3 bertema; jangan membuat warna/radius ad hoc per layar.

## 2. Warna

Token berikut berasal dari `AppPalette` dan `buildAppTheme()`:

| Token | Nilai | Pemakaian |
|---|---|---|
| `canvas` | `#F4F3EF` | Latar scaffold utama, off-white hangat. |
| `surface` | `#FFFFFF` | Kartu, field, panel. |
| `surfaceSoft` | `#FAF9F6` | Permukaan sekunder lembut. |
| `ink` | `#202522` | Teks utama. |
| `inkSoft` | `#5D655F` | Teks sekunder. |
| `inkFaint` | `#777E78` | Hint/teks bantu; jangan pakai untuk teks penting kecil jika kontras kurang. |
| `line` | `#E2E3DD` | Border dan divider ringan. |
| `lineStrong` | `#C9CDC5` | Border input/outline. |
| `roast` | `#315B49` | Primary/aksi utama. |
| `roastDeep` | `#244938` | Primary gelap/pressed bila diperlukan. |
| `crema` | `#EAF1EC` | Indikator pilihan/selected. |
| `cremaDark` | `#DCE8DF` | Permukaan terpilih lebih kuat. |
| `turquoise` | `#1AA49B` | Secondary/accent. |
| `success` / `successBg` | `#276447` / `#E9F4ED` | Tersinkron/selesai/berhasil. |
| `warning` / `warningBg` | `#8A5A12` / `#FFF4DC` | Offline, menunggu, perhatian. |
| `danger` / `dangerBg` | `#A3372B` / `#FBECEA` | Error, gagal, aksi berisiko. |
| `blue` / `blueBg` | `#4B5E8C` / `#EDF0F8` | Informasi netral bila diperlukan. |

**Aturan:** gunakan `ColorScheme`/`AppPalette`; jangan mengode warna state baru di widget. Pastikan kontras diuji pada kombinasi final. Keadaan tidak boleh hanya dibedakan lewat hue: tambah label, ikon, dan bila relevan bentuk/border.

## 3. Tipografi

Tema menggunakan keluarga font `Roboto` (font platform standar Android). Gunakan skala semantik Material bila tersedia, dengan hierarchy yang konsisten:

- **Display/judul halaman:** tebal, singkat; satu judul utama per layar.
- **Title:** nama produk, kelompok kartu, judul dialog.
- **Body:** detail pesanan, deskripsi, informasi tindakan.
- **Label:** tombol, kategori, status dan field; hindari label terlalu kecil.
- **Angka harga/total:** rata kanan dalam ringkasan keuangan, angka terbaca dan format Rupiah konsisten.

Gunakan `TextTheme` sebagai default. Override ukuran/weight hanya untuk kebutuhan hierarki nyata. Jangan menyampaikan pesan penting dengan teks samar, huruf kecil, atau hanya kapital.

## 4. Spasi, radius, dan elevasi

Gunakan ritme kelipatan 4/8 dp: 4 (detail rapat), 8 (antar kontrol kecil), 12 (field internal), 16 (padding standar), 24 (antar seksi), 32 (jarak halaman). Area layar sempit boleh menggunakan padding adaptif, tetapi jangan sampai label/aksi penting terpotong.

- Input: radius sekitar 12 dp (sesuai tema).
- Kartu: radius 17 dp dengan border tipis `line`; tanpa bayangan berat.
- Snackbar: radius 12 dp, mengambang, dapat ditutup.
- Tombol utama: target sentuh minimal 48×48 dp; untuk aksi kasir utama utamakan tinggi sekitar 52–56 dp.
- Gunakan elevasi hanya untuk pemisahan layer (dialog, bottom sheet, app bar bila perlu), bukan dekorasi.

## 5. Komponen dan aturan

### Tombol

- `FilledButton`: satu aksi utama pada konteks, misalnya Catat transaksi.
- `OutlinedButton`: aksi sekunder yang masih penting.
- `TextButton`: tindakan ringan/kontekstual.
- `IconButton`: ikon harus memiliki tooltip/semantic label.
- Nonaktifkan tombol jika validasi gagal dan jelaskan kekurangan, bukan sekadar membuat tap tidak bereaksi.
- Cegah double submit selama penyimpanan; tampilkan loading atau feedback hasil.

### Field/form

- Pakai `InputDecorationTheme`; label dan error harus tetap terbaca saat fokus/isi.
- Keyboard sesuai tipe input; nominal IDR memakai formatter yang tervalidasi.
- Pesan error dekat field dan menyebut cara memperbaiki.
- Jangan menghapus input checkout atau keranjang saat penyimpanan gagal.

### Kartu menu dan order

- Hierarki: nama item → pilihan/varian → jumlah/status → harga.
- Ketersediaan harus tampil sebagai label dan state interaktif (disabled saat unavailable), bukan warna semata.
- Ringkasan antrean menonjolkan ID/waktu, item/modifier, metode bayar dan status sinkron/fulfillment.
- Snapshot order jangan berubah mengikuti harga katalog setelah transaksi.

### Navigasi

- Ponsel: `NavigationBar` bawah.
- Layout lebar: `NavigationRail` mulai breakpoint yang ditetapkan di shell saat ini (900 dp); breakpoint harus diuji terhadap tablet yang didukung.
- Item navigasi memakai ikon dan label; state terpilih jelas. Pertahankan state layar ketika berpindah tab jika sesuai alur.
- Header shell menampilkan identitas produk, status jaringan, aksi Owner yang tersedia, dan logout.

### Feedback/status

| Keadaan | Visual dan teks | Aturan |
|---|---|---|
| Online | Ikon jaringan + “Online” pada ukuran yang muat | Jangan diandalkan untuk menyimpulkan sync semua order selesai. |
| Offline | Banner amber dengan ikon + penjelasan data tersimpan di perangkat | Jelaskan data belum di server. |
| Pending | Label “Menunggu sinkronisasi” | Tampilkan untuk item/order tertunda. |
| Synced | Label “Tersinkron” | Hanya setelah server mengonfirmasi. |
| Failed | Label error + detail ringkas/aksi coba lagi | Simpan data lokal dan jangan menyembunyikan kegagalan. |
| Empty | Ilustrasi/ikon opsional, kalimat singkat, langkah berikut | Pastikan layout dapat discroll pada layar pendek. |
| Loading | Progress indicator dekat bagian yang menunggu | Hindari spinner global bila bagian lain tetap dapat dipakai. |
| Success | Snackbar/inline status dengan aksi selesai | Jangan melaporkan sukses sebelum penyimpanan yang dibutuhkan berhasil. |

## 6. Layout adaptif

- Gunakan safe areas, `LayoutBuilder`/constraints, dan scroll yang wajar; hindari lebar tetap yang menyebabkan overflow.
- Ponsel: satu kolom katalog; keranjang/checkout dibuka tanpa menutupi jalan kembali dan tanpa hilang state.
- Tablet: manfaatkan dua panel katalog + keranjang bila ruang memadai; navigation rail.
- Tinggi layar kecil/keyboard terbuka: konten harus dapat discroll; tombol kritis tidak boleh tertutup keyboard/safe area.
- Uji minimal lebar 320 dp serta perangkat tablet; cek accessibility text scale dan orientasi yang didukung.
- Jangan menambahkan scroll bersarang tanpa alasan; pastikan gesture tetap alami.

## 7. Motion

Tema menyediakan transisi fade + slide ringan dengan ease-out; hormati `MediaQuery.disableAnimationsOf(context)`. Animasi menegaskan perubahan state, bukan menunda checkout. Durasi dan kurva gunakan helper motion bersama bila tersedia. Hindari animasi berulang pada informasi status yang menyulitkan fokus.

## 8. Aksesibilitas dan input

- Semua aksi punya nama semantik dan target sentuh memadai.
- Urutan fokus logis; dialog tidak memaksa fokus otomatis ke field bila menyebabkan keyboard menutupi konten.
- Status dibacakan sebagai teks/semantics dan tidak bergantung pada ikon tanpa label.
- Periksa kontras teks normal/tebal dan komponen pada light theme yang ada.
- Hormati pengaturan pengurangan animasi, text scaling, keyboard hardware, dan navigasi Android.
- Validasi melalui widget test serta pemeriksaan manual TalkBack pada tahap rilis.

## 9. Dark theme dan branding

Dark theme belum didefinisikan sebagai kebutuhan saat ini. Jangan membuat palet dark parsial; bila diminta, rancang pasangan token semantik, periksa kontras dan uji semua komponen. Gunakan ikon/ilustrasi kucing Hallo.Kafein sebagai brand asset dengan semantic label bila bermakna; jangan mengandalkan gambar untuk menyampaikan instruksi.

## 10. Cara menambah komponen

1. Cari widget/token yang sudah ada; gunakan ulang sebelum membuat varian baru.
2. Jika kebutuhan berulang, definisikan komponen/token bersama, bukan styling lokal yang menggandakan aturan.
3. Tulis keadaan normal, pressed, disabled, loading, error, empty dan offline yang relevan.
4. Tambahkan widget test untuk perilaku/state kritis dan cek layout pada lebar sempit.
5. Verifikasi analyzer dan tes Flutter yang relevan.

## 11. Sumber kebenaran

Token produksi ada di [app_theme.dart](../apps/mobile/lib/shared/app_theme.dart). Dokumen ini menjelaskan aturan, bukan pengganti implementasi. Spesifikasi awal layar kasir ada di [frontend design spec](superpowers/specs/2026-10-01-kasir-mvp-frontend-design.md), dan roadmap data ada di [roadmap](ROADMAP-DATA-COFFEE-SHOPS.md).
