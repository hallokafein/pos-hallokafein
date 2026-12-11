import { BadRequestException, Injectable } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service.js';
import { SALES_WAREHOUSE_JOB } from './analytics-etl.js';
import {
  targetAmountForDay,
  type RevenueTargetEntry,
} from './revenue-target.js';
import {
  addIsoDays,
  DEFAULT_OUTLET_TIMEZONE,
  localIsoDay,
  resolveTimeZone,
  zonedDayStart,
} from './local-day.js';
import {
  minutesOfTime,
  resolveSalesComparison,
  type SalesComparisonQuery,
} from './sales-comparison.js';

const DAY_MS = 24 * 60 * 60 * 1000;
export const ANALYTICS_MAX_RANGE_DAYS = 366;
const DEFAULT_RANGE_DAYS = 30;

export type AnalyticsRange = { from: string; to: string };

export type SalesDailyRow = {
  day: string;
  transactions: number;
  units: number;
  grossAmount: number;
  discountAmount: number;
  hppKnownAmount: number | null;
  linesWithoutHpp: number;
  refundAmount: number;
  refundCount: number;
  /** Target omzet yang berlaku pada hari itu, atau null bila belum diisi. */
  targetAmount: number | null;
};

export type SalesHourlyRow = {
  day: string;
  hour: number;
  transactions: number;
  units: number;
  grossAmount: number;
};

export type SalesPaymentRow = {
  day: string;
  method: 'CASH' | 'QRIS';
  transactions: number;
  grossAmount: number;
};

export type SalesMenuRow = {
  productName: string;
  units: number;
  grossAmount: number;
};

export type SalesBreakdown = {
  payments: SalesPaymentRow[];
  menus: SalesMenuRow[];
};

export type SalesSnapshot = {
  transactions: number;
  units: number;
  grossAmount: number;
  discountAmount: number;
  hppKnownAmount: number | null;
  linesWithoutHpp: number;
  refundAmount: number;
  refundCount: number;
};

export type MenuMonthlyRow = {
  monthStart: string;
  productId: string;
  productName: string;
  category: string;
  units: number;
  grossAmount: number;
  hppKnownAmount: number | null;
};

export type MenuDailyRow = {
  day: string;
  menuCode: string;
  productName: string | null;
  units: number;
};

export type StockConsumptionRow = {
  day: string;
  inventoryItemId: string;
  itemCode: string | null;
  itemName: string | null;
  baseUnit: string | null;
  consumedQuantity: number;
  consumedValue: number;
};

export function resolveAnalyticsRange(
  query: { from?: string; to?: string },
  now: Date = new Date(),
  timeZone: string = DEFAULT_OUTLET_TIMEZONE,
): AnalyticsRange {
  const to = query.to ?? localIsoDay(now, timeZone);
  const from = query.from ?? addIsoDays(to, -(DEFAULT_RANGE_DAYS - 1));

  const fromMs = Date.parse(from);
  const toMs = Date.parse(to);
  if (Number.isNaN(fromMs) || Number.isNaN(toMs)) {
    throw new BadRequestException('Tanggal tidak valid. Gunakan format YYYY-MM-DD.');
  }
  if (fromMs > toMs) {
    throw new BadRequestException('Tanggal "from" harus sebelum atau sama dengan "to".');
  }
  const spanDays = (toMs - fromMs) / DAY_MS + 1;
  if (spanDays > ANALYTICS_MAX_RANGE_DAYS) {
    throw new BadRequestException(
      `Rentang maksimal ${ANALYTICS_MAX_RANGE_DAYS} hari.`,
    );
  }
  return { from, to };
}

@Injectable()
export class AnalyticsService {
  constructor(private readonly prisma: PrismaService) {}

  /** Timezone outlet dipakai untuk menentukan batas hari pada semua rentang. */
  async getOutletTimeZone(outletId: string): Promise<string> {
    const outlet = await this.prisma.outlet.findUnique({
      where: { id: outletId },
      select: { timezone: true },
    });
    return resolveTimeZone(outlet?.timezone);
  }

