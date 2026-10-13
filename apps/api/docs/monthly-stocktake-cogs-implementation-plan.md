# Implementation Plan: Opname Bulanan dan Laporan COGS

- **Status:** Draf untuk review; belum dieksekusi
- **Spesifikasi sumber:** [monthly-stocktake-cogs-design.md](./monthly-stocktake-cogs-design.md)
- **Target:** Backend NestJS/Prisma, PostgreSQL, Flutter POS, dan ekspor laporan
- **Prinsip:** Tahap implementasi baru dimulai setelah spesifikasi dan checkpoint terbuka disetujui.

## Tujuan implementasi

Menyediakan proses opname semua persediaan aktif pada cutoff bulanan, pencatatan oleh staf, approval oleh Owner, saldo penutupan historis yang dapat diaudit, serta laporan outlet yang merekonsiliasi nilai persediaan awal + penerimaan + penambahan stok non-pembelian − persediaan akhir menjadi COGS aktual operasional, dibandingkan HPP teoritis transaksi selesai. Pergerakan setelah cutoff harus tetap tercermin pada stok live.

## Invarians yang tidak boleh dilanggar

- Outlet selalu berasal dari identitas sesi terautentikasi dan seluruh query/mutasi dibatasi outlet.
- Semua item aktif pada cutoff masuk roster; count nol harus eksplisit, tidak dihitung bukan berarti nol.
- Penerimaan hanya barang yang benar-benar diterima dan sudah mem-post ledger receipt; PO yang belum diterima tidak masuk.
- Semua approval/posting idempotent dan atomik dengan closing snapshot dan ledger adjustment.
- Approval memperbaiki saldo live tanpa menimpa mutasi setelah cutoff; konflik bersamaan memerlukan kalkulasi ulang/review.
- Saldo dan nilai historis yang sudah disetujui tidak dihitung ulang dari data master saat ini.
- HPP historis berasal dari snapshot transaksi; refund completed tidak otomatis membalik stok/HPP, sedangkan void processing yang melepaskan reservasi bukan konsumsi penjualan.
- `WASTE`, `ADJUSTMENT`, `RECEIPT`, `SALE_CONSUMPTION`, variance fisik, dan theoretical usage dibedakan di laporan.
- Kemasan yang tercatat sebagai inventory dipelihara dalam unit dasar pcs; pembelian pack hanya dikonversi sekali dan HPP kemasan masuk ke resep/menu yang sesuai.
- Cup mengikuti varian menu/ukuran; sedotan opsional hanya dikonsumsi bila pilihan pelanggan terekam (atau kebijakan menyatakan selalu diberikan).
- Jangan tampilkan COGS final tanpa baseline/cost/coverage yang valid; jangan tafsirkan variance sebagai waste tanpa bukti.
- Tidak mengubah atau menghapus migrasi yang telah dipakai; schema change selalu append-only.

## Urutan fase

### Fase 0 — Review dan bekukan keputusan produk

**Tujuan:** Hilangkan ambiguitas yang akan mengubah schema, cutoff, report, atau UX sebelum coding.

**Tindakan:**
- Review spesifikasi desain dan pertanyaan §19 pada spesifikasi sumber.
- Bekukan: varian cup/tutup/sedotan yang dikelola, konversi pak-ke-pcs, apakah sedotan selalu diberikan atau opsional, cara mencatat pilihan sedotan; mode keluaran awal (Excel saja vs layar/mobile); waktu pembuatan roster (sebelum/tepat cutoff vs rekonstruksi pasca-cutoff); penanganan barang expired/tidak layak; adjustment positif; revisi periode lama; definisi COGS; dan baseline pertama.
- Tegaskan apakah fitur dapat di-rollout sebagai laporan operasional provisional sebelum baseline lengkap atau harus menunggu baseline untuk angka final.

**Gate:** User menyetujui jawaban/checkpoint. Tidak ada migration atau implementasi sebelum gate ini.

### Fase 1 — Inventaris kemasan, konversi pembelian, dan biaya per porsi

