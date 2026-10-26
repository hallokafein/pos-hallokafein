import path from 'node:path';
import { PrismaPg } from '@prisma/adapter-pg';
import dotenv from 'dotenv';
import { Prisma, PrismaClient } from '../generated/prisma/client.js';
import {
  assertDatabaseConfirmation,
  buildForecastSeedSeries,
  deterministicSeedHash,
  deterministicSeedUuid,
  FORECAST_SEED_PREFIX,
  localNoonUtc,
  parseStagingDatabaseTarget,
} from './forecast-test-seed.service.js';

const apiDirectory = path.resolve(
  path.dirname(process.argv[1] ?? process.cwd()),
  '../..',
);
const SEED_ITEM_CODE_PREFIX = 'FORECAST-DEMO-';
const MENU_CODE_SUFFIX = '-DRINK';
const UNIT_COST = 1000;
const MENU_PRICE = 12000;
const MENU_HPP = 5000;

type SeedArgs =
  | { help: true }
  | {
      help: false;
      outletId: string;
      email: string;
      confirmation: string;
      throughDay: string;
    };

function parseArgs(args: string[]): SeedArgs {
  const values: Record<string, string> = {};
  const supported = new Set([
    '--outlet',
    '--user',
    '--confirm-database',
    '--through-day',
  ]);
  for (let i = 0; i < args.length; i += 1) {
    const name = args[i];
    if (name === '--help' || name === '-h') return { help: true };
    if (!supported.has(name) || !args[i + 1] || args[i + 1].startsWith('--')) {
      throw new Error(
        'Argumen tidak valid. Jalankan perintah dengan --help untuk petunjuk.',
      );
    }
    if (values[name]) throw new Error(`Argumen ${name} tidak boleh diulang.`);
    values[name] = args[i + 1];
    i += 1;
  }
  if (
    !values['--outlet'] ||
    !values['--user'] ||
    !values['--confirm-database']
  ) {
    throw new Error(
      'Wajib mengisi --outlet, --user, dan --confirm-database. Jalankan dengan --help.',
    );
  }
  if (
    !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(
      values['--outlet'],
    )
  ) {
    throw new Error('ID outlet harus UUID yang valid.');
  }
  return {
    help: false,
    outletId: values['--outlet'],
    email: values['--user'].trim().toLowerCase(),
    confirmation: values['--confirm-database'],
    throughDay:
      values['--through-day'] ?? new Date().toISOString().slice(0, 10),
  };
}

export function forecastSeedHelp(): string {
  return [
    'Buat fixture Forecast sintetis 120 hari pada outlet dan akun Owner test yang dipilih.',
    'Fixture membuat menu demo nonaktif, bahan inventaris khusus, 120 order dan konsumsi sintetis, lalu mengisi analytics warehouse.',
    'Tidak mengubah transaksi, item, atau saldo stok bahan yang sudah ada.',
    'Hanya PostgreSQL dengan suffix _staging/_stage/_test/_dev yang diizinkan; nama tanpa suffix perlu DEPLOYMENT_ENVIRONMENT=staging dan FORECAST_SEED_ALLOWED_DATABASES (host opsional lewat FORECAST_SEED_ALLOWED_DATABASE_HOSTS).',
    'Hanya satu outlet demo yang diizinkan pada setiap database.',
    '',
    'Dari /workspace/apps/api di container API staging:',
    '  node dist/cli/forecast-test-seed.js --outlet <UUID> --user <email-owner-test> --confirm-database <nama_database> [--through-day YYYY-MM-DD]',
    '',
    'Tanggal default: hari ini menurut UTC; tanggal akhir dihitung inklusif.',
    'Perintah aman dijalankan ulang dengan outlet dan tanggal akhir yang sama.',
  ].join('\n');
}

type SeedResult = {
  outletName: string;
  userEmail: string;
  databaseName: string;
  inventoryItemId: string;
  inventoryItemCode: string;
  startDay: string;
  endDay: string;
  created: boolean;
};