  async getSalesDaily(outletId: string, range: AnalyticsRange): Promise<SalesDailyRow[]> {
    // Filter per sisi sebelum join: FULL OUTER JOIN dengan rentang di COALESCE membuat
    // Postgres mengagregasi seluruh view dulu (terukur ~385x lebih lambat di 2 juta baris).
    const rowsQuery = this.prisma.$queryRaw<
      {
        day: string;
        transactions: number;
        units: number;
        gross_amount: number;
        discount_amount: number;
        hpp_known_amount: number | null;
        lines_without_hpp: number;
        refund_amount: number | null;
        refund_count: number | null;
      }[]
    >`
      WITH s AS (
        SELECT v.*
        FROM analytics.v_sales_daily v
        WHERE v.outlet_id = ${outletId}::uuid
          AND v.local_day BETWEEN ${range.from}::date AND ${range.to}::date
      ),
      r AS (
        SELECT v.*
        FROM analytics.v_refund_daily v
        WHERE v.outlet_id = ${outletId}::uuid
          AND v.local_day BETWEEN ${range.from}::date AND ${range.to}::date
      )
      SELECT
        to_char(COALESCE(s.local_day, r.local_day), 'YYYY-MM-DD') AS day,
        COALESCE(s.transactions, 0)::int AS transactions,
        COALESCE(s.units, 0)::int AS units,
        COALESCE(s.gross_amount, 0)::float8 AS gross_amount,
        COALESCE(s.discount_amount, 0)::float8 AS discount_amount,
        s.hpp_known_amount::float8 AS hpp_known_amount,
        COALESCE(s.lines_without_hpp, 0)::int AS lines_without_hpp,
        r.refund_amount::float8 AS refund_amount,
        r.refund_count::int AS refund_count
      FROM s
      FULL OUTER JOIN r
        ON r.outlet_id = s.outlet_id AND r.local_day = s.local_day
      ORDER BY COALESCE(s.local_day, r.local_day)`;

    const [rows, targets] = await Promise.all([
      rowsQuery,
      this.loadRevenueTargets(outletId, range.to),
    ]);

    return rows.map((row) => ({
      day: row.day,
      transactions: row.transactions,
      units: row.units,
      grossAmount: row.gross_amount,
      discountAmount: row.discount_amount,
      hppKnownAmount: row.hpp_known_amount,
      linesWithoutHpp: row.lines_without_hpp,
      refundAmount: row.refund_amount ?? 0,
      refundCount: row.refund_count ?? 0,
      targetAmount: targetAmountForDay(targets, row.day),
    }));
  }

  /**
   * Penjualan per hari dan per jam. Dipakai grafik jam ramai: satu permintaan
   * memberi jendela 7 hari sekaligus, jadi pilihan `hari ini` tidak memanggil
   * ulang.
   */
  async getSalesHourly(
    outletId: string,
    range: AnalyticsRange,
  ): Promise<SalesHourlyRow[]> {
    const rows = await this.prisma.$queryRaw<
      {
        day: string;
        hour: number;
        transactions: number;
        units: number;
        gross_amount: number;
      }[]
    >`
      SELECT
        to_char(f.local_day, 'YYYY-MM-DD') AS day,
        f.local_hour::int AS hour,
        COUNT(DISTINCT f.order_id)::int AS transactions,
        COALESCE(SUM(f.quantity), 0)::int AS units,
        COALESCE(SUM(f.gross_amount), 0)::float8 AS gross_amount
      FROM analytics.fact_sale_line f
      WHERE f.outlet_id = ${outletId}::uuid
        AND f.local_day BETWEEN ${range.from}::date AND ${range.to}::date
        AND NOT EXISTS (
          SELECT 1
          FROM analytics.fact_financial_event e
          WHERE e.outlet_id = f.outlet_id
            AND e.order_id = f.order_id
            AND e.event_type = 'VOID'
        )
      GROUP BY f.local_day, f.local_hour
      ORDER BY f.local_day, f.local_hour`;

    return rows.map((row) => ({
      day: row.day,
      hour: row.hour,
      transactions: row.transactions,
      units: row.units,
      grossAmount: row.gross_amount,
    }));
  }

