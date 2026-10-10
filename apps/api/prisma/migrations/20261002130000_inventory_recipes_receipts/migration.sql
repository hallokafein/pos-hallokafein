CREATE TYPE "InventoryUnit" AS ENUM ('GRAM', 'MILLILITER', 'EACH');
CREATE TYPE "StockMovementKind" AS ENUM ('RECEIPT', 'ADJUSTMENT', 'SALE_CONSUMPTION');

ALTER TABLE "menu_items"
  ADD COLUMN "inventory_tracked" BOOLEAN NOT NULL DEFAULT false;

ALTER TABLE "users" ADD CONSTRAINT "users_id_outlet_id_key" UNIQUE ("id", "outlet_id");
ALTER TABLE "menu_items" ADD CONSTRAINT "menu_items_id_outlet_id_key" UNIQUE ("id", "outlet_id");
ALTER TABLE "orders" ADD CONSTRAINT "orders_id_outlet_id_key" UNIQUE ("id", "outlet_id");
ALTER TABLE "orders" ADD COLUMN "created_by_id" UUID;
ALTER TABLE "orders"
  ADD CONSTRAINT "orders_created_by_id_outlet_id_fkey"
    FOREIGN KEY ("created_by_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE;
CREATE INDEX "orders_created_by_id_outlet_id_idx" ON "orders"("created_by_id", "outlet_id");
ALTER TABLE "order_lines" ADD COLUMN "outlet_id" UUID;
UPDATE "order_lines" AS line
SET "outlet_id" = orders."outlet_id"
FROM "orders"
WHERE orders."id" = line."order_id";
ALTER TABLE "order_lines" ALTER COLUMN "outlet_id" SET NOT NULL;
ALTER TABLE "order_lines"
  ADD COLUMN "menu_item_id" UUID,
  ADD COLUMN "recipe_snapshot" JSONB NOT NULL DEFAULT '[]'::jsonb;
ALTER TABLE "order_lines"
  ADD CONSTRAINT "order_lines_id_outlet_id_key" UNIQUE ("id", "outlet_id"),
  ADD CONSTRAINT "order_lines_order_id_outlet_id_fkey"
    FOREIGN KEY ("order_id", "outlet_id") REFERENCES "orders"("id", "outlet_id") ON DELETE CASCADE ON UPDATE CASCADE,
  ADD CONSTRAINT "order_lines_menu_item_id_outlet_id_fkey"
    FOREIGN KEY ("menu_item_id", "outlet_id") REFERENCES "menu_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE;
DROP INDEX "order_lines_order_id_idx";
CREATE INDEX "order_lines_order_id_outlet_id_idx" ON "order_lines"("order_id", "outlet_id");

CREATE TABLE "order_status_events" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "order_id" UUID NOT NULL,
  "actor_user_id" UUID,
  "from_status" "FulfillmentStatus",
  "to_status" "FulfillmentStatus" NOT NULL,
  "occurred_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "order_status_events_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "order_status_events_order_id_outlet_id_fkey" FOREIGN KEY ("order_id", "outlet_id") REFERENCES "orders"("id", "outlet_id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "order_status_events_actor_user_id_outlet_id_fkey" FOREIGN KEY ("actor_user_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX "order_status_events_outlet_id_order_id_occurred_at_idx" ON "order_status_events"("outlet_id", "order_id", "occurred_at");

CREATE TABLE "inventory_items" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "code" TEXT NOT NULL,
  "name" TEXT NOT NULL,
  "base_unit" "InventoryUnit" NOT NULL,
  "on_hand" DECIMAL(14,3) NOT NULL DEFAULT 0,
  "reorder_level" DECIMAL(14,3) NOT NULL DEFAULT 0,
  "average_unit_cost" DECIMAL(14,2) NOT NULL DEFAULT 0,
  "is_active" BOOLEAN NOT NULL DEFAULT true,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "inventory_items_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "inventory_items_id_outlet_id_key" UNIQUE ("id", "outlet_id"),
  CONSTRAINT "inventory_items_outlet_id_code_key" UNIQUE ("outlet_id", "code"),
  CONSTRAINT "inventory_items_on_hand_check" CHECK ("on_hand" >= 0),
  CONSTRAINT "inventory_items_reorder_level_check" CHECK ("reorder_level" >= 0),
  CONSTRAINT "inventory_items_average_unit_cost_check" CHECK ("average_unit_cost" >= 0),
  CONSTRAINT "inventory_items_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX "inventory_items_outlet_id_is_active_code_idx" ON "inventory_items"("outlet_id", "is_active", "code");

CREATE TABLE "recipe_lines" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "menu_item_id" UUID NOT NULL,
  "inventory_item_id" UUID NOT NULL,
  "modifier_id" TEXT NOT NULL DEFAULT '',
  "quantity" DECIMAL(14,3) NOT NULL,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "recipe_lines_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "recipe_lines_id_outlet_id_key" UNIQUE ("id", "outlet_id"),
  CONSTRAINT "recipe_lines_quantity_check" CHECK ("quantity" > 0),
  CONSTRAINT "recipe_lines_menu_item_id_outlet_id_fkey" FOREIGN KEY ("menu_item_id", "outlet_id") REFERENCES "menu_items"("id", "outlet_id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "recipe_lines_inventory_item_id_outlet_id_fkey" FOREIGN KEY ("inventory_item_id", "outlet_id") REFERENCES "inventory_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE UNIQUE INDEX "recipe_lines_outlet_menu_inventory_modifier_key" ON "recipe_lines"("outlet_id", "menu_item_id", "inventory_item_id", "modifier_id");
CREATE INDEX "recipe_lines_outlet_id_menu_item_id_idx" ON "recipe_lines"("outlet_id", "menu_item_id");

CREATE TABLE "suppliers" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "code" TEXT NOT NULL,
  "name" TEXT NOT NULL,
  "phone" TEXT,
  "notes" TEXT,
  "is_active" BOOLEAN NOT NULL DEFAULT true,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "suppliers_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "suppliers_id_outlet_id_key" UNIQUE ("id", "outlet_id"),
  CONSTRAINT "suppliers_outlet_id_code_key" UNIQUE ("outlet_id", "code"),
  CONSTRAINT "suppliers_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX "suppliers_outlet_id_is_active_name_idx" ON "suppliers"("outlet_id", "is_active", "name");

CREATE TABLE "goods_receipts" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "supplier_id" UUID NOT NULL,
  "received_by_id" UUID NOT NULL,
  "idempotency_key" TEXT NOT NULL,
  "request_hash" TEXT NOT NULL,
  "reference" TEXT,
  "received_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "goods_receipts_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "goods_receipts_id_outlet_id_key" UNIQUE ("id", "outlet_id"),
  CONSTRAINT "goods_receipts_outlet_id_idempotency_key_key" UNIQUE ("outlet_id", "idempotency_key"),
  CONSTRAINT "goods_receipts_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "goods_receipts_supplier_id_outlet_id_fkey" FOREIGN KEY ("supplier_id", "outlet_id") REFERENCES "suppliers"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "goods_receipts_received_by_id_outlet_id_fkey" FOREIGN KEY ("received_by_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX "goods_receipts_outlet_id_received_at_idx" ON "goods_receipts"("outlet_id", "received_at");

CREATE TABLE "goods_receipt_lines" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "receipt_id" UUID NOT NULL,
  "inventory_item_id" UUID NOT NULL,
  "quantity" DECIMAL(14,3) NOT NULL,
  "unit_cost" DECIMAL(14,2) NOT NULL,
  "line_cost" DECIMAL(14,2) NOT NULL,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "goods_receipt_lines_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "goods_receipt_lines_quantity_check" CHECK ("quantity" > 0),
  CONSTRAINT "goods_receipt_lines_unit_cost_check" CHECK ("unit_cost" >= 0),
  CONSTRAINT "goods_receipt_lines_receipt_id_outlet_id_fkey" FOREIGN KEY ("receipt_id", "outlet_id") REFERENCES "goods_receipts"("id", "outlet_id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "goods_receipt_lines_inventory_item_id_outlet_id_fkey" FOREIGN KEY ("inventory_item_id", "outlet_id") REFERENCES "inventory_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX "goods_receipt_lines_outlet_id_receipt_id_idx" ON "goods_receipt_lines"("outlet_id", "receipt_id");

CREATE TABLE "stock_movements" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "inventory_item_id" UUID NOT NULL,
  "kind" "StockMovementKind" NOT NULL,
  "quantity_delta" DECIMAL(14,3) NOT NULL,
  "unit_cost_snapshot" DECIMAL(14,2) NOT NULL,
  "value_delta" DECIMAL(14,2) NOT NULL,
  "idempotency_key" TEXT NOT NULL,
  "request_hash" TEXT,
  "reason" TEXT,
  "goods_receipt_id" UUID,
  "order_line_id" UUID,
  "created_by_id" UUID,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "stock_movements_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "stock_movements_outlet_id_idempotency_key_key" UNIQUE ("outlet_id", "idempotency_key"),
  CONSTRAINT "stock_movements_quantity_delta_check" CHECK ("quantity_delta" <> 0),
  CONSTRAINT "stock_movements_source_check" CHECK (
    ("kind" = 'RECEIPT' AND "goods_receipt_id" IS NOT NULL AND "order_line_id" IS NULL AND "reason" IS NULL) OR
    ("kind" = 'ADJUSTMENT' AND "goods_receipt_id" IS NULL AND "order_line_id" IS NULL AND "reason" IS NOT NULL) OR
    ("kind" = 'SALE_CONSUMPTION' AND "goods_receipt_id" IS NULL AND "order_line_id" IS NOT NULL AND "reason" IS NULL)
  ),
  CONSTRAINT "stock_movements_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "stock_movements_inventory_item_id_outlet_id_fkey" FOREIGN KEY ("inventory_item_id", "outlet_id") REFERENCES "inventory_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "stock_movements_goods_receipt_id_outlet_id_fkey" FOREIGN KEY ("goods_receipt_id", "outlet_id") REFERENCES "goods_receipts"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "stock_movements_order_line_id_outlet_id_fkey" FOREIGN KEY ("order_line_id", "outlet_id") REFERENCES "order_lines"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "stock_movements_created_by_id_outlet_id_fkey" FOREIGN KEY ("created_by_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX "stock_movements_outlet_id_inventory_item_id_created_at_idx" ON "stock_movements"("outlet_id", "inventory_item_id", "created_at");