type DemoMenu = { id: string; outletId: string; code: string };

async function ensureDemoMenu(
  tx: Prisma.TransactionClient,
  outletId: string,
  menuItemId: string,
  menuCode: string,
  existing: DemoMenu | null,
): Promise<void> {
  if (existing) return;
  await tx.menuItem.create({
    data: {
      id: menuItemId,
      outletId,
      code: menuCode,
      name: 'Minuman Demo Forecast (synthetic)',
      category: 'Test Forecast',
      description: 'Menu nonaktif penanda transaksi sintetis Forecast.',
      price: MENU_PRICE,
      status: 'INACTIVE',
      inventoryTracked: false,
      recipeKnown: false,
    },
  });
}

async function seedForecastFixture(
  prisma: PrismaClient,
  input: {
    outletId: string;
    email: string;
    throughDay: string;
    databaseName: string;
  },
): Promise<SeedResult> {
  const outlet = await prisma.outlet.findUnique({
    where: { id: input.outletId },
    select: { id: true, name: true, timezone: true },
  });
  if (!outlet) {
    throw new Error('Outlet tidak ditemukan. Tidak ada data yang dibuat.');
  }

  const user = await prisma.user.findFirst({
    where: {
      outletId: outlet.id,
      email: input.email,
      isActive: true,
      role: 'OWNER',
    },
    select: { id: true, email: true },
  });
  if (!user) {
    throw new Error(
      'Akun Owner test aktif tidak ditemukan pada outlet tersebut. Tidak ada data yang dibuat.',
    );
  }

  const itemId = deterministicSeedUuid(
    `${FORECAST_SEED_PREFIX}:${outlet.id}:inventory`,
  );
  const itemCode = `${SEED_ITEM_CODE_PREFIX}${outlet.id
    .replaceAll('-', '')
    .slice(0, 12)
    .toUpperCase()}`;
  const menuCode = `${itemCode}${MENU_CODE_SUFFIX}`;
  const menuItemId = deterministicSeedUuid(
    `${FORECAST_SEED_PREFIX}:${outlet.id}:menu-item`,
  );
  if (menuCode.length > 80) {
    throw new Error('ID outlet terlalu panjang untuk membuat kode menu demo.');
  }
  const series = buildForecastSeedSeries(outlet.id, itemId, input.throughDay);
  const startDay = series.days[0].day;

  return prisma.$transaction(
    async (tx) => {
      const [ordersInOtherOutlets, movementsInOtherOutlets] = await Promise.all(
        [
          tx.order.count({
            where: {
              idempotencyKey: { startsWith: `${FORECAST_SEED_PREFIX}:` },
              NOT: { outletId: outlet.id },
            },
          }),
          tx.stockMovement.count({
            where: {
              idempotencyKey: { startsWith: `${FORECAST_SEED_PREFIX}:` },
              NOT: { outletId: outlet.id },
            },
          }),
        ],
      );
      if (ordersInOtherOutlets + movementsInOtherOutlets > 0) {
        throw new Error(
          'Seed fixture dengan nama sama sudah ada pada outlet lain di database ini. Gunakan satu outlet staging khusus testing.',
        );
      }

      const [itemById, itemByCode, menuById, menuByCode] = await Promise.all([
        tx.inventoryItem.findUnique({ where: { id: itemId } }),
        tx.inventoryItem.findUnique({
          where: { outletId_code: { outletId: outlet.id, code: itemCode } },
        }),
        tx.menuItem.findUnique({
          where: { id: menuItemId },
          select: { id: true, outletId: true, code: true },
        }),
        tx.menuItem.findUnique({
          where: { outletId_code: { outletId: outlet.id, code: menuCode } },
          select: { id: true, outletId: true, code: true },
        }),
      ]);
      if (
        (itemById && itemById.outletId !== outlet.id) ||
        (itemByCode && itemByCode.id !== itemId) ||
        (menuById &&
          (menuById.outletId !== outlet.id || menuById.code !== menuCode)) ||
        (menuByCode && menuByCode.id !== menuItemId)
      ) {
        throw new Error(
          'ID/kode item atau menu demo berbenturan dengan data lain; seed dihentikan tanpa perubahan.',
        );
      }

      const [existingOrders, existingMovements, existingLines] =
        await Promise.all([
          tx.order.count({
            where: {
              outletId: outlet.id,
              idempotencyKey: { startsWith: `${series.prefix}:order:` },
            },
          }),
          tx.stockMovement.count({
            where: {
              outletId: outlet.id,
              idempotencyKey: { startsWith: `${series.prefix}:` },
            },
          }),
          tx.orderLine.count({
            where: { id: { in: series.days.map((day) => day.orderLineId) } },
          }),
        ]);
      const alreadySeeded =
        existingOrders === series.days.length &&
        existingLines === series.days.length &&
        existingMovements === series.days.length + 1;
      if (
        existingOrders + existingLines + existingMovements > 0 &&
        !alreadySeeded
      ) {
        throw new Error(
          'Fixture Forecast ditemukan tetapi tidak lengkap. Tidak ada perubahan yang dilakukan; periksa data seed pada outlet test.',
        );
      }

      if (alreadySeeded) {
        const actualUsage = await tx.stockMovement.aggregate({
          where: {
            outletId: outlet.id,
            inventoryItemId: itemId,
            kind: 'SALE_CONSUMPTION',
            idempotencyKey: { startsWith: `${series.prefix}:consumption:` },
          },
          _sum: { quantityDelta: true },
        });
        if (
          actualUsage._sum.quantityDelta?.toFixed(3) !==
          (-series.totalQuantityMilli / 1000).toFixed(3)
        ) {
          throw new Error(
            'Fixture sudah ada tetapi tanggal/total konsumsi tidak cocok dengan parameter seed. Tidak ada perubahan yang dilakukan.',
          );
        }
        await ensureDemoMenu(tx, outlet.id, menuItemId, menuCode, menuById);
        await refreshForecastWarehouse(
          tx,
          outlet.id,
          itemId,
          itemCode,
          menuCode,
          series,
          outlet.timezone,
        );
        return {
          outletName: outlet.name,
          userEmail: user.email,
          databaseName: input.databaseName,
          inventoryItemId: itemId,
          inventoryItemCode: itemCode,
          startDay,
          endDay: input.throughDay,
          created: false,
        };
      }

      if (itemById && itemById.code !== itemCode) {
        throw new Error(
          'Item demo sudah ada tetapi berubah dari nilai seed. Tidak ada perubahan yang dilakukan.',
        );
      }
      await ensureDemoMenu(tx, outlet.id, menuItemId, menuCode, menuById);
      if (!itemById) {
        await tx.inventoryItem.create({
          data: {
            id: itemId,
            outletId: outlet.id,
            code: itemCode,
            name: 'Bahan Demo Forecast (synthetic)',
            category: 'Test Forecast',
            type: 'FOOD',
            baseUnit: 'GRAM',
            onHand: 0,
            reservedQuantity: 0,
            reorderLevel: 0,
            averageUnitCost: UNIT_COST,
            isActive: true,
          },
        });
      }

      const openingAt = localNoonUtc(startDay, outlet.timezone);
      const openingQuantity = new Prisma.Decimal(
        (series.totalQuantityMilli / 1000).toFixed(3),
      );
      const openingValue = new Prisma.Decimal(
        ((series.totalQuantityMilli / 1000) * UNIT_COST).toFixed(2),
      );
      const orders: Prisma.OrderCreateManyInput[] = [];
      const lines: Prisma.OrderLineCreateManyInput[] = [];
      const statusEvents: Prisma.OrderStatusEventCreateManyInput[] = [];
      const movements: Prisma.StockMovementCreateManyInput[] = [
        {
          id: series.openingMovementId,
          outletId: outlet.id,
          inventoryItemId: itemId,
          kind: 'RECEIPT',
          quantityDelta: openingQuantity,
          unitCostSnapshot: UNIT_COST,
          valueDelta: openingValue,
          idempotencyKey: series.openingMovementKey,
          reason: 'Forecast demo seed: opening stock for synthetic history',
          createdById: user.id,
          createdAt: openingAt,
        },
      ];
      const components: Prisma.TransactionItemComponentCreateManyInput[] = [];

      for (const [index, day] of series.days.entries()) {
        const occurredAt = localNoonUtc(day.day, outlet.timezone);
        const quantity = (day.quantityMilli / 1000).toFixed(3);
        const value = ((day.quantityMilli / 1000) * UNIT_COST).toFixed(2);
        const menuQuantity = day.quantityMilli / 5000;
        const total = MENU_PRICE * menuQuantity;
        orders.push({
          id: day.orderId,
          outletId: outlet.id,
          idempotencyKey: day.orderKey,
          idempotencyHash: deterministicSeedHash(`${day.orderKey}:hash`),
          fulfillmentStatus: 'COMPLETED',
          paymentMethod: index % 3 === 0 ? 'QRIS' : 'CASH',
          channel: 'ONSITE',
          currency: 'IDR',
          timezoneSnapshot: outlet.timezone,
          localDay: day.day,
          localHour: 12,
          subtotalAmount: total,
          discountAmount: 0,
          serviceCharge: 0,
          taxAmount: 0,
          roundingAdjustment: 0,
          totalAmount: total,
          amountReceived: total,
          changeAmount: 0,
          createdById: user.id,
          createdAt: occurredAt,
          updatedAt: occurredAt,
        });
        lines.push({
          id: day.orderLineId,
          orderId: day.orderId,
          outletId: outlet.id,
          productId: menuCode,
          menuItemId,
          name: 'Minuman Demo Forecast (synthetic)',
          quantity: menuQuantity,
          unitPrice: MENU_PRICE,
          total,
          // Order options are a JSON array of chosen option labels on every
          // real order; an object here breaks client parsers.
          options: [],
          modifierIds: [],
          recipeSnapshot: [
            {
              inventoryItemId: itemId,
              code: itemCode,
              name: 'Bahan Demo Forecast (synthetic)',
              baseUnit: 'GRAM',
              quantity: '5.000',
              unitCostSnapshot: String(UNIT_COST),
            },
          ],
          categorySnapshot: 'Test Forecast',
          hppSnapshot: MENU_HPP,
          recipeSnapshotKnown: true,
          menuPriceSnapshot: MENU_PRICE,
          modifierIdsSnapshot: [],
          modifierPriceSnapshot: 0,
          modifierSnapshot: [],
          taxSnapshot: 0,
          createdAt: occurredAt,
        });
        statusEvents.push({
          id: deterministicSeedUuid(`${day.orderKey}:completed`),
          outletId: outlet.id,
          orderId: day.orderId,
          actorUserId: user.id,
          fromStatus: null,
          toStatus: 'COMPLETED',
          occurredAt,
        });
        movements.push({
          id: day.movementId,
          outletId: outlet.id,
          inventoryItemId: itemId,
          kind: 'SALE_CONSUMPTION',
          quantityDelta: new Prisma.Decimal(`-${quantity}`),
          unitCostSnapshot: UNIT_COST,
          valueDelta: new Prisma.Decimal(`-${value}`),
          idempotencyKey: day.movementKey,
          orderLineId: day.orderLineId,
          createdById: user.id,
          createdAt: occurredAt,
        });
        components.push({
          id: deterministicSeedUuid(`${day.orderKey}:component`),
          outletId: outlet.id,
          orderLineId: day.orderLineId,
          inventoryItemId: itemId,
          ingredientCode: itemCode,
          ingredientName: 'Bahan Demo Forecast (synthetic)',
          baseUnit: 'GRAM',
          modifierId: '',
          modifierName: '',
          modifierIds: [],
          quantityPerMenu: new Prisma.Decimal('5.000'),
          totalQuantity: new Prisma.Decimal(quantity),
          unitCostSnapshot: UNIT_COST,
          createdAt: occurredAt,
        });
      }

      await tx.order.createMany({ data: orders });
      await tx.orderLine.createMany({ data: lines });
      await tx.orderStatusEvent.createMany({ data: statusEvents });
      await tx.transactionItemComponent.createMany({ data: components });
      await tx.stockMovement.createMany({ data: movements });
      await refreshForecastWarehouse(
        tx,
        outlet.id,
        itemId,
        itemCode,
        menuCode,
        series,
        outlet.timezone,
      );

      return {
        outletName: outlet.name,
        userEmail: user.email,
        databaseName: input.databaseName,
        inventoryItemId: itemId,
        inventoryItemCode: itemCode,
        startDay,
        endDay: input.throughDay,
        created: true,
      };
    },
    { timeout: 120_000, maxWait: 15_000 },
  );
}

