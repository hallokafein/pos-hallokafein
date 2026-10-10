CREATE TABLE "discount_preset_menus" (
  "outlet_id" UUID NOT NULL,
  "discount_preset_id" UUID NOT NULL,
  "menu_item_id" UUID NOT NULL,
  CONSTRAINT "discount_preset_menus_pkey" PRIMARY KEY ("outlet_id", "discount_preset_id", "menu_item_id"),
  CONSTRAINT "discount_preset_menus_discount_preset_id_outlet_id_fkey"
    FOREIGN KEY ("discount_preset_id", "outlet_id") REFERENCES "discount_presets"("id", "outlet_id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "discount_preset_menus_menu_item_id_outlet_id_fkey"
    FOREIGN KEY ("menu_item_id", "outlet_id") REFERENCES "menu_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE
);

CREATE INDEX "discount_preset_menus_outlet_id_menu_item_id_idx"
  ON "discount_preset_menus"("outlet_id", "menu_item_id");

ALTER TABLE "order_lines"
  ADD COLUMN "discount_amount" INTEGER,
  ADD CONSTRAINT "order_lines_discount_amount_check"
    CHECK ("discount_amount" IS NULL OR ("discount_amount" >= 0 AND "discount_amount" <= "total"));
