-- Profil biji kopi pada bahan baku serta tabel sampel seduh dan penilaian panel.

-- CreateEnum
CREATE TYPE "BeanSpecies" AS ENUM ('ARABIKA', 'ROBUSTA', 'LIBERIKA', 'BLEND', 'OTHER');

-- CreateEnum
CREATE TYPE "RoastLevel" AS ENUM ('LIGHT', 'MEDIUM', 'DARK');

-- AlterTable
ALTER TABLE "inventory_items"
  ADD COLUMN "bean_species" "BeanSpecies",
  ADD COLUMN "roast_level" "RoastLevel",
  ADD COLUMN "process" TEXT;

-- CreateTable
CREATE TABLE "brew_samples" (
    "id" UUID NOT NULL,
    "outlet_id" UUID NOT NULL,
    "menu_item_id" UUID NOT NULL,
    "bean_item_id" UUID NOT NULL,
    "bean_species" "BeanSpecies",
    "roast_level" "RoastLevel",
    "dose_gram" DECIMAL(6,2) NOT NULL,
    "yield_ml" DECIMAL(6,1) NOT NULL,
    "ratio" DECIMAL(6,3) NOT NULL,
    "shot_count" INTEGER NOT NULL,
    "serving_ml" INTEGER NOT NULL,
    "grind_setting" TEXT,
    "brew_seconds" DECIMAL(5,1),
    "modifier_codes" JSONB NOT NULL DEFAULT '[]',
    "tds_percent" DECIMAL(5,2),
    "session_id" TEXT,
    "notes" TEXT,
    "brewed_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "created_by_id" UUID,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "brew_samples_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "brew_ratings" (
    "id" UUID NOT NULL,
    "outlet_id" UUID NOT NULL,
    "brew_sample_id" UUID NOT NULL,
    "panelist_id" UUID NOT NULL,
    "score" INTEGER NOT NULL,
    "notes" TEXT,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "brew_ratings_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "brew_samples_id_outlet_id_key" ON "brew_samples"("id", "outlet_id");

-- CreateIndex
CREATE INDEX "brew_samples_outlet_id_brewed_at_idx" ON "brew_samples"("outlet_id", "brewed_at");

-- CreateIndex
CREATE INDEX "brew_samples_outlet_id_bean_item_id_idx" ON "brew_samples"("outlet_id", "bean_item_id");

-- CreateIndex
CREATE UNIQUE INDEX "brew_ratings_id_outlet_id_key" ON "brew_ratings"("id", "outlet_id");

-- CreateIndex
CREATE UNIQUE INDEX "brew_ratings_brew_sample_id_panelist_id_key" ON "brew_ratings"("brew_sample_id", "panelist_id");

-- CreateIndex
CREATE INDEX "brew_ratings_outlet_id_brew_sample_id_idx" ON "brew_ratings"("outlet_id", "brew_sample_id");

-- AddForeignKey
ALTER TABLE "brew_samples" ADD CONSTRAINT "brew_samples_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "brew_samples" ADD CONSTRAINT "brew_samples_menu_item_id_outlet_id_fkey" FOREIGN KEY ("menu_item_id", "outlet_id") REFERENCES "menu_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "brew_samples" ADD CONSTRAINT "brew_samples_bean_item_id_outlet_id_fkey" FOREIGN KEY ("bean_item_id", "outlet_id") REFERENCES "inventory_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "brew_samples" ADD CONSTRAINT "brew_samples_created_by_id_outlet_id_fkey" FOREIGN KEY ("created_by_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "brew_ratings" ADD CONSTRAINT "brew_ratings_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "brew_ratings" ADD CONSTRAINT "brew_ratings_brew_sample_id_outlet_id_fkey" FOREIGN KEY ("brew_sample_id", "outlet_id") REFERENCES "brew_samples"("id", "outlet_id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "brew_ratings" ADD CONSTRAINT "brew_ratings_panelist_id_outlet_id_fkey" FOREIGN KEY ("panelist_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE;
