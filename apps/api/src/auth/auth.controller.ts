import {
  Body,
  Controller,
  Get,
  Headers,
  Param,
  Patch,
  Post,
  Req,
  UnauthorizedException,
  UseGuards,
} from '@nestjs/common';
import type { AuthenticatedRequest } from './auth.guard.js';
import { AuthGuard } from './auth.guard.js';
import { OwnerGuard } from './owner.guard.js';
import { AuthService } from './auth.service.js';
import { AuthRateLimit, AuthRateLimitGuard } from './auth-rate-limit.guard.js';
import {
  BootstrapDto,
  CreateStaffDto,
  LoginDto,
  OwnerModeDto,
} from './auth.dto.js';

@Controller('auth')
export class AuthController {
  constructor(private readonly auth: AuthService) {}

  @Post('bootstrap')
  @AuthRateLimit('bootstrap')
  @UseGuards(AuthRateLimitGuard)
  bootstrap(@Body() input: BootstrapDto) {
    return this.auth.bootstrap(input);
  }

  @Post('login')
  @AuthRateLimit('login')
  @UseGuards(AuthRateLimitGuard)
  login(@Body() input: LoginDto) {
    return this.auth.login(input);
  }

  @Post('owner-mode/unlock')
  @AuthRateLimit('ownerUnlock')
  @UseGuards(AuthRateLimitGuard, AuthGuard)
  unlockOwnerMode(
    @Req() request: AuthenticatedRequest,
    @Body() input: OwnerModeDto,
  ) {
    return this.auth.unlockOwnerMode(request, input.pin);
  }

  @Post('owner-mode/activity')
  @UseGuards(AuthGuard, OwnerGuard)
  recordOwnerActivity(@Req() request: AuthenticatedRequest) {
    return this.auth.recordOwnerActivity(request);
  }

  @Post('owner-mode/lock')
  @UseGuards(AuthGuard)
  lockOwnerMode(@Req() request: AuthenticatedRequest) {
    return this.auth.lockOwnerMode(request);
  }

  @Get('staff')
  @UseGuards(AuthGuard, OwnerGuard)
  listStaff(@Req() request: AuthenticatedRequest) {
    return this.auth.listStaff(request.identity.outletId);
  }

  @Post('staff')
  @UseGuards(AuthGuard, OwnerGuard)
  createStaff(
    @Req() request: AuthenticatedRequest,
    @Body() input: CreateStaffDto,
  ) {
    return this.auth.createStaff(request.identity.outletId, input);
  }

  @Patch('staff/:id')
  @UseGuards(AuthGuard, OwnerGuard)
  deactivateStaff(
    @Req() request: AuthenticatedRequest,
    @Param('id') userId: string,
  ) {
    return this.auth.deactivateStaff(request.identity.outletId, userId);
  }

  @Get('session')
  @UseGuards(AuthGuard)
  session(@Req() request: AuthenticatedRequest) {
    return this.auth.session(
      request.identity.userId,
      request.identity.expiresAt,
      request.identity.ownerModeExpiresAt ?? null,
    );
  }

  @Post('logout')
  @UseGuards(AuthGuard)
  async logout(@Headers('authorization') authorization?: string) {
    const token = authorization?.startsWith('Bearer ')
      ? authorization.slice('Bearer '.length)
      : '';
    if (!token) throw new UnauthorizedException();
    await this.auth.logout(token);
    return { status: 'ok' };
  }
}
