import { jest } from '@jest/globals';
import { ConflictException } from '@nestjs/common';
import { transitionMenuAvailability } from './menu-availability.js';

describe('transitionMenuAvailability', () => {
  const outletId = '11111111-1111-4111-8111-111111111111';
  const menuItemId = '22222222-2222-4222-8222-222222222222';
  const startsAt = new Date('2026-10-12T10:00:00.000Z');

  const transaction = (options: {
    status: 'ACTIVE' | 'INACTIVE';
    activeInterval?: { id: string; startsAt: Date } | null;
    stockout?: boolean;
    sizeStockout?: 'ingredient' | 'subrecipe';
  }) => {
    const findMenuItem = jest
      .fn<(...args: never[]) => Promise<unknown>>()
      .mockResolvedValueOnce({ status: options.status })
      .mockResolvedValueOnce(
        options.stockout
          ? {
              inventoryRecipes: [
                {
                  lines: [
                    {
                      inventoryItem: {
                        isActive: true,
                        onHand: { sub: () => ({ lte: () => true }) },
                        reservedQuantity: 0,
                      },
                    },
                  ],
                  components: [],
                  sizes: [],
                },
              ],
            }
          : options.sizeStockout
            ? {
                inventoryRecipes: [
                  {
                    lines: [],
                    components: [],
                    sizes: [
                      {
                        lines: [
                          options.sizeStockout === 'ingredient'
                            ? {
                                inventoryItem: {
                                  isActive: true,
                                  onHand: { sub: () => ({ lte: () => true }) },
                                  reservedQuantity: 0,
                                },
                                componentRecipe: null,
                              }
                            : {
                                inventoryItem: null,
                                componentRecipe: {
                                  lines: [
                                    {
                                      inventoryItem: {
                                        isActive: true,
                                        onHand: {
                                          sub: () => ({ lte: () => true }),
                                        },
                                        reservedQuantity: 0,
                                      },
                                    },
                                  ],
                                },
                              },
                        ],
                      },
                    ],
                  },
                ],
              }
            : { inventoryRecipes: [] },
      );
    const findEvent = jest
      .fn<(...args: never[]) => Promise<unknown>>()
      .mockResolvedValueOnce(options.activeInterval ?? null)
      .mockResolvedValueOnce({ isAvailable: true });
    return {
      $queryRaw: jest.fn(async () => []),
      menuItem: {
        findFirst: findMenuItem,
        updateMany: jest.fn(async () => ({ count: 1 })),
      },
      menuAvailabilityEvent: {
        findFirst: findEvent,
        updateMany: jest.fn(async () => ({ count: 1 })),
        create: jest.fn(async ({ data }: { data: unknown }) => ({ data })),
      },
    };
  };

  it('closes the current half-open interval and opens a source-tagged interval atomically', async () => {
    const tx = transaction({
      status: 'ACTIVE',
      activeInterval: { id: 'event-open', startsAt },
    });
    const at = new Date('2026-10-12T11:00:00.000Z');

    await transitionMenuAvailability(tx as never, {
      outletId,
      menuItemId,
      isAvailable: false,
      source: 'MANUAL',
      reason: 'Dapur tutup sementara',
      at,
    });

    expect(tx.menuAvailabilityEvent.updateMany).toHaveBeenCalledWith({
      where: { id: 'event-open', outletId, endsAt: null },
      data: { endsAt: at },
    });
    expect(tx.menuItem.updateMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: { id: menuItemId, outletId, status: 'ACTIVE' },
        data: { status: 'INACTIVE' },
      }),
    );
    expect(tx.menuAvailabilityEvent.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        outletId,
        menuItemId,
        isAvailable: false,
        source: 'MANUAL',
        reason: 'Dapur tutup sementara',
        startsAt: at,
      }),
    });
  });

  it('does not add a duplicate interval for a repeated same-state transition', async () => {
    const tx = transaction({
      status: 'INACTIVE',
      activeInterval: { id: 'event-open', startsAt },
    });

    await expect(
      transitionMenuAvailability(tx as never, {
        outletId,
        menuItemId,
        isAvailable: false,
        source: 'MANUAL',
        reason: 'same state',
      }),
    ).resolves.toBeNull();
    expect(tx.menuItem.updateMany).not.toHaveBeenCalled();
    expect(tx.menuAvailabilityEvent.create).not.toHaveBeenCalled();
  });

  it('rejects manual recovery while a size ingredient is out of stock', async () => {
    const tx = transaction({ status: 'INACTIVE', sizeStockout: 'ingredient' });
    await expect(
      transitionMenuAvailability(tx as never, {
        outletId,
        menuItemId,
        isAvailable: true,
        source: 'MANUAL',
        reason: null,
      }),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(tx.menuItem.updateMany).not.toHaveBeenCalled();
  });

  it('rejects manual recovery while a size sub-recipe ingredient is out of stock', async () => {
    const tx = transaction({ status: 'INACTIVE', sizeStockout: 'subrecipe' });
    await expect(
      transitionMenuAvailability(tx as never, {
        outletId,
        menuItemId,
        isAvailable: true,
        source: 'MANUAL',
        reason: null,
      }),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(tx.menuItem.updateMany).not.toHaveBeenCalled();
  });

  it('rejects manual recovery while a recipe ingredient is still out of stock', async () => {
    const tx = transaction({ status: 'INACTIVE', stockout: true });
    await expect(
      transitionMenuAvailability(tx as never, {
        outletId,
        menuItemId,
        isAvailable: true,
        source: 'MANUAL',
        reason: null,
      }),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(tx.menuItem.updateMany).not.toHaveBeenCalled();
    expect(tx.menuAvailabilityEvent.create).not.toHaveBeenCalled();
  });
});
