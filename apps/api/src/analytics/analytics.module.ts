import { Module } from '@nestjs/common';
import { AuthModule } from '../auth/auth.module.js';
import { AnalyticsController } from './analytics.controller.js';
import { AnalyticsEtlScheduler } from './analytics-etl.scheduler.js';
import { AnalyticsService } from './analytics.service.js';
import { ForecastService } from './forecast.service.js';
import { RestockService } from './restock.service.js';
import { SalesForecastService } from './sales-forecast.service.js';

@Module({
  imports: [AuthModule],
  controllers: [AnalyticsController],
  providers: [
    AnalyticsService,
    RestockService,
    ForecastService,
    SalesForecastService,
    AnalyticsEtlScheduler,
  ],
})
export class AnalyticsModule {}
