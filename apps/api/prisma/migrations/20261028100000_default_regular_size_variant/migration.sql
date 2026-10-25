-- Add a default "Reguler" size variant to existing menu recipes that do not have one yet.
-- Lines are copied from the recipe's base ingredients and sub-recipes.

INSERT INTO "recipe_size_variants" (
  "id", "outlet_id", "recipe_id", "menu_item_id", "name",
  "price_adjustment", "manual_hpp", "sort_order", "is_active", "created_at", "updated_at"
)
SELECT
  gen_random_uuid(), r."outlet_id", r."id", r."menu_item_id", 'Reguler',
  0, NULL, 0, true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM "inventory_recipes" r
WHERE r."menu_item_id" IS NOT NULL
  AND NOT EXISTS (
    SELECT 1 FROM "recipe_size_variants" v
    WHERE v."outlet_id" = r."outlet_id"
      AND v."menu_item_id" = r."menu_item_id"
      AND v."name" = 'Reguler'
  )
  AND (
    EXISTS (SELECT 1 FROM "recipe_lines" l WHERE l."recipe_id" = r."id" AND l."modifier_id" = '')
    OR EXISTS (SELECT 1 FROM "recipe_components" c WHERE c."recipe_id" = r."id")
  );

-- Copy base lines into variants that have no lines yet (the ones created above).
-- The NOT EXISTS check sees the table as it was before this statement, so
-- variants that already had lines are left untouched.
INSERT INTO "recipe_size_variant_lines" (
  "id", "outlet_id", "variant_id", "inventory_item_id", "component_recipe_id", "quantity", "created_at"
)
SELECT gen_random_uuid(), v."outlet_id", v."id", src."inventory_item_id", src."component_recipe_id", src."quantity", CURRENT_TIMESTAMP
FROM "recipe_size_variants" v
JOIN (
  SELECT l."recipe_id", l."outlet_id", l."inventory_item_id", NULL::uuid AS "component_recipe_id", l."quantity"
  FROM "recipe_lines" l
  WHERE l."modifier_id" = ''
  UNION ALL
  SELECT c."recipe_id", c."outlet_id", NULL::uuid, c."component_recipe_id", c."quantity"
  FROM "recipe_components" c
) src ON src."recipe_id" = v."recipe_id" AND src."outlet_id" = v."outlet_id"
WHERE v."name" = 'Reguler'
  AND NOT EXISTS (SELECT 1 FROM "recipe_size_variant_lines" x WHERE x."variant_id" = v."id");
