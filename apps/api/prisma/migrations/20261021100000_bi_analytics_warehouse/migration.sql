-- BI analytics warehouse (layer 2). Operational tables are only read by the ETL job.
-- Prisma manages only the `public` schema (multiSchema is not enabled), so this schema is
-- invisible to `prisma migrate dev` drift detection.

CREATE SCHEMA IF NOT EXISTS analytics;

-- Per-outlet high-water mark for incremental ETL runs.
CREATE TABLE analytics.etl_watermark (
    job_name        TEXT        NOT NULL,
    outlet_id       UUID        NOT NULL REFERENCES outlets (id) ON DELETE RESTRICT,
    loaded_through  TIMESTAMPTZ NOT NULL,
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (job_name, outlet_id)
);

-- Dimension: inventory item snapshot, refreshed on every run.
CREATE TABLE analytics.dim_inventory_item (
    outlet_id          UUID        NOT NULL REFERENCES outlets (id) ON DELETE RESTRICT,
    inventory_item_id  UUID        NOT NULL,
    code               TEXT        NOT NULL,
    name               TEXT        NOT NULL,
    category           TEXT,
    base_unit          TEXT        NOT NULL,
    is_active          BOOLEAN     NOT NULL,
    refreshed_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (outlet_id, inventory_item_id)
);

-- Fact: one row per accepted order line. Upserted by order_line_id, so re-running is safe.
-- Amounts are IDR integers. hpp_amount = unit HPP snapshot * quantity, NULL when unknown.
CREATE TABLE analytics.fact_sale_line (
    order_line_id   UUID        PRIMARY KEY,
    outlet_id       UUID        NOT NULL REFERENCES outlets (id) ON DELETE RESTRICT,
    order_id        UUID        NOT NULL,
    local_day       DATE        NOT NULL,
    local_hour      SMALLINT    NOT NULL,
    product_id      TEXT        NOT NULL,
    product_name    TEXT        NOT NULL,
    category        TEXT        NOT NULL,
    payment_method  TEXT        NOT NULL,
    quantity        INTEGER     NOT NULL,
    gross_amount    BIGINT      NOT NULL,
    discount_amount BIGINT      NOT NULL,
    hpp_amount      BIGINT,
    loaded_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX fact_sale_line_outlet_day_idx ON analytics.fact_sale_line (outlet_id, local_day);
CREATE INDEX fact_sale_line_order_idx ON analytics.fact_sale_line (outlet_id, order_id);

-- Fact: recorded VOID / REFUND events, attributed to the sale's local day.
CREATE TABLE analytics.fact_financial_event (
    event_id     UUID        PRIMARY KEY,
    outlet_id    UUID        NOT NULL REFERENCES outlets (id) ON DELETE RESTRICT,
    order_id     UUID        NOT NULL,
    event_type   TEXT        NOT NULL CHECK (event_type IN ('VOID', 'REFUND')),
    amount       BIGINT      NOT NULL,
    local_day    DATE        NOT NULL,
    occurred_at  TIMESTAMPTZ NOT NULL,
    loaded_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX fact_financial_event_order_idx ON analytics.fact_financial_event (outlet_id, order_id, event_type);
CREATE INDEX fact_financial_event_day_idx ON analytics.fact_financial_event (outlet_id, local_day);

-- Fact: inventory ledger movements, with the local day in the outlet timezone.
CREATE TABLE analytics.fact_stock_movement (
    movement_id       UUID          PRIMARY KEY,
    outlet_id         UUID          NOT NULL REFERENCES outlets (id) ON DELETE RESTRICT,
    inventory_item_id UUID          NOT NULL,
    kind              TEXT          NOT NULL,
    quantity_delta    NUMERIC(14,3) NOT NULL,
    value_delta       NUMERIC(14,2) NOT NULL,
    local_day         DATE          NOT NULL,
    created_at        TIMESTAMPTZ   NOT NULL,
    loaded_at         TIMESTAMPTZ   NOT NULL DEFAULT now()
);

CREATE INDEX fact_stock_movement_day_idx ON analytics.fact_stock_movement (outlet_id, local_day, kind);

-- OLAP views. Voided orders are excluded from sales measures and reported as void events.
CREATE VIEW analytics.v_sales_daily AS
SELECT
    f.outlet_id,
    f.local_day,
    COUNT(DISTINCT f.order_id)              AS transactions,
    SUM(f.quantity)                         AS units,
    SUM(f.gross_amount)                     AS gross_amount,
    SUM(f.discount_amount)                  AS discount_amount,
    SUM(f.hpp_amount)                       AS hpp_known_amount,
    COUNT(*) FILTER (WHERE f.hpp_amount IS NULL) AS lines_without_hpp
FROM analytics.fact_sale_line f
WHERE NOT EXISTS (
    SELECT 1
    FROM analytics.fact_financial_event e
    WHERE e.outlet_id = f.outlet_id
      AND e.order_id = f.order_id
      AND e.event_type = 'VOID'
)
GROUP BY f.outlet_id, f.local_day;

CREATE VIEW analytics.v_menu_monthly AS
SELECT
    f.outlet_id,
    DATE_TRUNC('month', f.local_day)::DATE AS month_start,
    f.product_id,
    MAX(f.product_name)                     AS product_name,
    MAX(f.category)                         AS category,
    SUM(f.quantity)                         AS units,
    SUM(f.gross_amount)                     AS gross_amount,
    SUM(f.hpp_amount)                       AS hpp_known_amount
FROM analytics.fact_sale_line f
WHERE NOT EXISTS (
    SELECT 1
    FROM analytics.fact_financial_event e
    WHERE e.outlet_id = f.outlet_id
      AND e.order_id = f.order_id
      AND e.event_type = 'VOID'
)
GROUP BY f.outlet_id, DATE_TRUNC('month', f.local_day)::DATE, f.product_id;

CREATE VIEW analytics.v_refund_daily AS
SELECT
    e.outlet_id,
    e.local_day,
    SUM(e.amount) AS refund_amount,
    COUNT(*)      AS refund_count
FROM analytics.fact_financial_event e
WHERE e.event_type = 'REFUND'
GROUP BY e.outlet_id, e.local_day;

CREATE VIEW analytics.v_stock_consumption_daily AS
SELECT
    m.outlet_id,
    m.local_day,
    m.inventory_item_id,
    d.code          AS item_code,
    d.name          AS item_name,
    d.base_unit     AS base_unit,
    -SUM(m.quantity_delta) AS consumed_quantity,
    -SUM(m.value_delta)    AS consumed_value
FROM analytics.fact_stock_movement m
LEFT JOIN analytics.dim_inventory_item d
       ON d.outlet_id = m.outlet_id AND d.inventory_item_id = m.inventory_item_id
WHERE m.kind = 'SALE_CONSUMPTION'
GROUP BY m.outlet_id, m.local_day, m.inventory_item_id, d.code, d.name, d.base_unit;
