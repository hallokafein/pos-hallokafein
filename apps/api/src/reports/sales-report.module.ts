import { Module } from '@nestjs/common';
import { AuthModule } from '../auth/auth.module.js';
import { SalesReportController } from './sales-report.controller.js';
import { SalesReportService } from './sales-report.service.js';

@Module({
  imports: [AuthModule],
  controllers: [SalesReportController],
  providers: [SalesReportService],
})
export class SalesReportModule {}
