-- Asal data label gizi bahan: hasil foto label (OCR) atau ketikan pemilik.

-- CreateEnum
CREATE TYPE "NutritionSource" AS ENUM ('LABEL_OCR', 'LABEL_MANUAL');

-- AlterTable
ALTER TABLE "inventory_items"
  ADD COLUMN "nutrition_source" "NutritionSource",
  ADD COLUMN "nutrition_verified_at" TIMESTAMP(3);
