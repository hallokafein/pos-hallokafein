import { Prisma } from '../generated/prisma/client.js';
import type { PrismaClient } from '../generated/prisma/client.js';

export class TestUserDeactivationError extends Error {
  constructor(
    readonly code:
      | 'USER_NOT_FOUND'
      | 'LAST_ACTIVE_OWNER'
      | 'USER_CHANGED'
      | 'DATABASE_NOT_TEST',
  ) {
    super(code);
    this.name = 'TestUserDeactivationError';
  }
}

export interface TestDatabaseTarget {
  databaseName: string;
  host: string;
}

export function parseTestDatabaseTarget(
  connectionString: string,
): TestDatabaseTarget {
  let url: URL;
  try {
    url = new URL(connectionString);
  } catch {
    throw new TestUserDeactivationError('DATABASE_NOT_TEST');
  }

  if (!['postgres:', 'postgresql:'].includes(url.protocol) || !url.hostname) {
    throw new TestUserDeactivationError('DATABASE_NOT_TEST');
  }

  let databaseName: string;
  try {
    databaseName = decodeURIComponent(url.pathname.replace(/^\//, ''));
  } catch {
    throw new TestUserDeactivationError('DATABASE_NOT_TEST');
  }

  if (!databaseName || !/_(test|dev)$/i.test(databaseName)) {
    throw new TestUserDeactivationError('DATABASE_NOT_TEST');
  }

  return { databaseName, host: url.hostname };
}

export function normalizeUserEmail(email: string): string {
  return email.trim().toLowerCase();
}

export function isDeactivationConfirmed(
  confirmation: string,
  normalizedEmail: string,
): boolean {
  return confirmation === `NONAKTIFKAN ${normalizedEmail}`;
}

const userSummarySelect = {
  id: true,
  email: true,
  name: true,
  role: true,
  outletId: true,
  isActive: true,
  outlet: { select: { name: true } },
} satisfies Prisma.UserSelect;

export async function findTestUserForDeactivation(
  prisma: PrismaClient,
  email: string,
) {
  const normalizedEmail = normalizeUserEmail(email);
  if (!normalizedEmail) return null;

  return prisma.user.findUnique({
    where: { email: normalizedEmail },
    select: {
      ...userSummarySelect,
      _count: { select: { sessions: true } },
    },
  });
}

export async function deactivateTestUser(prisma: PrismaClient, email: string) {
  const normalizedEmail = normalizeUserEmail(email);
  if (!normalizedEmail) {
    throw new TestUserDeactivationError('USER_NOT_FOUND');
  }

  return prisma.$transaction(
    async (tx) => {
      const user = await tx.user.findUnique({
        where: { email: normalizedEmail },
        select: userSummarySelect,
      });
      if (!user) throw new TestUserDeactivationError('USER_NOT_FOUND');

      if (user.role === 'OWNER' && user.isActive) {
        const activeOwnerCount = await tx.user.count({
          where: {
            outletId: user.outletId,
            role: 'OWNER',
            isActive: true,
          },
        });
        if (activeOwnerCount <= 1) {
          throw new TestUserDeactivationError('LAST_ACTIVE_OWNER');
        }
      }

      const sessions = await tx.authSession.deleteMany({
        where: { userId: user.id },
      });
      if (user.isActive) {
        const changed = await tx.user.updateMany({
          where: { id: user.id, isActive: true },
          data: { isActive: false },
        });
        if (changed.count !== 1) {
          throw new TestUserDeactivationError('USER_CHANGED');
        }
      }

      return {
        id: user.id,
        email: user.email,
        name: user.name,
        role: user.role,
        outletId: user.outletId,
        outletName: user.outlet.name,
        wasActive: user.isActive,
        revokedSessions: sessions.count,
        historyPreserved: true as const,
      };
    },
    { isolationLevel: Prisma.TransactionIsolationLevel.Serializable },
  );
}
