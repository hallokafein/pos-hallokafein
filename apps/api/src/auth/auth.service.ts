import {
  ConflictException,
  Injectable,
  NotFoundException,
  UnauthorizedException,
} from '@nestjs/common';
import {
  createHash,
  randomBytes,
  scrypt as scryptCallback,
  timingSafeEqual,
} from 'node:crypto';
import { promisify } from 'node:util';
import { PrismaService } from '../prisma/prisma.service.js';
import type { AuthenticatedRequest } from './auth.guard.js';
import { BootstrapDto, CreateStaffDto, LoginDto } from './auth.dto.js';

const scrypt = promisify(scryptCallback);
const SESSION_LIFETIME_MS = 1000 * 60 * 60 * 24 * 14;
const OWNER_MODE_IDLE_MS = 20 * 60 * 1000;

@Injectable()
export class AuthService {
  constructor(private readonly prisma: PrismaService) {}

  async bootstrap(input: BootstrapDto) {
    const configuredSecret = process.env.BOOTSTRAP_SECRET;
    if (
      !configuredSecret ||
      !this.secretsEqual(input.bootstrapSecret, configuredSecret)
    ) {
      throw new UnauthorizedException('Invalid bootstrap secret');
    }
    const passwordHash = await this.hashPassword(input.password);
    const user = await this.prisma
      .$transaction(
        async (tx) => {
          if ((await tx.user.count()) !== 0) {
            throw new ConflictException('Bootstrap is closed');
          }
          const outlet = await tx.outlet.create({
            data: { name: input.outletName.trim() },
          });
          return tx.user.create({
            data: {
              outletId: outlet.id,
              name: input.ownerName.trim(),
              email: input.email.toLowerCase(),
              passwordHash,
              role: 'OWNER',
            },
            include: { outlet: true },
          });
        },
        { isolationLevel: 'Serializable' },
      )
      .catch((error: unknown) => {
        if (
          error instanceof Error &&
          'code' in error &&
          error.code === 'P2034'
        ) {
          throw new ConflictException('Bootstrap is closed');
        }
        throw error;
      });
    return this.createSession(user);
  }

  async listStaff(outletId: string) {
    return this.prisma.user.findMany({
      where: { outletId },
      select: {
        id: true,
        outletId: true,
        name: true,
        email: true,
        role: true,
        isActive: true,
        createdAt: true,
      },
      orderBy: [{ role: 'asc' }, { name: 'asc' }],
    });
  }

  async createStaff(outletId: string, input: CreateStaffDto) {
    const passwordHash = await this.hashPassword(input.password);
    try {
      const user = await this.prisma.user.create({
        data: {
          outletId,
          name: input.name.trim(),
          email: input.email.toLowerCase(),
          passwordHash,
          role: 'BARISTA',
        },
        select: {
          id: true,
          outletId: true,
          name: true,
          email: true,
          role: true,
          isActive: true,
          createdAt: true,
        },
      });
      return user;
    } catch (error) {
      if (error instanceof Error && 'code' in error && error.code === 'P2002') {
        throw new ConflictException('Email already exists');
      }
      throw error;
    }
  }

  async deactivateStaff(outletId: string, userId: string) {
    const result = await this.prisma.user.updateMany({
      where: { id: userId, outletId, role: 'BARISTA', isActive: true },
      data: { isActive: false },
    });
    if (result.count !== 1) throw new NotFoundException('Barista not found');
    await this.prisma.authSession.deleteMany({ where: { userId } });
    return { status: 'deactivated' };
  }

  async login(input: LoginDto) {
    const user = await this.prisma.user.findUnique({
      where: { email: input.email.toLowerCase() },
      include: { outlet: true },
    });
    if (
      !user ||
      !user.isActive ||
      !(await this.verifyPassword(input.password, user.passwordHash))
    ) {
      throw new UnauthorizedException('Email or password is incorrect');
    }
    return this.createSession(user);
  }

  async unlockOwnerMode(request: AuthenticatedRequest, pin: string) {
    if (request.identity.accountRole !== 'OWNER') {
      throw new UnauthorizedException('Owner secret is invalid');
    }
    const owner = await this.prisma.user.findUnique({
      where: { id: request.identity.userId },
      select: { ownerPinHash: true },
    });
    const [algorithm, salt, digest] = owner?.ownerPinHash?.split('$') ?? [];
    const isValidPin =
      algorithm === 'scrypt' &&
      !!salt &&
      !!digest &&
      (await this.verifySecret(pin, salt, digest));
    const legacyPin = process.env.OWNER_MODE_PIN;
    const isValidLegacyPin =
      !isValidPin &&
      !owner?.ownerPinHash &&
      !!legacyPin &&
      this.secretsEqual(pin, legacyPin);
    if (
      request.identity.accountRole !== 'OWNER' ||
      (!isValidPin && !isValidLegacyPin)
    ) {
      throw new UnauthorizedException('Owner secret is invalid');
    }
    if (isValidLegacyPin) {
      await this.prisma.user.update({
        where: { id: request.identity.userId },
        data: { ownerPinHash: await this.hashPassword(pin) },
      });
    }
    const ownerModeExpiresAt = new Date(Date.now() + OWNER_MODE_IDLE_MS);
    const result = await this.prisma.authSession.updateMany({
      where: {
        tokenHash:
          request.identity.sessionTokenHash ??
          this.tokenHashFromRequest(request),
      },
      data: { ownerModeExpiresAt },
    });
    if (result.count !== 1) {
      throw new UnauthorizedException('Session expired or invalid');
    }
    return {
      role: 'OWNER',
      ownerModeExpiresAt: ownerModeExpiresAt.toISOString(),
    };
  }

