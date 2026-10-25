import { ConflictException } from '@nestjs/common';
import { Prisma } from '../generated/prisma/client.js';

type Transaction = Prisma.TransactionClient;
type AvailabilitySource = 'MANUAL' | 'STOCK_OUT';

export async function transitionMenuAvailability(
  tx: Transaction,
  input: {
    outletId: string;
    menuItemId: string;
    isAvailable: boolean;
    source: AvailabilitySource;
    reason: string | null;
    actorUserId?: string;
    at?: Date;
  },
) {
  await tx.$queryRaw`
    SELECT "id" FROM "menu_items"
    WHERE "id" = ${input.menuItemId}::uuid AND "outlet_id" = ${input.outletId}::uuid
    FOR UPDATE
  `;
  const current = await tx.menuItem.findFirst({
    where: { id: input.menuItemId, outletId: input.outletId },
    select: { status: true },
  });
  if (!current) throw new ConflictException('Menu item is no longer available');
  const wasAvailable = current.status === 'ACTIVE';
  if (wasAvailable === input.isAvailable) {
    const activeInterval = await tx.menuAvailabilityEvent.findFirst({
      where: {
        outletId: input.outletId,
        menuItemId: input.menuItemId,
        endsAt: null,
      },
      orderBy: [{ startsAt: 'desc' }, { id: 'desc' }],
      select: { id: true },
    });
    if (activeInterval) return null;
    return tx.menuAvailabilityEvent.create({
      data: {
        outletId: input.outletId,
        menuItemId: input.menuItemId,
        isAvailable: input.isAvailable,
        source: input.source,
        reason: input.reason,
        startsAt: input.at ?? new Date(),
        ...(input.actorUserId ? { createdById: input.actorUserId } : {}),
      },
    });
  }
  if (input.isAvailable) {
    const recipe = await tx.menuItem.findFirst({
      where: {
        id: input.menuItemId,
        outletId: input.outletId,
        inventoryTracked: true,
      },
      select: {
        inventoryRecipes: {
          take: 1,
          include: {
            lines: {
              include: {
                inventoryItem: {
                  select: {
                    isActive: true,
                    onHand: true,
                    reservedQuantity: true,
                  },
                },
              },
            },
            components: {
              include: {
                componentRecipe: {
                  include: {
                    lines: {
                      include: {
                        inventoryItem: {
                          select: {
                            isActive: true,
                            onHand: true,
                            reservedQuantity: true,
                          },
                        },
                      },
                    },
                  },
                },
              },
            },
            sizes: {
              where: { isActive: true },
              include: {
                lines: {
                  include: {
                    inventoryItem: {
                      select: {
                        isActive: true,
                        onHand: true,
                        reservedQuantity: true,
                      },
                    },
                    componentRecipe: {
                      include: {
                        lines: {
                          include: {
                            inventoryItem: {
                              select: {
                                isActive: true,
                                onHand: true,
                                reservedQuantity: true,
                              },
                            },
                          },
                        },
                      },
                    },
                  },
                },
              },
            },
          },
        },
      },
    });
    const version = recipe?.inventoryRecipes[0];
    const items = version
      ? [
          ...version.lines.map((line) => line.inventoryItem),
          ...version.components.flatMap((component) =>
            component.componentRecipe.lines.map((line) => line.inventoryItem),
          ),
          ...version.sizes.flatMap((size) =>
            size.lines.flatMap((line) =>
              line.inventoryItem
                ? [line.inventoryItem]
                : (line.componentRecipe?.lines.map(
                    (child) => child.inventoryItem,
                  ) ?? []),
            ),
          ),
        ]
      : [];
    if (
      items.some(
        (item) =>
          !item.isActive || item.onHand.sub(item.reservedQuantity).lte(0),
      )
    ) {
      throw new ConflictException(
        'Menu cannot be made available while a recipe ingredient is out of stock',
      );
    }
  }

  const at = input.at ? new Date(input.at) : new Date();
  const activeInterval = await tx.menuAvailabilityEvent.findFirst({
    where: {
      outletId: input.outletId,
      menuItemId: input.menuItemId,
      endsAt: null,
    },
    orderBy: [{ startsAt: 'desc' }, { id: 'desc' }],
    select: { id: true, startsAt: true },
  });
  if (activeInterval && at <= activeInterval.startsAt) {
    at.setTime(activeInterval.startsAt.getTime() + 1);
  }
  if (activeInterval && input.isAvailable === false) {
    const previousAvailable = await tx.menuAvailabilityEvent.findFirst({
      where: {
        outletId: input.outletId,
        menuItemId: input.menuItemId,
        id: { not: activeInterval.id },
      },
      orderBy: [{ startsAt: 'desc' }, { id: 'desc' }],
      select: { isAvailable: true },
    });
    if (previousAvailable?.isAvailable === false && input.source === 'MANUAL') {
      throw new ConflictException(
        'A manual unavailable interval is already active',
      );
    }
  }
  if (activeInterval) {
    const closed = await tx.menuAvailabilityEvent.updateMany({
      where: { id: activeInterval.id, outletId: input.outletId, endsAt: null },
      data: { endsAt: at },
    });
    if (closed.count !== 1) {
      throw new ConflictException('Availability changed concurrently; retry');
    }
  }

  const changed = await tx.menuItem.updateMany({
    where: {
      id: input.menuItemId,
      outletId: input.outletId,
      status: current.status,
    },
    data: { status: input.isAvailable ? 'ACTIVE' : 'INACTIVE' },
  });
  if (changed.count !== 1) {
    throw new ConflictException('Availability changed concurrently; retry');
  }

  return tx.menuAvailabilityEvent.create({
    data: {
      outletId: input.outletId,
      menuItemId: input.menuItemId,
      isAvailable: input.isAvailable,
      source: input.source,
      reason: input.reason,
      startsAt: at,
      ...(input.actorUserId ? { createdById: input.actorUserId } : {}),
    },
  });
}

