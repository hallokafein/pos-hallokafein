# Desain Kalender dan Target Menu untuk Preset Diskon POS

**Status:** Desain disetujui pengguna; menunggu review spesifikasi sebelum rencana implementasi  
**Tanggal:** 8 Oktober 2026  
**Lingkup:** Penyempurnaan manajemen preset diskon di Inventory → Diskon, termasuk cakupan menu dan kalkulasi order.

## Konteks dan masalah

Aplikasi mobile telah menyediakan tab Diskon pada halaman Inventory dan dialog untuk membuat preset. Form saat ini meminta waktu mulai dan akhir melalui input teks ISO-8601, semua field tersusun terlalu rapat, dan tidak ada pilihan menu. Di server, preset menyimpan `name`, `type`, `value`, `startsAt`, `endsAt`, `isActive`; quote dan checkout menerapkan diskon pada seluruh subtotal order. Pengguna meminta kalender untuk mengatur periode, pilihan menu yang dikenai diskon, dan jarak/kelompok visual form yang lebih nyaman.

## Tujuan

- Mengganti entri waktu mentah dengan pemilih tanggal kalender yang mudah dipakai.
- Menggunakan zona waktu perangkat saat Owner memilih tanggal.
- Mendukung tanggal mulai dan tanggal akhir inklusif (tanggal kalender penuh).
- Mengizinkan satu atau lebih menu dipilih untuk cakupan suatu preset, dengan pencarian dan checkbox.
- Menata dialog menjadi bagian yang jelas, berjarak cukup, dan tetap dapat discroll pada layar ponsel.
- Membuat kalkulasi server hanya mendiskon nilai item yang tercakup, bukan item di luar pilihan.
- Tetap menghitung pajak sesuai kebijakan aplikasi setelah diskon diterapkan.
- Menjaga kompatibilitas bagi preset lama dan memastikan kalkulasi historis/refund tetap konsisten.

## Bukan tujuan

- Promosi bertingkat, stacking, minimum belanja, batas penggunaan, pelanggan/kode kupon, BOGO atau jadwal per jam.
- Mengganti aturan pajak 11% yang berlaku saat ini.
- Menambahkan zona waktu outlet pada aplikasi mobile pada perubahan ini; pilihan kalender mengikuti zona waktu perangkat sebagaimana dipilih pengguna.
- Mengubah makna order historis atau menghitung ulang order yang sudah tersimpan.

## Desain UI

### Form preset

Dialog layar kecil tetap scrollable dengan padding luar yang cukup, jarak vertikal antarkontrol, dan bagian berjudul:

1. **Nama diskon** — nama preset.
2. **Nilai diskon** — jenis persentase/nominal tetap dan input nilai berformat sesuai IDR/persen.
3. **Periode** — dua kontrol tanggal yang memanggil date picker native Material. Labelnya “Mulai” dan “Berakhir (termasuk tanggal ini)”; ringkasan tanggal terpilih tampil sebagai teks lokal, bukan ISO mentah. Gunakan batas tanggal yang wajar sesuai dukungan backend, misalnya hari ini sampai batas maksimum kalender Flutter; invalid window (akhir sebelum mulai) dinyatakan dekat field periode.
4. **Menu yang mendapat diskon** — kontrol multi-select membuka dialog dengan kolom pencarian, opsi “Semua menu”, daftar menu aktif dengan checkbox, dan ringkasan jumlah/item terpilih. Simpan menggunakan ID/code menu server, bukan nama display.

Pemilih menu menampilkan kondisi kosong/error/loading secara jelas. Tombol Batal dan Simpan tetap terlihat pada actions dialog; tombol Simpan nonaktif atau menampilkan error yang dapat ditindaklanjuti jika validasi gagal. Berikan `SafeArea`, max-height yang menyesuaikan layar, dan scroll keyboard-aware. Terapkan gaya/warna yang ada pada aplikasi Flutter; tidak menambah package baru.

### Semantik periode kalender

- UI menafsirkan tanggal sebagai tanggal lokal perangkat.
- Rentang berlaku mulai pukul 00:00 lokal pada tanggal mulai.
- Tanggal akhir termasuk seluruh hari tersebut; representasi server menyimpan `endsAt` sebagai awal hari setelah tanggal akhir, sehingga kontrak backend tetap `[startsAt, endsAt)`.
- Konversi dari lokal ke UTC menggunakan `DateTime` runtime Flutter pada waktu pemilihan. Saat hari berikutnya melintasi perubahan offset zona waktu (DST), hitung tanggal kalender berikutnya di lokal terlebih dahulu, baru konversi ke UTC; jangan menambahkan durasi tetap 24 jam ke instant akhir.
- UI menampilkan label bahwa zona yang dipakai adalah zona perangkat. Untuk wilayah tanpa DST seperti Jakarta, satu tanggal kalender biasanya 24 jam; implementasi tetap harus memakai operasi kalender lokal yang benar.

## Model dan API

### Cakupan menu

