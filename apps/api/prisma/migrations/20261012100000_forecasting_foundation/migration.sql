BEGIN;

CREATE TYPE "OrderChannel" AS ENUM ('UNKNOWN', 'ONSITE', 'PICKUP', 'DELIVERY');
CREATE TYPE "PurchaseOrderStatus" AS ENUM ('DRAFT', 'ORDERED', 'PARTIALLY_RECEIVED', 'RECEIVED', 'CANCELLED');

ALTER TABLE "orders"
  ADD COLUMN "channel" "OrderChannel" NOT NULL DEFAULT 'UNKNOWN',
  ADD COLUMN "timezone_snapshot" TEXT NOT NULL DEFAULT 'Asia/Jakarta',
  ADD COLUMN "local_day" VARCHAR(10),
  ADD COLUMN "local_hour" INTEGER;

-- Backfill local reporting dimensions using each outlet's IANA timezone.
UPDATE "orders" o
SET "timezone_snapshot" = outlet."timezone",
    "local_day" = to_char(o."created_at" AT TIME ZONE outlet."timezone", 'YYYY-MM-DD'),
    "local_hour" = extract(hour FROM (o."created_at" AT TIME ZONE outlet."timezone"))::INTEGER
FROM "outlets" outlet
WHERE outlet."id" = o."outlet_id";
ALTER TABLE "orders" ALTER COLUMN "local_day" SET NOT NULL, ALTER COLUMN "local_hour" SET NOT NULL;
CREATE INDEX "orders_outlet_local_day_local_hour_idx" ON "orders"("outlet_id", "local_day", "local_hour");
CREATE INDEX "orders_outlet_channel_created_at_idx" ON "orders"("outlet_id", "channel", "created_at");

ALTER TABLE "order_lines"
  ADD COLUMN "menu_price_snapshot" INTEGER,
  ADD COLUMN "modifier_ids_snapshot" JSONB NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN "discount_snapshot" JSONB,
  ADD COLUMN "tax_snapshot" INTEGER,
  ADD COLUMN "promo_code_snapshot" TEXT,
  ADD COLUMN "modifier_price_snapshot" INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN "modifier_snapshot" JSONB NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN "recipe_version_id" UUID;
UPDATE "order_lines" SET "menu_price_snapshot" = "unit_price" WHERE "menu_price_snapshot" IS NULL;
UPDATE "order_lines" SET "tax_snapshot" = 0 WHERE "tax_snapshot" IS NULL;

CREATE TABLE "menu_price_history" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "menu_item_id" UUID NOT NULL,
  "price" INTEGER NOT NULL,
  "source_event_id" TEXT,
  "valid_from" TIMESTAMPTZ(3) NOT NULL,
  "valid_to" TIMESTAMPTZ(3),
  "discount_percent" INTEGER,
  "promo_code" TEXT,
  "source" TEXT NOT NULL DEFAULT 'MANUAL',
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "menu_price_history_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "menu_price_history_id_outlet_id_key" UNIQUE ("id", "outlet_id"),
  CONSTRAINT "menu_price_history_menu_item_id_outlet_id_fkey" FOREIGN KEY ("menu_item_id", "outlet_id") REFERENCES "menu_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "menu_price_history_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "menu_price_history_window_check" CHECK ("valid_to" IS NULL OR "valid_to" > "valid_from")
);
CREATE INDEX "menu_price_history_outlet_menu_valid_from_idx" ON "menu_price_history"("outlet_id", "menu_item_id", "valid_from");
INSERT INTO "menu_price_history" ("id", "outlet_id", "menu_item_id", "price", "valid_from", "source")
SELECT gen_random_uuid(), "outlet_id", "id", "price"::INTEGER, "created_at", 'MIGRATION_CURRENT_STATE'
FROM "menu_items";

