# Hallo.Kafein POS — Peta Aplikasi & Bahan Diagram UML

Dokumen tunggal untuk menggambar seluruh diagram UML aplikasi: aktor, use case, kelas, keadaan, aktivitas, urutan, komponen, deployment, basis data, antarmuka, API, dan aturan bisnis.

| Item | Nilai |
| --- | --- |
| Nama produk | Hallo.Kafein POS (aplikasi kasir + back office kedai kopi) |
| Komponen | `apps/mobile` (Flutter), `apps/api` (NestJS + Prisma), `apps/ml-forecast` (Python, Random Forest) |
| Basis data | PostgreSQL — schema `public` (operasional) dan `analytics` (gudang data laporan) |
| Versi kode acuan | commit `2549e25` (branch `main`) |
| Bahasa dokumen | Indonesia; istilah teknis dipertahankan bila sudah menjadi istilah produk |
| Acuan lebih dalam | `apps/api/docs/database-design.md`, `apps/api/docs/prediction-engine.md`, `apps/api/prisma/schema.prisma` |

## 0. Cara memakai dokumen ini

1. Setiap bagian memuat potongan **Mermaid** yang bisa langsung ditempel ke Mermaid Live Editor, Draw.io, atau PlantUML (konversi manual).
2. Bagian 17 adalah **matriks ketertelusuran**: setiap use case dipetakan ke layar, endpoint, dan tabel. Pakai daftar ini sebagai checklist agar tidak ada fitur yang terlewat saat menggambar.
3. Bila ada perbedaan antara dokumen dan kode, **kode adalah sumber kebenaran**. Titik verifikasi ditulis di tiap bagian (nama file).
4. Nama kelas di diagram mengikuti nama kelas/tabel sebenarnya (mis. `Order`, `PosController`) agar mudah ditelusuri.

## 1. Ringkasan sistem

### 1.1 Ruang lingkup

Aplikasi melayani satu atau beberapa **outlet** kedai. Ada dua peran:

- **Barista** — membuka kasir, membuat pesanan, menerima pembayaran tunai/QRIS (dicatat manual), menyelesaikan antrean, melihat stok dan laporan penjualan dasar.
- **Owner** — semua yang bisa dilakukan barista, ditambah mode owner (PIN) untuk: mengelola bahan baku, resep, tambahan (modifier), diskon, opname bulanan, impor/ekspor workbook, analisis penjualan lanjutan, saran belanja, dan prediksi.

Sistem **tidak** terhubung ke payment gateway, printer struk, atau akuntansi eksternal. QRIS hanya dicatat sebagai metode pembayaran.

### 1.2 Prinsip arsitektur

| Prinsip | Konsekuensi desain |
| --- | --- |
| Server adalah sumber kebenaran harga | Harga, diskon, pajak, dan total dihitung ulang di server saat checkout; snapshot dari klien hanya pembanding. |
| Idempoten | Setiap checkout membawa kunci idempotensi; pengiriman ulang tidak menggandakan pesanan. |
| Stok dijaga saat checkout | Ketersediaan = `on_hand − reserved_quantity`; reservasi dibuat atomik. |
| Riwayat tidak dimutasi | Perubahan status pesanan dicatat sebagai event; pembatalan/refund menjadi `OrderFinancialEvent`. |
| Laporan dari gudang data | Laporan berat membaca schema `analytics` hasil ETL, bukan tabel transaksi langsung. |
| Prediksi terpisah | Model ML berjalan sebagai layanan Python; API tetap hidup walau layanan ML mati (mengembalikan 503 pada endpoint prediksi). |

### 1.3 Peta domain

```mermaid
flowchart LR
  subgraph Inti["Transaksi"]
    A["Pesanan / Kasir"]
    B["Pembayaran & Diskon"]
    C["Antrean & Penyelesaian"]
  end
  subgraph Katalog["Katalog"]
    D["Menu"]
    E["Tambahan / Modifier"]
    F["Varian Ukuran"]
  end
  subgraph Bahan["Inventaris"]
    G["Bahan Baku"]
    H["Resep & Subresep"]
    I["Paket / Lot & Kedaluwarsa"]
    J["Opname Bulanan"]
  end
  subgraph Wawasan["Laporan & Prediksi"]
    K["Laporan Penjualan"]
    L["ETL analytics"]
    M["Prediksi Penjualan"]
    N["Saran Belanja"]
  end
  A --> B --> C
  D --> A
  E --> A
  F --> A
  H --> G
  H --> D
  I --> G
  J --> G
  A --> K
  K --> L
  L --> M
  L --> N
```

## 2. Aktor dan hak akses

| Aktor | Deskripsi | Cara masuk | Hak utama | Batasan |
| --- | --- | --- | --- | --- |
| **Barista** | Karyawan yang melayani pesanan | Login email + kata sandi | Kasir, keranjang, checkout, antrean, lihat stok, laporan penjualan dasar, ekspor CSV penjualan | Tidak bisa membuka tab owner (Prediksi, Data outlet, analisis owner), tidak bisa mengubah katalog/inventaris |
| **Owner** | Pemilik/manager outlet | Login, lalu buka **mode owner** dengan PIN | Semua hak barista + kelola menu, tambahan, diskon, bahan baku, resep, opname, impor/ekspor, analisis, prediksi, saran belanja | Mode owner berakhir otomatis setelah 20 menit tanpa aktivitas |
| **Sistem** | Penjadwal dan layanan internal | — | ETL analytics tiap 30 menit, health check, pembersihan sesi kedaluwarsa | Hanya berjalan bila diaktifkan lewat env |
| **Layanan ML** | Sidecar Python | HTTP internal | Menghitung prediksi dan metrik evaluasi | Tidak punya akses basis data |

Catatan peran: sesi menyimpan `role` (peran akun) dan status mode owner (`ownerModeExpiresAt`). UI memakai **mode owner aktif**, bukan hanya peran, untuk menampilkan fitur owner.

```mermaid
flowchart TD
  U["Pengguna"] --> B["Barista"]
  U --> O["Owner"]
  B --> B1["Kasir & checkout"]
  B --> B2["Antrean"]
  B --> B3["Lihat stok"]
  B --> B4["Laporan penjualan dasar"]
  O --> O1["Semua hak barista"]
  O --> O2["Katalog: menu, tambahan, diskon"]
  O --> O3["Inventaris: bahan, resep, opname"]
  O --> O4["Workbook: impor & ekspor"]
  O --> O5["Analisis, prediksi, saran belanja"]
```

## 3. Diagram deployment & komponen

```mermaid
flowchart TB
  subgraph Klien["Perangkat kasir (tablet/HP)"]
    UI["Flutter UI<br/>Material 3"]
    STATE["Riverpod<br/>state & provider"]
    LOCAL[("Drift SQLite<br/>per outlet")]
    SEC[("Secure storage<br/>token sesi")]
  end

  subgraph VPS["VPS (Docker Compose)"]
    PROXY["Caddy<br/>TLS & reverse proxy"]
    API["NestJS API<br/>prefix /api/v1"]
    PG[("PostgreSQL<br/>schema public")]
    AN[("PostgreSQL<br/>schema analytics")]
    ML["ml-forecast<br/>Python HTTP :8001"]
  end

  UI --> STATE
  STATE --> LOCAL
  STATE --> SEC
  STATE -->|"HTTPS JSON"| PROXY
  PROXY --> API
  API --> PG
  API --> AN
  API -->|"HTTP POST /evaluate"| ML
```

| Lingkungan | Alamat | Port | Catatan |
| --- | --- | --- | --- |
| Lokal | `127.0.0.1:3000` | 3000 | PostgreSQL lokal `127.0.0.1:5433` |
| Staging | `https://staging.example.com/api/v1` | API 3001, DB 5434 | data uji, APK staging |
| Produksi | `https://api.example.com/api/v1` | API 3000 | hanya diakses owner |
| Layanan ML | `127.0.0.1:8001` | 8001 | dipanggil API, tidak terbuka ke publik |

APK rilis **wajib** memakai `POS_API_BASE_URL` ber-skema HTTPS; build menolak URL non-HTTPS.

## 4. Peta modul kode

### 4.1 Backend (`apps/api/src`)

| Modul | Berkas kunci | Tanggung jawab |
| --- | --- | --- |
| `AppModule` | `app.module.ts`, `main.ts` | Prefix global `api/v1`, `ValidationPipe` (whitelist, transform), CORS, perakitan modul |
| `AuthModule` | `auth.controller.ts`, `auth.service.ts`, `auth.guard.ts`, DTO | Bootstrap awal, login, sesi, mode owner, staf, logout |
| `OrdersModule` | `orders.controller.ts`, `orders.service.ts`, DTO | Checkout, kuotasi diskon, daftar pesanan, void, refund, status pemenuhan |
| `MenuModule` | `menu.controller.ts`, `menu.service.ts` | Menu, grup tambahan, pemasangan grup ke menu, ketersediaan |
| `InventoryModule` | `inventory.controller.ts`, service per domain | Bahan baku, resep, paket/lot, penerimaan, penyesuaian, opname, supplier, preset diskon |
| `ForecastingDataModule` | `forecasting-data.controller.ts` | Purchase order, hari libur, biaya operasional, penutupan menu |
| `DataTransferModule` | `data-transfer.controller.ts`, `workbook.service.ts` | Ekspor/impor workbook, laporan pemakaian bahan |
| `SalesReportModule` | `sales-report.controller.ts`, `.service.ts` | Laporan penjualan & analisis owner |
| `AnalyticsModule` | `analytics.controller.ts`, `analytics-etl.ts` | Endpoint analitik + ETL ke schema `analytics` |
| `PrismaModule` | `prisma.service.ts` | Koneksi basis data |

### 4.2 Mobile (`apps/mobile/lib`)

| Lapisan | Berkas kunci | Tanggung jawab |
| --- | --- | --- |
| Titik masuk | `main.dart` | `ProviderScope`, `GoRouter`, shell navigasi, kunci koneksi, dialog PIN owner, timer idle |
| State kasir | `features/pos/pos_controller.dart` | Keranjang, katalog server, harga, checkout, sinkronisasi |
| Model | `features/pos/pos_models.dart` | Produk, modifier, varian, resep, harga, keranjang, tagihan, pesanan |
| Sesi | `features/pos/pos_session.dart` | Token, peran, outlet, masa berlaku, mode owner |
| Klien API | `features/pos/pos_api_client.dart` | Seluruh panggilan HTTP, penyimpanan aman, pesan galat ramah |
| Repositori | `features/pos/pos_order_repository.dart` | Antarmuka + implementasi Drift (outbox, cache, sinkronisasi) |
| Basis data lokal | `data/local/app_database.dart` | Tabel Drift dan berkas DB per outlet |
| Layar | `features/pos/*.dart`, `features/auth/auth_screen.dart` | Kasir, checkout, antrean, BI, inventaris owner, editor resep, laporan |

