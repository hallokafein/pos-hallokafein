-- AlterTable
ALTER TABLE "recipe_size_variant_lines" ALTER COLUMN "inventory_item_id" DROP NOT NULL;
ALTER TABLE "recipe_size_variant_lines" ADD COLUMN "component_recipe_id" UUID;

-- CreateIndex
CREATE UNIQUE INDEX "recipe_size_variant_lines_outlet_variant_component_key"
  ON "recipe_size_variant_lines"("outlet_id", "variant_id", "component_recipe_id");
CREATE INDEX "recipe_size_variant_lines_outlet_component_recipe_idx"
  ON "recipe_size_variant_lines"("outlet_id", "component_recipe_id");

-- AddForeignKey
ALTER TABLE "recipe_size_variant_lines"
  ADD CONSTRAINT "recipe_size_variant_lines_component_recipe_outlet_fkey"
  FOREIGN KEY ("component_recipe_id", "outlet_id") REFERENCES "inventory_recipes"("id", "outlet_id")
  ON DELETE RESTRICT ON UPDATE CASCADE;

-- Exactly one source per line
ALTER TABLE "recipe_size_variant_lines"
  ADD CONSTRAINT "recipe_size_variant_lines_one_source_check"
  CHECK (("inventory_item_id" IS NULL) <> ("component_recipe_id" IS NULL));
