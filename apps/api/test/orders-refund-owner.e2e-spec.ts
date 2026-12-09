import { jest } from '@jest/globals';
import { INestApplication } from '@nestjs/common';
import { Test, TestingModule } from '@nestjs/testing';
import request from 'supertest';
import { AuthGuard } from '../src/auth/auth.guard.js';
import { OwnerGuard } from '../src/auth/owner.guard.js';
import { OrdersController } from '../src/orders/orders.controller.js';
import { OrdersService } from '../src/orders/orders.service.js';

type TestIdentity = {
  userId: string;
  outletId: string;
  role: string;
  ownerModeExpiresAt: Date | null;
};

const IDENTITIES: Record<string, TestIdentity> = {
  barista: {
    userId: 'user-barista',
    outletId: 'outlet-id',
    role: 'BARISTA',
    ownerModeExpiresAt: null,
  },
  'owner-locked': {
    userId: 'user-owner',
    outletId: 'outlet-id',
    role: 'OWNER',
    ownerModeExpiresAt: null,
  },
  owner: {
    userId: 'user-owner',
    outletId: 'outlet-id',
    role: 'OWNER',
    ownerModeExpiresAt: new Date('2030-01-01T00:00:00.000Z'),
  },
};

describe('Orders refund owner mode (e2e)', () => {
  let app: INestApplication;
  const orders = { refundOrder: jest.fn<() => Promise<unknown>>() };

  beforeAll(async () => {
    const moduleFixture: TestingModule = await Test.createTestingModule({
      controllers: [OrdersController],
      providers: [
        OwnerGuard,
        { provide: OrdersService, useValue: orders },
      ],
    })
      .overrideGuard(AuthGuard)
      .useValue({
        canActivate: (context: {
          switchToHttp: () => {
            getRequest: () => {
              headers: Record<string, string | undefined>;
              identity?: TestIdentity;
            };
          };
        }) => {
          const req = context.switchToHttp().getRequest();
          req.identity = IDENTITIES[req.headers['x-test-identity'] ?? ''];
          return req.identity !== undefined;
        },
      })
      .compile();

    app = moduleFixture.createNestApplication();
    app.setGlobalPrefix('api/v1');
    // Listen on an ephemeral port: supertest 7 no longer starts the server.
    await app.listen(0);
  });

  beforeEach(() => {
    orders.refundOrder.mockReset();
    orders.refundOrder.mockResolvedValue({ id: 'refund-1' });
  });

  afterAll(async () => {
    if (app) await app.close();
  });

  it('rejects a refund from a Barista session with 403', async () => {
    await request(app.getHttpServer())
      .post('/api/v1/orders/order-1/refunds')
      .set('x-test-identity', 'barista')
      .send({ reason: 'Salah input' })
      .expect(403);

    expect(orders.refundOrder).not.toHaveBeenCalled();
  });

  it('rejects a refund from an Owner account before Owner mode is unlocked', async () => {
    await request(app.getHttpServer())
      .post('/api/v1/orders/order-1/refunds')
      .set('x-test-identity', 'owner-locked')
      .send({ reason: 'Salah input' })
      .expect(403);

    expect(orders.refundOrder).not.toHaveBeenCalled();
  });

  it('accepts a refund from an unlocked Owner mode', async () => {
    await request(app.getHttpServer())
      .post('/api/v1/orders/order-1/refunds')
      .set('x-test-identity', 'owner')
      .send({ reason: 'Salah input' })
      .expect(201);

    expect(orders.refundOrder).toHaveBeenCalledWith(
      'outlet-id',
      'order-1',
      'user-owner',
      expect.objectContaining({ reason: 'Salah input' }),
    );
  });
});
