CREATE TYPE "InventoryReservationStatus" AS ENUM ('ACTIVE', 'CONSUMED', 'RELEASED');

ALTER TABLE "inventory_items"
  ADD COLUMN "reserved_quantity" DECIMAL(14,3) NOT NULL DEFAULT 0,
  ADD CONSTRAINT "inventory_items_reserved_quantity_check" CHECK ("reserved_quantity" >= 0 AND "reserved_quantity" <= "on_hand");

CREATE TABLE "inventory_reservations" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "order_line_id" UUID NOT NULL,
  "inventory_item_id" UUID NOT NULL,
  "quantity" DECIMAL(14,3) NOT NULL,
  "status" "InventoryReservationStatus" NOT NULL DEFAULT 'ACTIVE',
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "inventory_reservations_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "inventory_reservations_quantity_check" CHECK ("quantity" > 0),
  CONSTRAINT "inventory_reservations_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "inventory_reservations_order_line_id_outlet_id_fkey" FOREIGN KEY ("order_line_id", "outlet_id") REFERENCES "order_lines"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "inventory_reservations_inventory_item_id_outlet_id_fkey" FOREIGN KEY ("inventory_item_id", "outlet_id") REFERENCES "inventory_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "inventory_reservations_outlet_line_item_key" UNIQUE ("outlet_id", "order_line_id", "inventory_item_id")
);

CREATE INDEX "inventory_reservations_outlet_item_status_idx"
  ON "inventory_reservations"("outlet_id", "inventory_item_id", "status");
CREATE INDEX "inventory_reservations_outlet_line_status_idx"
  ON "inventory_reservations"("outlet_id", "order_line_id", "status");
