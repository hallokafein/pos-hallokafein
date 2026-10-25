import { randomUUID } from 'node:crypto';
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
import {
  createOutletAndOwner,
  OutletProvisioningError,
} from '../src/auth/outlet-provisioning.js';
import { OwnerGuard } from '../src/auth/owner.guard.js';
import { InventoryController } from '../src/inventory/inventory.controller.js';
import { InventoryService } from '../src/inventory/inventory.service.js';
import { MenuController } from '../src/menu/menu.controller.js';
import { MenuService } from '../src/menu/menu.service.js';
import { OrdersController } from '../src/orders/orders.controller.js';
import { OrdersService } from '../src/orders/orders.service.js';
import { PrismaService } from '../src/prisma/prisma.service.js';
import { PrismaClient } from '../src/generated/prisma/client.js';

const databaseUrl = process.env.POSTGRES_TEST_DATABASE_URL;
const postgresDescribe = databaseUrl ? describe : describe.skip;

postgresDescribe('PostgreSQL end-to-end pricing and auth API', () => {
  let schema: string;
  let admin: Client;
  let prisma: PrismaClient;
  let app: INestApplication;
  let outletId: string;
  let ownerId: string;
  let secondOutletId: string;
  let ownerToken: string;
  let previousOwnerModePin: string | undefined;

  beforeAll(async () => {
    if (!databaseUrl) return;
    schema = `pricing_it_${randomUUID().replaceAll('-', '')}`;
    admin = new Client({ connectionString: databaseUrl });
    await admin.connect();
    await admin.query(`CREATE SCHEMA "${schema}"`);
    const schemaUrl = withSchema(databaseUrl, schema);
    const testEnvironment: Record<string, string | undefined> = {
      ...process.env,
    };
    delete testEnvironment.POSTGRES_TEST_DATABASE_URL;
    testEnvironment.DATABASE_URL = schemaUrl;
    const { execFileSync } = await import('node:child_process');
    const path = await import('node:path');
    const { fileURLToPath } = await import('node:url');
    const testDir = path.dirname(fileURLToPath(import.meta.url));
    execFileSync(
      process.execPath,
      [
        path.resolve(testDir, '../../../node_modules/prisma/build/index.js'),
        'migrate',
        'deploy',
        '--config',
        'prisma.config.ts',
      ],
      { cwd: path.resolve(testDir, '..'), env: testEnvironment, stdio: 'pipe' },
    );

    prisma = new PrismaClient({
      adapter: new PrismaPg(
        { connectionString: schemaUrl, options: `-c search_path=${schema}` },
        { schema },
      ),
    });
    await prisma.$connect();
    const outlet = await prisma.outlet.create({
      data: { name: 'Pricing API test' },
    });
    outletId = outlet.id;
    const { randomBytes, scrypt: scryptCallback } = await import('node:crypto');
    const { promisify } = await import('node:util');
    const scrypt = promisify(scryptCallback);
    const password = 'integration-test-password';
    const salt = randomBytes(16).toString('hex');
    const digest = (await scrypt(password, salt, 64)) as Buffer;
    const owner = await prisma.user.create({
      data: {
        outletId,
        name: 'Pricing Owner',
        email: `owner-${randomUUID()}@example.test`,
        passwordHash: `scrypt$${salt}$${digest.toString('hex')}`,
        role: 'OWNER',
      },
    });
    ownerId = owner.id;
    await prisma.menuItem.create({
      data: {
        outletId,
        code: 'integration-coffee',
        name: 'Integration Coffee',
        category: 'Coffee',
        price: 100000,
        modifierGroups: [],
      },
    });
    previousOwnerModePin = process.env.OWNER_MODE_PIN;
    process.env.OWNER_MODE_PIN = '654321';

    const moduleFixture: TestingModule = await Test.createTestingModule({
      controllers: [
        AppController,
        AuthController,
        InventoryController,
        MenuController,
        OrdersController,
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
        {
          provide: OrdersService,
          useValue: new OrdersService(prisma as unknown as PrismaService),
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
    if (previousOwnerModePin === undefined) delete process.env.OWNER_MODE_PIN;
    else process.env.OWNER_MODE_PIN = previousOwnerModePin;
    if (admin) {
      if (schema)
        await admin.query(`DROP SCHEMA IF EXISTS "${schema}" CASCADE`);
      await admin.end();
    }
  });

  it('authenticates from PostgreSQL, calculates tax without service charge, and persists one idempotent order', async () => {
    const owner = await prisma.user.findUniqueOrThrow({
      where: { id: ownerId },
    });
    const auth = await request(app.getHttpServer())
      .post('/api/v1/auth/login')
      .send({ email: owner.email, password: 'integration-test-password' })
      .expect(201);
    expect(auth.body.user).toMatchObject({
      role: 'BARISTA',
      accountRole: 'OWNER',
      outletId,
    });
    ownerToken = auth.body.accessToken;

    await request(app.getHttpServer())
      .get('/api/v1/menu')
      .set('Authorization', `Bearer ${ownerToken}`)
      .expect(200)
      .expect(({ body }) =>
        expect(body).toEqual([
          expect.objectContaining({ code: 'integration-coffee' }),
        ]),
      );

    const unlock = await request(app.getHttpServer())
      .post('/api/v1/auth/owner-mode/unlock')
      .set('Authorization', `Bearer ${ownerToken}`)
      .send({ pin: '654321' })
      .expect(201);
    expect(unlock.body.role).toBe('OWNER');
    const migratedOwner = await prisma.user.findUniqueOrThrow({
      where: { id: ownerId },
    });
    expect(migratedOwner.ownerPinHash).toMatch(/^scrypt\$/);

    const idempotencyKey = `api-e2e-${randomUUID()}`;
    const input = {
      idempotencyKey,
      createdAt: new Date().toISOString(),
      paymentMethod: 'CASH',
      amountReceived: 120000,
      lines: [{ productId: 'integration-coffee', quantity: 1 }],
    };
    const first = await request(app.getHttpServer())
      .post('/api/v1/orders')
      .set('Authorization', `Bearer ${ownerToken}`)
      .send(input)
      .expect(201);
    expect(first.body).toMatchObject({
      subtotal: 100000,
      discount: 0,
      serviceCharge: 0,
      tax: 11000,
      total: 111000,
      amountReceived: 120000,
      change: 9000,
    });
    const retry = await request(app.getHttpServer())
      .post('/api/v1/orders')
      .set('Authorization', `Bearer ${ownerToken}`)
      .send(input)
      .expect(201);
    expect(retry.body.id).toBe(first.body.id);

    const stored = await prisma.order.findUniqueOrThrow({
      where: { outletId_idempotencyKey: { outletId, idempotencyKey } },
    });
    expect(stored.serviceCharge).toBe(0);
    expect(stored.taxAmount).toBe(11000);
    expect(stored.totalAmount).toBe(111000);
    expect(
      await prisma.order.count({ where: { outletId, idempotencyKey } }),
    ).toBe(1);

    await request(app.getHttpServer())
      .post('/api/v1/auth/logout')
      .set('Authorization', `Bearer ${ownerToken}`)
      .expect(201);
    await request(app.getHttpServer())
      .get('/api/v1/orders')
      .set('Authorization', `Bearer ${ownerToken}`)
      .expect(401);
  });

  it('creates outlet and first Owner through the local provisioning flow with tenant isolation', async () => {
    const firstOwner = await prisma.user.findUniqueOrThrow({
      where: { id: ownerId },
    });
    const firstOwnerLogin = await request(app.getHttpServer())
      .post('/api/v1/auth/login')
      .send({ email: firstOwner.email, password: 'integration-test-password' })
      .expect(201);
    ownerToken = firstOwnerLogin.body.accessToken;

    const newOwnerEmail = `provisioned-${randomUUID()}@example.test`;
    const provisionedOwner = await createOutletAndOwner(prisma, {
      outletName: 'New provisioned cafe',
      ownerName: 'New outlet Owner',
      email: newOwnerEmail,
      password: 'provisioned-owner-password',
      ownerPin: '123789',
    });
    secondOutletId = provisionedOwner.outletId;
    expect(provisionedOwner).toMatchObject({
      outletId: secondOutletId,
      name: 'New outlet Owner',
      email: newOwnerEmail,
    });
    expect(secondOutletId).not.toBe(outletId);
    expect(
      await prisma.menuItem.count({ where: { outletId: secondOutletId } }),
    ).toBe(0);

    const persistedOwner = await prisma.user.findUniqueOrThrow({
      where: { id: provisionedOwner.id },
    });
    expect(persistedOwner.ownerPinHash).toMatch(/^scrypt\$/);
    expect(persistedOwner.passwordHash).not.toBe('provisioned-owner-password');

    const newOwnerLogin = await request(app.getHttpServer())
      .post('/api/v1/auth/login')
      .send({ email: newOwnerEmail, password: 'provisioned-owner-password' })
      .expect(201);
    expect(newOwnerLogin.body.user).toMatchObject({
      role: 'BARISTA',
      accountRole: 'OWNER',
      outletId: secondOutletId,
      outletName: 'New provisioned cafe',
    });
    const newOwnerToken = newOwnerLogin.body.accessToken as string;
    const newMenu = await request(app.getHttpServer())
      .get('/api/v1/menu')
      .set('Authorization', `Bearer ${newOwnerToken}`)
      .expect(200);
    expect(newMenu.body).toEqual([]);

    const wrongOutletPin = await request(app.getHttpServer())
      .post('/api/v1/auth/owner-mode/unlock')
      .set('Authorization', `Bearer ${ownerToken}`)
      .send({ pin: '123789' })
      .expect(401);
    expect(wrongOutletPin.body.message).toBe('Owner secret is invalid');
    await request(app.getHttpServer())
      .post('/api/v1/auth/owner-mode/unlock')
      .set('Authorization', `Bearer ${newOwnerToken}`)
      .send({ pin: '123789' })
      .expect(201);

    const otherOutletOrder = await request(app.getHttpServer())
      .post('/api/v1/orders')
      .set('Authorization', `Bearer ${newOwnerToken}`)
      .send({
        idempotencyKey: `provisioned-${randomUUID()}`,
        createdAt: new Date().toISOString(),
        paymentMethod: 'QRIS',
        lines: [{ productId: 'integration-coffee', quantity: 1 }],
      })
      .expect(409);
    expect(otherOutletOrder.body.message).toContain('unavailable');
    const firstOutletOrders = await request(app.getHttpServer())
      .get('/api/v1/orders')
      .set('Authorization', `Bearer ${newOwnerToken}`)
      .expect(200);
    expect(firstOutletOrders.body.orders).toEqual([]);

    await expect(
      createOutletAndOwner(prisma, {
        outletName: 'Duplicate owner cafe',
        ownerName: 'Duplicate Owner',
        email: newOwnerEmail,
        password: 'duplicate-owner-password',
        ownerPin: '654321',
      }),
    ).rejects.toBeInstanceOf(OutletProvisioningError);
    expect(await prisma.outlet.count()).toBe(2);
    expect(secondOutletId).toBeTruthy();
  });

  it('rejects reuse of an order idempotency key for a different request', async () => {
    const { randomBytes, createHash } = await import('node:crypto');
    const token = randomBytes(32).toString('base64url');
    await prisma.authSession.create({
      data: {
        tokenHash: createHash('sha256').update(token).digest('hex'),
        userId: ownerId,
        expiresAt: new Date(Date.now() + 60_000),
        ownerModeExpiresAt: new Date(Date.now() + 60_000),
      },
    });
    const key = `conflict-${randomUUID()}`;
    const requestBody = (quantity: number) => ({
      idempotencyKey: key,
      createdAt: new Date().toISOString(),
      paymentMethod: 'QRIS',
      lines: [{ productId: 'integration-coffee', quantity }],
    });
    await request(app.getHttpServer())
      .post('/api/v1/orders')
      .set('Authorization', `Bearer ${token}`)
      .send(requestBody(1))
      .expect(201);
    await request(app.getHttpServer())
      .post('/api/v1/orders')
      .set('Authorization', `Bearer ${token}`)
      .send(requestBody(2))
      .expect(409);
    expect(
      await prisma.order.count({ where: { outletId, idempotencyKey: key } }),
    ).toBe(1);
  });
});

function withSchema(connectionString: string, schema: string): string {
  const url = new URL(connectionString);
  url.searchParams.set('schema', schema);
  return url.toString();
}
