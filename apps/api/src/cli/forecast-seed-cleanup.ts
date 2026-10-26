import path from 'node:path';
import { PrismaPg } from '@prisma/adapter-pg';
import dotenv from 'dotenv';
import { Prisma, PrismaClient } from '../generated/prisma/client.js';
import {
  assertDatabaseConfirmation,
  parseStagingDatabaseTarget,
} from './forecast-test-seed.service.js';
import {
  cleanupHelp,
  parseCleanupArgs,
  SeedSelection,
  selectSeedFixtures,
} from './forecast-seed-cleanup.service.js';

const apiDirectory = path.resolve(
  path.dirname(process.argv[1] ?? process.cwd()),
  '../..',
);

type Targets = {
  outletIds: string[];
  itemIds: string[];
  menuIds: string[];
  recipeIds: string[];
};

type Counts = {
  orders: number;
  orderLines: number;
  components: number;
  statusEvents: number;
  financialEvents: number;
  reservations: number;
  movements: number;
  items: number;
  menus: number;
  recipes: number;
  recipeLines: number;
  factSales: number;
  factMovements: number;
  factFinancialEvents: number;
  factDimensions: number;
};

const EMPTY_COUNTS: Counts = {
  orders: 0,
  orderLines: 0,
  components: 0,
  statusEvents: 0,
  financialEvents: 0,
  reservations: 0,
  movements: 0,
  items: 0,
  menus: 0,
  recipes: 0,
  recipeLines: 0,
  factSales: 0,
  factMovements: 0,
  factFinancialEvents: 0,
  factDimensions: 0,
};

async function discoverTargets(
  prisma: PrismaClient,
  selection: SeedSelection,
  outletId?: string,
): Promise<Targets> {
  const outletFilter = outletId ? { outletId } : {};
  const itemFilters = [
    ...(selection.kinds.includes('minimal')
      ? [{ code: { startsWith: selection.minimalCodePrefix } }]
      : []),
    ...(selection.scenarioItemCodes.length > 0
      ? [{ code: { in: selection.scenarioItemCodes } }]
      : []),
  ];
  const menuFilters = [
    ...(selection.kinds.includes('minimal')
      ? [
          {
            code: {
              startsWith: selection.minimalCodePrefix,
              endsWith: '-DRINK',
            },
          },
        ]
      : []),
    ...(selection.scenarioMenuCodes.length > 0
      ? [{ code: { in: selection.scenarioMenuCodes } }]
      : []),
  ];

  const [items, menus] = await Promise.all([
    prisma.inventoryItem.findMany({
      where: { ...outletFilter, OR: itemFilters },
      select: { id: true, outletId: true },
    }),
    prisma.menuItem.findMany({
      where: { ...outletFilter, OR: menuFilters },
      select: { id: true, outletId: true },
    }),
  ]);
  const recipes =
    menus.length > 0
      ? await prisma.inventoryRecipe.findMany({
          where: {
            ...outletFilter,
            menuItemId: { in: menus.map((menu) => menu.id) },
          },
          select: { id: true },
        })
      : [];

  return {
    outletIds: [...new Set([...items, ...menus].map((row) => row.outletId))],
    itemIds: items.map((item) => item.id),
    menuIds: menus.map((menu) => menu.id),
    recipeIds: recipes.map((recipe) => recipe.id),
  };
}

function orderWhere(selection: SeedSelection, outletId?: string) {
  return {
    ...(outletId ? { outletId } : {}),
    OR: selection.prefixes.map((prefix) => ({
      idempotencyKey: { startsWith: prefix },
    })),
  };
}

function nonFixtureKeyFilter(selection: SeedSelection) {
  return {
    AND: selection.prefixes.map((prefix) => ({
      idempotencyKey: { not: { startsWith: prefix } },
    })),
  };
}

