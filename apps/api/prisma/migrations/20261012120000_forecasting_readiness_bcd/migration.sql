BEGIN;

CREATE EXTENSION IF NOT EXISTS btree_gist;
CREATE TYPE "MenuAvailabilitySource" AS ENUM ('UNKNOWN', 'MANUAL', 'STOCK_OUT');
ALTER TABLE "menu_availability_events"
  ADD COLUMN "source" "MenuAvailabilitySource" NOT NULL DEFAULT 'UNKNOWN';
ALTER TABLE "menu_items"
  ADD COLUMN "recipe_known" BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN "recipe_unknown_since" TIMESTAMPTZ(3);
ALTER TABLE "order_lines"
  ADD COLUMN "recipe_snapshot_known" BOOLEAN NOT NULL DEFAULT FALSE;
UPDATE "order_lines"
SET "recipe_snapshot_known" = jsonb_typeof("recipe_snapshot") = 'array' AND jsonb_array_length("recipe_snapshot") > 0;

-- Historical availability before this migration cannot be inferred. Record only the
-- catalog state observed at migration time, with UNKNOWN source, and leave prior history unknown.
WITH at_time AS (SELECT clock_timestamp()::TIMESTAMPTZ(3) AS value)
INSERT INTO "menu_availability_events" (
  "id", "outlet_id", "menu_item_id", "is_available", "reason", "source", "starts_at"
)
SELECT gen_random_uuid(), menu."outlet_id", menu."id", menu."status" = 'ACTIVE',
       'State observed at migration; prior availability history unknown', 'UNKNOWN', at_time.value
FROM "menu_items" menu CROSS JOIN at_time;
UPDATE "menu_items" menu
SET "recipe_known" = EXISTS (
      SELECT 1 FROM "inventory_recipes" recipe
      WHERE recipe."outlet_id" = menu."outlet_id" AND recipe."menu_item_id" = menu."id"
    ),
    "recipe_unknown_since" = CASE WHEN EXISTS (
      SELECT 1 FROM "inventory_recipes" recipe
      WHERE recipe."outlet_id" = menu."outlet_id" AND recipe."menu_item_id" = menu."id"
    ) THEN NULL ELSE clock_timestamp() END;

-- Adjacent half-open periods are allowed; overlapping periods are rejected for all write paths.
ALTER TABLE "menu_availability_events"
  ADD CONSTRAINT "menu_availability_events_no_overlap"
  EXCLUDE USING gist (
    "outlet_id" WITH =,
    "menu_item_id" WITH =,
    tstzrange("starts_at", COALESCE("ends_at", 'infinity'::timestamptz), '[)') WITH &&
  );

-- The recipe payload is immutable once referenced by an order. Closing validity is metadata,
-- so it may transition once from open to closed; content, identity and provenance may not change.
CREATE FUNCTION prevent_inventory_base_unit_rewrite() RETURNS trigger AS $$
BEGIN
  IF NEW."base_unit" IS DISTINCT FROM OLD."base_unit" AND (
    EXISTS (SELECT 1 FROM "stock_movements" WHERE "outlet_id" = OLD."outlet_id" AND "inventory_item_id" = OLD."id") OR
    EXISTS (SELECT 1 FROM "recipe_lines" WHERE "outlet_id" = OLD."outlet_id" AND "inventory_item_id" = OLD."id") OR
    EXISTS (SELECT 1 FROM "recipe_version_components" WHERE "outlet_id" = OLD."outlet_id" AND "inventory_item_id" = OLD."id") OR
    EXISTS (SELECT 1 FROM "transaction_item_components" WHERE "outlet_id" = OLD."outlet_id" AND "inventory_item_id" = OLD."id")
  ) THEN
    RAISE EXCEPTION 'Inventory base unit is immutable after recorded use' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;
CREATE TRIGGER "inventory_base_unit_immutable_after_use"
BEFORE UPDATE OF "base_unit" ON "inventory_items"
FOR EACH ROW EXECUTE FUNCTION prevent_inventory_base_unit_rewrite();

