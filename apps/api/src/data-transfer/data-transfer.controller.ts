import {
  BadRequestException,
  Controller,
  Get,
  Post,
  Req,
  Res,
  UploadedFile,
  UseGuards,
  UseInterceptors,
} from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import type { Response } from 'express';
import { memoryStorage } from 'multer';
import type { AuthenticatedRequest } from '../auth/auth.guard.js';
import { AuthGuard } from '../auth/auth.guard.js';
import { OwnerGuard } from '../auth/owner.guard.js';
import { WorkbookService } from './workbook.service.js';

const MAX_UPLOAD_BYTES = 20 * 1024 * 1024;
const XLSX_MIME =
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const XLSX_UPLOAD = FileInterceptor('file', {
  storage: memoryStorage(),
  limits: { fileSize: MAX_UPLOAD_BYTES, files: 1, fields: 0, parts: 1 },
  fileFilter: (_request, file, callback) => {
    const allowed =
      file.mimetype === XLSX_MIME &&
      file.originalname.toLowerCase().endsWith('.xlsx');
    callback(
      allowed ? null : new BadRequestException('Upload an .xlsx workbook'),
      allowed,
    );
  },
});

@Controller('data-transfer/outlet')
@UseGuards(AuthGuard, OwnerGuard)
export class DataTransferController {
  constructor(private readonly workbook: WorkbookService) {}

  @Get('export')
  async exportWorkbook(
    @Req() request: AuthenticatedRequest,
    @Res() response: Response,
  ) {
    const bytes = await this.workbook.exportOutlet(request.identity.outletId);
    response
      .status(200)
      .type(XLSX_MIME)
      .setHeader(
        'Content-Disposition',
        'attachment; filename="hallo-kafein-backup-outlet.xlsx"',
      )
      .setHeader('Content-Length', String(bytes.length))
      .send(bytes);
  }

  @Get('stock-usage-report')
  async exportStockUsageReport(
    @Req() request: AuthenticatedRequest,
    @Res() response: Response,
  ) {
    const { from, to } = request.query as { from?: string; to?: string };
    const bytes = await this.workbook.exportStockUsageReport(
      request.identity.outletId,
      { from, to },
    );
    response
      .status(200)
      .type(XLSX_MIME)
      .setHeader(
        'Content-Disposition',
        'attachment; filename="hallo-kafein-laporan-lengkap.xlsx"',
      )
      .setHeader('Content-Length', String(bytes.length))
      .send(bytes);
  }

  @Post('preview')
  @UseInterceptors(XLSX_UPLOAD)
  preview(
    @Req() request: AuthenticatedRequest,
    @UploadedFile()
    file?: { buffer: Buffer; originalname: string; mimetype: string },
  ) {
    if (!file) throw new BadRequestException('Workbook file is required');
    return this.workbook.validateImport(request.identity.outletId, file.buffer);
  }

  @Post('import')
  @UseInterceptors(XLSX_UPLOAD)
  importWorkbook(
    @Req() request: AuthenticatedRequest,
    @UploadedFile()
    file?: { buffer: Buffer; originalname: string; mimetype: string },
  ) {
    if (!file) throw new BadRequestException('Workbook file is required');
    return this.workbook.importOutlet(request.identity.outletId, file.buffer);
  }
}
