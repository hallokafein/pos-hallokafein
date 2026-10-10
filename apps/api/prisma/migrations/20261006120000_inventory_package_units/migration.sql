ALTER TABLE "inventory_items"
  ADD COLUMN "package_label" TEXT,
  ADD COLUMN "package_quantity" DECIMAL(14,3);

ALTER TABLE "inventory_items"
  ADD CONSTRAINT "inventory_items_package_quantity_positive_check"
  CHECK ("package_quantity" IS NULL OR "package_quantity" > 0);
