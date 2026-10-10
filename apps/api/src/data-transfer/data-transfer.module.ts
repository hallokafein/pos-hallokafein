import { Module } from '@nestjs/common';
import { AuthModule } from '../auth/auth.module.js';
import { DataTransferController } from './data-transfer.controller.js';
import { WorkbookService } from './workbook.service.js';

@Module({
  imports: [AuthModule],
  controllers: [DataTransferController],
  providers: [WorkbookService],
})
export class DataTransferModule {}