**Tujuan:** Pastikan cup dan sedotan yang dipilih tercatat konsisten sebagai persediaan pcs dan masuk ke HPP hanya pada menu/pesanan yang memakainya, sebelum angka baseline dan COGS bulanan dibuat.

**Keputusan prasyarat:** Fase ini baru diimplementasikan setelah daftar SKU/ukuran, pcs per pak, perlakuan tutup, serta kebijakan sedotan (wajib atau opsional) dikonfirmasi. Default yang direkomendasikan: cup per ukuran sebagai inventory `EACH` dan line resep (umumnya 1 pcs per porsi); sedotan opsional lewat modifier/pilihan yang tercatat di transaksi.

**Kemungkinan file:**
- `apps/api/src/inventory/inventory.dto.ts`, `inventory.service.ts`, dan spec penerimaan/item/resep
- `apps/api/prisma/schema.prisma` hanya jika konversi kemasan tak dapat direpresentasikan dengan packageQuantity yang ada; hindari field duplikat bila model yang ada cukup
- `apps/mobile/lib/features/pos/pos_api_client.dart`
- `apps/mobile/lib/features/pos/owner_inventory_screen.dart` dan form receipt/item terkait
- `apps/mobile/lib/features/pos/inventory_recipe_editor.dart` untuk bahan cup dan mapping varian resep
- Tests API inventory, mobile api client, editor resep, dan order snapshot sesuai jalur yang disentuh

**Tindakan:**
- Audit apakah `packageQuantity`, `packageLabel`, dan alur receipt sekarang bisa digunakan untuk konversi per pak ke base unit. Pilih kontrak input yang tidak menyimpan stok paket dan pcs sekaligus.
- Saat receipt kemasan, masukkan jumlah pak, jumlah pcs per pak, total biaya, dan tampilkan preview total pcs + biaya/pcs sebelum posting. Jika alur receipt sedia tidak dapat mendukung paket tanpa shelf-life tracking, perbaiki alur general-purpose dengan test tanpa mengubah FIFO package lifecycle.
- Setiap ukuran/jenis kemasan memakai item berbeda (mis. Cup 12 oz, Cup 16 oz, Straw standar); unit dasar `EACH`, kuantitas resep dalam pcs.
- Tambahkan cup ke resep menu/ukuran yang tepat; pastikan transaction components/order recipe snapshot, HPP per porsi, dan `SALE_CONSUMPTION` menggunakan pcs dan biaya historis yang sama.
- Sedotan opsional harus dimodelkan sebagai modifier/pilihan yang tercatat, termasuk pilihan “tanpa sedotan”. Hanya pesanan dengan sedotan terpilih mengonsumsi item; jika Owner menetapkan sedotan selalu diberikan, konsumsi masuk base recipe.
- Pastikan import/export dan baseline opname menampilkan kemasan dalam pcs dan tak menggandakan jumlah pack.
- Uji contoh harga: 5 pak × 100 pcs = 500 pcs; total pembelian Rp50.000 menghasilkan estimasi rata-rata Rp100/pcs sebelum moving-average lain.

**Tes/exit criteria:**
- Receipt pak menghasilkan 500 pcs, nilai total tepat sekali, moving average benar, idempotent retry tidak menggandakan stok.
- Tanpa shelf-life tracking, kemasan tetap dapat diterima sebagai stok reguler (kecuali audit membuktikan jalur saat ini sudah mendukung).
- HPP cup bertambah untuk menu yang memiliki cup line dan tidak untuk menu lain.
- Sedotan opsional hanya masuk recipe snapshot, consumption, dan HPP aktual-teoritis bila terpilih; refund completed tidak mengembalikan stok.
- Opname menghitung pcs; 2 pak tersegel + sisa pcs kemasan terbuka dapat direkonsiliasi tanpa double count.

### Fase 2 — Model domain, valuasi historis, dan desain transaksi

**Kemungkinan file:**
- `apps/api/prisma/schema.prisma`
- `apps/api/prisma/migrations/<timestamp>_monthly_stocktake/`
- `apps/api/src/inventory/stocktake.service.ts` (baru, setelah pemisahan tanggung jawab disetujui)
- `apps/api/src/inventory/stocktake.dto.ts` (baru)
- util domain terfokus dalam `apps/api/src/inventory/` bila diperlukan

