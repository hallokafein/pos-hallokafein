-- Store the nearest-Rp1,000 adjustment separately; existing orders remain unchanged.
ALTER TABLE "orders"
  ADD COLUMN "rounding_adjustment" INTEGER NOT NULL DEFAULT 0;