/** References that would either block deletion or lose non-fixture data. */
async function findBlockingReferences(
  prisma: PrismaClient,
  selection: SeedSelection,
  targets: Targets,
): Promise<{ label: string; count: number }[]> {
  if (targets.itemIds.length === 0 && targets.menuIds.length === 0) return [];
  const notFixture = nonFixtureKeyFilter(selection);
  const checks: { label: string; query: Promise<number> }[] = [];

  if (targets.menuIds.length > 0) {
    checks.push({
      label: 'penjualan nyata atas menu demo',
      query: prisma.orderLine.count({
        where: {
          menuItemId: { in: targets.menuIds },
          order: notFixture,
        },
      }),
    });
  }
  if (targets.itemIds.length > 0) {
    checks.push(
      {
        label: 'gerakan stok non-fixture atas bahan demo',
        query: prisma.stockMovement.count({
          where: { inventoryItemId: { in: targets.itemIds }, ...notFixture },
        }),
      },
      {
        label: 'resep lain yang memakai bahan demo',
        query: prisma.recipeLine.count({
          where: {
            inventoryItemId: { in: targets.itemIds },
            ...(targets.recipeIds.length > 0
              ? { recipeId: { notIn: targets.recipeIds } }
              : {}),
          },
        }),
      },
      {
        label: 'versi resep yang memakai bahan demo',
        query: prisma.menuRecipeVersionComponent.count({
          where: { inventoryItemId: { in: targets.itemIds } },
        }),
      },
      {
        label: 'purchase order yang memakai bahan demo',
        query: prisma.purchaseOrderItem.count({
          where: { inventoryItemId: { in: targets.itemIds } },
        }),
      },
      {
        label: 'goods receipt yang memakai bahan demo',
        query: prisma.goodsReceiptLine.count({
          where: { inventoryItemId: { in: targets.itemIds } },
        }),
      },
      {
        label: 'package lot bahan demo',
        query: prisma.inventoryPackageLot.count({
          where: { inventoryItemId: { in: targets.itemIds } },
        }),
      },
      {
        label: 'kemasan terbuka bahan demo',
        query: prisma.openedInventoryPackage.count({
          where: { inventoryItemId: { in: targets.itemIds } },
        }),
      },
      {
        label: 'reservasi non-fixture atas bahan demo',
        query: prisma.inventoryReservation.count({
          where: {
            inventoryItemId: { in: targets.itemIds },
            orderLine: { order: notFixture },
          },
        }),
      },
      {
        label: 'stocktake yang memuat bahan demo',
        query: prisma.monthlyStocktakeLine.count({
          where: { inventoryItemId: { in: targets.itemIds } },
        }),
      },
      {
        label: 'modifier yang memakai bahan demo',
        query: prisma.modifierOption.count({
          where: { inventoryItemId: { in: targets.itemIds } },
        }),
      },
    );
  }

  const results = await Promise.all(checks.map((check) => check.query));
  return checks
    .map((check, index) => ({ label: check.label, count: results[index] }))
    .filter((check) => check.count > 0);
}

function sqlPrefixFilter(selection: SeedSelection) {
  return Prisma.join(
    selection.prefixes.map(
      (prefix) => Prisma.sql`o.idempotency_key LIKE ${`${prefix}%`}`,
    ),
    ' OR ',
  );
}

function sqlIdFilter(ids: string[]) {
  return Prisma.join(ids.map((id) => Prisma.sql`${id}::uuid`));
}