**Tindakan:**
- Rancang model period, revision, status, timezone, cutoff, baseline/prior close reference, prepared/approved/reopened actors/times/reasons, idempotency key, dan item roster snapshots.
- Simpan per item snapshot ID/kode/nama/kategori/unit, book quantity/value at cutoff, counted quantity, unit cost/value, completeness/variance, row count actor/time/note.
- Simpan closing balance per item beserta unit cost/valuation dan relasi period yang unik untuk outlet/bulan/revisi.
- Tambahkan constraint unik/FK composite outlet-scoped dan index untuk query periode, item, status, cutoff, serta gerakan ledger.
- Tetapkan status workflow eksplisit (minimum: draft, submitted/review, approved/closed, reopened/revision, jika perlu cancelled) dan transisi yang sah.
- Tentukan metode valuasi cut-off yang reproduktif berdasarkan weighted moving average dan ledger historis. Jangan pakai `InventoryItem.averageUnitCost` terkini untuk laporan masa lalu.
- Tentukan strategi saldo buku cutoff. Rekomendasi: serialisasi/ledger replay dari closing snapshot sebelumnya ditambah receipt, sale consumption, waste, adjustment sampai cutoff; dokumentasikan bagaimana ledger mundur menangani item legacy tanpa baseline.
- Tetapkan mekanisme menjaga saldo live ketika approval terlambat: selisih fisik dibanding book-at-cutoff ditambahkan ke current live balance hanya jika ledger lengkap, dengan pemeriksaan concurrency dan reserved quantity.
- Buat migration append-only dan uji Prisma generate/migration pada database test disposable.

**Tes/exit criteria:**
- Schema valid; migration deploy dan rollback/restore plan dinilai pada database test, tidak production.
- Constraint mencegah duplicate active/final close per outlet/periode/revisi dan cross-outlet rows.
- Unit test fungsi transisi status, cutoff calendar timezone, decimal valuation, signed variance, dan snapshot closing.

### Fase 3 — API roster, hitung draft, dan review variance

**Kemungkinan file:**
- `apps/api/src/inventory/inventory.controller.ts` atau controller opname terpisah
- `apps/api/src/inventory/inventory.module.ts`
- `apps/api/src/inventory/stocktake.service.ts`
- `apps/api/src/inventory/stocktake.dto.ts`
- `apps/api/src/inventory/*.spec.ts`

**Kontrak konseptual (nama final setelah review):**
- Buat/dapatkan draft untuk periode outlet.
- Ambil roster dan progress hitungan, dengan paging/filter bila volume memerlukan.
- Upsert batch/satuan hitungan fisik dengan validasi unit, eksplisit nol, alasan/catatan opsional, serta optimistic revision untuk edit bersamaan.
- Ambil review/preview berisi book-vs-count, cutoff values, item belum dihitung, cost completeness, serta gerakan setelah cutoff.

**Tindakan:**
- Bentuk roster berdasarkan cutoff, termasuk item yang dinonaktifkan setelah cutoff jika desain roster historis mengharuskannya.
- Hitung `varianceQuantity = countedQty - bookQtyAtCutoff` dan nilai dengan unit cost cutoff; tampilkan nilai tak diketahui sebagai unknown, bukan nol.
- Validasi `EACH` integer, desimal maksimal sesuai `Decimal(14,3)`, nonnegative count, UUID/item outlet scope, item roster dan periode writable.
- Setiap hitungan menyimpan editor/time dan optimistic concurrency/revision agar input dua petugas tidak menimpa tanpa deteksi.
- Otorisasi API: authenticated Barista/Owner boleh draft/count sesuai keputusan; hanya Owner mode boleh approve/reopen.
- Pastikan `AuthGuard`, `OwnerGuard`, global validation pipe, dan error format konsisten dengan controller lain.