async function refreshForecastWarehouse(
  tx: Prisma.TransactionClient,
  outletId: string,
  itemId: string,
  itemCode: string,
  menuCode: string,
  series: ReturnType<typeof buildForecastSeedSeries>,
  timezone: string,
): Promise<void> {
  const startDay = series.days[0].day;
  const openingAt = localNoonUtc(startDay, timezone);
  const openingQuantity = new Prisma.Decimal(
    (series.totalQuantityMilli / 1000).toFixed(3),
  );
  const openingValue = new Prisma.Decimal(
    ((series.totalQuantityMilli / 1000) * UNIT_COST).toFixed(2),
  );
  const openingMovementId = deterministicSeedUuid(`${series.prefix}:opening`);

  await tx.$executeRaw(Prisma.sql`
    INSERT INTO analytics.dim_inventory_item
      (outlet_id, inventory_item_id, code, name, category, base_unit, is_active, refreshed_at)
    VALUES (
      ${outletId}::uuid, ${itemId}::uuid, ${itemCode},
      'Bahan Demo Forecast (synthetic)', 'Test Forecast', 'GRAM', true, now()
    )
    ON CONFLICT (outlet_id, inventory_item_id) DO UPDATE SET
      code = EXCLUDED.code, name = EXCLUDED.name, category = EXCLUDED.category,
      base_unit = EXCLUDED.base_unit, is_active = EXCLUDED.is_active, refreshed_at = now()`);

  const saleFactValues = series.days.map((day, index) => {
    const menuQuantity = day.quantityMilli / 5000;
    return Prisma.sql`(
      ${day.orderLineId}::uuid, ${outletId}::uuid, ${day.orderId}::uuid,
      ${day.day}::date, 12::smallint, ${menuCode},
      'Minuman Demo Forecast (synthetic)', 'Test Forecast',
      ${index % 3 === 0 ? 'QRIS' : 'CASH'}, ${menuQuantity},
      ${MENU_PRICE * menuQuantity}::bigint, 0::bigint,
      ${MENU_HPP * menuQuantity}::bigint
    )`;
  });
  await tx.$executeRaw(Prisma.sql`
    INSERT INTO analytics.fact_sale_line (
      order_line_id, outlet_id, order_id, local_day, local_hour, product_id,
      product_name, category, payment_method, quantity, gross_amount,
      discount_amount, hpp_amount
    ) VALUES ${Prisma.join(saleFactValues)}
    ON CONFLICT (order_line_id) DO UPDATE SET
      order_id = EXCLUDED.order_id, local_day = EXCLUDED.local_day,
      local_hour = EXCLUDED.local_hour, product_id = EXCLUDED.product_id,
      product_name = EXCLUDED.product_name, category = EXCLUDED.category,
      payment_method = EXCLUDED.payment_method, quantity = EXCLUDED.quantity,
      gross_amount = EXCLUDED.gross_amount, discount_amount = EXCLUDED.discount_amount,
      hpp_amount = EXCLUDED.hpp_amount, loaded_at = now()`);

  const movementFactValues = [
    Prisma.sql`(
      ${openingMovementId}::uuid, ${outletId}::uuid, ${itemId}::uuid,
      'RECEIPT', ${String(openingQuantity)}::numeric, ${String(openingValue)}::numeric,
      ${startDay}::date, ${openingAt}::timestamptz
    )`,
    ...series.days.map((day) => {
      const quantity = (day.quantityMilli / 1000).toFixed(3);
      const value = ((day.quantityMilli / 1000) * UNIT_COST).toFixed(2);
      const movementId = deterministicSeedUuid(
        `${series.prefix}:consumption:${day.day}`,
      );
      const occurredAt = localNoonUtc(day.day, timezone);
      return Prisma.sql`(
        ${movementId}::uuid, ${outletId}::uuid, ${itemId}::uuid,
        'SALE_CONSUMPTION', ${`-${quantity}`}::numeric, ${`-${value}`}::numeric,
        ${day.day}::date, ${occurredAt}::timestamptz
      )`;
    }),
  ];
  await tx.$executeRaw(Prisma.sql`
    INSERT INTO analytics.fact_stock_movement (
      movement_id, outlet_id, inventory_item_id, kind, quantity_delta,
      value_delta, local_day, created_at
    ) VALUES ${Prisma.join(movementFactValues)}
    ON CONFLICT (movement_id) DO UPDATE SET
      kind = EXCLUDED.kind, quantity_delta = EXCLUDED.quantity_delta,
      value_delta = EXCLUDED.value_delta, local_day = EXCLUDED.local_day,
      created_at = EXCLUDED.created_at, loaded_at = now()`);
}

