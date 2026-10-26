import path from 'node:path';
import { PrismaPg } from '@prisma/adapter-pg';
import dotenv from 'dotenv';
import { Prisma, PrismaClient } from '../generated/prisma/client.js';
import {
  buildForecastScenario,
  ForecastScenarioSeed,
  SCENARIO_SEED_PREFIX,
  SCENARIO_SEED_DAYS,
} from './forecast-scenario.service.js';
import {
  assertDatabaseConfirmation,
  deterministicSeedHash,
  deterministicSeedUuid,
  localNoonUtc,
  parseStagingDatabaseTarget,
} from './forecast-test-seed.service.js';

const apiDirectory = path.resolve(
  path.dirname(process.argv[1] ?? process.cwd()),
  '../..',
);
const INSERT_CHUNK = 400;
const TRANSACTION_TIMEOUT_MS = 300_000;

type ScenarioArgs =
  | { help: true }
  | {
      help: false;
      outletId: string;
      email: string;
      confirmation: string;
      throughDay: string;
    };

export function parseScenarioArgs(args: string[]): ScenarioArgs {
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

export function forecastScenarioHelp(): string {
  return [
    'Buat skenario kafe lengkap 120 hari pada outlet dan akun Owner test yang dipilih.',
    'Fixture berisi 8 bahan baku, 7 menu aktif dengan resep (HPP dihitung dari resep),',
    'transaksi harian bervariasi (jumlah order mengikuti hari dalam minggu, tren, promo,',
    'dan hari tutup), konsumsi bahan yang diturunkan dari resep, serta saldo pembuka.',
    'Data ditandai kode DEMO-SCN-* dan hanya menulis pada outlet terpilih.',
    'Tidak mengubah transaksi, item, atau saldo stok yang sudah ada di luar fixture.',
    '',
    'Hanya PostgreSQL dengan suffix _staging/_stage/_test/_dev yang diizinkan; nama tanpa',
    'suffix perlu DEPLOYMENT_ENVIRONMENT=staging dan FORECAST_SEED_ALLOWED_DATABASES',
    '(host opsional lewat FORECAST_SEED_ALLOWED_DATABASE_HOSTS).',
    'Hanya satu outlet skenario yang diizinkan pada setiap database.',
    '',
    'Dari /workspace/apps/api di container API staging:',
    '  node dist/cli/forecast-scenario-seed.js --outlet <UUID> --user <email-owner-test> --confirm-database <nama_database> [--through-day YYYY-MM-DD]',
    '',
    'Tanggal default: hari ini menurut UTC; tanggal akhir dihitung inklusif.',
    'Perintah aman dijalankan ulang dengan outlet dan tanggal akhir yang sama.',
  ].join('\n');
}

type SeedResult = {
  outletName: string;
  userEmail: string;
  databaseName: string;
  startDay: string;
  endDay: string;
  created: boolean;
  ingredients: { id: string; code: string; name: string; baseUnit: string }[];
  totals: ForecastScenarioSeed['totals'] & { menus: number };
};

async function insertChunked<T>(
  rows: T[],
  insert: (batch: T[]) => Promise<unknown>,
): Promise<void> {
  for (let index = 0; index < rows.length; index += INSERT_CHUNK) {
    await insert(rows.slice(index, index + INSERT_CHUNK));
  }
}

async function seedScenarioFixture(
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

  const scenario = buildForecastScenario(
    outlet.id,
    input.throughDay,
    outlet.timezone,
  );

  return prisma.$transaction(
    async (tx) => {
      const [ordersInOtherOutlets, movementsInOtherOutlets] = await Promise.all(
        [
          tx.order.count({
            where: {
              idempotencyKey: { startsWith: `${SCENARIO_SEED_PREFIX}:` },
              NOT: { outletId: outlet.id },
            },
          }),
          tx.stockMovement.count({
            where: {
              idempotencyKey: { startsWith: `${SCENARIO_SEED_PREFIX}:` },
              NOT: { outletId: outlet.id },
            },
          }),
        ],
      );
      if (ordersInOtherOutlets + movementsInOtherOutlets > 0) {
        throw new Error(
          'Skenario dengan nama yang sama sudah ada pada outlet lain di database ini. Gunakan satu outlet staging khusus testing.',
        );
      }

      const ingredientCodes = scenario.ingredients.map((item) => item.code);
      const menuCodes = scenario.menus.map((menu) => menu.code);
      const [existingIngredients, existingMenus, existingRecipes] =
        await Promise.all([
          tx.inventoryItem.findMany({
            where: {
              OR: [
                { id: { in: scenario.ingredients.map((item) => item.id) } },
                { outletId: outlet.id, code: { in: ingredientCodes } },
              ],
            },
            select: { id: true, outletId: true, code: true },
          }),
          tx.menuItem.findMany({
            where: {
              OR: [
                { id: { in: scenario.menus.map((menu) => menu.id) } },
                { outletId: outlet.id, code: { in: menuCodes } },
              ],
            },
            select: { id: true, outletId: true, code: true },
          }),
          tx.inventoryRecipe.findMany({
            where: {
              outletId: outlet.id,
              menuItemId: { in: scenario.menus.map((menu) => menu.id) },
            },
            select: { id: true, menuItemId: true },
          }),
        ]);

      for (const ingredient of scenario.ingredients) {
        const byId = existingIngredients.find(
          (item) => item.id === ingredient.id,
        );
        const byCode = existingIngredients.find(
          (item) =>
            item.outletId === outlet.id && item.code === ingredient.code,
        );
        if (
          (byId &&
            (byId.outletId !== outlet.id || byId.code !== ingredient.code)) ||
          (byCode && byCode.id !== ingredient.id)
        ) {
          throw new Error(
            `Kode/ID bahan ${ingredient.code} berbenturan dengan data lain; seed dihentikan tanpa perubahan.`,
          );
        }
      }
      for (const menu of scenario.menus) {
        const byId = existingMenus.find((item) => item.id === menu.id);
        const byCode = existingMenus.find(
          (item) => item.outletId === outlet.id && item.code === menu.code,
        );
        if (
          (byId && (byId.outletId !== outlet.id || byId.code !== menu.code)) ||
          (byCode && byCode.id !== menu.id)
        ) {
          throw new Error(
            `Kode/ID menu ${menu.code} berbenturan dengan data lain; seed dihentikan tanpa perubahan.`,
          );
        }
        const recipe = existingRecipes.find(
          (item) => item.menuItemId === menu.id,
        );
        if (recipe && recipe.id !== scenarioRecipeId(scenario, menu.key)) {
          throw new Error(
            `Resep menu ${menu.code} sudah ada dengan ID berbeda; seed dihentikan tanpa perubahan.`,
          );
        }
      }

      const [existingOrders, existingMovements] = await Promise.all([
        tx.order.count({
          where: {
            outletId: outlet.id,
            idempotencyKey: { startsWith: `${scenario.prefix}:order:` },
          },
        }),
        tx.stockMovement.count({
          where: {
            outletId: outlet.id,
            idempotencyKey: { startsWith: `${scenario.prefix}:` },
          },
        }),
      ]);
      const complete =
        existingOrders === scenario.totals.orders &&
        existingMovements === scenario.totals.movements;
      if ((existingOrders > 0 || existingMovements > 0) && !complete) {
        throw new Error(
          `Fixture skenario ditemukan tetapi tidak lengkap (${existingOrders}/${scenario.totals.orders} order, ${existingMovements}/${scenario.totals.movements} gerakan stok). Tidak ada perubahan; periksa data seed pada outlet test.`,
        );
      }

      const newIngredients = scenario.ingredients.filter(
        (ingredient) =>
          !existingIngredients.some((item) => item.id === ingredient.id),
      );
      if (newIngredients.length > 0) {
        await tx.inventoryItem.createMany({
          data: newIngredients.map((ingredient) => ({
            id: ingredient.id,
            outletId: outlet.id,
            code: ingredient.code,
            name: ingredient.name,
            category: ingredient.category,
            type: ingredient.type,
            baseUnit: ingredient.baseUnit,
            onHand: new Prisma.Decimal(ingredient.onHand.toFixed(3)),
            reservedQuantity: new Prisma.Decimal(0),
            reorderLevel: new Prisma.Decimal(
              ingredient.reorderLevel.toFixed(3),
            ),
            averageUnitCost: new Prisma.Decimal(ingredient.unitCost.toFixed(2)),
            isActive: true,
          })),
        });
      }

      const newMenus = scenario.menus.filter(
        (menu) => !existingMenus.some((item) => item.id === menu.id),
      );
      if (newMenus.length > 0) {
        await tx.menuItem.createMany({
          data: newMenus.map((menu) => ({
            id: menu.id,
            outletId: outlet.id,
            code: menu.code,
            name: menu.name,
            category: menu.category,
            description: 'Menu skenario demo Forecast (synthetic).',
            price: new Prisma.Decimal(menu.price.toFixed(2)),
            status: 'ACTIVE',
            // HPP dihitung dari resep bahan, bukan angka manual.
            inventoryTracked: true,
            recipeKnown: true,
            targetMarginPercent: 60,
          })),
        });
      }

      const newRecipes = scenario.menus.filter(
        (menu) => !existingRecipes.some((item) => item.menuItemId === menu.id),
      );
      if (newRecipes.length > 0) {
        await tx.inventoryRecipe.createMany({
          data: newRecipes.map((menu) => ({
            id: scenarioRecipeId(scenario, menu.key),
            outletId: outlet.id,
            name: menu.name,
            menuItemId: menu.id,
          })),
        });
        await tx.recipeLine.createMany({
          data: newRecipes.flatMap((menu) =>
            menu.recipe.map((line) => ({
              id: deterministicSeedUuid(
                `${scenario.prefix}:recipe:${menu.key}:${line.ingredientKey}`,
              ),
              outletId: outlet.id,
              recipeId: scenarioRecipeId(scenario, menu.key),
              menuItemId: menu.id,
              inventoryItemId: ingredientId(scenario, line.ingredientKey),
              modifierId: '',
              quantity: new Prisma.Decimal(line.quantity.toFixed(3)),
            })),
          ),
        });
      }

      if (!complete) {
        const orders: Prisma.OrderCreateManyInput[] = [];
        const lines: Prisma.OrderLineCreateManyInput[] = [];
        const statusEvents: Prisma.OrderStatusEventCreateManyInput[] = [];
        const components: Prisma.TransactionItemComponentCreateManyInput[] = [];
        const movements: Prisma.StockMovementCreateManyInput[] = [];

        // Opening balance is recorded before any sale on the first day.
        const openingAt = new Date(
          localNoonUtc(scenario.startDay, outlet.timezone).getTime() -
            6 * 60 * 60 * 1000,
        );
        for (const ingredient of scenario.ingredients) {
          const id = deterministicSeedUuid(
            `${scenario.prefix}:opening:${ingredient.key}`,
          );
          const quantity = ingredient.openingQuantity;
          movements.push({
            id,
            outletId: outlet.id,
            inventoryItemId: ingredient.id,
            kind: 'RECEIPT',
            quantityDelta: new Prisma.Decimal(quantity.toFixed(3)),
            unitCostSnapshot: new Prisma.Decimal(
              ingredient.unitCost.toFixed(2),
            ),
            valueDelta: new Prisma.Decimal(
              (quantity * ingredient.unitCost).toFixed(2),
            ),
            idempotencyKey: `${scenario.prefix}:opening:${ingredient.key}`,
            reason: 'Forecast scenario seed: saldo pembuka bahan demo',
            createdById: user.id,
            createdAt: openingAt,
          });
        }

        for (const day of scenario.days) {
          for (const order of day.orders) {
            orders.push({
              id: order.id,
              outletId: outlet.id,
              idempotencyKey: order.key,
              idempotencyHash: deterministicSeedHash(`${order.key}:hash`),
              fulfillmentStatus: 'COMPLETED',
              paymentMethod: order.paymentMethod,
              channel: order.channel,
              currency: 'IDR',
              timezoneSnapshot: outlet.timezone,
              localDay: day.day,
              localHour: order.hour,
              subtotalAmount: order.subtotal,
              discountAmount: 0,
              serviceCharge: 0,
              taxAmount: 0,
              roundingAdjustment: 0,
              totalAmount: order.total,
              amountReceived: order.total,
              changeAmount: 0,
              createdById: user.id,
              createdAt: order.occurredAt,
              updatedAt: order.occurredAt,
            });
            statusEvents.push({
              id: deterministicSeedUuid(`${order.key}:status`),
              outletId: outlet.id,
              orderId: order.id,
              actorUserId: user.id,
              fromStatus: null,
              toStatus: 'COMPLETED',
              occurredAt: order.occurredAt,
            });

            for (const line of order.lines) {
              const menu = scenario.menus.find(
                (candidate) => candidate.key === line.menuKey,
              )!;
              lines.push({
                id: line.id,
                orderId: order.id,
                outletId: outlet.id,
                productId: line.productId,
                menuItemId: menu.id,
                name: line.name,
                quantity: line.quantity,
                unitPrice: line.unitPrice,
                total: line.total,
                options: [],
                modifierIds: [],
                recipeSnapshot: menu.recipe.map((recipeLine) => {
                  const ingredient = scenario.ingredients.find(
                    (candidate) => candidate.key === recipeLine.ingredientKey,
                  )!;
                  return {
                    inventoryItemId: ingredient.id,
                    code: ingredient.code,
                    name: ingredient.name,
                    baseUnit: ingredient.baseUnit,
                    quantity: recipeLine.quantity.toFixed(3),
                    unitCostSnapshot: ingredient.unitCost.toFixed(2),
                  };
                }),
                categorySnapshot: menu.category,
                // Snapshot HPP is per one menu; analytics multiplies it by quantity.
                hppSnapshot: menu.hpp,
                recipeSnapshotKnown: true,
                menuPriceSnapshot: menu.price,
                modifierIdsSnapshot: [],
                modifierPriceSnapshot: 0,
                modifierSnapshot: [],
                taxSnapshot: 0,
                createdAt: order.occurredAt,
              });

              for (const component of line.components) {
                const ingredient = scenario.ingredients.find(
                  (candidate) => candidate.key === component.ingredientKey,
                )!;
                components.push({
                  id: component.id,
                  outletId: outlet.id,
                  orderLineId: line.id,
                  inventoryItemId: ingredient.id,
                  ingredientCode: ingredient.code,
                  ingredientName: ingredient.name,
                  baseUnit: ingredient.baseUnit,
                  modifierId: '',
                  modifierName: '',
                  modifierIds: [],
                  quantityPerMenu: new Prisma.Decimal(
                    component.quantityPerMenu.toFixed(3),
                  ),
                  totalQuantity: new Prisma.Decimal(
                    component.totalQuantity.toFixed(3),
                  ),
                  unitCostSnapshot: new Prisma.Decimal(
                    component.unitCost.toFixed(2),
                  ),
                  createdAt: order.occurredAt,
                });
                movements.push({
                  id: deterministicSeedUuid(
                    `${scenario.prefix}:movement:${line.id}:${component.ingredientKey}`,
                  ),
                  outletId: outlet.id,
                  inventoryItemId: ingredient.id,
                  kind: 'SALE_CONSUMPTION',
                  quantityDelta: new Prisma.Decimal(
                    `-${component.totalQuantity.toFixed(3)}`,
                  ),
                  unitCostSnapshot: new Prisma.Decimal(
                    component.unitCost.toFixed(2),
                  ),
                  valueDelta: new Prisma.Decimal(
                    `-${(component.totalQuantity * component.unitCost).toFixed(2)}`,
                  ),
                  idempotencyKey: `${scenario.prefix}:movement:${line.id}:${component.ingredientKey}`,
                  orderLineId: line.id,
                  createdById: user.id,
                  createdAt: order.occurredAt,
                });
              }
            }
          }
        }

        await insertChunked(orders, (batch) =>
          tx.order.createMany({ data: batch }),
        );
        await insertChunked(lines, (batch) =>
          tx.orderLine.createMany({ data: batch }),
        );
        await insertChunked(statusEvents, (batch) =>
          tx.orderStatusEvent.createMany({ data: batch }),
        );
        await insertChunked(components, (batch) =>
          tx.transactionItemComponent.createMany({ data: batch }),
        );
        await insertChunked(movements, (batch) =>
          tx.stockMovement.createMany({ data: batch }),
        );
      }

      await refreshScenarioWarehouse(tx, outlet.id, outlet.timezone, scenario);

      return {
        outletName: outlet.name,
        userEmail: user.email,
        databaseName: input.databaseName,
        startDay: scenario.startDay,
        endDay: input.throughDay,
        created: !complete,
        ingredients: scenario.ingredients.map((ingredient) => ({
          id: ingredient.id,
          code: ingredient.code,
          name: ingredient.name,
          baseUnit: ingredient.baseUnit,
        })),
        totals: { ...scenario.totals, menus: scenario.menus.length },
      };
    },
    { timeout: TRANSACTION_TIMEOUT_MS, maxWait: 15_000 },
  );
}

const scenarioRecipeId = (scenario: ForecastScenarioSeed, menuKey: string) =>
  deterministicSeedUuid(`${scenario.prefix}:recipe:${menuKey}`);
const ingredientId = (scenario: ForecastScenarioSeed, ingredientKey: string) =>
  scenario.ingredients.find((item) => item.key === ingredientKey)!.id;

async function refreshScenarioWarehouse(
  tx: Prisma.TransactionClient,
  outletId: string,
  timezone: string,
  scenario: ForecastScenarioSeed,
): Promise<void> {
  const dims = scenario.ingredients.map(
    (ingredient) => Prisma.sql`(
      ${outletId}::uuid, ${ingredient.id}::uuid, ${ingredient.code},
      ${ingredient.name}, ${ingredient.category}, ${ingredient.baseUnit}, true, now()
    )`,
  );
  await tx.$executeRaw(Prisma.sql`
    INSERT INTO analytics.dim_inventory_item
      (outlet_id, inventory_item_id, code, name, category, base_unit, is_active, refreshed_at)
    VALUES ${Prisma.join(dims)}
    ON CONFLICT (outlet_id, inventory_item_id) DO UPDATE SET
      code = EXCLUDED.code, name = EXCLUDED.name, category = EXCLUDED.category,
      base_unit = EXCLUDED.base_unit, is_active = EXCLUDED.is_active, refreshed_at = now()`);

  const saleFacts = scenario.days.flatMap((day) =>
    day.orders.flatMap((order) =>
      order.lines.map(
        (line) => Prisma.sql`(
          ${line.id}::uuid, ${outletId}::uuid, ${order.id}::uuid,
          ${day.day}::date, ${order.hour}::smallint, ${line.productId},
          ${line.name}, ${line.category}, ${order.paymentMethod},
          ${line.quantity}::integer, ${line.total}::bigint, 0::bigint,
          ${line.hpp}::bigint
        )`,
      ),
    ),
  );
  for (let index = 0; index < saleFacts.length; index += INSERT_CHUNK) {
    await tx.$executeRaw(Prisma.sql`
      INSERT INTO analytics.fact_sale_line (
        order_line_id, outlet_id, order_id, local_day, local_hour, product_id,
        product_name, category, payment_method, quantity, gross_amount,
        discount_amount, hpp_amount
      ) VALUES ${Prisma.join(saleFacts.slice(index, index + INSERT_CHUNK))}
      ON CONFLICT (order_line_id) DO UPDATE SET
        order_id = EXCLUDED.order_id, local_day = EXCLUDED.local_day,
        local_hour = EXCLUDED.local_hour, product_id = EXCLUDED.product_id,
        product_name = EXCLUDED.product_name, category = EXCLUDED.category,
        payment_method = EXCLUDED.payment_method, quantity = EXCLUDED.quantity,
        gross_amount = EXCLUDED.gross_amount, discount_amount = EXCLUDED.discount_amount,
        hpp_amount = EXCLUDED.hpp_amount, loaded_at = now()`);
  }

  const movementFacts: Prisma.Sql[] = [];
  const openingAt = new Date(
    localNoonUtc(scenario.startDay, timezone).getTime() - 6 * 60 * 60 * 1000,
  );
  for (const ingredient of scenario.ingredients) {
    movementFacts.push(Prisma.sql`(
      ${deterministicSeedUuid(`${scenario.prefix}:opening:${ingredient.key}`)}::uuid,
      ${outletId}::uuid, ${ingredient.id}::uuid, 'RECEIPT',
      ${ingredient.openingQuantity.toFixed(3)}::numeric,
      ${(ingredient.openingQuantity * ingredient.unitCost).toFixed(2)}::numeric,
      ${scenario.startDay}::date, ${openingAt}::timestamptz
    )`);
  }
  for (const day of scenario.days) {
    for (const order of day.orders) {
      for (const line of order.lines) {
        for (const component of line.components) {
          movementFacts.push(Prisma.sql`(
            ${deterministicSeedUuid(`${scenario.prefix}:movement:${line.id}:${component.ingredientKey}`)}::uuid,
            ${outletId}::uuid, ${ingredientId(scenario, component.ingredientKey)}::uuid,
            'SALE_CONSUMPTION',
            ${`-${component.totalQuantity.toFixed(3)}`}::numeric,
            ${`-${(component.totalQuantity * component.unitCost).toFixed(2)}`}::numeric,
            ${day.day}::date, ${order.occurredAt.toISOString()}::timestamptz
          )`);
        }
      }
    }
  }
  for (let index = 0; index < movementFacts.length; index += INSERT_CHUNK) {
    await tx.$executeRaw(Prisma.sql`
      INSERT INTO analytics.fact_stock_movement (
        movement_id, outlet_id, inventory_item_id, kind, quantity_delta,
        value_delta, local_day, created_at
      ) VALUES ${Prisma.join(movementFacts.slice(index, index + INSERT_CHUNK))}
      ON CONFLICT (movement_id) DO UPDATE SET
        kind = EXCLUDED.kind, quantity_delta = EXCLUDED.quantity_delta,
        value_delta = EXCLUDED.value_delta, local_day = EXCLUDED.local_day,
        created_at = EXCLUDED.created_at, loaded_at = now()`);
  }
}

async function run(): Promise<void> {
  const parsed = parseScenarioArgs(process.argv.slice(2));
  if (parsed.help) {
    console.log(forecastScenarioHelp());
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
    const result = await seedScenarioFixture(prisma, {
      outletId: parsed.outletId,
      email: parsed.email,
      throughDay: parsed.throughDay,
      databaseName: target.databaseName,
    });
    console.log(
      result.created
        ? 'Seed skenario selesai.'
        : 'Skenario sudah lengkap; tidak ada duplikasi.',
    );
    console.log(`Database   : ${result.databaseName} @ ${target.host}`);
    console.log(`Outlet     : ${result.outletName} (${parsed.outletId})`);
    console.log(`Akun test  : ${result.userEmail}`);
    console.log(
      `Tanggal    : ${result.startDay} s.d. ${result.endDay} (${SCENARIO_SEED_DAYS} hari)`,
    );
    console.log(
      `Transaksi  : ${result.totals.orders} order, ${result.totals.lines} order line, ${result.totals.units} unit menu`,
    );
    console.log(
      `Katalog    : ${result.ingredients.length} bahan, ${result.totals.menus} menu aktif dengan resep`,
    );
    console.log(
      `Warehouse  : ${result.totals.lines} baris penjualan dan ${result.totals.movements} gerakan stok`,
    );
    console.log('Bahan untuk Forecast (inventoryItemId):');
    for (const ingredient of result.ingredients) {
      console.log(
        `  ${ingredient.code.padEnd(16)} ${ingredient.baseUnit.padEnd(11)} ${ingredient.id}  ${ingredient.name}`,
      );
    }
    console.log(
      'Forecast   : GET /api/v1/analytics/forecast?inventoryItemId=<Item ID di atas>',
    );
    console.log('Menu       : GET /api/v1/analytics/sales-forecast?limit=5');
    console.log(
      'Data demo ditandai synthetic/DEMO-SCN dan hanya memakai bahan, menu, serta transaksi fixture ini.',
    );
  } finally {
    await prisma.$disconnect();
  }
}

if (
  path.basename(process.argv[1] ?? '').replace(/\.(?:js|ts)$/, '') ===
  'forecast-scenario-seed'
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
