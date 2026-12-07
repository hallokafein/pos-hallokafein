import {
  BadRequestException,
  Body,
  Controller,
  Delete,
  Get,
  Param,
  Patch,
  Post,
  Put,
  Query,
  Req,
  UseGuards,
} from '@nestjs/common';
import type { AuthenticatedRequest } from '../auth/auth.guard.js';
import { AuthGuard } from '../auth/auth.guard.js';
import { OwnerGuard } from '../auth/owner.guard.js';
import {
  CreateGoodsReceiptDto,
  CreateInventoryItemDto,
  CreateManualStockReceiptDto,
  CreateSupplierDto,
  DiscardInventoryPackageDto,
  OpenInventoryPackageDto,
  ReceiveInventoryPackagesDto,
  ReplaceRecipeDto,
  SaveBrewBaseDto,
  SaveInventoryRecipeDto,
  StockAdjustmentDto,
  UpdateBrewBaseDto,
  UpdateInventoryItemDto,
  SaveDiscountPresetDto,
  CreateMonthlyStocktakeDto,
  ReopenMonthlyStocktakeDto,
  UpdateMonthlyStocktakeCountDto,
} from './inventory.dto.js';
import { InventoryService } from './inventory.service.js';

@Controller()
@UseGuards(AuthGuard)
export class InventoryController {
  constructor(private readonly inventory: InventoryService) {}

  @Get('inventory/discount-presets')
  listDiscountPresets(@Req() request: AuthenticatedRequest) {
    return this.inventory.listDiscountPresets(request.identity.outletId);
  }

  @Post('inventory/discount-presets')
  @UseGuards(OwnerGuard)
  createDiscountPreset(
    @Req() request: AuthenticatedRequest,
    @Body() input: SaveDiscountPresetDto,
  ) {
    return this.inventory.createDiscountPreset(
      request.identity.outletId,
      input,
    );
  }

  @Patch('inventory/discount-presets/:id')
  @UseGuards(OwnerGuard)
  updateDiscountPreset(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Body() input: SaveDiscountPresetDto,
  ) {
    return this.inventory.updateDiscountPreset(
      request.identity.outletId,
      id,
      input,
    );
  }

  @Delete('inventory/discount-presets/:id')
  @UseGuards(OwnerGuard)
  archiveDiscountPreset(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
  ) {
    return this.inventory.archiveDiscountPreset(request.identity.outletId, id);
  }

  @Get('inventory/items')
  listItems(@Req() request: AuthenticatedRequest) {
    return this.inventory.listItems(request.identity.outletId);
  }

  @Post('inventory/items')
  createItem(
    @Req() request: AuthenticatedRequest,
    @Body() input: CreateInventoryItemDto,
  ) {
    return this.inventory.createItem(
      request.identity.outletId,
      request.identity.userId,
      input,
    );
  }

  @Get('inventory/brew-bases')
  listBrewBases(@Req() request: AuthenticatedRequest) {
    return this.inventory.listBrewBases(request.identity.outletId);
  }

  @Post('inventory/brew-bases')
  @UseGuards(OwnerGuard)
  createBrewBase(
    @Req() request: AuthenticatedRequest,
    @Body() input: SaveBrewBaseDto,
  ) {
    return this.inventory.createBrewBase(request.identity.outletId, input);
  }

  @Patch('inventory/brew-bases/:id')
  @UseGuards(OwnerGuard)
  updateBrewBase(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Body() input: UpdateBrewBaseDto,
  ) {
    return this.inventory.updateBrewBase(request.identity.outletId, id, input);
  }

  @Delete('inventory/brew-bases/:id')
  @UseGuards(OwnerGuard)
  deleteBrewBase(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
  ) {
    return this.inventory.deleteBrewBase(request.identity.outletId, id);
  }

  @Get('inventory/recipes')
  listRecipes(@Req() request: AuthenticatedRequest) {
    return this.inventory.listRecipes(request.identity.outletId);
  }

  @Post('inventory/recipes')
  createRecipe(
    @Req() request: AuthenticatedRequest,
    @Body() input: SaveInventoryRecipeDto,
  ) {
    return this.inventory.createRecipe(
      request.identity.outletId,
      input,
      request.identity.role,
    );
  }

  @Delete('inventory/recipes/:id')
  deleteRecipe(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.inventory.deleteRecipe(request.identity.outletId, id);
  }

  @Patch('inventory/recipes/:id')
  updateRecipe(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Body() input: SaveInventoryRecipeDto,
  ) {
    return this.inventory.updateRecipe(
      request.identity.outletId,
      id,
      input,
      request.identity.role,
    );
  }

  @Patch('inventory/items/:id')
  updateItem(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Body() input: UpdateInventoryItemDto,
  ) {
    return this.inventory.updateItem(request.identity.outletId, id, input);
  }

  @Delete('inventory/items/:id')
  deleteItem(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.inventory.deleteItem(request.identity.outletId, id);
  }

  @Post('inventory/items/:id/archive')
  archiveItem(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.inventory.deactivateItem(request.identity.outletId, id);
  }

