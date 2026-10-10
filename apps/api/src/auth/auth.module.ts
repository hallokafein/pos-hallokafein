import { Module } from '@nestjs/common';
import { AuthController } from './auth.controller.js';
import { AuthGuard } from './auth.guard.js';
import { OwnerGuard } from './owner.guard.js';
import {
  AuthRateLimitGuard,
  AuthRateLimiter,
} from './auth-rate-limit.guard.js';
import { AuthService } from './auth.service.js';

@Module({
  controllers: [AuthController],
  providers: [
    AuthService,
    AuthGuard,
    OwnerGuard,
    { provide: AuthRateLimiter, useFactory: () => new AuthRateLimiter() },
    AuthRateLimitGuard,
  ],
  exports: [AuthGuard, OwnerGuard],
})
export class AuthModule {}
