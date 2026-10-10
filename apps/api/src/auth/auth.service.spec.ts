import { jest } from '@jest/globals';
import { UnauthorizedException } from '@nestjs/common';
import { AuthService } from './auth.service.js';

const validInput = {
  bootstrapSecret: 'a'.repeat(32),
  email: 'owner@example.test',
  name: 'Owner',
  outletName: 'Outlet',
  ownerName: 'Owner',
  password: 'a-long-test-password',
};

describe('AuthService bootstrap secret validation', () => {
  const userCount = jest.fn<(...args: never[]) => Promise<number>>();
  const prisma = {
    $transaction: jest.fn(),
    user: { count: userCount },
    menuItem: { createMany: jest.fn() },
  };
  const service = new AuthService(prisma as never);
  const previousSecret = process.env.BOOTSTRAP_SECRET;

  afterEach(() => {
    jest.restoreAllMocks();
    if (previousSecret === undefined) delete process.env.BOOTSTRAP_SECRET;
    else process.env.BOOTSTRAP_SECRET = previousSecret;
  });

  it.each([undefined, 'b'.repeat(32)])(
    'rejects missing or incorrect bootstrap secret before database access',
    async (configuredSecret) => {
      if (configuredSecret === undefined) delete process.env.BOOTSTRAP_SECRET;
      else process.env.BOOTSTRAP_SECRET = configuredSecret;
      const transaction = jest.spyOn(prisma, '$transaction');

      await expect(
        service.bootstrap(validInput as never),
      ).rejects.toBeInstanceOf(UnauthorizedException);
      expect(transaction).not.toHaveBeenCalled();
    },
  );
});