  @Get('inventory/stocktakes')
  listStocktakes(@Req() request: AuthenticatedRequest) {
    return this.inventory.listMonthlyStocktakes(request.identity.outletId);
  }

  @Post('inventory/stocktakes')
  createStocktake(
    @Req() request: AuthenticatedRequest,
    @Body() input: CreateMonthlyStocktakeDto,
  ) {
    return this.inventory.createMonthlyStocktake(
      request.identity.outletId,
      request.identity.userId,
      input,
    );
  }

  @Patch('inventory/stocktakes/:id/items/:inventoryItemId')
  updateStocktakeCount(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Param('inventoryItemId') inventoryItemId: string,
    @Body() input: UpdateMonthlyStocktakeCountDto,
  ) {
    return this.inventory.updateMonthlyStocktakeCount(
      request.identity.outletId,
      request.identity.userId,
      id,
      inventoryItemId,
      input,
    );
  }

  @Post('inventory/stocktakes/:id/approve')
  @UseGuards(OwnerGuard)
  approveStocktake(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.inventory.approveMonthlyStocktake(
      request.identity.outletId,
      request.identity.userId,
      id,
    );
  }

  @Post('inventory/stocktakes/:id/reopen')
  @UseGuards(OwnerGuard)
  reopenStocktake(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Body() input: ReopenMonthlyStocktakeDto,
  ) {
    return this.inventory.reopenMonthlyStocktake(
      request.identity.outletId,
      request.identity.userId,
      id,
      input,
    );
  }

  @Get('inventory/stocktakes/:periodKey/report')
  getStocktakeReport(
    @Req() request: AuthenticatedRequest,
    @Param('periodKey') periodKey: string,
  ) {
    return this.inventory.getMonthlyCogsReport(
      request.identity.outletId,
      periodKey,
    );
  }

  @Get('inventory/movements')
  listMovements(
    @Req() request: AuthenticatedRequest,
    @Query('inventoryItemId') inventoryItemId?: string,
    @Query('from') from?: string,
    @Query('to') to?: string,
  ) {
    const parsedFrom = from ? new Date(from) : undefined;
    const parsedTo = to ? new Date(to) : undefined;
    if (
      (parsedFrom && !Number.isFinite(parsedFrom.getTime())) ||
      (parsedTo && !Number.isFinite(parsedTo.getTime())) ||
      (parsedFrom && parsedTo && parsedFrom >= parsedTo)
    ) {
      throw new BadRequestException('Invalid stock movement date range');
    }
    return this.inventory.listMovements(
      request.identity.outletId,
      inventoryItemId,
      parsedFrom,
      parsedTo,
    );
  }

  @Post('inventory/packages/:id/open')
  openPackage(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Body() input: OpenInventoryPackageDto,
  ) {
    return this.inventory.openPackage(
      request.identity.outletId,
      request.identity.userId,
      id,
      input,
    );
  }

  @Post('inventory/items/:id/packages')
  receivePackages(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Body() input: ReceiveInventoryPackagesDto,
  ) {
    return this.inventory.receivePackages(
      request.identity.outletId,
      request.identity.userId,
      id,
      input,
    );
  }

  @Post('inventory/packages/:id/discard')
  discardPackage(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Body() input: DiscardInventoryPackageDto,
  ) {
    return this.inventory.discardPackage(
      request.identity.outletId,
      request.identity.userId,
      id,
      input,
    );
  }

  @Post('inventory/items/:id/adjustments')
  adjustStock(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Body() input: StockAdjustmentDto,
  ) {
    return this.inventory.adjustStock(
      request.identity.outletId,
      request.identity.userId,
      id,
      input,
    );
  }

  @Get('suppliers')
  listSuppliers(@Req() request: AuthenticatedRequest) {
    return this.inventory.listSuppliers(request.identity.outletId);
  }

  @Post('suppliers')
  createSupplier(
    @Req() request: AuthenticatedRequest,
    @Body() input: CreateSupplierDto,
  ) {
    return this.inventory.createSupplier(request.identity.outletId, input);
  }

  @Post('inventory/receipts/manual')
  receiveManualStock(
    @Req() request: AuthenticatedRequest,
    @Body() input: CreateManualStockReceiptDto,
  ) {
    return this.inventory.receiveManualStock(
      request.identity.outletId,
      request.identity.userId,
      input,
    );
  }

  @Post('inventory/receipts')
  receiveGoods(
    @Req() request: AuthenticatedRequest,
    @Body() input: CreateGoodsReceiptDto,
  ) {
    return this.inventory.receiveGoods(
      request.identity.outletId,
      request.identity.userId,
      input,
    );
  }

  @Put('menu/:code/recipe')
  replaceRecipe(
    @Req() request: AuthenticatedRequest,
    @Param('code') code: string,
    @Body() input: ReplaceRecipeDto,
  ) {
    return this.inventory.replaceRecipe(
      request.identity.outletId,
      code,
      input,
      request.identity.role,
    );
  }
}
