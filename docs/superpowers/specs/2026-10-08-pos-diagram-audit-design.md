# Desain audit diagram dan dokumentasi POS Hallo.Kafein

## Tujuan

Membedakan kemampuan yang benar-benar diterapkan dari rancangan roadmap. Skema Prisma dan perilaku API/mobile menjadi acuan; konsep roadmap yang masih berguna dipertahankan tetapi tidak boleh terbaca sebagai fitur aktif.

## Sumber kebenaran dan cakupan

- Data: `apps/api/prisma/schema.prisma`.
- Perilaku: controller/service NestJS, kontrak auth/order/inventory/menu, serta Flutter POS dan Inventory.
- Diagram: 14 diagram Mermaid, README/petunjuk, dan draw.io multipage pada `docs/design/pos-database-diagrams/`.
- Dokumen proyek: `docs/PRD.md`, `docs/ROADMAP-DATA-COFFEE-SHOPS.md`, `docs/Architecture.md`, `docs/TECH-STACK.md`, dan root `README.md`.

## Fakta implementasi yang diverifikasi

- Flutter menyediakan Inventory untuk Owner dan Barista: bahan/stok, resep, supplier/penerimaan, penyesuaian/mutasi, biaya dan HPP.
- API mempunyai lot paket tersegel dan paket terbuka dengan shelf-life tracking.
- Resep Inventory dapat dikaitkan ke menu; membuat resep dapat pula membuat menu tertaut. API merekomendasikan harga dari HPP dengan margin default 60%; pengaturan harga/margin hanya Owner.
- Pembayaran QRIS dicatat manual. Order menyimpan satu `paymentMethod`, dan fulfillment memakai `PROCESSING`/`COMPLETED`.
- Tidak ada payment provider/ledger, multi-tender, refund/void, stock reservation/FEFO consumption, PO, produksi batch, versi menu/resep, data mart atau forecasting pada schema/implementasi yang diaudit.

## Pendekatan

1. Pertahankan diagram roadmap dan tandai status roadmap dengan konsisten pada README, judul/descriptor Mermaid, serta halaman draw.io terkait.
2. Jadikan `erd-implemented-v1.mmd` representasi model Prisma aktual, termasuk semua 16 model, enum, relasi dan unique/index penting. Tegaskan bahwa ini model database, bukan seluruh behavior API; jangan menambahkan model konseptual.
3. Pisahkan use case aktif dari roadmap. Cakup pencatatan POS, pembayaran manual, fulfillment, operasi Inventory bersama, serta pengaitan resep-menu dan aturan harga HPP/margin 60% dengan hak pricing Owner.
4. Tambahkan/sinkronkan halaman draw.io yang mengidentifikasi ERD implementasi aktual; jangan menggambar ulang seluruh paket. Pertahankan halaman konseptual sebagai roadmap.
5. Koreksi dokumentasi proyek yang terbukti stale tanpa mengubah sasaran produk atau menyatakan roadmap selesai. PRD tetap boleh mengecualikan procurement kompleks, integrasi pembayaran, refund, multi-merchant dan BI/ML dari sasaran MVP; status operasional Inventory yang sudah ada perlu dicatat akurat.
6. Workspace ini tidak memiliki metadata Git; tidak ada commit yang menjadi bagian pekerjaan.

## Batas pekerjaan audit dokumen

Audit diagram/dokumen tidak mengubah aplikasi atau Prisma schema/migrasi, dan tidak menghapus gagasan roadmap. Status implementasi tidak otomatis mengubah target produk.

## Pekerjaan aplikasi lanjutan yang disepakati terpisah

Setelah audit/sinkronisasi dokumentasi, implementasikan delete resep dan bahan baku pada Inventory UI/API: hard-delete hanya untuk data yang tidak memiliki referensi; jika ada histori, pertahankan arsip/nonaktif dan jelaskan alasan; jika masih ada penggunaan/stok aktif yang membahayakan integritas, tolak dengan prasyarat yang jelas. Untuk resep tertaut, hapus menu juga jika belum punya histori order; jika sudah direferensikan, pertahankan menu nonaktif dan order snapshot.
## Kriteria penerimaan

- README diagram mengelompokkan semua diagram menjadi implemented, implemented subset, atau roadmap dan menyatakan sumber kebenaran.
- ERD implementasi sesuai Prisma dan tidak memuat tabel roadmap.
- Use case membedakan aktif dan roadmap serta tidak menggambarkan fitur pembayaran/refund/reservasi yang belum tersedia sebagai fitur berjalan.
- README, PRD, roadmap, Architecture, dan Tech Stack tidak bertentangan dengan status Inventory/resep yang terverifikasi; batas MVP dan roadmap tetap jelas.
- Halaman draw.io terkait diberi status yang benar dan petunjuk menyebut jumlah halaman aktual.
- Validasi mencakup parse XML draw.io, pemeriksaan jumlah halaman/referensi dan syntax check Mermaid jika tooling tersedia. Keterbatasan renderer dilaporkan apa adanya.
