# Rencana Implementasi: Kalender dan Target Menu untuk Preset Diskon

- **Status:** Rencana; menunggu persetujuan sebelum implementasi.
- **Tanggal:** 8 Oktober 2026.
- **Spesifikasi:** [Desain Kalender dan Target Menu untuk Preset Diskon POS](../specs/2026-10-08-pos-discount-menu-calendar-design.md).
- **Cakupan:** NestJS/Prisma API, migration, workbook v3, Flutter mobile, unit/widget tests.
- **Tidak termasuk:** menjalankan migration pada database produksi, upload/deploy VPS, merilis aplikasi mobile, atau mengubah kebijakan pembayaran/pajak.

## Invarian yang dipertahankan

- Outlet selalu berasal dari authenticated session; pilihan menu dari outlet lain ditolak.
- Preset dengan daftar menu kosong berarti semua menu, termasuk semua preset lama.
- Tanggal UI mengikuti zona perangkat. Mulai pada awal tanggal lokal; tanggal akhir inklusif dikonversi sebagai awal tanggal lokal berikutnya, disimpan UTC, interval API tetap `[startsAt, endsAt)`.
- Server menentukan harga, menu scope, discount, pajak, dan total. Quote hanya preview.
- Discount hanya mengurangi subtotal item eligible; pajak 11% tetap dihitung sesudah discount dari seluruh subtotal order.
- Alokasi diskon per `OrderLine` immutable; order lama dengan alokasi null tetap menggunakan fallback kalkulasi/refund legacy.
- Refund tetap manual-recorded-only, capped, idempotent, append-only, dan tidak memulihkan stok.

## Tahap 1 — Schema, DTO, dan migration outlet-scoped

### Tugas

1. Tambah model Prisma `DiscountPresetMenu` dengan outlet, preset, dan menu item; komposit foreign keys dan unique constraint memastikan join satu outlet.
2. Tambah `OrderLine.discountAmount Int? @map("discount_amount")`; nullable membedakan order lama.
3. Tambah relasi join ke `DiscountPreset` dan `MenuItem`; order-line discount snapshot diekspor tanpa mengubah baris lama.
4. Buat migration baru append-only untuk join, index/FK/check yang perlu, kolom nullable, serta mempertahankan semua preset lama sebagai mode all-menu (tanpa join rows).
5. Perbarui DTO preset agar menerima `menuCodes: string[]` dengan batas jumlah dan validasi duplicate/blank. Validasi business layer akan memeriksa kode menu ACTIVE dalam outlet.
6. Ubah quote DTO dari subtotal angka saja menjadi daftar line inputs `productId/menuCode`, quantity, modifier IDs; hapus/matikan kontrak quote subtotal tak terverifikasi dengan transisi API yang jelas.

### Selesai bila

- Prisma schema valid dan generated client memuat model/join serta nullable line discount.
- Migration SQL hanya additive, mempertahankan preset/order historis, dan memakai FK komposit outlet.
- Unit tests membuktikan daftar menu validasi, duplikasi/unknown/inactive/cross-outlet ditolak, dan preset kosong berarti all-menu.

## Tahap 2 — Service preset, quote, dan server order pricing

### Tugas

1. `InventoryService`: resolve `menuCodes` ke MenuItem outlet-scoped saat create/update; upsert/replace relasi pada update dalam transaksi.
2. Used-preset invariant: jika order telah memakai preset, larang perubahan type/value/window/menuCodes; izinkan name dan lifecycle hanya sesuai perilaku kebijakan sekarang.
3. Response list/save mencakup menuCodes dan nama menu dengan query terkontrol; hindari N+1.
4. `OrdersService.calculateDiscount`: resolve menu dan harga/modifiers dari katalog server untuk input quote lines; hitung total eligible subtotal dan diskon deterministik.
5. `resolveOrder`: ambil relasi preset, hitung jumlah diskon dengan round-half-up pada eligible subtotal; distribute memakai floor berbasis line gross dan remainder pada line eligible terakhir berdasarkan urutan input; simpan `discountAmount` per line, nol untuk yang tidak eligible.
6. Snapshot order menyertakan menuCodes, preset identity/value/amount/acceptedAt. Retry idempotent mengembalikan snapshot yang sama.
7. Pajak 11% pada seluruh subtotal dikurangi diskon total; service charge 0; validasi total dan batas integer tetap berlaku.
8. Amankan concurrent preset mutation vs checkout: dalam transaksi create order, baca konfigurasi aktif dan simpan snapshot konsisten; jangan bergantung pada quote sebelumnya.

