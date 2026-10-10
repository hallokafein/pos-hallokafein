# Struktur Codebase — Hallo.Kafein POS

POS (Point of Sale) untuk kafe/restoran **Hallo.Kafein**. Ada dua aplikasi utama: **Backend API** (NestJS) dan **Aplikasi Mobile POS** (Flutter).

---

## 1. Backend API — `apps/api/`

**Stack:** NestJS + TypeScript + Prisma ORM + PostgreSQL

### Modul (`src/`)

| Modul | Tanggung jawab |
|---|---|
| **`auth/`** | Login, token + sesi, owner-mode (elevasi via PIN), pembatasan laju (rate limit), provisioning outlet untuk owner baru |
| **`orders/`** | Pembuatan order, siklus status (processing → completed), kejadian finansial (void/refund), idempotency pakai `idempotencyKey` |
| **`menu/`** | Item menu (kode, nama, harga, kategori, grup modifier), aktif/nonaktif, seeding menu bawaan |
| **`inventory/`** | Item inventori dengan satuan (gram/ml/buah), lot kemasan, pelacakan kemasan terbuka + tanggal kedaluwarsa, gerakan stok (terima/penyesuaian/jual/buang), resep dengan komponen bahan dan sub-resep |
| **`data-transfer/`** | Laporan penggunaan stok berbasis Excel dan pembuatan/import workbook |
| **`reports/`** | Endpoint laporan penjualan |
| **`prisma/`** | Layanan Prisma (klien singleton) |

### Konsep data utama (Prisma schema: `prisma/schema.prisma`)

- **Multi-outlet:** semua data oleh `outletId` — user, menu, order, inventori, supplier semuanya milik satu outlet.
- **Dua peran user:** `OWNER` dan `BARISTA`; owner punya `ownerPinHash` opsional untuk aksi yang butuh privilese.
- **Reservasi inventori:** order line bisa me-reservasi stok (status: ACTIVE → CONSUMED/RELEASED). Pembelian dipisah dari pengurangan stok aktual.
- **Siklus kemasan:** lot tertutup → kemasan terbuka dengan sisa kuantitas, tanggal use-by, status (OPEN/EMPTY/EXPIRED/DISCARDED).
- **Gerakan stok (`StockMovement`)** adalah sumber kebenaran untuk perubahan inventori; tertaut balik ke goods receipt, order line, penyesuaian manual, atau pembuangan.
- **Resep** bisa berdiri sendiri atau terikat ke item menu; mendukung sub-resep lewat `RecipeComponent`.
- **Idempotency:** order, kejadian finansial, dan gerakan stok semuanya punya `idempotencyKey` + request hash agar tidak ada pemrosesan ganda.

### Skrip CLI (`src/cli/`)

- `create-outlet.ts`
- `deactivate-test-user.ts`

### Testing

Jest untuk unit/integration test (service & controller). Ada suite terpisah untuk integration PostgreSQL (inventory reorder, pricing policy, umum).

---

## 2. Aplikasi Mobile POS — `apps/mobile/`

**Stack:** Flutter + Dart

### Struktur

| Area | Isi |
|---|---|
| **`lib/data/local/`** | `app_database.dart` — DB lokal SQLite lewat **Drift** (offline-capable, dengan file generated `app_database.g.dart`) |
| **`lib/features/pos/`** | UI + logika POS utama: |
|  | • `auth_screen.dart` — halaman login |
|  | • `cashier_screen.dart` — layar kasir utama |
|  | • `checkout_screen.dart` — alur checkout order |
|  | • `pos_controller.dart` — state/kontroler sesi POS |
|  | • `pos_api_client.dart` — klien HTTP ke backend |
|  | • `pos_order_repository.dart` — repositori abstraksi untuk persistensi/sinkronisasi order |
|  | • `pos_repository.dart` — akses data umum |
|  | • `pos_session.dart` — state sesi POS saat ini |
|  | • `pos_models.dart` — model bersama |
|  | • `discount_provider.dart` — logika penerapan diskon |
|  | • `owner_inventory_screen.dart`, `owner_pricing_screen.dart` — layar inventori/harga khusus owner |
|  | • `inventory_cards.dart`, `inventory_recipe_editor.dart`, `inventory_report_tabs.dart` — UI inventori |
|  | • `queue_history_screen.dart` — riwayat order |
|  | • `rupiah_input_formatter.dart` — format input mata uang (IDR) |
| **`lib/shared/`** | UI reuse: `motion.dart`, `brand_cat_icon.dart` (aset/bantu branding) |
| **`test/`** | Flutter widget/unit test: `pos_api_client_test.dart`, `owner_inventory_screen_test.dart`, dan lain-lain |

### Dependensi mobile yang menonjol

- `drift` + `drift_flutter` — DB offline lokal
- `flutter_riverpod` — manajemen state
- `dio` — klien HTTP
- `flutter_secure_storage` — penyimpanan aman lokal (token/PIN)
- `go_router` — navigasi
- `excel_community` — import/export Excel di mobile
- `file_picker` — pemilihan file (mis. import stok Excel)

---

## 3. Dokumen & Desain

Ada di `docs/`:

- `PRD.md`, `TECH-STACK.md`, `ROADMAP-DATA-COFFEE-SHOPS.md` — produk/spesifikasi
- `Architecture.md`, `DESIGN-SYSTEM.md` — arsitektur dan sistem desain UI
- `testing.md`, `testing-blackbox-whitebox.md` — pendekatan pengujian
- `superpowers/` — dokumen spesifikasi, termasuk desain "online-only POS stock reservations" terbaru (`2026-10-10-online-only-pos-stock-reservations-design.md`)
- `production-operations.md`, `deploy-update-diskon-refund-bi-vps.md` — catatan operasi/deploy

---

## 4. Alur Kerja Utama

1. Barista buka aplikasi Flutter POS → autentikasi ke NestJS API → dapatkan token sesi.
2. Selama shift, aplikasi bekerja **offline-capable** lewat DB lokal Drift; order dan interaksi stok di-antre/ disinkronkan melalui `pos_api_client` + repositori.
3. Backend menegakkan **isolasi outlet** (semua query di-scoping `outletId`), **idempotency** pada operasi tulis, dan **owner-mode PIN** untuk aksi sensitif (inventori/harga/finansial).
4. Inventori dipantau di beberapa tingkat: item → lot kemasan → kemasan terbuka (dengan kedaluwarsa); resep menghubungkan item menu ke konsumsi bahannya.
5. Perubahan stok mengalir lewat catatan `StockMovement` yang tertaut ke receipt, penjualan (via reservasi), pembuangan, atau penyesuaian — ada jejak audit, bukan cuma update counter.
6. Owner bisa import/export Excel lewat modul data-transfer dan menjalankan laporan penjualan/inventori.

---

*File ini berada di `docs/codebase.md`.*
