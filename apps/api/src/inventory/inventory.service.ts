import {
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { createHash } from 'node:crypto';
import { Prisma } from '../generated/prisma/client.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { syncStockoutAvailability } from '../menu/menu-availability.js';
import { MonthlyStocktakeService } from './monthly-stocktake.service.js';
import {
  CreateGoodsReceiptDto,
  CreateInventoryItemDto,
  CreateManualStockReceiptDto,
  CreateSupplierDto,
  DiscardInventoryPackageDto,
  OpenInventoryPackageDto,
  ReceiveInventoryPackagesDto,
  ItemNutritionDto,
  RecipeLineDto,
  RecipeComponentDto,
  RecipeModifierGroupDto,
  RecipeSizeVariantDto,
  SaveInventoryRecipeDto,
  ReplaceRecipeDto,
  StockAdjustmentDto,
  UpdateInventoryItemDto,
  SaveDiscountPresetDto,
  SaveBrewBaseDto,
  UpdateBrewBaseDto,
} from './inventory.dto.js';

@Injectable()
export class InventoryService {
  private readonly monthlyStocktakes: MonthlyStocktakeService;

  constructor(private readonly prisma: PrismaService) {
    this.monthlyStocktakes = new MonthlyStocktakeService(prisma);
  }

  listMonthlyStocktakes(outletId: string) {
    return this.monthlyStocktakes.list(outletId);
  }

  createMonthlyStocktake(
    outletId: string,
    actorId: string,
    input: import('./monthly-stocktake.dto.js').CreateMonthlyStocktakeDto,
  ) {
    return this.monthlyStocktakes.create(outletId, actorId, input);
  }

  updateMonthlyStocktakeCount(
    outletId: string,
    actorId: string,
    id: string,
    inventoryItemId: string,
    input: import('./monthly-stocktake.dto.js').UpdateMonthlyStocktakeCountDto,
  ) {
    return this.monthlyStocktakes.updateCount(
      outletId,
      actorId,
      id,
      inventoryItemId,
      input,
    );
  }

  approveMonthlyStocktake(outletId: string, actorId: string, id: string) {
    return this.monthlyStocktakes.approve(outletId, actorId, id);
  }

  reopenMonthlyStocktake(
    outletId: string,
    actorId: string,
    id: string,
    input: import('./monthly-stocktake.dto.js').ReopenMonthlyStocktakeDto,
  ) {
    return this.monthlyStocktakes.reopen(outletId, actorId, id, input);
  }

  getMonthlyCogsReport(outletId: string, periodKey: string) {
    return this.monthlyStocktakes.report(outletId, periodKey);
  }

  async listDiscountPresets(outletId: string) {
    const presets = await this.prisma.discountPreset.findMany({
      where: { outletId },
      include: { menuItems: { include: { menuItem: true } } },
      orderBy: [{ isActive: 'desc' }, { startsAt: 'desc' }, { name: 'asc' }],
    });
    return presets.map((preset) => this.toDiscountPresetResponse(preset));
  }

  async createDiscountPreset(outletId: string, input: SaveDiscountPresetDto) {
    const name = input.name.trim();
    const startsAt = new Date(input.startsAt);
    const endsAt = new Date(input.endsAt);
    this.validateDiscountPreset(
      input.type,
      input.value,
      startsAt,
      endsAt,
      name,
    );
    const menuIds = await this.resolveDiscountMenuIds(
      outletId,
      input.menuCodes,
    );
    const preset = await this.prisma.discountPreset.create({
      data: {
        outletId,
        name,
        type: input.type,
        value: input.value,
        startsAt,
        endsAt,
        ...(menuIds.length
          ? {
              menuItems: {
                create: menuIds.map((menuItemId) => ({ menuItemId })),
              },
            }
          : {}),
      },
      include: { menuItems: { include: { menuItem: true } } },
    });
    return this.toDiscountPresetResponse(preset);
  }

  async updateDiscountPreset(
    outletId: string,
    id: string,
    input: SaveDiscountPresetDto,
  ) {
    const current = await this.prisma.discountPreset.findFirst({
      where: { id, outletId },
      include: { menuItems: true },
    });
    if (!current) throw new NotFoundException('Discount preset not found');
    const orderCount = await this.prisma.order.count({
      where: { outletId, discountPresetId: id },
    });
    if (
      orderCount > 0 &&
      (current.type !== input.type ||
        current.value !== input.value ||
        current.startsAt.toISOString() !==
          new Date(input.startsAt).toISOString() ||
        current.endsAt.toISOString() !== new Date(input.endsAt).toISOString() ||
        (input.menuCodes !== undefined &&
          JSON.stringify(
            current.menuItems.map((row) => row.menuItemId).sort(),
          ) !==
            JSON.stringify(
              (
                await this.resolveDiscountMenuIds(outletId, input.menuCodes)
              ).sort(),
            )))
    ) {
      throw new ConflictException(
        'Used discount preset terms are immutable; create a new preset',
      );
    }
    const name = input.name.trim();
    const startsAt = new Date(input.startsAt);
    const endsAt = new Date(input.endsAt);
    this.validateDiscountPreset(
      input.type,
      input.value,
      startsAt,
      endsAt,
      name,
    );
    const menuIds = await this.resolveDiscountMenuIds(
      outletId,
      input.menuCodes,
    );
    const preset = await this.prisma.$transaction(async (tx) => {
      if (input.menuCodes !== undefined) {
        await tx.discountPresetMenu.deleteMany({
          where: { outletId, discountPresetId: id },
        });
        if (menuIds.length) {
          await tx.discountPresetMenu.createMany({
            data: menuIds.map((menuItemId) => ({
              outletId,
              discountPresetId: id,
              menuItemId,
            })),
          });
        }
      }
      return tx.discountPreset.update({
        where: { id },
        data: {
          name,
          type: input.type,
          value: input.value,
          startsAt,
          endsAt,
          ...(input.isActive !== undefined ? { isActive: input.isActive } : {}),
        },
        include: { menuItems: { include: { menuItem: true } } },
      });
    });
    return this.toDiscountPresetResponse(preset);
  }

  async archiveDiscountPreset(outletId: string, id: string) {
    const updated = await this.prisma.discountPreset.updateMany({
      where: { id, outletId, isActive: true },
      data: { isActive: false },
    });
    if (!updated.count) {
      throw new NotFoundException('Active discount preset not found');
    }
    const preset = await this.prisma.discountPreset.findFirstOrThrow({
      where: { id, outletId },
      include: { menuItems: { include: { menuItem: true } } },
    });
    return this.toDiscountPresetResponse(preset);
  }

  private async resolveDiscountMenuIds(outletId: string, menuCodes?: string[]) {
    if (menuCodes === undefined || menuCodes.length === 0) return [];
    const codes = menuCodes.map((code) => code.trim());
    if (codes.some((code) => !code) || new Set(codes).size !== codes.length) {
      throw new ConflictException('Menu codes must be unique and non-empty');
    }
    const rows = await this.prisma.menuItem.findMany({
      where: { outletId, code: { in: codes }, status: 'ACTIVE' },
      select: { id: true, code: true },
    });
    if (rows.length !== codes.length) {
      throw new ConflictException(
        'One or more selected menus are unavailable for this outlet',
      );
    }
    return rows.map((row) => row.id);
  }

  private toDiscountPresetResponse<
    T extends {
      menuItems: Array<{ menuItem: { code: string; name: string } }>;
    },
  >(preset: T) {
    const { menuItems, ...data } = preset;
    const items = menuItems.map(({ menuItem }) => menuItem);
    return {
      ...data,
      menuCodes: items.map((item) => item.code).sort(),
      menuNames: items.map((item) => item.name),
    };
  }

  private validateDiscountPreset(
    type: 'PERCENT' | 'FIXED_AMOUNT',
    value: number,
    startsAt: Date,
    endsAt: Date,
    name: string,
  ) {
    if (!name || name.length > 120) {
      throw new ConflictException('Discount name is required');
    }
    if (
      !Number.isInteger(value) ||
      value < (type === 'PERCENT' ? 1 : 0) ||
      value > (type === 'PERCENT' ? 100 : 2147483647)
    ) {
      throw new ConflictException(
        'Discount value is outside the allowed range',
      );
    }
    if (
      !Number.isFinite(startsAt.getTime()) ||
      !Number.isFinite(endsAt.getTime()) ||
      startsAt >= endsAt
    ) {
      throw new ConflictException(
        'Discount end time must be after its start time',
      );
    }
  }

  async listItems(outletId: string) {
    const items = await this.prisma.inventoryItem.findMany({
      where: { outletId },
      include: {
        packageLots: {
          orderBy: [{ supplierExpiresAt: 'asc' }, { receivedAt: 'asc' }],
        },
        openedPackages: {
          where: { status: 'OPEN' },
          orderBy: [{ useByAt: 'asc' }],
        },
        beanProfile: true,
      },
      orderBy: [{ isActive: 'desc' }, { name: 'asc' }],
    });
    return items.map((item) => ({
      ...item,
      availableQuantity: item.onHand.sub(item.reservedQuantity),
    }));
  }

  async createItem(
    outletId: string,
    actorUserId: string,
    input: CreateInventoryItemDto,
  ) {
    const initialStock = input.initialStock ?? 0;
    const initialPackageCount = input.initialPackageCount ?? 0;
    const packageQuantity = new Prisma.Decimal(input.packageQuantity ?? 0);
    const openingQuantity = new Prisma.Decimal(initialStock).add(
      packageQuantity.mul(initialPackageCount),
    );
    const hasPackageCost = input.initialPackageCost !== undefined;
    const hasUnitCost = input.initialUnitCost !== undefined;
    if (hasPackageCost && hasUnitCost) {
      throw new ConflictException(
        'Provide either package cost or base-unit cost, not both',
      );
    }
    const initialUnitCost = hasPackageCost
      ? input.packageQuantity == null || packageQuantity.isZero()
        ? null
        : new Prisma.Decimal(input.initialPackageCost!).div(packageQuantity)
      : hasUnitCost
        ? new Prisma.Decimal(input.initialUnitCost!)
        : null;

    if (initialStock < 0) {
      throw new ConflictException('Initial stock cannot be negative');
    }
    if (input.initialUnitCost !== undefined && input.initialUnitCost < 0) {
      throw new ConflictException('Initial unit cost cannot be negative');
    }
    if (
      input.initialPackageCost !== undefined &&
      input.initialPackageCost < 0
    ) {
      throw new ConflictException('Initial package cost cannot be negative');
    }
    if (
      input.initialPackageCost !== undefined &&
      input.packageQuantity == null
    ) {
      throw new ConflictException(
        'Package quantity is required to calculate package purchase cost',
      );
    }
    if (!input.name.trim() || !input.category.trim()) {
      throw new ConflictException('Inventory name and category are required');
    }
    const type = input.type ?? 'UNCATEGORIZED';
    if (type === 'PACKAGING' && input.openedShelfLifeDays != null) {
      throw new ConflictException(
        'Packaging items cannot use opened shelf-life tracking',
      );
    }
    if ((input.packageLabel == null) !== (input.packageQuantity == null)) {
      throw new ConflictException(
        'Package label and quantity must be configured together',
      );
    }
    if (input.packageLabel != null && !input.packageLabel.trim()) {
      throw new ConflictException('Package label cannot be empty');
    }
    if (
      input.baseUnit === 'EACH' &&
      input.packageQuantity !== undefined &&
      !Number.isInteger(input.packageQuantity)
    ) {
      throw new ConflictException(
        'Countable package quantity must be an integer',
      );
    }
    if ((input.openedShelfLifeDays ?? null) != null && initialStock > 0) {
      throw new ConflictException(
        'Shelf-life tracking cannot be combined with loose opening stock',
      );
    }
    if (initialPackageCount > 0 && input.packageQuantity == null) {
      throw new ConflictException(
        'Package quantity is required when entering opening package stock',
      );
    }
    if (
      (input.openedShelfLifeDays ?? null) != null &&
      input.packageQuantity == null
    ) {
      throw new ConflictException(
        'Package quantity is required for shelf-life tracking',
      );
    }
    if (openingQuantity.gt(100000000)) {
      throw new ConflictException(
        'Total opening stock cannot exceed 100000000',
      );
    }
    if (openingQuantity.gt(0) && initialUnitCost == null) {
      throw new ConflictException(
        'Initial stock requires a purchase cost per package or base unit',
      );
    }
    if (openingQuantity.gt(0) && initialUnitCost!.lte(0)) {
      throw new ConflictException(
        'Opening stock purchase cost must be greater than zero',
      );
    }
    if (
      openingQuantity.isZero() &&
      ((hasUnitCost && input.initialUnitCost !== 0) ||
        (hasPackageCost && input.initialPackageCost !== 0))
    ) {
      throw new ConflictException(
        'Initial purchase cost requires a positive opening stock',
      );
    }
    if (input.baseUnit === 'EACH' && !Number.isInteger(initialStock)) {
      throw new ConflictException(
        'Countable inventory quantity must be an integer',
      );
    }
    try {
      return await this.prisma.$transaction(async (tx) => {
        const item = await tx.inventoryItem.create({
          data: {
            outletId,
            code: (input.code?.trim() || this.inventoryCode(input.name)).slice(
              0,
              80,
            ),
            name: input.name.trim(),
            type,
            baseUnit: input.baseUnit,
            packageLabel: input.packageLabel?.trim() ?? null,
            packageQuantity: input.packageQuantity ?? null,
            openedShelfLifeDays: input.openedShelfLifeDays ?? null,
            onHand: 0,
            reorderLevel: input.reorderLevel ?? 0,
            averageUnitCost: 0,
            category: input.category.trim(),
            beanSpecies: input.beanSpecies ?? null,
            roastLevel: input.roastLevel ?? null,
            process: input.process?.trim() || null,
            nutrition:
              this.sanitizeNutrition(input.nutrition) ?? Prisma.JsonNull,
            nutritionSource: input.nutritionSource ?? null,
            nutritionVerifiedAt:
              input.nutritionSource === undefined ? null : new Date(),
          },
        });
        if (this.hasBeanProfileInput(input)) {
          await tx.beanProfile.create({
            data: {
              outletId,
              inventoryItemId: item.id,
              ...this.beanProfileData(input),
            },
          });
        }
        if (openingQuantity.isZero()) return item;

        const quantity = openingQuantity;
        if (initialUnitCost == null || initialUnitCost.lte(0)) {
          throw new ConflictException(
            'Initial stock requires a purchase cost greater than zero',
          );
        }
        const hasOpeningPackages =
          input.packageQuantity != null && initialPackageCount > 0;
        if (hasPackageCost && initialStock > 0 && !hasOpeningPackages) {
          throw new ConflictException(
            'A package cost cannot value loose opening stock without opening packages',
          );
        }
        const packageStockQuantity = packageQuantity.mul(initialPackageCount);
        const looseStockQuantity = new Prisma.Decimal(initialStock);
        const packageStockCost = hasPackageCost
          ? new Prisma.Decimal(input.initialPackageCost!).mul(
              initialPackageCount,
            )
          : packageStockQuantity.mul(initialUnitCost);
        const looseStockCost = looseStockQuantity.mul(initialUnitCost);
        const totalCost = hasOpeningPackages
          ? packageStockCost.add(looseStockCost)
          : quantity.mul(initialUnitCost);
        if (totalCost.gt('999999999999.99')) {
          throw new ConflictException(
            'Opening stock purchase value exceeds the storage limit',
          );
        }
        const unitCost = totalCost
          .div(quantity)
          .toDecimalPlaces(2, Prisma.Decimal.ROUND_HALF_UP);
        const updatedItem = await tx.inventoryItem.update({
          where: { id: item.id },
          data: { onHand: quantity, averageUnitCost: unitCost },
        });
        await tx.stockMovement.create({
          data: {
            outletId,
            inventoryItemId: item.id,
            kind: 'RECEIPT',
            quantityDelta: quantity,
            unitCostSnapshot: unitCost,
            valueDelta: totalCost,
            idempotencyKey: `opening-stock:${item.id}`,
            reason: 'Stok awal',
            createdById: actorUserId,
          },
        });
        if (initialPackageCount > 0 && input.openedShelfLifeDays != null) {
          await tx.inventoryPackageLot.create({
            data: {
              outletId,
              inventoryItemId: item.id,
              packageQuantity,
              sealedCount: initialPackageCount,
              idempotencyKey: `opening-package:${item.id}`,
              requestHash: this.hash({
                packageCount: initialPackageCount,
                packageQuantity: input.packageQuantity,
              }),
            },
          });
        }
        return updatedItem;
      });
    } catch (error) {
      if (this.isUniqueConflict(error)) {
        throw new ConflictException('Inventory item code already exists');
      }
      throw error;
    }
  }

  async updateItem(
    outletId: string,
    id: string,
    input: UpdateInventoryItemDto,
  ) {
    const current = await this.prisma.inventoryItem.findFirst({
      where: { id, outletId },
    });
    if (!current) throw new NotFoundException('Inventory item not found');
    if (input.name !== undefined && !input.name.trim()) {
      throw new ConflictException('Inventory name is required');
    }
    if (input.category !== undefined && !input.category.trim()) {
      throw new ConflictException('Inventory category is required');
    }
    if (
      input.type === 'PACKAGING' &&
      current.type !== 'PACKAGING' &&
      (current.openedShelfLifeDays != null || input.openedShelfLifeDays != null)
    ) {
      throw new ConflictException(
        'Resolve existing shelf-life tracking explicitly before classifying this item as packaging',
      );
    }
    if (input.packageLabel !== undefined && !input.packageLabel.trim()) {
      throw new ConflictException('Package label cannot be empty');
    }
    if (input.clearNutrition === true && input.nutrition !== undefined) {
      throw new ConflictException(
        'Choose replacement nutrition data or clear it, not both',
      );
    }
    if (
      input.isActive === true &&
      !current.isActive &&
      (!current.onHand.isZero() || current.reservedQuantity.gt(0))
    ) {
      throw new ConflictException(
        'Clear current stock and reservations before reactivating this item',
      );
    }
    if (input.isActive === false && current.isActive) {
      throw new ConflictException(
        'Use the deactivate endpoint to archive an inventory item safely',
      );
    }

    const packageLabel =
      input.packageLabel === undefined
        ? current.packageLabel
        : input.packageLabel?.trim() || null;
    const packageQuantity =
      input.packageQuantity === undefined
        ? current.packageQuantity
        : input.packageQuantity;
    if ((packageLabel == null) !== (packageQuantity == null)) {
      throw new ConflictException(
        'Package label and quantity must be configured together',
      );
    }
    const baseUnit = input.baseUnit ?? current.baseUnit;
    const packageTrackingChanged =
      input.packageQuantity !== undefined ||
      input.packageLabel !== undefined ||
      (input.baseUnit !== undefined && input.baseUnit !== current.baseUnit);
    if (
      current.openedShelfLifeDays != null &&
      packageTrackingChanged &&
      ((await this.prisma.inventoryPackageLot.count({
        where: { outletId, inventoryItemId: id },
      })) > 0 ||
        (await this.prisma.openedInventoryPackage.count({
          where: { outletId, inventoryItemId: id },
        })) > 0)
    ) {
      throw new ConflictException(
        'Package size and unit cannot change after package tracking has started',
      );
    }
    if (
      current.openedShelfLifeDays != null &&
      input.openedShelfLifeDays === null &&
      (!current.onHand.isZero() ||
        (await this.prisma.inventoryPackageLot.count({
          where: { outletId, inventoryItemId: id, sealedCount: { gt: 0 } },
        })) > 0 ||
        (await this.prisma.openedInventoryPackage.count({
          where: { outletId, inventoryItemId: id, status: 'OPEN' },
        })) > 0)
    ) {
      throw new ConflictException(
        'Shelf-life tracking cannot be disabled while package stock remains',
      );
    }
    if (
      baseUnit === 'EACH' &&
      packageQuantity !== null &&
      packageQuantity !== undefined &&
      !Number.isInteger(Number(packageQuantity))
    ) {
      throw new ConflictException(
        'Countable package quantity must be an integer',
      );
    }

    const openedShelfLifeDays =
      input.openedShelfLifeDays === undefined
        ? current.openedShelfLifeDays
        : input.openedShelfLifeDays;
    if (input.type === 'PACKAGING' && openedShelfLifeDays != null) {
      throw new ConflictException(
        'Packaging items cannot use opened shelf-life tracking',
      );
    }
    if (openedShelfLifeDays != null && packageQuantity == null) {
      throw new ConflictException(
        'Package quantity is required for shelf-life tracking',
      );
    }
    if (
      input.openedShelfLifeDays != null &&
      current.openedShelfLifeDays == null &&
      !current.onHand.isZero()
    ) {
      throw new ConflictException(
        'Cannot enable shelf-life tracking while loose legacy stock remains; reduce it to zero first',
      );
    }
    if (
      input.openedShelfLifeDays != null &&
      current.openedShelfLifeDays == null &&
      (await this.prisma.inventoryPackageLot.count({
        where: { outletId, inventoryItemId: id, sealedCount: { gt: 0 } },
      })) > 0
    ) {
      throw new ConflictException(
        'Cannot enable shelf-life tracking while untracked package stock remains',
      );
    }

    if (
      input.baseUnit !== undefined &&
      input.baseUnit !== current.baseUnit &&
      (!current.onHand.isZero() ||
        (await this.prisma.recipeLine.count({
          where: { outletId, inventoryItemId: id },
        })) > 0)
    ) {
      throw new ConflictException(
        'Base unit cannot change while stock or recipe usage exists',
      );
    }
    if (input.isActive === false) {
      const recipeUsage = await this.prisma.recipeLine.count({
        where: { outletId, inventoryItemId: id },
      });
      if (recipeUsage > 0) {
        throw new ConflictException(
          'Remove this item from menu recipes before deactivating it',
        );
      }
      if (!current.onHand.isZero()) {
        throw new ConflictException(
          'Stock must be zero before deactivating this item',
        );
      }
    }
    const updated = await this.prisma.inventoryItem.update({
      where: { id },
      data: {
        ...(input.name !== undefined ? { name: input.name.trim() } : {}),
        ...(input.type !== undefined ? { type: input.type } : {}),
        ...(input.type !== undefined ? { type: input.type } : {}),
        ...(input.baseUnit !== undefined ? { baseUnit: input.baseUnit } : {}),
        ...(input.packageLabel !== undefined ||
        input.packageQuantity !== undefined
          ? { packageLabel, packageQuantity }
          : {}),
        ...(input.openedShelfLifeDays !== undefined
          ? { openedShelfLifeDays: input.openedShelfLifeDays }
          : {}),
        ...(input.reorderLevel !== undefined
          ? { reorderLevel: input.reorderLevel }
          : {}),
        ...(input.isActive !== undefined ? { isActive: input.isActive } : {}),
        ...(input.category !== undefined
          ? { category: input.category.trim() || null }
          : {}),
        ...(input.beanSpecies !== undefined
          ? { beanSpecies: input.beanSpecies }
          : {}),
        ...(input.roastLevel !== undefined
          ? { roastLevel: input.roastLevel }
          : {}),
        ...(input.process !== undefined
          ? { process: input.process?.trim() || null }
          : {}),
        ...(input.clearNutrition === true || input.nutrition !== undefined
          ? {
              nutrition:
                input.clearNutrition === true
                  ? Prisma.JsonNull
                  : (this.sanitizeNutrition(input.nutrition) ??
                    Prisma.JsonNull),
            }
          : {}),
        ...(input.nutritionSource !== undefined && input.clearNutrition !== true
          ? {
              nutritionSource: input.nutritionSource,
              nutritionVerifiedAt: new Date(),
            }
          : {}),
        ...(input.clearNutrition === true
          ? { nutritionSource: null, nutritionVerifiedAt: null }
          : {}),
      },
    });
    if (this.hasBeanProfileInput(input)) {
      await this.prisma.beanProfile.upsert({
        where: { inventoryItemId: id },
        create: {
          outletId,
          inventoryItemId: id,
          ...this.beanProfileData(input),
        },
        update: this.beanProfileData(input),
      });
    }
    return updated;
  }

  async deactivateItem(outletId: string, id: string) {
    const current = await this.prisma.inventoryItem.findFirst({
      where: { id, outletId },
    });
    if (!current) throw new NotFoundException('Inventory item not found');
    if (!current.isActive) return current;
    if (!current.onHand.isZero() || current.reservedQuantity.gt(0)) {
      throw new ConflictException(
        'Stock and reservations must be zero before archiving this item',
      );
    }
    return this.withSerializableRetry(() =>
      this.prisma.$transaction(
        async (tx) => {
          const recipeUsage = await tx.recipeLine.count({
            where: { outletId, inventoryItemId: id },
          });
          if (recipeUsage > 0) {
            throw new ConflictException(
              'Remove this item from menu recipes before archiving it',
            );
          }
          const openPackages = await tx.openedInventoryPackage.count({
            where: { outletId, inventoryItemId: id, status: 'OPEN' },
          });
          if (openPackages > 0) {
            throw new ConflictException(
              'Close or discard opened packages before archiving this item',
            );
          }
          const activeLots = await tx.inventoryPackageLot.findMany({
            where: { outletId, inventoryItemId: id, sealedCount: { gt: 0 } },
            select: { id: true, sealedCount: true },
          });
          if (activeLots.length > 0) {
            throw new ConflictException(
              'Discard remaining sealed packages before archiving this item',
            );
          }
          const updated = await tx.inventoryItem.updateMany({
            where: {
              id,
              outletId,
              isActive: true,
              onHand: 0,
              reservedQuantity: 0,
            },
            data: { isActive: false },
          });
          if (updated.count !== 1) {
            throw new ConflictException(
              'Inventory item changed while being archived; refresh and try again',
            );
          }
          return tx.inventoryItem.findFirstOrThrow({ where: { id, outletId } });
        },
        { isolationLevel: 'Serializable' },
      ),
    );
  }

  async openPackage(
    outletId: string,
    actorUserId: string,
    lotId: string,
    input: OpenInventoryPackageDto,
  ) {
    const key = `open:${input.idempotencyKey}`;
    const existing = await this.prisma.openedInventoryPackage.findUnique({
      where: { outletId_idempotencyKey: { outletId, idempotencyKey: key } },
    });
    if (existing) {
      if (existing.lotId !== lotId)
        throw new ConflictException(
          'Idempotency key was already used for another package',
        );
      return existing;
    }
    try {
      return await this.withSerializableRetry(() =>
        this.prisma.$transaction(
          async (tx) => {
            const lot = await tx.inventoryPackageLot.findFirst({
              where: { id: lotId, outletId },
              include: { inventoryItem: true },
            });
            if (!lot) throw new NotFoundException('Package lot not found');
            if (lot.sealedCount < 1)
              throw new ConflictException('No sealed packages remain');
            if (
              lot.supplierExpiresAt &&
              lot.supplierExpiresAt < this.endOfExpiryDate(new Date())
            ) {
              throw new ConflictException(
                'Expired sealed packages must be discarded, not opened',
              );
            }
            const item = lot.inventoryItem;
            if (item.openedShelfLifeDays == null)
              throw new ConflictException(
                'Shelf-life tracking is not configured',
              );
            const quantity = lot.packageQuantity;
            const changed = await tx.inventoryPackageLot.updateMany({
              where: { id: lot.id, outletId, sealedCount: { gte: 1 } },
              data: { sealedCount: { decrement: 1 } },
            });
            if (changed.count !== 1)
              throw new ConflictException('No sealed packages remain');
            const openedAt = new Date();
            const useByAt = new Date(
              openedAt.getTime() + item.openedShelfLifeDays * 86400000,
            );
            const opened = await tx.openedInventoryPackage.create({
              data: {
                outletId,
                inventoryItemId: item.id,
                lotId: lot.id,
                originalQuantity: quantity,
                remainingQuantity: quantity,
                openedById: actorUserId,
                idempotencyKey: key,
                openedAt,
                useByAt,
              },
            });
            const totalOpen = await tx.openedInventoryPackage.aggregate({
              where: {
                outletId,
                inventoryItemId: item.id,
                status: 'OPEN',
                useByAt: { gt: openedAt },
              },
              _sum: { remainingQuantity: true },
            });
            const alreadyOpen =
              totalOpen._sum.remainingQuantity ?? new Prisma.Decimal(0);
            if (alreadyOpen.gt(item.onHand)) {
              throw new ConflictException(
                'Package stock total is inconsistent with item stock',
              );
            }
            return opened;
          },
          { isolationLevel: 'Serializable' },
        ),
      );
    } catch (error) {
      if (this.isUniqueConflict(error)) {
        const raced = await this.prisma.openedInventoryPackage.findUnique({
          where: { outletId_idempotencyKey: { outletId, idempotencyKey: key } },
        });
        if (raced?.lotId === lotId) return raced;
        if (raced) {
          throw new ConflictException(
            'Idempotency key was already used for another package',
          );
        }
      }
      throw error;
    }
  }

  async receivePackages(
    outletId: string,
    actorUserId: string,
    inventoryItemId: string,
    input: ReceiveInventoryPackagesDto,
  ) {
    if ((input.unitCost === undefined) === (input.packageCost === undefined)) {
      throw new ConflictException(
        'Provide exactly one of package purchase cost or base-unit cost',
      );
    }
    const requestHash = this.hash({
      inventoryItemId,
      packageCount: input.packageCount,
      unitCost: input.unitCost,
      packageCost: input.packageCost,
      supplierExpiresAt: input.supplierExpiresAt
        ? this.endOfExpiryDate(new Date(input.supplierExpiresAt)).toISOString()
        : null,
      reference: input.reference?.trim() || null,
    });
    const existing = await this.prisma.inventoryPackageLot.findUnique({
      where: {
        outletId_idempotencyKey: {
          outletId,
          idempotencyKey: input.idempotencyKey,
        },
      },
    });
    if (existing) {
      if (existing.requestHash !== requestHash) {
        throw new ConflictException(
          'Idempotency key was already used for another package receipt',
        );
      }
      return existing;
    }

    try {
      return await this.withSerializableRetry(() =>
        this.prisma.$transaction(
          async (tx) => {
            const item = await tx.inventoryItem.findFirst({
              where: { id: inventoryItemId, outletId, isActive: true },
            });
            if (!item) throw new NotFoundException('Inventory item not found');
            if (
              item.openedShelfLifeDays == null ||
              item.packageQuantity == null
            ) {
              throw new ConflictException(
                'Configure package size and opened shelf life before receiving sealed packages',
              );
            }
            const quantity = item.packageQuantity.mul(input.packageCount);
            if (item.baseUnit === 'EACH' && !quantity.isInteger()) {
              throw new ConflictException(
                'Countable inventory quantity must be an integer',
              );
            }
            const unitCost =
              input.packageCost !== undefined
                ? new Prisma.Decimal(input.packageCost).div(
                    item.packageQuantity,
                  )
                : new Prisma.Decimal(input.unitCost!);
            const packageTotalCost =
              input.packageCost !== undefined
                ? new Prisma.Decimal(input.packageCost).mul(input.packageCount)
                : quantity.mul(unitCost);
            if (
              unitCost.gt('999999999999.99') ||
              packageTotalCost.gt('999999999999.99')
            ) {
              throw new ConflictException(
                'Package purchase value exceeds the storage limit',
              );
            }
            const nextQuantity = item.onHand.add(quantity);
            const nextUnitCost = item.onHand.isZero()
              ? unitCost
              : item.onHand
                  .mul(item.averageUnitCost)
                  .add(quantity.mul(unitCost))
                  .div(nextQuantity)
                  .toDecimalPlaces(2, Prisma.Decimal.ROUND_HALF_UP);
            const lot = await tx.inventoryPackageLot.create({
              data: {
                outletId,
                inventoryItemId,
                packageQuantity: item.packageQuantity,
                sealedCount: input.packageCount,
                idempotencyKey: input.idempotencyKey,
                requestHash,
                supplierExpiresAt: input.supplierExpiresAt
                  ? this.endOfExpiryDate(new Date(input.supplierExpiresAt))
                  : null,
              },
            });
            const itemUpdated = await tx.inventoryItem.updateMany({
              where: { id: item.id, outletId, onHand: item.onHand },
              data: { onHand: nextQuantity, averageUnitCost: nextUnitCost },
            });
            if (itemUpdated.count !== 1) {
              throw new ConflictException(
                'Inventory changed while receiving packages; retry the receipt',
              );
            }
            await tx.stockMovement.create({
              data: {
                outletId,
                inventoryItemId,
                kind: 'RECEIPT',
                quantityDelta: quantity,
                unitCostSnapshot: unitCost,
                valueDelta: packageTotalCost,
                idempotencyKey: `package-receipt:${input.idempotencyKey}`,
                requestHash,
                reason: input.reference?.trim() || 'Sealed package receipt',
                createdById: actorUserId,
              },
            });
            await syncStockoutAvailability(tx, outletId, actorUserId);
            return lot;
          },
          { isolationLevel: 'Serializable' },
        ),
      );
    } catch (error) {
      if (this.isUniqueConflict(error)) {
        const raced = await this.prisma.inventoryPackageLot.findUnique({
          where: {
            outletId_idempotencyKey: {
              outletId,
              idempotencyKey: input.idempotencyKey,
            },
          },
        });
        if (raced) {
          if (raced.requestHash !== requestHash) {
            throw new ConflictException(
              'Idempotency key was already used for another package receipt',
            );
          }
          return raced;
        }
      }
      throw error;
    }
  }

  async discardPackage(
    outletId: string,
    actorUserId: string,
    packageId: string,
    input: DiscardInventoryPackageDto,
  ) {
    const requestHash = this.hash({
      packageId,
      packageCount: input.packageCount ?? null,
      reason: input.reason.trim(),
    });
    const key = `waste:${input.idempotencyKey}`;
    const prior = await this.prisma.stockMovement.findUnique({
      where: { outletId_idempotencyKey: { outletId, idempotencyKey: key } },
    });
    if (prior) {
      if (prior.requestHash !== requestHash)
        throw new ConflictException(
          'Idempotency key was already used for another discard',
        );
      return prior;
    }
    try {
      return await this.withSerializableRetry(() =>
        this.prisma.$transaction(
          async (tx) => {
            const opened = await tx.openedInventoryPackage.findFirst({
              where: { id: packageId, outletId, status: 'OPEN' },
              include: { inventoryItem: true },
            });
            if (opened) {
              if (opened.remainingQuantity.isZero())
                throw new ConflictException('Package is already empty');
              const now = new Date();
              const expired = opened.useByAt <= now;
              await tx.openedInventoryPackage.update({
                where: { id: opened.id },
                data: {
                  remainingQuantity: 0,
                  status: expired ? 'EXPIRED' : 'DISCARDED',
                  discardedAt: now,
                  discardReason: input.reason.trim(),
                },
              });
              const stockChanged = await tx.$executeRaw`
                UPDATE "inventory_items"
                SET "on_hand" = "on_hand" - ${opened.remainingQuantity},
                    "updated_at" = CURRENT_TIMESTAMP
                WHERE "id" = ${opened.inventoryItemId}::uuid
                  AND "outlet_id" = ${outletId}::uuid
                  AND "on_hand" >= ${opened.remainingQuantity}
                  AND "on_hand" - ${opened.remainingQuantity} >= "reserved_quantity"
              `;
              if (stockChanged !== 1) {
                throw new ConflictException(
                  'Stock package total is inconsistent',
                );
              }
              const movement = await tx.stockMovement.create({
                data: {
                  outletId,
                  inventoryItemId: opened.inventoryItemId,
                  kind: 'WASTE',
                  quantityDelta: opened.remainingQuantity.negated(),
                  unitCostSnapshot: opened.inventoryItem.averageUnitCost,
                  valueDelta: opened.remainingQuantity
                    .mul(opened.inventoryItem.averageUnitCost)
                    .negated(),
                  idempotencyKey: key,
                  requestHash,
                  reason: input.reason.trim(),
                  createdById: actorUserId,
                },
              });
              await syncStockoutAvailability(tx, outletId, actorUserId);
              return movement;
            }
            const lot = await tx.inventoryPackageLot.findFirst({
              where: { id: packageId, outletId },
              include: { inventoryItem: true },
            });
            if (!lot) throw new NotFoundException('Package lot not found');
            const count = input.packageCount ?? lot.sealedCount;
            if (
              !Number.isInteger(count) ||
              count < 1 ||
              count > lot.sealedCount
            ) {
              throw new ConflictException(
                'Discard package count exceeds sealed stock',
              );
            }
            const quantity = lot.packageQuantity.mul(count);
            await tx.inventoryPackageLot.update({
              where: { id: lot.id },
              data: { sealedCount: { decrement: count } },
            });
            const changed = await tx.$executeRaw`
              UPDATE "inventory_items"
              SET "on_hand" = "on_hand" - ${quantity},
                  "updated_at" = CURRENT_TIMESTAMP
              WHERE "id" = ${lot.inventoryItemId}::uuid
                AND "outlet_id" = ${outletId}::uuid
                AND "on_hand" >= ${quantity}
                AND "on_hand" - ${quantity} >= "reserved_quantity"
            `;
            if (changed !== 1)
              throw new ConflictException(
                'Stock package total is inconsistent',
              );
            const movement = await tx.stockMovement.create({
              data: {
                outletId,
                inventoryItemId: lot.inventoryItemId,
                kind: 'WASTE',
                quantityDelta: quantity.negated(),
                unitCostSnapshot: lot.inventoryItem.averageUnitCost,
                valueDelta: quantity
                  .mul(lot.inventoryItem.averageUnitCost)
                  .negated(),
                idempotencyKey: key,
                requestHash,
                reason: input.reason.trim(),
                createdById: actorUserId,
              },
            });
            await syncStockoutAvailability(tx, outletId, actorUserId);
            return movement;
          },
          { isolationLevel: 'Serializable' },
        ),
      );
    } catch (error) {
      if (this.isUniqueConflict(error)) {
        const raced = await this.prisma.stockMovement.findUnique({
          where: { outletId_idempotencyKey: { outletId, idempotencyKey: key } },
        });
        if (raced?.requestHash === requestHash) return raced;
        if (raced) {
          throw new ConflictException(
            'Idempotency key was already used for another discard',
          );
        }
      }
      throw error;
    }
  }

  async deleteItem(outletId: string, id: string) {
    return this.withSerializableRetry(() =>
      this.prisma.$transaction(
        async (tx) => {
          const item = await tx.inventoryItem.findFirst({
            where: { id, outletId },
          });
          if (!item) throw new NotFoundException('Inventory item not found');

          const [recipeUsage, modifierOptionUsage] = await Promise.all([
            tx.recipeLine.count({ where: { outletId, inventoryItemId: id } }),
            tx.modifierOption.count({
              where: { outletId, inventoryItemId: id },
            }),
          ]);
          if (recipeUsage > 0 || modifierOptionUsage > 0) {
            throw new ConflictException(
              'Bahan belum dapat dihapus: masih dipakai di resep atau modifier. Lepaskan dari semua resep dan modifier terlebih dahulu.',
            );
          }
          if (!item.onHand.isZero()) {
            throw new ConflictException(
              'Bahan belum dapat dihapus: stok masih tersisa. Habiskan atau buang stok terlebih dahulu.',
            );
          }
          const openPackages = await tx.openedInventoryPackage.count({
            where: { outletId, inventoryItemId: id, status: 'OPEN' },
          });
          if (openPackages > 0) {
            throw new ConflictException(
              'Bahan belum dapat dihapus: masih memiliki paket terbuka. Tutup atau buang paket terlebih dahulu.',
            );
          }
          const activeLots = await tx.inventoryPackageLot.count({
            where: { outletId, inventoryItemId: id, sealedCount: { gt: 0 } },
          });
          if (activeLots > 0) {
            throw new ConflictException(
              'Bahan belum dapat dihapus: masih memiliki paket tersegel. Habiskan atau buang paket terlebih dahulu.',
            );
          }

          const [
            receiptHistory,
            movementHistory,
            packageHistory,
            openedHistory,
          ] = await Promise.all([
            tx.goodsReceiptLine.count({
              where: { outletId, inventoryItemId: id },
            }),
            tx.stockMovement.count({
              where: { outletId, inventoryItemId: id },
            }),
            tx.inventoryPackageLot.count({
              where: { outletId, inventoryItemId: id },
            }),
            tx.openedInventoryPackage.count({
              where: { outletId, inventoryItemId: id },
            }),
          ]);
          const history = [
            receiptHistory > 0 ? 'riwayat penerimaan' : null,
            movementHistory > 0 ? 'riwayat mutasi stok' : null,
            packageHistory + openedHistory > 0 ? 'riwayat paket' : null,
          ].filter((reason): reason is string => reason !== null);
          if (history.length > 0) {
            if (item.isActive) {
              const archived = await tx.inventoryItem.updateMany({
                where: { id, outletId, isActive: true, onHand: 0 },
                data: { isActive: false },
              });
              if (archived.count !== 1)
                throw new ConflictException(
                  'Bahan berubah saat diarsipkan; muat ulang lalu coba lagi.',
                );
            }
            return {
              deleted: false,
              archived: true,
              message: `Bahan diarsipkan dan dipertahankan karena memiliki ${history.join(', ')}.`,
            };
          }

          const deleted = await tx.inventoryItem.deleteMany({
            where: { id, outletId, onHand: 0 },
          });
          if (deleted.count !== 1)
            throw new ConflictException(
              'Bahan berubah saat dihapus; muat ulang lalu coba lagi.',
            );
          return {
            deleted: true,
            archived: false,
            message: 'Bahan berhasil dihapus.',
          };
        },
        { isolationLevel: 'Serializable' },
      ),
    );
  }

  async listBrewBases(outletId: string) {
    const bases = await this.prisma.brewBase.findMany({
      where: { outletId, isActive: true },
      orderBy: [{ name: 'asc' }, { id: 'asc' }],
    });
    return bases.map((base) => this.serializeBrewBase(base));
  }

  async createBrewBase(outletId: string, input: SaveBrewBaseDto) {
    await this.assertBeanItem(outletId, input.inventoryItemId);
    const duplicate = await this.prisma.brewBase.findFirst({
      where: { outletId, name: input.name },
      select: { id: true },
    });
    if (duplicate) {
      throw new ConflictException('Nama base seduh sudah dipakai.');
    }
    const created = await this.prisma.brewBase.create({
      data: {
        outletId,
        name: input.name,
        inventoryItemId: input.inventoryItemId,
        doseGram: new Prisma.Decimal(input.doseGram),
        yieldMl: new Prisma.Decimal(input.yieldMl),
        method: input.method ?? 'NORMALE',
      },
    });
    return this.serializeBrewBase(created);
  }

  async updateBrewBase(outletId: string, id: string, input: UpdateBrewBaseDto) {
    const existing = await this.prisma.brewBase.findFirst({
      where: { id, outletId },
      select: { id: true, name: true },
    });
    if (!existing) {
      throw new NotFoundException('Base seduh tidak ditemukan.');
    }
    if (input.inventoryItemId !== undefined) {
      await this.assertBeanItem(outletId, input.inventoryItemId);
    }
    if (input.name !== undefined && input.name !== existing.name) {
      const duplicate = await this.prisma.brewBase.findFirst({
        where: { outletId, name: input.name, id: { not: id } },
        select: { id: true },
      });
      if (duplicate) {
        throw new ConflictException('Nama base seduh sudah dipakai.');
      }
    }
    const updated = await this.prisma.brewBase.update({
      where: { id },
      data: {
        ...(input.name !== undefined ? { name: input.name } : {}),
        ...(input.inventoryItemId !== undefined
          ? { inventoryItemId: input.inventoryItemId }
          : {}),
        ...(input.doseGram !== undefined
          ? { doseGram: new Prisma.Decimal(input.doseGram) }
          : {}),
        ...(input.yieldMl !== undefined
          ? { yieldMl: new Prisma.Decimal(input.yieldMl) }
          : {}),
        ...(input.method !== undefined ? { method: input.method } : {}),
        ...(input.isActive !== undefined ? { isActive: input.isActive } : {}),
      },
    });
    return this.serializeBrewBase(updated);
  }

  async deleteBrewBase(outletId: string, id: string) {
    const existing = await this.prisma.brewBase.findFirst({
      where: { id, outletId },
      select: { id: true },
    });
    if (!existing) {
      throw new NotFoundException('Base seduh tidak ditemukan.');
    }
    await this.prisma.$transaction([
      this.prisma.brewBase.update({
        where: { id },
        data: { isActive: false },
      }),
      this.prisma.inventoryRecipe.updateMany({
        where: { outletId, brewBaseId: id },
        data: { brewBaseId: null },
      }),
    ]);
    return { id, isActive: false };
  }

  private async assertBeanItem(outletId: string, inventoryItemId: string) {
    const item = await this.prisma.inventoryItem.findFirst({
      where: { id: inventoryItemId, outletId },
      select: { id: true },
    });
    if (!item) {
      throw new NotFoundException('Bahan biji tidak ditemukan.');
    }
  }

  private serializeBrewBase(base: {
    id: string;
    name: string;
    inventoryItemId: string;
    doseGram: Prisma.Decimal;
    yieldMl: Prisma.Decimal;
    method: string;
    isActive?: boolean;
  }) {
    const dose = Number(base.doseGram);
    const yieldMl = Number(base.yieldMl);
    const ratio = dose > 0 ? yieldMl / dose : null;
    return {
      id: base.id,
      name: base.name,
      inventoryItemId: base.inventoryItemId,
      doseGram: dose,
      yieldMl,
      method: base.method,
      ratio,
      ratioLabel:
        ratio === null ? null : `1:${ratio.toFixed(1).replace('.', ',')}`,
      isActive: base.isActive,
    };
  }

  private async resolveBrewBase(
    tx: Prisma.TransactionClient,
    outletId: string,
    brewBaseId: string | null | undefined,
  ) {
    if (brewBaseId === undefined || brewBaseId === null) return null;
    const base = await tx.brewBase.findFirst({
      where: { id: brewBaseId, outletId, isActive: true },
      select: { id: true, yieldMl: true },
    });
    if (!base) {
      throw new NotFoundException(
        'Base seduh tidak ditemukan atau tidak aktif.',
      );
    }
    return base;
  }

  async listRecipes(outletId: string) {
    const recipes = await this.prisma.inventoryRecipe.findMany({
      where: { outletId },
      orderBy: [{ name: 'asc' }, { id: 'asc' }],
      include: {
        menuItem: {
          include: {
            modifierMappings: {
              where: { isActive: true },
              include: {
                group: true,
                options: {
                  where: { isActive: true },
                  include: {
                    modifier: {
                      include: { inventoryItem: true },
                    },
                  },
                },
              },
            },
          },
        },
        lines: {
          include: { inventoryItem: true, replacesInventoryItem: true },
          orderBy: [{ modifierId: 'asc' }, { inventoryItemId: 'asc' }],
        },
        sizes: {
          where: { isActive: true },
          orderBy: [{ sortOrder: 'asc' }, { id: 'asc' }],
          include: {
            lines: {
              include: {
                inventoryItem: true,
                componentRecipe: {
                  include: { lines: { include: { inventoryItem: true } } },
                },
              },
            },
          },
        },
        components: {
          include: {
            componentRecipe: {
              include: {
                menuItem: true,
                lines: { include: { inventoryItem: true } },
                components: { select: { id: true } },
              },
            },
          },
          orderBy: [{ componentRecipeId: 'asc' }],
        },
      },
    });
    return recipes.map((recipe) => ({
      id: recipe.id,
      name: recipe.name,
      code: recipe.menuItem?.code ?? recipe.id,
      menuCode: recipe.menuItem?.code ?? null,
      menuItemId: recipe.menuItemId,
      menuName: recipe.menuItem?.name ?? null,
      availableSubrecipes: recipes
        .filter(
          (candidate) =>
            candidate.id !== recipe.id && this.isEligibleSubrecipe(candidate),
        )
        .map((candidate) => ({
          id: candidate.id,
          name: candidate.name,
          hpp: this.recipeLineHpp(candidate.lines),
        })),
      category: recipe.menuItem?.category ?? 'Menu',
      ...(recipe.menuItem
        ? {
            price: recipe.menuItem.price,
            targetMarginPercent: recipe.menuItem.targetMarginPercent,
          }
        : {}),
      inventoryTracked: recipe.lines.length > 0 || recipe.components.length > 0,
      isSubrecipe: recipe.menuItem == null,
      targetYieldMl: recipe.targetYieldMl,
      hpp: Math.round(
        this.recipeLineHpp(recipe.lines) +
          recipe.components.reduce((sum, component) => {
            return (
              sum +
              this.recipeLineHpp(component.componentRecipe.lines) *
                Number(component.quantity)
            );
          }, 0),
      ),
      variantCosts: this.recipeVariantCosts(recipe.lines, recipe.components),
      sizeVariants: (recipe.sizes ?? []).map((variant) => ({
        id: variant.id,
        name: variant.name,
        priceAdjustment: variant.priceAdjustment,
        manualHpp: variant.manualHpp,
        servingMl: variant.servingMl,
        sortOrder: variant.sortOrder,
        lines: variant.lines,
        hpp:
          variant.manualHpp ??
          Math.round(
            variant.lines.reduce((sum, line) => {
              if (line.componentRecipe) {
                const subrecipeHpp = this.recipeLineHpp(
                  line.componentRecipe.lines,
                );
                return sum + subrecipeHpp * Number(line.quantity);
              }
              return (
                sum +
                Number(line.quantity) *
                  Number(line.inventoryItem!.averageUnitCost)
              );
            }, 0),
          ),
        hasCompleteCost: variant.lines.every((line) =>
          line.componentRecipe
            ? line.componentRecipe.lines.every(
                (subLine) => Number(subLine.inventoryItem.averageUnitCost) > 0,
              )
            : Number(line.inventoryItem!.averageUnitCost) > 0,
        ),
      })),
      modifierGroups:
        recipe.menuItem?.modifierMappings !== undefined
          ? recipe.menuItem.modifierMappings.map((mapping) => ({
              id: mapping.group.id,
              title: mapping.group.title,
              required: mapping.required,
              minSelections: mapping.minSelections,
              maxSelections: mapping.maxSelections,
              options: mapping.options.map((row) => ({
                id: row.modifier.id,
                name: row.modifier.name,
                priceAdjustment:
                  row.priceAdjustmentOverride ?? row.modifier.priceAdjustment,
                priceAdjustmentOverride: row.priceAdjustmentOverride,
                inventoryItemId: row.modifier.inventoryItemId,
              })),
            }))
          : (recipe.menuItem?.modifierGroups ?? []),
      lines: recipe.lines,
      components: recipe.components.map((component) => ({
        id: component.id,
        recipeId: component.componentRecipeId,
        quantity: component.quantity,
        recipe: {
          id: component.componentRecipe.id,
          name: component.componentRecipe.name,
          menuCode: component.componentRecipe.menuItem?.code ?? null,
          menuName: component.componentRecipe.menuItem?.name ?? null,
          lines: component.componentRecipe.lines,
        },
      })),
    }));
  }

  async createRecipe(
    outletId: string,
    input: SaveInventoryRecipeDto,
    role?: 'OWNER' | 'BARISTA',
  ) {
    if (input.targetMarginPercent !== undefined && role !== 'OWNER') {
      throw new ForbiddenException('Only an Owner can set menu pricing');
    }
    const name = input.name.trim();
    const category = input.category?.trim();
    if (!name) throw new ConflictException('Recipe name is required');
    if (category !== undefined && (!category || category.length > 80)) {
      throw new ConflictException('Menu category must be 1 to 80 characters');
    }
    if (input.menuCode && input.createMenu) {
      throw new ConflictException(
        'Choose an existing menu item or create a new menu, not both',
      );
    }
    if (
      role === 'BARISTA' &&
      !input.menuCode &&
      input.createMenu === undefined
    ) {
      throw new ConflictException(
        'A Barista must link a recipe to an existing menu or create a new menu',
      );
    }
    const shouldCreateMenu =
      role === 'OWNER'
        ? input.createMenu === true ||
          (input.createMenu === undefined && !input.menuCode)
        : role === 'BARISTA' && input.createMenu === true;
    const targetMarginPercent =
      input.targetMarginPercent ?? (shouldCreateMenu ? 60 : undefined);
    const menuItem = input.menuCode
      ? await this.prisma.menuItem.findFirst({
          where: { code: input.menuCode, outletId },
          select: { id: true, modifierGroups: true },
        })
      : null;
    if (input.menuCode && !menuItem) {
      throw new NotFoundException('Menu item not found');
    }
    if (targetMarginPercent !== undefined && !menuItem && !shouldCreateMenu) {
      throw new ConflictException(
        'A menu-linked recipe is required to set margin',
      );
    }
    const lines = input.lines ?? [];
    const components = input.components ?? [];
    this.validateRecipeStructure(lines, components);
    if (lines.length === 0 && components.length === 0) {
      throw new ConflictException(
        'A recipe needs at least one ingredient or subrecipe',
      );
    }
    const modifierOptionIds = await this.validateRecipeModifierGroups(
      outletId,
      input.modifierGroups ?? [],
    );
    const inventoryItems = await this.validateRecipeLines(
      outletId,
      menuItem,
      lines,
      modifierOptionIds,
    );
    const sizeVariants = this.validateSizeVariantNames(
      input.sizeVariants ?? [],
    );
    await this.validateSizeVariantLines(outletId, sizeVariants);

    const componentRecipes = await this.validateRecipeComponents(
      outletId,
      null,
      components,
    );
    if (targetMarginPercent !== undefined) {
      this.assertPositiveRecipeCost(
        lines,
        inventoryItems,
        components,
        componentRecipes,
      );
    }
    try {
      return await this.prisma.$transaction(async (tx) => {
        let linkedMenuItem = menuItem;
        if (shouldCreateMenu) {
          linkedMenuItem = await this.createMenuForRecipe(
            tx,
            outletId,
            name,
            category ?? 'Menu',
            lines,
            inventoryItems,
            targetMarginPercent!,
            components,
            componentRecipes,
          );
        }
        const brewBase = await this.resolveBrewBase(
          tx,
          outletId,
          input.brewBaseId,
        );
        const recipe = await tx.inventoryRecipe.create({
          data: {
            outletId,
            name,
            menuItemId: linkedMenuItem?.id ?? null,
            brewBaseId: brewBase?.id ?? null,
            targetYieldMl:
              input.targetYieldMl == null
                ? (brewBase?.yieldMl ?? null)
                : new Prisma.Decimal(input.targetYieldMl),
          },
        });
        if (linkedMenuItem && input.modifierGroups !== undefined) {
          await this.replaceRecipeModifierMappings(
            tx,
            outletId,
            linkedMenuItem.id,
            input.modifierGroups,
            role === 'OWNER',
          );
        }
        await this.persistRecipeContents(
          tx,
          outletId,
          recipe.id,
          linkedMenuItem?.id ?? null,
          lines,
          components,
        );
        if (linkedMenuItem && sizeVariants.length > 0) {
          await this.persistSizeVariants(
            tx,
            outletId,
            recipe.id,
            linkedMenuItem.id,
            sizeVariants,
          );
        }
        if (linkedMenuItem && !shouldCreateMenu) {
          const hpp = this.expandedRecipeCost(
            lines,
            inventoryItems,
            components,
            componentRecipes,
          );
          await tx.menuItem.update({
            where: { id: linkedMenuItem.id },
            data: {
              ...(category !== undefined ? { category } : {}),
              inventoryTracked: lines.length > 0 || components.length > 0,
              recipeKnown: true,
              recipeUnknownSince: null,
              ...(input.manualHpp !== undefined
                ? { manualHpp: input.manualHpp }
                : {}),
              ...(input.salePrice != null
                ? { price: input.salePrice }
                : targetMarginPercent !== undefined
                  ? this.recipePriceFromHpp(
                      input.manualHpp ?? hpp,
                      targetMarginPercent,
                    )
                  : {}),
            },
          });
        }
        if (linkedMenuItem) {
          if (shouldCreateMenu) {
            await tx.menuItem.update({
              where: { id: linkedMenuItem.id },
              data: { recipeKnown: true, recipeUnknownSince: null },
            });
          }
          const versionedRecipe = await tx.inventoryRecipe.findUniqueOrThrow({
            where: { id: recipe.id },
            include: {
              menuItem: true,
              lines: { include: { inventoryItem: true } },
              components: {
                include: {
                  componentRecipe: {
                    include: { lines: { include: { inventoryItem: true } } },
                  },
                },
              },
            },
          });
          await this.persistRecipeVersion(
            tx,
            outletId,
            linkedMenuItem.id,
            versionedRecipe,
          );
          await syncStockoutAvailability(tx, outletId);
        }
        return tx.inventoryRecipe.findUniqueOrThrow({
          where: { id: recipe.id },
          include: {
            menuItem: true,
            lines: { include: { inventoryItem: true } },
            sizes: {
              orderBy: [{ sortOrder: 'asc' }, { id: 'asc' }],
              include: {
                lines: {
                  include: {
                    inventoryItem: true,
                    componentRecipe: {
                      include: { lines: { include: { inventoryItem: true } } },
                    },
                  },
                },
              },
            },
            components: {
              include: {
                componentRecipe: {
                  include: { lines: { include: { inventoryItem: true } } },
                },
              },
            },
          },
        });
      });
    } catch (error) {
      if (this.isUniqueConflict(error)) {
        throw new ConflictException(
          'A recipe is already linked to this menu item or has duplicate ingredients',
        );
      }
      throw error;
    }
  }

  async deleteRecipe(outletId: string, recipeId: string) {
    return this.withSerializableRetry(() =>
      this.prisma.$transaction(
        async (tx) => {
          const recipe = await tx.inventoryRecipe.findFirst({
            where: { id: recipeId, outletId },
            include: { menuItem: true },
          });
          if (!recipe) throw new NotFoundException('Recipe not found');
          const componentUseCount = await tx.recipeComponent.count({
            where: { outletId, componentRecipeId: recipeId },
          });
          if (componentUseCount > 0) {
            throw new ConflictException(
              'Resep ini masih dipakai sebagai subresep; lepaskan dari resep menu terlebih dahulu.',
            );
          }

          if (recipe.menuItemId) {
            const orderHistory = await tx.orderLine.count({
              where: { outletId, menuItemId: recipe.menuItemId },
            });
            if (orderHistory > 0) {
              await tx.inventoryRecipe.delete({ where: { id: recipeId } });
              await tx.menuItem.update({
                where: { id: recipe.menuItemId },
                data: { status: 'INACTIVE', inventoryTracked: false },
              });
              return {
                deleted: true,
                menuDeleted: false,
                menuArchived: true,
                message:
                  'Resep dihapus. Menu dipertahankan sebagai nonaktif karena sudah memiliki riwayat order.',
              };
            }

            await tx.inventoryRecipe.delete({ where: { id: recipeId } });
            // Menu baru selalu punya baris turunan ber-FK Restrict, jadi
            // bersihkan dulu agar menu tanpa riwayat order bisa dihapus.
            const menuWhere = { outletId, menuItemId: recipe.menuItemId };
            await tx.menuAvailabilityEvent.deleteMany({ where: menuWhere });
            await tx.menuPriceHistory.deleteMany({ where: menuWhere });
            await tx.menuRecipeVersion.deleteMany({ where: menuWhere });
            await tx.discountPresetMenu.deleteMany({ where: menuWhere });
            await tx.menuDevelopment.updateMany({
              where: menuWhere,
              data: { menuItemId: null },
            });
            await tx.menuItem.delete({ where: { id: recipe.menuItemId } });
            return {
              deleted: true,
              menuDeleted: true,
              menuArchived: false,
              message:
                'Resep dan menu yang belum memiliki histori berhasil dihapus.',
            };
          }

          await tx.inventoryRecipe.delete({ where: { id: recipeId } });
          return {
            deleted: true,
            menuDeleted: false,
            menuArchived: false,
            message: 'Resep berhasil dihapus.',
          };
        },
        { isolationLevel: 'Serializable' },
      ),
    );
  }

  async updateRecipe(
    outletId: string,
    recipeId: string,
    input: SaveInventoryRecipeDto,
    role?: 'OWNER' | 'BARISTA',
  ) {
    if (input.menuCode && input.createMenu) {
      throw new ConflictException(
        'Choose an existing menu item or create a new menu, not both',
      );
    }
    if (input.targetMarginPercent !== undefined && role !== 'OWNER') {
      throw new ForbiddenException('Only an Owner can set menu pricing');
    }
    const name = input.name.trim();
    const category = input.category?.trim();
    if (!name) throw new ConflictException('Recipe name is required');
    if (category !== undefined && (!category || category.length > 80)) {
      throw new ConflictException('Menu category must be 1 to 80 characters');
    }
    const current = await this.prisma.inventoryRecipe.findFirst({
      where: { id: recipeId, outletId },
      include: {
        menuItem: true,
        sizes: {
          where: { isActive: true },
          orderBy: [{ sortOrder: 'asc' }, { id: 'asc' }],
          include: { lines: true },
        },
        lines: true,
        components: { select: { componentRecipeId: true, quantity: true } },
        usedIn: { select: { recipeId: true } },
      },
    });
    if (!current) throw new NotFoundException('Recipe not found');
    if (
      role === 'BARISTA' &&
      !input.menuCode &&
      input.createMenu !== false &&
      input.createMenu !== true &&
      !current.menuItem
    ) {
      throw new ConflictException(
        'A Barista must link a recipe to an existing menu or create a new menu',
      );
    }
    const menuItem = input.menuCode
      ? await this.prisma.menuItem.findFirst({
          where: { code: input.menuCode, outletId },
          select: { id: true, modifierGroups: true },
        })
      : input.createMenu === true || input.createMenu === false
        ? null
        : current.menuItem;
    if (input.menuCode && !menuItem) {
      throw new NotFoundException('Menu item not found');
    }
    const shouldCreateMenu =
      role === 'OWNER'
        ? input.createMenu === true ||
          (input.createMenu === undefined &&
            !input.menuCode &&
            !current.menuItem)
        : role === 'BARISTA' && input.createMenu === true;
    const targetMarginPercent =
      input.targetMarginPercent ??
      (shouldCreateMenu
        ? role === 'OWNER'
          ? (current.menuItem?.targetMarginPercent ?? 60)
          : 60
        : undefined);
    if (targetMarginPercent !== undefined && !menuItem && !shouldCreateMenu) {
      throw new ConflictException(
        'A menu-linked recipe is required to set margin',
      );
    }
    const lines =
      input.lines ??
      current.lines.map((line) => ({
        inventoryItemId: line.inventoryItemId,
        modifierId: line.modifierId,
        ...(line.replacesInventoryItemId
          ? { replacesInventoryItemId: line.replacesInventoryItemId }
          : {}),
        quantity: Number(line.quantity),
      }));
    const components =
      input.components ??
      current.components.map((component) => ({
        recipeId: component.componentRecipeId,
        quantity: Number(component.quantity),
      }));
    const sizeVariants = this.validateSizeVariantNames(
      input.sizeVariants ??
        (current.sizes ?? []).map((variant) => ({
          name: variant.name,
          lines: variant.lines.map((line) => ({
            ...(line.inventoryItemId
              ? { inventoryItemId: line.inventoryItemId }
              : { recipeId: line.componentRecipeId! }),
            quantity: Number(line.quantity),
          })),
        })),
    );
    if (input.sizeVariants !== undefined) {
      await this.validateSizeVariantLines(outletId, sizeVariants);
    }
    if (
      current.usedIn?.length &&
      (components.length > 0 || lines.some((line) => line.modifierId))
    ) {
      throw new ConflictException(
        'A recipe used as a subrecipe must contain base ingredients only',
      );
    }
    this.validateRecipeStructure(lines, components);
    if (lines.length === 0 && components.length === 0) {
      throw new ConflictException(
        'A recipe needs at least one ingredient or subrecipe',
      );
    }
    const modifierOptionIds = await this.validateRecipeModifierGroups(
      outletId,
      input.modifierGroups ?? [],
    );
    const inventoryItems = await this.validateRecipeLines(
      outletId,
      menuItem,
      lines,
      modifierOptionIds,
    );
    const componentRecipes = await this.validateRecipeComponents(
      outletId,
      recipeId,
      components,
    );
    if (targetMarginPercent !== undefined) {
      this.assertPositiveRecipeCost(
        lines,
        inventoryItems,
        components,
        componentRecipes,
      );
    }

    try {
      return await this.prisma.$transaction(async (tx) => {
        let linkedMenuItem = menuItem;
        if (shouldCreateMenu) {
          linkedMenuItem = await this.createMenuForRecipe(
            tx,
            outletId,
            name,
            category ?? current.menuItem?.category ?? 'Menu',
            lines,
            inventoryItems,
            targetMarginPercent!,
            components,
            componentRecipes,
          );
        }
        if (linkedMenuItem && input.modifierGroups !== undefined) {
          await this.replaceRecipeModifierMappings(
            tx,
            outletId,
            linkedMenuItem.id,
            input.modifierGroups,
            role === 'OWNER',
          );
        }
        await tx.recipeLine.deleteMany({ where: { outletId, recipeId } });
        await tx.recipeComponent.deleteMany({ where: { outletId, recipeId } });
        await this.persistRecipeContents(
          tx,
          outletId,
          recipeId,
          linkedMenuItem?.id ?? null,
          lines,
          components,
        );
        if (linkedMenuItem && input.sizeVariants !== undefined) {
          await tx.recipeSizeVariant.updateMany({
            where: { outletId, recipeId, isActive: true },
            data: { isActive: false },
          });
          await this.persistSizeVariants(
            tx,
            outletId,
            recipeId,
            linkedMenuItem.id,
            sizeVariants,
          );
        }
        if (current.menuItemId && current.menuItemId !== linkedMenuItem?.id) {
          await tx.menuItem.update({
            where: { id: current.menuItemId },
            data: {
              inventoryTracked: false,
              recipeKnown: false,
              recipeUnknownSince: new Date(),
            },
          });
        }
        if (linkedMenuItem && !shouldCreateMenu) {
          const hpp = this.expandedRecipeCost(
            lines,
            inventoryItems,
            components,
            componentRecipes,
          );
          await tx.menuItem.update({
            where: { id: linkedMenuItem.id },
            data: {
              ...(category !== undefined ? { category } : {}),
              inventoryTracked: lines.length > 0 || components.length > 0,
              recipeKnown: true,
              recipeUnknownSince: null,
              ...(input.manualHpp !== undefined
                ? { manualHpp: input.manualHpp }
                : {}),
              ...(input.salePrice != null
                ? { price: input.salePrice }
                : targetMarginPercent !== undefined
                  ? this.recipePriceFromHpp(
                      input.manualHpp ?? hpp,
                      targetMarginPercent,
                    )
                  : {}),
            },
          });
        }
        const brewBase =
          input.brewBaseId !== undefined
            ? await this.resolveBrewBase(tx, outletId, input.brewBaseId)
            : null;
        const updatedRecipe = await tx.inventoryRecipe.update({
          where: { id: recipeId },
          data: {
            name,
            menuItemId: linkedMenuItem?.id ?? null,
            ...(input.brewBaseId !== undefined
              ? { brewBaseId: brewBase?.id ?? null }
              : {}),
            ...(input.targetYieldMl !== undefined
              ? {
                  targetYieldMl:
                    input.targetYieldMl === null
                      ? (brewBase?.yieldMl ?? null)
                      : new Prisma.Decimal(input.targetYieldMl),
                }
              : {}),
          },
          include: {
            menuItem: true,
            lines: { include: { inventoryItem: true } },
            sizes: {
              orderBy: [{ sortOrder: 'asc' }, { id: 'asc' }],
              include: {
                lines: {
                  include: {
                    inventoryItem: true,
                    componentRecipe: {
                      include: { lines: { include: { inventoryItem: true } } },
                    },
                  },
                },
              },
            },
            components: {
              include: {
                componentRecipe: {
                  include: {
                    menuItem: true,
                    lines: { include: { inventoryItem: true } },
                    components: { select: { id: true } },
                  },
                },
              },
            },
          },
        });
        if (updatedRecipe.menuItem) {
          await this.persistRecipeVersion(
            tx,
            outletId,
            updatedRecipe.menuItem.id,
            updatedRecipe,
          );
          await syncStockoutAvailability(tx, outletId);
        }
        if (current.usedIn?.length) {
          await this.refreshDependentMenuPrices(tx, outletId, recipeId);
        }
        return updatedRecipe;
      });
    } catch (error) {
      if (this.isUniqueConflict(error)) {
        throw new ConflictException(
          'A recipe is already linked to this menu item or has duplicate ingredients',
        );
      }
      throw error;
    }
  }

  private async persistRecipeVersion(
    tx: Prisma.TransactionClient,
    outletId: string,
    menuItemId: string,
    recipe: {
      lines: Array<{
        modifierId: string;
        replacesInventoryItemId: string | null;
        quantity: Prisma.Decimal;
        inventoryItem: {
          id: string;
          code: string;
          name: string;
          baseUnit: string;
          averageUnitCost: Prisma.Decimal;
        };
      }>;
      components: Array<{
        quantity: Prisma.Decimal;
        componentRecipe: {
          lines: Array<{
            modifierId: string;
            quantity: Prisma.Decimal;
            inventoryItem: {
              id: string;
              code: string;
              name: string;
              baseUnit: string;
              averageUnitCost: Prisma.Decimal;
            };
          }>;
        };
      }>;
    },
  ) {
    const components = [
      ...recipe.lines.map((line) => ({
        inventoryItemId: line.inventoryItem.id,
        ingredientCode: line.inventoryItem.code,
        ingredientName: line.inventoryItem.name,
        baseUnit: line.inventoryItem.baseUnit,
        modifierId: line.modifierId,
        modifierName: '',
        modifierIds: line.modifierId ? [line.modifierId] : [],
        replacesItemId: line.replacesInventoryItemId,
        quantityPerMenu: line.quantity.toString(),
        unitCostSnapshot: line.inventoryItem.averageUnitCost.toString(),
      })),
      ...recipe.components.flatMap((component) =>
        component.componentRecipe.lines.map((line) => ({
          inventoryItemId: line.inventoryItem.id,
          ingredientCode: line.inventoryItem.code,
          ingredientName: line.inventoryItem.name,
          baseUnit: line.inventoryItem.baseUnit,
          modifierId: line.modifierId,
          modifierName: '',
          modifierIds: line.modifierId ? [line.modifierId] : [],
          replacesItemId: null,
          quantityPerMenu: line.quantity.mul(component.quantity).toString(),
          unitCostSnapshot: line.inventoryItem.averageUnitCost.toString(),
        })),
      ),
    ].sort((a, b) =>
      `${a.inventoryItemId}:${a.modifierId}`.localeCompare(
        `${b.inventoryItemId}:${b.modifierId}`,
      ),
    );
    const contentHash = createHash('sha256')
      .update(JSON.stringify(components))
      .digest('hex');
    const current = await tx.menuRecipeVersion.findFirst({
      where: { outletId, menuItemId, validTo: null },
      orderBy: { version: 'desc' },
    });
    if (current?.contentHash === contentHash) return current;
    const now = new Date();
    if (current) {
      const closed = await tx.menuRecipeVersion.updateMany({
        where: { id: current.id, outletId, validTo: null },
        data: { validTo: now },
      });
      if (closed.count !== 1)
        throw new ConflictException(
          'Recipe version changed concurrently; retry',
        );
    }
    const version = await tx.menuRecipeVersion.count({
      where: { outletId, menuItemId },
    });
    return tx.menuRecipeVersion.create({
      data: {
        outletId,
        menuItemId,
        version: version + 1,
        contentHash,
        validFrom: now,
        source: 'RECIPE_EDIT',
        components: {
          create: components.map((component) => ({
            inventoryItemId: component.inventoryItemId,
            ingredientCode: component.ingredientCode,
            ingredientName: component.ingredientName,
            baseUnit: component.baseUnit as 'GRAM' | 'MILLILITER' | 'EACH',
            modifierId: component.modifierId,
            modifierName: component.modifierName,
            modifierIds: component.modifierIds as Prisma.InputJsonValue,
            replacesItemId: component.replacesItemId,
            quantityPerMenu: new Prisma.Decimal(component.quantityPerMenu),
            unitCostSnapshot: new Prisma.Decimal(component.unitCostSnapshot),
          })),
        },
      },
    });
  }

  private async refreshDependentMenuPrices(
    tx: Prisma.TransactionClient,
    outletId: string,
    componentRecipeId: string,
  ) {
    const parents = await tx.inventoryRecipe.findMany({
      where: {
        outletId,
        components: { some: { componentRecipeId } },
      },
      include: {
        menuItem: true,
        lines: { include: { inventoryItem: true } },
        components: {
          include: {
            componentRecipe: {
              include: { lines: { include: { inventoryItem: true } } },
            },
          },
        },
      },
    });
    for (const parent of parents) {
      if (!parent.menuItem) continue;
      const allLines = [
        ...parent.lines.filter((line) => line.modifierId === ''),
        ...parent.components.flatMap((component) =>
          component.componentRecipe.lines.filter(
            (line) => line.modifierId === '',
          ),
        ),
      ];
      if (
        allLines.some((line) => Number(line.inventoryItem.averageUnitCost) <= 0)
      ) {
        continue;
      }
      const hpp = Math.round(
        this.recipeLineHpp(parent.lines) +
          parent.components.reduce(
            (sum, component) =>
              sum +
              this.recipeLineHpp(component.componentRecipe.lines) *
                Number(component.quantity),
            0,
          ),
      );
      if (hpp > 0) {
        await tx.menuItem.update({
          where: { id: parent.menuItem.id },
          data: this.recipePriceFromHpp(
            hpp,
            parent.menuItem.targetMarginPercent,
          ),
        });
      }
    }
  }

  private async createMenuForRecipe(
    tx: Prisma.TransactionClient,
    outletId: string,
    name: string,
    category: string,
    lines: RecipeLineDto[],
    items: Map<string, { baseUnit: string; averageUnitCost: Prisma.Decimal }>,
    targetMarginPercent: number,
    components: RecipeComponentDto[],
    componentRecipes: Map<
      string,
      { recipe: { id: string }; hpp: number; hasCompleteCost: boolean }
    >,
  ) {
    const hpp = this.expandedRecipeCost(
      lines,
      items,
      components,
      componentRecipes,
    );
    if (hpp <= 0) {
      throw new ConflictException(
        'Record positive purchase costs for every ingredient and subrecipe before creating a menu',
      );
    }
    const price = Math.round((hpp * 100) / (100 - targetMarginPercent));
    if (!Number.isSafeInteger(price) || price > 2147483647) {
      throw new ConflictException(
        'Recommended menu price exceeds the supported limit',
      );
    }
    const stem =
      name
        .normalize('NFKD')
        .replace(/\p{M}/gu, '')
        .toLowerCase()
        .replace(/[^a-z0-9]+/g, '-')
        .replace(/^-+|-+$/g, '')
        .slice(0, 60) || 'menu';
    let code = stem;
    let suffix = 2;
    while (
      await tx.menuItem.findFirst({
        where: { outletId, code },
        select: { id: true },
      })
    ) {
      code = `${stem}-${suffix++}`;
    }
    const item = await tx.menuItem.create({
      data: {
        outletId,
        code,
        name,
        category,
        description: '',
        price,
        targetMarginPercent,
        modifierGroups: [] as Prisma.InputJsonValue,
        inventoryTracked: true,
        status: 'ACTIVE',
        recipeKnown: true,
        recipeUnknownSince: null,
      },
    });
    await tx.menuPriceHistory.create({
      data: { outletId, menuItemId: item.id, price, validFrom: item.createdAt },
    });
    await tx.menuAvailabilityEvent.create({
      data: {
        outletId,
        menuItemId: item.id,
        isAvailable: true,
        source: 'UNKNOWN',
        reason: 'Initial catalog state; prior history unknown',
        startsAt: item.createdAt,
      },
    });
    return item;
  }

  private async validateRecipeModifierGroups(
    outletId: string,
    groups: RecipeModifierGroupDto[],
  ): Promise<Set<string>> {
    if (new Set(groups.map((group) => group.groupId)).size !== groups.length) {
      throw new ConflictException('A modifier group may only be mapped once');
    }
    const ids = [...new Set(groups.flatMap((group) => group.modifierIds))];
    const masterGroups = groups.length
      ? await this.prisma.modifierGroup.findMany({
          where: {
            outletId,
            isActive: true,
            id: { in: groups.map((group) => group.groupId) },
          },
          include: { options: { where: { isActive: true } } },
        })
      : [];
    if (masterGroups.length !== groups.length) {
      throw new NotFoundException('Active modifier group not found');
    }
    const byGroupId = new Map(masterGroups.map((group) => [group.id, group]));
    for (const mapping of groups) {
      const group = byGroupId.get(mapping.groupId)!;
      const optionIds = new Set(group.options.map((option) => option.id));
      if (
        new Set(mapping.modifierIds).size !== mapping.modifierIds.length ||
        mapping.modifierIds.some((id) => !optionIds.has(id)) ||
        mapping.maxSelections > mapping.modifierIds.length ||
        mapping.minSelections > mapping.maxSelections ||
        (mapping.required && mapping.minSelections < 1)
      ) {
        throw new ConflictException(
          `Invalid option mapping or selection limits for ${group.title}`,
        );
      }
    }
    return new Set(ids);
  }

  private async replaceRecipeModifierMappings(
    tx: Prisma.TransactionClient,
    outletId: string,
    menuItemId: string,
    groups: RecipeModifierGroupDto[],
    canChangePrices: boolean,
  ) {
    const activeMappings = await tx.menuModifierGroup.findMany({
      where: { outletId, menuItemId, isActive: true },
      select: { id: true, groupId: true },
    });
    const desiredGroupIds = new Set(groups.map((group) => group.groupId));
    const removed = activeMappings.filter(
      (mapping) => !desiredGroupIds.has(mapping.groupId),
    );
    if (removed.length) {
      await tx.menuModifierGroup.updateMany({
        where: { outletId, id: { in: removed.map((mapping) => mapping.id) } },
        data: { isActive: false },
      });
    }
    for (const group of groups) {
      const mapping = await tx.menuModifierGroup.upsert({
        where: {
          outletId_menuItemId_groupId: {
            outletId,
            menuItemId,
            groupId: group.groupId,
          },
        },
        create: {
          outletId,
          menuItemId,
          groupId: group.groupId,
          required: group.required,
          minSelections: group.minSelections,
          maxSelections: group.maxSelections,
          isActive: true,
        },
        update: {
          required: group.required,
          minSelections: group.minSelections,
          maxSelections: group.maxSelections,
          isActive: true,
        },
      });
      const existingOptions = await tx.menuModifierGroupOption.findMany({
        where: { outletId, menuGroupId: mapping.id },
        select: { modifierId: true, priceAdjustmentOverride: true },
      });
      const existingOverrideById = new Map(
        existingOptions.map((row) => [
          row.modifierId,
          row.priceAdjustmentOverride,
        ]),
      );
      const explicitOverrides = new Map(
        (group.priceOverrides ?? []).map((override) => [
          override.modifierId,
          override.priceAdjustmentOverride,
        ]),
      );
      const resetIds = new Set(group.priceOverrideModifierIds ?? []);
      if (
        [...explicitOverrides.keys(), ...resetIds].some(
          (id) => !group.modifierIds.includes(id),
        )
      ) {
        throw new ConflictException(
          'Price overrides must reference selected options in this modifier group',
        );
      }
      await tx.menuModifierGroupOption.deleteMany({
        where: { outletId, menuGroupId: mapping.id },
      });
      await tx.menuModifierGroupOption.createMany({
        data: group.modifierIds.map((modifierId, sortOrder) => ({
          outletId,
          menuGroupId: mapping.id,
          groupId: group.groupId,
          modifierId,
          sortOrder,
          priceAdjustmentOverride: !canChangePrices
            ? (existingOverrideById.get(modifierId) ?? null)
            : explicitOverrides.has(modifierId)
              ? explicitOverrides.get(modifierId)!
              : resetIds.has(modifierId)
                ? null
                : (existingOverrideById.get(modifierId) ?? null),
        })),
      });
    }
  }

  private async validateRecipeLines(
    outletId: string,
    menuItem: { id: string; modifierGroups: Prisma.JsonValue } | null,
    lines: RecipeLineDto[],
    additionallyAllowedModifierIds: Set<string> = new Set(),
  ): Promise<
    Map<string, { baseUnit: string; averageUnitCost: Prisma.Decimal }>
  > {
    const seen = new Set<string>();
    for (const line of lines) {
      const identity = `${line.inventoryItemId}:${line.modifierId ?? ''}`;
      if (seen.has(identity)) {
        throw new ConflictException('Duplicate inventory item in recipe');
      }
      seen.add(identity);
    }
    const ids = [...new Set(lines.map((line) => line.inventoryItemId))];
    const items = ids.length
      ? await this.prisma.inventoryItem.findMany({
          where: { id: { in: ids }, outletId, isActive: true },
        })
      : [];
    const itemById = new Map(items.map((item) => [item.id, item]));
    if (itemById.size !== ids.length) {
      throw new NotFoundException('Inventory item not found');
    }
    const replacementIds = [
      ...new Set(
        lines
          .map((line) => line.replacesInventoryItemId)
          .filter((id): id is string => id !== undefined),
      ),
    ];
    const replacements = replacementIds.length
      ? await this.prisma.inventoryItem.findMany({
          where: { id: { in: replacementIds }, outletId, isActive: true },
          select: { id: true, baseUnit: true },
        })
      : [];
    if (replacements.length !== replacementIds.length) {
      throw new NotFoundException('Replacement ingredient not found');
    }
    const replacementById = new Map(
      replacements.map((item) => [item.id, item]),
    );
    const seenReplacements = new Set<string>();
    for (const line of lines) {
      const replacedId = line.replacesInventoryItemId;
      if (!replacedId) continue;
      if (
        replacedId === line.inventoryItemId ||
        !lines.some(
          (base) => !base.modifierId && base.inventoryItemId === replacedId,
        )
      ) {
        throw new ConflictException(
          'Replacement must target a different base ingredient in this recipe',
        );
      }
      const replacementIdentity = `${line.modifierId}:${replacedId}`;
      if (seenReplacements.has(replacementIdentity)) {
        throw new ConflictException(
          'A modifier may replace a base ingredient only once',
        );
      }
      seenReplacements.add(replacementIdentity);
      if (
        replacementById.get(replacedId)?.baseUnit !==
        itemById.get(line.inventoryItemId)?.baseUnit
      ) {
        throw new ConflictException(
          'Replacement ingredients must use the same base unit',
        );
      }
    }
    for (const line of lines) {
      const item = itemById.get(line.inventoryItemId)!;
      if (item.baseUnit === 'EACH' && !Number.isInteger(line.quantity)) {
        throw new ConflictException(
          'Countable inventory quantity must be an integer',
        );
      }
      if (line.replacesInventoryItemId && !line.modifierId) {
        throw new ConflictException(
          'Only a modifier ingredient can replace a base ingredient',
        );
      }
      if (
        line.modifierId &&
        !additionallyAllowedModifierIds.has(line.modifierId) &&
        (!menuItem ||
          !(await this.hasMenuModifier(outletId, menuItem.id, line.modifierId)))
      ) {
        throw new ConflictException(
          `Modifier ${line.modifierId} requires a linked menu option`,
        );
      }
    }
    return itemById;
  }

  private recipePriceFromHpp(
    hpp: number,
    targetMarginPercent: number,
  ): { price: number; targetMarginPercent: number } {
    if (!Number.isSafeInteger(hpp) || hpp <= 0) {
      throw new ConflictException(
        'Record positive purchase costs for every ingredient and subrecipe before setting a menu price',
      );
    }
    const price = Math.round((hpp * 100) / (100 - targetMarginPercent));
    if (!Number.isSafeInteger(price) || price > 2147483647) {
      throw new ConflictException(
        'Recommended menu price exceeds the supported limit',
      );
    }
    return { price, targetMarginPercent };
  }

  private validateRecipeStructure(
    lines: RecipeLineDto[],
    components: RecipeComponentDto[],
  ) {
    if (
      lines.length > 100 ||
      components.length > 100 ||
      lines.length + components.length > 100
    ) {
      throw new ConflictException(
        'A recipe can contain at most 100 ingredients and subrecipes',
      );
    }
    const identities = [
      ...lines.map(
        (line) => `item:${line.inventoryItemId}:${line.modifierId ?? ''}`,
      ),
      ...components.map((component) => `recipe:${component.recipeId}`),
    ];
    if (new Set(identities).size !== identities.length) {
      throw new ConflictException(
        'Duplicate ingredient or subrecipe in recipe',
      );
    }
  }

  private async validateRecipeComponents(
    outletId: string,
    parentRecipeId: string | null,
    components: RecipeComponentDto[],
  ): Promise<
    Map<
      string,
      { recipe: { id: string }; hpp: number; hasCompleteCost: boolean }
    >
  > {
    const ids = [...new Set(components.map((component) => component.recipeId))];
    const recipes = ids.length
      ? await this.prisma.inventoryRecipe.findMany({
          where: { id: { in: ids }, outletId },
          select: {
            id: true,
            components: { select: { id: true } },
            lines: {
              include: {
                inventoryItem: {
                  select: { averageUnitCost: true, isActive: true },
                },
              },
            },
          },
        })
      : [];
    const byId = new Map(recipes.map((recipe) => [recipe.id, recipe]));
    if (byId.size !== ids.length) {
      throw new NotFoundException('Subrecipe not found in this outlet');
    }
    for (const component of components) {
      if (parentRecipeId === component.recipeId) {
        throw new ConflictException('A recipe cannot contain itself');
      }
      const recipe = byId.get(component.recipeId)!;
      if (!this.isEligibleSubrecipe(recipe)) {
        throw new ConflictException(
          'A subrecipe must contain active base ingredients only, without menu modifiers or nested subrecipes',
        );
      }
    }
    return new Map(
      recipes.map((recipe) => {
        const lines = recipe.lines.filter((line) => line.modifierId === '');
        return [
          recipe.id,
          {
            recipe: { id: recipe.id },
            hpp: Math.round(
              lines.reduce(
                (sum, line) =>
                  sum +
                  Number(line.quantity) *
                    Number(line.inventoryItem.averageUnitCost),
                0,
              ),
            ),
            hasCompleteCost: lines.every(
              (line) => Number(line.inventoryItem.averageUnitCost) > 0,
            ),
          },
        ];
      }),
    );
  }

  private recipeLineHpp(
    lines: Array<{
      modifierId: string;
      quantity: Prisma.Decimal | number;
      inventoryItem: { averageUnitCost: Prisma.Decimal | number };
    }>,
  ): number {
    return lines
      .filter((line) => line.modifierId === '')
      .reduce(
        (sum, line) =>
          sum +
          Number(line.quantity) * Number(line.inventoryItem.averageUnitCost),
        0,
      );
  }

  private recipeVariantCosts(
    lines: Array<{
      modifierId: string;
      replacesInventoryItemId?: string | null;
      quantity: Prisma.Decimal | number;
      inventoryItem: {
        id: string;
        averageUnitCost: Prisma.Decimal | number;
      };
    }>,
    components: Array<{
      quantity: Prisma.Decimal | number;
      componentRecipe: {
        lines: Array<{
          modifierId: string;
          quantity: Prisma.Decimal | number;
          inventoryItem: { averageUnitCost: Prisma.Decimal | number };
        }>;
      };
    }>,
  ) {
    const componentHpp = components.reduce(
      (sum, component) =>
        sum +
        this.recipeLineHpp(component.componentRecipe.lines) *
          Number(component.quantity),
      0,
    );
    const baseLines = lines.filter((line) => line.modifierId === '');
    const baseHpp = this.recipeLineHpp(lines) + componentHpp;
    const modifierIds = [
      ...new Set(lines.map((line) => line.modifierId)),
    ].filter((modifierId) => modifierId !== '');
    return modifierIds.map((modifierId) => {
      const options = lines.filter((line) => line.modifierId === modifierId);
      const replacedIds = new Set(
        options
          .map((line) => line.replacesInventoryItemId)
          .filter((id): id is string => id != null),
      );
      const base = baseLines
        .filter((line) => !replacedIds.has(line.inventoryItem.id))
        .reduce(
          (sum, line) =>
            sum +
            Number(line.quantity) * Number(line.inventoryItem.averageUnitCost),
          componentHpp,
        );
      const variantHpp =
        base +
        options.reduce(
          (sum, line) =>
            sum +
            Number(line.quantity) * Number(line.inventoryItem.averageUnitCost),
          0,
        );
      return {
        modifierId,
        baseHpp: Math.round(baseHpp),
        variantHpp: Math.round(variantHpp),
        additionalHpp: Math.round(variantHpp - baseHpp),
        recommendationAvailable: [...baseLines, ...options].every(
          (line) => Number(line.inventoryItem.averageUnitCost) > 0,
        ),
      };
    });
  }

  private isEligibleSubrecipe(recipe: {
    lines: Array<{
      modifierId: string;
      inventoryItem: { isActive: boolean };
    }>;
    components: unknown[];
  }): boolean {
    return (
      recipe.lines.length > 0 &&
      recipe.components.length === 0 &&
      recipe.lines.every(
        (line) => line.modifierId === '' && line.inventoryItem.isActive,
      )
    );
  }

  private assertPositiveRecipeCost(
    lines: RecipeLineDto[],
    items: Map<string, { baseUnit: string; averageUnitCost: Prisma.Decimal }>,
    components: RecipeComponentDto[],
    componentRecipes: Map<
      string,
      { recipe: { id: string }; hpp: number; hasCompleteCost: boolean }
    >,
  ) {
    const missingIngredientCost = lines.some(
      (line) =>
        !line.modifierId &&
        Number(items.get(line.inventoryItemId)?.averageUnitCost ?? 0) <= 0,
    );
    const missingComponentCost = components.some((component) => {
      const child = componentRecipes.get(component.recipeId);
      return !child || child.hpp <= 0 || !child.hasCompleteCost;
    });
    if (missingIngredientCost || missingComponentCost) {
      throw new ConflictException(
        'Record positive purchase costs for every base ingredient before calculating menu price',
      );
    }
  }

  private expandedRecipeCost(
    lines: RecipeLineDto[],
    items: Map<string, { baseUnit: string; averageUnitCost: Prisma.Decimal }>,
    components: RecipeComponentDto[],
    componentRecipes: Map<
      string,
      { recipe: { id: string }; hpp: number; hasCompleteCost: boolean }
    >,
  ): number {
    const direct = lines
      .filter((line) => !line.modifierId)
      .reduce(
        (sum, line) =>
          sum +
          Number(items.get(line.inventoryItemId)?.averageUnitCost ?? 0) *
            line.quantity,
        0,
      );
    const subrecipes = components.reduce(
      (sum, component) =>
        sum +
        (componentRecipes.get(component.recipeId)?.hpp ?? 0) *
          component.quantity,
      0,
    );
    return Math.round(direct + subrecipes);
  }

  private validateSizeVariantNames(
    variants: RecipeSizeVariantDto[],
  ): RecipeSizeVariantDto[] {
    if (variants.length > 20) {
      throw new ConflictException('A menu can have at most 20 sizes');
    }
    const names = variants.map((variant) => variant.name.trim());
    if (
      names.some((name) => !name) ||
      new Set(names.map((name) => name.toLocaleLowerCase())).size !==
        names.length
    ) {
      throw new ConflictException('Size names must be unique and non-empty');
    }
    for (const variant of variants) {
      if (
        variant.lines.length === 0 ||
        variant.lines.length > 100 ||
        variant.lines.some(
          (line) =>
            !Number.isFinite(line.quantity) ||
            line.quantity <= 0 ||
            line.quantity > 1000000 ||
            !line.inventoryItemId === !line.recipeId,
        ) ||
        new Set(
          variant.lines.map((line) =>
            line.inventoryItemId
              ? `item:${line.inventoryItemId}`
              : `recipe:${line.recipeId}`,
          ),
        ).size !== variant.lines.length
      ) {
        throw new ConflictException(
          `Size ${variant.name} needs unique, positive inventory quantities`,
        );
      }
    }
    return variants.map((variant) => ({
      ...variant,
      name: variant.name.trim(),
    }));
  }

  private async validateSizeVariantLines(
    outletId: string,
    variants: RecipeSizeVariantDto[],
  ) {
    const ids = [
      ...new Set(
        variants.flatMap((variant) =>
          variant.lines
            .map((line) => line.inventoryItemId)
            .filter((id): id is string => !!id),
        ),
      ),
    ];
    const recipeIds = [
      ...new Set(
        variants.flatMap((variant) =>
          variant.lines
            .map((line) => line.recipeId)
            .filter((id): id is string => !!id),
        ),
      ),
    ];
    const items = ids.length
      ? await this.prisma.inventoryItem.findMany({
          where: { outletId, id: { in: ids }, isActive: true },
          select: { id: true, baseUnit: true },
        })
      : [];
    const byId = new Map(items.map((item) => [item.id, item]));
    if (byId.size !== ids.length) {
      throw new NotFoundException('Active size ingredient not found');
    }
    const subrecipes = recipeIds.length
      ? await this.prisma.inventoryRecipe.findMany({
          where: { outletId, id: { in: recipeIds } },
          select: { id: true },
        })
      : [];
    if (subrecipes.length !== recipeIds.length) {
      throw new NotFoundException('Subresep untuk ukuran tidak ditemukan');
    }
    for (const variant of variants) {
      for (const line of variant.lines) {
        if (!line.inventoryItemId) {
          continue;
        }
        const item = byId.get(line.inventoryItemId)!;
        if (item.baseUnit === 'EACH' && !Number.isInteger(line.quantity)) {
          throw new ConflictException(
            'Countable size ingredient quantity must be an integer',
          );
        }
      }
    }
    return byId;
  }

  private hasBeanProfileInput(
    input: CreateInventoryItemDto | UpdateInventoryItemDto,
  ) {
    return (
      input.processMethod !== undefined ||
      input.altitudeMaslMin !== undefined ||
      input.altitudeMaslMax !== undefined ||
      input.variety !== undefined ||
      input.origin !== undefined
    );
  }

  private beanProfileData(
    input: CreateInventoryItemDto | UpdateInventoryItemDto,
  ) {
    return {
      ...(input.processMethod !== undefined
        ? { processMethod: input.processMethod }
        : {}),
      ...(input.altitudeMaslMin !== undefined
        ? { altitudeMaslMin: input.altitudeMaslMin }
        : {}),
      ...(input.altitudeMaslMax !== undefined
        ? { altitudeMaslMax: input.altitudeMaslMax }
        : {}),
      ...(input.variety !== undefined
        ? { variety: input.variety?.trim() || null }
        : {}),
      ...(input.origin !== undefined
        ? { origin: input.origin?.trim() || null }
        : {}),
    };
  }

  private async persistSizeVariants(
    tx: Prisma.TransactionClient,
    outletId: string,
    recipeId: string,
    menuItemId: string,
    variants: RecipeSizeVariantDto[],
  ) {
    for (const [sortOrder, variant] of variants.entries()) {
      // The unique key is (outlet, menu, name) and includes inactive rows, so a
      // size name that was used before must reuse its row instead of inserting.
      const existing = await tx.recipeSizeVariant.findFirst({
        where: { outletId, menuItemId, name: variant.name },
        select: { id: true },
      });
      const data = {
        recipeId,
        priceAdjustment: variant.priceAdjustment ?? 0,
        manualHpp: variant.manualHpp ?? null,
        servingMl: variant.servingMl ?? null,
        sortOrder,
        isActive: true,
      };
      let variantId: string;
      if (existing) {
        await tx.recipeSizeVariant.update({
          where: { id: existing.id },
          data,
        });
        await tx.recipeSizeVariantLine.deleteMany({
          where: { outletId, variantId: existing.id },
        });
        variantId = existing.id;
      } else {
        const created = await tx.recipeSizeVariant.create({
          data: { outletId, menuItemId, name: variant.name, ...data },
          select: { id: true },
        });
        variantId = created.id;
      }
      if (variant.lines.length) {
        await tx.recipeSizeVariantLine.createMany({
          data: variant.lines.map((line) => ({
            outletId,
            variantId,
            inventoryItemId: line.inventoryItemId ?? null,
            componentRecipeId: line.recipeId ?? null,
            quantity: new Prisma.Decimal(line.quantity),
          })),
        });
      }
    }
  }

  private async persistRecipeContents(
    tx: Prisma.TransactionClient,
    outletId: string,
    recipeId: string,
    menuItemId: string | null,
    lines: RecipeLineDto[],
    components: RecipeComponentDto[],
  ) {
    if (lines.length) {
      await tx.recipeLine.createMany({
        data: lines.map((line) => ({
          outletId,
          recipeId,
          menuItemId,
          inventoryItemId: line.inventoryItemId,
          modifierId: line.modifierId ?? '',
          replacesInventoryItemId: line.replacesInventoryItemId ?? null,
          quantity: new Prisma.Decimal(line.quantity),
        })),
      });
    }
    if (components.length) {
      await tx.recipeComponent.createMany({
        data: components.map((component) => ({
          outletId,
          recipeId,
          componentRecipeId: component.recipeId,
          quantity: new Prisma.Decimal(component.quantity),
        })),
      });
    }
  }

  async listSuppliers(outletId: string) {
    return this.prisma.supplier.findMany({
      where: { outletId },
      orderBy: [{ isActive: 'desc' }, { name: 'asc' }],
    });
  }

  async createSupplier(outletId: string, input: CreateSupplierDto) {
    try {
      return await this.prisma.supplier.create({
        data: {
          outletId,
          code: input.code.trim(),
          name: input.name.trim(),
          phone: input.phone?.trim() || null,
          notes: input.notes?.trim() || null,
        },
      });
    } catch (error) {
      if (this.isUniqueConflict(error)) {
        throw new ConflictException('Supplier code already exists');
      }
      throw error;
    }
  }

  async listMovements(
    outletId: string,
    inventoryItemId?: string,
    from?: Date,
    to?: Date,
  ) {
    const movements = await this.prisma.stockMovement.findMany({
      where: {
        outletId,
        ...(inventoryItemId ? { inventoryItemId } : {}),
        ...(from || to
          ? {
              createdAt: {
                ...(from ? { gte: from } : {}),
                ...(to ? { lt: to } : {}),
              },
            }
          : {}),
      },
      include: {
        inventoryItem: true,
        orderLine: {
          select: {
            id: true,
            name: true,
            productId: true,
            quantity: true,
            recipeSnapshot: true,
            order: { select: { idempotencyKey: true } },
          },
        },
      },
      orderBy: [{ createdAt: 'desc' }, { id: 'desc' }],
      take: 500,
    });
    return movements;
  }

  private assertSameRequest<T extends { requestHash: string }>(
    record: T,
    requestHash: string,
  ): T {
    if (record.requestHash !== requestHash) {
      throw new ConflictException(
        'Idempotency key was already used for another receipt',
      );
    }
    return record;
  }

  async receiveGoods(
    outletId: string,
    actorUserId: string,
    input: CreateGoodsReceiptDto,
  ) {
    const normalizedLines = input.lines
      .map((line) => ({
        inventoryItemId: line.inventoryItemId,
        quantity: line.quantity,
        unitCost: line.unitCost,
      }))
      .sort((a, b) => a.inventoryItemId.localeCompare(b.inventoryItemId));
    if (
      new Set(normalizedLines.map((line) => line.inventoryItemId)).size !==
      normalizedLines.length
    ) {
      throw new ConflictException(
        'Receipt cannot contain duplicate inventory lines',
      );
    }
    const requestHash = this.hash({
      supplierId: input.supplierId,
      reference: input.reference?.trim() ?? null,
      lines: normalizedLines,
    });
    const unique = {
      outletId_idempotencyKey: {
        outletId,
        idempotencyKey: input.idempotencyKey,
      },
    };
    const existing = await this.prisma.goodsReceipt.findUnique({
      where: unique,
      include: { lines: true },
    });
    if (existing) return this.assertSameRequest(existing, requestHash);

    try {
      return await this.withSerializableRetry(() =>
        this.prisma.$transaction(
          async (tx) => {
            const supplier = await tx.supplier.findFirst({
              where: { id: input.supplierId, outletId, isActive: true },
            });
            if (!supplier) throw new NotFoundException('Supplier not found');

            const itemIds = normalizedLines.map((line) => line.inventoryItemId);
            const items = await tx.inventoryItem.findMany({
              where: { id: { in: itemIds }, outletId, isActive: true },
            });
            const itemById = new Map(items.map((item) => [item.id, item]));
            if (itemById.size !== itemIds.length) {
              throw new NotFoundException('Inventory item not found');
            }

            // Hubungan induk wajib lewat `connect`: Prisma menolak kolom FK
            // mentah bila baris anak dibuat sekaligus dalam satu create.
            const receipt = await tx.goodsReceipt.create({
              data: {
                outlet: { connect: { id: outletId } },
                supplier: { connect: { id: supplier.id } },
                receivedBy: { connect: { id: actorUserId } },
                idempotencyKey: input.idempotencyKey,
                requestHash,
                reference: input.reference?.trim() || null,
                lines: {
                  create: normalizedLines.map((line) => ({
                    inventoryItemId: line.inventoryItemId,
                    quantity: new Prisma.Decimal(line.quantity),
                    unitCost: line.unitCost,
                    lineCost: new Prisma.Decimal(line.quantity).mul(
                      line.unitCost,
                    ),
                  })),
                },
              },
              include: { lines: true },
            });

            for (const line of normalizedLines) {
              const item = itemById.get(line.inventoryItemId)!;
              if (item.openedShelfLifeDays != null) {
                throw new ConflictException(
                  'Use sealed-package receipts for shelf-life tracked inventory',
                );
              }
              if (
                item.baseUnit === 'EACH' &&
                !Number.isInteger(line.quantity)
              ) {
                throw new ConflictException(
                  'Countable inventory quantity must be an integer',
                );
              }
              const quantity = new Prisma.Decimal(line.quantity);
              const unitCost = new Prisma.Decimal(line.unitCost);
              const nextQuantity = item.onHand.add(quantity);
              const nextUnitCost = item.onHand.isZero()
                ? unitCost
                : item.onHand
                    .mul(item.averageUnitCost)
                    .add(quantity.mul(unitCost))
                    .div(nextQuantity)
                    .toDecimalPlaces(2, Prisma.Decimal.ROUND_HALF_UP);

              await tx.inventoryItem.update({
                where: { id: item.id },
                data: { onHand: nextQuantity, averageUnitCost: nextUnitCost },
              });
              await tx.stockMovement.create({
                data: {
                  outletId,
                  inventoryItemId: item.id,
                  kind: 'RECEIPT',
                  quantityDelta: quantity,
                  unitCostSnapshot: unitCost,
                  valueDelta: quantity.mul(unitCost),
                  idempotencyKey: `receipt:${input.idempotencyKey}:${item.id}`,
                  requestHash,
                  // Constraint stok: gerakan dari penerimaan barang tidak boleh
                  // membawa alasan; referensi ada di baris penerimaannya.
                  reason: null,
                  goodsReceiptId: receipt.id,
                  createdById: actorUserId,
                },
              });
            }
            await syncStockoutAvailability(tx, outletId, actorUserId);
            return receipt;
          },
          { isolationLevel: 'Serializable' },
        ),
      );
    } catch (error) {
      if (this.isUniqueConflict(error)) {
        const raced = await this.prisma.goodsReceipt.findUnique({
          where: unique,
          include: { lines: true },
        });
        if (raced) return this.assertSameRequest(raced, requestHash);
      }
      throw error;
    }
  }

  async receiveManualStock(
    outletId: string,
    actorUserId: string,
    input: CreateManualStockReceiptDto,
  ) {
    const lines = input.lines
      .map((line) => ({
        inventoryItemId: line.inventoryItemId,
        quantity: line.quantity,
        totalCost: line.totalCost,
      }))
      .sort((a, b) => a.inventoryItemId.localeCompare(b.inventoryItemId));
    if (
      new Set(lines.map((line) => line.inventoryItemId)).size !== lines.length
    ) {
      throw new ConflictException(
        'Receipt cannot contain duplicate inventory lines',
      );
    }
    const requestHash = this.hash({
      reference: input.reference?.trim() || null,
      lines,
    });
    const requestKey = this.hash(input.idempotencyKey);
    const movementKeys = lines.map(
      (_, index) => `manual-receipt:${requestKey}:${index}`,
    );
    const existing = await this.prisma.stockMovement.findMany({
      where: { outletId, idempotencyKey: { in: movementKeys } },
      include: { inventoryItem: true },
      orderBy: { idempotencyKey: 'asc' },
    });
    if (existing.length) {
      if (
        existing.length !== lines.length ||
        existing.some((movement) => movement.requestHash !== requestHash)
      ) {
        throw new ConflictException(
          'Idempotency key was already used for another receipt',
        );
      }
      return { movements: existing };
    }

    try {
      const movements = await this.withSerializableRetry(() =>
        this.prisma.$transaction(
          async (tx) => {
            const itemIds = lines.map((line) => line.inventoryItemId);
            const items = await tx.inventoryItem.findMany({
              where: { id: { in: itemIds }, outletId, isActive: true },
            });
            const itemById = new Map(items.map((item) => [item.id, item]));
            if (itemById.size !== itemIds.length) {
              throw new NotFoundException('Inventory item not found');
            }

            const result: Awaited<
              ReturnType<typeof tx.stockMovement.create>
            >[] = [];
            for (const [index, line] of lines.entries()) {
              const item = itemById.get(line.inventoryItemId)!;
              if (item.openedShelfLifeDays != null) {
                throw new ConflictException(
                  'Use sealed-package receipts for shelf-life tracked inventory',
                );
              }
              if (
                item.baseUnit === 'EACH' &&
                !Number.isInteger(line.quantity)
              ) {
                throw new ConflictException(
                  'Countable inventory quantity must be an integer',
                );
              }
              const quantity = new Prisma.Decimal(line.quantity);
              const totalCost = new Prisma.Decimal(line.totalCost);
              const nextQuantity = item.onHand.add(quantity);
              const nextUnitCost = nextQuantity.isZero()
                ? new Prisma.Decimal(0)
                : item.onHand
                    .mul(item.averageUnitCost)
                    .add(totalCost)
                    .div(nextQuantity)
                    .toDecimalPlaces(2, Prisma.Decimal.ROUND_HALF_UP);
              const unitCost = totalCost
                .div(quantity)
                .toDecimalPlaces(2, Prisma.Decimal.ROUND_HALF_UP);

              await tx.inventoryItem.update({
                where: { id: item.id },
                data: { onHand: nextQuantity, averageUnitCost: nextUnitCost },
              });
              result.push(
                await tx.stockMovement.create({
                  data: {
                    outletId,
                    inventoryItemId: item.id,
                    kind: 'RECEIPT',
                    quantityDelta: quantity,
                    unitCostSnapshot: unitCost,
                    valueDelta: totalCost,
                    idempotencyKey: movementKeys[index],
                    requestHash,
                    reason: input.reference?.trim() || 'Manual stock receipt',
                    createdById: actorUserId,
                  },
                  include: { inventoryItem: true },
                }),
              );
            }
            await syncStockoutAvailability(tx, outletId, actorUserId);
            return result;
          },
          { isolationLevel: 'Serializable' },
        ),
      );
      return { movements };
    } catch (error) {
      if (this.isUniqueConflict(error)) {
        const raced = await this.prisma.stockMovement.findMany({
          where: { outletId, idempotencyKey: { in: movementKeys } },
          include: { inventoryItem: true },
          orderBy: { idempotencyKey: 'asc' },
        });
        if (
          raced.length === lines.length &&
          raced.every((movement) => movement.requestHash === requestHash)
        ) {
          return { movements: raced };
        }
        if (raced.length) {
          throw new ConflictException(
            'Idempotency key was already used for another receipt',
          );
        }
      }
      throw error;
    }
  }

  async adjustStock(
    outletId: string,
    actorUserId: string,
    inventoryItemId: string,
    input: StockAdjustmentDto,
  ) {
    if (input.quantityDelta === 0) {
      throw new ConflictException('Stock adjustment must change quantity');
    }
    if (input.quantityDelta < 0 && input.unitCostOverride !== undefined) {
      throw new ConflictException(
        'A stock issue uses current weighted average cost; cost override is only allowed for additions',
      );
    }
    const requestHash = this.hash({
      inventoryItemId,
      quantityDelta: input.quantityDelta,
      unitCostOverride: input.unitCostOverride ?? null,
      reason: input.reason.trim(),
    });
    const unique = {
      outletId_idempotencyKey: {
        outletId,
        idempotencyKey: `adjustment:${input.idempotencyKey}`,
      },
    };
    const existing = await this.prisma.stockMovement.findUnique({
      where: unique,
    });
    if (existing) {
      if (existing.requestHash !== requestHash) {
        throw new ConflictException(
          'Idempotency key was already used for another adjustment',
        );
      }
      return existing;
    }

    try {
      return await this.withSerializableRetry(() =>
        this.prisma.$transaction(
          async (tx) => {
            const item = await tx.inventoryItem.findFirst({
              where: { id: inventoryItemId, outletId, isActive: true },
            });
            if (!item) throw new NotFoundException('Inventory item not found');
            if (item.openedShelfLifeDays != null) {
              throw new ConflictException(
                'Use package lifecycle actions to change shelf-life tracked stock',
              );
            }
            const delta = new Prisma.Decimal(input.quantityDelta);
            if (
              item.baseUnit === 'EACH' &&
              !Number.isInteger(input.quantityDelta)
            ) {
              throw new ConflictException(
                'Countable inventory quantity must be an integer',
              );
            }
            const nextQuantity = item.onHand.add(delta);
            const availableBeforeAdjustment = item.onHand.sub(
              item.reservedQuantity,
            );
            if (nextQuantity.lt(item.reservedQuantity)) {
              throw new ConflictException(
                `Stock adjustment cannot reduce physical stock below ${item.reservedQuantity.toString()} reserved`,
              );
            }
            if (
              nextQuantity.isNegative() ||
              (delta.isNegative() && availableBeforeAdjustment.lt(delta.abs()))
            ) {
              throw new ConflictException(
                'Stock adjustment cannot reduce available stock below zero',
              );
            }
            const unitCost = delta.isNegative()
              ? item.averageUnitCost
              : new Prisma.Decimal(
                  input.unitCostOverride ?? item.averageUnitCost,
                );
            const currentValue = item.onHand.mul(item.averageUnitCost);
            const nextValue = currentValue.add(delta.mul(unitCost));
            const nextUnitCost = nextQuantity.isZero()
              ? new Prisma.Decimal(0)
              : nextValue
                  .div(nextQuantity)
                  .toDecimalPlaces(2, Prisma.Decimal.ROUND_HALF_UP);

            const updated = await tx.inventoryItem.updateMany({
              where: {
                id: item.id,
                outletId,
                onHand: item.onHand,
                ...(delta.isNegative()
                  ? { reservedQuantity: { lte: nextQuantity } }
                  : { reservedQuantity: item.reservedQuantity }),
              },
              data: { onHand: nextQuantity, averageUnitCost: nextUnitCost },
            });
            if (updated.count !== 1) {
              throw new ConflictException(
                'Inventory changed while adjusting stock; refresh and try again',
              );
            }
            const movement = await tx.stockMovement.create({
              data: {
                outletId,
                inventoryItemId,
                kind: 'ADJUSTMENT',
                quantityDelta: delta,
                unitCostSnapshot: unitCost,
                valueDelta: delta.mul(unitCost),
                idempotencyKey: `adjustment:${input.idempotencyKey}`,
                requestHash,
                reason: input.reason.trim(),
                createdById: actorUserId,
              },
            });
            await syncStockoutAvailability(tx, outletId, actorUserId);
            return movement;
          },
          { isolationLevel: 'Serializable' },
        ),
      );
    } catch (error) {
      if (this.isUniqueConflict(error)) {
        const raced = await this.prisma.stockMovement.findUnique({
          where: unique,
        });
        if (raced?.requestHash === requestHash) return raced;
      }
      throw error;
    }
  }

  async replaceRecipe(
    outletId: string,
    menuCode: string,
    input: ReplaceRecipeDto,
    role?: 'OWNER' | 'BARISTA',
  ) {
    const menuItem = await this.prisma.menuItem.findFirst({
      where: { code: menuCode, outletId },
      select: {
        id: true,
        name: true,
        inventoryTracked: true,
        modifierGroups: true,
      },
    });
    if (!menuItem) throw new NotFoundException('Menu item not found');
    const existing = await this.prisma.inventoryRecipe.findFirst({
      where: { outletId, menuItemId: menuItem.id },
      select: { id: true, name: true },
    });
    if (existing) {
      await this.validateRecipeLines(outletId, menuItem, input.lines);
      return this.updateRecipe(
        outletId,
        existing.id,
        {
          name: existing.name,
          menuCode,
          lines: input.lines,
          ...(input.components !== undefined
            ? { components: input.components }
            : {}),
        },
        role,
      );
    }
    if (!input.lines.length && !input.components?.length) {
      await this.prisma.menuItem.update({
        where: { id: menuItem.id },
        data: {
          inventoryTracked: false,
          recipeKnown: false,
          recipeUnknownSince: new Date(),
        },
      });
      return [];
    }
    return this.createRecipe(
      outletId,
      {
        name: menuItem.name,
        menuCode,
        lines: input.lines,
        ...(input.components !== undefined
          ? { components: input.components }
          : {}),
      },
      role,
    );
  }

  private endOfExpiryDate(value: Date): Date {
    const end = new Date(value);
    end.setUTCHours(23, 59, 59, 999);
    return end;
  }

  private inventoryCode(name: string): string {
    const readable = name
      .normalize('NFKD')
      .replace(/[\u0300-\u036f]/g, '')
      .toUpperCase()
      .replace(/[^A-Z0-9]+/g, '-')
      .replace(/^-+|-+$/g, '')
      .slice(0, 50);
    const suffix = createHash('sha256')
      .update(`${name}:${Date.now()}:${Math.random()}`)
      .digest('hex')
      .slice(0, 8)
      .toUpperCase();
    return `${readable || 'BAHAN'}-${suffix}`;
  }

  private sanitizeNutrition(
    input: ItemNutritionDto | undefined,
  ): Prisma.JsonObject | undefined {
    if (!input) return undefined;
    const entries = Object.entries(input).filter(
      (entry): entry is [string, string] =>
        typeof entry[1] === 'string' && entry[1].trim().length > 0,
    );
    if (entries.length === 0) return undefined;
    return Object.fromEntries(
      entries.map(([key, value]) => [key, value.trim()]),
    );
  }

  private async hasMenuModifier(
    outletId: string,
    menuItemId: string,
    modifierId: string,
  ): Promise<boolean> {
    const mappings = await this.prisma.menuModifierGroupOption.count({
      where: {
        outletId,
        modifierId,
        isActive: true,
        modifier: { isActive: true },
        menuGroup: {
          menuItemId,
          isActive: true,
          group: { isActive: true },
        },
      },
    });
    if (mappings > 0) return true;
    const menu = await this.prisma.menuItem.findFirst({
      where: { id: menuItemId, outletId },
      select: { modifierGroups: true },
    });
    if (!menu || !Array.isArray(menu.modifierGroups)) return false;
    return menu.modifierGroups.some((group) => {
      if (!group || typeof group !== 'object' || Array.isArray(group))
        return false;
      const options = (group as Prisma.JsonObject).options;
      return (
        Array.isArray(options) &&
        options.some(
          (option) =>
            option &&
            typeof option === 'object' &&
            !Array.isArray(option) &&
            (option as Prisma.JsonObject).id === modifierId,
        )
      );
    });
  }

  private hash(value: unknown): string {
    return createHash('sha256').update(JSON.stringify(value)).digest('hex');
  }

  private isUniqueConflict(error: unknown): boolean {
    return (
      error instanceof Prisma.PrismaClientKnownRequestError &&
      error.code === 'P2002'
    );
  }

  private async withSerializableRetry<T>(
    operation: () => Promise<T>,
  ): Promise<T> {
    for (let attempt = 0; ; attempt += 1) {
      try {
        return await operation();
      } catch (error) {
        const retryable =
          error instanceof Error && 'code' in error && error.code === 'P2034';
        if (!retryable || attempt >= 2) throw error;
      }
    }
  }
}