export async function syncStockoutAvailability(
  tx: Transaction,
  outletId: string,
  actorUserId?: string,
) {
  const menus = await tx.menuItem.findMany({
    where: { outletId, inventoryTracked: true },
    include: {
      inventoryRecipes: {
        include: {
          lines: { include: { inventoryItem: true } },
          components: {
            include: {
              componentRecipe: {
                include: { lines: { include: { inventoryItem: true } } },
              },
            },
          },
        },
      },
    },
  });

  for (const menu of menus) {
    if (!menu.recipeKnown) continue;
    const recipe = menu.inventoryRecipes[0];

    if (!recipe) continue;
    const items = [
      ...recipe.lines.map((line) => line.inventoryItem),
      ...recipe.components.flatMap((component) =>
        component.componentRecipe.lines.map((line) => line.inventoryItem),
      ),
    ];
    if (items.length === 0) continue;
    const hasStockout = items.some(
      (item) => !item.isActive || item.onHand.sub(item.reservedQuantity).lte(0),
    );
    const latest = await tx.menuAvailabilityEvent.findFirst({
      where: { outletId, menuItemId: menu.id },
      orderBy: [{ startsAt: 'desc' }, { id: 'desc' }],
      select: { isAvailable: true, source: true },
    });

    if (hasStockout && menu.status === 'ACTIVE') {
      await transitionMenuAvailability(tx, {
        outletId,
        menuItemId: menu.id,
        isAvailable: false,
        source: 'STOCK_OUT',
        reason: 'Stok tersedia habis pada bahan resep',
        actorUserId,
      });
    } else if (
      !hasStockout &&
      menu.status === 'INACTIVE' &&
      latest?.isAvailable === false &&
      latest.source === 'STOCK_OUT'
    ) {
      await transitionMenuAvailability(tx, {
        outletId,
        menuItemId: menu.id,
        isAvailable: true,
        source: 'STOCK_OUT',
        reason: 'Stok seluruh bahan resep tersedia kembali',
        actorUserId,
      });
    }
  }
}