### Selesai bila

- Service tests menguji all-menu legacy, satu/beberapa menu, item di luar cakupan, persentase round-half-up, fixed cap ke eligible subtotal, order all-ineligible, jumlah line/modifier, pajak/total, tampering dan idempotency.
- Outlet scoping diverifikasi untuk preset selection dan setiap menuCode.
- Tidak ada endpoint quote yang percaya angka subtotal atau total dari client.

## Tahap 3 — Refund dari alokasi historis per baris

### Tugas

1. Perluas tipe order line di `financialLineValues` dan refund allocator untuk `discountAmount: number | null`.
2. Untuk baris baru, gunakan line discount snapshot tepat; baris lama null memakai pembagian diskon legacy saat ini.
3. Validasi sum(line discounts) sama dengan order discount bila seluruh snapshot tersedia; fallback event/old data tidak backfill.
4. Refund kuantitas menggunakan gross, discount dan tax per-line order-time secara deterministik; history quantity dan cumulative cap tetap dipenuhi.
5. Amount-only refund menyimpan allocation konsisten dan tidak mengklaim line quantity; campuran amount dan quantity selection tetap ditolak.

### Selesai bila

- Financial tests menguji item eligible vs item noneligible, diskon remainder, refund parsial bertahap, final quantity remainder, legacy null snapshot, idempotency, dan sum allocation sesuai order.
- Order original, fulfillment state, dan stok tidak berubah saat void/refund.

## Tahap 4 — Workbook outlet v3

### Tugas

1. Naikkan `FORMAT_VERSION` menjadi `hallo-kafein-outlet-v3` dan tambahkan worksheet `DiscountPresets` untuk preset/aturan/menuCodes/aktif/timestamp.
2. Tambahkan `discountAmount` nullable pada `OrderLines`; pertahankan semua header v2 kompatibel untuk import sesuai aturan migration/format yang ada.
3. Export preset hanya dalam outlet scope dan serialisasi array dalam kolom JSON/header-based.
4. Import/validate memetakan source menu code ke menu tujuan dalam outlet target; konflik, code tidak tersedia, duplicate, outlet mismatch dan perubahan preset terpakai harus menghasilkan konflik/warning sesuai policy. Jangan overwrite order history atau relasi untuk preset terpakai.
5. Update row limits/worksheet order/meta docs/fixtures sesuai schema v3.

### Selesai bila

- `workbook.service.spec.ts` menguji round-trip v3 preset dan alokasi, legacy workbook compatibility, blank all-menu semantics, cross-outlet mapping dan immutability.
- XLSX export tidak kehilangan timezone/snapshot finansial lama; formula escaping dan limit tetap dites.

## Tahap 5 — Flutter date picker dan multi-select yang responsif

### Tugas

1. Update save payload di `PosApiClient` untuk menuCodes dan parse menuCodes saat fetch; gunakan katalog `fetchMenu()` yang telah dimuat Inventory.
2. Refactor `_DiscountPresetDialog` dengan `Form`, padding, `SizedBox`/section grouping yang jelas, `SafeArea`, max height dan scroll pada viewport sempit; hilangkan raw ISO input controllers.
3. Implementasi pemilih tanggal mulai/akhir melalui `showDatePicker`, menampilkan tanggal lokal terformat. Konversi start ke lokal midnight UTC; end-exclusive ke awal tanggal setelah end pilihan dihitung via konstruktor tanggal lokal sebelum toUtc.
4. Tambah label zona perangkat dan “tanggal akhir termasuk”; validasi periode di dekat bagian tersebut.
5. Tambah reusable-in-context modal multi-select searchable dengan checkbox, Semua menu, count/summary, reset, daftar ACTIVE, empty/loading/error; simpan stable menu codes.
6. Disable Save saat request/invalid; pertahankan selection/error bila API menolak. Jangan menambah dependency baru.
7. Preset list card menunjukkan ringkasan cakupan (“Semua menu” atau beberapa nama/“N menu”) dan rentang tanggal dalam waktu lokal, bukan string ISO mentah.

