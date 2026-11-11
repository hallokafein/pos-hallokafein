import { jest } from '@jest/globals';
import { BadRequestException } from '@nestjs/common';
import type { PrismaService } from '../prisma/prisma.service.js';
import {
  ANALYTICS_MAX_RANGE_DAYS,
  AnalyticsService,
  resolveAnalyticsRange,
} from './analytics.service.js';

const OUTLET_ID = '11111111-1111-4111-8111-111111111111';
const RANGE = { from: '2026-10-01', to: '2026-10-31' };

function fakePrisma(rows: unknown[], timezone = 'Asia/Jakarta') {
  const queryRaw = jest.fn<(...args: unknown[]) => Promise<unknown[]>>();
  queryRaw.mockResolvedValue(rows);
  const findUnique = jest.fn<(...args: unknown[]) => Promise<unknown>>();
  findUnique.mockResolvedValue({ timezone });
  return {
    prisma: {
      $queryRaw: queryRaw,
      outlet: { findUnique },
    } as unknown as PrismaService,
    queryRaw,
    findUnique,
  };
}

describe('resolveAnalyticsRange', () => {
  const now = new Date('2026-10-25T08:00:00Z');

  it('defaults to the last 30 days ending today', () => {
    expect(resolveAnalyticsRange({}, now)).toEqual({
      from: '2026-09-26',
      to: '2026-10-25',
    });
  });

  it('uses the outlet timezone so the default range ends on the local day', () => {
    // 25 Oktober 01:30 WIB, tetapi masih 24 Oktober di UTC.
    const justAfterMidnight = new Date('2026-10-24T18:30:00Z');
    expect(
      resolveAnalyticsRange({}, justAfterMidnight, 'Asia/Jakarta'),
    ).toEqual({ from: '2026-09-26', to: '2026-10-25' });
  });

  it('keeps explicit from and to values', () => {
    expect(resolveAnalyticsRange(RANGE, now)).toEqual(RANGE);
  });

  it('rejects a from date after to', () => {
    expect(() =>
      resolveAnalyticsRange({ from: '2026-10-05', to: '2026-10-01' }, now),
    ).toThrow(BadRequestException);
  });

  it('rejects an unparseable date', () => {
    expect(() =>
      resolveAnalyticsRange({ from: '2026-13-45', to: '2026-10-01' }, now),
    ).toThrow(BadRequestException);
  });

  it('rejects ranges longer than the maximum', () => {
    expect(() =>
      resolveAnalyticsRange({ from: '2025-01-01', to: '2026-10-01' }, now),
    ).toThrow(
      new BadRequestException(
        `Rentang maksimal ${ANALYTICS_MAX_RANGE_DAYS} hari.`,
      ),
    );
  });
});

