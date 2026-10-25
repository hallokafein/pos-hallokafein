import type {
  Prisma,
  PrismaClient,
} from '../generated/prisma/client.js';

export const SALES_WAREHOUSE_JOB = 'sales_warehouse';

// Re-read this much history before the watermark so orders committed late
// (after a previous run passed their created_at) are still picked up.
export const ETL_LOOKBACK_MS = 2 * 24 * 60 * 60 * 1000;

const EPOCH = new Date(0);

export type EtlOutletResult = {
  outletId: string;
  from: Date;
  to: Date;
  inventoryItems: number;
  saleLines: number;
  financialEvents: number;
  stockMovements: number;
};

type Tx = Prisma.TransactionClient;

const loadedThroughFor = async (tx: Tx, outletId: string) => {
  const rows = await tx.$queryRaw<{ loadedThrough: Date }[]>`
    SELECT loaded_through AS "loadedThrough"
    FROM analytics.etl_watermark
    WHERE job_name = ${SALES_WAREHOUSE_JOB} AND outlet_id = ${outletId}::uuid`;
  return rows[0]?.loadedThrough ?? null;
};

async function loadOneOutlet(
  prisma: PrismaClient,
  outletId: string,
  to: Date,
): Promise<EtlOutletResult> {
  return prisma.$transaction(
    async (tx) => {
      const watermark = await loadedThroughFor(tx, outletId);
      const from = watermark
        ? new Date(watermark.getTime() - ETL_LOOKBACK_MS)
        : EPOCH;

      // Bind timestamps as ISO strings with an explicit timestamptz cast. Passing Date
      // objects directly let the driver shift the bound value by the server's timezone,
      // which silently excluded recent rows and stored a wrong watermark.
      const fromParam = from.toISOString();
      const toParam = to.toISOString();

      const inventoryItems = await tx.$executeRaw`
        INSERT INTO analytics.dim_inventory_item
          (outlet_id, inventory_item_id, code, name, category, base_unit, is_active, refreshed_at)
        SELECT outlet_id, id, code, name, category, base_unit::text, is_active, now()
        FROM inventory_items
        WHERE outlet_id = ${outletId}::uuid
        ON CONFLICT (outlet_id, inventory_item_id) DO UPDATE SET
          code = EXCLUDED.code,
          name = EXCLUDED.name,
          category = EXCLUDED.category,
          base_unit = EXCLUDED.base_unit,
          is_active = EXCLUDED.is_active,
          refreshed_at = now()`;

      const saleLines = await tx.$executeRaw`
        INSERT INTO analytics.fact_sale_line (
          order_line_id, outlet_id, order_id, local_day, local_hour, product_id,
          product_name, category, payment_method, quantity, gross_amount,
          discount_amount, hpp_amount
        )
        SELECT
          ol.id,
          ol.outlet_id,
          o.id,
          o.local_day::date,
          o.local_hour::smallint,
          ol.product_id,
          ol.name,
          COALESCE(NULLIF(BTRIM(ol.category_snapshot), ''), 'Uncategorized / legacy'),
          o.payment_method::text,
          ol.quantity,
          ol.total::bigint,
          COALESCE(ol.discount_amount, 0)::bigint,
          CASE WHEN ol.hpp_snapshot IS NULL THEN NULL
               ELSE ol.hpp_snapshot::bigint * ol.quantity END
        FROM order_lines ol
        JOIN orders o ON o.id = ol.order_id AND o.outlet_id = ol.outlet_id
        WHERE ol.outlet_id = ${outletId}::uuid
          AND o.created_at >= ${fromParam}::timestamptz AND o.created_at < ${toParam}::timestamptz
        ON CONFLICT (order_line_id) DO UPDATE SET
          order_id = EXCLUDED.order_id,
          local_day = EXCLUDED.local_day,
          local_hour = EXCLUDED.local_hour,
          product_id = EXCLUDED.product_id,
          product_name = EXCLUDED.product_name,
          category = EXCLUDED.category,
          payment_method = EXCLUDED.payment_method,
          quantity = EXCLUDED.quantity,
          gross_amount = EXCLUDED.gross_amount,
          discount_amount = EXCLUDED.discount_amount,
          hpp_amount = EXCLUDED.hpp_amount,
          loaded_at = now()`;

      const financialEvents = await tx.$executeRaw`
        INSERT INTO analytics.fact_financial_event (
          event_id, outlet_id, order_id, event_type, amount, local_day, occurred_at
        )
        SELECT
          e.id,
          e.outlet_id,
          e.order_id,
          e.type::text,
          e.amount::bigint,
          (e.occurred_at AT TIME ZONE ou.timezone)::date,
          e.occurred_at
        FROM order_financial_events e
        JOIN outlets ou ON ou.id = e.outlet_id
        WHERE e.outlet_id = ${outletId}::uuid
          AND e.occurred_at >= ${fromParam}::timestamptz AND e.occurred_at < ${toParam}::timestamptz
        ON CONFLICT (event_id) DO UPDATE SET
          event_type = EXCLUDED.event_type,
          amount = EXCLUDED.amount,
          local_day = EXCLUDED.local_day,
          occurred_at = EXCLUDED.occurred_at,
          loaded_at = now()`;

      const stockMovements = await tx.$executeRaw`
        INSERT INTO analytics.fact_stock_movement (
          movement_id, outlet_id, inventory_item_id, kind, quantity_delta,
          value_delta, local_day, created_at
        )
        SELECT
          sm.id,
          sm.outlet_id,
          sm.inventory_item_id,
          sm.kind::text,
          sm.quantity_delta,
          sm.value_delta,
          (sm.created_at AT TIME ZONE ou.timezone)::date,
          sm.created_at
        FROM stock_movements sm
        JOIN outlets ou ON ou.id = sm.outlet_id
        WHERE sm.outlet_id = ${outletId}::uuid
          AND sm.created_at >= ${fromParam}::timestamptz AND sm.created_at < ${toParam}::timestamptz
        ON CONFLICT (movement_id) DO UPDATE SET
          kind = EXCLUDED.kind,
          quantity_delta = EXCLUDED.quantity_delta,
          value_delta = EXCLUDED.value_delta,
          local_day = EXCLUDED.local_day,
          created_at = EXCLUDED.created_at,
          loaded_at = now()`;

      await tx.$executeRaw`
        INSERT INTO analytics.etl_watermark (job_name, outlet_id, loaded_through, updated_at)
        VALUES (${SALES_WAREHOUSE_JOB}, ${outletId}::uuid, ${toParam}::timestamptz, now())
        ON CONFLICT (job_name, outlet_id) DO UPDATE SET
          loaded_through = EXCLUDED.loaded_through,
          updated_at = now()`;

      return {
        outletId,
        from,
        to,
        inventoryItems,
        saleLines,
        financialEvents,
        stockMovements,
      };
    },
    { timeout: 120_000, maxWait: 10_000 },
  );
}

/**
 * Loads the analytics warehouse for one outlet, or for every outlet when no id is given.
 * Each outlet runs in its own transaction; re-running is safe because every insert is an upsert.
 */
export async function runAnalyticsEtl(
  prisma: PrismaClient,
  options: { outletId?: string; now?: Date } = {},
): Promise<EtlOutletResult[]> {
  const to = options.now ?? new Date();
  const outlets = options.outletId
    ? [{ id: options.outletId }]
    : await prisma.outlet.findMany({ select: { id: true }, orderBy: { id: 'asc' } });

  const results: EtlOutletResult[] = [];
  for (const outlet of outlets) {
    results.push(await loadOneOutlet(prisma, outlet.id, to));
  }
  return results;
}