CREATE TABLE "recipe_versions" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "menu_item_id" UUID NOT NULL,
  "version" INTEGER NOT NULL,
  "content_hash" TEXT NOT NULL,
  "valid_from" TIMESTAMPTZ(3) NOT NULL,
  "valid_to" TIMESTAMPTZ(3),
  "source" TEXT NOT NULL DEFAULT 'MANUAL',
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "recipe_versions_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "recipe_versions_id_outlet_id_key" UNIQUE ("id", "outlet_id"),
  CONSTRAINT "recipe_versions_outlet_menu_version_key" UNIQUE ("outlet_id", "menu_item_id", "version"),
  CONSTRAINT "recipe_versions_outlet_menu_content_hash_key" UNIQUE ("outlet_id", "menu_item_id", "content_hash"),
  CONSTRAINT "recipe_versions_window_check" CHECK ("valid_to" IS NULL OR "valid_to" > "valid_from"),
  CONSTRAINT "recipe_versions_menu_item_id_outlet_id_fkey" FOREIGN KEY ("menu_item_id", "outlet_id") REFERENCES "menu_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "recipe_versions_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX "recipe_versions_outlet_menu_validity_idx" ON "recipe_versions"("outlet_id", "menu_item_id", "valid_from", "valid_to");

-- Recover known recipe versions from immutable order-line snapshots. Any gaps in historical sales remain explicit.
CREATE TEMP TABLE "migration_recipe_versions" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "menu_item_id" UUID NOT NULL,
  "snapshot" JSONB NOT NULL,
  "valid_from" TIMESTAMPTZ(3) NOT NULL,
  "version" INTEGER NOT NULL,
  "content_hash" TEXT NOT NULL
);
INSERT INTO "migration_recipe_versions" ("id", "outlet_id", "menu_item_id", "snapshot", "valid_from", "version", "content_hash")
SELECT gen_random_uuid(), ranked."outlet_id", ranked."menu_item_id", ranked."recipe_snapshot", ranked."valid_from", ranked."version", ranked."content_hash"
FROM (
  SELECT snapshots.*, row_number() OVER (PARTITION BY snapshots."outlet_id", snapshots."menu_item_id" ORDER BY snapshots."valid_from", snapshots."recipe_snapshot"::TEXT)::INTEGER AS "version"
  FROM (
    SELECT ol."outlet_id", ol."menu_item_id", ol."recipe_snapshot",
           md5(jsonb_build_object('recipe', ol."recipe_snapshot", 'modifiers', ol."modifier_ids")::TEXT) AS "content_hash",
           min(o."created_at") AS "valid_from"
    FROM "order_lines" ol JOIN "orders" o ON o."id" = ol."order_id" AND o."outlet_id" = ol."outlet_id"
    WHERE ol."menu_item_id" IS NOT NULL AND jsonb_typeof(ol."recipe_snapshot") = 'array' AND jsonb_array_length(ol."recipe_snapshot") > 0
    GROUP BY ol."outlet_id", ol."menu_item_id", ol."recipe_snapshot", ol."modifier_ids"
  ) snapshots
) ranked;
INSERT INTO "recipe_versions" ("id", "outlet_id", "menu_item_id", "version", "content_hash", "valid_from", "source")
SELECT "id", "outlet_id", "menu_item_id", "version", "content_hash", "valid_from", 'MIGRATION_ORDER_SNAPSHOT'
FROM "migration_recipe_versions";

