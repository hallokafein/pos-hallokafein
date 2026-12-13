import { Module } from '@nestjs/common';
import { ScheduleModule } from '@nestjs/schedule';
import { AppController } from './app.controller';
import { AuthModule } from './auth/auth.module.js';
import { OrdersModule } from './orders/orders.module.js';
import { MenuModule } from './menu/menu.module.js';
import { PrismaModule } from './prisma/prisma.module.js';
import { InventoryModule } from './inventory/inventory.module.js';
import { DevelopmentModule } from './development/development.module.js';
import { ForecastingDataModule } from './forecasting-data/forecasting-data.module.js';
import { DataTransferModule } from './data-transfer/data-transfer.module.js';
import { SalesReportModule } from './reports/sales-report.module.js';
import { AnalyticsModule } from './analytics/analytics.module.js';
import { OutletSettingsModule } from './outlet-settings/outlet-settings.module.js';

@Module({
  imports: [
    ScheduleModule.forRoot(),
    PrismaModule,
    AuthModule,
    OrdersModule,
    MenuModule,
    InventoryModule,
    DevelopmentModule,
    ForecastingDataModule,
    DataTransferModule,
    SalesReportModule,
    AnalyticsModule,
    OutletSettingsModule,
  ],
  controllers: [AppController],
})
export class AppModule {}
