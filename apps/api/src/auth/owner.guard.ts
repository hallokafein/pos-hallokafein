import {
  CanActivate,
  ExecutionContext,
  ForbiddenException,
  Injectable,
} from '@nestjs/common';
import type { AuthenticatedRequest } from './auth.guard.js';

@Injectable()
export class OwnerGuard implements CanActivate {
  canActivate(context: ExecutionContext): boolean {
    const request = context.switchToHttp().getRequest<AuthenticatedRequest>();
    if (
      request.identity?.role !== 'OWNER' ||
      !request.identity.ownerModeExpiresAt ||
      request.identity.ownerModeExpiresAt <= new Date()
    ) {
      throw new ForbiddenException(
        'Unlock Owner mode with the Owner secret first',
      );
    }
    return true;
  }
}
