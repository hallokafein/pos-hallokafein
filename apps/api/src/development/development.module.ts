import { Module } from '@nestjs/common';
import { AuthModule } from '../auth/auth.module.js';
import { InventoryModule } from '../inventory/inventory.module.js';
import { DevelopmentController } from './development.controller.js';
import { DevelopmentService } from './development.service.js';

@Module({
  imports: [AuthModule, InventoryModule],
  controllers: [DevelopmentController],
  providers: [DevelopmentService],
})
export class DevelopmentModule {}
