import {
  CanActivate,
  ExecutionContext,
  Injectable,
  UnauthorizedException,
} from '@nestjs/common';
import { createHash } from 'node:crypto';
import type { Request } from 'express';
import { PrismaService } from '../prisma/prisma.service.js';

export interface AuthenticatedRequest extends Request {
  identity: {
    userId: string;
    outletId: string;
    sessionTokenHash?: string;
    role: 'OWNER' | 'BARISTA';
    accountRole?: 'OWNER' | 'BARISTA';
    ownerModeExpiresAt?: Date | null;
    expiresAt: Date;
  };
}

@Injectable()
export class AuthGuard implements CanActivate {
  constructor(private readonly prisma: PrismaService) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const request = context.switchToHttp().getRequest<AuthenticatedRequest>();
    const authorization = request.headers.authorization;
    const token = authorization?.startsWith('Bearer ')
      ? authorization.slice('Bearer '.length)
      : '';
    if (!token) throw new UnauthorizedException('Bearer token required');

    const tokenHash = createHash('sha256').update(token).digest('hex');
    const session = await this.prisma.authSession.findUnique({
      where: { tokenHash },
      include: { user: true },
    });
    if (!session || session.expiresAt <= new Date() || !session.user.isActive) {
      if (session) {
        await this.prisma.authSession.delete({ where: { tokenHash } });
      }
      throw new UnauthorizedException('Session expired or invalid');
    }

    const now = new Date();
    let ownerModeExpiresAt = session.ownerModeExpiresAt;
    const ownerModeActive =
      session.user.role === 'OWNER' &&
      ownerModeExpiresAt !== null &&
      ownerModeExpiresAt > now;
    if (
      session.user.role === 'OWNER' &&
      !ownerModeActive &&
      ownerModeExpiresAt
    ) {
      await this.prisma.authSession.updateMany({
        where: {
          tokenHash,
          ownerModeExpiresAt,
        },
        data: { ownerModeExpiresAt: null },
      });
      ownerModeExpiresAt = null;
    }

    request.identity = {
      userId: session.user.id,
      outletId: session.user.outletId,
      sessionTokenHash: tokenHash,
      role: ownerModeActive ? 'OWNER' : 'BARISTA',
      accountRole: session.user.role,
      ownerModeExpiresAt: ownerModeActive ? ownerModeExpiresAt : null,
      expiresAt: session.expiresAt,
    };
    return true;
  }
}
