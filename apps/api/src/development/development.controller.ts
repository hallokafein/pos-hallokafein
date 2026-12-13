import {
  Body,
  Controller,
  Delete,
  Get,
  Param,
  Patch,
  Post,
  Req,
  UseGuards,
} from '@nestjs/common';
import type { AuthenticatedRequest } from '../auth/auth.guard.js';
import { AuthGuard } from '../auth/auth.guard.js';
import { OwnerGuard } from '../auth/owner.guard.js';
import {
  CreateDevelopmentTrialDto,
  CreateMenuDevelopmentDto,
  RejectMenuDevelopmentDto,
  UpdateMenuDevelopmentDto,
} from './development.dto.js';
import { DevelopmentService } from './development.service.js';

/// Mode RnD hanya terbuka setelah mode Owner dibuka dengan PIN.
@Controller('development')
@UseGuards(AuthGuard, OwnerGuard)
export class DevelopmentController {
  constructor(private readonly development: DevelopmentService) {}

  @Get()
  list(@Req() request: AuthenticatedRequest) {
    return this.development.list(request.identity.outletId);
  }

  @Post()
  create(
    @Req() request: AuthenticatedRequest,
    @Body() input: CreateMenuDevelopmentDto,
  ) {
    return this.development.create(
      request.identity.outletId,
      request.identity.userId,
      input,
    );
  }

  @Patch(':id')
  update(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Body() input: UpdateMenuDevelopmentDto,
  ) {
    return this.development.update(request.identity.outletId, id, input);
  }

  @Post(':id/submit')
  submit(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.development.submit(request.identity.outletId, id);
  }

  @Post(':id/trials')
  addTrial(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Body() input: CreateDevelopmentTrialDto,
  ) {
    return this.development.addTrial(
      request.identity.outletId,
      request.identity.userId,
      id,
      input,
    );
  }

  @Post(':id/approve')
  approve(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.development.approve(
      request.identity.outletId,
      request.identity.userId,
      id,
    );
  }

  @Post(':id/reject')
  reject(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Body() input: RejectMenuDevelopmentDto,
  ) {
    return this.development.reject(
      request.identity.outletId,
      request.identity.userId,
      id,
      input.reason,
    );
  }

  @Delete(':id')
  remove(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.development.remove(request.identity.outletId, id);
  }
}