async function countRows(
  prisma: PrismaClient,
  selection: SeedSelection,
  targets: Targets,
  outletId?: string,
): Promise<Counts> {
  if (targets.itemIds.length === 0 && targets.menuIds.length === 0) {
    return { ...EMPTY_COUNTS };
  }
  const orders = orderWhere(selection, outletId);
  const [
    orderCount,
    orderLines,
    components,
    statusEvents,
    financialEvents,
    movements,
    items,
    menus,
    recipes,
    recipeLines,
  ] = await Promise.all([
    prisma.order.count({ where: orders }),
    prisma.orderLine.count({ where: { order: orders } }),
    prisma.transactionItemComponent.count({
      where: { orderLine: { order: orders } },
    }),
    prisma.orderStatusEvent.count({ where: { order: orders } }),
    prisma.orderFinancialEvent.count({ where: { order: orders } }),
    prisma.stockMovement.count({
      where: { inventoryItemId: { in: targets.itemIds } },
    }),
    prisma.inventoryItem.count({ where: { id: { in: targets.itemIds } } }),
    prisma.menuItem.count({ where: { id: { in: targets.menuIds } } }),
    prisma.inventoryRecipe.count({ where: { id: { in: targets.recipeIds } } }),
    prisma.recipeLine.count({ where: { recipeId: { in: targets.recipeIds } } }),
  ]);
  const reservations = await prisma.inventoryReservation.count({
    where: { orderLine: { order: orders } },
  });

  const prefixFilter = sqlPrefixFilter(selection);
  const idFilter =
    targets.itemIds.length > 0 ? sqlIdFilter(targets.itemIds) : undefined;
  const [sales] = await prisma.$queryRaw<{ count: bigint }[]>`
    SELECT count(*)::bigint AS count
    FROM analytics.fact_sale_line f
    JOIN orders o ON o.id = f.order_id
    WHERE ${prefixFilter}`;
  const [financial] = await prisma.$queryRaw<{ count: bigint }[]>`
    SELECT count(*)::bigint AS count
    FROM analytics.fact_financial_event e
    JOIN orders o ON o.id = e.order_id
    WHERE ${prefixFilter}`;
  const movementCounts = idFilter
    ? await prisma.$queryRaw<{ count: bigint }[]>`
        SELECT count(*)::bigint AS count
        FROM analytics.fact_stock_movement
        WHERE inventory_item_id IN (${idFilter})`
    : [{ count: BigInt(0) }];
  const dimensionCounts = idFilter
    ? await prisma.$queryRaw<{ count: bigint }[]>`
        SELECT count(*)::bigint AS count
        FROM analytics.dim_inventory_item
        WHERE inventory_item_id IN (${idFilter})`
    : [{ count: BigInt(0) }];

  return {
    orders: orderCount,
    orderLines,
    components,
    statusEvents,
    financialEvents,
    reservations,
    movements,
    items,
    menus,
    recipes,
    recipeLines,
    factSales: Number(sales?.count ?? 0),
    factFinancialEvents: Number(financial?.count ?? 0),
    factMovements: Number(movementCounts[0]?.count ?? 0),
    factDimensions: Number(dimensionCounts[0]?.count ?? 0),
  };
}

