import { createHash, randomUUID } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test, TestingModule } from '@nestjs/testing';
import { PrismaPg } from '@prisma/adapter-pg';
import { Client } from 'pg';
import request from 'supertest';
import * as classTransformer from 'class-transformer';
import * as classValidator from 'class-validator';
import { AppController } from '../src/app.controller.js';
import { AuthController } from '../src/auth/auth.controller.js';
import { AuthGuard } from '../src/auth/auth.guard.js';
import {
  AuthRateLimitGuard,
  AuthRateLimiter,
} from '../src/auth/auth-rate-limit.guard.js';
import { AuthService } from '../src/auth/auth.service.js';
import { OwnerGuard } from '../src/auth/owner.guard.js';
import { InventoryController } from '../src/inventory/inventory.controller.js';
import { InventoryService } from '../src/inventory/inventory.service.js';
import { MenuController } from '../src/menu/menu.controller.js';
import { MenuService } from '../src/menu/menu.service.js';
import { PrismaService } from '../src/prisma/prisma.service.js';
import { PrismaClient } from '../src/generated/prisma/client.js';

const databaseUrl = process.env.POSTGRES_TEST_DATABASE_URL;
const postgresDescribe = databaseUrl ? describe : describe.skip;
const testDirectory = path.dirname(fileURLToPath(import.meta.url));