## 5. Model data (ERD)

Basis data punya 30+ tabel. Agar terbaca, ERD dipecah per domain. Semua tabel memakai kunci primer `id` (UUID), dan hampir semua tabel operasional memiliki `outletId` sebagai batas tenant.

### 5.1 Domain tenant, pengguna, dan sesi

```mermaid
erDiagram
  OUTLET ||--o{ USER : memiliki
  OUTLET ||--o{ AUTH_SESSION : "sesi per outlet"
  USER ||--o{ AUTH_SESSION : membuka
  OUTLET ||--o{ MENU_ITEM : menjual
  OUTLET ||--o{ INVENTORY_ITEM : menyimpan
  OUTLET ||--o{ ORDER : melayani
  OUTLET ||--o{ HOLIDAY_CALENDAR : punya
  OUTLET ||--o{ OPERATING_EXPENSE : mencatat
  OUTLET ||--o{ SUPPLIER : punya

  OUTLET {
    uuid id PK
    string name
    string slug
    string timezone
    datetime createdAt
  }
  USER {
    uuid id PK
    uuid outletId FK
    string email
    string name
    string passwordHash
    string role
    boolean isActive
  }
  AUTH_SESSION {
    uuid id PK
    uuid userId FK
    string tokenHash
    datetime expiresAt
    datetime ownerModeExpiresAt
    datetime lastActivityAt
  }
```

### 5.2 Domain menu, tambahan, dan versi resep

```mermaid
erDiagram
  MENU_ITEM ||--o{ MENU_MODIFIER_GROUP : "dipasangi"
  MODIFIER_GROUP ||--o{ MENU_MODIFIER_GROUP : dipakai
  MODIFIER_GROUP ||--o{ MODIFIER_OPTION : berisi
  MENU_MODIFIER_GROUP ||--o{ MENU_MODIFIER_GROUP_OPTION : memilih
  MODIFIER_OPTION ||--o{ MENU_MODIFIER_GROUP_OPTION : tersedia
  MENU_ITEM ||--o{ MENU_PRICE_HISTORY : mencatat
  MENU_ITEM ||--o{ MENU_AVAILABILITY_EVENT : menutup
  MENU_ITEM ||--o{ MENU_RECIPE_VERSION : membekukan
  MENU_RECIPE_VERSION ||--o{ MENU_RECIPE_VERSION_COMPONENT : memuat
  MENU_ITEM ||--o| INVENTORY_RECIPE : "punya resep"

  MENU_ITEM {
    uuid id PK
    uuid outletId FK
    string code
    string name
    string category
    int price
    boolean isActive
  }
  MODIFIER_GROUP {
    uuid id PK
    uuid outletId FK
    string name
    boolean isRequired
    int minSelect
    int maxSelect
  }
  MODIFIER_OPTION {
    uuid id PK
    uuid groupId FK
    string name
    int priceAdjustment
    uuid inventoryItemId FK
    decimal quantityPerBaseUnit
  }
  MENU_MODIFIER_GROUP {
    uuid id PK
    uuid menuItemId FK
    uuid modifierGroupId FK
    int sortOrder
  }
  MENU_MODIFIER_GROUP_OPTION {
    uuid id PK
    uuid menuModifierGroupId FK
    uuid modifierOptionId FK
  }
  MENU_RECIPE_VERSION {
    uuid id PK
    uuid menuItemId FK
    int version
    string contentHash
    json snapshot
    datetime createdAt
  }
```

### 5.3 Domain transaksi, pembayaran, dan diskon

```mermaid
erDiagram
  ORDER ||--|{ ORDER_LINE : berisi
  ORDER ||--o{ ORDER_STATUS_EVENT : "riwayat status"
  ORDER ||--o{ ORDER_FINANCIAL_EVENT : "void / refund"
  ORDER_LINE ||--o{ TRANSACTION_ITEM_COMPONENT : "pemakaian bahan"
  INVENTORY_ITEM ||--o{ TRANSACTION_ITEM_COMPONENT : dipakai
  DISCOUNT_PRESET ||--o{ DISCOUNT_PRESET_MENU : membatasi
  MENU_ITEM ||--o{ DISCOUNT_PRESET_MENU : berlaku
  ORDER ||--o{ INVENTORY_RESERVATION : menahan
  ORDER_LINE ||--o{ INVENTORY_RESERVATION : "per baris"

  ORDER {
    uuid id PK
    uuid outletId FK
    string orderNumber
    string status
    string paymentMethod
    int subtotal
    int discountTotal
    int taxTotal
    int serviceCharge
    int roundingAdjustment
    int grandTotal
    int receivedAmount
    int changeAmount
    string idempotencyKey
    string requestHash
    string localDay
    int localHour
    string timezone
  }
  ORDER_LINE {
    uuid id PK
    uuid orderId FK
    uuid menuItemId FK
    string menuCode
    string menuName
    int quantity
    int unitPrice
    int lineTotal
    uuid recipeVersionId FK
    json modifierSummary
  }
  ORDER_STATUS_EVENT {
    uuid id PK
    uuid orderId FK
    string status
    datetime createdAt
  }
  ORDER_FINANCIAL_EVENT {
    uuid id PK
    uuid orderId FK
    string type
    int amount
    string reason
    uuid actorUserId FK
    datetime createdAt
  }
  DISCOUNT_PRESET {
    uuid id PK
    uuid outletId FK
    string name
    string type
    int value
    datetime startsAt
    datetime endsAt
    boolean isActive
  }
  INVENTORY_RESERVATION {
    uuid id PK
    uuid orderId FK
    uuid orderLineId FK
    uuid inventoryItemId FK
    decimal quantity
    string status
    datetime consumedAt
  }
```

### 5.4 Domain inventaris, penerimaan, dan opname

```mermaid
erDiagram
  INVENTORY_ITEM ||--o{ PACKAGE_LOT : "lot paket"
  PACKAGE_LOT ||--o{ OPENED_PACKAGE : dibuka
  INVENTORY_ITEM ||--o{ STOCK_MOVEMENT : bergerak
  INVENTORY_ITEM ||--o{ RECIPE_LINE : "dipakai resep"
  INVENTORY_RECIPE ||--o{ RECIPE_LINE : berisi
  INVENTORY_RECIPE ||--o{ RECIPE_SIZE_VARIANT : varian
  RECIPE_SIZE_VARIANT ||--o{ RECIPE_SIZE_VARIANT_LINE : berisi
  INVENTORY_RECIPE ||--o{ RECIPE_COMPONENT : subresep
  SUPPLIER ||--o{ GOODS_RECEIPT : mengirim
  PURCHASE_ORDER ||--o{ PURCHASE_ORDER_ITEM : berisi
  SUPPLIER ||--o{ PURCHASE_ORDER : menerima
  GOODS_RECEIPT ||--o{ GOODS_RECEIPT_LINE : berisi
  MONTHLY_STOCKTAKE ||--o{ MONTHLY_STOCKTAKE_LINE : menghitung
  MONTHLY_STOCKTAKE ||--o{ MONTHLY_STOCKTAKE_EVENT : mencatat

  INVENTORY_ITEM {
    uuid id PK
    uuid outletId FK
    string name
    string unit
    string baseUnit
    int costPerUnit
    decimal reorderLevel
    int shelfLifeDays
    boolean isActive
  }
  PACKAGE_LOT {
    uuid id PK
    uuid inventoryItemId FK
    decimal originalQuantity
    decimal remainingQuantity
    int unitCost
    datetime receivedAt
    datetime expiresAt
    string status
  }
  OPENED_PACKAGE {
    uuid id PK
    uuid packageLotId FK
    decimal quantity
    decimal remainingQuantity
    datetime openedAt
    datetime expiresAt
    string status
  }
  STOCK_MOVEMENT {
    uuid id PK
    uuid inventoryItemId FK
    string type
    decimal quantity
    int unitCost
    string referenceType
    uuid referenceId
    datetime createdAt
  }
  RECIPE_LINE {
    uuid id PK
    uuid recipeId FK
    uuid inventoryItemId FK
    decimal quantity
    string unit
  }
  RECIPE_COMPONENT {
    uuid id PK
    uuid recipeId FK
    uuid componentRecipeId FK
    decimal quantity
  }
  GOODS_RECEIPT {
    uuid id PK
    uuid outletId FK
    uuid supplierId FK
    uuid purchaseOrderId FK
    datetime receivedAt
    int totalCost
  }
  MONTHLY_STOCKTAKE {
    uuid id PK
    uuid outletId FK
    string periodKey
    string status
    int revision
    uuid approvedBy FK
    datetime approvedAt
  }
  MONTHLY_STOCKTAKE_LINE {
    uuid id PK
    uuid stocktakeId FK
    uuid inventoryItemId FK
    decimal systemQuantity
    decimal countedQuantity
    decimal difference
    int unitCost
  }
```

### 5.5 Domain perencanaan & analitik

| Objek | Peran | Kunci |
| --- | --- | --- |
| `HolidayCalendar` | Menandai tanggal libur untuk fitur prediksi | `outletId`, `date` |
| `OperatingExpense` | Biaya operasional harian/bulanan | `outletId`, `date`, `category`, `amount` |
| `PurchaseOrder` + item | Rencana belanja ke supplier | `status`, `supplierId`, `expectedAt` |
| `MenuAvailabilityEvent` | Jendela waktu menu ditutup | `menuItemId`, `startsAt`, `endsAt` |
| `analytics.dim_inventory_item` | Dimensi bahan untuk laporan | `inventory_item_id` |
| `analytics.dim_menu_item` | Dimensi menu | `menu_item_id` |
| `analytics.fact_sale_line` | Butir penjualan per baris | `order_line_id`, `local_day` |
| `analytics.fact_financial_event` | Void/refund | `order_id`, `type` |
| `analytics.fact_stock_movement` | Pergerakan stok | `movement_id` |
| `analytics.etl_watermark` | Penanda ETL terakhir per outlet | `outlet_id`, `job_name` |

### 5.6 Kamus entitas kunci

| Entitas | Arti bagi pengguna | Catatan penting |
| --- | --- | --- |
| `Order` | Satu struk pesanan | Menyimpan pembulatan, pajak, diskon, metode bayar, hari/jam lokal outlet |
| `OrderLine` | Satu baris minuman/makanan | Menyimpan salinan nama, harga satuan, dan versi resep yang dipakai |
| `OrderStatusEvent` | Jejak status pesanan | Dipakai antrean dan audit |
| `OrderFinancialEvent` | Pembatalan/refund | Nominal dan alasan wajib untuk audit |
| `InventoryItem` | Bahan baku | Punya satuan dasar, biaya per satuan, stok minimum, masa simpan |
| `PackageLot` | Satu paket bahan yang diterima | Sisa dan tanggal kedaluwarsa per paket |
| `OpenedPackage` | Paket yang sudah dibuka | Dipakai aturan FIFO pemakaian |
| `InventoryRecipe` | Resep satu menu | Bisa punya varian ukuran dan subresep |
| `MenuRecipeVersion` | Foto resep pada saat transaksi | Menjaga HPP historis walau resep berubah |
| `MonthlyStocktake` | Opname bulanan | Draft → disetujui; revisi menyimpan riwayat |
| `InventoryReservation` | Stok yang ditahan untuk pesanan | Mencegah oversell saat checkout bersamaan |