Tambahkan model join outlet-scoped many-to-many `DiscountPresetMenu` dengan `outletId`, `discountPresetId`, dan `menuItemId`, composite foreign keys ke preset/menu pada outlet sama, serta unique key `(outletId, discountPresetId, menuItemId)`. ID publik menu tetap `code` karena endpoint `/menu` mengembalikan code sebagai `id`; API menyelesaikan setiap code ke UUID row dalam outlet session sebelum menulis join. GET preset mengembalikan `menuCodes` dan nama menu untuk UI tanpa N+1.

Payload create/update preset memakai `menuCodes: string[]`. Daftar kosong berarti **semua menu** dan kompatibel dengan preset lama. Daftar nonkosong membatasi diskon pada menu tersebut. UI menyediakan “Semua menu” eksplisit; jika memilih Semua menu, kirim `[]`. Hanya menu ACTIVE dari outlet yang dapat dipilih; server menolak code unknown, inactive, duplicate, atau lintas outlet. Saat preset dipakai order, tipe/nilai/periode/relasi menu menjadi immutable; Owner mengarsipkan preset dan membuat preset baru untuk aturan berbeda. Perubahan nama dan isActive dapat tetap mengikuti kebijakan service yang sudah ada; arsip tidak menghapus riwayat.

`OrderLine` mendapat `discountAmount Int?` nullable (`discount_amount`). Order baru selalu menyimpan alokasi diskon server untuk setiap line, termasuk nol bagi line di luar cakupan. Null menandai line historis yang belum memiliki alokasi; refund memakai jalur pembagian legacy untuk order lama. Order response dan workbook `OrderLines` mengekspos nilai ini. Order-level `discountSnapshot` menyimpan `menuCodes` yang diterapkan agar laporan dapat merekonstruksi aturan pada waktu transaksi.

Tambahkan migrasi baru append-only. Preset lama tanpa join tetap berlaku untuk semua menu; jangan membuat data lama kehilangan checkout atau menebak cakupan historis. Workbook v3 menambahkan sheet `DiscountPresets` dengan code outlet, aturan, periode UTC dan `menuCodes` JSON; import memetakan codes ke menu milik outlet tujuan, menolak referensi tidak valid, dan tidak mengubah preset yang sudah direferensikan order. OrderLines worksheet menambah kolom `discountAmount` nullable.

### Kalkulasi quote dan order

- Quote harus menerima line items (menu code dan quantity serta modifier IDs yang dapat mengubah harga) alih-alih angka subtotal klien sebagai sumber kebenaran. API menyelesaikan harga dari katalog outlet, menghitung subtotal item eligible, lalu menghasilkan quote.
- Saat membuat order, server menghitung semua line totals seperti saat ini. Untuk preset terbatas, eligible subtotal adalah jumlah `line.total` server-calculated dengan menu code dalam relasi preset. Preset legacy/all-menu menggunakan seluruh subtotal.
- PERCENT: `roundHalfUp(eligibleSubtotal * percent / 100)`. FIXED_AMOUNT: `min(configuredAmount, eligibleSubtotal)`. Diskon tidak pernah lebih besar dari eligible subtotal atau order subtotal.
- Distribusikan total diskon ke eligible order lines dengan proporsi gross line totals menggunakan floor integer untuk line eligible menurut urutan input order; sisa pembulatan diberikan ke line eligible terakhir. Line di luar cakupan mendapat alokasi nol. Simpan integer pada `OrderLine.discountAmount` dan echo `menuCodes` pada snapshot order.
- Pajak tetap mengikuti kebijakan sekarang: `roundHalfUp((orderSubtotal - totalDiscount) * 11 / 100)`. Service charge tetap 0. Total = subtotal − discount + tax.
- Preset time validity diperiksa pada authoritative server acceptance timestamp. Identical idempotent retries mengembalikan harga/snapshot/alokasi awal walaupun preset selanjutnya diarsipkan.
- Quote adalah pratinjau; create order melakukan validasi dan hitung ulang penuh. Client tidak dapat memalsukan diskon, menu, harga, subtotal atau pajak.

## Refund dan audit

Order line menyimpan gross, kategori/HPP, dan `discountAmount` order-time. `financialLineValues` memakai field ini bila tersedia sehingga line tidak eligible tidak menerima bagian diskon; line historis null memakai pembagian pro-rata legacy. Pajak order dialokasikan deterministik berdasar net line setelah alokasi diskon dengan remainder pada line terakhir. `selectedRefundAllocations` menghitung porsi refund dari snapshot per-line ini dan menyimpan gross/discount/tax/net pada event. Refund amount/quantity cumulative cap dan event idempotency tetap berlaku; tidak ada backfill tebakan.

## Validasi dan kegagalan

