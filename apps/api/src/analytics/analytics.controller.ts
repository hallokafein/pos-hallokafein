import { Controller, Get, Query, Req, UseGuards } from '@nestjs/common';
import type { AuthenticatedRequest } from '../auth/auth.guard.js';
import { AuthGuard } from '../auth/auth.guard.js';
import { OwnerGuard } from '../auth/owner.guard.js';
import {
  AnalyticsRangeQueryDto,
  ForecastQueryDto,
  SalesForecastQueryDto,
} from './analytics.dto.js';
import {
  AnalyticsService,
  resolveAnalyticsRange,
} from './analytics.service.js';
import { ForecastService } from './forecast.service.js';
import { RestockService } from './restock.service.js';
import { SalesForecastService } from './sales-forecast.service.js';

@Controller('analytics')
@UseGuards(AuthGuard, OwnerGuard)
export class AnalyticsController {
  constructor(
    private readonly analytics: AnalyticsService,
    private readonly restock: RestockService,
    private readonly forecast: ForecastService,
    private readonly salesForecast: SalesForecastService,
  ) {}

  @Get('sales-daily')
  async salesDaily(
    @Req() request: AuthenticatedRequest,
    @Query() query: AnalyticsRangeQueryDto,
  ) {
    const range = resolveAnalyticsRange(
      query,
      new Date(),
      await this.analytics.getOutletTimeZone(request.identity.outletId),
    );
    return {
      range,
      rows: await this.analytics.getSalesDaily(request.identity.outletId, range),
    };
  }

  @Get('menu-monthly')
  async menuMonthly(
    @Req() request: AuthenticatedRequest,
    @Query() query: AnalyticsRangeQueryDto,
  ) {
    const range = resolveAnalyticsRange(
      query,
      new Date(),
      await this.analytics.getOutletTimeZone(request.identity.outletId),
    );
    return {
      range,
      rows: await this.analytics.getMenuMonthly(request.identity.outletId, range),
    };
  }

  @Get('stock-consumption')
  async stockConsumption(
    @Req() request: AuthenticatedRequest,
    @Query() query: AnalyticsRangeQueryDto,
  ) {
    const range = resolveAnalyticsRange(
      query,
      new Date(),
      await this.analytics.getOutletTimeZone(request.identity.outletId),
    );
    return {
      range,
      rows: await this.analytics.getStockConsumption(
        request.identity.outletId,
        range,
      ),
    };
  }

  @Get('freshness')
  freshness(@Req() request: AuthenticatedRequest) {
    return this.analytics.getFreshness(request.identity.outletId);
  }

  @Get('restock-suggestions')
  restockSuggestions(@Req() request: AuthenticatedRequest) {
    return this.restock.getSuggestions(request.identity.outletId);
  }

  @Get('item-usage')
  itemUsage(@Req() request: AuthenticatedRequest) {
    return this.restock.getItemUsage(request.identity.outletId);
  }

  @Get('sales-forecast')
  salesForecastMenus(
    @Req() request: AuthenticatedRequest,
    @Query() query: SalesForecastQueryDto,
  ) {
    return this.salesForecast.evaluateTopMenus(
      request.identity.outletId,
      query.limit,
    );
  }

  @Get('forecast')
  forecastItem(
    @Req() request: AuthenticatedRequest,
    @Query() query: ForecastQueryDto,
  ) {
    return this.forecast.evaluateItem(
      request.identity.outletId,
      query.inventoryItemId,
    );
  }
}