**Tes/exit criteria:**
- Controller/service tests untuk tenant boundary, forbidden staff approval, missing/duplicate rows, zero vs uncounted, inactive-after-cutoff handling, invalid precision, duplicate/idempotent writes, dan edit race.
- Test API contract memvalidasi response dan error yang akan dipakai Flutter.

### Fase 4 — Owner approval, posting adjustment, close/reopen audit

**Kemungkinan file:**
- `apps/api/src/inventory/stocktake.service.ts`
- `apps/api/src/inventory/inventory.module.ts`
- `apps/api/src/inventory/stocktake.service.spec.ts`
- `apps/api/test/*` PostgreSQL integration test baru atau penambahan ke suite domain terkait

**Tindakan:**
- Approve hanya jika semua row roster lengkap dan semua biaya/baseline memenuhi kebijakan final yang disetujui.
- Dalam transaksi serializable/locking: validasi status/revisi dan ledger cutoff, hitung ulang preview, verifikasi current stock dan reserved quantity, tulis inventory adjustments untuk variance yang memang memerlukan koreksi live, simpan closing snapshot, approval audit event, status lock, dan idempotency result.
- Pisahkan posting koreksi cutoff dari live correction: adjustment harus mempertahankan pergerakan setelah cutoff dan nilai cost yang dipakai harus eksplisit. Evaluasi dampak current `adjustStock` pada average cost; hindari menaikkan/menurunkan moving average untuk write-off hitungan tanpa kebijakan cost adjustment yang disepakati.
- Tahan approval dan minta review ulang bila receipt/sale/waste/adjustment berubah antara review dan approval, jika roster berubah, atau jika baseline tidak lengkap.
- Reopen Owner-only dengan alasan; buat revisi baru dan event audit. Jangan mengedit/hapus close/ledger lama.
- Bila bulan lampau direvisi, mark periode closed setelahnya sebagai stale/review required; jangan rewrite otomatis.

**Tes/exit criteria:**
- Duplicate approval retry hanya menghasilkan satu set adjustment.
- Simulasikan penerimaan/penjualan setelah cutoff sebelum approval: closing tetap count fisik cutoff, stok live menyertakan seluruh mutasi pasca-cutoff.
- Race bersamaan, reservation, negative stock, stale preview, idempotency, close/reopen/reapprove, serta periode berantai diuji.
- Integration PostgreSQL verifikasi transaksi, constraint, serializable retry, outlet isolation, dan audit permanence.

### Fase 5 — Baseline awal dan laporan COGS domain

**Kemungkinan file:**
- `apps/api/src/inventory/stocktake.service.ts`
- `apps/api/src/reports/cogs-report.service.ts` (baru) atau service terpisah di inventory/report domain
- `apps/api/src/reports/*.spec.ts`
- `apps/api/src/reports/sales-report.module.ts` atau module report yang sesuai
- `apps/api/src/inventory/stock-reconciliation.ts` hanya jika fungsi reconciliation yang ada dapat digunakan tanpa mengubah semantiknya

**Tindakan:**
- Buat baseline opname pertama yang jelas ditandai sebagai opening balance, memerlukan count dan Owner approval.
- Susun service per outlet/bulan dari closing snapshot awal/akhir, receipts yang posted berdasarkan waktu penerimaan, approved non-purchase additions, adjustment/waste, dan theoretical sales.
- Gunakan transaksi `COMPLETED`, snapshot HPP/historic transaction components, dan coverage explicit; refund memengaruhi pendapatan tetapi bukan HPP/stok; void `PROCESSING` tidak dimasukkan sebagai consumption.
- Definisikan signed value formula secara konsisten dengan movement ledger dan cost valuation, dan rekonsiliasi per item hingga total.
- Hasilkan dua variances berbeda: physical variance (fisik vs book at cutoff) dan theoretical/ledger consumption variance. Tampilkan COGS actual vs HPP teoritis hanya sebagai perbandingan, bukan label waste otomatis.
- Handle biaya tidak tersedia, data legacy, active item roster yang tidak dapat direkonstruksi, missing baseline, cost zero, rounding, returns, serta months reopened.
- Pastikan formula tidak menjumlahkan movement values yang sama lagi di atas opening+receipt-closing formula (hindari double count).