- Tanggal tidak valid/akhir sebelum mulai: jangan submit dan fokuskan pesan error pada periode.
- Menu yang dipilih sudah inactive/dihapus/lintas outlet sebelum simpan: API menolak dengan pesan yang dapat ditindaklanjuti; UI mempertahankan input agar Owner bisa memperbaiki pilihan.
- Semua menu: persist cakupan empty/all dengan makna eksplisit dalam API/UI. Perubahan katalog tidak mengubah arti snapshot order yang sudah diterima.
- Checkout offline dengan preset tetap ditolak. Order tanpa preset tetap mempertahankan outbox/offline behavior.
- Idempotency retry memakai snapshot order awal dan tidak mengaplikasikan ulang aturan menu terbaru.
- Preset yang sudah dipakai menolak perubahan rule/cakupan, sesuai invariant preset lama.

## Keamanan/isolasi

Semua pilihan menu divalidasi terhadap `outletId` session; payload tidak boleh menentukan outlet. Management routes tetap OwnerGuard. Quote/create tetap authenticated outlet-scoped. Gunakan parameter Prisma terstruktur, tidak membuat query raw dari daftar ID. Composite constraints menjaga konsistensi outlet pada tabel penghubung.

## Acceptance criteria

1. Dialog preset menampilkan bagian bernama, nilai, periode, dan menu dengan jarak/layout yang nyaman; dapat discroll dan dipakai pada viewport ponsel sempit.
2. Pemilihan tanggal memakai date picker; tanggal akhir inklusif di UI dan dikonversi menjadi batas eksklusif awal hari lokal berikutnya.
3. Zona waktu perangkat digunakan untuk interpretasi tanggal dan UI memberi tahu pengguna.
4. Pemilih menu mendukung pencarian, checkbox, pilih/semua menu, reset, dan ringkasan item terpilih; menu inactive tidak dapat dipilih atau ditolak server sesuai policy final.
5. Preset kosong/legacy tetap berarti semua menu; order historis tak berubah.
6. Server quote/create menghitung persentase dan nominal tetap hanya terhadap eligible menu subtotal, membatasi fixed discount, mendistribusikan discount line-level deterministik, dan menghitung pajak setelah diskon.
7. Harga dan scope dihitung dari data katalog/order server; cross-outlet/unknown menu dan client total tampering ditolak.
8. Preset yang telah digunakan tidak bisa mengubah scope atau aturan finansial; arsip tidak mengubah order snapshot.
9. Refund quantity memakai order-time line discount allocations; refund event tetap append-only, capped, idempotent, manual-recorded-only, dan tidak mengubah stok.
10. Workbook v3 export/import mempertahankan sheet preset/menu codes dan `OrderLines.discountAmount`; import memvalidasi outlet, code menu, preset dan immutability.
11. Tes API mencakup validasi relasi, quote/create item terpilih vs tak terpilih, rounding/remainder, legacy-all-menu, idempotency, immutable used preset, cross-outlet rejection, dan refund reconciliation.
12. Flutter widget tests mencakup pemilih tanggal/validasi, pencarian/checklist menu, form spacing/scroll, loading/error/kosong, dan checkout quote.
13. Prisma validate/generate, API build/Jest, Flutter format/analyze/widget tests lolos. PostgreSQL migration/integration diuji pada disposable DB; jika belum tersedia, dinyatakan blocked secara eksplisit.

## Pilihan pendekatan

1. **Relasi tabel outlet-scoped many-to-many — dipilih.** Integritas referensial, validasi outlet lebih kuat, query order-scoped jelas. Memerlukan migration, Prisma Client generation, dan pembaruan workbook.
2. **Array kode menu di JSON.** Migration awal dan serialization sederhana tetapi tidak menjaga referential/outlet integrity dan meningkatkan resiko stale IDs.
3. **Cakupan per kategori.** Lebih ringkas untuk kategori tetapi tidak memenuhi kebutuhan memilih menu satu per satu dan kategori dapat berubah.

Pilihan pertama menjaga kebijakan tenant database dan kebutuhan menu spesifik. Biaya migration diterima demi integritas penjualan.

## Self-review

- Tanggal akhir yang inklusif UI dipadukan konsisten dengan API interval `[startsAt, endsAt)`.
- Semua-menu didefinisikan sebagai kumpulan kosong agar legacy presets tidak berubah maknanya.
- Quote subtotal klien tidak cukup untuk membuktikan cakupan menu; desain mengharuskan input line dan kalkulasi ulang harga server.
- `OrderLine.discountAmount` nullable membedakan transaksi baru yang punya alokasi eksplisit dari data lama tanpa snapshot; refund mempertahankan fallback legacy untuk baris lama.
- Pajak tetap atas seluruh order subtotal setelah diskon, sesuai keputusan pengguna dan kebijakan existing; tidak ada refund money-movement/stock restoration claim.
- Zona waktu perangkat adalah keputusan UX yang diminta pengguna; offset dapat berbeda antarperangkat, sehingga payload date instants tersimpan UTC dan UI menyebut timezone choice.
- Workbook update diperlukan supaya backup tidak kehilangan relasi dan snapshot finansial baru.
- Pengujian produksi/database tidak disiratkan; migration hanya diterapkan setelah disposable PostgreSQL test dan backup operator.
