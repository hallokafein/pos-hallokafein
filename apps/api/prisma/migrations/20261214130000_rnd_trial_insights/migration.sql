-- Penilaian rasa berbutir, pencicip, langkah berikutnya, biaya, dan foto per uji coba.
ALTER TABLE "menu_development_trials"
    ADD COLUMN "aroma" INTEGER,
    ADD COLUMN "acidity" INTEGER,
    ADD COLUMN "body" INTEGER,
    ADD COLUMN "sweetness" INTEGER,
    ADD COLUMN "aftertaste" INTEGER,
    ADD COLUMN "taster" TEXT,
    ADD COLUMN "next_step" TEXT,
    ADD COLUMN "cost_idr" INTEGER,
    ADD COLUMN "photo" BYTEA,
    ADD COLUMN "photo_mime" TEXT;

-- Revisi resep draf naik setiap bahan dan takaran diubah.
ALTER TABLE "menu_developments" ADD COLUMN "revision" INTEGER NOT NULL DEFAULT 1;