## 6. Diagram kelas

### 6.1 Mobile — state, controller, dan model

```mermaid
classDiagram
  class PosSession {
    +String accessToken
    +String role
    +String accountRole
    +DateTime ownerModeExpiresAt
    +String outletId
    +String outletName
    +DateTime expiresAt
    +bool get isOwnerModeActive
  }

  class PosState {
    +List~Product~ menu
    +List~Product~ serverMenu
    +bool usesServerCatalog
    +Map~String,MenuPricing~ menuPricing
    +List~Ingredient~ ingredients
    +Map~String,List~RecipeLine~~ recipeLines
    +List~CartLine~ cart
    +List~PosOrder~ orders
    +bool isOnline
    +bool syncingOrders
    +int syncedOrderCount
    +bool canCheckout
  }

  class PosController {
    +addToCart(Product, qty, size, modifiers)
    +changeQuantity(lineId, qty)
    +removeLine(lineId)
    +checkout(paymentMethod, receivedAmount)
    +markCompleted(orderId)
    +refreshMenu()
    +refreshServerOrders()
    +saveIngredient(Ingredient)
    +saveRecipeLines(menuCode, lines)
    +saveMenuCatalogItem(Product)
    +saveMenuPricing(MenuPricing)
    +setOnline(bool)
    +checkConnection()
    -buildIdempotencyKey()
    -recalculateBill()
  }

  class PosApiClient {
    +restoreSession()
    +login(email, password)
    +logout()
    +fetchMenu()
    +createOrder(payload, idempotencyKey)
    +fetchOrders()
    +updateFulfillment(orderId, status)
    +voidOrder(orderId, reason)
    +refundOrder(orderId, amount, reason)
    +unlockOwnerMode(pin)
    +sendOwnerActivity()
    +lockOwnerMode()
    +exportWorkbook()
    +exportSalesReport(params)
    +previewImport(file)
    +importWorkbook(file)
  }

  class PosOrderRepository {
    <<interface>>
    +createDirectOrder(order)
    +watchOrders(outletId)
    +syncPendingOrders()
    +refreshServerOrders()
    +refreshMenu()
    +updateFulfillment(orderId, status)
  }

  class DriftPosOrderRepository {
    -AppDatabase db
    +createDirectOrder(order)
    +syncPendingOrders()
  }

  class MemoryPosOrderRepository {
    +createDirectOrder(order)
    +watchOrders()
  }

  class CartLine {
    +String id
    +Product product
    +int quantity
    +MenuSizeVariant size
    +List~ModifierOption~ modifiers
    +int unitPrice
    +int lineTotal
  }

  class PosBillBreakdown {
    +int subtotal
    +int discount
    +int taxPercent
    +int tax
    +int serviceCharge
    +int roundingAdjustment
    +int total
    +int received
    +int change
  }

  class PosOrder {
    +String id
    +String orderNumber
    +List~OrderLineSnapshot~ lines
    +PaymentMethod paymentMethod
    +FulfillmentStatus fulfillment
    +SyncStatus syncStatus
    +String financialDisposition
    +int total
    +DateTime createdAt
  }

  PosController --> PosState
  PosController --> PosApiClient
  PosController --> PosOrderRepository
  PosController --> CartLine
  PosController --> PosBillBreakdown
  PosApiClient --> PosSession
  PosOrderRepository <|.. DriftPosOrderRepository
  PosOrderRepository <|.. MemoryPosOrderRepository
  DriftPosOrderRepository --> PosOrder
  PosState --> PosOrder
```

### 6.2 Backend — layanan utama

```mermaid
classDiagram
  class AuthService {
    +bootstrap(dto)
    +login(dto)
    +getSession(userId)
    +unlockOwnerMode(userId, pin)
    +recordOwnerActivity(userId)
    +lockOwnerMode(userId)
    +listStaff(outletId)
    +createStaff(dto)
    +deactivateStaff(outletId, userId)
    +logout(sessionId)
  }
  class AuthGuard {
    +canActivate(ctx)
  }
  class OwnerGuard {
    +canActivate(ctx)
  }
  class AuthRateLimitGuard {
    +canActivate(ctx)
  }
  class OrdersService {
    +quoteDiscount(dto)
    +create(dto, user)
    +list(query, user)
    +voidOrder(id, dto, user)
    +refund(id, dto, user)
    +updateFulfillment(id, dto)
    -priceOrder(dto)
    -reserveStock(order)
    -snapshotRecipe(orderLine)
  }
  class MenuService {
    +list(outletId)
    +create(dto)
    +update(id, dto)
    +setAvailability(id, dto)
    +listModifierGroups(outletId)
    +createModifierGroup(dto)
    +attachGroup(menuId, groupId)
    +detachGroup(menuId, groupId)
  }
  class InventoryService {
    +listItems(outletId)
    +saveItem(dto)
    +saveRecipe(dto)
    +openPackage(id, dto)
    +receivePackages(itemId, dto)
    +discardPackage(id, dto)
    +adjustStock(itemId, dto)
    +listMovements(outletId)
  }
  class MonthlyStocktakeService {
    +getOrCreate(periodKey, user)
    +updateLine(stocktakeId, itemId, dto)
    +approve(stocktakeId, user)
    +reopen(stocktakeId, user)
    +report(periodKey)
  }
  class SalesReportService {
    +getReport(query, user)
    +getOwnerAnalysis(query, user)
  }
  class AnalyticsService {
    +salesDaily(query)
    +menuMonthly(query)
    +stockConsumption(query)
    +freshness(outletId)
    +restockSuggestions(outletId)
    +itemUsage(outletId)
    +salesForecast(limit)
    +itemForecast(inventoryItemId)
  }
  class AnalyticsEtl {
    +run()
    -readWatermark()
    -upsertFacts()
  }
  class WorkbookService {
    +export(outletId)
    +preview(buffer, outletId)
    +import(buffer, outletId, user)
  }
  class ForecastClient {
    +evaluate(series)
  }

  OrdersService --> AuthGuard
  OrdersService --> InventoryService
  OrdersService --> MenuService
  MenuService --> AuthGuard
  InventoryService --> AuthGuard
  MonthlyStocktakeService --> OwnerGuard
  SalesReportService --> OwnerGuard
  AnalyticsService --> ForecastClient
  AnalyticsEtl --> AnalyticsService
  WorkbookService --> InventoryService
```

## 7. State machine

### 7.1 Mode owner

```mermaid
stateDiagram-v2
  [*] --> Terkunci: login berhasil
  Terkunci --> Terbuka: PIN benar
  Terbuka --> Terbuka: aktivitas / heartbeat
  Terbuka --> Terkunci: 20 menit tanpa aktivitas
  Terbuka --> Terkunci: kunci manual
  Terbuka --> Terkunci: sesi berakhir / logout
  Terkunci --> [*]: logout
```

### 7.2 Status pemenuhan pesanan

```mermaid
stateDiagram-v2
  [*] --> Diproses: checkout berhasil
  Diproses --> Selesai: barista menandai selesai
  Diproses --> Dibatalkan: void oleh owner
  Selesai --> [*]
  Dibatalkan --> [*]
```

### 7.3 Reservasi stok

```mermaid
stateDiagram-v2
  [*] --> Aktif: checkout menyimpan pesanan
  Aktif --> Terpakai: pesanan diproses menjadi pemakaian
  Aktif --> Dilepas: pesanan dibatalkan
  Terpakai --> [*]
  Dilepas --> [*]
```

### 7.4 Status sinkronisasi lokal (aplikasi kasir)

```mermaid
stateDiagram-v2
  [*] --> Menunggu: pesanan dibuat saat offline
  Menunggu --> Terkirim: sinkronisasi berhasil
  Menunggu --> Gagal: server menolak permanen
  Gagal --> Menunggu: dicoba ulang manual
  Terkirim --> [*]
```

### 7.5 Opname bulanan

```mermaid
stateDiagram-v2
  [*] --> Draf: periode dibuka
  Draf --> Draf: hitungan disunting
  Draf --> Disetujui: owner menyetujui
  Disetujui --> Draf: dibuka kembali (revisi baru)
  Disetujui --> [*]
```

### 7.6 Paket bahan

```mermaid
stateDiagram-v2
  [*] --> Tersedia: penerimaan barang
  Tersedia --> Dibuka: paket dibuka
  Dibuka --> Habis: sisa nol
  Dibuka --> Kedaluwarsa: melewati tanggal
  Dibuka --> Dibuang: dicatat rusak
  Tersedia --> Dibuang: rusak sebelum dibuka
  Habis --> [*]
  Kedaluwarsa --> [*]
  Dibuang --> [*]
```

### 7.7 Purchase order

```mermaid
stateDiagram-v2
  [*] --> Draf: dibuat owner
  Draf --> Dipesan: dikirim ke supplier
  Dipesan --> DiterimaSebagian: penerimaan sebagian
  DiterimaSebagian --> Diterima: penerimaan lengkap
  Dipesan --> Diterima: penerimaan lengkap
  Draf --> Dibatalkan
  Dipesan --> Dibatalkan
  Diterima --> [*]
  Dibatalkan --> [*]
```

### 7.8 Penutupan menu sementara

```mermaid
stateDiagram-v2
  [*] --> Tersedia
  Tersedia --> Ditutup: jendela penutupan dibuat
  Ditutup --> Tersedia: jendela berakhir / dihapus
```

## 8. Diagram use case

