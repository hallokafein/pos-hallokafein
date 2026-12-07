-- Base seduh espresso: satu baris menyimpan biji, dosis, hasil, dan metode.
-- Rasio seduh (hasil ÷ dosis) tidak disimpan karena dapat dihitung ulang.

CREATE TYPE "BrewMethod" AS ENUM ('RISTRETTO', 'NORMALE', 'LUNGO');

CREATE TABLE "brew_bases" (
    "id" UUID NOT NULL,
    "outlet_id" UUID NOT NULL,
    "name" TEXT NOT NULL,
    "inventory_item_id" UUID NOT NULL,
    "dose_gram" DECIMAL(6,1) NOT NULL,
    "yield_ml" DECIMAL(6,1) NOT NULL,
    "method" "BrewMethod" NOT NULL DEFAULT 'NORMALE',
    "is_active" BOOLEAN NOT NULL DEFAULT true,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "brew_bases_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "brew_bases_outlet_id_name_key" ON "brew_bases"("outlet_id", "name");
CREATE INDEX "brew_bases_outlet_id_is_active_idx" ON "brew_bases"("outlet_id", "is_active");

ALTER TABLE "inventory_recipes" ADD COLUMN "brew_base_id" UUID;
