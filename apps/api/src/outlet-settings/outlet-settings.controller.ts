import {
  Body,
  Controller,
  Delete,
  Get,
  Param,
  Put,
  Req,
  UseGuards,
} from '@nestjs/common';
import type { AuthenticatedRequest } from '../auth/auth.guard.js';
import { AuthGuard } from '../auth/auth.guard.js';
import { OwnerGuard } from '../auth/owner.guard.js';
import { BusinessHoursDto, RevenueTargetDto } from './outlet-settings.dto.js';
import { OutletSettingsService } from './outlet-settings.service.js';

@Controller('outlet-settings')
@UseGuards(AuthGuard, OwnerGuard)
export class OutletSettingsController {
  constructor(private readonly settings: OutletSettingsService) {}

  @Get()
  getSettings(@Req() request: AuthenticatedRequest) {
    return this.settings.getSettings(request.identity.outletId);
  }

  @Put('revenue-targets')
  putRevenueTarget(
    @Req() request: AuthenticatedRequest,
    @Body() body: RevenueTargetDto,
  ) {
    return this.settings.putRevenueTarget(request.identity.outletId, body);
  }

  @Delete('revenue-targets/:effectiveFrom')
  deleteRevenueTarget(
    @Req() request: AuthenticatedRequest,
    @Param('effectiveFrom') effectiveFrom: string,
  ) {
    return this.settings.deleteRevenueTarget(
      request.identity.outletId,
      effectiveFrom,
    );
  }

  @Put('business-hours')
  putBusinessHours(
    @Req() request: AuthenticatedRequest,
    @Body() body: BusinessHoursDto,
  ) {
    return this.settings.putBusinessHours(request.identity.outletId, body);
  }
}