**Tes/exit criteria:**
- Contoh numerik dari spec Rp1.000.000 + Rp600.000 − Rp720.000 = Rp880.000.
- Rumus per item lalu aggregate sama; negative/positive adjustment, receipt setelah cutoff, waste, reopened revision dan historical cost diuji.
- HPP snapshot coverage, refund, void, sale-after-cutoff, old recipe changes, and unknown historic snapshot tests.
- Tidak ada final report bila coverage mensyaratkan baseline/cost tetapi datanya tidak tersedia.

### Fase 6 — Endpoint report dan ekspor

**Kemungkinan file:**
- `apps/api/src/reports/cogs-report.controller.ts` (baru) dan module/controller yang sesuai
- `apps/api/src/reports/cogs-report.service.ts`
- atau `apps/api/src/data-transfer/stock-usage-report.service.ts` jika workbook diperluas; hindari memadukan query, domain calculations, dan workbook formatting tanpa batas yang jelas
- `apps/api/src/data-transfer/stock-usage-report.service.spec.ts`
- controller/module registration dan DTO baru

**Tindakan:**
- Sediakan query periode bulan dengan validasi kalender lokal/timezone outlet; outlet berasal dari sesi.
- Endpoint report read mengikuti akses yang diputuskan (draft/review vs final) dan mengembalikan status/coverage yang eksplisit.
- Ekspor workbook mengikuti pola report yang ada, menambahkan sheet ringkasan COGS, detail per item, opname/audit, receipt, consumption, waste/adjustment dan referensi snapshot. Pastikan angka bisa direkonsiliasi ke total.
- Jangan menyatakan report sebagai certified accounting; jelaskan moving average, komponen yang tidak masuk (labor/overhead/landed cost), COGS includes depletion/waste, timezone dan status coverage.
- Hindari row/size truncation diam-diam; paginate/stream/batasi dengan error jelas seperti ekspor yang ada.

**Tes/exit criteria:**
- API/controller auth, date boundary, timezone, outlet isolation, draft/final/reopened status.
- Workbook test membaca file XLSX hasil interface yang akan dipakai dan memeriksa sheet/header/rumus/nilai sample/coverage.
- Batas ukuran/range diuji; kegagalan tidak dianggap sukses.

### Fase 7 — Flutter: input opname bulanan dan persetujuan Owner

**Kemungkinan file:**
- `apps/mobile/lib/features/pos/pos_api_client.dart`
- `apps/mobile/lib/features/pos/pos_models.dart` bila ada model terstruktur yang tepat
- `apps/mobile/lib/features/pos/pos_controller.dart`/repository hanya jika mengikuti pola data state yang berlaku
- `apps/mobile/lib/features/pos/owner_inventory_screen.dart`
- `apps/mobile/lib/features/pos/inventory_report_tabs.dart` atau screen baru untuk stocktake/report sesuai pilihan output
- `apps/mobile/test/pos_api_client_test.dart`, `pos_api_contract_test.dart`, `owner_inventory_screen_test.dart`, dan test widget baru jika perlu

**Tindakan:**
- Tambahkan client method draft/list/count/review/approve/reopen memakai auth/session aktif; mode offline tidak boleh mengirim opname.
- UI draft menampilkan semua item roster dengan kuantitas sistem, unit, hitungan fisik, status belum dihitung, variance dan note. Mendukung explicit zero, save progress, refresh/error/retry tanpa kehilangan draft.
- Tambahkan layar review Owner yang menampilkan item belum lengkap, nilai perubahan, coverage/cost unknown, post-cutoff movements dan peringatan sebelum approve.
- Owner mode dan role diuji di UI untuk usability tetapi enforcement tetap server-side.
- Tampilkan status closed/reopened/revision dan jelaskan konsekuensi edit; jangan memungkinkan edit final tanpa reopen.
- UX aksesibilitas: label jumlah+unit, input angka sesuai EACH/decimal, fokus keyboard, semantic states, loading/empty/error/large list.

