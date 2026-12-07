-- Volume sajian per varian ukuran, target yield espresso per resep, dan profil biji kopi.

-- AlterTable
ALTER TABLE "inventory_recipes" ADD COLUMN "target_yield_ml" DECIMAL(6,1);

-- AlterTable
ALTER TABLE "recipe_size_variants" ADD COLUMN "serving_ml" INTEGER;

-- CreateEnum
CREATE TYPE "ProcessMethod" AS ENUM ('WASHED', 'HONEY', 'NATURAL', 'ANAEROBIC', 'WET_HULLED', 'OTHER');

-- CreateTable
CREATE TABLE "bean_profiles" (
    "id" UUID NOT NULL,
    "outlet_id" UUID NOT NULL,
    "inventory_item_id" UUID NOT NULL,
    "process_method" "ProcessMethod",
    "altitude_masl_min" INTEGER,
    "altitude_masl_max" INTEGER,
    "variety" TEXT,
    "origin" TEXT,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "bean_profiles_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "bean_profiles_inventory_item_id_key" ON "bean_profiles"("inventory_item_id");

-- CreateIndex
CREATE UNIQUE INDEX "bean_profiles_inventory_item_id_outlet_id_key" ON "bean_profiles"("inventory_item_id", "outlet_id");

-- CreateIndex
CREATE UNIQUE INDEX "bean_profiles_id_outlet_id_key" ON "bean_profiles"("id", "outlet_id");

-- CreateIndex
CREATE INDEX "bean_profiles_outlet_id_idx" ON "bean_profiles"("outlet_id");

-- AddForeignKey
ALTER TABLE "bean_profiles" ADD CONSTRAINT "bean_profiles_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "bean_profiles" ADD CONSTRAINT "bean_profiles_inventory_item_id_outlet_id_fkey" FOREIGN KEY ("inventory_item_id", "outlet_id") REFERENCES "inventory_items"("id", "outlet_id") ON DELETE CASCADE ON UPDATE CASCADE;