CREATE FUNCTION prevent_referenced_recipe_version_rewrite() RETURNS trigger AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM "order_lines" WHERE "recipe_version_id" = OLD."id") THEN
    IF TG_OP = 'DELETE' THEN
      RAISE EXCEPTION 'Referenced recipe versions cannot be deleted' USING ERRCODE = '23514';
    END IF;
    IF NEW."id" IS DISTINCT FROM OLD."id"
       OR NEW."outlet_id" IS DISTINCT FROM OLD."outlet_id"
       OR NEW."menu_item_id" IS DISTINCT FROM OLD."menu_item_id"
       OR NEW."version" IS DISTINCT FROM OLD."version"
       OR NEW."content_hash" IS DISTINCT FROM OLD."content_hash"
       OR NEW."valid_from" IS DISTINCT FROM OLD."valid_from"
       OR NEW."source" IS DISTINCT FROM OLD."source"
       OR NEW."created_at" IS DISTINCT FROM OLD."created_at"
       OR (OLD."valid_to" IS NOT NULL AND NEW."valid_to" IS DISTINCT FROM OLD."valid_to") THEN
      RAISE EXCEPTION 'Referenced recipe version content is immutable' USING ERRCODE = '23514';
    END IF;
  END IF;
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$ LANGUAGE plpgsql;
CREATE TRIGGER "recipe_versions_immutable_after_order"
BEFORE UPDATE OR DELETE ON "recipe_versions"
FOR EACH ROW EXECUTE FUNCTION prevent_referenced_recipe_version_rewrite();

CREATE FUNCTION prevent_referenced_recipe_component_rewrite() RETURNS trigger AS $$
DECLARE old_version_id UUID;
DECLARE new_version_id UUID;
BEGIN
  IF TG_OP <> 'INSERT' THEN old_version_id := OLD."recipe_version_id"; END IF;
  IF TG_OP <> 'DELETE' THEN new_version_id := NEW."recipe_version_id"; END IF;
  IF (old_version_id IS NOT NULL AND EXISTS (SELECT 1 FROM "order_lines" WHERE "recipe_version_id" = old_version_id))
     OR (new_version_id IS NOT NULL AND EXISTS (SELECT 1 FROM "order_lines" WHERE "recipe_version_id" = new_version_id)) THEN
    RAISE EXCEPTION 'Components of a recipe version referenced by an order are immutable' USING ERRCODE = '23514';
  END IF;
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$ LANGUAGE plpgsql;
CREATE TRIGGER "recipe_version_components_immutable_after_order"
BEFORE INSERT OR UPDATE OR DELETE ON "recipe_version_components"
FOR EACH ROW EXECUTE FUNCTION prevent_referenced_recipe_component_rewrite();

-- Update state and event together. Database row lock serializes competing transitions;
-- the exclusion constraint is the final no-overlap guard.
CREATE FUNCTION refresh_menu_stockout(p_outlet UUID, p_menu UUID) RETURNS VOID AS $$
DECLARE
  menu_row "menu_items"%ROWTYPE;
  has_recipe BOOLEAN;
  is_stockout BOOLEAN;
  latest_source "MenuAvailabilitySource";
  latest_available BOOLEAN;
  transition_time TIMESTAMPTZ(3);
