-- AlterTable
ALTER TABLE "recipe_size_variants" ADD COLUMN "manual_hpp" INTEGER;

-- Optional manual HPP must be a non-negative whole rupiah amount when set.
ALTER TABLE "recipe_size_variants" ADD CONSTRAINT "recipe_size_variants_manual_hpp_check"
  CHECK ("manual_hpp" IS NULL OR "manual_hpp" BETWEEN 0 AND 2147483647);