### Selesai bila

- Widget tests membuktikan kalender membuka, nilai tersimpan dengan batas UTC eksklusif yang benar, akhir inklusif, validasi tanggal, search/multi-select, semua menu, dan form scrollable/usable pada width sempit.
- `dart format` dan `flutter analyze` pada file berubah lolos.

## Tahap 6 — Checkout quote dengan line items

### Tugas

1. Perbarui checkout agar mengirim cart line/product IDs, quantities dan modifier IDs ke quote, dan invalidasi quote saat cart/preset berubah.
2. Quote response canonical termasuk line allocations atau minimal total diskon + eligible subtotal + informational item selection yang cukup UI.
3. Order create tetap mengirim preset ID; server hitung ulang. UI tidak mengirim jumlah diskon sebagai sumber kebenaran.
4. Perbarui fake API adapters dan fixtures/test flows.

### Selesai bila

- Checkout tests menunjukkan item yang tidak ikut promo tidak mengurangi total; quote refresh saat cart berubah; offline discounted order ditolak tanpa kehilangan cart; no-discount offline queue tidak berubah.

## Tahap 7 — Verifikasi dan handoff

### Pemeriksaan lokal

```bash
cd apps/api
npx prisma validate --config prisma.config.ts
npx prisma generate --config prisma.config.ts
npm run build
npm test -- --runTestsByPath src/inventory/inventory.service.spec.ts src/orders/orders.service.spec.ts src/orders/orders.financial.spec.ts src/data-transfer/workbook.service.spec.ts
npx prettier --check src/inventory/inventory.dto.ts src/inventory/inventory.service.ts src/orders/order.dto.ts src/orders/orders.service.ts src/data-transfer/workbook.service.ts
```

```bash
cd apps/mobile
dart format lib/features/pos/owner_inventory_screen.dart lib/features/pos/pos_api_client.dart lib/features/pos/checkout_screen.dart
flutter analyze lib/features/pos/owner_inventory_screen.dart lib/features/pos/pos_api_client.dart lib/features/pos/checkout_screen.dart
flutter test test/owner_inventory_screen_test.dart test/widget_test.dart test/pos_controller_test.dart
```

- Jalankan unit/widget checks terkait schema/service/workbook; build API akhir setelah semua edit.
- Uji migration/integration hanya pada disposable PostgreSQL test database yang disediakan khusus; tidak menjalankan terhadap VPS/production.
- Buka form melalui UI/widget/browser/preview test yang tersedia dan verifikasi area scroll, spacing, search dan tanggal pada viewport kecil.
- Periksa `git status` hanya untuk membedakan perubahan task; tidak stage/commit/push tanpa diminta.

### Release caveat

Perubahan ini menambah migration. Untuk produksi kelak, perlu release API + migration database + mobile app update. Jangan menjalankan migration/deploy tanpa permintaan/approval operasional yang eksplisit; task implementasi lokal ini tidak mencakup deployment.

## Urutan dependensi

1. Tahap 1 schema/DTO/migration skeleton.
2. Tahap 2 API service/quote/create.
3. Tahap 3 refund line allocation (mengandalkan field baru).
4. Tahap 4 workbook (mengandalkan relasi & field baru).
5. Tahap 5 mobile preset form/provider.
6. Tahap 6 quote checkout.
7. Tahap 7 semua checks, review preview/fitur dan final report.

Tahap 5 dapat membuat UI form date/menu di parallel setelah kontrak `menuCodes` API dipastikan, tetapi jangan menyelesaikan integration checkout sampai quote line input stabil.