async function deleteFixture(
  prisma: PrismaClient,
  selection: SeedSelection,
  targets: Targets,
  outletId?: string,
): Promise<Counts> {
  if (targets.itemIds.length === 0 && targets.menuIds.length === 0) {
    return { ...EMPTY_COUNTS };
  }
  const prefixFilter = sqlPrefixFilter(selection);
  const idFilter =
    targets.itemIds.length > 0 ? sqlIdFilter(targets.itemIds) : undefined;
  const menuIds = targets.menuIds;
  const itemIds = targets.itemIds;
  const recipeIds = targets.recipeIds;
  const orders = orderWhere(selection, outletId);
  let recipeLines = { count: 0 };

  return prisma.$transaction(
    async (tx) => {
      const factFinancialEvents = await tx.$executeRaw(Prisma.sql`
        DELETE FROM analytics.fact_financial_event e
        USING orders o
        WHERE e.order_id = o.id AND (${prefixFilter})`);
      const factSales = await tx.$executeRaw(Prisma.sql`
        DELETE FROM analytics.fact_sale_line f
        USING orders o
        WHERE f.order_id = o.id AND (${prefixFilter})`);
      const factMovements = idFilter
        ? await tx.$executeRaw(Prisma.sql`
            DELETE FROM analytics.fact_stock_movement
            WHERE inventory_item_id IN (${idFilter})`)
        : 0;
      const factDimensions = idFilter
        ? await tx.$executeRaw(Prisma.sql`
            DELETE FROM analytics.dim_inventory_item
            WHERE inventory_item_id IN (${idFilter})`)
        : 0;

      const reservations = await tx.inventoryReservation.deleteMany({
        where: { orderLine: { order: orders } },
      });
      const components = await tx.transactionItemComponent.deleteMany({
        where: { orderLine: { order: orders } },
      });
      const movements = await tx.stockMovement.deleteMany({
        where: { inventoryItemId: { in: itemIds } },
      });
      const financialEvents = await tx.orderFinancialEvent.deleteMany({
        where: { order: orders },
      });
      const statusEvents = await tx.orderStatusEvent.deleteMany({
        where: { order: orders },
      });
      const orderLines = await tx.orderLine.deleteMany({
        where: { order: orders },
      });
      const orderResult = await tx.order.deleteMany({ where: orders });

      if (menuIds.length > 0) {
        await tx.menuAvailabilityEvent.deleteMany({
          where: { menuItemId: { in: menuIds } },
        });
        await tx.menuPriceHistory.deleteMany({
          where: { menuItemId: { in: menuIds } },
        });
        await tx.discountPresetMenu.deleteMany({
          where: { menuItemId: { in: menuIds } },
        });
        await tx.menuModifierGroupOption.deleteMany({
          where: { menuGroup: { menuItemId: { in: menuIds } } },
        });
        await tx.menuModifierGroup.deleteMany({
          where: { menuItemId: { in: menuIds } },
        });
        await tx.menuRecipeVersionComponent.deleteMany({
          where: { recipeVersion: { menuItemId: { in: menuIds } } },
        });
        await tx.menuRecipeVersion.deleteMany({
          where: { menuItemId: { in: menuIds } },
        });
      }
      if (recipeIds.length > 0) {
        await tx.recipeComponent.deleteMany({
          where: {
            OR: [
              { recipeId: { in: recipeIds } },
              { componentRecipeId: { in: recipeIds } },
            ],
          },
        });
        recipeLines = await tx.recipeLine.deleteMany({
          where: { recipeId: { in: recipeIds } },
        });
        await tx.inventoryRecipe.deleteMany({
          where: { id: { in: recipeIds } },
        });
      }
      const menus = await tx.menuItem.deleteMany({
        where: { id: { in: menuIds } },
      });
      const items = await tx.inventoryItem.deleteMany({
        where: { id: { in: itemIds } },
      });

      return {
        orders: orderResult.count,
        orderLines: orderLines.count,
        components: components.count,
        statusEvents: statusEvents.count,
        financialEvents: financialEvents.count,
        reservations: reservations.count,
        movements: movements.count,
        items: items.count,
        menus: menus.count,
        recipes: recipeIds.length,
        recipeLines: recipeLines.count,
        factSales,
        factFinancialEvents: factFinancialEvents,
        factMovements,
        factDimensions,
      };
    },
    { timeout: 300_000, maxWait: 15_000 },
  );
}