```mermaid
flowchart LR
  B(("Barista"))
  O(("Owner"))
  S(("Sistem"))
  D(("Tim developer"))

  subgraph Kasir["Area kasir"]
    UC1["Masuk / keluar aplikasi"]
    UC2["Melihat katalog & mencari menu"]
    UC3["Menambah item, ukuran, tambahan"]
    UC4["Mengatur keranjang"]
    UC5["Checkout tunai / QRIS"]
    UC6["Menyelesaikan antrean"]
    UC7["Melihat riwayat pesanan"]
  end

  subgraph OwnerArea["Area owner"]
    UC8["Membuka mode owner dengan PIN"]
    UC9["Mengelola menu & ketersediaan"]
    UC10["Mengelola tambahan"]
    UC11["Mengelola diskon"]
    UC12["Mengelola bahan baku"]
    UC13["Menyusun resep & harga jual"]
    UC14["Menerima & membuka paket bahan"]
    UC15["Menyesuaikan stok"]
    UC16["Opname bulanan"]
    UC17["Membatalkan / refund pesanan"]
    UC18["Ekspor & impor workbook"]
    UC19["Laporan penjualan & analisis"]
    UC20["Saran belanja & kesegaran bahan"]
    UC21["Prediksi penjualan"]
    UC23["Data perencanaan: PO, libur, biaya, penutupan menu"]
  end

  subgraph Luar["Di luar aplikasi — alat internal"]
    UC22["Membuat & menonaktifkan akun staf lewat API"]
  end

  subgraph Sistem["Proses otomatis"]
    UC24["ETL analytics tiap 30 menit"]
    UC25["Perhitungan prediksi oleh layanan ML"]
    UC26["Pemeriksaan kesehatan API"]
  end

  B --> UC1
  B --> UC2
  B --> UC3
  B --> UC4
  B --> UC5
  B --> UC6
  B --> UC7

  O --> UC8
  O --> UC9
  O --> UC10
  O --> UC11
  O --> UC12
  O --> UC13
  O --> UC14
  O --> UC15
  O --> UC16
  O --> UC17
  O --> UC18
  O --> UC19
  O --> UC20
  O --> UC21
  O --> UC23
  D --> UC22

  S --> UC24
  S --> UC25
  S --> UC26

  UC8 -.->|"include"| UC9
  UC8 -.->|"include"| UC12
  UC8 -.->|"include"| UC19
  UC5 -.->|"include"| UC4
  UC5 -.->|"include"| UC11
  UC13 -.->|"include"| UC12
  UC16 -.->|"include"| UC15
  UC18 -.->|"include"| UC12
  UC21 -.->|"include"| UC24
```

### 8.1 Tabel use case

| Kode | Use case | Aktor | Prakondisi | Alur utama | Alur alternatif | Pasca kondisi |
| --- | --- | --- | --- | --- | --- | --- |
| UC1 | Masuk aplikasi | Barista, Owner | Akun ada | Isi email & kata sandi → server membuat sesi 14 hari → aplikasi memuat katalog | Sesi tersimpan dipulihkan; kata sandi salah → pesan galat | Sesi aktif, layar kasir terbuka |
| UC2 | Melihat katalog | Barista, Owner | Login | Muat menu dari server; bila offline pakai cache lokal | Pencarian/filter kategori kosong → pesan "menu tidak ditemukan" | Daftar menu tampil |
| UC3 | Menambah item | Barista, Owner | Katalog tampil | Pilih menu → pilih ukuran (bila ada) → pilih tambahan wajib/opsional → masuk keranjang | Tambahan wajib belum dipilih → tombol simpan nonaktif | Keranjang bertambah |
| UC4 | Mengatur keranjang | Barista, Owner | Ada item | Ubah jumlah, hapus baris; total dihitung ulang | Jumlah 0 → baris dihapus | Total sesuai |
| UC5 | Checkout | Barista, Owner | Keranjang tidak kosong, online | Pilih metode bayar → (tunai) isi nominal → server hitung ulang & reservasi stok → struk | Stok kurang → 409; hasil tidak pasti → hentikan dan arahkan cek riwayat | Pesanan tersimpan, antrean bertambah |
| UC6 | Menyelesaikan antrean | Barista, Owner | Ada pesanan diproses | Buka tab Antrean → tandai selesai | Gagal kirim → status tetap, bisa ulang | Status pesanan selesai |
| UC7 | Riwayat pesanan | Barista, Owner | Login | Buka daftar transaksi, filter periode, lihat detail | — | Informasi transaksi tampil |
| UC8 | Buka mode owner | Owner | Login | Tekan mode owner → masukkan PIN → timer 20 menit berjalan | PIN salah → 401 dengan sisa percobaan; terlalu sering → 429 | Fitur owner terbuka |
| UC9 | Kelola menu | Owner | Mode owner | Tambah/ubah menu, atur kategori & harga, tutup sementara | Kode menu duplikat → 409 | Katalog berubah |
| UC10 | Kelola tambahan | Owner | Mode owner | Buat grup, isi opsi, tautkan ke menu | Grup wajib tanpa opsi → validasi | Pilihan tambahan tersedia di kasir |
| UC11 | Kelola diskon | Owner | Mode owner | Buat preset (persen/nominal), batasi menu, atur masa berlaku | Preset nonaktif tidak dihitung | Diskon otomatis muncul di checkout |
| UC12 | Kelola bahan baku | Owner | Mode owner | Tambah bahan, satuan, biaya, stok minimum, masa simpan | Nama duplikat → pesan | Bahan tersedia untuk resep |
| UC13 | Resep & harga jual | Owner | Mode owner, bahan ada | Pilih menu → isi bahan & takaran → varian ukuran → subresep → lihat HPP & saran harga | Bahan kosong → HPP 0 dan peringatan | Resep tersimpan, versi baru dibuat saat transaksi |
| UC14 | Terima & buka paket | Owner | Mode owner | Catat penerimaan paket (jumlah, biaya, kedaluwarsa) atau buka paket | Jumlah melebihi sisa → validasi | Stok dan lot bertambah/berkurang |
| UC15 | Sesuaikan stok | Owner | Mode owner | Catat penyesuaian naik/turun dengan alasan | Alasan kosong → validasi | Pergerakan stok tercatat |
| UC16 | Opname bulanan | Owner | Mode owner | Buka periode → isi hitungan → simpan → setujui | Buka kembali → revisi baru | Selisih stok tercatat |
| UC17 | Void / refund | Owner | Mode owner, pesanan ada | Pilih pesanan → isi alasan (/nominal refund) → konfirmasi | Melebihi total → validasi | Event keuangan tercatat, laporan menyesuaikan |
| UC18 | Workbook | Owner | Mode owner | Ekspor cadangan; atau pilih berkas → pratinjau → konfirmasi impor | Berkas tidak dikenal/versi lama → pesan; konflik → daftar peringatan | Data berpindah antar outlet |
| UC19 | Laporan penjualan | Owner, Barista (dasar) | Login | Pilih periode → lihat ringkasan, tren, produk, transaksi; ekspor CSV | Periode > 366 hari → ditolak | Laporan tampil |
| UC20 | Saran belanja & kesegaran | Owner | Mode owner, ada data | Buka tab Bahan Baku → lihat saran belanja dan bahan mendekati kedaluwarsa | Data kurang → daftar kosong dengan penjelasan | Rekomendasi tampil |
| UC21 | Prediksi penjualan | Owner | Mode owner, layanan ML hidup | Buka tab Prediksi → pilih bahan/menu → lihat grafik & metrik | ML mati → 503 dengan pesan | Prediksi tampil |
| UC22 | Akun staf *(alat internal developer)* | Tim developer — di luar aplikasi | Sesi Owner lewat klien API/CLI | `GET /auth/staff` → `POST /auth/staff` → `PATCH /auth/staff/:id`; tidak ada layar di aplikasi | Email duplikat → 409; target bukan Barista aktif → 404 | Akun Barista dibuat/nonaktif, sesinya dicabut |
| UC23 | Data perencanaan | Owner | Mode owner | Kelola PO, hari libur, biaya operasional, penutupan menu | — | Data tersimpan untuk prediksi |
| UC24 | ETL analytics | Sistem | Penjadwal aktif | Baca watermark → ambil data sejak watermark − 48 jam → upsert fakta/dimensi → simpan watermark | Gagal → log, watermark tidak maju | Gudang data terbarui |
| UC25 | Prediksi ML | Sistem | Riwayat cukup | Kirim deret ke layanan ML → terima prediksi & metrik | Riwayat < 28 hari → 400 | Hasil dikembalikan ke UI |
| UC26 | Health check | Sistem, aplikasi | — | `GET /health` | Gagal → aplikasi menampilkan kunci koneksi | Status koneksi diketahui |

## 9. Activity diagram

### 9.1 Checkout tunai (online)

```mermaid
flowchart TD
  A["Keranjang terisi"] --> B["Tekan Checkout"]
  B --> C["Pilih metode: Tunai / QRIS"]
  C --> D["Isi nominal diterima (tunai)"]
  D --> E{"Nominal cukup?"}
  E -- Tidak --> D
  E -- Ya --> F["Bangun payload: baris, ukuran, tambahan, diskon"]
  F --> G["Buat kunci idempotensi"]
  G --> H["POST /orders"]
  H --> I{"Server menerima?"}
  I -- "201" --> J["Simpan pesanan lokal, kosongkan keranjang, tampilkan struk"]
  I -- "409 stok" --> K["Tampilkan pesan stok, keranjang dipertahankan"]
  I -- "400 validasi" --> L["Tampilkan pesan, minta perbaiki"]
  I -- "Tidak pasti / timeout" --> M["Hentikan percobaan, arahkan cek riwayat"]
  J --> N["Pesanan masuk antrean"]
```

### 9.2 Checkout saat koneksi bermasalah

```mermaid
flowchart TD
  A["Tekan Checkout"] --> B{"Online?"}
  B -- Tidak --> C["Tolak checkout, minta sambungkan internet"]
  B -- Ya --> D["Kirim pesanan"]
  D --> E{"Hasil?"}
  E -- Sukses --> F["Selesai"]
  E -- Ditolak jelas --> G["Tampilkan alasan, keranjang tetap"]
  E -- Tidak pasti --> H["Tandai perlu verifikasi"]
  H --> I["Muat ulang riwayat dari server"]
  I --> J{"Pesanan sudah ada?"}
  J -- Ya --> K["Anggap sukses, kosongkan keranjang"]
  J -- Tidak --> L["Minta pengguna mencoba lagi secara sadar"]
```

### 9.3 Menyusun resep dan harga jual

```mermaid
flowchart TD
  A["Buka Resep & Menu"] --> B["Pilih menu"]
  B --> C["Tambah bahan & takaran"]
  C --> D{"Pakai varian ukuran?"}
  D -- Ya --> E["Isi takaran per ukuran & selisih harga"]
  D -- Tidak --> F["Lanjut"]
  E --> F
  F --> G["Tambah subresep bila ada"]
  G --> H["Pilih tambahan yang boleh dipesan"]
  H --> I["Hitung HPP dari biaya bahan"]
  I --> J["Tentukan margin atau harga jual"]
  J --> K["Simpan resep & harga"]
  K --> L["Katalog kasir memakai harga baru"]
```

### 9.4 Penerimaan paket bahan

```mermaid
flowchart TD
  A["Tab Bahan Baku"] --> B["Pilih bahan"]
  B --> C{"Aksi?"}
  C -- "Stok masuk manual" --> D["Isi jumlah & biaya, simpan"]
  C -- "Terima paket" --> E["Isi jumlah paket, isi per paket, kedaluwarsa"]
  C -- "Buka paket" --> F["Pilih lot, isi jumlah dibuka"]
  C -- "Buang" --> G["Isi jumlah & alasan"]
  D --> H["Server mencatat pergerakan stok"]
  E --> H
  F --> H
  G --> H
  H --> I["Stok, lot, dan laporan diperbarui"]
```