**Tes/exit criteria:**
- Unit API client contract/error/offline; widget tests untuk data count, zero vs missing, roles, approval confirmation, stale preview, retry, closed/read-only.
- Flutter analyze dan tests terkait. Uji alur end-to-end melalui interface Flutter pada API test environment.

### Fase 8 — Uji lintas domain, migrasi data, dan pilot

**Tindakan:**
- Jalankan migration pada database disposable yang menyerupai versi schema production; jalankan Prisma generate, API build, lint, test, e2e/integration yang tersedia, Flutter analyze/test.
- Gunakan fixture outlet baru: receipt kemasan pak-ke-pcs, recipe cup, modifier sedotan opsional, baseline awal, manual/supplier receipt, completion, void, refund, waste, positive/negative adjustment, package tracking, monthly close, post-cutoff mutation, reopen.
- Rekonsiliasi workbook secara independen dari row-level ledger dan closing snapshot; pastikan tidak ada double-count.
- Uji outlet isolation, authorization, idempotency, concurrent sale/receipt/count approval, timezone boundary, DST-safe timezone handling, and history coverage.
- Lakukan dry run pada test/staging yang memiliki backup dan tidak berisi production mutation. Minta Owner memeriksa hitungan fisik dan contoh report.
- Produksi: deploy migration + API + client sesuai proses release yang disetujui; jalankan baseline terverifikasi; pantau health/log; jangan menganggap restart saja membangun image baru.

**Exit criteria:** seluruh check wajib lulus, report diperiksa dari interface nyata, angka sample disetujui, rollback/restore strategy jelas. Tidak melakukan deploy/push tanpa otorisasi eksplisit.

## Target file/komponen ringkas

| Area | Target paling mungkin | Catatan |
| --- | --- | --- |
| DB | `apps/api/prisma/schema.prisma`, migration baru | Snapshot/close/approval audit dan constraints. |
| API domain | `apps/api/src/inventory/stocktake.*` | Dipisah dari inventory service yang besar bila tanggung jawab opname cukup berbeda. |
| API report | `apps/api/src/reports/cogs-report.*` atau perluasan report data-transfer | Pisahkan kalkulasi domain dari formatting XLSX. |
| Auth/wiring | `inventory.module.ts`, reports module/controller | Owner approval enforced server-side; outlet scope dari session. |
| Flutter network/state | `pos_api_client.dart`, provider/controller/model terkait | Ikuti pola Riverpod/API client existing. |
| Flutter UI | `owner_inventory_screen.dart`, `inventory_recipe_editor.dart`, `inventory_report_tabs.dart` | Receipt pack-to-pcs, recipe mapping kemasan, opname; mode report menunggu review. |
| Tests | API unit/controller/integration; Flutter client/widget/contract | PostgreSQL integration test wajib untuk approval ledger semantics. |
| Docs | `apps/api/docs/monthly-stocktake-cogs-design.md` dan dokumentasi runbook laporan | Update sesudah implementasi sesuai perilaku verified; jangan klaim lebih dari yang dirilis. |

## Rencana tes pada tingkat fitur

### Rumus nilai

1. Baseline nilai awal dan periode pertama tanpa baseline.
2. Konversi pembelian pak kemasan ke pcs, moving-average update, dan idempotent retry.
3. Beberapa receipt harga berbeda yang memperbarui moving average.
4. Receipt hanya dihitung bila diterima/posting di dalam periode.
5. HPP cup tepat per varian menu; sedotan opsional hanya terhitung pada pilihan yang tercatat.
6. Count fisik kemasan per pcs termasuk paket terbuka/segel tanpa double count.
7. Count fisik lebih besar/kecil dari book; adjustment positif/negatif dan rounding.
8. Waste eksplisit plus variance opname; kedua rincian tampak dan total depletion tidak dihitung ganda.
9. Item dengan biaya unknown/zero dan snapshot historis tidak lengkap.
10. Nilai total = penjumlahan item (dengan rounding policy yang ditentukan).

### Periode dan workflow

