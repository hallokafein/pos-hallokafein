CREATE TABLE "inventory_recipes" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "name" TEXT NOT NULL,
  "menu_item_id" UUID,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "inventory_recipes_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "inventory_recipes_id_outlet_id_key" UNIQUE ("id", "outlet_id"),
  CONSTRAINT "inventory_recipes_outlet_id_menu_item_id_key" UNIQUE ("outlet_id", "menu_item_id"),
  CONSTRAINT "inventory_recipes_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "inventory_recipes_menu_item_id_outlet_id_fkey" FOREIGN KEY ("menu_item_id", "outlet_id") REFERENCES "menu_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX "inventory_recipes_outlet_id_name_idx" ON "inventory_recipes"("outlet_id", "name");

INSERT INTO "inventory_recipes" ("id", "outlet_id", "name", "menu_item_id", "updated_at")
SELECT gen_random_uuid(), menu."outlet_id", menu."name", menu."id", CURRENT_TIMESTAMP
FROM "menu_items" AS menu
WHERE menu."inventory_tracked" = true
   OR EXISTS (SELECT 1 FROM "recipe_lines" AS line WHERE line."menu_item_id" = menu."id");

ALTER TABLE "recipe_lines" ADD COLUMN "recipe_id" UUID;
UPDATE "recipe_lines" AS line
SET "recipe_id" = recipe."id"
FROM "inventory_recipes" AS recipe
WHERE recipe."menu_item_id" = line."menu_item_id";
ALTER TABLE "recipe_lines" ALTER COLUMN "recipe_id" SET NOT NULL;
ALTER TABLE "recipe_lines" ALTER COLUMN "menu_item_id" DROP NOT NULL;
ALTER TABLE "recipe_lines"
  ADD CONSTRAINT "recipe_lines_recipe_id_outlet_id_fkey"
    FOREIGN KEY ("recipe_id", "outlet_id") REFERENCES "inventory_recipes"("id", "outlet_id") ON DELETE CASCADE ON UPDATE CASCADE;
CREATE UNIQUE INDEX "recipe_lines_outlet_recipe_inventory_modifier_key"
  ON "recipe_lines"("outlet_id", "recipe_id", "inventory_item_id", "modifier_id");
CREATE INDEX "recipe_lines_outlet_id_recipe_id_idx"
  ON "recipe_lines"("outlet_id", "recipe_id");