### 9.5 Opname bulanan

```mermaid
flowchart TD
  A["Buka tab Opname"] --> B["Pilih periode"]
  B --> C{"Periode ada?"}
  C -- Tidak --> D["Buat draf baru"]
  C -- Ya --> E["Muat draf / hasil"]
  D --> F["Isi hitungan fisik per bahan"]
  E --> F
  F --> G["Simpan baris"]
  G --> H{"Setujui?"}
  H -- Belum --> F
  H -- Ya --> I["Owner menyetujui"]
  I --> J["Selisih menjadi penyesuaian stok"]
  J --> K["Laporan opname terkunci"]
  K --> L{"Perlu koreksi?"}
  L -- Ya --> M["Buka kembali → revisi baru"]
  L -- Tidak --> N["Selesai"]
```

### 9.6 Impor workbook

```mermaid
flowchart TD
  A["Tab Data outlet"] --> B["Pilih berkas .xlsx"]
  B --> C["POST preview"]
  C --> D{"Berkas valid?"}
  D -- Tidak --> E["Tampilkan galat format/versi"]
  D -- Ya --> F["Tampilkan ringkasan jumlah baris & peringatan"]
  F --> G{"Lanjut impor?"}
  G -- Tidak --> H["Batal, tidak ada perubahan"]
  G -- Ya --> I["POST import"]
  I --> J{"Konflik?"}
  J -- Ya --> K["Daftar konflik, impor ditolak"]
  J -- Tidak --> L["Data diterapkan, muat ulang katalog & laporan"]
```

### 9.7 Laporan penjualan

```mermaid
flowchart TD
  A["Buka tab Penjualan"] --> B["Pilih periode"]
  B --> C["GET laporan penjualan"]
  C --> D["Tampilkan ringkasan uang, tren, produk, transaksi"]
  D --> E{"Owner?"}
  E -- Ya --> F["Muat analisis lanjutan & saran"]
  E -- Tidak --> G["Sembunyikan analisis owner"]
  F --> H["Ekspor CSV bila diminta"]
```

### 9.8 Login dan pemulihan sesi

```mermaid
flowchart TD
  A["Buka aplikasi"] --> B{"Ada token tersimpan?"}
  B -- Ya --> C["GET /auth/session"]
  C --> D{"Valid?"}
  D -- Ya --> E["Buka kasir"]
  D -- Tidak --> F["Hapus sesi, tampilkan login"]
  B -- Tidak --> F
  F --> G["Isi email & kata sandi"]
  G --> H["POST /auth/login"]
  H --> I{"Berhasil?"}
  I -- Ya --> E
  I -- Tidak --> J["Tampilkan pesan galat"]
```

### 9.9 Alur ETL dan prediksi

```mermaid
flowchart TD
  A["Penjadwal 30 menit"] --> B["Ambil advisory lock"]
  B --> C{"Dapat lock?"}
  C -- Tidak --> D["Lewati putaran"]
  C -- Ya --> E["Baca watermark per outlet"]
  E --> F["Ambil transaksi sejak watermark minus 48 jam"]
  F --> G["Upsert dimensi & fakta"]
  G --> H["Simpan watermark baru"]
  H --> I["Lepas lock"]
  I --> J["Endpoint analitik membaca fakta"]
  J --> K["Permintaan prediksi"]
  K --> L["API memanggil layanan ML"]
  L --> M{"ML hidup & data cukup?"}
  M -- Ya --> N["Kembalikan prediksi & metrik"]
  M -- Tidak --> O["503 atau 400 dengan pesan"]
```

## 10. Sequence diagram

### 10.1 Checkout

```mermaid
sequenceDiagram
  actor K as Kasir
  participant UI as CheckoutScreen
  participant PC as PosController
  participant API as PosApiClient
  participant C as OrdersController
  participant S as OrdersService
  participant DB as PostgreSQL

  K->>UI: Pilih metode & nominal
  UI->>PC: checkout(method, received)
  PC->>PC: Validasi keranjang & total
  PC->>API: POST /orders + idempotency key
  API->>C: HTTP JSON
  C->>S: create(dto, user)
  S->>DB: Cek idempotency (outlet + key)
  alt Sudah pernah diproses
    DB-->>S: Order lama
    S-->>C: Order lama (tidak menduplikasi)
  else Baru
    S->>DB: Hitung harga, diskon, pajak, pembulatan
    S->>DB: Reservasi stok (on_hand - reserved)
    alt Stok kurang
      DB-->>S: Gagal
      S-->>C: 409 stok kurang
      C-->>API: 409
      API-->>PC: FormatException ramah
      PC-->>UI: Tampilkan pesan, keranjang tetap
    else Stok cukup
      S->>DB: Simpan order, baris, event status, snapshot resep
      S->>DB: Catat event keuangan bila ada
      S-->>C: Order tersimpan
      C-->>API: 201
      API-->>PC: Data pesanan
      PC->>PC: Kosongkan keranjang, tambah antrean
      PC-->>UI: Struk
    end
  end
```

### 10.2 Void dan refund

```mermaid
sequenceDiagram
  actor O as Owner
  participant UI as BI / Riwayat
  participant API as PosApiClient
  participant C as OrdersController
  participant S as OrdersService
  participant DB as PostgreSQL

  O->>UI: Pilih pesanan → Batalkan / Refund
  UI->>API: POST /orders/:id/void atau /refunds
  API->>C: Kirim alasan & nominal
  C->>S: voidOrder / refund
  S->>DB: Validasi status & nominal
  alt Tidak valid
    S-->>C: 400 / 404
  else Valid
    S->>DB: Simpan OrderFinancialEvent
    S->>DB: Ubah status pesanan (bila void)
    S-->>C: Hasil
  end
  C-->>API: Respons
  API-->>UI: Perbarui tampilan
  Note over UI,DB: Laporan membaca event ini setelah ETL berjalan
```

### 10.3 Membuka mode owner

```mermaid
sequenceDiagram
  actor O as Owner
  participant UI as OwnerPinDialog
  participant API as PosApiClient
  participant C as AuthController
  participant S as AuthService
  participant DB as PostgreSQL

  O->>UI: Tekan mode owner
  UI->>API: POST /auth/owner-mode/unlock + PIN
  API->>C: Permintaan
  C->>S: unlockOwnerMode
  S->>DB: Cocokkan PIN & status akun
  alt PIN salah
    S-->>C: 401
    C-->>API: 401 (sisa percobaan)
    API-->>UI: Pesan & tetap terkunci
  else PIN benar
    S->>DB: Set ownerModeExpiresAt = sekarang + 20 menit
    S-->>C: Sesi owner
    C-->>API: 200
    API-->>UI: Simpan status, buka fitur owner
  end
  loop Selama aktif
    UI->>API: POST /auth/owner-mode/activity
    API->>S: recordOwnerActivity
    S->>DB: Perpanjang masa aktif
  end
  O->>UI: Kunci manual / idle 20 menit
  UI->>API: POST /auth/owner-mode/lock
```

### 10.4 Ekspor dan impor workbook

```mermaid
sequenceDiagram
  actor O as Owner
  participant UI as OutletDataTransferTab
  participant API as PosApiClient
  participant C as DataTransferController
  participant W as WorkbookService
  participant DB as PostgreSQL

  O->>UI: Ekspor cadangan
  UI->>API: GET /data-transfer/outlet/export
  API->>C: Permintaan
  C->>W: export(outletId)
  W->>DB: Baca menu, bahan, resep, pesanan, stok
  W-->>C: Berkas xlsx
  C-->>API: Unduhan
  API-->>UI: Simpan/bagikan berkas

  O->>UI: Pilih berkas impor
  UI->>API: POST /preview (multipart)
  API->>W: preview(buffer)
  W->>W: Validasi versi & struktur sheet
  W-->>UI: Ringkasan jumlah & peringatan
  O->>UI: Konfirmasi
  UI->>API: POST /import
  API->>W: import(buffer, outletId)
  W->>DB: Terapkan dalam transaksi
  alt Konflik
    W-->>UI: Daftar konflik, batal
  else Sukses
    W-->>UI: Hasil impor
  end
```

### 10.5 Laporan penjualan dan analitik

```mermaid
sequenceDiagram
  actor U as Owner / Barista
  participant UI as _SalesReportTab
  participant API as PosApiClient
  participant C as ReportsController
  participant S as SalesReportService
  participant A as AnalyticsController
  participant DB as PostgreSQL

  U->>UI: Pilih periode
  UI->>API: GET /reports/sales?from&to
  API->>C: Permintaan
  C->>S: getReport
  S->>DB: Query transaksi & event keuangan
  S-->>C: Ringkasan, tren, produk, transaksi
  C-->>UI: Data laporan
  UI->>API: GET /analytics/sales-daily & menu-monthly
  API->>A: Permintaan
  A->>DB: Baca schema analytics
  A-->>UI: Seri harian & bulanan
  UI->>API: GET /reports/sales/analysis (owner)
  API-->>UI: Margin, pertumbuhan, cakupan data
```

### 10.6 Prediksi penjualan

```mermaid
sequenceDiagram
  actor O as Owner
  participant UI as _ForecastReportTab
  participant API as PosApiClient
  participant A as AnalyticsController
  participant F as ForecastClient
  participant ML as ml-forecast

  O->>UI: Buka tab Prediksi
  UI->>API: GET /analytics/item-usage
  API-->>UI: Daftar bahan & pemakaian
  O->>UI: Pilih bahan
  UI->>API: GET /analytics/forecast?inventoryItemId=...
  API->>A: Permintaan
  A->>F: evaluate(series)
  F->>ML: POST /evaluate
  alt ML hidup & data cukup
    ML-->>F: Prediksi + MAE/RMSE/MAPE
    F-->>A: Hasil
    A-->>UI: Grafik & metrik
  else ML mati
    F-->>A: Gagal koneksi
    A-->>UI: 503 layanan prediksi tidak tersedia
  else Riwayat pendek
    A-->>UI: 400 data belum cukup
  end
```

## 11. Antarmuka (peta layar)

### 11.1 Struktur navigasi

