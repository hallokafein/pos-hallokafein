import { jest } from '@jest/globals';
import { Prisma } from '../generated/prisma/client.js';
import { deactivateOnlyAfterExactConfirmation } from './deactivate-test-user.js';
import {
  deactivateTestUser,
  isDeactivationConfirmed,
  normalizeUserEmail,
  parseTestDatabaseTarget,
  TestUserDeactivationError,
} from './deactivate-test-user.service.js';

describe('test-user deactivation safeguards', () => {
  it.each([
    [
      'postgres://tester:secret@localhost:5432/cafe_test?sslmode=require',
      'cafe_test',
    ],
    ['postgresql://tester:secret@localhost:5432/cafe_dev', 'cafe_dev'],
    ['postgresql://tester@db.example:5432/caf%C3%A9_test', 'café_test'],
  ])('accepts disposable PostgreSQL target %s', (url, expectedDatabase) => {
    expect(parseTestDatabaseTarget(url).databaseName).toBe(expectedDatabase);
  });

  it.each([
    'postgresql://user:secret@db.example:5432/production',
    'postgresql://user:secret@db.example:5432/cafe_test_backup',
    'postgresql://user:secret@db.example:5432/cafe-testing',
    'mysql://user:secret@db.example:3306/cafe_test',
    'not a database url',
    'postgresql://db.example/',
  ])('rejects unsafe or malformed database URL without echoing it', (url) => {
    try {
      parseTestDatabaseTarget(url);
      throw new Error('expected URL guard to reject the target');
    } catch (error) {
      expect(error).toBeInstanceOf(TestUserDeactivationError);
      expect((error as Error).message).not.toContain('secret');
    }
  });

  it('normalizes the confirmation email and requires an exact phrase', () => {
    const email = normalizeUserEmail('  TEST.User@Example.com ');
    expect(email).toBe('test.user@example.com');
    expect(isDeactivationConfirmed(`NONAKTIFKAN ${email}`, email)).toBe(true);
    expect(isDeactivationConfirmed(`nonaktifkan ${email}`, email)).toBe(false);
    expect(isDeactivationConfirmed(`NONAKTIFKAN ${email} `, email)).toBe(false);
  });

  it('never calls the deactivation operation unless the exact phrase matches', async () => {
    const deactivate = jest.fn<(...args: [string]) => Promise<unknown>>();
    const email = 'qa@example.test';
    await expect(
      deactivateOnlyAfterExactConfirmation(
        `NONAKTIFKAN ${email} `,
        email,
        deactivate,
      ),
    ).resolves.toEqual({ confirmed: false });
    expect(deactivate).not.toHaveBeenCalled();

    deactivate.mockResolvedValueOnce({ ok: true });
    await expect(
      deactivateOnlyAfterExactConfirmation(
        `NONAKTIFKAN ${email}`,
        email,
        deactivate,
      ),
    ).resolves.toEqual({ confirmed: true, result: { ok: true } });
    expect(deactivate).toHaveBeenCalledWith(email);
  });
});

describe('deactivateTestUser', () => {
  const transactionClient = {
    user: {
      findUnique: jest.fn<(...args: never[]) => Promise<unknown>>(),
      count: jest.fn<(...args: never[]) => Promise<number>>(),
      updateMany: jest.fn<(...args: never[]) => Promise<{ count: number }>>(),
    },
    authSession: {
      deleteMany: jest.fn<(...args: never[]) => Promise<{ count: number }>>(),
    },
  };
  const prisma = {
    $transaction: jest.fn<(...args: never[]) => Promise<unknown>>(),
  };
  const user = {
    id: 'user-uuid',
    email: 'qa@example.test',
    name: 'QA User',
    role: 'BARISTA',
    outletId: 'outlet-uuid',
    isActive: true,
    outlet: { name: 'Outlet Test' },
  };

  beforeEach(() => {
    jest.clearAllMocks();
    transactionClient.user.findUnique.mockResolvedValue(user);
    transactionClient.user.count.mockResolvedValue(2);
    transactionClient.user.updateMany.mockResolvedValue({ count: 1 });
    transactionClient.authSession.deleteMany.mockResolvedValue({ count: 2 });
    prisma.$transaction.mockImplementation(async (...args: never[]) => {
      const [callback, options] = args as unknown as [
        (client: typeof transactionClient) => Promise<unknown>,
        { isolationLevel: Prisma.TransactionIsolationLevel },
      ];
      expect(options.isolationLevel).toBe(
        Prisma.TransactionIsolationLevel.Serializable,
      );
      return callback(transactionClient);
    });
  });

  it('disables a user and revokes sessions but does not delete user/history', async () => {
    await expect(
      deactivateTestUser(prisma as never, ' QA@Example.Test '),
    ).resolves.toMatchObject({
      id: 'user-uuid',
      wasActive: true,
      revokedSessions: 2,
      historyPreserved: true,
    });

    expect(transactionClient.authSession.deleteMany).toHaveBeenCalledWith({
      where: { userId: 'user-uuid' },
    });
    expect(transactionClient.user.updateMany).toHaveBeenCalledWith({
      where: { id: 'user-uuid', isActive: true },
      data: { isActive: false },
    });
    expect(Object.keys(transactionClient)).toEqual(['user', 'authSession']);
  });

  it('refuses to disable the last active Owner before changing sessions', async () => {
    transactionClient.user.findUnique.mockResolvedValueOnce({
      ...user,
      role: 'OWNER',
    });
    transactionClient.user.count.mockResolvedValueOnce(1);

    await expect(
      deactivateTestUser(prisma as never, user.email),
    ).rejects.toMatchObject({ code: 'LAST_ACTIVE_OWNER' });
    expect(transactionClient.authSession.deleteMany).not.toHaveBeenCalled();
    expect(transactionClient.user.updateMany).not.toHaveBeenCalled();
  });

  it('allows disabling an Owner when another active Owner remains', async () => {
    transactionClient.user.findUnique.mockResolvedValueOnce({
      ...user,
      role: 'OWNER',
    });
    transactionClient.user.count.mockResolvedValueOnce(2);

    await expect(
      deactivateTestUser(prisma as never, user.email),
    ).resolves.toMatchObject({ role: 'OWNER', historyPreserved: true });
    expect(transactionClient.authSession.deleteMany).toHaveBeenCalledTimes(1);
  });

  it('does not update an already inactive user but still revokes any sessions', async () => {
    transactionClient.user.findUnique.mockResolvedValueOnce({
      ...user,
      isActive: false,
    });

    await expect(
      deactivateTestUser(prisma as never, user.email),
    ).resolves.toMatchObject({ wasActive: false, revokedSessions: 2 });
    expect(transactionClient.user.updateMany).not.toHaveBeenCalled();
    expect(transactionClient.authSession.deleteMany).toHaveBeenCalledTimes(1);
  });

  it('fails atomically if the user disappeared before the transaction', async () => {
    transactionClient.user.findUnique.mockResolvedValueOnce(null);

    await expect(
      deactivateTestUser(prisma as never, user.email),
    ).rejects.toMatchObject({ code: 'USER_NOT_FOUND' });
    expect(transactionClient.authSession.deleteMany).not.toHaveBeenCalled();
  });

  it('fails if conditional disable detects a concurrent state change', async () => {
    transactionClient.user.updateMany.mockResolvedValueOnce({ count: 0 });

    await expect(
      deactivateTestUser(prisma as never, user.email),
    ).rejects.toMatchObject({ code: 'USER_CHANGED' });
  });
});