async function run(): Promise<void> {
  const parsed = parseCleanupArgs(process.argv.slice(2));
  if (parsed.help) {
    console.log(cleanupHelp());
    return;
  }

  dotenv.config({ path: path.join(apiDirectory, '.env.local'), quiet: true });
  dotenv.config({ path: path.join(apiDirectory, '.env'), quiet: true });
  const connectionString = process.env.DATABASE_URL;
  if (!connectionString) {
    throw new Error(
      'DATABASE_URL belum diatur pada apps/api/.env.local atau apps/api/.env.',
    );
  }
  const allowlistedDatabaseNames = (
    process.env.FORECAST_SEED_ALLOWED_DATABASES ?? ''
  )
    .split(',')
    .map((name) => name.trim())
    .filter(Boolean);
  const allowedDatabaseHosts = (
    process.env.FORECAST_SEED_ALLOWED_DATABASE_HOSTS ?? ''
  )
    .split(',')
    .map((host) => host.trim())
    .filter(Boolean);
  const target = parseStagingDatabaseTarget(connectionString, {
    deploymentEnvironment: process.env.DEPLOYMENT_ENVIRONMENT,
    allowlistedDatabaseNames,
    databaseHostAllowlist: allowedDatabaseHosts,
  });
  assertDatabaseConfirmation(parsed.confirmation, target.databaseName);

  const selection = selectSeedFixtures(parsed.seed);
  const prisma = new PrismaClient({
    adapter: new PrismaPg({ connectionString }),
  });
  try {
    await prisma.$connect();
    const targets = await discoverTargets(prisma, selection, parsed.outletId);
    const counts = await countRows(prisma, selection, targets, parsed.outletId);
    const blockers = await findBlockingReferences(prisma, selection, targets);

    console.log(
      parsed.apply ? 'Mode       : HAPUS (--apply)' : 'Mode       : DRY RUN',
    );
    console.log(`Database   : ${target.databaseName} @ ${target.host}`);
    console.log(
      `Seed       : ${selection.kinds.join(', ')}${parsed.outletId ? ` @ outlet ${parsed.outletId}` : ''}`,
    );
    console.log(
      `Ditemukan  : ${counts.orders} order, ${counts.orderLines} order line, ${counts.components} komponen, ${counts.movements} gerakan stok`,
    );
    console.log(
      `Katalog    : ${counts.items} bahan, ${counts.menus} menu, ${counts.recipes} resep (${counts.recipeLines} baris resep)`,
    );
    console.log(
      `Warehouse  : ${counts.factSales} baris penjualan, ${counts.factMovements} gerakan stok, ${counts.factDimensions} dimensi bahan`,
    );

    if (blockers.length > 0) {
      console.log(
        'Referensi lain yang memakai fixture (perlu diselesaikan manual):',
      );
      for (const blocker of blockers) {
        console.log(`  - ${blocker.label}: ${blocker.count}`);
      }
      if (!parsed.apply) {
        console.log(
          'DRY RUN: tidak ada yang dihapus. --apply akan dibatalkan sampai referensi di atas selesai.',
        );
        return;
      }
      throw new Error(
        'Penghapusan dibatalkan: masih ada data lain yang memakai fixture. Tidak ada perubahan.',
      );
    }

    if (!parsed.apply) {
      console.log(
        'DRY RUN: tidak ada yang dihapus. Jalankan ulang dengan --apply (backup database lebih dulu).',
      );
      return;
    }

    const deleted = await deleteFixture(
      prisma,
      selection,
      targets,
      parsed.outletId,
    );
    console.log('Penghapusan selesai.');
    console.log(
      `Dihapus    : ${deleted.orders} order, ${deleted.orderLines} order line, ${deleted.components} komponen, ${deleted.movements} gerakan stok`,
    );
    console.log(
      `Katalog    : ${deleted.items} bahan, ${deleted.menus} menu, ${deleted.recipes} resep (${deleted.recipeLines} baris resep)`,
    );
    console.log(
      `Warehouse  : ${deleted.factSales} baris penjualan, ${deleted.factMovements} gerakan stok, ${deleted.factDimensions} dimensi bahan`,
    );
  } finally {
    await prisma.$disconnect();
  }
}

if (
  path.basename(process.argv[1] ?? '').replace(/\.(?:js|ts)$/, '') ===
  'forecast-seed-cleanup'
) {
  run().catch((error: unknown) => {
    console.error(
      error instanceof Error
        ? error.message
        : 'Cleanup gagal. Tidak ada detail sensitif yang ditampilkan.',
    );
    process.exitCode = 1;
  });
}