```mermaid
flowchart TD
  APP["HalloKafeinApp"] --> AUTH{"Ada sesi?"}
  AUTH -- Tidak --> LOGIN["AuthScreen"]
  AUTH -- Ya --> SHELL["PosShell"]

  SHELL --> T1["Kasir - route /"]
  SHELL --> T2["Antrean - route /queue"]
  SHELL --> T3["Laporan - route /bi"]
  SHELL --> T4["Inventaris - route /inventory"]

  T1 --> CO["CheckoutScreen"]
  CO --> RCPT["Dialog struk"]
  T3 --> BI1["Tab Bahan Baku"]
  T3 --> BI2["Tab Penjualan"]
  T3 --> BI3["Tab Prediksi - owner"]
  T3 --> BI4["Tab Data outlet - owner"]
  T4 --> INV1["Tab Bahan Baku"]
  T4 --> INV2["Tab Resep & Menu"]
  T4 --> INV3["Tab Tambahan"]
  T4 --> INV4["Tab Diskon"]

  SHELL --> PIN["Dialog PIN owner"]
  SHELL --> LOCK["Layar kunci koneksi"]
```

Navigasi memakai shell dengan empat cabang. Bila tidak ada sesi, router mengalihkan ke layar login. Bila perangkat tidak dapat menghubungi server, shell menampilkan lapisan kunci yang memblokir interaksi sampai koneksi pulih.

### 11.2 Layar dan isi

| Layar | Berkas | Isi utama | Aksi pengguna | Keadaan khusus |
| --- | --- | --- | --- | --- |
| `AuthScreen` | `features/auth/auth_screen.dart` | Form email & kata sandi, tombol masuk, pesan galat | Masuk | Memuat, galat kredensial, mode bootstrap bila belum ada akun |
| `PosShell` | `main.dart` | Sidebar (desktop) / bilah bawah (mobile), indikator koneksi, pita sinkronisasi, tombol mode owner, keluar | Pindah tab, buka PIN, muat ulang | Kunci koneksi, mode owner aktif, pesanan perlu verifikasi |
| `CashierScreen` | `features/pos/cashier_screen.dart` | Pencarian, filter kategori, grid menu, keranjang, ringkasan total, tombol checkout | Cari, pilih menu, ubah jumlah, hapus, checkout | Katalog kosong, katalog dari cache, mode demo |
| `CheckoutScreen` | `features/pos/checkout_screen.dart` | Rincian tagihan, diskon otomatis, metode bayar, nominal tunai, kembalian, catatan QRIS | Pilih metode, isi nominal, kirim | Nominal kurang, mengirim, galat server, struk |
| `QueueScreen` | `features/pos/queue_history_screen.dart` | Kartu pesanan berstatus diproses, waktu, total, tombol selesai | Tandai selesai, buka detail | Kosong, gagal kirim |
| `BusinessIntelligenceScreen` | `queue_history_screen.dart` | Tab Bahan Baku, Penjualan, Prediksi (owner), Data outlet (owner), pemilih periode | Ganti tab/periode, ekspor, buka detail | Tanpa data, periode tidak valid, galat analitik |
| `InventoryStockReportTab` | `inventory_report_tabs.dart` | Stok, mutasi, opname, biaya bahan, saran belanja, pengaturan paket | Sesuaikan stok, opname, lihat saran | Data kosong, stok negatif tertahan |
| `_SalesReportTab` | `queue_history_screen.dart` | Ringkasan uang, tren, produk terjual, transaksi, analisis owner, ekspor CSV | Pilih periode, buka detail, ekspor | Laporan kosong, batas 366 hari |
| `_ForecastReportTab` | `queue_history_screen.dart` | Daftar pemakaian bahan, prediksi menu, grafik, metrik evaluasi | Pilih bahan/menu | Layanan ML mati, riwayat pendek |
| `_OutletDataTransferTab` | `queue_history_screen.dart` | Ekspor cadangan, laporan pemakaian, pilih berkas, pratinjau, konfirmasi impor | Ekspor, pilih berkas, impor | Berkas salah, konflik, berhasil |
| `OwnerInventoryScreen` | `owner_inventory_screen.dart` | Empat tab: Bahan Baku, Resep & Menu, Tambahan, Diskon | CRUD, buka dialog | Tab owner hanya bila mode owner aktif |
| `InventoryRecipeEditor` | `inventory_recipe_editor.dart` | Langkah resep: bahan, varian ukuran, subresep, tambahan, HPP & margin | Tambah/hapus baris, simpan | Bahan kosong, margin tidak valid |
| `OwnerPricingScreen` | `owner_pricing_screen.dart` | Daftar harga & riwayat perubahan | Ubah harga | Harga 0 ditolak |

### 11.3 Dialog dan komponen bersama

| Komponen | Fungsi | Catatan untuk diagram |
| --- | --- | --- |
| `_OwnerPinDialog` | Meminta PIN owner, papan angka, panel selamat datang | Dua keadaan: belum masuk, sedang memproses |
| Dialog detail pesanan | Rincian baris, pembayaran, event keuangan | Dipakai di antrean dan laporan |
| Dialog modifier | Memilih tambahan wajib/opsional dengan batas min/maks | Tombol nonaktif bila syarat belum terpenuhi |
| Dialog ukuran | Memilih varian ukuran dengan selisih harga | Hanya muncul bila menu punya varian |
| Dialog item bahan | Tambah/ubah bahan: satuan, biaya, stok minimum, masa simpan | Validasi angka > 0 |
| Dialog stok masuk / paket / buka / buang | Mencatat pergerakan stok | Menampilkan sisa paket |
| Dialog grup tambahan | Nama grup, wajib/tidak, min/maks, daftar opsi | Opsi bisa tertaut ke bahan |
| Dialog preset diskon | Nama, jenis, nilai, masa berlaku, pilihan menu | Pratinjau dampak diskon |
| Dialog struk | Ringkasan setelah checkout | Nomor pesanan, total, kembalian |
| `SkeletonList`, `MotionPressable`, `BrandCatIcon`, `AppPalette` | Komponen tampilan bersama | Animasi tekan & warna merek |

### 11.4 Keadaan UI yang perlu digambar

- **Memuat** — kerangka daftar (skeleton) saat katalog/laporan diambil.
- **Kosong** — pesan "belum ada data" dengan saran tindakan.
- **Galat** — pesan ramah tanpa istilah teknis, tombol coba lagi.
- **Offline** — pita peringatan + layar kunci koneksi.
- **Mode owner aktif** — penanda waktu tersisa, tombol kunci.
- **Perlu verifikasi** — pesanan yang hasil pengirimannya tidak pasti.

## 12. Katalog API

Semua endpoint memakai awalan `/api/v1`. Respons sukses berupa JSON langsung; galat memakai bentuk `{ statusCode, message, error }`.

> Guard pada tabel mengikuti dekorator di controller. Bila butuh kepastian per metode, periksa `apps/api/src/**/*.controller.ts`. Mode owner divalidasi dari `ownerModeExpiresAt` pada sesi.

### 12.1 Kesehatan

| Metode | Jalur | Guard | Fungsi |
| --- | --- | --- | --- |
| GET | `/health` | Publik | Status API dan basis data |

### 12.2 Autentikasi & staf (`/auth`)

| Metode | Jalur | Guard | Fungsi |
| --- | --- | --- | --- |
| POST | `/auth/bootstrap` | Publik + rate limit | Membuat outlet & owner pertama; hanya saat belum ada pengguna |
| POST | `/auth/login` | Publik + rate limit | Membuat sesi 14 hari |
| GET | `/auth/session` | Auth | Data sesi & sisa masa owner |
| POST | `/auth/logout` | Auth | Mencabut sesi |
| POST | `/auth/owner-mode/unlock` | Auth + rate limit | Membuka mode owner dengan PIN |
| POST | `/auth/owner-mode/activity` | Auth + mode owner | Memperpanjang masa aktif |
| POST | `/auth/owner-mode/lock` | Auth | Mengunci mode owner |
| GET | `/auth/staff` | Auth + mode owner | Daftar akun staf (alat internal developer) |
| POST | `/auth/staff` | Auth + mode owner | Membuat akun Barista (alat internal developer) |
| PATCH | `/auth/staff/:id` | Auth + mode owner | Menonaktifkan Barista & mencabut sesinya |

> Tiga endpoint staf dipakai tim developer untuk provisioning akun lewat klien API/CLI. Aplikasi Flutter tidak memanggilnya dan tidak punya layar kelola staf; akun Owner pertama dibuat lewat `POST /auth/bootstrap`.

### 12.3 Pesanan (`/orders`)

| Metode | Jalur | Guard | Fungsi |
| --- | --- | --- | --- |
| POST | `/orders/discount-quote` | Auth | Menghitung diskon yang berlaku sebelum bayar |
| POST | `/orders` | Auth | Checkout idempoten |
| GET | `/orders` | Auth | Daftar pesanan outlet (filter periode/status) |
| PATCH | `/orders/:id/fulfillment` | Auth | Menandai pesanan selesai/diproses |
| POST | `/orders/:id/void` | Auth + mode owner | Membatalkan pesanan |
| POST | `/orders/:id/refunds` | Auth + mode owner | Mencatat refund sebagian/penuh |

### 12.4 Menu & tambahan (`/menu`)

| Metode | Jalur | Guard | Fungsi |
| --- | --- | --- | --- |
| GET | `/menu` | Auth | Katalog untuk kasir |
| POST | `/menu` | Auth + mode owner | Menambah menu |
| PATCH | `/menu/:id` | Auth + mode owner | Mengubah menu/harga |
| PATCH | `/menu/:id/availability` | Auth + mode owner | Menutup/membuka menu sementara |
| GET | `/menu/modifier-groups` | Auth | Daftar grup tambahan |
| POST | `/menu/modifier-groups` | Auth + mode owner | Membuat grup |
| PATCH | `/menu/modifier-groups/:id` | Auth + mode owner | Mengubah grup/opsi |
| POST | `/menu/:id/modifier-groups` | Auth + mode owner | Memasang grup ke menu |
| DELETE | `/menu/:id/modifier-groups/:groupId` | Auth + mode owner | Melepas grup dari menu |
| PUT | `/menu/:code/recipe` | Auth + mode owner | Menyimpan resep per kode menu |

### 12.5 Inventaris (`/inventory`)

