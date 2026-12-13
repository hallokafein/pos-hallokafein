-- Alasan stok uji tidak terpotong, supaya biaya uji tidak terlihat lengkap.
ALTER TABLE "menu_development_trials" ADD COLUMN "stock_issue" TEXT;
