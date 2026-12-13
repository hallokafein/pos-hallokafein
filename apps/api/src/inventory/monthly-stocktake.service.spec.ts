import { jest } from '@jest/globals';
import { ConflictException } from '@nestjs/common';
import { Prisma } from '../generated/prisma/client.js';
import { MonthlyStocktakeService } from './monthly-stocktake.service.js';

describe('MonthlyStocktakeService', () => {
  const outletFindUnique = jest.fn<(...args: never[]) => Promise<unknown>>();
  const inventoryItemFindMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const inventoryItemFindFirst = jest.fn<(...args: never[]) => Promise<unknown>>();
  const inventoryItemUpdateMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const movementFindMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const movementFindFirst = jest.fn<(...args: never[]) => Promise<unknown>>();
  const stocktakeFindFirst = jest.fn<(...args: never[]) => Promise<unknown>>();
  const stocktakeFindMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const stocktakeCreate = jest.fn<(...args: never[]) => Promise<unknown>>();
  const stocktakeUpdate = jest.fn<(...args: never[]) => Promise<unknown>>();
  const stocktakeLineFindFirst = jest.fn<(...args: never[]) => Promise<unknown>>();
  const stocktakeLineUpdate = jest.fn<(...args: never[]) => Promise<unknown>>();
  const stocktakeEventCreate = jest.fn<(...args: never[]) => Promise<unknown>>();
  const orderFindMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const transaction = jest.fn<(...args: never[]) => Promise<unknown>>();
  const service = new MonthlyStocktakeService({
    outlet: { findUnique: outletFindUnique },
    inventoryItem: {
      findMany: inventoryItemFindMany,
      findFirst: inventoryItemFindFirst,
      updateMany: inventoryItemUpdateMany,
    },
    stockMovement: { findMany: movementFindMany, findFirst: movementFindFirst, create: jest.fn() },
    monthlyStocktake: {
      findFirst: stocktakeFindFirst,
      findMany: stocktakeFindMany,
      create: stocktakeCreate,
      update: stocktakeUpdate,
    },
    monthlyStocktakeLine: {
      findFirst: stocktakeLineFindFirst,
      update: stocktakeLineUpdate,
    },
    monthlyStocktakeEvent: { create: stocktakeEventCreate },
    order: { findMany: orderFindMany },
    $transaction: transaction,
  } as never);

  beforeEach(() => jest.clearAllMocks());

  it('rejects future periods and does not create a draft before the local cutoff', async () => {
    outletFindUnique.mockResolvedValue({ timezone: 'Asia/Jakarta' });
    await expect(service.create('outlet-1', 'user-1', { periodKey: '2099-12' })).rejects.toBeInstanceOf(ConflictException);
    expect(inventoryItemFindMany).not.toHaveBeenCalled();
  });

  it('requires explicit zero counts, each-unit integers, and post-cutoff recount agreement', async () => {
    const cutoffAt = new Date('2000-10-01T00:00:00Z');
    stocktakeFindFirst.mockResolvedValue({ id: 'take-1', status: 'DRAFT', cutoffAt });
    stocktakeLineFindFirst.mockResolvedValue({ baseUnitSnapshot: 'EACH' });
    movementFindMany.mockResolvedValue([{ quantityDelta: new Prisma.Decimal(-2) }]);
    inventoryItemFindFirst.mockResolvedValue({ onHand: new Prisma.Decimal(8) });
    transaction.mockImplementation((...args) => {
      const callback = args[0] as (tx: unknown) => unknown;
      return Promise.resolve(callback({
        monthlyStocktake: { findFirst: stocktakeFindFirst },
        monthlyStocktakeLine: { findFirst: stocktakeLineFindFirst, update: stocktakeLineUpdate },
        monthlyStocktakeEvent: { create: stocktakeEventCreate },
        inventoryItem: { findFirst: inventoryItemFindFirst },
        stockMovement: { findMany: movementFindMany },
      }));
    });
    await expect(service.updateCount('outlet-1', 'user-1', 'take-1', 'item-1', { physicalQuantity: 11 })).rejects.toBeInstanceOf(ConflictException);
    expect(stocktakeLineUpdate).not.toHaveBeenCalled();

    await expect(service.updateCount('outlet-1', 'user-1', 'take-1', 'item-1', { physicalQuantity: 1.5 })).rejects.toThrow('integer');
    expect(stocktakeLineUpdate).not.toHaveBeenCalled();
  });

  it('menerima hitungan bulat walau saldo EACH masih pecahan', async () => {
    const cutoffAt = new Date('2000-10-01T00:00:00Z');
    stocktakeFindFirst.mockResolvedValue({ id: 'take-1', status: 'DRAFT', cutoffAt });
    stocktakeLineFindFirst.mockResolvedValue({ baseUnitSnapshot: 'EACH' });
    movementFindMany.mockResolvedValue([]);
    inventoryItemFindFirst.mockResolvedValue({
      onHand: new Prisma.Decimal('176.72'),
    });
    stocktakeLineUpdate.mockResolvedValue({});
    transaction.mockImplementation((...args) => {
      const callback = args[0] as (tx: unknown) => unknown;
      return Promise.resolve(callback({
        monthlyStocktake: { findFirst: stocktakeFindFirst },
        monthlyStocktakeLine: {
          findFirst: stocktakeLineFindFirst,
          update: stocktakeLineUpdate,
        },
        monthlyStocktakeEvent: { create: stocktakeEventCreate },
        inventoryItem: { findFirst: inventoryItemFindFirst },
        stockMovement: { findMany: movementFindMany },
      }));
    });

    await expect(
      service.updateCount('outlet-1', 'user-1', 'take-1', 'item-1', {
        physicalQuantity: 177,
      }),
    ).resolves.toEqual({});
    expect(stocktakeLineUpdate).toHaveBeenCalledTimes(1);
  });

  it('keeps audit revisions monotonic after prior revisions were superseded', async () => {
    const current = {
      id: 'take-1', outletId: 'outlet-1', periodKey: '2026-09', kind: 'BASELINE', revision: 2,
      status: 'APPROVED', timezoneSnapshot: 'Asia/Jakarta', cutoffAt: new Date('2026-10-01T00:00:00Z'),
      lines: [],
    };
    const replacement = { ...current, id: 'take-3', revision: 4, lines: [] };
    transaction.mockImplementation((...args) => {
      const callback = args[0] as (tx: unknown) => unknown;
      return Promise.resolve(callback({
      monthlyStocktake: {
        findFirst: jest.fn<(...args: never[]) => Promise<unknown>>()
          .mockResolvedValueOnce(current)
          .mockResolvedValueOnce(null),
        findMany: jest.fn<(...args: never[]) => Promise<unknown>>().mockResolvedValue([{ revision: 3 }]),
        create: jest.fn<(...args: never[]) => Promise<unknown>>().mockResolvedValue(replacement),
        update: jest.fn<(...args: never[]) => Promise<unknown>>().mockResolvedValue({}),
      },
      monthlyStocktakeEvent: { create: jest.fn<(...args: never[]) => Promise<unknown>>().mockResolvedValue({}) },
      }));
    });
    const result = await service.reopen('outlet-1', 'owner-1', 'take-1', { reason: 'Fix count' });
    expect(result.revision).toBe(4);
  });

  it('returns provisional/not-available status until an approved period exists', async () => {
    outletFindUnique.mockResolvedValue({ timezone: 'Asia/Jakarta' });
    stocktakeFindFirst.mockResolvedValue(null);
    await expect(service.report('outlet-1', '2026-09')).resolves.toMatchObject({
      periodKey: '2026-09', status: 'NOT_AVAILABLE', items: [],
    });
  });

  it('uses approved closing values and historical transaction components in COGS report', async () => {
    const closeLine = {
      inventoryItemId: 'item-1', itemCodeSnapshot: 'MILK', itemNameSnapshot: 'Milk',
      categorySnapshot: 'Dairy', baseUnitSnapshot: 'MILLILITER', bookQuantity: new Prisma.Decimal(120),
      unitCostSnapshot: new Prisma.Decimal(2), bookValue: new Prisma.Decimal(240), costKnownSnapshot: true,
      countAtCutoff: new Prisma.Decimal(100), closingValue: new Prisma.Decimal(200),
    };
    outletFindUnique.mockResolvedValue({ timezone: 'Asia/Jakarta' });
    stocktakeFindFirst
      .mockResolvedValueOnce({
        id: 'close-september', kind: 'BASELINE', periodKey: '2026-09', revision: 1,
        cutoffAt: new Date('2026-10-01T00:00:00Z'), approvedAt: new Date('2026-10-02T00:00:00Z'),
        approvedBy: { id: 'owner-1', name: 'Owner' }, lines: [closeLine],
      })
      .mockResolvedValueOnce(null);
    movementFindMany.mockResolvedValue([
      { inventoryItemId: 'item-1', kind: 'RECEIPT', quantityDelta: new Prisma.Decimal(20), valueDelta: new Prisma.Decimal(40) },
      { inventoryItemId: 'item-1', kind: 'WASTE', quantityDelta: new Prisma.Decimal(-2), valueDelta: new Prisma.Decimal(-4) },
    ]);
    orderFindMany.mockResolvedValue([{
      lines: [{ quantity: 2, hppSnapshot: 20, recipeSnapshotKnown: true, transactionComponents: [
        { inventoryItemId: 'item-1', totalQuantity: new Prisma.Decimal(10), unitCostSnapshot: new Prisma.Decimal(2) },
      ] }],
    }]);
    const result = await service.report('outlet-1', '2026-09');
    expect(result.totals).toMatchObject({ openingValue: null, receiptsValue: 40, closingValue: 200, cogsActual: null, theoreticalHpp: 40 });
    expect(result.items[0]).toMatchObject({ theoreticalUsageQuantity: 10, theoreticalUsageValue: 20, wasteValue: 4, costKnown: true });
  });
});
