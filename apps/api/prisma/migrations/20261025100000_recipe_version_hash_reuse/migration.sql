-- A recipe that is edited back to an earlier content hash (A -> B -> A) must be
-- able to reference the earlier version. The app already reuses matching
-- versions by hash, so a uniqueness constraint on the hash is incorrect and
-- rejects valid recipe history. The Prisma schema never declared this constraint.
ALTER TABLE "recipe_versions" DROP CONSTRAINT IF EXISTS "recipe_versions_outlet_menu_content_hash_key";
