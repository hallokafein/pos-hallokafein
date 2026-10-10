CREATE TABLE "modifier_groups" (
  "id" TEXT NOT NULL,
  "outlet_id" UUID NOT NULL,
  "code" TEXT NOT NULL,
  "title" TEXT NOT NULL,
  "is_active" BOOLEAN NOT NULL DEFAULT true,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "modifier_groups_pkey" PRIMARY KEY ("id", "outlet_id"),
  CONSTRAINT "modifier_groups_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE UNIQUE INDEX "modifier_groups_outlet_id_code_key" ON "modifier_groups"("outlet_id", "code");
CREATE INDEX "modifier_groups_outlet_id_is_active_title_idx" ON "modifier_groups"("outlet_id", "is_active", "title");

CREATE TABLE "modifier_options" (
  "id" TEXT NOT NULL,
  "outlet_id" UUID NOT NULL,
  "code" TEXT NOT NULL,
  "group_id" TEXT NOT NULL,
  "name" TEXT NOT NULL,
  "price_adjustment" INTEGER NOT NULL DEFAULT 0,
  "is_active" BOOLEAN NOT NULL DEFAULT true,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "modifier_options_pkey" PRIMARY KEY ("id", "outlet_id"),
  CONSTRAINT "modifier_options_id_outlet_group_key" UNIQUE ("id", "outlet_id", "group_id"),
  CONSTRAINT "modifier_options_price_adjustment_check" CHECK ("price_adjustment" BETWEEN 0 AND 2147483647),
  CONSTRAINT "modifier_options_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "modifier_options_group_id_outlet_id_fkey" FOREIGN KEY ("group_id", "outlet_id") REFERENCES "modifier_groups"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE UNIQUE INDEX "modifier_options_outlet_id_group_id_code_key" ON "modifier_options"("outlet_id", "group_id", "code");
CREATE UNIQUE INDEX "modifier_options_outlet_id_group_id_name_key" ON "modifier_options"("outlet_id", "group_id", "name");
CREATE INDEX "modifier_options_outlet_id_group_id_is_active_idx" ON "modifier_options"("outlet_id", "group_id", "is_active");

CREATE TABLE "menu_modifier_groups" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "menu_item_id" UUID NOT NULL,
  "group_id" TEXT NOT NULL,
  "required" BOOLEAN NOT NULL DEFAULT false,
  "min_selections" INTEGER NOT NULL DEFAULT 0,
  "max_selections" INTEGER NOT NULL DEFAULT 1,
  "sort_order" INTEGER NOT NULL DEFAULT 0,
  "is_active" BOOLEAN NOT NULL DEFAULT true,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "menu_modifier_groups_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "menu_modifier_groups_selection_check" CHECK ("min_selections" >= 0 AND "max_selections" >= "min_selections" AND "max_selections" <= 20),
  CONSTRAINT "menu_modifier_groups_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "menu_modifier_groups_menu_item_id_outlet_id_fkey" FOREIGN KEY ("menu_item_id", "outlet_id") REFERENCES "menu_items"("id", "outlet_id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "menu_modifier_groups_group_id_outlet_id_fkey" FOREIGN KEY ("group_id", "outlet_id") REFERENCES "modifier_groups"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "menu_modifier_groups_id_outlet_id_key" UNIQUE ("id", "outlet_id"),
  CONSTRAINT "menu_modifier_groups_id_outlet_group_key" UNIQUE ("id", "outlet_id", "group_id"),
  CONSTRAINT "menu_modifier_groups_outlet_menu_group_key" UNIQUE ("outlet_id", "menu_item_id", "group_id")
);
CREATE INDEX "menu_modifier_groups_outlet_menu_active_order_idx" ON "menu_modifier_groups"("outlet_id", "menu_item_id", "is_active", "sort_order");

CREATE TABLE "menu_modifier_group_options" (
  "outlet_id" UUID NOT NULL,
  "menu_group_id" UUID NOT NULL,
  "modifier_id" TEXT NOT NULL,
  "group_id" TEXT NOT NULL,
  "is_active" BOOLEAN NOT NULL DEFAULT true,
  "sort_order" INTEGER NOT NULL DEFAULT 0,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "menu_modifier_group_options_pkey" PRIMARY KEY ("outlet_id", "menu_group_id", "modifier_id"),
  CONSTRAINT "menu_modifier_group_options_outlet_menu_group_fkey" FOREIGN KEY ("menu_group_id", "outlet_id") REFERENCES "menu_modifier_groups"("id", "outlet_id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "menu_modifier_group_options_modifier_fkey" FOREIGN KEY ("modifier_id", "outlet_id", "group_id") REFERENCES "modifier_options"("id", "outlet_id", "group_id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "menu_modifier_group_options_menu_group_matches_option_group_fkey" FOREIGN KEY ("menu_group_id", "outlet_id", "group_id") REFERENCES "menu_modifier_groups"("id", "outlet_id", "group_id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "menu_modifier_group_options_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE
);

ALTER TABLE "recipe_lines" ADD COLUMN "replaces_inventory_item_id" UUID;
ALTER TABLE "recipe_lines" ADD CONSTRAINT "recipe_lines_replaces_inventory_item_id_outlet_id_fkey"
  FOREIGN KEY ("replaces_inventory_item_id", "outlet_id") REFERENCES "inventory_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- Preserve existing option IDs because recipes and order lines refer to them.
INSERT INTO "modifier_groups" ("id", "outlet_id", "code", "title", "created_at", "updated_at")
SELECT DISTINCT ON (m."outlet_id", g."id")
  g."id", m."outlet_id", g."id", g."title", CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM "menu_items" m
CROSS JOIN LATERAL jsonb_to_recordset(CASE WHEN jsonb_typeof(m."modifier_groups") = 'array' THEN m."modifier_groups" ELSE '[]'::jsonb END)
  AS g("id" TEXT, "title" TEXT, "required" BOOLEAN, "maxSelections" INTEGER, "options" JSONB)
WHERE COALESCE(g."id", '') <> ''
ORDER BY m."outlet_id", g."id", m."code";

INSERT INTO "modifier_options" ("id", "outlet_id", "code", "group_id", "name", "price_adjustment", "created_at", "updated_at")
SELECT DISTINCT ON (m."outlet_id", g."id", o."id")
  o."id", m."outlet_id", o."id", g."id", o."name", COALESCE(o."priceAdjustment", 0), CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM "menu_items" m
CROSS JOIN LATERAL jsonb_to_recordset(CASE WHEN jsonb_typeof(m."modifier_groups") = 'array' THEN m."modifier_groups" ELSE '[]'::jsonb END)
  AS g("id" TEXT, "title" TEXT, "required" BOOLEAN, "maxSelections" INTEGER, "options" JSONB)
CROSS JOIN LATERAL jsonb_to_recordset(CASE WHEN jsonb_typeof(g."options") = 'array' THEN g."options" ELSE '[]'::jsonb END)
  AS o("id" TEXT, "name" TEXT, "priceAdjustment" INTEGER)
WHERE COALESCE(g."id", '') <> '' AND COALESCE(o."id", '') <> ''
ORDER BY m."outlet_id", g."id", o."id", m."code";

INSERT INTO "menu_modifier_groups" ("id", "outlet_id", "menu_item_id", "group_id", "required", "min_selections", "max_selections", "sort_order", "created_at", "updated_at")
SELECT gen_random_uuid(), m."outlet_id", m."id", g."value"->>'id', COALESCE((g."value"->>'required')::BOOLEAN, false), CASE WHEN COALESCE((g."value"->>'required')::BOOLEAN, false) THEN 1 ELSE 0 END, COALESCE((g."value"->>'maxSelections')::INTEGER, 1), (g.ordinality - 1)::INTEGER, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM "menu_items" m
CROSS JOIN LATERAL jsonb_array_elements(
  CASE
    WHEN jsonb_typeof(m."modifier_groups") = 'array' THEN m."modifier_groups"
    ELSE '[]'::jsonb
  END
) WITH ORDINALITY AS g("value", ordinality)
WHERE EXISTS (
  SELECT 1
  FROM "modifier_groups" mg
  WHERE mg."id" = (g."value"->>'id')
    AND mg."outlet_id" = m."outlet_id"
)
ON CONFLICT ("outlet_id", "menu_item_id", "group_id") DO NOTHING;

INSERT INTO "menu_modifier_group_options" ("outlet_id", "menu_group_id", "modifier_id", "group_id", "sort_order")
SELECT m."outlet_id", mmg."id", o."value"->>'id', g."value"->>'id', (o.ordinality - 1)::INTEGER
FROM "menu_items" m
CROSS JOIN LATERAL jsonb_array_elements(
  CASE
    WHEN jsonb_typeof(m."modifier_groups") = 'array' THEN m."modifier_groups"
    ELSE '[]'::jsonb
  END
) AS g("value")
JOIN "menu_modifier_groups" mmg ON mmg."outlet_id" = m."outlet_id" AND mmg."menu_item_id" = m."id" AND mmg."group_id" = (g."value"->>'id')
CROSS JOIN LATERAL jsonb_array_elements(
  CASE
    WHEN jsonb_typeof(g."value"->'options') = 'array' THEN g."value"->'options'
    ELSE '[]'::jsonb
  END
) WITH ORDINALITY AS o("value", ordinality)
JOIN "modifier_options" mo ON mo."outlet_id" = m."outlet_id" AND mo."group_id" = (g."value"->>'id') AND mo."id" = (o."value"->>'id')
ON CONFLICT DO NOTHING;
