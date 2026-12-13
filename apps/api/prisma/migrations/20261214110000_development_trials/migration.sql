-- Catatan uji coba per draf menu RnD: parameter seduh dan skor rasa 1-9.

-- CreateTable
CREATE TABLE "menu_development_trials" (
    "id" UUID NOT NULL,
    "outlet_id" UUID NOT NULL,
    "development_id" UUID NOT NULL,
    "dose_gram" DECIMAL(8,2),
    "water_ml" DECIMAL(8,2),
    "brew_temp_c" DECIMAL(4,1),
    "brew_seconds" INTEGER,
    "grind_setting" TEXT,
    "serving_ml" INTEGER,
    "ratio" DECIMAL(6,3),
    "score" INTEGER NOT NULL,
    "notes" TEXT,
    "brewed_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "created_by_id" UUID,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "menu_development_trials_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "menu_development_trials_id_outlet_id_key" ON "menu_development_trials"("id", "outlet_id");

-- CreateIndex
CREATE INDEX "menu_development_trials_outlet_id_development_id_brewed_at_idx" ON "menu_development_trials"("outlet_id", "development_id", "brewed_at");

-- AddForeignKey
ALTER TABLE "menu_development_trials" ADD CONSTRAINT "menu_development_trials_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "menu_development_trials" ADD CONSTRAINT "menu_development_trials_development_id_outlet_id_fkey" FOREIGN KEY ("development_id", "outlet_id") REFERENCES "menu_developments"("id", "outlet_id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "menu_development_trials" ADD CONSTRAINT "menu_development_trials_created_by_id_outlet_id_fkey" FOREIGN KEY ("created_by_id", "outlet_id") REFERENCES "users"("id", "outlet_id") ON DELETE RESTRICT ON UPDATE CASCADE;
