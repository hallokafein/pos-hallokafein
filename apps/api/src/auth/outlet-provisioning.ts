import { randomBytes, scrypt as scryptCallback } from 'node:crypto';
import { promisify } from 'node:util';
import { Prisma, PrismaClient } from '../generated/prisma/client.js';

const scrypt = promisify(scryptCallback);

export interface NewOutletOwner {
  outletName: string;
  ownerName: string;
  email: string;
  password: string;
  ownerPin: string;
}

export class OutletProvisioningError extends Error {
  constructor(readonly code: 'EMAIL_ALREADY_EXISTS') {
    super(code);
    this.name = 'OutletProvisioningError';
  }
}

export async function createOutletAndOwner(
  prisma: PrismaClient,
  input: NewOutletOwner,
) {
  const [passwordHash, ownerPinHash] = await Promise.all([
    hashSecret(input.password),
    hashSecret(input.ownerPin),
  ]);

  try {
    const owner = await prisma.$transaction(async (tx) => {
      const outlet = await tx.outlet.create({
        data: { name: input.outletName.trim() },
      });
      return tx.user.create({
        data: {
          outletId: outlet.id,
          name: input.ownerName.trim(),
          email: input.email.trim().toLowerCase(),
          passwordHash,
          ownerPinHash,
          role: 'OWNER',
        },
        select: { id: true, outletId: true, name: true, email: true },
      });
    });
    return owner;
  } catch (error) {
    if (
      error instanceof Prisma.PrismaClientKnownRequestError &&
      error.code === 'P2002'
    ) {
      throw new OutletProvisioningError('EMAIL_ALREADY_EXISTS');
    }
    throw error;
  }
}

async function hashSecret(secret: string): Promise<string> {
  const salt = randomBytes(16).toString('hex');
  const digest = (await scrypt(secret, salt, 64)) as Buffer;
  return `scrypt$${salt}$${digest.toString('hex')}`;
}