1. Cutoff akhir bulan di Asia/Jakarta dan timezone outlet lain; batas inklusif/exclusive.
2. Item aktif pada cutoff kemudian archived/created; roster sesuai policy yang disetujui.
3. Explicit zero, uncounted, stale draft, two count editors, double submit/approval.
4. Receipt/sale/waste/adjustment setelah cutoff tetapi sebelum approval; stock live mempertahankan movement.
5. Concurrent transaction saat approval; stale preview ditolak atau dihitung ulang dengan review.
6. Close lock, Owner reopen reason, correction revision, downstream-period review.
7. Owner vs Barista, cross-outlet access, stale/expired owner mode.

### Penjualan dan report

1. Complete sale menambah theoretical/stock usage sesuai transaction snapshot.
2. Processing void release reservation, tidak masuk HPP final.
3. Completed refund mengurangi recorded net revenue sesuai alokasi tapi tidak memulihkan stock/HPP.
4. Legacy HPP null/missing recipe memberi coverage null/partial, bukan HPP dari recipe current.
5. Report API response dan workbook sample dibuka/diuji melalui endpoint/user interface actual.

## Risiko teknis yang harus ditangani sebelum coding

- Rumus stok awal + receipt − closing dan penjelasan movement breakdown berpotensi double-count jika dijumlahkan dalam report; implementasi harus menetapkan formula utama dan komponen rekonsiliasi terpisah.
- `InventoryItem.isActive` tidak menyimpan history; membuat roster tepat setelah akhir bulan mungkin tidak bisa merekonstruksi inventory aktif saat cutoff tanpa pre-created snapshot atau schema history tambahan.
- Approval setelah cutoff perlu adjustment ledger yang memelihara movement pasca-cutoff. Perilaku `adjustStock` sekarang mengubah weighted average cost; jangan reuse tanpa memastikan dampak nilai snapshot persediaan.
- Closing value memerlukan historical cost per item pada cutoff. Current `averageUnitCost` bukan sumber historis yang aman bila harga berubah kemudian.
- Roster besar membutuhkan pagination/bulk entry dan ukuran workbook yang ditetapkan; total row dan approval transaction jangan melebihi kapasitas database.
- Varian cup/tutup/sedotan dan kebijakan apakah sedotan opsional masih menunggu keputusan. Expired physical stock, returns, vendor credits, landed cost, yield/waste normal, dan overhead berada di luar detail yang sepenuhnya disepakati; tangani hanya setelah keputusan tertulis.
- Build API terakhir pernah gagal pada syntax error lokal di `apps/api/src/orders/orders.service.ts`; sebelum gate implementasi/build, periksa working tree saat itu dan jangan menimpa perubahan user yang tidak berkaitan.

## Checklist review sebelum implementation

- [ ] Spesifikasi desain disetujui, termasuk pertanyaan §19.
- [ ] COGS label/rumus dan perlakuan positive adjustments disetujui.
- [ ] Baseline pertama dan status report tanpa baseline disetujui.
- [ ] Waktu/cara membuat roster cutoff disetujui; archived-after-cutoff dipertimbangkan.
- [ ] SKU/ukuran cup, tutup jika dicatat, straw, dan pcs-per-pack sudah ditentukan.
- [ ] Sedotan selalu diberikan atau modifier/pilihan opsional sudah diputuskan.
- [ ] Penerimaan pak menampilkan konversi pcs dan harga per pcs sebelum posting.
- [ ] Expired/unsellable physical inventory dan nilai write-off disepakati.
- [ ] Reopen dan downstream-close dependency disetujui.
- [ ] Keluaran: export only atau UI/mobile + export ditetapkan.
- [ ] Rencana migration/API/mobile/report dan sumber daya pilot disetujui.

**Next step:** Pemilik produk meninjau file ini bersama [spesifikasi desain](./monthly-stocktake-cogs-design.md). Setelah revisi/approval kedua dokumen dan keputusan kemasan selesai, implementasi dimulai per fase: Fase 1 menetapkan/menyelesaikan pemakaian cup-sedotan; fase berikutnya mengembangkan opname/COGS. Tidak ada pekerjaan coding sebelum keputusan gate Fase 0 selesai.