  async recordOwnerActivity(request: AuthenticatedRequest) {
    if (
      request.identity.accountRole !== 'OWNER' ||
      request.identity.role !== 'OWNER' ||
      !request.identity.ownerModeExpiresAt ||
      request.identity.ownerModeExpiresAt <= new Date()
    ) {
      throw new UnauthorizedException('Owner mode is locked');
    }
    const ownerModeExpiresAt = new Date(Date.now() + OWNER_MODE_IDLE_MS);
    const result = await this.prisma.authSession.updateMany({
      where: {
        tokenHash:
          request.identity.sessionTokenHash ??
          this.tokenHashFromRequest(request),
        ownerModeExpiresAt: { gt: new Date() },
      },
      data: { ownerModeExpiresAt },
    });
    if (result.count !== 1) {
      throw new UnauthorizedException('Owner mode is locked');
    }
    return {
      role: 'OWNER',
      ownerModeExpiresAt: ownerModeExpiresAt.toISOString(),
    };
  }

  async lockOwnerMode(request: AuthenticatedRequest) {
    await this.prisma.authSession.updateMany({
      where: {
        tokenHash:
          request.identity.sessionTokenHash ??
          this.tokenHashFromRequest(request),
        ownerModeExpiresAt: { not: null },
      },
      data: { ownerModeExpiresAt: null },
    });
    return { role: 'BARISTA', ownerModeExpiresAt: null };
  }

  async session(
    userId: string,
    expiresAt: Date,
    ownerModeExpiresAt: Date | null,
  ) {
    const user = await this.prisma.user.findUnique({
      where: { id: userId },
      include: { outlet: true },
    });
    if (!user || !user.isActive) {
      throw new UnauthorizedException('Session expired or invalid');
    }
    const ownerModeActive =
      user.role === 'OWNER' &&
      ownerModeExpiresAt !== null &&
      ownerModeExpiresAt > new Date();
    return {
      expiresAt: expiresAt.toISOString(),
      ownerModeExpiresAt: ownerModeActive
        ? ownerModeExpiresAt.toISOString()
        : null,
      user: {
        id: user.id,
        email: user.email,
        name: user.name,
        role: ownerModeActive ? 'OWNER' : 'BARISTA',
        accountRole: user.role,
        outletId: user.outletId,
        outletName: user.outlet.name,
      },
    };
  }

  async logout(token: string): Promise<void> {
    const tokenHash = createHash('sha256').update(token).digest('hex');
    await this.prisma.authSession.deleteMany({ where: { tokenHash } });
  }

  private async createSession(user: {
    id: string;
    email: string;
    name: string;
    role: string;
    outletId: string;
    outlet: { name: string };
  }) {
    const token = randomBytes(32).toString('base64url');
    const expiresAt = new Date(Date.now() + SESSION_LIFETIME_MS);
    await this.prisma.authSession.create({
      data: {
        tokenHash: createHash('sha256').update(token).digest('hex'),
        userId: user.id,
        expiresAt,
      },
    });
    return {
      accessToken: token,
      expiresAt: expiresAt.toISOString(),
      ownerModeExpiresAt: null,
      user: {
        id: user.id,
        email: user.email,
        name: user.name,
        role: 'BARISTA',
        accountRole: user.role,
        outletId: user.outletId,
        outletName: user.outlet.name,
      },
    };
  }

  private tokenHashFromRequest(request: AuthenticatedRequest): string {
    const authorization = request.headers.authorization;
    const token = authorization?.startsWith('Bearer ')
      ? authorization.slice('Bearer '.length)
      : '';
    return createHash('sha256').update(token).digest('hex');
  }

  private secretsEqual(candidate: string, configured: string): boolean {
    const candidateBytes = Buffer.from(candidate);
    const configuredBytes = Buffer.from(configured);
    return (
      candidateBytes.length === configuredBytes.length &&
      timingSafeEqual(candidateBytes, configuredBytes)
    );
  }

  private async hashPassword(password: string): Promise<string> {
    const salt = randomBytes(16).toString('hex');
    const derived = (await scrypt(password, salt, 64)) as Buffer;
    return `scrypt$${salt}$${derived.toString('hex')}`;
  }

  private async verifySecret(
    secret: string,
    salt: string,
    digest: string,
  ): Promise<boolean> {
    const expected = Buffer.from(digest, 'hex');
    const actual = (await scrypt(secret, salt, expected.length)) as Buffer;
    return (
      expected.length === actual.length && timingSafeEqual(expected, actual)
    );
  }

  private async verifyPassword(
    password: string,
    encoded: string,
  ): Promise<boolean> {
    const [algorithm, salt, digest] = encoded.split('$');
    if (algorithm !== 'scrypt' || !salt || !digest) return false;
    const expected = Buffer.from(digest, 'hex');
    const actual = (await scrypt(password, salt, expected.length)) as Buffer;
    return (
      expected.length === actual.length && timingSafeEqual(expected, actual)
    );
  }
}
