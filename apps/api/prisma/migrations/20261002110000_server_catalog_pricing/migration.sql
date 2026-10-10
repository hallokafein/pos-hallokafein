ALTER TABLE "menu_items"
  ADD COLUMN "category" TEXT NOT NULL DEFAULT 'Menu',
  ADD COLUMN "description" TEXT NOT NULL DEFAULT '',
  ADD COLUMN "modifier_groups" JSONB NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN "accent" INTEGER NOT NULL DEFAULT 12027994,
  ADD COLUMN "target_margin_percent" INTEGER NOT NULL DEFAULT 60;

ALTER TABLE "order_lines"
  ADD COLUMN "modifier_ids" JSONB NOT NULL DEFAULT '[]'::jsonb;