  /**
   * Pembayaran per hari dan menu terlaris untuk kartu Ringkasan. Pembayaran
   * memakai seluruh rentang; menu memakai 28 hari terakhir di dalam rentang,
   * sesuai keputusan dokumen rencana bagian 11.3.
   */
  async getSalesBreakdown(
    outletId: string,
    range: AnalyticsRange,
  ): Promise<SalesBreakdown> {
    const menuFrom =
      range.from < addIsoDays(range.to, -27)
        ? addIsoDays(range.to, -27)
        : range.from;
    const [paymentRows, menuRows] = await Promise.all([
      this.prisma.$queryRaw<
        {
          day: string;
          method: string;
          transactions: number;
          gross_amount: number;
        }[]
      >`
        SELECT
          to_char(f.local_day, 'YYYY-MM-DD') AS day,
          f.payment_method AS method,
          COUNT(DISTINCT f.order_id)::int AS transactions,
          COALESCE(SUM(f.gross_amount), 0)::float8 AS gross_amount
        FROM analytics.fact_sale_line f
        WHERE f.outlet_id = ${outletId}::uuid
          AND f.local_day BETWEEN ${range.from}::date AND ${range.to}::date
          AND NOT EXISTS (
            SELECT 1
            FROM analytics.fact_financial_event e
            WHERE e.outlet_id = f.outlet_id
              AND e.order_id = f.order_id
              AND e.event_type = 'VOID'
          )
        GROUP BY f.local_day, f.payment_method
        ORDER BY f.local_day, f.payment_method`,
      this.prisma.$queryRaw<
        {
          product_name: string;
          units: number;
          gross_amount: number;
        }[]
      >`
        SELECT
          COALESCE(f.product_name, f.product_id) AS product_name,
          COALESCE(SUM(f.quantity), 0)::int AS units,
          COALESCE(SUM(f.gross_amount), 0)::float8 AS gross_amount
        FROM analytics.fact_sale_line f
        WHERE f.outlet_id = ${outletId}::uuid
          AND f.local_day BETWEEN ${menuFrom}::date AND ${range.to}::date
          AND NOT EXISTS (
            SELECT 1
            FROM analytics.fact_financial_event e
            WHERE e.outlet_id = f.outlet_id
              AND e.order_id = f.order_id
              AND e.event_type = 'VOID'
          )
        GROUP BY COALESCE(f.product_name, f.product_id)
        ORDER BY units DESC, product_name`,
    ]);

    return {
      payments: paymentRows.map((row) => ({
        day: row.day,
        method: row.method === 'QRIS' ? 'QRIS' : 'CASH',
        transactions: row.transactions,
        grossAmount: row.gross_amount,
      })),
      menus: menuRows.map((row) => ({
        productName: row.product_name,
        units: row.units,
        grossAmount: row.gross_amount,
      })),
    };
  }

  /**
   * Dua potongan dengan jam yang sama: `day` dan hari sebelumnya. Dipakai
   * pembanding kartu KPI supaya hari yang belum selesai tidak dibandingkan
   * dengan hari penuh.
   */
  async getSalesComparison(
    outletId: string,
    query: SalesComparisonQuery,
    timeZone: string,
    now: Date = new Date(),
  ): Promise<{
    day: string;
    until: string;
    previousDay: string;
    current: SalesSnapshot;
    previous: SalesSnapshot;
  }> {
    const window = resolveSalesComparison(query, now, timeZone);
    const [current, previous] = await Promise.all([
      this.loadSalesSnapshot(outletId, window.day, window.until, timeZone),
      this.loadSalesSnapshot(
        outletId,
        window.previousDay,
        window.until,
        timeZone,
      ),
    ]);
    return { ...window, current, previous };
  }