async function run(): Promise<void> {
  const parsed = parseArgs(process.argv.slice(2));
  if (parsed.help) {
    console.log(forecastSeedHelp());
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
  const prisma = new PrismaClient({
    adapter: new PrismaPg({ connectionString }),
  });
  try {
    await prisma.$connect();
    const result = await seedForecastFixture(prisma, {
      outletId: parsed.outletId,
      email: parsed.email,
      throughDay: parsed.throughDay,
      databaseName: target.databaseName,
    });
    console.log(
      result.created
        ? 'Seed selesai.'
        : 'Fixture sudah lengkap; tidak ada duplikasi.',
    );
    console.log(`Database   : ${result.databaseName} @ ${target.host}`);
    console.log(`Outlet     : ${result.outletName} (${parsed.outletId})`);
    console.log(`Akun test  : ${result.userEmail}`);
    console.log(
      `Tanggal    : ${result.startDay} s.d. ${result.endDay} (120 hari)`,
    );
    console.log(`Item kode  : ${result.inventoryItemCode}`);
    console.log(`Item ID    : ${result.inventoryItemId}`);
    console.log(
      'Forecast   : GET /api/v1/analytics/forecast?inventoryItemId=<Item ID>',
    );
    console.log(
      'BI warehouse: 120 baris penjualan dan 121 gerakan stok demo dimuat.',
    );
    console.log(
      'Data demo ditandai synthetic dan hanya memakai item inventory khusus; transaksi/stok item lain tidak diubah.',
    );
  } finally {
    await prisma.$disconnect();
  }
}

if (
  path.basename(process.argv[1] ?? '').replace(/\.(?:js|ts)$/, '') ===
  'forecast-test-seed'
) {
  run().catch((error: unknown) => {
    console.error(
      error instanceof Error
        ? error.message
        : 'Seed gagal. Tidak ada detail sensitif yang ditampilkan.',
    );
    process.exitCode = 1;
  });
}