CREATE TABLE "recipe_version_components" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "recipe_version_id" UUID NOT NULL,
  "inventory_item_id" UUID,
  "ingredient_code" TEXT,
  "ingredient_name" TEXT NOT NULL,
  "base_unit" "InventoryUnit",
  "modifier_id" TEXT NOT NULL DEFAULT '',
  "modifier_name" TEXT NOT NULL DEFAULT '',
  "modifier_ids" JSONB NOT NULL DEFAULT '[]'::jsonb,
  "replaces_item_id" UUID,
  "quantity_per_menu" DECIMAL(14,3) NOT NULL,
  "unit_cost_snapshot" DECIMAL(14,2),
  CONSTRAINT "recipe_version_components_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "recipe_version_components_id_outlet_id_key" UNIQUE ("id", "outlet_id"),
  CONSTRAINT "recipe_version_components_recipe_version_id_outlet_id_fkey" FOREIGN KEY ("recipe_version_id", "outlet_id") REFERENCES "recipe_versions"("id", "outlet_id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "recipe_version_components_inventory_item_id_outlet_id_fkey" FOREIGN KEY ("inventory_item_id", "outlet_id") REFERENCES "inventory_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "recipe_version_components_quantity_check" CHECK ("quantity_per_menu" > 0)
);
CREATE INDEX "recipe_version_components_outlet_recipe_version_id_idx" ON "recipe_version_components"("outlet_id", "recipe_version_id");
INSERT INTO "recipe_version_components" (
  "id", "outlet_id", "recipe_version_id", "inventory_item_id", "ingredient_code", "ingredient_name", "base_unit", "modifier_ids", "modifier_id", "quantity_per_menu", "unit_cost_snapshot"
)
SELECT gen_random_uuid(), versions."outlet_id", versions."id",
       CASE WHEN component->>'inventoryItemId' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN (component->>'inventoryItemId')::UUID ELSE NULL END,
       NULLIF(component->>'code', ''), COALESCE(NULLIF(component->>'name', ''), 'Unknown historical ingredient'),
       CASE WHEN component->>'baseUnit' IN ('GRAM', 'MILLILITER', 'EACH') THEN (component->>'baseUnit')::"InventoryUnit" ELSE NULL END,
       COALESCE(ol."modifier_ids", '[]'::jsonb), COALESCE(ol."modifier_ids"->>0, ''),
       (component->>'quantity')::DECIMAL(14,3), NULLIF(component->>'unitCostSnapshot', '')::DECIMAL(14,2)
FROM "migration_recipe_versions" versions
JOIN "order_lines" ol ON ol."outlet_id" = versions."outlet_id" AND ol."menu_item_id" = versions."menu_item_id" AND ol."recipe_snapshot" = versions."snapshot" AND md5(jsonb_build_object('recipe', ol."recipe_snapshot", 'modifiers', ol."modifier_ids")::TEXT) = versions."content_hash"
CROSS JOIN LATERAL jsonb_array_elements(versions."snapshot") component
WHERE COALESCE(component->>'quantity', '') ~ '^[0-9]+([.][0-9]+)?$' AND (component->>'quantity')::DECIMAL(14,3) > 0
GROUP BY versions."outlet_id", versions."id", component, ol."modifier_ids";
UPDATE "order_lines" ol SET "recipe_version_id" = versions."id"
FROM "orders" o, "migration_recipe_versions" versions
WHERE ol."order_id" = o."id" AND ol."outlet_id" = o."outlet_id"
  AND ol."outlet_id" = versions."outlet_id" AND ol."menu_item_id" = versions."menu_item_id"
  AND ol."recipe_snapshot" = versions."snapshot"
  AND md5(jsonb_build_object('recipe', ol."recipe_snapshot", 'modifiers', ol."modifier_ids")::TEXT) = versions."content_hash"
  AND o."created_at" >= versions."valid_from"
  AND versions."valid_from" = (
    SELECT max(candidate."valid_from") FROM "migration_recipe_versions" candidate
    WHERE candidate."outlet_id" = ol."outlet_id" AND candidate."menu_item_id" = ol."menu_item_id"
      AND candidate."snapshot" = ol."recipe_snapshot"
      AND candidate."content_hash" = md5(jsonb_build_object('recipe', ol."recipe_snapshot", 'modifiers', ol."modifier_ids")::TEXT)
      AND candidate."valid_from" <= o."created_at"
  );
