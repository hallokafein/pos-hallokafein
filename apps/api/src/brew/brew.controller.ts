import {
  Body,
  Controller,
  Get,
  Param,
  Post,
  Query,
  Req,
  UseGuards,
} from '@nestjs/common';
import type { AuthenticatedRequest } from '../auth/auth.guard.js';
import { AuthGuard } from '../auth/auth.guard.js';
import { BrewService } from './brew.service.js';
import { CreateBrewRatingDto, CreateBrewSampleDto } from './brew.dto.js';

@Controller('brew')
@UseGuards(AuthGuard)
export class BrewController {
  constructor(private readonly brew: BrewService) {}

  @Get('samples')
  listSamples(
    @Req() request: AuthenticatedRequest,
    @Query('limit') limit?: string,
  ) {
    return this.brew.listSamples(request.identity.outletId, Number(limit));
  }

  @Post('samples')
  createSample(
    @Req() request: AuthenticatedRequest,
    @Body() input: CreateBrewSampleDto,
  ) {
    return this.brew.createSample(
      request.identity.outletId,
      request.identity.userId,
      input,
    );
  }

  @Post('samples/:id/ratings')
  rateSample(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Body() input: CreateBrewRatingDto,
  ) {
    return this.brew.saveRating(
      request.identity.outletId,
      request.identity.userId,
      id,
      input,
    );
  }
}