BEGIN
  SELECT * INTO menu_row FROM "menu_items"
  WHERE "id" = p_menu AND "outlet_id" = p_outlet FOR UPDATE;
  IF NOT FOUND OR NOT menu_row."inventory_tracked" THEN RETURN; END IF;

  SELECT EXISTS (
    SELECT 1 FROM "inventory_recipes" r
    WHERE r."outlet_id" = p_outlet AND r."menu_item_id" = p_menu
      AND (
        EXISTS (SELECT 1 FROM "recipe_lines" l WHERE l."outlet_id" = p_outlet AND l."recipe_id" = r."id")
        OR EXISTS (SELECT 1 FROM "recipe_components" c WHERE c."outlet_id" = p_outlet AND c."recipe_id" = r."id")
      )
  ) INTO has_recipe;
  IF NOT has_recipe THEN RETURN; END IF;

  SELECT EXISTS (
    SELECT 1 FROM "inventory_recipes" r
    JOIN "recipe_lines" l ON l."outlet_id" = r."outlet_id" AND l."recipe_id" = r."id"
    JOIN "inventory_items" i ON i."outlet_id" = l."outlet_id" AND i."id" = l."inventory_item_id"
    WHERE r."outlet_id" = p_outlet AND r."menu_item_id" = p_menu
      AND (NOT i."is_active" OR i."on_hand" - i."reserved_quantity" <= 0)
    UNION ALL
    SELECT 1 FROM "inventory_recipes" r
    JOIN "recipe_components" c ON c."outlet_id" = r."outlet_id" AND c."recipe_id" = r."id"
    JOIN "recipe_lines" l ON l."outlet_id" = c."outlet_id" AND l."recipe_id" = c."component_recipe_id"
    JOIN "inventory_items" i ON i."outlet_id" = l."outlet_id" AND i."id" = l."inventory_item_id"
    WHERE r."outlet_id" = p_outlet AND r."menu_item_id" = p_menu
      AND (NOT i."is_active" OR i."on_hand" - i."reserved_quantity" <= 0)
  ) INTO is_stockout;

  SELECT event."source", event."is_available" INTO latest_source, latest_available
  FROM "menu_availability_events" event
  WHERE event."outlet_id" = p_outlet AND event."menu_item_id" = p_menu
  ORDER BY event."starts_at" DESC, event."id" DESC LIMIT 1;

  IF is_stockout AND menu_row."status" = 'ACTIVE' THEN
    UPDATE "menu_items" SET "status" = 'INACTIVE' WHERE "id" = p_menu AND "outlet_id" = p_outlet;
    transition_time := clock_timestamp()::TIMESTAMPTZ(3);
    UPDATE "menu_availability_events" SET "ends_at" = GREATEST(transition_time, "starts_at" + INTERVAL '1 millisecond')
      WHERE "outlet_id" = p_outlet AND "menu_item_id" = p_menu AND "ends_at" IS NULL;
    transition_time := GREATEST(transition_time, COALESCE((
      SELECT MAX("starts_at") + INTERVAL '1 millisecond' FROM "menu_availability_events"
      WHERE "outlet_id" = p_outlet AND "menu_item_id" = p_menu
    ), transition_time));
    INSERT INTO "menu_availability_events" ("id", "outlet_id", "menu_item_id", "is_available", "reason", "source", "starts_at")
      VALUES (gen_random_uuid(), p_outlet, p_menu, FALSE, 'Stok tersedia habis pada bahan resep', 'STOCK_OUT', transition_time);
  ELSIF NOT is_stockout AND menu_row."status" = 'INACTIVE'
        AND latest_available = FALSE AND latest_source = 'STOCK_OUT' THEN
    UPDATE "menu_items" SET "status" = 'ACTIVE' WHERE "id" = p_menu AND "outlet_id" = p_outlet;
    transition_time := clock_timestamp()::TIMESTAMPTZ(3);
    UPDATE "menu_availability_events" SET "ends_at" = GREATEST(transition_time, "starts_at" + INTERVAL '1 millisecond')
      WHERE "outlet_id" = p_outlet AND "menu_item_id" = p_menu AND "ends_at" IS NULL;
    transition_time := GREATEST(transition_time, COALESCE((
      SELECT MAX("starts_at") + INTERVAL '1 millisecond' FROM "menu_availability_events"
      WHERE "outlet_id" = p_outlet AND "menu_item_id" = p_menu
    ), transition_time));
    INSERT INTO "menu_availability_events" ("id", "outlet_id", "menu_item_id", "is_available", "reason", "source", "starts_at")
      VALUES (gen_random_uuid(), p_outlet, p_menu, TRUE, 'Stok seluruh bahan resep tersedia kembali', 'STOCK_OUT', transition_time);
  END IF;
END;
$$ LANGUAGE plpgsql;

CREATE FUNCTION sync_recipe_known_marker() RETURNS trigger AS $$
BEGIN
  UPDATE "menu_items" menu
  SET "recipe_known" = EXISTS (
        SELECT 1 FROM "inventory_recipes" recipe
        WHERE recipe."outlet_id" = menu."outlet_id" AND recipe."menu_item_id" = menu."id"
      ),
      "recipe_unknown_since" = CASE WHEN EXISTS (
        SELECT 1 FROM "inventory_recipes" recipe
        WHERE recipe."outlet_id" = menu."outlet_id" AND recipe."menu_item_id" = menu."id"
      ) THEN NULL ELSE clock_timestamp() END
  WHERE menu."outlet_id" = COALESCE(NEW."outlet_id", OLD."outlet_id")
    AND menu."id" = COALESCE(NEW."menu_item_id", OLD."menu_item_id");
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$ LANGUAGE plpgsql;
CREATE TRIGGER "inventory_recipe_known_marker"
AFTER INSERT OR UPDATE OF "menu_item_id" OR DELETE ON "inventory_recipes"
FOR EACH ROW EXECUTE FUNCTION sync_recipe_known_marker();