  private async loadSalesSnapshot(
    outletId: string,
    day: string,
    until: string,
    timeZone: string,
  ): Promise<SalesSnapshot> {
    // `orders.created_at` memberi ketelitian menit; `local_hour` di warehouse
    // hanya sampai jam, jadi potongan jam yang sama butuh join ke orders.
    const cutoff = new Date(
      zonedDayStart(day, timeZone).getTime() + minutesOfTime(until) * 60_000,
    ).toISOString();
    const rows = await this.prisma.$queryRaw<
      {
        transactions: number;
        units: number;
        gross_amount: number;
        discount_amount: number;
        hpp_known_amount: number | null;
        lines_without_hpp: number;
        refund_amount: number;
        refund_count: number;
      }[]
    >`
      WITH s AS (
        SELECT
          COUNT(DISTINCT f.order_id)::int AS transactions,
          COALESCE(SUM(f.quantity), 0)::int AS units,
          COALESCE(SUM(f.gross_amount), 0)::float8 AS gross_amount,
          COALESCE(SUM(f.discount_amount), 0)::float8 AS discount_amount,
          SUM(f.hpp_amount)::float8 AS hpp_known_amount,
          COUNT(*) FILTER (WHERE f.hpp_amount IS NULL)::int AS lines_without_hpp
        FROM analytics.fact_sale_line f
        JOIN orders o ON o.id = f.order_id AND o.outlet_id = f.outlet_id
        WHERE f.outlet_id = ${outletId}::uuid
          AND f.local_day = ${day}::date
          AND o.created_at <= ${cutoff}::timestamptz
          AND NOT EXISTS (
            SELECT 1
            FROM analytics.fact_financial_event e
            WHERE e.outlet_id = f.outlet_id
              AND e.order_id = f.order_id
              AND e.event_type = 'VOID'
          )
      ),
      r AS (
        SELECT
          COALESCE(SUM(e.amount), 0)::float8 AS refund_amount,
          COUNT(*)::int AS refund_count
        FROM analytics.fact_financial_event e
        WHERE e.outlet_id = ${outletId}::uuid
          AND e.local_day = ${day}::date
          AND e.event_type = 'REFUND'
          AND e.occurred_at <= ${cutoff}::timestamptz
      )
      SELECT s.*, r.refund_amount, r.refund_count
      FROM s, r`;

    const row = rows[0];
    return {
      transactions: row?.transactions ?? 0,
      units: row?.units ?? 0,
      grossAmount: row?.gross_amount ?? 0,
      discountAmount: row?.discount_amount ?? 0,
      hppKnownAmount: row?.hpp_known_amount ?? null,
      linesWithoutHpp: row?.lines_without_hpp ?? 0,
      refundAmount: row?.refund_amount ?? 0,
      refundCount: row?.refund_count ?? 0,
    };
  }

  /**
   * Target yang mungkin berlaku pada rentang ini. Hanya baris sampai `to` yang
   * diambil; target sesudah rentang tidak pernah dipakai.
   */
  private async loadRevenueTargets(
    outletId: string,
    to: string,
  ): Promise<RevenueTargetEntry[]> {
    const rows = await this.prisma.outletRevenueTarget.findMany({
      where: { outletId, effectiveFrom: { lte: new Date(`${to}T00:00:00.000Z`) } },
      orderBy: { effectiveFrom: 'asc' },
      select: { effectiveFrom: true, amount: true },
    });
    return rows.map((row) => ({
      effectiveFrom: row.effectiveFrom.toISOString().slice(0, 10),
      amount: row.amount,
    }));
  }

  async getMenuMonthly(outletId: string, range: AnalyticsRange): Promise<MenuMonthlyRow[]> {
    const rows = await this.prisma.$queryRaw<
      {
        month_start: string;
        product_id: string;
        product_name: string;
        category: string;
        units: number;
        gross_amount: number;
        hpp_known_amount: number | null;
      }[]
    >`
      SELECT
        to_char(v.month_start, 'YYYY-MM-DD') AS month_start,
        v.product_id,
        v.product_name,
        v.category,
        v.units::int AS units,
        v.gross_amount::float8 AS gross_amount,
        v.hpp_known_amount::float8 AS hpp_known_amount
      FROM analytics.v_menu_monthly v
      WHERE v.outlet_id = ${outletId}::uuid
        AND v.month_start BETWEEN date_trunc('month', ${range.from}::date)::date AND ${range.to}::date
      ORDER BY v.month_start, v.units DESC, v.product_name`;

    return rows.map((row) => ({
      monthStart: row.month_start,
      productId: row.product_id,
      productName: row.product_name,
      category: row.category,
      units: row.units,
      grossAmount: row.gross_amount,
      hppKnownAmount: row.hpp_known_amount,
    }));
  }

