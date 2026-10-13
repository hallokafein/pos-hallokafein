CREATE TYPE "StocktakeStatus" AS ENUM ('DRAFT', 'APPROVED', 'SUPERSEDED');
CREATE TYPE "StocktakeKind" AS ENUM ('BASELINE', 'MONTHLY');
CREATE TYPE "StocktakeEventType" AS ENUM ('CREATED', 'COUNT_UPDATED', 'APPROVED', 'REOPENED', 'SUPERSEDED');

CREATE TABLE "monthly_stocktakes" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "period_key" VARCHAR(7) NOT NULL,
  "kind" "StocktakeKind" NOT NULL,
  "revision" INTEGER NOT NULL DEFAULT 1,
  "status" "StocktakeStatus" NOT NULL DEFAULT 'DRAFT',
  "timezone_snapshot" TEXT NOT NULL,
  "cutoff_at" TIMESTAMPTZ(3) NOT NULL,
  "previous_stocktake_id" UUID,
  "created_by_id" UUID NOT NULL,
  "approved_by_id" UUID,
  "approved_at" TIMESTAMPTZ(3),
  "reopened_reason" TEXT,
  "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMPTZ(3) NOT NULL,
  CONSTRAINT "monthly_stocktakes_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "monthly_stocktakes_id_outlet_id_key" UNIQUE ("id", "outlet_id"),
  CONSTRAINT "monthly_stocktakes_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "monthly_stocktakes_previous_stocktake_fkey" FOREIGN KEY ("previous_stocktake_id", "outlet_id") REFERENCES "monthly_stocktakes"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "monthly_stocktakes_created_by_fkey" FOREIGN KEY ("created_by_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "monthly_stocktakes_approved_by_fkey" FOREIGN KEY ("approved_by_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE UNIQUE INDEX "monthly_stocktakes_outlet_id_period_key_revision_key" ON "monthly_stocktakes"("outlet_id", "period_key", "revision");
CREATE INDEX "monthly_stocktakes_outlet_id_kind_status_cutoff_at_idx" ON "monthly_stocktakes"("outlet_id", "kind", "status", "cutoff_at");

CREATE TABLE "monthly_stocktake_lines" (
  "outlet_id" UUID NOT NULL,
  "stocktake_id" UUID NOT NULL,
  "inventory_item_id" UUID NOT NULL,
  "item_code_snapshot" TEXT NOT NULL,
  "item_name_snapshot" TEXT NOT NULL,
  "category_snapshot" TEXT,
  "base_unit_snapshot" "InventoryUnit" NOT NULL,
  "book_quantity" DECIMAL(14,3) NOT NULL,
  "unit_cost_snapshot" DECIMAL(14,2) NOT NULL,
  "book_value" DECIMAL(14,2) NOT NULL,
  "cost_known_snapshot" BOOLEAN NOT NULL DEFAULT false,
  "physical_quantity" DECIMAL(14,3),
  "counted_at" TIMESTAMPTZ(3),
  "counted_by_id" UUID,
  "note" TEXT,
  "count_at_cutoff" DECIMAL(14,3),
  "closing_value" DECIMAL(14,2),
  CONSTRAINT "monthly_stocktake_lines_pkey" PRIMARY KEY ("outlet_id", "stocktake_id", "inventory_item_id"),
  CONSTRAINT "monthly_stocktake_lines_stocktake_fkey" FOREIGN KEY ("stocktake_id", "outlet_id") REFERENCES "monthly_stocktakes"("id", "outlet_id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "monthly_stocktake_lines_inventory_item_fkey" FOREIGN KEY ("inventory_item_id", "outlet_id") REFERENCES "inventory_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "monthly_stocktake_lines_counted_by_fkey" FOREIGN KEY ("counted_by_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX "monthly_stocktake_lines_outlet_id_inventory_item_id_stocktake_id_idx" ON "monthly_stocktake_lines"("outlet_id", "inventory_item_id", "stocktake_id");

CREATE TABLE "monthly_stocktake_events" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "stocktake_id" UUID NOT NULL,
  "actor_id" UUID,
  "type" "StocktakeEventType" NOT NULL,
  "reason" TEXT,
  "details" JSONB NOT NULL DEFAULT '{}',
  "occurred_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "monthly_stocktake_events_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "monthly_stocktake_events_stocktake_fkey" FOREIGN KEY ("stocktake_id", "outlet_id") REFERENCES "monthly_stocktakes"("id", "outlet_id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "monthly_stocktake_events_actor_fkey" FOREIGN KEY ("actor_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX "monthly_stocktake_events_outlet_id_stocktake_id_occurred_at_idx" ON "monthly_stocktake_events"("outlet_id", "stocktake_id", "occurred_at");
