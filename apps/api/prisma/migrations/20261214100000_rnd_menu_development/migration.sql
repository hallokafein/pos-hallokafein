-- Mode RnD: hapus pencatatan sampel seduh, ganti dengan draf menu baru.
-- Draf disimpan terpisah dari katalog, lalu menjadi menu + resep saat disetujui.

-- DropTable
DROP TABLE "brew_ratings";

-- DropTable
DROP TABLE "brew_samples";

-- CreateEnum
CREATE TYPE "MenuDevelopmentStatus" AS ENUM ('DRAFT', 'TESTING', 'APPROVED', 'REJECTED');

-- CreateTable
CREATE TABLE "menu_developments" (
    "id" UUID NOT NULL,
    "outlet_id" UUID NOT NULL,
    "name" TEXT NOT NULL,
    "category" TEXT NOT NULL DEFAULT 'Menu',
    "description" TEXT NOT NULL DEFAULT '',
    "target_margin_percent" INTEGER NOT NULL DEFAULT 60,
    "status" "MenuDevelopmentStatus" NOT NULL DEFAULT 'DRAFT',
    "notes" TEXT,
    "decision_note" TEXT,
    "menu_item_id" UUID,
    "created_by_id" UUID,
    "approved_by_id" UUID,
    "approved_at" TIMESTAMPTZ(3),
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "menu_developments_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "menu_development_lines" (
    "id" UUID NOT NULL,
    "outlet_id" UUID NOT NULL,
    "development_id" UUID NOT NULL,
    "inventory_item_id" UUID NOT NULL,
    "quantity" DECIMAL(14,3) NOT NULL,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "menu_development_lines_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "menu_developments_id_outlet_id_key" ON "menu_developments"("id", "outlet_id");

-- CreateIndex
CREATE UNIQUE INDEX "menu_developments_menu_item_id_outlet_id_key" ON "menu_developments"("menu_item_id", "outlet_id");

-- CreateIndex
CREATE INDEX "menu_developments_outlet_id_status_updated_at_idx" ON "menu_developments"("outlet_id", "status", "updated_at");

-- CreateIndex
CREATE UNIQUE INDEX "menu_development_lines_id_outlet_id_key" ON "menu_development_lines"("id", "outlet_id");

-- CreateIndex
CREATE UNIQUE INDEX "menu_development_lines_outlet_id_development_id_inventory__key" ON "menu_development_lines"("outlet_id", "development_id", "inventory_item_id");

-- CreateIndex
CREATE INDEX "menu_development_lines_outlet_id_development_id_idx" ON "menu_development_lines"("outlet_id", "development_id");

-- AddForeignKey
ALTER TABLE "menu_developments" ADD CONSTRAINT "menu_developments_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "menu_developments" ADD CONSTRAINT "menu_developments_menu_item_id_outlet_id_fkey" FOREIGN KEY ("menu_item_id", "outlet_id") REFERENCES "menu_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "menu_developments" ADD CONSTRAINT "menu_developments_created_by_id_outlet_id_fkey" FOREIGN KEY ("created_by_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "menu_developments" ADD CONSTRAINT "menu_developments_approved_by_id_outlet_id_fkey" FOREIGN KEY ("approved_by_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "menu_development_lines" ADD CONSTRAINT "menu_development_lines_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "menu_development_lines" ADD CONSTRAINT "menu_development_lines_development_id_outlet_id_fkey" FOREIGN KEY ("development_id", "outlet_id") REFERENCES "menu_developments"("id", "outlet_id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "menu_development_lines" ADD CONSTRAINT "menu_development_lines_inventory_item_id_outlet_id_fkey" FOREIGN KEY ("inventory_item_id", "outlet_id") REFERENCES "inventory_items"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE;
