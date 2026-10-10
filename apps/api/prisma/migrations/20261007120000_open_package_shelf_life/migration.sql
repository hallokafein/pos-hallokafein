CREATE TYPE "OpenedPackageStatus" AS ENUM ('OPEN', 'EMPTY', 'EXPIRED', 'DISCARDED');

ALTER TABLE "inventory_items"
  ADD COLUMN "opened_shelf_life_days" INTEGER,
  ADD CONSTRAINT "inventory_items_opened_shelf_life_days_check"
    CHECK ("opened_shelf_life_days" IS NULL OR "opened_shelf_life_days" BETWEEN 1 AND 3650);

CREATE TABLE "inventory_package_lots" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "inventory_item_id" UUID NOT NULL,
  "package_quantity" DECIMAL(14,3) NOT NULL,
  "sealed_count" INTEGER NOT NULL,
  "idempotency_key" TEXT NOT NULL,
  "request_hash" TEXT NOT NULL,
  "supplier_expires_at" TIMESTAMP(3),
  "received_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "inventory_package_lots_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "inventory_package_lots_count_check" CHECK ("sealed_count" >= 0),
  CONSTRAINT "inventory_package_lots_quantity_check" CHECK ("package_quantity" > 0)
);

CREATE TABLE "opened_inventory_packages" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "inventory_item_id" UUID NOT NULL,
  "lot_id" UUID NOT NULL,
  "original_quantity" DECIMAL(14,3) NOT NULL,
  "remaining_quantity" DECIMAL(14,3) NOT NULL,
  "idempotency_key" TEXT NOT NULL,
  "opened_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "use_by_at" TIMESTAMP(3) NOT NULL,
  "status" "OpenedPackageStatus" NOT NULL DEFAULT 'OPEN',
  "opened_by_id" UUID,
  "discarded_at" TIMESTAMP(3),
  "discard_reason" TEXT,
  CONSTRAINT "opened_inventory_packages_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "opened_inventory_packages_quantities_check" CHECK ("original_quantity" > 0 AND "remaining_quantity" >= 0 AND "remaining_quantity" <= "original_quantity")
);

CREATE UNIQUE INDEX "inventory_package_lots_id_outlet_id_key" ON "inventory_package_lots"("id", "outlet_id");
CREATE UNIQUE INDEX "inventory_package_lots_outlet_id_idempotency_key_key" ON "inventory_package_lots"("outlet_id", "idempotency_key");
CREATE INDEX "inventory_package_lots_outlet_id_inventory_item_id_supplier_idx" ON "inventory_package_lots"("outlet_id", "inventory_item_id", "supplier_expires_at", "received_at");
CREATE UNIQUE INDEX "opened_inventory_packages_id_outlet_id_key" ON "opened_inventory_packages"("id", "outlet_id");
CREATE UNIQUE INDEX "opened_inventory_packages_outlet_id_idempotency_key_key" ON "opened_inventory_packages"("outlet_id", "idempotency_key");
CREATE INDEX "opened_inventory_packages_outlet_id_inventory_item_id_statu_idx" ON "opened_inventory_packages"("outlet_id", "inventory_item_id", "status", "use_by_at");

ALTER TABLE "inventory_package_lots"
  ADD CONSTRAINT "inventory_package_lots_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT "inventory_package_lots_inventory_item_id_outlet_id_fkey" FOREIGN KEY ("inventory_item_id", "outlet_id") REFERENCES "inventory_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE;

ALTER TABLE "opened_inventory_packages"
  ADD CONSTRAINT "opened_inventory_packages_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT "opened_inventory_packages_inventory_item_id_outlet_id_fkey" FOREIGN KEY ("inventory_item_id", "outlet_id") REFERENCES "inventory_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT "opened_inventory_packages_lot_id_outlet_id_fkey" FOREIGN KEY ("lot_id", "outlet_id") REFERENCES "inventory_package_lots"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT "opened_inventory_packages_opened_by_id_outlet_id_fkey" FOREIGN KEY ("opened_by_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE;

ALTER TYPE "StockMovementKind" ADD VALUE 'WASTE';

ALTER TABLE "stock_movements"
  DROP CONSTRAINT "stock_movements_source_check";

ALTER TABLE "stock_movements"
  ADD CONSTRAINT "stock_movements_source_check" CHECK (
    ("kind" = 'RECEIPT' AND "order_line_id" IS NULL AND (
      ("goods_receipt_id" IS NOT NULL AND "reason" IS NULL) OR
      ("goods_receipt_id" IS NULL AND "reason" IS NOT NULL)
    )) OR
    ("kind" = 'ADJUSTMENT' AND "goods_receipt_id" IS NULL AND "order_line_id" IS NULL AND "reason" IS NOT NULL) OR
    ("kind" = 'SALE_CONSUMPTION' AND "goods_receipt_id" IS NULL AND "order_line_id" IS NOT NULL AND "reason" IS NULL) OR
    ("kind" = 'WASTE' AND "goods_receipt_id" IS NULL AND "order_line_id" IS NULL AND "reason" IS NOT NULL)
  );