DROP TABLE "migration_recipe_versions";
ALTER TABLE "order_lines" ADD CONSTRAINT "order_lines_recipe_version_id_outlet_id_fkey" FOREIGN KEY ("recipe_version_id", "outlet_id") REFERENCES "recipe_versions"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- Materialize ingredient snapshots for previously recorded transactions.
CREATE TABLE "transaction_item_components" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "order_line_id" UUID NOT NULL,
  "inventory_item_id" UUID,
  "ingredient_code" TEXT,
  "ingredient_name" TEXT NOT NULL,
  "base_unit" "InventoryUnit",
  "modifier_id" TEXT NOT NULL DEFAULT '',
  "modifier_name" TEXT NOT NULL DEFAULT '',
  "modifier_ids" JSONB NOT NULL DEFAULT '[]'::jsonb,
  "quantity_per_menu" DECIMAL(14,3) NOT NULL,
  "total_quantity" DECIMAL(14,3) NOT NULL,
  "unit_cost_snapshot" DECIMAL(14,2),
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "transaction_item_components_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "transaction_item_components_id_outlet_id_key" UNIQUE ("id", "outlet_id"),
  CONSTRAINT "transaction_item_components_order_line_id_outlet_id_fkey" FOREIGN KEY ("order_line_id", "outlet_id") REFERENCES "order_lines"("id", "outlet_id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "transaction_item_components_inventory_item_id_outlet_id_fkey" FOREIGN KEY ("inventory_item_id", "outlet_id") REFERENCES "inventory_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "transaction_item_components_quantity_check" CHECK ("quantity_per_menu" > 0 AND "total_quantity" > 0)
);
CREATE INDEX "transaction_item_components_outlet_order_line_id_idx" ON "transaction_item_components"("outlet_id", "order_line_id");
INSERT INTO "transaction_item_components" (
  "id", "outlet_id", "order_line_id", "inventory_item_id", "ingredient_code", "ingredient_name", "base_unit", "quantity_per_menu", "total_quantity", "unit_cost_snapshot"
)
SELECT gen_random_uuid(), ol."outlet_id", ol."id",
       CASE WHEN component->>'inventoryItemId' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN (component->>'inventoryItemId')::UUID ELSE NULL END,
       NULLIF(component->>'code', ''), COALESCE(NULLIF(component->>'name', ''), 'Unknown historical ingredient'),
       CASE WHEN component->>'baseUnit' IN ('GRAM', 'MILLILITER', 'EACH') THEN (component->>'baseUnit')::"InventoryUnit" ELSE NULL END,
       (component->>'quantity')::DECIMAL(14,3), (component->>'quantity')::DECIMAL(14,3) * ol."quantity",
       NULLIF(component->>'unitCostSnapshot', '')::DECIMAL(14,2)
FROM "order_lines" ol CROSS JOIN LATERAL jsonb_array_elements(ol."recipe_snapshot") component
WHERE jsonb_typeof(ol."recipe_snapshot") = 'array'
  AND COALESCE(component->>'quantity', '') ~ '^[0-9]+([.][0-9]+)?$'
  AND (component->>'quantity')::DECIMAL(14,3) > 0;

CREATE TABLE "menu_availability_events" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "menu_item_id" UUID NOT NULL,
  "is_available" BOOLEAN NOT NULL,
  "reason" TEXT,
  "starts_at" TIMESTAMPTZ(3) NOT NULL,
  "ends_at" TIMESTAMPTZ(3),
  "created_by_id" UUID,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "menu_availability_events_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "menu_availability_events_id_outlet_id_key" UNIQUE ("id", "outlet_id"),
  CONSTRAINT "menu_availability_events_window_check" CHECK ("ends_at" IS NULL OR "ends_at" > "starts_at"),
  CONSTRAINT "menu_availability_events_menu_item_id_outlet_id_fkey" FOREIGN KEY ("menu_item_id", "outlet_id") REFERENCES "menu_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "menu_availability_events_created_by_id_outlet_id_fkey" FOREIGN KEY ("created_by_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "menu_availability_events_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX "menu_availability_events_outlet_menu_starts_at_idx" ON "menu_availability_events"("outlet_id", "menu_item_id", "starts_at");

