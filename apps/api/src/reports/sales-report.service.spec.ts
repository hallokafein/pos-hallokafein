import { jest } from '@jest/globals';
import { BadRequestException, ForbiddenException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service.js';
import { SalesReportService } from './sales-report.service.js';
import { SalesReportController } from './sales-report.controller.js';
import { OwnerGuard } from '../auth/owner.guard.js';

describe('SalesReportService', () => {
  const outletFindUnique = jest.fn<(...args: never[]) => Promise<unknown>>();
  const orderFindMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const orderFindFirst = jest.fn<(...args: never[]) => Promise<unknown>>();
  const movementFindMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const service = new SalesReportService({
    outlet: { findUnique: outletFindUnique },
    order: { findMany: orderFindMany, findFirst: orderFindFirst },
    stockMovement: { findMany: movementFindMany },
  } as unknown as PrismaService);

  beforeEach(() => {
    jest.clearAllMocks();
    outletFindUnique.mockResolvedValue({
      id: 'outlet-1',
      timezone: 'Asia/Jakarta',
    });
    movementFindMany.mockResolvedValue([]);
    orderFindFirst.mockResolvedValue(null);
  });

  it('returns a Barista-safe summary without Owner financial analysis', async () => {
    orderFindMany.mockResolvedValueOnce([
      {
        id: 'order-cash',
        createdAt: new Date('2026-10-09T04:00:00Z'),
        fulfillmentStatus: 'COMPLETED',
        paymentMethod: 'CASH',
        subtotalAmount: 1000,
        discountAmount: 0,
        roundingAdjustment: -110,
        totalAmount: 1000,
        financialEvents: [],
        lines: [
          {
            id: 'line-1',
            name: 'Latte',
            productId: 'latte',
            quantity: 2,
            total: 1000,
            discountAmount: 0,
            categorySnapshot: 'Coffee',
            hppSnapshot: 300,
            recipeSnapshot: [],
          },
        ],
      },
      {
        id: 'order-qris',
        createdAt: new Date('2026-10-09T05:00:00Z'),
        fulfillmentStatus: 'PROCESSING',
        paymentMethod: 'QRIS',
        subtotalAmount: 500,
        discountAmount: 0,
        roundingAdjustment: 45,
        totalAmount: 600,
        financialEvents: [],
        lines: [
          {
            id: 'line-2',
            name: 'Tea',
            productId: 'tea',
            quantity: 1,
            total: 500,
            discountAmount: 0,
            categorySnapshot: null,
            hppSnapshot: null,
            recipeSnapshot: [],
          },
        ],
      },
      {
        id: 'order-void',
        createdAt: new Date('2026-10-09T06:00:00Z'),
        fulfillmentStatus: 'PROCESSING',
        paymentMethod: 'CASH',
        subtotalAmount: 800,
        discountAmount: 0,
        roundingAdjustment: -88,
        totalAmount: 1000,
        financialEvents: [
          {
            type: 'VOID',
            amount: 888,
            allocations: [],
            occurredAt: new Date(),
          },
        ],
        lines: [],
      },
    ]);

    const result = await service.getReport(
      'outlet-1',
      { from: '2026-10-09', to: '2026-10-09' },
      false,
    );
    expect(result.summary.transactions).toBe(2);
    expect(result.summary.roundingAdjustment).toBe(-65);
    expect(result.summary.payments).toEqual({
      total: 1600,
      cash: { count: 1, amount: 1000 },
      qris: {
        count: 1,
        amount: 600,
        label: 'QRIS dicatat manual — belum terverifikasi',
      },
    });
    expect(result.operational.products).toEqual(
      expect.arrayContaining([
        { name: 'Latte', productId: 'latte', units: 2 },
        { name: 'Tea', productId: 'tea', units: 1 },
      ]),
    );
    expect('owner' in result).toBe(false);
    expect(movementFindMany).not.toHaveBeenCalled();
    expect(orderFindMany).toHaveBeenCalledTimes(1);
    expect(orderFindMany.mock.calls[0]?.[0]).toMatchObject({
      where: {
        outletId: 'outlet-1',
        createdAt: { gte: expect.any(Date), lt: expect.any(Date) },
      },
    });
    const query = orderFindMany.mock.calls[0]?.[0] as {
      where: { createdAt: { gte: Date; lt: Date } };
    };
    expect(query.where.createdAt.gte.toISOString()).toBe(
      '2026-10-08T17:00:00.000Z',
    );
    expect(query.where.createdAt.lt.toISOString()).toBe(
      '2026-10-09T17:00:00.000Z',
    );
    expect(result.period.timezone).toBe('Asia/Jakarta');
    expect(result.operational.trendInterval).toBe('day');
    expect(result.operational.trend).toEqual([
      {
        date: '2026-10-09',
        label: '2026-10-09',
        gross: 1600,
        refunds: 0,
        net: 1600,
        transactions: 2,
        units: 3,
      },
    ]);
    expect(result.operational.products).toEqual([
      { productId: 'latte', name: 'Latte', units: 2 },
      { productId: 'tea', name: 'Tea', units: 1 },
    ]);
  });

  it('adds Owner analysis and includes equal-period baseline only for owner requests', async () => {
    orderFindMany
      .mockResolvedValueOnce([
        { id: 'prior', totalAmount: 1000, financialEvents: [] },
      ])
      .mockResolvedValueOnce([
        {
          id: 'order-1',
          createdAt: new Date('2026-10-09T04:00:00Z'),
          fulfillmentStatus: 'COMPLETED',
          paymentMethod: 'CASH',
          subtotalAmount: 1000,
          discountAmount: 0,
          roundingAdjustment: 0,
          totalAmount: 1000,
          financialEvents: [],
          lines: [
            {
              id: 'line-1',
              name: 'Latte',
              productId: 'latte',
              quantity: 2,
              total: 1000,
              discountAmount: 0,
              categorySnapshot: 'Coffee',
              hppSnapshot: 300,
              recipeSnapshot: [],
            },
          ],
        },
      ]);
    movementFindMany.mockResolvedValueOnce([]);

    const result = await service.getReport(
      'outlet-1',
      { from: '2026-10-09', to: '2026-10-09' },
      true,
    );
    const owner = (
      result as unknown as {
        owner: {
          revenue: Record<string, number>;
          averageOrderValue: number | null;
          growth: { percent: number | null };
          categories: Array<Record<string, unknown>>;
          products: Array<Record<string, unknown>>;
          hours: Array<Record<string, unknown>>;
          weekdays: Array<Record<string, unknown>>;
          inventoryVsSales: Array<Record<string, unknown>>;
        };
      }
    ).owner;
    expect(owner.revenue).toEqual({
      gross: 1000,
      roundingAdjustment: 0,
      refunds: 0,
      net: 1000,
      voided: 0,
    });
    expect(owner.averageOrderValue).toBe(1000);
    expect(owner.growth.percent).toBe(0);
    expect(orderFindMany.mock.calls[0]?.[0]).toMatchObject({
      where: {
        outletId: 'outlet-1',
        createdAt: { gte: expect.any(Date), lt: expect.any(Date) },
      },
      take: 50_001,
    });
    expect(owner.categories).toEqual([
      { category: 'Coffee', units: 2, gross: 1000, net: 1000 },
    ]);
    expect(owner.products[0]).toMatchObject({
      grossProfit: 400,
      marginPercent: expect.any(Number),
    });
    expect(owner.products[0]?.hppCoverage).toBe(1);
    expect(
      owner.hours.filter((row) => (row['transactions'] as number) > 0),
    ).toEqual([{ hour: 11, transactions: 1, units: 2, gross: 1000, net: 1000 }]);
    expect(owner.weekdays).toEqual([
      { weekday: 'Fri', transactions: 1, units: 2, gross: 1000, net: 1000 },
    ]);
    expect(owner.inventoryVsSales).toEqual([]);
    expect(orderFindMany).toHaveBeenCalledTimes(2);
    expect(movementFindMany).toHaveBeenCalledTimes(1);
  });

  it('reconciles theoretical snapshots separately from sale, waste, adjustment, and receipt ledger entries', async () => {
    orderFindMany.mockResolvedValueOnce([]).mockResolvedValueOnce([
      {
        id: 'order-1',
        createdAt: new Date('2026-10-09T04:00:00Z'),
        fulfillmentStatus: 'COMPLETED',
        paymentMethod: 'CASH',
        subtotalAmount: 100,
        discountAmount: 0,
        totalAmount: 111,
        financialEvents: [],
        lines: [],
      },
    ]);
    movementFindMany.mockResolvedValueOnce([
      {
        id: 'sale',
        createdAt: new Date('2026-10-09T05:00:00Z'),
        kind: 'SALE_CONSUMPTION',
        quantityDelta: -32,
        valueDelta: -3.2,
        inventoryItem: {
          id: 'beans',
          name: 'Beans',
          code: 'BEAN',
          baseUnit: 'GRAM',
        },
        orderLine: {
          recipeSnapshotKnown: true,
          transactionComponents: [
            { inventoryItemId: 'beans', totalQuantity: 36 },
          ],
        },
      },
      {
        id: 'waste',
        createdAt: new Date('2026-10-09T05:01:00Z'),
        kind: 'WASTE',
        quantityDelta: -5,
        valueDelta: -0.5,
        inventoryItem: {
          id: 'beans',
          name: 'Beans',
          code: 'BEAN',
          baseUnit: 'GRAM',
        },
        orderLine: null,
      },
      {
        id: 'adjustment',
        createdAt: new Date('2026-10-09T05:02:00Z'),
        kind: 'ADJUSTMENT',
        quantityDelta: 2,
        valueDelta: 0.2,
        inventoryItem: {
          id: 'beans',
          name: 'Beans',
          code: 'BEAN',
          baseUnit: 'GRAM',
        },
        orderLine: null,
      },
      {
        id: 'receipt',
        createdAt: new Date('2026-10-09T05:03:00Z'),
        kind: 'RECEIPT',
        quantityDelta: 100,
        valueDelta: 10,
        inventoryItem: {
          id: 'beans',
          name: 'Beans',
          code: 'BEAN',
          baseUnit: 'GRAM',
        },
        orderLine: null,
      },
    ]);

    const result = await service.getReport(
      'outlet-1',
      { from: '2026-10-09', to: '2026-10-09' },
      true,
    );
    const owner = (
      result as { owner: { inventoryVsSales: Array<Record<string, unknown>> } }
    ).owner;
    expect(owner.inventoryVsSales[0]).toMatchObject({
      inventoryItemId: 'beans',
      theoreticalUsage: 36,
      actualSaleConsumption: 32,
      variance: -4,
      waste: 5,
      adjustment: 2,
      receipts: 100,
      saleConsumptionValue: 3.2,
      wasteValue: 0.5,
      adjustmentValue: 0.2,
      receiptValue: 10,
      recordedMovementValue: 13.9,
    });
  });

  it('allows Owner analysis only on the guarded endpoint and scopes by session outlet', async () => {
    const controller = new SalesReportController(service);
    const identity = {
      outletId: 'session-outlet',
      role: 'BARISTA' as 'BARISTA' | 'OWNER',
      ownerModeExpiresAt: null as Date | null,
    };
    const request = { identity } as never;
    const summarySpy = jest
      .spyOn(service, 'getReport')
      .mockResolvedValue({} as never);

    await controller.getSummary(request, {});
    expect(summarySpy).toHaveBeenLastCalledWith('session-outlet', {}, false);

    const guard = new OwnerGuard();
    const context = {
      switchToHttp: () => ({ getRequest: () => request }),
    } as never;
    expect(() => guard.canActivate(context)).toThrow(ForbiddenException);

    identity.role = 'OWNER';
    identity.ownerModeExpiresAt = new Date(Date.now() + 60_000);
    expect(guard.canActivate(context)).toBe(true);
    await controller.getOwnerAnalysis(request, {});
    expect(summarySpy).toHaveBeenLastCalledWith('session-outlet', {}, true);
    summarySpy.mockRestore();
  });

  it('aggregates all-history across cursor pages and chooses adaptive monthly buckets', async () => {
    const oldDate = new Date('2023-01-10T04:00:00Z');
    orderFindFirst.mockResolvedValueOnce({ createdAt: oldDate });
    const firstPage = Array.from({ length: 1_000 }, (_, index) => ({
      id: `a-${index.toString().padStart(4, '0')}`,
      createdAt: oldDate,
      fulfillmentStatus: 'COMPLETED',
      paymentMethod: 'CASH',
      subtotalAmount: 100,
      discountAmount: 0,
      totalAmount: 100,
      financialEvents: [],
      lines: [
        {
          id: `line-a-${index}`,
          name: 'Latte',
          productId: 'latte',
          quantity: 2,
          total: 100,
          discountAmount: 0,
          categorySnapshot: 'Coffee',
          hppSnapshot: 30,
          recipeSnapshot: [],
        },
      ],
    }));
    const secondPage = Array.from({ length: 1_000 }, (_, index) => ({
      id: `a-${(index + 1_000).toString().padStart(4, '0')}`,
      createdAt: oldDate,
      fulfillmentStatus: 'COMPLETED',
      paymentMethod: 'CASH',
      subtotalAmount: 100,
      discountAmount: 0,
      totalAmount: 100,
      financialEvents: [],
      lines: [
        {
          id: `line-b-${index}`,
          name: 'Latte',
          productId: 'latte',
          quantity: 2,
          total: 100,
          discountAmount: 0,
          categorySnapshot: 'Coffee',
          hppSnapshot: 30,
          recipeSnapshot: [],
        },
      ],
    }));
    orderFindMany
      .mockResolvedValueOnce(firstPage)
      .mockResolvedValueOnce(secondPage)
      .mockResolvedValueOnce([]);

    const result = await service.getReport(
      'outlet-1',
      { allHistory: 'true' },
      false,
    );

    expect(orderFindFirst).toHaveBeenCalledWith(
      expect.objectContaining({
        where: { outletId: 'outlet-1' },
      }),
    );
    expect(orderFindMany).toHaveBeenCalledTimes(3);
    expect((orderFindMany.mock.calls[0]?.[0] as { take: number }).take).toBe(
      1_000,
    );
    expect((orderFindMany.mock.calls[1]?.[0] as { take: number }).take).toBe(
      1_000,
    );
    expect((orderFindMany.mock.calls[2]?.[0] as { take: number }).take).toBe(
      1_000,
    );
    expect(secondPage).toHaveLength(1_000);
    expect(result.summary.transactions).toBe(2000);
    expect(
      (orderFindMany.mock.calls[1]?.[0] as { where: { OR: unknown[] } }).where
        .OR,
    ).toEqual([
      { createdAt: { gt: oldDate } },
      { createdAt: oldDate, id: { gt: 'a-0999' } },
    ]);
    expect(result.operational.trendInterval).toBe('month');
    expect(result.operational.trend).toEqual([
      expect.objectContaining({
        date: '2023-01-01',
        transactions: 2000,
        units: 4000,
      }),
    ]);
    expect(result.operational.products).toEqual([
      { productId: 'latte', name: 'Latte', units: 4000 },
    ]);
    expect('owner' in result).toBe(false);
    expect(result.period.localFrom).toBe('2023-01-10');
  });

  it('rejects all-history when combined with dates', async () => {
    await expect(
      service.getReport(
        'outlet-1',
        {
          allHistory: 'true',
          from: '2026-10-01',
          to: '2026-10-02',
        },
        false,
      ),
    ).rejects.toBeInstanceOf(BadRequestException);
    expect(orderFindMany).not.toHaveBeenCalled();
    expect(orderFindFirst).not.toHaveBeenCalled();
  });

  it('validates paired, valid, ordered, bounded date ranges before querying data', async () => {
    await expect(
      service.getReport('outlet-1', { from: '2026-10-01' }, false),
    ).rejects.toBeInstanceOf(BadRequestException);
    await expect(
      service.getReport(
        'outlet-1',
        { from: '2026-02-30', to: '2026-03-01' },
        false,
      ),
    ).rejects.toBeInstanceOf(BadRequestException);
    await expect(
      service.getReport(
        'outlet-1',
        { from: '2026-10-02', to: '2026-10-01' },
        false,
      ),
    ).rejects.toBeInstanceOf(BadRequestException);
    await expect(
      service.getReport(
        'outlet-1',
        { from: '2025-01-01', to: '2026-01-02' },
        false,
      ),
    ).rejects.toBeInstanceOf(BadRequestException);
    expect(orderFindMany).not.toHaveBeenCalled();
  });
});
