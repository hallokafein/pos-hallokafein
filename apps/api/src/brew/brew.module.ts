import { Module } from '@nestjs/common';
import { AuthModule } from '../auth/auth.module.js';
import { BrewController } from './brew.controller.js';
import { BrewService } from './brew.service.js';

@Module({
  imports: [AuthModule],
  controllers: [BrewController],
  providers: [BrewService],
})
export class BrewModule {}
