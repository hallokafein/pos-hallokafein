import { Module } from '@nestjs/common';
import { AuthModule } from '../auth/auth.module.js';
import { OutletSettingsController } from './outlet-settings.controller.js';
import { OutletSettingsService } from './outlet-settings.service.js';

@Module({
  imports: [AuthModule],
  controllers: [OutletSettingsController],
  providers: [OutletSettingsService],
})
export class OutletSettingsModule {}
