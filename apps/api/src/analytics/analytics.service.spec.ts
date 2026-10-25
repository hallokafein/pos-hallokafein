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

function fakePrisma(rows: unknown[]) {
  const queryRaw = jest.fn<(...args: unknown[]) => Promise<unknown[]>>();
  queryRaw.mockResolvedValue(rows);
  return {
    prisma: { $queryRaw: queryRaw } as unknown as PrismaService,
    queryRaw,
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
