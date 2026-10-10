import { Controller, Get, Query, Req, UseGuards } from '@nestjs/common';
import type { AuthenticatedRequest } from '../auth/auth.guard.js';
import { AuthGuard } from '../auth/auth.guard.js';
import { OwnerGuard } from '../auth/owner.guard.js';
import { SalesReportQueryDto } from './sales-report.dto.js';
import { SalesReportService } from './sales-report.service.js';

@Controller('reports/sales')
@UseGuards(AuthGuard)
export class SalesReportController {
  constructor(private readonly reports: SalesReportService) {}

  @Get()
  getSummary(
    @Req() request: AuthenticatedRequest,
    @Query() query: SalesReportQueryDto,
  ) {
    return this.reports.getReport(request.identity.outletId, query, false);
  }

  @Get('analysis')
  @UseGuards(OwnerGuard)
  getOwnerAnalysis(
    @Req() request: AuthenticatedRequest,
    @Query() query: SalesReportQueryDto,
  ) {
    return this.reports.getReport(request.identity.outletId, query, true);
  }
}
