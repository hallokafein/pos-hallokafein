import {
  BadRequestException,
  Body,
  Controller,
  Get,
  Param,
  Patch,
  Post,
  Query,
  Req,
  UseGuards,
} from '@nestjs/common';
import { IsISO8601, IsOptional, validateSync } from 'class-validator';
import { MenuAvailabilitySource } from '../generated/prisma/enums.js';
import { plainToInstance } from 'class-transformer';
import type { AuthenticatedRequest } from '../auth/auth.guard.js';
import { AuthGuard } from '../auth/auth.guard.js';
import { OwnerGuard } from '../auth/owner.guard.js';
import {
  CreateMenuAvailabilityEventDto,
  CreateOperatingExpenseDto,
  CreatePurchaseOrderDto,
  SaveHolidayDto,
  UpdatePurchaseOrderStatusDto,
} from './forecasting-data.dto.js';
import { ForecastingDataService } from './forecasting-data.service.js';

class DateRangeQuery {
  @IsOptional() @IsISO8601({ strict: true }) from?: string;
  @IsOptional() @IsISO8601({ strict: true }) to?: string;
}

const parseDateRange = (from?: string, to?: string) => {
  const query = plainToInstance(DateRangeQuery, { from, to });
  if (
    validateSync(query).length ||
    (from == null) !== (to == null) ||
    (from && to && new Date(from) >= new Date(to))
  ) {
    throw new BadRequestException(
      'Date range requires valid from/to ISO dates with start before end',
    );
  }
  return { from, to };
};

@Controller('owner/forecasting-data')
@UseGuards(AuthGuard, OwnerGuard)
export class ForecastingDataController {
  constructor(private readonly data: ForecastingDataService) {}

  @Get('purchase-orders')
  listPurchaseOrders(@Req() req: AuthenticatedRequest) {
    return this.data.listPurchaseOrders(req.identity.outletId);
  }

  @Post('purchase-orders')
  createPurchaseOrder(
    @Req() req: AuthenticatedRequest,
    @Body() input: CreatePurchaseOrderDto,
  ) {
    return this.data.createPurchaseOrder(
      req.identity.outletId,
      req.identity.userId,
      input,
    );
  }

  @Patch('purchase-orders/:id/status')
  updatePurchaseOrderStatus(
    @Req() req: AuthenticatedRequest,
    @Param('id') id: string,
    @Body() input: UpdatePurchaseOrderStatusDto,
  ) {
    return this.data.updatePurchaseOrderStatus(
      req.identity.outletId,
      id,
      input,
    );
  }

  @Get('holidays')
  listHolidays(
    @Req() req: AuthenticatedRequest,
    @Query('from') from?: string,
    @Query('to') to?: string,
  ) {
    const range = parseDateRange(from, to);
    return this.data.listHolidays(req.identity.outletId, range.from, range.to);
  }

  @Post('holidays')
  saveHoliday(@Req() req: AuthenticatedRequest, @Body() input: SaveHolidayDto) {
    return this.data.saveHoliday(
      req.identity.outletId,
      req.identity.userId,
      input,
    );
  }

  @Get('expenses')
  listExpenses(
    @Req() req: AuthenticatedRequest,
    @Query('from') from?: string,
    @Query('to') to?: string,
  ) {
    const range = parseDateRange(from, to);
    return this.data.listExpenses(req.identity.outletId, range.from, range.to);
  }

  @Post('expenses')
  createExpense(
    @Req() req: AuthenticatedRequest,
    @Body() input: CreateOperatingExpenseDto,
  ) {
    return this.data.createExpense(
      req.identity.outletId,
      req.identity.userId,
      input,
    );
  }

  @Get('menu-availability')
  listAvailability(
    @Req() req: AuthenticatedRequest,
    @Query('from') from?: string,
    @Query('to') to?: string,
  ) {
    const range = parseDateRange(from, to);
    return this.data.listAvailability(
      req.identity.outletId,
      range.from,
      range.to,
    );
  }

  @Post('menu-availability')
  createAvailability(
    @Req() req: AuthenticatedRequest,
    @Body() input: CreateMenuAvailabilityEventDto,
  ) {
    if (input.source === MenuAvailabilitySource.UNKNOWN) {
      throw new BadRequestException('UNKNOWN is reserved for migration/backfill state');
    }
    return this.data.createAvailabilityEvent(
      req.identity.outletId,
      req.identity.userId,
      input,
    );
  }
}
