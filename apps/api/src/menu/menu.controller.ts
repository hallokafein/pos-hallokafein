import {
  Body,
  Controller,
  HttpCode,
  HttpStatus,
  Get,
  Param,
  Patch,
  Post,
  Req,
  UseGuards,
  BadRequestException,
} from '@nestjs/common';
import type { AuthenticatedRequest } from '../auth/auth.guard.js';
import { AuthGuard } from '../auth/auth.guard.js';
import { OwnerGuard } from '../auth/owner.guard.js';
import { CreateMenuItemDto, UpdateMenuItemDto } from './menu.dto.js';
import { MenuService } from './menu.service.js';

@Controller('menu')
@UseGuards(AuthGuard)
export class MenuController {
  constructor(private readonly menu: MenuService) {}

  @Get()
  list(@Req() request: AuthenticatedRequest) {
    return this.menu.list(request.identity.outletId);
  }

  @Post()
  @HttpCode(HttpStatus.OK)
  @UseGuards(OwnerGuard)
  create(
    @Req() request: AuthenticatedRequest,
    @Body() input: CreateMenuItemDto,
  ) {
    return this.menu.create(request.identity.outletId, input);
  }

  @Patch(':id')
  @UseGuards(OwnerGuard)
  update(
    @Req() request: AuthenticatedRequest,
    @Param('id') code: string,
    @Body() input: UpdateMenuItemDto,
  ) {
    return this.menu.update(request.identity.outletId, code, input);
  }

  @Patch(':id/availability')
  @UseGuards(OwnerGuard)
  setAvailability(
    @Req() request: AuthenticatedRequest,
    @Param('id') code: string,
    @Body('active') active: boolean,
  ) {
    if (typeof active !== 'boolean') {
      throw new BadRequestException('Availability must be a boolean');
    }
    return this.menu.setAvailability(request.identity.outletId, code, active);
  }
}