| Metode | Jalur | Guard | Fungsi |
| --- | --- | --- | --- |
| GET | `/inventory/items` | Auth | Daftar bahan + stok |
| POST | `/inventory/items` | Auth + mode owner | Menambah bahan |
| PATCH | `/inventory/items/:id` | Auth + mode owner | Mengubah bahan |
| DELETE | `/inventory/items/:id` | Auth + mode owner | Menghapus/nonaktifkan bahan |
| GET | `/inventory/movements` | Auth | Riwayat pergerakan stok |
| POST | `/inventory/items/:id/adjustments` | Auth + mode owner | Penyesuaian stok |
| POST | `/inventory/items/:id/packages` | Auth + mode owner | Menerima paket/lot |
| POST | `/inventory/packages/:id/open` | Auth + mode owner | Membuka paket |
| POST | `/inventory/packages/:id/discard` | Auth + mode owner | Membuang paket |
| GET | `/inventory/recipes` | Auth | Daftar resep |
| POST | `/inventory/recipes` | Auth + mode owner | Membuat resep |
| PATCH | `/inventory/recipes/:id` | Auth + mode owner | Mengubah resep |
| DELETE | `/inventory/recipes/:id` | Auth + mode owner | Menghapus resep |
| GET | `/inventory/stocktakes` | Auth | Daftar periode opname |
| POST | `/inventory/stocktakes` | Auth | Membuka/mengambil draf periode |
| PATCH | `/inventory/stocktakes/:id/items/:inventoryItemId` | Auth | Mengisi hitungan |
| POST | `/inventory/stocktakes/:id/approve` | Auth + mode owner | Menyetujui opname |
| POST | `/inventory/stocktakes/:id/reopen` | Auth + mode owner | Membuka kembali (revisi) |
| GET | `/inventory/stocktakes/:periodKey/report` | Auth | Laporan opname |
| GET | `/inventory/suppliers` | Auth | Daftar supplier |
| POST | `/inventory/suppliers` | Auth + mode owner | Menambah supplier |
| POST | `/inventory/receipts/manual` | Auth + mode owner | Penerimaan barang manual |
| POST | `/inventory/receipts` | Auth + mode owner | Penerimaan barang berbasis PO |
| GET | `/inventory/discount-presets` | Auth | Daftar preset diskon |
| POST | `/inventory/discount-presets` | Auth + mode owner | Membuat preset |
| PATCH | `/inventory/discount-presets/:id` | Auth + mode owner | Mengubah preset |
| DELETE | `/inventory/discount-presets/:id` | Auth + mode owner | Menonaktifkan preset |

### 12.6 Laporan (`/reports`)

| Metode | Jalur | Guard | Fungsi |
| --- | --- | --- | --- |
| GET | `/reports/sales` | Auth | Ringkasan penjualan, tren, produk, transaksi |
| GET | `/reports/sales/analysis` | Auth + mode owner | Margin, pertumbuhan, cakupan data |

Parameter umum: `from`, `to`, `allHistory`. Rentang maksimum 366 hari.

### 12.7 Analitik (`/analytics`, semua Auth + mode owner)

| Metode | Jalur | Fungsi |
| --- | --- | --- |
| GET | `/analytics/sales-daily` | Tren penjualan harian dari gudang data |
| GET | `/analytics/menu-monthly` | Performa menu per bulan |
| GET | `/analytics/stock-consumption` | Pemakaian bahan |
| GET | `/analytics/freshness` | Bahan mendekati kedaluwarsa |
| GET | `/analytics/restock-suggestions` | Saran jumlah belanja |
| GET | `/analytics/item-usage` | Daftar bahan dengan pemakaian |
| GET | `/analytics/sales-forecast` | Prediksi penjualan menu (batas `limit`) |
| GET | `/analytics/forecast` | Prediksi per bahan (`inventoryItemId`) |

### 12.8 Pemindahan data (`/data-transfer/outlet`, Auth + mode owner)

| Metode | Jalur | Fungsi |
| --- | --- | --- |
| GET | `/data-transfer/outlet/export` | Ekspor workbook lengkap |
| GET | `/data-transfer/outlet/stock-usage-report` | Laporan pemakaian bahan (xlsx) |
| POST | `/data-transfer/outlet/preview` | Pratinjau berkas impor |
| POST | `/data-transfer/outlet/import` | Menerapkan berkas impor |

### 12.9 Data perencanaan (`/owner/forecasting-data`, Auth + mode owner)

| Metode | Jalur | Fungsi |
| --- | --- | --- |
| GET/POST | `/owner/forecasting-data/purchase-orders` | Daftar/buat PO |
| PATCH | `/owner/forecasting-data/purchase-orders/:id/status` | Ubah status PO |
| GET/POST | `/owner/forecasting-data/holidays` | Hari libur |
| GET/POST | `/owner/forecasting-data/expenses` | Biaya operasional |
| GET/POST | `/owner/forecasting-data/menu-availability` | Penutupan menu |

### 12.10 Bentuk data penting

| Objek | Field kunci |
| --- | --- |
| Checkout request | `items[]` (`menuCode`, `quantity`, `sizeName`, `modifierOptionIds[]`), `paymentMethod`, `receivedAmount`, `discountPresetId?`, `idempotencyKey`, `clientTotal` |
| Checkout response | `id`, `orderNumber`, `status`, `paymentMethod`, `subtotal`, `discountTotal`, `taxTotal`, `serviceCharge`, `roundingAdjustment`, `grandTotal`, `receivedAmount`, `changeAmount`, `createdAt`, `lines[]` |
| Sesi | `accessToken`, `role`, `outletId`, `outletName`, `expiresAt`, `ownerModeExpiresAt` |
| Laporan penjualan | `summary` (omzet, refund, bersih, rata-rata), `trend[]` (`bucket`, `revenue`, `orders`), `products[]`, `transactions[]`, `paymentBreakdown[]` |
| Analitik harian | `day`, `revenue`, `orders`, `items` |
| Prediksi | `history[]`, `forecast[]`, `metrics` (`mae`, `rmse`, `mape`), `horizon`, `folds` |

## 13. Aturan bisnis

### 13.1 Uang dan pembulatan

- Semua nominal adalah **bilangan bulat rupiah** (tanpa desimal).
- `subtotal` = jumlah `unitPrice x quantity` seluruh baris.
- `unitPrice` = harga menu + selisih harga ukuran + selisih harga tambahan.
- Diskon dihitung server dari preset aktif (persen atau nominal, opsional dibatasi per menu dan masa berlaku).
- `tax = 11% x (subtotal - diskon)`, dibulatkan ke rupiah terdekat.
- `serviceCharge = 0` (disiapkan untuk masa depan).
- Total akhir **dibulatkan ke ribuan terdekat**; selisih disimpan di `roundingAdjustment` (antara -500 dan +500).
- `change = receivedAmount - grandTotal`; tunai wajib >= total; QRIS hanya dicatat, tidak ada verifikasi pihak ketiga.

### 13.2 Harga dan resep

- HPP menu = jumlah `biaya per satuan dasar x takaran`, dibulatkan per baris; subresep dihitung berlapis.
- Varian ukuran boleh punya takaran sendiri dan selisih harga; HPP varian dapat ditimpa manual.
- Saran harga jual = `HPP x 100 / (100 - margin)`, margin 0–99% (default 60%).
- Setiap transaksi menyimpan **versi resep** (hash + snapshot) agar HPP historis tidak berubah saat resep diedit.
- Perubahan harga menu dicatat di riwayat harga.

### 13.3 Stok

- Ketersediaan yang dijual = `on_hand - reserved_quantity`.
- Checkout membuat reservasi; bila salah satu bahan kurang, seluruh pesanan ditolak (409) tanpa reservasi separuh.
- Pemakaian bahan mengikuti **FIFO paket**: paket lebih dulu kedaluwarsa/diterima dipakai lebih dulu; paket terbuka dipakai sebelum paket utuh.
- Semua perubahan stok meninggalkan `StockMovement` dengan tipe dan referensi.
- Opname yang disetujui menyesuaikan stok sebesar selisih; membuka kembali membuat revisi baru, bukan menimpa.

### 13.4 Waktu

- Waktu disimpan dalam UTC.
- Hari dan jam lokal dihitung dari zona waktu outlet dan disimpan pada pesanan (`localDay`, `localHour`) untuk laporan.
- Ekspor CSV memakai waktu UTC dengan penanda yang jelas.

### 13.5 Idempotensi

- Kunci unik per outlet + `idempotencyKey`; permintaan dengan kunci sama dan isi sama mengembalikan pesanan lama.
- Isi berbeda dengan kunci sama ditolak sebagai konflik.
- Aplikasi memakai nomor pesanan lokal sebagai kunci dan **tidak membuat kunci baru** saat hasil pengiriman tidak pasti.

### 13.6 Laporan dan gudang data

- Laporan penjualan maksimum 366 hari; resolusi tren menyesuaikan panjang periode (hari, minggu, bulan).
- ETL berjalan tiap 30 menit bila diaktifkan, memakai kunci penasihat agar tidak tumpang tindih, membaca ulang 48 jam terakhir, dan menyimpan watermark per outlet.
- Laporan analitik hanya membaca schema `analytics`; keterlambatan ETL berarti data belum terlihat, bukan hilang.

### 13.7 Prediksi dan saran belanja

- Layanan ML menerima deret harian, membangun fitur hari-dalam-minggu, nilai sebelumnya, rata-rata 7 dan 28 hari.
- Horizon 14 hari, validasi 3 lipatan; metrik MAE, RMSE, MAPE.
- Riwayat kurang dari 28 hari ditolak (400); layanan ML mati menghasilkan 503.
- Saran belanja bersifat saran (tidak menulis data): mempertimbangkan pemakaian, waktu tunggu, stok minimum, dan target cakupan.

## 14. Data lokal dan mode offline

| Tabel Drift | Isi | Sifat |
| --- | --- | --- |
| `PendingOrderOutbox` | Pesanan yang belum terkirim + kunci idempotensi | Hanya untuk pesanan lama; checkout baru ditolak saat offline |
| `ServerMenuCache` | Salinan katalog server | Baca saat offline |
| `MenuPricingEntries` | Harga & margin yang disusun owner | Lokal per outlet |
| `OwnerIngredientEntries` | Bahan baku yang disusun owner | Lokal per outlet |
| `OwnerRecipeLines` | Baris resep yang disusun owner | Lokal per outlet |

- Basis data lokal dipisah **per outlet** (nama berkas memuat identitas outlet).
- Di platform web, repositori memakai penyimpanan memori (data hilang saat halaman ditutup) untuk mode demo.
- Token sesi disimpan di secure storage; salinan sesi terakhir dipakai untuk pemulihan cepat.
- Saat offline: katalog dari cache, checkout baru ditolak, pesanan lama dicoba sinkronkan, dan aplikasi menampilkan status koneksi.

## 15. Konfigurasi dan deployment

### 15.1 Variabel lingkungan utama

| Variabel | Dipakai | Arti |
| --- | --- | --- |
| `DATABASE_URL` | API | Koneksi PostgreSQL |
| `PORT` | API | Port HTTP (3000 produksi, 3001 staging) |
| `CORS_ORIGIN` | API | Asal yang diizinkan |
| `BOOTSTRAP_SECRET` | API | Rahasia untuk membuat owner pertama |
| `ANALYTICS_ETL_SCHEDULE_ENABLED` | API | Menyalakan penjadwal ETL 30 menit |
| `ML_FORECAST_URL` | API | Alamat layanan prediksi |
| `ML_FORECAST_HOST` / `ML_FORECAST_PORT` | ML | Alamat dengar layanan prediksi (default `127.0.0.1:8001`) |
| `POS_API_BASE_URL` | Mobile | Alamat API saat build; wajib HTTPS untuk rilis |
| `POSTGRES_*` | Compose | Kredensial basis data |

