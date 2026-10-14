CREATE TYPE "InventoryItemType" AS ENUM ('FOOD', 'PACKAGING', 'UNCATEGORIZED');

ALTER TABLE "inventory_items"
  ADD COLUMN "type" "InventoryItemType" NOT NULL DEFAULT 'UNCATEGORIZED';

ALTER TABLE "menu_modifier_group_options"
  ADD COLUMN "price_adjustment_override" INTEGER;

ALTER TABLE "menu_modifier_group_options"
  ADD CONSTRAINT "menu_modifier_group_options_price_adjustment_override_check"
  CHECK ("price_adjustment_override" IS NULL OR "price_adjustment_override" BETWEEN 0 AND 2147483647);
