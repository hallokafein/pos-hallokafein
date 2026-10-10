CREATE TYPE "DiscountPresetType" AS ENUM ('PERCENT', 'FIXED_AMOUNT');
CREATE TYPE "OrderFinancialEventType" AS ENUM ('VOID', 'REFUND');

ALTER TABLE "orders"
  ADD COLUMN "discount_preset_id" UUID,
  ADD COLUMN "discount_snapshot" JSONB,
  ADD COLUMN "server_received_at" TIMESTAMPTZ(3);

ALTER TABLE "order_lines"
  ADD COLUMN "category_snapshot" TEXT,
  ADD COLUMN "hpp_snapshot" INTEGER;

CREATE TABLE "discount_presets" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "name" TEXT NOT NULL,
  "type" "DiscountPresetType" NOT NULL,
  "value" INTEGER NOT NULL,
  "starts_at" TIMESTAMPTZ(3) NOT NULL,
  "ends_at" TIMESTAMPTZ(3) NOT NULL,
  "is_active" BOOLEAN NOT NULL DEFAULT TRUE,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "discount_presets_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "discount_presets_window_check" CHECK ("starts_at" < "ends_at"),
  CONSTRAINT "discount_presets_value_check" CHECK (
    ("type" = 'PERCENT' AND "value" BETWEEN 1 AND 100) OR
    ("type" = 'FIXED_AMOUNT' AND "value" BETWEEN 0 AND 2147483647)
  )
);

CREATE TABLE "order_financial_events" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "order_id" UUID NOT NULL,
  "actor_user_id" UUID,
  "source_actor_user_id" UUID,
  "type" "OrderFinancialEventType" NOT NULL,
  "amount" INTEGER NOT NULL,
  "currency" CHAR(3) NOT NULL DEFAULT 'IDR',
  "reason" TEXT NOT NULL,
  "payment_method" "PaymentMethod",
  "idempotency_key" TEXT NOT NULL,
  "allocations" JSONB NOT NULL DEFAULT '[]'::jsonb,
  "occurred_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "order_financial_events_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "order_financial_events_amount_check" CHECK ("amount" >= 0),
  CONSTRAINT "order_financial_events_reason_check" CHECK (length(btrim("reason")) BETWEEN 3 AND 500)
);

CREATE UNIQUE INDEX "discount_presets_id_outlet_id_key"
  ON "discount_presets"("id", "outlet_id");
CREATE INDEX "discount_presets_outlet_id_is_active_starts_at_ends_at_idx"
  ON "discount_presets"("outlet_id", "is_active", "starts_at", "ends_at");
CREATE INDEX "orders_outlet_id_server_received_at_idx"
  ON "orders"("outlet_id", "server_received_at");
CREATE UNIQUE INDEX "order_financial_events_id_outlet_id_key"
  ON "order_financial_events"("id", "outlet_id");
CREATE UNIQUE INDEX "order_financial_events_outlet_id_idempotency_key_key"
  ON "order_financial_events"("outlet_id", "idempotency_key");
CREATE INDEX "order_financial_events_outlet_id_order_id_occurred_at_idx"
  ON "order_financial_events"("outlet_id", "order_id", "occurred_at");
CREATE UNIQUE INDEX "order_financial_events_one_void_per_order_key"
  ON "order_financial_events"("outlet_id", "order_id") WHERE "type" = 'VOID';

ALTER TABLE "discount_presets"
  ADD CONSTRAINT "discount_presets_outlet_id_fkey"
    FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "orders"
  ADD CONSTRAINT "orders_discount_preset_id_outlet_id_fkey"
    FOREIGN KEY ("discount_preset_id", "outlet_id") REFERENCES "discount_presets"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "order_financial_events"
  ADD CONSTRAINT "order_financial_events_outlet_id_fkey"
    FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT "order_financial_events_order_id_outlet_id_fkey"
    FOREIGN KEY ("order_id", "outlet_id") REFERENCES "orders"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT "order_financial_events_actor_user_id_outlet_id_fkey"
    FOREIGN KEY ("actor_user_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE;