### 15.2 Langkah deploy (ringkas)

1. `docker compose up -d db` lalu jalankan migrasi Prisma (`migrate deploy`).
2. Jalankan API; cek `GET /api/v1/health`.
3. Aktifkan ETL bila ingin laporan analitik terisi.
4. Jalankan layanan ML bila fitur prediksi dipakai.
5. Build APK dengan `--dart-define=POS_API_BASE_URL=<alamat https>` lalu pasang manual.

### 15.3 Diagram komponen deploy

```mermaid
flowchart LR
  subgraph Compose["Docker Compose"]
    DB[("db: postgres")]
    MIG["migrate: prisma"]
    API["api: node"]
    ML["ml-forecast: python"]
  end
  MIG --> DB
  API --> DB
  API --> ML
  USER["Tablet kasir"] -->|HTTPS| CADDY["Caddy"]
  CADDY --> API
```

## 16. Katalog error

| Kode | Arti | Contoh pemicu | Perilaku aplikasi |
| --- | --- | --- | --- |
| 400 | Permintaan tidak valid | Field wajib kosong, nominal kurang, rentang tanggal terlalu panjang | Pesan perbaikan di layar |
| 401 | Tidak terautentikasi | Token kedaluwarsa, PIN salah | Kembali ke login / tetap terkunci |
| 403 | Tidak berhak | Mode owner tidak aktif | Minta buka mode owner |
| 404 | Tidak ditemukan | Pesanan/menu/bahan tidak ada | Pesan dan muat ulang |
| 409 | Konflik | Stok kurang, kunci idempotensi bentrok, email sudah dipakai, bootstrap ditutup | Pesan spesifik; keranjang dipertahankan |
| 429 | Terlalu sering | Percobaan PIN/login berulang | Tunggu sesuai `Retry-After` |
| 503 | Layanan tidak tersedia | Layanan prediksi mati, basis data sibuk | Tawarkan coba lagi |
| 500 | Galat tak terduga | Bug server | Pesan umum + ajakan coba lagi |

## 17. Matriks ketertelusuran

| Use case | Layar / tab | Endpoint | Tabel utama |
| --- | --- | --- | --- |
| UC1 Masuk | AuthScreen, PosShell | `/auth/login`, `/auth/session`, `/auth/logout` | `User`, `AuthSession`, `Outlet` |
| UC2 Katalog | Kasir | `GET /menu` | `MenuItem`, `ModifierGroup`, `MenuModifierGroup` |
| UC3 Tambah item | Dialog modifier & ukuran | `GET /menu` | `ModifierOption`, `MenuModifierGroupOption` |
| UC4 Keranjang | Kasir | — (lokal) | — |
| UC5 Checkout | CheckoutScreen | `POST /orders/discount-quote`, `POST /orders` | `Order`, `OrderLine`, `OrderStatusEvent`, `OrderFinancialEvent`, `InventoryReservation`, `MenuRecipeVersion`, `TransactionItemComponent` |
| UC6 Antrean | QueueScreen | `PATCH /orders/:id/fulfillment` | `Order`, `OrderStatusEvent` |
| UC7 Riwayat | Tab Penjualan | `GET /orders` | `Order`, `OrderLine` |
| UC8 Mode owner | Dialog PIN | `/auth/owner-mode/*` | `AuthSession` |
| UC9 Menu | Inventaris → Resep & Menu | `/menu`, `/menu/:id`, `/menu/:id/availability` | `MenuItem`, `MenuPriceHistory`, `MenuAvailabilityEvent` |
| UC10 Tambahan | Inventaris → Tambahan | `/menu/modifier-groups`, `/menu/:id/modifier-groups` | `ModifierGroup`, `ModifierOption`, `MenuModifierGroup` |
| UC11 Diskon | Inventaris → Diskon | `/inventory/discount-presets` | `DiscountPreset`, `DiscountPresetMenu` |
| UC12 Bahan | Inventaris → Bahan Baku | `/inventory/items` | `InventoryItem` |
| UC13 Resep | Editor resep | `/inventory/recipes`, `PUT /menu/:code/recipe` | `InventoryRecipe`, `RecipeLine`, `RecipeSizeVariant`, `RecipeComponent` |
| UC14 Paket | Dialog paket | `/inventory/items/:id/packages`, `/inventory/packages/:id/*`, `/inventory/receipts*` | `PackageLot`, `OpenedPackage`, `GoodsReceipt`, `StockMovement` |
| UC15 Penyesuaian | Dialog stok | `/inventory/items/:id/adjustments` | `StockMovement` |
| UC16 Opname | Tab Bahan Baku | `/inventory/stocktakes*` | `MonthlyStocktake`, `MonthlyStocktakeLine`, `MonthlyStocktakeEvent` |
| UC17 Void/refund | Detail pesanan | `/orders/:id/void`, `/orders/:id/refunds` | `OrderFinancialEvent`, `OrderStatusEvent` |
| UC18 Workbook | Tab Data outlet | `/data-transfer/outlet/*` | seluruh tabel operasional |
| UC19 Laporan | Tab Penjualan | `/reports/sales`, `/reports/sales/analysis` | `Order`, `OrderLine`, `OrderFinancialEvent` |
| UC20 Saran/kesegaran | Tab Bahan Baku | `/analytics/restock-suggestions`, `/analytics/freshness` | `analytics.fact_*`, `InventoryItem` |
| UC21 Prediksi | Tab Prediksi | `/analytics/item-usage`, `/analytics/forecast`, `/analytics/sales-forecast` | `analytics.fact_sale_line`, `analytics.fact_stock_movement` |
| UC22 Akun staf | — (tanpa layar; alat internal developer) | `/auth/staff` | `User`, `AuthSession` |
| UC23 Perencanaan | Tab Data outlet / modal | `/owner/forecasting-data/*` | `PurchaseOrder`, `HolidayCalendar`, `OperatingExpense`, `MenuAvailabilityEvent` |
| UC24 ETL | — (penjadwal) | — | `analytics.etl_watermark`, `analytics.fact_*` |
| UC25 Prediksi ML | — | `POST /evaluate` (internal) | — |
| UC26 Health | PosShell | `GET /health` | — |

## 18. Glosarium

| Istilah | Arti |
| --- | --- |
| Outlet | Cabang kedai; batas data seluruh transaksi |
| Mode owner | Status sesi sementara yang membuka fitur pengelolaan |
| HPP | Harga pokok penjualan, biaya bahan per menu |
| Opname | Penghitungan fisik stok pada akhir periode |
| Subresep | Resep setengah jadi yang dipakai resep lain |
| Tambahan / modifier | Pilihan ekstra pada menu (mis. shot, susu, sirup) |
| Varian ukuran | Regular/Large dengan takaran & harga berbeda |
| Preset diskon | Aturan diskon tersimpan yang berlaku otomatis |
| Reservasi stok | Jumlah stok yang ditahan untuk pesanan berjalan |
| Lot / paket | Satuan pembelian bahan dengan kedaluwarsa sendiri |
| Watermark ETL | Penanda data terakhir yang sudah masuk gudang data |
| Idempotensi | Sifat operasi yang aman diulang tanpa menggandakan hasil |
| Outbox | Antrean lokal pesanan yang belum terkirim |
| BI | Business intelligence — kumpulan laporan dan analitik |

## 19. Batasan dan hal yang belum ada

- Tidak ada integrasi payment gateway, printer struk, atau akuntansi.
- QRIS hanya dicatat manual; tidak ada verifikasi pembayaran.
- Checkout baru tidak dapat dilakukan saat offline; hanya pesanan lama yang disinkronkan.
- Mode web memakai memori (demo), bukan penyimpanan permanen.
- Layar pengelolaan supplier dan purchase order belum ada di aplikasi kasir; datanya tersedia lewat API.
- Akun staf dibuat dan dinonaktifkan lewat endpoint `/auth/staff` oleh tim developer (alat internal); aplikasi kasir tidak punya layar kelola staf.
- Prediksi bergantung pada layanan ML terpisah; tanpa layanan itu fitur prediksi tidak tersedia.
- Laporan analitik bergantung pada ETL; data terbaru bisa tertunda hingga satu siklus.
- Belum ada pengujian otomatis untuk seluruh alur UI; verifikasi utama lewat tes unit/widget yang ada.

## 20. Checklist diagram UML

| No | Diagram | Bagian | Status bahan |
| --- | --- | --- | --- |
| 1 | Use case | 8 | Lengkap (26 use case) |
| 2 | Activity — checkout | 9.1 | Lengkap |
| 3 | Activity — koneksi bermasalah | 9.2 | Lengkap |
| 4 | Activity — resep & harga | 9.3 | Lengkap |
| 5 | Activity — penerimaan paket | 9.4 | Lengkap |
| 6 | Activity — opname | 9.5 | Lengkap |
| 7 | Activity — impor workbook | 9.6 | Lengkap |
| 8 | Activity — laporan | 9.7 | Lengkap |
| 9 | Activity — login | 9.8 | Lengkap |
| 10 | Activity — ETL & prediksi | 9.9 | Lengkap |
| 11 | Sequence — checkout | 10.1 | Lengkap |
| 12 | Sequence — void/refund | 10.2 | Lengkap |
| 13 | Sequence — mode owner | 10.3 | Lengkap |
| 14 | Sequence — workbook | 10.4 | Lengkap |
| 15 | Sequence — laporan | 10.5 | Lengkap |
| 16 | Sequence — prediksi | 10.6 | Lengkap |
| 17 | Class — mobile | 6.1 | Lengkap |
| 18 | Class — backend | 6.2 | Lengkap |
| 19 | State — mode owner | 7.1 | Lengkap |
| 20 | State — pesanan | 7.2 | Lengkap |
| 21 | State — reservasi | 7.3 | Lengkap |
| 22 | State — sinkronisasi | 7.4 | Lengkap |
| 23 | State — opname | 7.5 | Lengkap |
| 24 | State — paket | 7.6 | Lengkap |
| 25 | State — purchase order | 7.7 | Lengkap |
| 26 | State — penutupan menu | 7.8 | Lengkap |
| 27 | ERD — tenant & auth | 5.1 | Lengkap |
| 28 | ERD — menu & resep | 5.2 | Lengkap |
| 29 | ERD — transaksi | 5.3 | Lengkap |
| 30 | ERD — inventaris | 5.4 | Lengkap |
| 31 | Deployment | 3, 15.3 | Lengkap |
| 32 | Komponen | 3, 4 | Lengkap |
| 33 | Navigasi layar | 11.1 | Lengkap |
| 34 | Katalog API | 12 | Lengkap |

---

Dokumen ini disusun dari kode pada commit `2549e25`. Bila kode berubah, perbarui bagian 12 (API), 5 (ERD), dan 17 (ketertelusuran) lebih dahulu karena ketiganya paling cepat berubah.
