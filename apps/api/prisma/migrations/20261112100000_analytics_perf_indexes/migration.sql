-- Daftar/agregasi pergerakan stok per outlet memakai rentang created_at tanpa bahan,
-- sehingga index (outlet_id, inventory_item_id, created_at) tidak bisa dipakai.
CREATE INDEX stock_movements_outlet_created_at_idx
    ON stock_movements (outlet_id, created_at);

-- Seri pemakaian harian per bahan dari warehouse memfilter outlet + bahan + rentang hari.
CREATE INDEX fact_stock_movement_outlet_item_day_idx
    ON analytics.fact_stock_movement (outlet_id, inventory_item_id, local_day);
