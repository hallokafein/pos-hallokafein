import { jest } from '@jest/globals';
import type { PrismaService } from '../prisma/prisma.service.js';
import { RestockService } from './restock.service.js';

const OUTLET_ID = '11111111-1111-4111-8111-111111111111';
// 25 Oktober 2026 15:00 WIB (08:00 UTC).
const NOW = new Date('2026-10-25T08:00:00Z');

const ITEM = {
  id: 'item-1',
  code: 'SUSU-01',
  name: 'Susu full cream',
  baseUnit: 'MILLILITER',
  isActive: true,
  onHand: 1000,
  reservedQuantity: 0,
  reorderLevel: 2000,
  averageUnitCost: 0.02,
};

function setup(
  options: { timezone?: string; consumption?: unknown[]; items?: unknown[] } = {},
) {
  const findUnique = jest.fn<(...args: unknown[]) => Promise<unknown>>();
  findUnique.mockResolvedValue({
    timezone: options.timezone ?? 'Asia/Jakarta',
  });
  const findMany = jest.fn<(...args: unknown[]) => Promise<unknown[]>>();
  findMany.mockResolvedValue(options.items ?? [ITEM]);
  const groupBy = jest.fn<(...args: unknown[]) => Promise<unknown[]>>();
  groupBy.mockResolvedValue(options.consumption ?? []);
  const prisma = {
    outlet: { findUnique },
    inventoryItem: { findMany },
    stockMovement: { groupBy },
  } as unknown as PrismaService;
  return { service: new RestockService(prisma), groupBy, findMany };
}

describe('RestockService', () => {
  it('sums consumption over the last 28 complete local days, not the running day', async () => {
    const { service, groupBy } = setup();

    await service.getSuggestions(OUTLET_ID, NOW);

    expect(groupBy).toHaveBeenCalledTimes(1);
    const [args] = groupBy.mock.calls[0] as unknown as [
      { where: { createdAt: { gte: Date; lt: Date } } },
    ];
    // 27 September 00:00 WIB s.d. 25 Oktober 00:00 WIB (28 hari penuh).
    expect(args.where.createdAt.gte.toISOString()).toBe(
      '2026-09-26T17:00:00.000Z',
    );
    expect(args.where.createdAt.lt.toISOString()).toBe(
      '2026-10-24T17:00:00.000Z',
    );
  });

  it('falls back to the default timezone when the outlet zone is unknown', async () => {
    const { service, groupBy } = setup({ timezone: 'Mars/Phobos' });

    await service.getSuggestions(OUTLET_ID, NOW);

    const [args] = groupBy.mock.calls[0] as unknown as [
      { where: { createdAt: { lt: Date } } },
    ];
    expect(args.where.createdAt.lt.toISOString()).toBe(
      '2026-10-24T17:00:00.000Z',
    );
  });

  it('lists usage for every active item, including items with no consumption', async () => {
    const { service } = setup({
      items: [
        ITEM,
        {
          ...ITEM,
          id: 'item-2',
          code: 'GULA-01',
          name: 'Gula aren',
          onHand: 500,
          reservedQuantity: 0,
          reorderLevel: 0,
        },
      ],
      consumption: [
        { inventoryItemId: 'item-1', _sum: { quantityDelta: -28000 } },
      ],
    });

    const result = await service.getItemUsage(OUTLET_ID, NOW);

    expect(result.demandWindowDays).toBe(28);
    expect(result.usageAvailable).toBe(true);
    expect(result.items).toEqual([
      {
        inventoryItemId: 'item-2',
        code: 'GULA-01',
        name: 'Gula aren',
        baseUnit: 'MILLILITER',
        availableQuantity: 500,
        averageDailyUsage: 0,
        coverDays: null,
      },
      {
        inventoryItemId: 'item-1',
        code: 'SUSU-01',
        name: 'Susu full cream',
        baseUnit: 'MILLILITER',
        availableQuantity: 1000,
        averageDailyUsage: 1000,
        coverDays: 1,
      },
    ]);
  });

  it('keeps the item list when the consumption aggregate fails', async () => {
    const { service, groupBy } = setup();
    groupBy.mockRejectedValue(new Error('view analitik belum tersedia'));

    const result = await service.getItemUsage(OUTLET_ID, NOW);

    expect(result.usageAvailable).toBe(false);
    expect(result.items).toEqual([
      {
        inventoryItemId: 'item-1',
        code: 'SUSU-01',
        name: 'Susu full cream',
        baseUnit: 'MILLILITER',
        availableQuantity: 1000,
        averageDailyUsage: 0,
        coverDays: null,
      },
    ]);
  });

  it('turns 28-day consumption into an urgent suggestion', async () => {
    const { service } = setup({
      consumption: [
        { inventoryItemId: 'item-1', _sum: { quantityDelta: -28000 } },
      ],
    });

    const result = await service.getSuggestions(OUTLET_ID, NOW);

    expect(result.demandWindowDays).toBe(28);
    expect(result.suggestions).toHaveLength(1);
    expect(result.suggestions[0]).toMatchObject({
      inventoryItemId: 'item-1',
      status: 'URGENT',
      availableQuantity: 1000,
      averageDailyUsage: 1000,
      coverDays: 1,
      suggestedQuantity: 29000,
      estimatedCost: 580,
    });
  });
});