describe('AnalyticsService', () => {
  it('reads the outlet timezone for range boundaries', async () => {
    const { prisma } = fakePrisma([]);
    const service = new AnalyticsService(prisma);

    await expect(service.getOutletTimeZone(OUTLET_ID)).resolves.toBe(
      'Asia/Jakarta',
    );
  });

  it('falls back to the default timezone when the outlet zone is invalid', async () => {
    const { prisma } = fakePrisma([], 'Mars/Phobos');
    const service = new AnalyticsService(prisma);

    await expect(service.getOutletTimeZone(OUTLET_ID)).resolves.toBe(
      'Asia/Jakarta',
    );
  });

  it('filters each side of the sales-daily join before aggregating', async () => {
    const { prisma, queryRaw } = fakePrisma([]);
    const service = new AnalyticsService(prisma);

    await service.getSalesDaily(OUTLET_ID, RANGE);

    const [strings] = queryRaw.mock.calls[0] as unknown as [string[]];
    const sql = strings.join(' ');
    // Satu filter per sisi (sales + refund); filter di hasil join mematikan pushdown.
    expect(sql.match(/local_day BETWEEN/g)).toHaveLength(2);
    expect(sql).not.toContain('COALESCE(s.local_day, r.local_day) BETWEEN');
  });

  it('excludes voided orders from the menu daily series used by sales forecast', async () => {
    const { prisma, queryRaw } = fakePrisma([]);
    const service = new AnalyticsService(prisma);

    await service.getMenuDailySeries(OUTLET_ID, RANGE);

    const [strings] = queryRaw.mock.calls[0] as unknown as [string[]];
    const sql = strings.join(' ');
    expect(sql).toContain('analytics.fact_sale_line');
    expect(sql).toContain('NOT EXISTS');
    expect(sql).toContain("e.event_type = 'VOID'");
  });

  it('maps sales-daily rows and defaults missing refunds to zero', async () => {
    const { prisma, queryRaw } = fakePrisma([
      {
        day: '2026-10-03',
        transactions: 4,
        units: 9,
        gross_amount: 180000,
        discount_amount: 10000,
        hpp_known_amount: 60000,
        lines_without_hpp: 1,
        refund_amount: null,
        refund_count: null,
      },
    ]);
    const service = new AnalyticsService(prisma);

    const rows = await service.getSalesDaily(OUTLET_ID, RANGE);

    expect(rows).toEqual([
      {
        day: '2026-10-03',
        transactions: 4,
        units: 9,
        grossAmount: 180000,
        discountAmount: 10000,
        hppKnownAmount: 60000,
        linesWithoutHpp: 1,
        refundAmount: 0,
        refundCount: 0,
      },
    ]);
    expect(queryRaw).toHaveBeenCalledTimes(1);
    expect(queryRaw.mock.calls[0]).toContain(OUTLET_ID);
  });

  it('returns per-item daily consumption for the requested item only', async () => {
    const ITEM_ID = '22222222-2222-4222-8222-222222222222';
    const { prisma, queryRaw } = fakePrisma([
      { day: '2026-10-02', consumed_quantity: 150 },
      { day: '2026-10-05', consumed_quantity: 75.5 },
    ]);
    const service = new AnalyticsService(prisma);

    const series = await service.getConsumptionSeries(OUTLET_ID, ITEM_ID, RANGE);

    expect(series).toEqual([
      { day: '2026-10-02', quantity: 150 },
      { day: '2026-10-05', quantity: 75.5 },
    ]);
    expect(queryRaw).toHaveBeenCalledTimes(1);
    const args = queryRaw.mock.calls[0];
    expect(args).toContain(OUTLET_ID);
    expect(args).toContain(ITEM_ID);
  });

  it('binds the requested from and to dates as query parameters', async () => {
    const ITEM_ID = '22222222-2222-4222-8222-222222222222';
    const { prisma, queryRaw } = fakePrisma([]);
    const service = new AnalyticsService(prisma);
    const range = { from: '2026-09-28', to: '2026-10-03' };

    await service.getConsumptionSeries(OUTLET_ID, ITEM_ID, range);

    const args = queryRaw.mock.calls[0];
    expect(args).toContain('2026-09-28');
    expect(args).toContain('2026-10-03');
  });

  it('accepts a single-day range and passes both bounds as the same date', async () => {
    const ITEM_ID = '22222222-2222-4222-8222-222222222222';
    const { prisma, queryRaw } = fakePrisma([
      { day: '2026-10-15', consumed_quantity: 12 },
    ]);
    const service = new AnalyticsService(prisma);

    const series = await service.getConsumptionSeries(OUTLET_ID, ITEM_ID, {
      from: '2026-10-15',
      to: '2026-10-15',
    });

    expect(series).toEqual([{ day: '2026-10-15', quantity: 12 }]);
    const args = queryRaw.mock.calls[0];
    expect(args.filter((value) => value === '2026-10-15')).toHaveLength(2);
  });

  it('returns an empty series when the item has no consumption in the range', async () => {
    const ITEM_ID = '22222222-2222-4222-8222-222222222222';
    const { prisma } = fakePrisma([]);
    const service = new AnalyticsService(prisma);

    await expect(
      service.getConsumptionSeries(OUTLET_ID, ITEM_ID, RANGE),
    ).resolves.toEqual([]);
  });

  it('keeps day strings across a month boundary unchanged', async () => {
    const ITEM_ID = '22222222-2222-4222-8222-222222222222';
    const { prisma } = fakePrisma([
      { day: '2026-09-30', consumed_quantity: 5 },
      { day: '2026-10-01', consumed_quantity: 8 },
    ]);
    const service = new AnalyticsService(prisma);

    const series = await service.getConsumptionSeries(OUTLET_ID, ITEM_ID, {
      from: '2026-09-30',
      to: '2026-10-01',
    });

    expect(series).toEqual([
      { day: '2026-09-30', quantity: 5 },
      { day: '2026-10-01', quantity: 8 },
    ]);
  });

  it('keeps null HPP when no line has a cost snapshot', async () => {
    const { prisma } = fakePrisma([
      {
        day: '2026-10-04',
        transactions: 1,
        units: 1,
        gross_amount: 25000,
        discount_amount: 0,
        hpp_known_amount: null,
        lines_without_hpp: 1,
        refund_amount: 25000,
        refund_count: 1,
      },
    ]);
    const service = new AnalyticsService(prisma);

    const [row] = await service.getSalesDaily(OUTLET_ID, RANGE);

    expect(row.hppKnownAmount).toBeNull();
    expect(row.refundAmount).toBe(25000);
    expect(row.refundCount).toBe(1);
  });

  it('maps menu-monthly rows to camelCase with the month start', async () => {
    const { prisma } = fakePrisma([
      {
        month_start: '2026-10-01',
        product_id: 'p-1',
        product_name: 'Kopi Susu',
        category: 'Kopi',
        units: 12,
        gross_amount: 300000,
        hpp_known_amount: 90000,
      },
    ]);
    const service = new AnalyticsService(prisma);

    expect(await service.getMenuMonthly(OUTLET_ID, RANGE)).toEqual([
      {
        monthStart: '2026-10-01',
        productId: 'p-1',
        productName: 'Kopi Susu',
        category: 'Kopi',
        units: 12,
        grossAmount: 300000,
        hppKnownAmount: 90000,
      },
    ]);
  });

  it('maps stock-consumption rows and keeps missing item metadata as null', async () => {
    const { prisma } = fakePrisma([
      {
        day: '2026-10-05',
        inventory_item_id: 'i-1',
        item_code: null,
        item_name: null,
        base_unit: null,
        consumed_quantity: 250,
        consumed_value: 12500,
      },
    ]);
    const service = new AnalyticsService(prisma);

    expect(await service.getStockConsumption(OUTLET_ID, RANGE)).toEqual([
      {
        day: '2026-10-05',
        inventoryItemId: 'i-1',
        itemCode: null,
        itemName: null,
        baseUnit: null,
        consumedQuantity: 250,
        consumedValue: 12500,
      },
    ]);
  });
});