CREATE FUNCTION refresh_menus_for_inventory_item() RETURNS trigger AS $$
DECLARE menu_record RECORD;
BEGIN
  FOR menu_record IN
    SELECT DISTINCT r."outlet_id", r."menu_item_id"
    FROM "inventory_recipes" r
    WHERE r."outlet_id" = NEW."outlet_id" AND r."menu_item_id" IS NOT NULL
      AND (
        EXISTS (SELECT 1 FROM "recipe_lines" l WHERE l."outlet_id" = r."outlet_id" AND l."recipe_id" = r."id" AND l."inventory_item_id" = NEW."id")
        OR EXISTS (
          SELECT 1 FROM "recipe_components" c JOIN "recipe_lines" l
            ON l."outlet_id" = c."outlet_id" AND l."recipe_id" = c."component_recipe_id"
          WHERE c."outlet_id" = r."outlet_id" AND c."recipe_id" = r."id" AND l."inventory_item_id" = NEW."id"
        )
      )
  LOOP
    PERFORM refresh_menu_stockout(menu_record."outlet_id", menu_record."menu_item_id");
  END LOOP;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;
CREATE TRIGGER "inventory_stockout_availability"
AFTER UPDATE OF "on_hand", "reserved_quantity", "is_active" ON "inventory_items"
FOR EACH ROW EXECUTE FUNCTION refresh_menus_for_inventory_item();

CREATE FUNCTION refresh_menus_for_recipe_change() RETURNS trigger AS $$
DECLARE recipe_key UUID;
DECLARE outlet_key UUID;
DECLARE old_recipe_key UUID;
DECLARE old_outlet_key UUID;
DECLARE menu_record RECORD;
BEGIN
  IF TG_TABLE_NAME = 'inventory_recipes' THEN
    IF TG_OP <> 'DELETE' THEN recipe_key := NEW."id"; outlet_key := NEW."outlet_id"; END IF;
    IF TG_OP <> 'INSERT' THEN old_recipe_key := OLD."id"; old_outlet_key := OLD."outlet_id"; END IF;
  ELSE
    IF TG_OP <> 'DELETE' THEN recipe_key := NEW."recipe_id"; outlet_key := NEW."outlet_id"; END IF;
    IF TG_OP <> 'INSERT' THEN old_recipe_key := OLD."recipe_id"; old_outlet_key := OLD."outlet_id"; END IF;
  END IF;
  FOR menu_record IN
    SELECT DISTINCT r."outlet_id", r."menu_item_id"
    FROM "inventory_recipes" r
    WHERE r."menu_item_id" IS NOT NULL AND (
      (outlet_key IS NOT NULL AND r."outlet_id" = outlet_key AND (r."id" = recipe_key OR EXISTS (
        SELECT 1 FROM "recipe_components" c
        WHERE c."outlet_id" = r."outlet_id" AND c."recipe_id" = r."id" AND c."component_recipe_id" = recipe_key
      ))) OR
      (old_outlet_key IS NOT NULL AND r."outlet_id" = old_outlet_key AND (r."id" = old_recipe_key OR EXISTS (
        SELECT 1 FROM "recipe_components" c
        WHERE c."outlet_id" = r."outlet_id" AND c."recipe_id" = r."id" AND c."component_recipe_id" = old_recipe_key
      )))
    )
  LOOP
    PERFORM refresh_menu_stockout(menu_record."outlet_id", menu_record."menu_item_id");
  END LOOP;
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$ LANGUAGE plpgsql;
CREATE TRIGGER "recipe_line_stockout_availability"
AFTER INSERT OR UPDATE OR DELETE ON "recipe_lines"
FOR EACH ROW EXECUTE FUNCTION refresh_menus_for_recipe_change();
CREATE TRIGGER "recipe_component_stockout_availability"
AFTER INSERT OR UPDATE OR DELETE ON "recipe_components"
FOR EACH ROW EXECUTE FUNCTION refresh_menus_for_recipe_change();
CREATE TRIGGER "inventory_recipe_stockout_availability"
AFTER INSERT OR UPDATE OF "menu_item_id" OR DELETE ON "inventory_recipes"
FOR EACH ROW EXECUTE FUNCTION refresh_menus_for_recipe_change();

COMMIT;
