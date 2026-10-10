CREATE TABLE "recipe_components" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "recipe_id" UUID NOT NULL,
  "component_recipe_id" UUID NOT NULL,
  "quantity" DECIMAL(14,3) NOT NULL,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "recipe_components_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "recipe_components_id_outlet_id_key" UNIQUE ("id", "outlet_id"),
  CONSTRAINT "recipe_components_outlet_recipe_component_key" UNIQUE ("outlet_id", "recipe_id", "component_recipe_id"),
  CONSTRAINT "recipe_components_quantity_positive_check" CHECK ("quantity" > 0),
  CONSTRAINT "recipe_components_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "recipe_components_recipe_id_outlet_id_fkey" FOREIGN KEY ("recipe_id", "outlet_id") REFERENCES "inventory_recipes"("id", "outlet_id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "recipe_components_component_recipe_id_outlet_id_fkey" FOREIGN KEY ("component_recipe_id", "outlet_id") REFERENCES "inventory_recipes"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX "recipe_components_outlet_recipe_id_idx" ON "recipe_components"("outlet_id", "recipe_id");
CREATE INDEX "recipe_components_outlet_component_recipe_id_idx" ON "recipe_components"("outlet_id", "component_recipe_id");
