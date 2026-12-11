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

function fakePrisma(
  rows: unknown[],
  timezone = 'Asia/Jakarta',
  targets: unknown[] = [],
) {
  const queryRaw = jest.fn<(...args: unknown[]) => Promise<unknown[]>>();
  queryRaw.mockResolvedValue(rows);
  const findUnique = jest.fn<(...args: unknown[]) => Promise<unknown>>();
  findUnique.mockResolvedValue({ timezone });
  const targetFindMany = jest.fn<(...args: unknown[]) => Promise<unknown[]>>();
  targetFindMany.mockResolvedValue(targets);
  return {
    prisma: {
      $queryRaw: queryRaw,
      outlet: { findUnique },
      outletRevenueTarget: { findMany: targetFindMany },
    } as unknown as PrismaService,
    queryRaw,
    findUnique,
    targetFindMany,
  };
}

const dailyRow = (day: string) => ({
  day,
  transactions: 1,
  units: 1,
  gross_amount: 50000,
  discount_amount: 0,
  hpp_known_amount: null,
  lines_without_hpp: 0,
  refund_amount: null,
  refund_count: null,
});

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
        targetAmount: null,
      },
    ]);
    expect(queryRaw).toHaveBeenCalledTimes(1);
    expect(queryRaw.mock.calls[0]).toContain(OUTLET_ID);
  });

  it('attaches the target that was valid on each day', async () => {
    const { prisma } = fakePrisma(
      [dailyRow('2026-10-03'), dailyRow('2026-10-06')],
      'Asia/Jakarta',
      [
        { effectiveFrom: new Date('2026-10-01T00:00:00.000Z'), amount: 1_000_000 },
        { effectiveFrom: new Date('2026-10-05T00:00:00.000Z'), amount: 2_000_000 },
      ],
    );
    const service = new AnalyticsService(prisma);

    const rows = await service.getSalesDaily(OUTLET_ID, RANGE);

    expect(rows.map((row) => row.targetAmount)).toEqual([1_000_000, 2_000_000]);
  });

  it('leaves targetAmount null when no target covers the day', async () => {
    const { prisma } = fakePrisma([dailyRow('2026-10-03')], 'Asia/Jakarta', [
      { effectiveFrom: new Date('2026-10-10T00:00:00.000Z'), amount: 1_000_000 },
    ]);
    const service = new AnalyticsService(prisma);

    const [row] = await service.getSalesDaily(OUTLET_ID, RANGE);

    expect(row.targetAmount).toBeNull();
  });

  it('reads only targets up to the end of the requested range', async () => {
    const { prisma, targetFindMany } = fakePrisma([]);
    const service = new AnalyticsService(prisma);

    await service.getSalesDaily(OUTLET_ID, RANGE);

    const [args] = targetFindMany.mock.calls[0] as unknown as [
      { where: { outletId: string; effectiveFrom: { lte: Date } } },
    ];
    expect(args.where.outletId).toBe(OUTLET_ID);
    expect(args.where.effectiveFrom.lte.toISOString()).toBe(
      '2026-10-31T00:00:00.000Z',
    );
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

  it('maps hourly sales rows and scopes them to the outlet and range', async () => {
    const { prisma, queryRaw } = fakePrisma([
      {
        day: '2026-10-26',
        hour: 4,
        transactions: 5,
        units: 5,
        gross_amount: 257143,
      },
    ]);
    const service = new AnalyticsService(prisma);

    await expect(service.getSalesHourly(OUTLET_ID, RANGE)).resolves.toEqual([
      {
        day: '2026-10-26',
        hour: 4,
        transactions: 5,
        units: 5,
        grossAmount: 257143,
      },
    ]);
    const [strings] = queryRaw.mock.calls[0] as unknown as [string[]];
    expect(strings.join(' ')).toContain('GROUP BY f.local_day, f.local_hour');
  });

  describe('getSalesBreakdown', () => {
    const paymentRows = [
      {
        day: '2026-12-10',
        method: 'CASH',
        transactions: 14,
        gross_amount: 420000,
      },
      {
        day: '2026-12-10',
        method: 'QRIS',
        transactions: 10,
        gross_amount: 324000,
      },
    ];

    it('maps payment and menu rows to their response shape', async () => {
      const { prisma, queryRaw } = fakePrisma([]);
      queryRaw
        .mockResolvedValueOnce(paymentRows)
        .mockResolvedValueOnce([
          {
            product_name: 'Es Kopi Susu',
            units: 320,
            gross_amount: 320000,
          },
        ]);
      const service = new AnalyticsService(prisma);

      await expect(
        service.getSalesBreakdown(OUTLET_ID, RANGE),
      ).resolves.toEqual({
        payments: [
          {
            day: '2026-12-10',
            method: 'CASH',
            transactions: 14,
            grossAmount: 420000,
          },
          {
            day: '2026-12-10',
            method: 'QRIS',
            transactions: 10,
            grossAmount: 324000,
          },
        ],
        menus: [
          { productName: 'Es Kopi Susu', units: 320, grossAmount: 320000 },
        ],
      });
      expect(queryRaw).toHaveBeenCalledTimes(2);
    });

    it('excludes voided orders from both queries', async () => {
      const { prisma, queryRaw } = fakePrisma([]);
      const service = new AnalyticsService(prisma);

      await service.getSalesBreakdown(OUTLET_ID, RANGE);

      const calls = queryRaw.mock.calls as unknown as [string[], ...unknown[]][];
      expect(calls).toHaveLength(2);
      for (const [strings] of calls) {
        const sql = strings.join(' ');
        expect(sql).toContain('analytics.fact_sale_line');
        expect(sql).toContain('NOT EXISTS');
        expect(sql).toContain('analytics.fact_financial_event');
        expect(sql).toContain("e.event_type = 'VOID'");
      }
    });

    it('limits the menu window to the last 28 days of the range', async () => {
      const { prisma, queryRaw } = fakePrisma([]);
      const service = new AnalyticsService(prisma);

      // 30 hari: 2026-09-26 sampai 2026-10-25. Menu mulai 28 hari sebelum to.
      await service.getSalesBreakdown(OUTLET_ID, {
        from: '2026-09-26',
        to: '2026-10-25',
      });

      const calls = queryRaw.mock.calls as unknown as [string[], ...unknown[]][];
      expect(calls[0].slice(1)).toEqual([
        OUTLET_ID,
        '2026-09-26',
        '2026-10-25',
      ]);
      expect(calls[1].slice(1)).toEqual([
        OUTLET_ID,
        '2026-09-28',
        '2026-10-25',
      ]);
    });

    it('keeps from when the range is shorter than 28 days', async () => {
      const { prisma, queryRaw } = fakePrisma([]);
      const service = new AnalyticsService(prisma);

      await service.getSalesBreakdown(OUTLET_ID, {
        from: '2026-10-20',
        to: '2026-10-25',
      });

      const calls = queryRaw.mock.calls as unknown as [string[], ...unknown[]][];
      expect(calls[1].slice(1)).toEqual([
        OUTLET_ID,
        '2026-10-20',
        '2026-10-25',
      ]);
    });

    it('groups payments by day and method', async () => {
      const { prisma, queryRaw } = fakePrisma([]);
      const service = new AnalyticsService(prisma);

      await service.getSalesBreakdown(OUTLET_ID, RANGE);

      const [strings] = queryRaw.mock.calls[0] as unknown as [string[]];
      expect(strings.join(' ')).toContain(
        'GROUP BY f.local_day, f.payment_method',
      );
    });
  });

  describe('getSalesComparison', () => {
    const snapshotRow = {
      transactions: 24,
      units: 38,
      gross_amount: 800000,
      discount_amount: 0,
      hpp_known_amount: 380000,
      lines_without_hpp: 3,
      refund_amount: 56000,
      refund_count: 1,
    };

    const cutoffOf = (call: unknown[]): number => {
      const iso = (call.slice(1) as unknown[]).find(
        (value) => typeof value === 'string' && value.endsWith('Z'),
      ) as string;
      return Date.parse(iso);
    };

    it('reads today and yesterday at the same clock', async () => {
      const { prisma, queryRaw } = fakePrisma([snapshotRow]);
      const service = new AnalyticsService(prisma);

      const result = await service.getSalesComparison(
        OUTLET_ID,
        {},
        'Asia/Jakarta',
        new Date('2026-12-10T03:32:00Z'),
      );

      expect(result.day).toBe('2026-12-10');
      expect(result.until).toBe('10:32');
      expect(result.previousDay).toBe('2026-12-09');
      expect(result.current).toEqual({
        transactions: 24,
        units: 38,
        grossAmount: 800000,
        discountAmount: 0,
        hppKnownAmount: 380000,
        linesWithoutHpp: 3,
        refundAmount: 56000,
        refundCount: 1,
      });

      // Dua potongan, tepat 24 jam terpisah.
      const calls = queryRaw.mock.calls as unknown as unknown[][];
      expect(calls).toHaveLength(2);
      expect(
        Math.abs(cutoffOf(calls[1]) - cutoffOf(calls[0])),
      ).toBe(24 * 60 * 60 * 1000);
      const days = calls.map((call) => (call.slice(1) as unknown[])[1]);
      expect(days).toEqual(expect.arrayContaining(['2026-12-10', '2026-12-09']));
    });

    it('returns zeros when a day has no sales yet', async () => {
      const { prisma } = fakePrisma([]);
      const service = new AnalyticsService(prisma);

      const result = await service.getSalesComparison(
        OUTLET_ID,
        { day: '2026-12-10', until: '09:00' },
        'Asia/Jakarta',
      );

      expect(result.current).toEqual({
        transactions: 0,
        units: 0,
        grossAmount: 0,
        discountAmount: 0,
        hppKnownAmount: null,
        linesWithoutHpp: 0,
        refundAmount: 0,
        refundCount: 0,
      });
      expect(result.previous).toEqual(result.current);
    });
  });

  describe('getFreshness', () => {
    const marker = {
      loaded_through: new Date('2026-12-11T06:00:00.000Z'),
      updated_at: new Date('2026-12-11T06:00:05.000Z'),
    };

    function serviceWith(markerRows: unknown[], saleDayRows: unknown[]) {
      const queryRaw = jest.fn<(...args: unknown[]) => Promise<unknown[]>>();
      queryRaw
        .mockResolvedValueOnce(markerRows)
        .mockResolvedValueOnce(saleDayRows);
      return new AnalyticsService({
        $queryRaw: queryRaw,
      } as unknown as PrismaService);
    }

    it('reports the last sale day next to the ETL marker', async () => {
      const service = serviceWith([marker], [{ last_sale_day: '2026-11-04' }]);

      await expect(service.getFreshness(OUTLET_ID)).resolves.toEqual({
        job: 'sales_warehouse',
        loadedThrough: '2026-12-11T06:00:00.000Z',
        lastRunAt: '2026-12-11T06:00:05.000Z',
        lastSaleDay: '2026-11-04',
      });
    });

    it('reports a null last sale day when the warehouse has no sales', async () => {
      const service = serviceWith([marker], [{ last_sale_day: null }]);

      await expect(service.getFreshness(OUTLET_ID)).resolves.toMatchObject({
        lastSaleDay: null,
      });
    });
  });
});
