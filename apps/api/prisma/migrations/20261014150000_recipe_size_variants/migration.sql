CREATE TABLE "recipe_size_variants" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "recipe_id" UUID NOT NULL,
  "menu_item_id" UUID NOT NULL,
  "name" VARCHAR(80) NOT NULL,
  "sort_order" INTEGER NOT NULL DEFAULT 0,
  "is_active" BOOLEAN NOT NULL DEFAULT TRUE,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "recipe_size_variants_pkey" PRIMARY KEY ("id")
);
CREATE TABLE "recipe_size_variant_lines" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "variant_id" UUID NOT NULL,
  "inventory_item_id" UUID NOT NULL,
  "quantity" DECIMAL(14,3) NOT NULL,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "recipe_size_variant_lines_pkey" PRIMARY KEY ("id")
);
CREATE UNIQUE INDEX "recipe_size_variants_id_outlet_id_key"
  ON "recipe_size_variants"("id", "outlet_id");
CREATE UNIQUE INDEX "recipe_size_variants_outlet_menu_name_key"
  ON "recipe_size_variants"("outlet_id", "menu_item_id", "name");
CREATE INDEX "recipe_size_variants_outlet_recipe_sort_idx"
  ON "recipe_size_variants"("outlet_id", "recipe_id", "sort_order");
CREATE UNIQUE INDEX "recipe_size_variant_lines_outlet_variant_item_key"
  ON "recipe_size_variant_lines"("outlet_id", "variant_id", "inventory_item_id");
CREATE INDEX "recipe_size_variant_lines_outlet_inventory_item_idx"
  ON "recipe_size_variant_lines"("outlet_id", "inventory_item_id");
ALTER TABLE "recipe_size_variants"
  ADD CONSTRAINT "recipe_size_variants_recipe_outlet_fkey"
  FOREIGN KEY ("recipe_id", "outlet_id") REFERENCES "inventory_recipes"("id", "outlet_id")
  ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "recipe_size_variants"
  ADD CONSTRAINT "recipe_size_variants_menu_outlet_fkey"
  FOREIGN KEY ("menu_item_id", "outlet_id") REFERENCES "menu_items"("id", "outlet_id")
  ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "recipe_size_variants"
  ADD CONSTRAINT "recipe_size_variants_outlet_fkey"
  FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id")
  ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "recipe_size_variant_lines"
  ADD CONSTRAINT "recipe_size_variant_lines_variant_outlet_fkey"
  FOREIGN KEY ("variant_id", "outlet_id") REFERENCES "recipe_size_variants"("id", "outlet_id")
  ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "recipe_size_variant_lines"
  ADD CONSTRAINT "recipe_size_variant_lines_inventory_outlet_fkey"
  FOREIGN KEY ("inventory_item_id", "outlet_id") REFERENCES "inventory_items"("id", "outlet_id")
  ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "recipe_size_variant_lines"
  ADD CONSTRAINT "recipe_size_variant_lines_outlet_fkey"
  FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id")
  ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "recipe_size_variant_lines"
  ADD CONSTRAINT "recipe_size_variant_lines_quantity_check"
  CHECK ("quantity" > 0);
ALTER TABLE "order_lines" ADD COLUMN "size_variant_id" UUID;
