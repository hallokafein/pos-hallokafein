CREATE TYPE "InventoryItemType" AS ENUM ('FOOD', 'PACKAGING', 'UNCATEGORIZED');

ALTER TABLE "inventory_items"
  ADD COLUMN "type" "InventoryItemType" NOT NULL DEFAULT 'UNCATEGORIZED';

ALTER TABLE "menu_modifier_group_options"
  ADD COLUMN "price_adjustment_override" INTEGER;

ALTER TABLE "menu_modifier_group_options"
  ADD CONSTRAINT "menu_modifier_group_options_price_adjustment_override_check"
  CHECK ("price_adjustment_override" IS NULL OR "price_adjustment_override" BETWEEN 0 AND 2147483647);

ALTER TABLE "modifier_options"
  ADD COLUMN "inventory_item_id" UUID;

ALTER TABLE "modifier_options"
  ADD CONSTRAINT "modifier_options_inventory_item_outlet_fkey"
  FOREIGN KEY ("inventory_item_id", "outlet_id")
  REFERENCES "inventory_items"("id", "outlet_id")
  ON DELETE RESTRICT ON UPDATE CASCADE;

CREATE INDEX "modifier_options_outlet_inventory_item_idx"
  ON "modifier_options"("outlet_id", "inventory_item_id");
