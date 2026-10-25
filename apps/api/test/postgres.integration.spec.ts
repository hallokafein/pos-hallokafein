import { execFileSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import path from 'node:path';
import { Client } from 'pg';
import { PrismaPg } from '@prisma/adapter-pg';
import { Prisma, PrismaClient } from '../src/generated/prisma/client.js';
import { CreateOrderDto } from '../src/orders/order.dto.js';
import { PaymentMethod } from '../src/generated/prisma/enums.js';
import { OrdersService } from '../src/orders/orders.service.js';
import { InventoryService } from '../src/inventory/inventory.service.js';
import { PrismaService } from '../src/prisma/prisma.service.js';

const databaseUrl = process.env.POSTGRES_TEST_DATABASE_URL;
const postgresDescribe = databaseUrl ? describe : describe.skip;

postgresDescribe('PostgreSQL migrations and order transactions', () => {
  let schema: string;
  let schemaUrl: string;
  let admin: Client;
  let prisma: PrismaClient;
  let orders: OrdersService;
  let outletId: string;

  beforeAll(async () => {
    if (!databaseUrl) return;
    schema = `pos_it_${randomUUID().replaceAll('-', '')}`;
    schemaUrl = withSchema(databaseUrl, schema);
    admin = new Client({ connectionString: databaseUrl });
    await admin.connect();
    await admin.query(`CREATE SCHEMA "${schema}"`);

    const apiDirectory = process.cwd();
    const prismaCli = path.resolve(
      apiDirectory,
      '../../node_modules/prisma/build/index.js',
    );
    execFileSync(
      process.execPath,
      [prismaCli, 'migrate', 'deploy', '--config', 'prisma.config.ts'],
      {
        cwd: apiDirectory,
        env: { ...process.env, DATABASE_URL: schemaUrl },
        stdio: 'pipe',
      },
    );

    prisma = new PrismaClient({
      adapter: new PrismaPg(
        { connectionString: schemaUrl, options: `-c search_path=${schema}` },
        { schema },
      ),
    });
    await prisma.$connect();
    orders = new OrdersService(prisma as unknown as PrismaService);
    const outlet = await prisma.outlet.create({
      data: { name: 'Integration outlet' },
    });
    outletId = outlet.id;
    const inventoryItem = await prisma.inventoryItem.create({
      data: {
        outletId,
        code: 'integration-oat-milk',
        name: 'Oat milk',
        baseUnit: 'MILLILITER',
        onHand: 1000,
        averageUnitCost: 120,
      },
    });
    const menuItem = await prisma.menuItem.create({
      data: {
        outletId,
        code: 'integration-latte',
        name: 'Latte catalog',
        category: 'Coffee',
        description: 'PostgreSQL integration fixture',
        price: new Prisma.Decimal(100000),
        modifierGroups: [
          {
            id: 'milk',
            title: 'Milk',
            required: true,
            maxSelections: 1,
            options: [
              { id: 'regular', name: 'Regular', priceAdjustment: 0 },
              { id: 'oat', name: 'Oat', priceAdjustment: 10000 },
            ],
          },
        ],
      },
    });
    await prisma.modifierGroup.create({
      data: { id: 'milk', outletId, code: 'milk', title: 'Milk' },
    });
    await prisma.modifierOption.createMany({
      data: [
        {
          id: 'regular',
          outletId,
          groupId: 'milk',
          code: 'regular',
          name: 'Regular',
          priceAdjustment: 0,
        },
        {
          id: 'oat',
          outletId,
          groupId: 'milk',
          code: 'oat',
          name: 'Oat',
          priceAdjustment: 10000,
        },
      ],
    });
    const menuGroupId = randomUUID();
    await prisma.menuModifierGroup.create({
      data: {
        id: menuGroupId,
        outletId,
        menuItemId: menuItem.id,
        groupId: 'milk',
        required: true,
        minSelections: 1,
        maxSelections: 1,
      },
    });
    await prisma.menuModifierGroupOption.createMany({
      data: [
        { outletId, menuGroupId, groupId: 'milk', modifierId: 'regular' },
        { outletId, menuGroupId, groupId: 'milk', modifierId: 'oat' },
      ],
    });
    const recipe = await prisma.inventoryRecipe.create({
      data: {
        outletId,
        name: 'Latte catalog',
        menuItemId: menuItem.id,
      },
    });
    await prisma.recipeLine.create({
      data: {
        outletId,
        recipeId: recipe.id,
        menuItemId: menuItem.id,
        inventoryItemId: inventoryItem.id,
        quantity: new Prisma.Decimal(200),
      },
    });
  }, 120_000);

  afterAll(async () => {
    if (prisma) await prisma.$disconnect();
    if (admin) {
      if (schema) {
        await admin.query(`DROP SCHEMA IF EXISTS "${schema}" CASCADE`);
      }
      await admin.end();
    }
  });

  it('deploys all migrations into an isolated empty schema with catalog/order fields', async () => {
    const columns = await prisma.$queryRaw<
      Array<{ table_name: string; column_name: string }>
    >`
        SELECT table_name, column_name
        FROM information_schema.columns
        WHERE table_schema = ${schema}
      `;
    const present = new Set(
      columns.map((column) => `${column.table_name}.${column.column_name}`),
    );

    for (const required of [
      'menu_items.category',
      'menu_items.modifier_groups',
      'menu_items.target_margin_percent',
      'order_lines.modifier_ids',
      'orders.idempotency_key',
      'orders.total_amount',
      'inventory_items.on_hand',
      'inventory_items.reserved_quantity',
      'inventory_reservations.status',
      'inventory_reservations.quantity',
      'inventory_recipes.name',
      'inventory_recipes.menu_item_id',
      'recipe_lines.recipe_id',
      'recipe_lines.quantity',
      'goods_receipts.idempotency_key',
      'stock_movements.quantity_delta',
      'order_lines.recipe_snapshot',
      'order_status_events.to_status',
      'inventory_items.opened_shelf_life_days',
      'inventory_package_lots.sealed_count',
      'opened_inventory_packages.remaining_quantity',
      'opened_inventory_packages.use_by_at',
      'recipe_size_variants.price_adjustment',
    ]) {
      expect(present.has(required)).toBe(true);
    }
    expect(present.has('orders.service_charge')).toBe(true);
    expect(await prisma.menuItem.count({ where: { outletId } })).toBe(1);
    expect(await prisma.inventoryItem.count({ where: { outletId } })).toBe(1);
    expect(await prisma.inventoryRecipe.count({ where: { outletId } })).toBe(1);
    expect(await prisma.recipeLine.count({ where: { outletId } })).toBe(1);
  });

  it('persists catalog-derived totals and returns the stored result on retry', async () => {
    const input: CreateOrderDto = {
      idempotencyKey: `integration-${randomUUID()}`,
      createdAt: new Date().toISOString(),
      paymentMethod:
        PaymentMethod.CASH as unknown as CreateOrderDto['paymentMethod'],
      amountReceived: 130000,
      lines: [
        {
          productId: 'integration-latte',
          quantity: 1,
          modifierIds: ['oat'],
          options: ['Oat'],
        },
      ],
    };

    const first = await orders.create(outletId, input);
    const retry = await orders.create(outletId, input);
    const stored = await prisma.order.findUniqueOrThrow({
      where: {
        outletId_idempotencyKey: {
          outletId,
          idempotencyKey: input.idempotencyKey,
        },
      },
      include: { lines: true },
    });

    expect(first).toMatchObject({
      subtotal: 110000,
      discount: 0,
      serviceCharge: 0,
      tax: 12100,
      total: 122000,
      amountReceived: 130000,
      change: 8000,
    });
    expect(retry.id).toBe(first.id);
    expect(stored.subtotalAmount).toBe(110000);
    expect(stored.totalAmount).toBe(122000);
    expect(stored.roundingAdjustment).toBe(-100);
    expect(stored.serviceCharge).toBe(0);
    expect(stored.taxAmount).toBe(12100);
    expect(stored.lines).toHaveLength(1);
    expect(stored.lines[0].menuItemId).toBeDefined();
    expect(stored.lines[0].recipeSnapshot).toMatchObject([
      {
        code: 'integration-oat-milk',
        name: 'Oat milk',
        baseUnit: 'MILLILITER',
        quantity: '200',
      },
    ]);
    expect(stored.lines[0]).toMatchObject({
      productId: 'integration-latte',
      name: 'Latte catalog',
      unitPrice: 110000,
      total: 110000,
      modifierIds: ['oat'],
      options: ['Oat'],
    });
    expect(stored.lines[0].outletId).toBe(outletId);
    expect(await prisma.order.count()).toBe(1);
    const reservation = await prisma.inventoryReservation.findFirstOrThrow({
      where: { outletId, orderLineId: stored.lines[0].id },
    });
    expect(reservation.status).toBe('ACTIVE');
    expect(reservation.quantity.toNumber()).toBe(200);
    expect(
      (
        await prisma.inventoryItem.findFirstOrThrow({ where: { outletId } })
      ).reservedQuantity.toNumber(),
    ).toBe(200);

    const completed = await orders.updateFulfillment(
      outletId,
      input.idempotencyKey,
      'COMPLETED',
    );
    const retriedCompletion = await orders.updateFulfillment(
      outletId,
      input.idempotencyKey,
      'COMPLETED',
    );
    expect(completed.fulfillmentStatus).toBe('completed');
    expect(retriedCompletion.fulfillmentStatus).toBe('completed');
    expect(
      (
        await prisma.inventoryItem.findFirstOrThrow({ where: { outletId } })
      ).onHand.toNumber(),
    ).toBe(800);
    expect(
      (
        await prisma.inventoryItem.findFirstOrThrow({ where: { outletId } })
      ).reservedQuantity.toNumber(),
    ).toBe(0);
    expect(
      (
        await prisma.inventoryReservation.findUniqueOrThrow({
          where: { id: reservation.id },
        })
      ).status,
    ).toBe('CONSUMED');
    expect(
      await prisma.stockMovement.count({
        where: { outletId, kind: 'SALE_CONSUMPTION' },
      }),
    ).toBe(1);
    expect(
      await prisma.orderStatusEvent.count({
        where: { outletId, orderId: stored.id, toStatus: 'COMPLETED' },
      }),
    ).toBe(1);
  });

  it('rejects stock shortages and competing checkouts without partial reservations', async () => {
    await prisma.inventoryItem.updateMany({
      where: { outletId },
      data: { reservedQuantity: new Prisma.Decimal(0) },
    });
    const orderCountBefore = await prisma.order.count({ where: { outletId } });
    const reservationCountBefore = await prisma.inventoryReservation.count({
      where: { outletId },
    });
    await prisma.inventoryItem.updateMany({
      where: { outletId },
      data: { onHand: new Prisma.Decimal(960) },
    });
    await prisma.recipeLine.updateMany({
      where: { outletId },
      data: { quantity: new Prisma.Decimal(150) },
    });
    const makeInput = (
      idempotencyKey: string,
      quantity: number,
    ): CreateOrderDto => ({
      idempotencyKey,
      createdAt: new Date().toISOString(),
      paymentMethod:
        PaymentMethod.QRIS as unknown as CreateOrderDto['paymentMethod'],
      lines: [
        {
          productId: 'integration-latte',
          quantity,
          modifierIds: ['oat'],
          options: ['Oat'],
        },
      ],
    });

    await expect(
      orders.create(outletId, makeInput(`short-${randomUUID()}`, 20)),
    ).rejects.toThrow('3000 required');
    expect(await prisma.order.count({ where: { outletId } })).toBe(
      orderCountBefore,
    );
    expect(
      await prisma.inventoryReservation.count({ where: { outletId } }),
    ).toBe(reservationCountBefore);
    expect(
      (
        await prisma.inventoryItem.findFirstOrThrow({ where: { outletId } })
      ).reservedQuantity.toNumber(),
    ).toBe(0);

    const keys = [`race-a-${randomUUID()}`, `race-b-${randomUUID()}`];
    const attempts = await Promise.allSettled([
      orders.create(outletId, makeInput(keys[0], 6)),
      orders.create(outletId, makeInput(keys[1], 1)),
    ]);
    expect(
      attempts.filter((attempt) => attempt.status === 'fulfilled'),
    ).toHaveLength(1);
    expect(await prisma.order.count({ where: { outletId } })).toBe(
      orderCountBefore + 1,
    );
    expect(
      await prisma.inventoryReservation.count({ where: { outletId } }),
    ).toBe(reservationCountBefore + 1);
    const inventory = await prisma.inventoryItem.findFirstOrThrow({
      where: { outletId },
    });
    expect(inventory.reservedQuantity.toNumber()).toBe(900);
    expect(inventory.onHand.sub(inventory.reservedQuantity).toNumber()).toBe(
      60,
    );
  });

  it('tracks package receipts, opened-package waste, FIFO sales, and expiry waste', async () => {
    const actor = await prisma.user.create({
      data: {
        outletId,
        name: 'Inventory integration user',
        email: `inventory-${randomUUID()}@example.test`,
        passwordHash: 'integration-test-only',
        role: 'OWNER',
      },
    });
    const inventory = new InventoryService(prisma as unknown as PrismaService);
    const newTrackedItem = async (name: string, suffix: string) =>
      prisma.inventoryItem.create({
        data: {
          outletId,
          code: `tracked-${suffix}-${randomUUID()}`,
          name,
          baseUnit: 'MILLILITER',
          packageLabel: 'bottle',
          packageQuantity: new Prisma.Decimal(100),
          openedShelfLifeDays: 3,
          onHand: 0,
          averageUnitCost: 0,
        },
      });
    const expiryDate = (daysFromToday: number) => {
      const date = new Date();
      date.setUTCDate(date.getUTCDate() + daysFromToday);
      return date.toISOString().slice(0, 10);
    };

    const discardItem = await newTrackedItem('Discard test milk', 'discard');
    const discardLot = await inventory.receivePackages(
      outletId,
      actor.id,
      discardItem.id,
      {
        idempotencyKey: `discard-receipt-${randomUUID()}`,
        packageCount: 1,
        unitCost: 30,
        supplierExpiresAt: expiryDate(10),
      },
    );
    const openedForDiscard = await inventory.openPackage(
      outletId,
      actor.id,
      discardLot.id,
      { idempotencyKey: `open-discard-${randomUUID()}` },
    );
    const discardInput = {
      idempotencyKey: `waste-open-${randomUUID()}`,
      reason: 'Integration test discard',
    };
    const discardedMovement = await inventory.discardPackage(
      outletId,
      actor.id,
      openedForDiscard.id,
      discardInput,
    );
    await inventory.discardPackage(
      outletId,
      actor.id,
      openedForDiscard.id,
      discardInput,
    );
    expect(discardedMovement.kind).toBe('WASTE');
    expect(discardedMovement.quantityDelta.toNumber()).toBe(-100);
    expect(
      (
        await prisma.inventoryItem.findUniqueOrThrow({
          where: { id: discardItem.id },
        })
      ).onHand.toNumber(),
    ).toBe(0);
    expect(
      await prisma.stockMovement.count({
        where: {
          outletId,
          idempotencyKey: `waste:${discardInput.idempotencyKey}`,
        },
      }),
    ).toBe(1);
    expect(
      await prisma.openedInventoryPackage.findUniqueOrThrow({
        where: { id: openedForDiscard.id },
      }),
    ).toMatchObject({
      status: 'DISCARDED',
      remainingQuantity: new Prisma.Decimal(0),
    });

    const saleItem = await newTrackedItem('FIFO test milk', 'fifo');
    const expiredLot = await inventory.receivePackages(
      outletId,
      actor.id,
      saleItem.id,
      {
        idempotencyKey: `expired-receipt-${randomUUID()}`,
        packageCount: 1,
        unitCost: 40,
        supplierExpiresAt: expiryDate(-2),
      },
    );
    const validLot = await inventory.receivePackages(
      outletId,
      actor.id,
      saleItem.id,
      {
        idempotencyKey: `valid-receipt-${randomUUID()}`,
        packageCount: 2,
        unitCost: 50,
        supplierExpiresAt: expiryDate(10),
      },
    );
    const openedForSale = await inventory.openPackage(
      outletId,
      actor.id,
      validLot.id,
      { idempotencyKey: `open-sale-${randomUUID()}` },
    );
    const menuItem = await prisma.menuItem.create({
      data: {
        outletId,
        code: `fifo-latte-${randomUUID()}`,
        name: 'FIFO Latte',
        price: new Prisma.Decimal(1000),
        inventoryTracked: true,
      },
    });
    const recipe = await prisma.inventoryRecipe.create({
      data: { outletId, name: 'FIFO Latte', menuItemId: menuItem.id },
    });
    await prisma.recipeLine.create({
      data: {
        outletId,
        recipeId: recipe.id,
        menuItemId: menuItem.id,
        inventoryItemId: saleItem.id,
        quantity: new Prisma.Decimal(25),
      },
    });
    const orderInput: CreateOrderDto = {
      idempotencyKey: `fifo-order-${randomUUID()}`,
      createdAt: new Date().toISOString(),
      paymentMethod:
        PaymentMethod.QRIS as unknown as CreateOrderDto['paymentMethod'],
      lines: [{ productId: menuItem.code, quantity: 1 }],
    };
    await orders.create(outletId, orderInput, actor.id);
    await orders.updateFulfillment(
      outletId,
      orderInput.idempotencyKey,
      'COMPLETED',
      actor.id,
    );
    await orders.updateFulfillment(
      outletId,
      orderInput.idempotencyKey,
      'COMPLETED',
      actor.id,
    );

    expect(
      (
        await prisma.inventoryPackageLot.findUniqueOrThrow({
          where: { id: expiredLot.id },
        })
      ).sealedCount,
    ).toBe(0);
    expect(
      (
        await prisma.inventoryPackageLot.findUniqueOrThrow({
          where: { id: validLot.id },
        })
      ).sealedCount,
    ).toBe(1);
    expect(
      (
        await prisma.openedInventoryPackage.findUniqueOrThrow({
          where: { id: openedForSale.id },
        })
      ).remainingQuantity.toNumber(),
    ).toBe(75);
    expect(
      (
        await prisma.inventoryItem.findUniqueOrThrow({
          where: { id: saleItem.id },
        })
      ).onHand.toNumber(),
    ).toBe(175);
    expect(
      await prisma.stockMovement.count({
        where: {
          outletId,
          inventoryItemId: saleItem.id,
          kind: 'WASTE',
          reason: 'Expired sealed package',
        },
      }),
    ).toBe(1);
    expect(
      await prisma.stockMovement.count({
        where: {
          outletId,
          inventoryItemId: saleItem.id,
          kind: 'SALE_CONSUMPTION',
        },
      }),
    ).toBe(1);
    const movements = await prisma.stockMovement.findMany({
      where: { outletId, inventoryItemId: saleItem.id },
    });
    expect(
      movements.reduce(
        (total, movement) => total + movement.quantityDelta.toNumber(),
        0,
      ),
    ).toBe(175);
  });

  it('rejects a forged price snapshot without partially persisting the order', async () => {
    const input: CreateOrderDto = {
      idempotencyKey: `tampered-${randomUUID()}`,
      createdAt: new Date().toISOString(),
      paymentMethod:
        PaymentMethod.QRIS as unknown as CreateOrderDto['paymentMethod'],
      subtotal: 1,
      discount: 0,
      serviceCharge: 0,
      tax: 0,
      total: 1,
      lines: [
        {
          productId: 'integration-latte',
          quantity: 1,
          modifierIds: ['oat'],
          unitPrice: 1,
          total: 1,
        },
      ],
    };

    await expect(orders.create(outletId, input)).rejects.toThrow(
      'does not match the server-calculated amount',
    );
    expect(
      await prisma.order.count({
        where: { idempotencyKey: input.idempotencyKey },
      }),
    ).toBe(0);
  });

  it('uses the manual HPP as the order line snapshot when set and the recipe HPP otherwise', async () => {
    const makeInput = (key: string): CreateOrderDto => ({
      idempotencyKey: key,
      createdAt: new Date().toISOString(),
      paymentMethod:
        PaymentMethod.QRIS as unknown as CreateOrderDto['paymentMethod'],
      lines: [
        {
          productId: 'integration-latte',
          quantity: 1,
          modifierIds: ['regular'],
          options: ['Regular'],
        },
      ],
    });

    await prisma.inventoryItem.updateMany({
      where: { outletId, code: 'integration-oat-milk' },
      data: { onHand: new Prisma.Decimal(100000), reservedQuantity: 0 },
    });
    const recipeKey = `manual-hpp-recipe-${randomUUID()}`;
    await orders.create(outletId, makeInput(recipeKey));
    const recipeLine = await prisma.orderLine.findFirstOrThrow({
      where: { order: { outletId, idempotencyKey: recipeKey } },
    });
    const recipeHpp = recipeLine.hppSnapshot;
    expect(recipeHpp).toBeGreaterThan(0);

    await prisma.menuItem.updateMany({
      where: { outletId, code: 'integration-latte' },
      data: { manualHpp: 25000 },
    });
    const manualKey = `manual-hpp-manual-${randomUUID()}`;
    await orders.create(outletId, makeInput(manualKey));
    const manualLine = await prisma.orderLine.findFirstOrThrow({
      where: { order: { outletId, idempotencyKey: manualKey } },
    });
    expect(manualLine.hppSnapshot).toBe(25000);
    expect(manualLine.hppSnapshot).not.toBe(recipeHpp);
  });

  it('stores a size price adjustment and defaults it to 0 when omitted', async () => {
    const recipe = await prisma.inventoryRecipe.findFirstOrThrow({
      where: { outletId },
    });
    const menuItemId = recipe.menuItemId as string;
    const large = await prisma.recipeSizeVariant.create({
      data: {
        outletId,
        recipeId: recipe.id,
        menuItemId,
        name: 'Large',
        priceAdjustment: 6000,
        sortOrder: 2,
      },
    });
    const regular = await prisma.recipeSizeVariant.create({
      data: {
        outletId,
        recipeId: recipe.id,
        menuItemId,
        name: 'Regular',
        sortOrder: 0,
      },
    });

    const stored = await prisma.recipeSizeVariant.findMany({
      where: { id: { in: [large.id, regular.id] } },
      orderBy: { sortOrder: 'asc' },
    });
    expect(stored.map((size) => [size.name, size.priceAdjustment])).toEqual([
      ['Regular', 0],
      ['Large', 6000],
    ]);
  });
});

function withSchema(connectionString: string, schema: string): string {
  const url = new URL(connectionString);
  url.searchParams.set('schema', schema);
  return url.toString();
}