postgresDescribe('PostgreSQL Owner inventory reorder-level API', () => {
  let schema: string;
  let admin: Client;
  let prisma: PrismaClient;
  let app: INestApplication;
  let ownerToken: string;
  let itemId: string;
  let openingStockItemId: string;
  let outletId: string;
  let previousOwnerModePin: string | undefined;

  beforeAll(async () => {
    if (!databaseUrl) return;
    schema = `reorder_it_${randomUUID().replaceAll('-', '')}`;
    admin = new Client({ connectionString: databaseUrl });
    await admin.connect();
    await admin.query(`CREATE SCHEMA "${schema}"`);
    const schemaUrl = withSchema(databaseUrl, schema);
    const testEnvironment: Record<string, string | undefined> = {
      ...process.env,
    };
    delete testEnvironment.POSTGRES_TEST_DATABASE_URL;
    testEnvironment.DATABASE_URL = schemaUrl;
    execFileSync(
      process.execPath,
      [
        path.resolve(
          testDirectory,
          '../../../node_modules/prisma/build/index.js',
        ),
        'migrate',
        'deploy',
        '--config',
        'prisma.config.ts',
      ],
      {
        cwd: path.resolve(testDirectory, '..'),
        env: testEnvironment,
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
    const outlet = await prisma.outlet.create({
      data: { name: 'Reorder API test' },
    });
    outletId = outlet.id;
    const owner = await prisma.user.create({
      data: {
        outletId,
        name: 'Integration Owner',
        email: `owner-${randomUUID()}@example.test`,
        passwordHash: 'integration-test-only',
        role: 'OWNER',
      },
    });
    const item = await prisma.inventoryItem.create({
      data: {
        outletId,
        code: `bean-${randomUUID()}`,
        name: 'Coffee beans',
        baseUnit: 'GRAM',
        onHand: 1250,
        reorderLevel: 100,
      },
    });
    itemId = item.id;
    ownerToken = `integration-owner-${randomUUID()}`;
    await createSession(prisma, owner.id, ownerToken, true);

    previousOwnerModePin = process.env.OWNER_MODE_PIN;
    process.env.OWNER_MODE_PIN = '654321';
    const moduleFixture: TestingModule = await Test.createTestingModule({
      controllers: [
        AppController,
        AuthController,
        InventoryController,
        MenuController,
      ],
      providers: [
        { provide: PrismaService, useValue: prisma },
        {
          provide: AuthService,
          useValue: new AuthService(prisma as unknown as PrismaService),
        },
        {
          provide: InventoryService,
          useValue: new InventoryService(prisma as unknown as PrismaService),
        },
        {
          provide: MenuService,
          useValue: new MenuService(prisma as unknown as PrismaService),
        },
        AuthGuard,
        OwnerGuard,
        { provide: AuthRateLimiter, useFactory: () => new AuthRateLimiter() },
        AuthRateLimitGuard,
      ],
    }).compile();
    app = moduleFixture.createNestApplication();
    app.setGlobalPrefix('api/v1');
    app.useGlobalPipes(
      new ValidationPipe({
        whitelist: true,
        forbidNonWhitelisted: true,
        transform: true,
        validatorPackage: classValidator,
        transformerPackage: classTransformer,
      }),
    );
    await app.init();
  }, 120_000);

  afterAll(async () => {
    if (app) await app.close();
    if (prisma) await prisma.$disconnect();
    if (previousOwnerModePin === undefined) {
      delete process.env.OWNER_MODE_PIN;
    } else {
      process.env.OWNER_MODE_PIN = previousOwnerModePin;
    }
    if (admin) {
      if (schema) {
        await admin.query(`DROP SCHEMA IF EXISTS "${schema}" CASCADE`);
      }
      await admin.end();
    }
  });

  it('creates opening stock and its movement atomically through the Owner API', async () => {
    const response = await request(app.getHttpServer())
      .post('/api/v1/inventory/items')
      .set('Authorization', `Bearer ${ownerToken}`)
      .send({
        name: 'Oat milk opening stock',
        baseUnit: 'MILLILITER',
        category: 'Susu',
        nutrition: { takaranSaji: '100 ml', protein: '3 g' },
        initialStock: 750,
        initialUnitCost: 120,
      })
      .expect(201);

    const createdId = response.body.id as string;
    openingStockItemId = createdId;
    expect(response.body.code).toMatch(/^OAT-MILK-OPENING-STOCK-[A-F0-9]{8}$/);
    expect(response.body.onHand).toBe('750');
    expect(response.body.averageUnitCost).toBe('120');
    expect(response.body.category).toBe('Susu');
    expect(response.body.nutrition).toEqual({
      takaranSaji: '100 ml',
      protein: '3 g',
    });

    const [stored, movements] = await Promise.all([
      prisma.inventoryItem.findUniqueOrThrow({ where: { id: createdId } }),
      prisma.stockMovement.findMany({ where: { inventoryItemId: createdId } }),
    ]);
    expect(stored.onHand.toNumber()).toBe(750);
    expect(stored.averageUnitCost.toNumber()).toBe(120);
    expect(movements).toHaveLength(1);
    expect(movements[0]).toMatchObject({
      kind: 'RECEIPT',
      reason: 'Stok awal',
      createdById: expect.any(String),
    });
    expect(movements[0]?.quantityDelta.toNumber()).toBe(750);
    expect(movements[0]?.unitCostSnapshot.toNumber()).toBe(120);
    expect(movements[0]?.valueDelta.toNumber()).toBe(90_000);
  });

  it('allows a recipe edited back to an earlier content hash (A -> B -> A)', async () => {
    const milk = await prisma.inventoryItem.create({
      data: {
        outletId,
        code: `milk-${randomUUID()}`,
        name: 'Milk for recipe history',
        baseUnit: 'MILLILITER',
        onHand: 5000,
        averageUnitCost: 35,
      },
    });
    const created = await request(app.getHttpServer())
      .post('/api/v1/inventory/recipes')
      .set('Authorization', `Bearer ${ownerToken}`)
      .send({
        name: 'Recipe history latte',
        category: 'Kopi Susu',
        createMenu: true,
        targetMarginPercent: 60,
        lines: [{ inventoryItemId: milk.id, quantity: 150 }],
      })
      .expect(201);
    const recipeId = created.body.id as string;
    const menuItemId = (
      await prisma.inventoryRecipe.findUniqueOrThrow({
        where: { id: recipeId },
        select: { menuItemId: true },
      })
    ).menuItemId;
    expect(menuItemId).toEqual(expect.any(String));

    const patch = (quantity: number) =>
      request(app.getHttpServer())
        .patch(`/api/v1/inventory/recipes/${recipeId}`)
        .set('Authorization', `Bearer ${ownerToken}`)
        .send({
          name: 'Recipe history latte',
          category: 'Kopi Susu',
          lines: [{ inventoryItemId: milk.id, quantity }],
        })
        .expect(200);
    await patch(200);
    await patch(150);

    const versions = await prisma.menuRecipeVersion.findMany({
      where: { outletId, menuItemId: menuItemId as string },
      orderBy: { version: 'asc' },
      select: { version: true, contentHash: true, validTo: true },
    });
    expect(versions).toHaveLength(3);
    expect(versions.map((v) => v.version)).toEqual([1, 2, 3]);
    expect(versions[2]?.contentHash).toBe(versions[0]?.contentHash);
    expect(versions[2]?.contentHash).not.toBe(versions[1]?.contentHash);
    expect(versions[2]?.validTo).toBeNull();
    expect(versions[0]?.validTo).not.toBeNull();
  });

  it('records manual stock receipts using the same atomic ledger constraint', async () => {
    const response = await request(app.getHttpServer())
      .post('/api/v1/inventory/receipts/manual')
      .set('Authorization', `Bearer ${ownerToken}`)
      .send({
        idempotencyKey: `manual-receipt-${randomUUID()}`,
        reference: 'Invoice 2002',
        lines: [
          {
            inventoryItemId: openingStockItemId,
            quantity: 100,
            totalCost: 10_000,
          },
        ],
      })
      .expect(201);

    expect(response.body.movements).toHaveLength(1);
    expect(response.body.movements[0]).toMatchObject({
      kind: 'RECEIPT',
      reason: 'Invoice 2002',
    });
    const item = await prisma.inventoryItem.findUniqueOrThrow({
      where: { id: openingStockItemId },
    });
    expect(item.onHand.toNumber()).toBe(850);
    expect(item.averageUnitCost.toNumber()).toBe(117.65);
  });

  it('requires a nonblank category when creating a material', async () => {
    const itemCount = await prisma.inventoryItem.count({ where: { outletId } });
    for (const category of [undefined, '', '   ']) {
      await request(app.getHttpServer())
        .post('/api/v1/inventory/items')
        .set('Authorization', `Bearer ${ownerToken}`)
        .send({
          name: 'Uncategorized material',
          baseUnit: 'GRAM',
          ...(category === undefined ? {} : { category }),
        })
        .expect(400);
    }
    expect(await prisma.inventoryItem.count({ where: { outletId } })).toBe(
      itemCount,
    );
  });

  it('rejects opening stock without a positive purchase cost without persisting data', async () => {
    const itemCount = await prisma.inventoryItem.count({ where: { outletId } });
    const movementCount = await prisma.stockMovement.count({
      where: { outletId },
    });
    for (const input of [
      {
        name: 'Missing opening cost',
        baseUnit: 'GRAM',
        category: 'Kopi',
        initialStock: 100,
      },
      {
        name: 'Zero opening cost',
        baseUnit: 'GRAM',
        category: 'Kopi',
        initialStock: 100,
        initialUnitCost: 0,
      },
      {
        name: 'Fractional countable stock',
        baseUnit: 'EACH',
        category: 'Perlengkapan',
        initialStock: 1.5,
        initialUnitCost: 100,
      },
    ]) {
      await request(app.getHttpServer())
        .post('/api/v1/inventory/items')
        .set('Authorization', `Bearer ${ownerToken}`)
        .send(input)
        .expect(409);
    }
    expect(await prisma.inventoryItem.count({ where: { outletId } })).toBe(
      itemCount,
    );
    expect(await prisma.stockMovement.count({ where: { outletId } })).toBe(
      movementCount,
    );
  });

  it('PATCH persists the threshold in PostgreSQL and GET exposes low-stock values', async () => {
    await request(app.getHttpServer())
      .patch(`/api/v1/inventory/items/${itemId}`)
      .set('Authorization', `Bearer ${ownerToken}`)
      .send({ reorderLevel: 1500 })
      .expect(200)
      .expect(({ body }) => {
        expect(body.reorderLevel).toBe('1500');
        expect(body.onHand).toBe('1250');
      });

    const stored = await prisma.inventoryItem.findUniqueOrThrow({
      where: { id: itemId },
    });
    expect(stored.reorderLevel.toNumber()).toBe(1500);
    expect(stored.onHand.lessThanOrEqualTo(stored.reorderLevel)).toBe(true);

    await request(app.getHttpServer())
      .get('/api/v1/inventory/items')
      .set('Authorization', `Bearer ${ownerToken}`)
      .expect(200)
      .expect(({ body }) => {
        expect(body).toEqual(
          expect.arrayContaining([
            expect.objectContaining({
              id: itemId,
              onHand: '1250',
              reorderLevel: '1500',
            }),
          ]),
        );
      });
  });

  it('allows a Barista to update inventory thresholds with the same access as Owner', async () => {
    const barista = await prisma.user.create({
      data: {
        outletId,
        name: 'Integration Barista',
        email: `barista-${randomUUID()}@example.test`,
        passwordHash: 'integration-test-only',
        role: 'BARISTA',
      },
    });
    const baristaToken = `integration-barista-${randomUUID()}`;
    await createSession(prisma, barista.id, baristaToken, false);

    await request(app.getHttpServer())
      .patch(`/api/v1/inventory/items/${itemId}`)
      .set('Authorization', `Bearer ${baristaToken}`)
      .send({ reorderLevel: 2000 })
      .expect(200)
      .expect(({ body }) => expect(body.reorderLevel).toBe('2000'));

    const item = await prisma.inventoryItem.findUniqueOrThrow({
      where: { id: itemId },
    });
    expect(item.reorderLevel.toNumber()).toBe(2000);

    await request(app.getHttpServer())
      .get('/api/v1/inventory/items')
      .set('Authorization', `Bearer ${baristaToken}`)
      .expect(200)
      .expect(({ body }) => {
        expect(body).toEqual(
          expect.arrayContaining([
            expect.objectContaining({
              id: itemId,
              averageUnitCost: expect.any(String),
              reorderLevel: '2000',
            }),
          ]),
        );
      });

    const created = await request(app.getHttpServer())
      .post('/api/v1/inventory/items')
      .set('Authorization', `Bearer ${baristaToken}`)
      .send({
        name: 'Barista-created milk',
        baseUnit: 'MILLILITER',
        category: 'Susu',
        initialStock: 500,
        initialUnitCost: 80,
      })
      .expect(201);
    expect(created.body.onHand).toBe('500');
    expect(created.body.averageUnitCost).toBe('80');
    const openingMovement = await prisma.stockMovement.findFirstOrThrow({
      where: { inventoryItemId: created.body.id },
    });
    expect(openingMovement.createdById).toBe(barista.id);

    await request(app.getHttpServer())
      .post(`/api/v1/inventory/items/${created.body.id as string}/adjustments`)
      .set('Authorization', `Bearer ${baristaToken}`)
      .send({
        idempotencyKey: `barista-adjust-${randomUUID()}`,
        quantityDelta: -1,
        reason: 'Barista inventory count',
      })
      .expect(201);

    await request(app.getHttpServer())
      .post('/api/v1/inventory/receipts/manual')
      .set('Authorization', `Bearer ${baristaToken}`)
      .send({
        idempotencyKey: `barista-receipt-${randomUUID()}`,
        lines: [
          {
            inventoryItemId: created.body.id as string,
            quantity: 100,
            totalCost: 9000,
          },
        ],
      })
      .expect(201);

    const recipe = await request(app.getHttpServer())
      .post('/api/v1/inventory/recipes')
      .set('Authorization', `Bearer ${baristaToken}`)
      .send({
        name: 'Barista-created recipe',
        createMenu: true,
        lines: [{ inventoryItemId: created.body.id as string, quantity: 30 }],
      })
      .expect(201);
    expect(recipe.body.name).toBe('Barista-created recipe');

    await request(app.getHttpServer())
      .patch(`/api/v1/inventory/recipes/${recipe.body.id as string}`)
      .set('Authorization', `Bearer ${baristaToken}`)
      .send({
        name: 'Barista-updated recipe',
        lines: [{ inventoryItemId: created.body.id as string, quantity: 35 }],
      })
      .expect(200)
      .expect(({ body }) => expect(body.name).toBe('Barista-updated recipe'));

    await request(app.getHttpServer())
      .get('/api/v1/inventory/recipes')
      .set('Authorization', `Bearer ${baristaToken}`)
      .expect(200)
      .expect(({ body }) => {
        expect(body).toEqual(
          expect.arrayContaining([
            expect.objectContaining({
              id: recipe.body.id,
              lines: [
                expect.objectContaining({
                  inventoryItem: expect.objectContaining({
                    averageUnitCost: expect.any(String),
                  }),
                }),
              ],
            }),
          ]),
        );
      });

    await request(app.getHttpServer())
      .get('/api/v1/inventory/movements')
      .set('Authorization', `Bearer ${baristaToken}`)
      .expect(200)
      .expect(({ body }) => {
        expect(body).toEqual(
          expect.arrayContaining([
            expect.objectContaining({
              inventoryItemId: created.body.id,
              valueDelta: expect.any(String),
              unitCostSnapshot: expect.any(String),
            }),
          ]),
        );
      });

    const supplier = await request(app.getHttpServer())
      .post('/api/v1/suppliers')
      .set('Authorization', `Bearer ${baristaToken}`)
      .send({
        code: `BARISTA-${randomUUID()}`,
        name: 'Barista supplier',
        phone: '081234567890',
        notes: 'Supplier notes',
      })
      .expect(201);

    await request(app.getHttpServer())
      .get('/api/v1/suppliers')
      .set('Authorization', `Bearer ${baristaToken}`)
      .expect(200)
      .expect(({ body }) => {
        expect(body).toEqual(
          expect.arrayContaining([
            expect.objectContaining({
              id: supplier.body.id,
              phone: '081234567890',
              notes: 'Supplier notes',
            }),
          ]),
        );
      });
  });

  it('allows the Owner shared inventory controls before Owner mode unlock', async () => {
    const lockedToken = `integration-locked-owner-${randomUUID()}`;
    const owner = await prisma.user.findFirstOrThrow({
      where: { outletId, role: 'OWNER' },
    });
    await createSession(prisma, owner.id, lockedToken, false);

    await request(app.getHttpServer())
      .patch(`/api/v1/inventory/items/${itemId}`)
      .set('Authorization', `Bearer ${lockedToken}`)
      .send({ reorderLevel: 1750 })
      .expect(200)
      .expect(({ body }) => expect(body.reorderLevel).toBe('1750'));

    await request(app.getHttpServer())
      .post('/api/v1/auth/owner-mode/unlock')
      .set('Authorization', `Bearer ${lockedToken}`)
      .send({ pin: '654321' })
      .expect(201)
      .expect(({ body }) => expect(body.role).toBe('OWNER'));

    await request(app.getHttpServer())
      .patch(`/api/v1/inventory/items/${itemId}`)
      .set('Authorization', `Bearer ${lockedToken}`)
      .send({ reorderLevel: 1750 })
      .expect(200)
      .expect(({ body }) => expect(body.reorderLevel).toBe('1750'));
  });

  it('rejects negative and over-precision reorder levels', async () => {
    for (const reorderLevel of [-1, 1.2345]) {
      await request(app.getHttpServer())
        .patch(`/api/v1/inventory/items/${itemId}`)
        .set('Authorization', `Bearer ${ownerToken}`)
        .send({ reorderLevel })
        .expect(400);
    }
    expect(
      (
        await prisma.inventoryItem.findUniqueOrThrow({ where: { id: itemId } })
      ).reorderLevel.toNumber(),
    ).toBe(1750);
  });
  it('persists recipe size variants with ingredient and sub-recipe lines on update', async () => {
    const milk = await prisma.inventoryItem.create({
      data: {
        outletId,
        code: `milk-size-${randomUUID()}`,
        name: 'Milk for size variants',
        baseUnit: 'MILLILITER',
        onHand: 5000,
        averageUnitCost: 35,
      },
    });
    const created = await request(app.getHttpServer())
      .post('/api/v1/inventory/recipes')
      .set('Authorization', `Bearer ${ownerToken}`)
      .send({
        name: 'Size variant latte',
        category: 'Kopi Susu',
        createMenu: true,
        targetMarginPercent: 60,
        lines: [{ inventoryItemId: milk.id, quantity: 150 }],
      })
      .expect(201);
    const recipeId = created.body.id as string;

    const espresso = await request(app.getHttpServer())
      .post('/api/v1/inventory/recipes')
      .set('Authorization', `Bearer ${ownerToken}`)
      .send({
        name: 'Espresso shot base',
        category: 'Kopi Susu',
        lines: [{ inventoryItemId: milk.id, quantity: 30 }],
      })
      .expect(201);
    const espressoId = espresso.body.id as string;

    await request(app.getHttpServer())
      .patch(`/api/v1/inventory/recipes/${recipeId}`)
      .set('Authorization', `Bearer ${ownerToken}`)
      .send({
        name: 'Size variant latte',
        category: 'Kopi Susu',
        lines: [{ inventoryItemId: milk.id, quantity: 150 }],
        sizeVariants: [
          {
            name: 'Large',
            priceAdjustment: 25000,
            lines: [
              { inventoryItemId: milk.id, quantity: 100 },
              { recipeId: espressoId, quantity: 1 },
            ],
          },
        ],
      })
      .expect(200);

    const large = await prisma.recipeSizeVariant.findMany({
      where: { recipeId, isActive: true },
      include: { lines: true },
    });
    expect(large).toHaveLength(1);
    expect(large[0]).toMatchObject({
      outletId,
      name: 'Large',
      priceAdjustment: 25000,
      sortOrder: 0,
    });
    expect(large[0]?.lines).toHaveLength(2);
    for (const line of large[0]?.lines ?? []) {
      expect(line.outletId).toBe(outletId);
    }
    expect(
      large[0]?.lines.find((line) => line.componentRecipeId === espressoId),
    ).toMatchObject({ inventoryItemId: null, quantity: expect.anything() });

    await request(app.getHttpServer())
      .patch(`/api/v1/inventory/recipes/${recipeId}`)
      .set('Authorization', `Bearer ${ownerToken}`)
      .send({
        name: 'Size variant latte',
        category: 'Kopi Susu',
        lines: [{ inventoryItemId: milk.id, quantity: 150 }],
        sizeVariants: [
          {
            name: 'Regular',
            lines: [{ inventoryItemId: milk.id, quantity: 150 }],
          },
        ],
      })
      .expect(200);

    const active = await prisma.recipeSizeVariant.findMany({
      where: { recipeId, isActive: true },
      select: { name: true },
    });
    expect(active.map((variant) => variant.name)).toEqual(['Regular']);
    const previous = await prisma.recipeSizeVariant.findFirstOrThrow({
      where: { recipeId, name: 'Large' },
      select: { isActive: true },
    });
    expect(previous.isActive).toBe(false);
  });
});

async function createSession(
  prisma: PrismaClient,
  userId: string,
  token: string,
  unlocked: boolean,
): Promise<void> {
  await prisma.authSession.create({
    data: {
      tokenHash: createHash('sha256').update(token).digest('hex'),
      userId,
      expiresAt: new Date(Date.now() + 60_000),
      ownerModeExpiresAt: unlocked ? new Date(Date.now() + 60_000) : null,
    },
  });
}

function withSchema(connectionString: string, schema: string): string {
  const url = new URL(connectionString);
  url.searchParams.set('schema', schema);
  return url.toString();
}
