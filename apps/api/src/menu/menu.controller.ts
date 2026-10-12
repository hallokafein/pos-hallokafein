import {
  Body,
  Controller,
  Delete,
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
import {
  AttachModifierGroupDto,
  CreateMenuItemDto,
  CreateModifierGroupDto,
  UpdateMenuItemDto,
  UpdateModifierGroupDto,
} from './menu.dto.js';
import { MenuService } from './menu.service.js';

@Controller('menu')
@UseGuards(AuthGuard)
export class MenuController {
  constructor(private readonly menu: MenuService) {}

  @Get()
  list(@Req() request: AuthenticatedRequest) {
    return this.menu.list(request.identity.outletId);
  }

  @Get('modifier-groups')
  listModifierGroups(@Req() request: AuthenticatedRequest) {
    return this.menu.listModifierGroups(request.identity.outletId);
  }

  @Post('modifier-groups')
  @UseGuards(OwnerGuard)
  createModifierGroup(
    @Req() request: AuthenticatedRequest,
    @Body() input: CreateModifierGroupDto,
  ) {
    return this.menu.createModifierGroup(request.identity.outletId, input);
  }

  @Patch('modifier-groups/:id')
  @UseGuards(OwnerGuard)
  updateModifierGroup(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Body() input: UpdateModifierGroupDto,
  ) {
    return this.menu.updateModifierGroup(request.identity.outletId, id, input);
  }

  @Post(':id/modifier-groups')
  @UseGuards(OwnerGuard)
  attachModifierGroup(
    @Req() request: AuthenticatedRequest,
    @Param('id') code: string,
    @Body() input: AttachModifierGroupDto,
  ) {
    return this.menu.attachModifierGroup(
      request.identity.outletId,
      code,
      input,
    );
  }

  @Delete(':id/modifier-groups/:groupId')
  @UseGuards(OwnerGuard)
  detachModifierGroup(
    @Req() request: AuthenticatedRequest,
    @Param('id') code: string,
    @Param('groupId') groupId: string,
  ) {
    return this.menu.detachModifierGroup(
      request.identity.outletId,
      code,
      groupId,
    );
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
    return this.menu.setAvailability(
      request.identity.outletId,
      code,
      active,
      request.identity.userId,
    );
  }
}
