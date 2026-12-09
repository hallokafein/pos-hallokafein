import { jest } from '@jest/globals';
import { INestApplication, UnauthorizedException } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AuthController } from '../src/auth/auth.controller.js';
import { AuthGuard } from '../src/auth/auth.guard.js';
import { AuthService } from '../src/auth/auth.service.js';
import { PrismaService } from '../src/prisma/prisma.service.js';
import {
  AuthRateLimitGuard,
  AuthRateLimiter,
} from '../src/auth/auth-rate-limit.guard.js';

describe('authentication brute-force protection (e2e)', () => {
  let app: INestApplication;
  let limiter: AuthRateLimiter;
  let now: number;
  const auth = {
    bootstrap: jest.fn<() => Promise<unknown>>(),
    login: jest.fn<() => Promise<unknown>>(),
    session: jest.fn(),
    logout: jest.fn(),
  };

  beforeEach(async () => {
    now = 1_800_000_000_000;
    jest.useFakeTimers({ now });
    limiter = new AuthRateLimiter();
    auth.bootstrap
      .mockReset()
      .mockRejectedValue(new UnauthorizedException('Invalid bootstrap secret'));
    auth.login
      .mockReset()
      .mockRejectedValue(
        new UnauthorizedException('Email or password is incorrect'),
      );

    const moduleFixture = await Test.createTestingModule({
      controllers: [AuthController],
      providers: [
        AuthRateLimitGuard,
        { provide: AuthRateLimiter, useValue: limiter },
        { provide: AuthService, useValue: auth },
        { provide: PrismaService, useValue: {} },
        { provide: AuthGuard, useValue: { canActivate: () => true } },
      ],
    }).compile();

    app = moduleFixture.createNestApplication();
    app.setGlobalPrefix('api/v1');
    // supertest 7 no longer starts the server; listen on an ephemeral port.
    await app.listen(0);
  });

  afterEach(async () => {
    if (app) await app.close();
    jest.useRealTimers();
  });

  it('blocks repeated password guesses for an account and allows a retry after expiry', async () => {
    const server = app.getHttpServer();
    const body = {
      email: 'Owner@example.com',
      password: 'definitely-wrong-password',
    };

    for (let attempt = 0; attempt < 5; attempt += 1) {
      await request(server).post('/api/v1/auth/login').send(body).expect(401);
    }
    const limited = await request(server)
      .post('/api/v1/auth/login')
      .send({ ...body, email: 'owner@example.com' })
      .expect(429);
    expect(limited.headers['retry-after']).toBe('900');
    expect(auth.login).toHaveBeenCalledTimes(5);

    now += 15 * 60 * 1000 + 1;
    jest.setSystemTime(now);
    await request(server).post('/api/v1/auth/login').send(body).expect(401);
    expect(auth.login).toHaveBeenCalledTimes(6);
  });

  it('blocks repeated bootstrap-secret attempts from a client', async () => {
    const server = app.getHttpServer();
    const body = {
      bootstrapSecret: 'a'.repeat(24),
      outletName: 'Hallo Kafein',
      ownerName: 'Owner User',
      email: 'owner@example.com',
      password: 'correctly-sized-password',
    };

    for (let attempt = 0; attempt < 5; attempt += 1) {
      await request(server)
        .post('/api/v1/auth/bootstrap')
        .send(body)
        .expect(401);
    }
    const limited = await request(server)
      .post('/api/v1/auth/bootstrap')
      .send(body)
      .expect(429);
    expect(limited.headers['retry-after']).toBe('900');
    expect(auth.bootstrap).toHaveBeenCalledTimes(5);
  });
});
