import { jest } from '@jest/globals';
import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test, TestingModule } from '@nestjs/testing';
import request from 'supertest';
import * as classTransformer from 'class-transformer';
import * as classValidator from 'class-validator';
import { AuthController } from '../src/auth/auth.controller';
import { AuthGuard } from '../src/auth/auth.guard';
import {
  AuthRateLimitGuard,
  AuthRateLimiter,
} from '../src/auth/auth-rate-limit.guard.js';
import { AuthService } from '../src/auth/auth.service';
import { AppController } from '../src/app.controller';
import { OrdersController } from '../src/orders/orders.controller.js';
import { OrdersService } from '../src/orders/orders.service';
import { InventoryController } from '../src/inventory/inventory.controller.js';
import { InventoryService } from '../src/inventory/inventory.service.js';
import { SalesReportController } from '../src/reports/sales-report.controller.js';
import { SalesReportService } from '../src/reports/sales-report.service.js';
import { PrismaService } from '../src/prisma/prisma.service';

describe('API health and order contracts (e2e)', () => {
  let app: INestApplication;
  const auth = {
    bootstrap: jest.fn<() => Promise<unknown>>(),
    login: jest.fn(),
    unlockOwnerMode: jest.fn<() => Promise<unknown>>(),
    session: jest.fn<() => Promise<unknown>>(),
    logout: jest.fn(),
  };
  const orders = {
    create: jest.fn(),
    list: jest.fn<() => Promise<unknown>>(),
    updateFulfillment: jest.fn(),
  };
  const inventory = {
    createItem: jest.fn<(...args: never[]) => Promise<unknown>>(),
    createRecipe: jest.fn<(...args: never[]) => Promise<unknown>>(),
    updateRecipe: jest.fn(),
  };
  const prisma = { authSession: { findUnique: jest.fn() } };
  const salesReports = {
    getReport: jest.fn<(...args: never[]) => Promise<unknown>>(),
  };

  beforeAll(async () => {
    const moduleFixture: TestingModule = await Test.createTestingModule({
      controllers: [
        AppController,
        AuthController,
        OrdersController,
        InventoryController,
        SalesReportController,
      ],
      providers: [
        { provide: AuthService, useValue: auth },
        { provide: OrdersService, useValue: orders },
        { provide: InventoryService, useValue: inventory },
        { provide: SalesReportService, useValue: salesReports },
        { provide: PrismaService, useValue: prisma },
        { provide: AuthRateLimiter, useValue: new AuthRateLimiter() },
      ],
    })
      .overrideGuard(AuthGuard)
      .useValue({
        canActivate: (context: {
          switchToHttp: () => { getRequest: () => Record<string, unknown> };
        }) => {
          const req = context.switchToHttp().getRequest();
          const headers = req.headers as Record<string, string> | undefined;
          if (!headers?.authorization) return false;
          req.identity = {
            userId: 'user-id',
            outletId: 'outlet-id',
            role: 'OWNER',
            expiresAt: new Date('2030-01-01T00:00:00.000Z'),
            ownerModeExpiresAt: new Date('2030-01-01T00:00:00.000Z'),
          };
          return true;
        },
      })
      .overrideGuard(AuthRateLimitGuard)
      .useValue({ canActivate: () => true })
      .compile();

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
    // supertest 7 no longer starts the server; listen on an ephemeral port.
    await app.listen(0);
  });

  afterAll(async () => {
    if (app) await app.close();
  });

  it('/api/v1/health (GET)', () =>
    request(app.getHttpServer())
      .get('/api/v1/health')
      .expect(200)
      .expect({ status: 'ok', service: 'hallo-kafein-api' }));

  it('exposes the Owner-mode unlock endpoint', async () => {
    const result = {
      role: 'OWNER',
      ownerModeExpiresAt: '2026-10-03T12:20:00.000Z',
    };
    auth.unlockOwnerMode.mockResolvedValueOnce(result);

    await request(app.getHttpServer())
      .post('/api/v1/auth/owner-mode/unlock')
      .set('Authorization', 'Bearer test-token')
      .send({ pin: '123456' })
      .expect(201)
      .expect(result);

    expect(auth.unlockOwnerMode).toHaveBeenCalledWith(
      expect.objectContaining({
        identity: expect.objectContaining({ userId: 'user-id' }),
      }),
      '123456',
    );
  });

  it('returns the authenticated user identity for session restoration', async () => {
    auth.session.mockResolvedValueOnce({
      expiresAt: '2030-01-01T00:00:00.000Z',
      user: {
        id: 'user-id',
        email: 'owner@example.com',
        name: 'Owner',
        role: 'OWNER',
        outletId: 'outlet-id',
        outletName: 'Outlet',
      },
    });
    await request(app.getHttpServer())
      .get('/api/v1/auth/session')
      .set('Authorization', 'Bearer test-token')
      .expect(200);
    expect(auth.session).toHaveBeenCalledWith(
      'user-id',
      new Date('2030-01-01T00:00:00.000Z'),
      new Date('2030-01-01T00:00:00.000Z'),
    );
  });

  it('requires authentication on transaction queries', () =>
    request(app.getHttpServer()).get('/api/v1/orders').expect(403));

  it('accepts allHistory on both sales report endpoints', async () => {
    salesReports.getReport
      .mockResolvedValueOnce({ summary: { transactions: 0 } })
      .mockResolvedValueOnce({ summary: { transactions: 0 }, owner: {} });

    await request(app.getHttpServer())
      .get('/api/v1/reports/sales?allHistory=true')
      .set('Authorization', 'Bearer test-token')
      .expect(200)
      .expect({ summary: { transactions: 0 } });

    expect(salesReports.getReport).toHaveBeenCalledWith(
      'outlet-id',
      expect.objectContaining({ allHistory: 'true' }),
      false,
    );

    await request(app.getHttpServer())
      .get('/api/v1/reports/sales/analysis?allHistory=true')
      .set('Authorization', 'Bearer test-token')
      .expect(200)
      .expect({ summary: { transactions: 0 }, owner: {} });

    expect(salesReports.getReport).toHaveBeenLastCalledWith(
      'outlet-id',
      expect.objectContaining({ allHistory: 'true' }),
      true,
    );
  });

  it('accepts explicit date filters on both report routes', async () => {
    salesReports.getReport.mockResolvedValue({ summary: { transactions: 0 } });

    await request(app.getHttpServer())
      .get('/api/v1/reports/sales?from=2026-10-01&to=2026-10-02')
      .set('Authorization', 'Bearer test-token')
      .expect(200);

    await request(app.getHttpServer())
      .get('/api/v1/reports/sales/analysis?from=2026-10-01&to=2026-10-02')
      .set('Authorization', 'Bearer test-token')
      .expect(200);

    expect(salesReports.getReport).toHaveBeenCalledWith(
      'outlet-id',
      expect.objectContaining({ from: '2026-10-01', to: '2026-10-02' }),
      false,
    );
    expect(salesReports.getReport).toHaveBeenLastCalledWith(
      'outlet-id',
      expect.objectContaining({ from: '2026-10-01', to: '2026-10-02' }),
      true,
    );

  });

  it('rejects unsupported sales report query properties', () =>
    request(app.getHttpServer())
      .get('/api/v1/reports/sales?unexpected=true')
      .set('Authorization', 'Bearer test-token')
      .expect(400));

  it('rejects an order payload with fields outside the DTO', () =>
    request(app.getHttpServer())
      .post('/api/v1/orders')
      .set('Authorization', 'Bearer test-token')
      .send({ arbitraryOutletId: 'attacker-controlled' })
      .expect(400));

  it('accepts category on inventory item and recipe request contracts', async () => {
    const itemResult = { id: 'item-id' };
    const recipeResult = { id: 'recipe-id' };
    inventory.createItem.mockResolvedValueOnce(itemResult);
    inventory.createRecipe.mockResolvedValueOnce(recipeResult);

    await request(app.getHttpServer())
      .post('/api/v1/inventory/items')
      .set('Authorization', 'Bearer test-token')
      .send({
        name: 'Biji kopi',
        baseUnit: 'GRAM',
        reorderLevel: 0,
        category: 'Bahan utama',
      })
      .expect(201)
      .expect(itemResult);

    await request(app.getHttpServer())
      .post('/api/v1/inventory/recipes')
      .set('Authorization', 'Bearer test-token')
      .send({
        name: 'Latte',
        category: 'Coffee',
        createMenu: true,
        targetMarginPercent: 60,
        lines: [{ inventoryItemId: 'beans', quantity: 18 }],
      })
      .expect(201)
      .expect(recipeResult);

    expect(inventory.createRecipe).toHaveBeenCalledWith(
      'outlet-id',
      {
        name: 'Latte',
        category: 'Coffee',
        createMenu: true,
        targetMarginPercent: 60,
        lines: [{ inventoryItemId: 'beans', quantity: 18 }],
      },
      'OWNER',
    );
  });

  it('accepts createMenu recipe contract in lower camel case', async () => {
    const result = { id: 'recipe-id' };
    inventory.createRecipe.mockResolvedValueOnce(result);

    await request(app.getHttpServer())
      .post('/api/v1/inventory/recipes')
      .set('Authorization', 'Bearer test-token')
      .send({
        name: 'Latte',
        createMenu: true,
        targetMarginPercent: 60,
        lines: [{ inventoryItemId: 'beans', quantity: 18 }],
      })
      .expect(201)
      .expect(result);

    expect(inventory.createRecipe).toHaveBeenCalledWith(
      'outlet-id',
      {
        name: 'Latte',
        createMenu: true,
        targetMarginPercent: 60,
        lines: [{ inventoryItemId: 'beans', quantity: 18 }],
      },
      'OWNER',
    );
  });

  it('rejects category on order-line payloads because it is not part of the API contract', async () => {
    orders.create.mockClear();

    await request(app.getHttpServer())
      .post('/api/v1/orders')
      .set('Authorization', 'Bearer test-token')
      .send({
        idempotencyKey: 'test-order-category',
        createdAt: new Date().toISOString(),
        paymentMethod: 'CASH',
        lines: [{ productId: 'latte', quantity: 1, category: 'Coffee' }],
      })
      .expect(400);

    expect(orders.create).not.toHaveBeenCalled();
  });

  it('rejects incorrectly capitalized CreateMenu on recipe requests', async () => {
    inventory.createRecipe.mockClear();

    await request(app.getHttpServer())
      .post('/api/v1/inventory/recipes')
      .set('Authorization', 'Bearer test-token')
      .send({
        name: 'Latte',
        CreateMenu: true,
        targetMarginPercent: 60,
        lines: [{ inventoryItemId: 'beans', quantity: 18 }],
      })
      .expect(400);

    expect(inventory.createRecipe).not.toHaveBeenCalled();
  });

  it('scopes order query to the outlet identity from the authenticated session', async () => {
    orders.list.mockResolvedValueOnce({ orders: [], nextCursor: null });
    await request(app.getHttpServer())
      .get('/api/v1/orders')
      .set('Authorization', 'Bearer test-token')
      .expect(200);
    expect(orders.list).toHaveBeenCalledWith('outlet-id', expect.any(Object));
  });
});
