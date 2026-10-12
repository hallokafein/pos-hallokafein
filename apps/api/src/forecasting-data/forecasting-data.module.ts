import { Module } from '@nestjs/common';
import { AuthModule } from '../auth/auth.module.js';
import { ForecastingDataController } from './forecasting-data.controller.js';
import { ForecastingDataService } from './forecasting-data.service.js';

@Module({
  imports: [AuthModule],
  controllers: [ForecastingDataController],
  providers: [ForecastingDataService],
})
export class ForecastingDataModule {}