CREATE TABLE "holiday_calendar" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "date" DATE NOT NULL,
  "name" TEXT NOT NULL,
  "is_open" BOOLEAN NOT NULL DEFAULT false,
  "notes" TEXT,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "created_by_id" UUID,
  "updated_at" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "holiday_calendar_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "holiday_calendar_outlet_id_date_key" UNIQUE ("outlet_id", "date"),
  CONSTRAINT "holiday_calendar_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "holiday_calendar_created_by_id_outlet_id_fkey" FOREIGN KEY ("created_by_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE
);

CREATE TABLE "operating_expenses" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "occurred_at" TIMESTAMPTZ(3) NOT NULL,
  "category" TEXT NOT NULL,
  "description" TEXT,
  "amount" INTEGER NOT NULL,
  "idempotency_key" TEXT NOT NULL,
  "request_hash" TEXT NOT NULL,
  "created_by_id" UUID,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "operating_expenses_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "operating_expenses_id_outlet_id_key" UNIQUE ("id", "outlet_id"),
  CONSTRAINT "operating_expenses_outlet_id_idempotency_key_key" UNIQUE ("outlet_id", "idempotency_key"),
  CONSTRAINT "operating_expenses_amount_check" CHECK ("amount" > 0),
  CONSTRAINT "operating_expenses_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "operating_expenses_created_by_id_outlet_id_fkey" FOREIGN KEY ("created_by_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX "operating_expenses_outlet_id_occurred_at_idx" ON "operating_expenses"("outlet_id", "occurred_at");

CREATE TABLE "purchase_orders" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "supplier_id" UUID NOT NULL,
  "status" "PurchaseOrderStatus" NOT NULL DEFAULT 'DRAFT',
  "order_number" TEXT,
  "ordered_at" TIMESTAMPTZ(3),
  "expected_at" TIMESTAMPTZ(3),
  "received_at" TIMESTAMPTZ(3),
  "notes" TEXT,
  "idempotency_key" TEXT NOT NULL,
  "request_hash" TEXT NOT NULL,
  "created_by_id" UUID,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "purchase_orders_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "purchase_orders_id_outlet_id_key" UNIQUE ("id", "outlet_id"),
  CONSTRAINT "purchase_orders_outlet_id_idempotency_key_key" UNIQUE ("outlet_id", "idempotency_key"),
  CONSTRAINT "purchase_orders_supplier_id_outlet_id_fkey" FOREIGN KEY ("supplier_id", "outlet_id") REFERENCES "suppliers"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "purchase_orders_created_by_id_outlet_id_fkey" FOREIGN KEY ("created_by_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "purchase_orders_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX "purchase_orders_outlet_id_status_expected_at_idx" ON "purchase_orders"("outlet_id", "status", "expected_at");

CREATE TABLE "purchase_order_items" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "purchase_order_id" UUID NOT NULL,
  "inventory_item_id" UUID NOT NULL,
  "quantity_ordered" DECIMAL(14,3) NOT NULL,
  "quantity_received" DECIMAL(14,3) NOT NULL DEFAULT 0,
  "unit_cost" DECIMAL(14,2) NOT NULL,
  CONSTRAINT "purchase_order_items_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "purchase_order_items_id_outlet_id_key" UNIQUE ("id", "outlet_id"),
  CONSTRAINT "purchase_order_items_purchase_order_id_inventory_item_id_key" UNIQUE ("purchase_order_id", "inventory_item_id"),
  CONSTRAINT "purchase_order_items_purchase_order_id_outlet_id_fkey" FOREIGN KEY ("purchase_order_id", "outlet_id") REFERENCES "purchase_orders"("id", "outlet_id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "purchase_order_items_inventory_item_id_outlet_id_fkey" FOREIGN KEY ("inventory_item_id", "outlet_id") REFERENCES "inventory_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "purchase_order_items_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "purchase_order_items_quantity_check" CHECK ("quantity_ordered" > 0 AND "quantity_received" >= 0 AND "quantity_received" <= "quantity_ordered" AND "unit_cost" >= 0)
);
CREATE INDEX "purchase_order_items_outlet_id_inventory_item_id_idx" ON "purchase_order_items"("outlet_id", "inventory_item_id");

COMMIT;
