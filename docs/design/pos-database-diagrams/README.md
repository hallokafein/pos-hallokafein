# Hallo.Kafein POS — database & design diagrams

Paket ini berisi satu ERD dari schema Prisma yang diimplementasikan, use case campuran aktif/roadmap, dan diagram konseptual roadmap untuk Hallo.Kafein POS. **Schema Prisma dan perilaku API/mobile adalah sumber kebenaran implementasi.** Hanya `erd-implemented-v1.mmd` yang merepresentasikan model database aktual; diagram lain berstatus pada indeks dan bukan klaim fitur live atau skema siap migrasi. Bukan nasihat akuntansi/regulasi.

Status diperiksa terhadap kode per **8 Oktober 2026**. Perubahan sesudah tanggal tersebut perlu diaudit ulang.

## Kondisi implementasi yang relevan

- Prisma mendefinisikan **16 model** dengan enum, relasi, unique key dan index. ERD aktual meringkas model/atributnya; schema Prisma tetap sumber lengkap.
- Flutter menyediakan layar Inventory untuk Owner dan Barista: bahan/stok/biaya/HPP, resep, supplier/penerimaan, adjustment, paket tersegel/terbuka, serta mutasi.
- Resep dapat ditautkan ke menu yang ada atau membuat menu baru tertaut. Harga rekomendasi dihitung dari HPP dengan margin default 60%; hanya Owner yang dapat mengatur harga/margin menu.
- Order mencatat satu metode CASH/QRIS manual dan fulfillment PROCESSING/COMPLETED. QRIS tidak diverifikasi provider; tidak ada payment ledger, multi-tender, refund/void, reservation/FEFO order, PO, batch produksi, versioning menu/resep, analytics mart atau forecast.
- Database dapat menampung beberapa outlet independen, tetapi sesi POS terikat satu outlet; belum ada organisasi/grup multi-outlet per akun.

## Indeks diagram

| Status | Diagram | Berkas | Batas/cakupan |
|---|---|---|---|
| Implemented subset + roadmap | Use case Owner/Barista | [use-case.mmd](use-case.mmd) | `[AKTIF]` vs `[ROADMAP]` diberi label |
| Implemented — skema Prisma | ERD aktual v1 | [erd-implemented-v1.mmd](erd-implemented-v1.mmd) | 16 model aktual; bukan seluruh behavior API |
| Roadmap | ERD overview | [erd-overview.mmd](erd-overview.mmd) | Peta domain konseptual |
| Roadmap | ERD katalog & resep | [erd-catalog-recipe.mmd](erd-catalog-recipe.mmd) | Versioning, modifier terstruktur, konversi unit, batch |
| Roadmap | ERD pengadaan & inventori | [erd-inventory-procurement.mmd](erd-inventory-procurement.mmd) | PO, landed cost, reservation/FEFO, costing usulan |
| Roadmap | ERD penjualan & fulfillment | [erd-sales-fulfillment.mmd](erd-sales-fulfillment.mmd) | Session, tender, payment/refund events, reservation |
| Roadmap | ERD nutrisi & analitik | [erd-nutrition-analytics.mmd](erd-nutrition-analytics.mmd) | Bukti nutrisi, mart, forecast |
| Roadmap | Workflow order | [flow-order-fulfillment.mmd](flow-order-fulfillment.mmd) | Alternatif tender, reservation, refund, exception |
| Roadmap | Workflow pengadaan | [flow-procurement-production.mmd](flow-procurement-production.mmd) | PO, landed-cost, produksi batch |
| Roadmap | UML domain class | [class-domain.mmd](class-domain.mmd) | Kelas dan operasi domain usulan |
| Roadmap + implemented subset | Sequence order | [sequence-order-completion.mmd](sequence-order-completion.mmd) | Checkout/fulfillment saat ini plus jalur pembayaran/stok usulan |
| Roadmap | Sequence penerimaan | [sequence-goods-receipt.mmd](sequence-goods-receipt.mmd) | Lot dan cost reconciliation usulan |
| Roadmap | Sequence subresep | [sequence-subrecipe-batch.mmd](sequence-subrecipe-batch.mmd) | Batch/biaya produksi usulan |
| Roadmap | Data-flow BI/ML | [data-flow-bi-ml.mmd](data-flow-bi-ml.mmd) | ELT, quality gates, mart, forecast |

## Draw.io

[pos-database-diagrams.drawio](pos-database-diagrams.drawio) adalah dokumen visual native multi-page. Halaman use-case Owner, Barista, dan relasi dipisah agar terbaca; ERD implementasi aktual adalah halaman 16. Diagram lain mengikuti status roadmap di tabel. Mermaid merupakan rujukan teks untuk cakupan lengkap; draw.io adalah ringkasan visual yang perlu diperbarui bersama sumbernya. Petunjuk ada di [OPEN-IN-DRAWIO.md](OPEN-IN-DRAWIO.md).

## Konvensi

- Mermaid `usecase-beta` membutuhkan renderer kompatibel Mermaid 12+. Pada use case, relasi `include` menunjuk perilaku yang disertakan, sedangkan `extend` menunjuk use case dasar yang diperluas. Notasi crow’s-foot ERD: `||` tepat satu, `o|` nol/satu, `|{` satu/banyak, `o{` nol/banyak.
- ERD implementasi meringkas FK komposit outlet-scoped sebagai FK; periksa Prisma untuk constraint lengkap. ERD lainnya adalah model usulan.
- Diagram proses, class, sequence dan BI/ML yang berstatus roadmap adalah bahan diskusi, bukan kontrak runtime. Ekspor SVG/PNG perlu diperiksa keterbacaannya sebelum digunakan dalam laporan.
- Mermaid CLI/renderer tidak terpasang di workspace saat audit; render semua source `.mmd` belum dapat diverifikasi.

## Batas domain roadmap

Poin berikut adalah target desain masa depan dan **bukan** invariant yang ditegakkan Prisma v1: event pembayaran/multi-tender/refund, reservasi dan FEFO untuk order, histori versi menu/harga/resep, approval draft, konversi unit umum, subresep/batch, PO/landed-cost reconciliation, valuasi event, provenance nutrisi, mart/ELT/forecast. Sistem saat ini mencatat snapshot order dan mutasi stok, tetapi bukan ledger pembayaran/refund atau COGS line-level.

