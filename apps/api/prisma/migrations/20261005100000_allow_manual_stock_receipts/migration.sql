ALTER TABLE "stock_movements"
  DROP CONSTRAINT "stock_movements_source_check";

ALTER TABLE "stock_movements"
  ADD CONSTRAINT "stock_movements_source_check" CHECK (
    ("kind" = 'RECEIPT' AND "order_line_id" IS NULL AND (
      ("goods_receipt_id" IS NOT NULL AND "reason" IS NULL) OR
      ("goods_receipt_id" IS NULL AND "reason" IS NOT NULL)
    )) OR
    ("kind" = 'ADJUSTMENT' AND "goods_receipt_id" IS NULL AND "order_line_id" IS NULL AND "reason" IS NOT NULL) OR
    ("kind" = 'SALE_CONSUMPTION' AND "goods_receipt_id" IS NULL AND "order_line_id" IS NOT NULL AND "reason" IS NULL)
  );