  async getStockConsumption(
    outletId: string,
    range: AnalyticsRange,
  ): Promise<StockConsumptionRow[]> {
    const rows = await this.prisma.$queryRaw<
      {
        day: string;
        inventory_item_id: string;
        item_code: string | null;
        item_name: string | null;
        base_unit: string | null;
        consumed_quantity: number;
        consumed_value: number;
      }[]
    >`
      SELECT
        to_char(v.local_day, 'YYYY-MM-DD') AS day,
        v.inventory_item_id::text AS inventory_item_id,
        v.item_code,
        v.item_name,
        v.base_unit,
        v.consumed_quantity::float8 AS consumed_quantity,
        v.consumed_value::float8 AS consumed_value
      FROM analytics.v_stock_consumption_daily v
      WHERE v.outlet_id = ${outletId}::uuid
        AND v.local_day BETWEEN ${range.from}::date AND ${range.to}::date
      ORDER BY v.local_day, v.item_code`;

    return rows.map((row) => ({
      day: row.day,
      inventoryItemId: row.inventory_item_id,
      itemCode: row.item_code,
      itemName: row.item_name,
      baseUnit: row.base_unit,
      consumedQuantity: row.consumed_quantity,
      consumedValue: row.consumed_value,
    }));
  }

  /**
   * Pemakaian harian per bahan dari view warehouse. Sparse: hari tanpa konsumsi tidak
   * muncul. Gunakan `toDailySeries` untuk mengisi hari yang kosong.
   */
  async getConsumptionSeries(
    outletId: string,
    inventoryItemId: string,
    range: AnalyticsRange,
  ): Promise<{ day: string; quantity: number }[]> {
    const rows = await this.prisma.$queryRaw<
      { day: string; consumed_quantity: number }[]
    >`
      SELECT
        to_char(v.local_day, 'YYYY-MM-DD') AS day,
        v.consumed_quantity::float8 AS consumed_quantity
      FROM analytics.v_stock_consumption_daily v
      WHERE v.outlet_id = ${outletId}::uuid
        AND v.inventory_item_id = ${inventoryItemId}::uuid
        AND v.local_day BETWEEN ${range.from}::date AND ${range.to}::date
      ORDER BY v.local_day`;

    return rows.map((row) => ({
      day: row.day,
      quantity: row.consumed_quantity,
    }));
  }

  /**
   * Unit menu terjual per hari dari warehouse. Sparse: hari tanpa penjualan
   * tidak muncul dan harus diisi nol sebelum dipakai model.
   */
  async getMenuDailySeries(
    outletId: string,
    range: AnalyticsRange,
  ): Promise<MenuDailyRow[]> {
    const rows = await this.prisma.$queryRaw<
      {
        day: string;
        menu_code: string;
        product_name: string | null;
        units: number;
      }[]
    >`
      SELECT
        to_char(f.local_day, 'YYYY-MM-DD') AS day,
        f.product_id AS menu_code,
        max(f.product_name) AS product_name,
        SUM(f.quantity)::float8 AS units
      FROM analytics.fact_sale_line f
      WHERE f.outlet_id = ${outletId}::uuid
        AND f.local_day BETWEEN ${range.from}::date AND ${range.to}::date
        AND NOT EXISTS (
          SELECT 1
          FROM analytics.fact_financial_event e
          WHERE e.outlet_id = f.outlet_id
            AND e.order_id = f.order_id
            AND e.event_type = 'VOID'
        )
      GROUP BY f.local_day, f.product_id
      ORDER BY f.local_day, f.product_id`;

    return rows.map((row) => ({
      day: row.day,
      menuCode: row.menu_code,
      productName: row.product_name,
      units: row.units,
    }));
  }

  async getFreshness(outletId: string) {
    const rows = await this.prisma.$queryRaw<
      { loaded_through: Date; updated_at: Date }[]
    >`
      SELECT loaded_through, updated_at
      FROM analytics.etl_watermark
      WHERE job_name = ${SALES_WAREHOUSE_JOB} AND outlet_id = ${outletId}::uuid`;
    const row = rows[0];
    // Penanda air ETL selalu bergerak walau tidak ada transaksi baru. Hari
    // penjualan terakhir dipakai aplikasi untuk mengukur umur data.
    const saleDays = await this.prisma.$queryRaw<{ last_sale_day: string | null }[]>`
      SELECT to_char(max(f.local_day), 'YYYY-MM-DD') AS last_sale_day
      FROM analytics.fact_sale_line f
      WHERE f.outlet_id = ${outletId}::uuid`;
    return {
      job: SALES_WAREHOUSE_JOB,
      loadedThrough: row?.loaded_through.toISOString() ?? null,
      lastRunAt: row?.updated_at.toISOString() ?? null,
      lastSaleDay: saleDays[0]?.last_sale_day ?? null,
    };
  }
}
