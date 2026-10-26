import {
  ConflictException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import { Prisma } from '../generated/prisma/client.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { transitionMenuAvailability } from './menu-availability.js';

type ShortageInventoryItem = {
  id: string;
  name: string;
  baseUnit: string;
  onHand: Prisma.Decimal;
  reservedQuantity: Prisma.Decimal;
  isActive: boolean;
};
import {
  AttachModifierGroupDto,
  CreateMenuItemDto,
  CreateModifierGroupDto,
  UpdateMenuItemDto,
  UpdateModifierGroupDto,
} from './menu.dto.js';

@Injectable()
export class MenuService {
  constructor(private readonly prisma: PrismaService) {}

  private readonly modifierMappingInclude = {
    where: { isActive: true, group: { isActive: true } },
    orderBy: { sortOrder: 'asc' as const },
    include: {
      group: {
        include: { options: { where: { isActive: true } } },
      },
      options: {
        where: { isActive: true, modifier: { isActive: true } },
        orderBy: { sortOrder: 'asc' as const },
        include: { modifier: true },
      },
    },
  };

  async list(outletId: string) {
    const items = await this.prisma.menuItem.findMany({
      where: { outletId },
      include: {
        modifierMappings: this.modifierMappingInclude,
        recipeLines: { where: { modifierId: '' }, include: { inventoryItem: true } },
        inventoryRecipes: {
          take: 1,
          include: {
            lines: {
              where: { modifierId: '' },
              include: { inventoryItem: true },
            },
            components: {
              include: {
                componentRecipe: {
                  include: {
                    lines: {
                      where: { modifierId: '' },
                      include: { inventoryItem: true },
                    },
                  },
                },
              },
            },
          },
        },
        recipeSizeVariants: {
          where: { isActive: true },
          orderBy: { sortOrder: 'asc' },
          include: { lines: { include: { inventoryItem: true, componentRecipe: { include: { lines: { include: { inventoryItem: true } } } } } } },
        },
      },
      orderBy: [{ name: 'asc' }, { code: 'asc' }],
    });
    return items.map((item) => {
      const client = this.toClientItem(
        item,
        this.resolveMappedModifierGroups(item),
        (item.recipeSizeVariants ?? []).map((variant) => ({
          id: variant.id,
          name: variant.name,
          sortOrder: variant.sortOrder,
          priceAdjustment: variant.priceAdjustment,
          hpp: variant.manualHpp ?? this.sizeVariantHpp(variant.lines),
        })),
      );
      return {
        ...client,
        stockShortages: this.oneServingShortages(item),
        maxServings: this.maxServings(item),
      };
    });
  }

  async listModifierGroups(outletId: string) {
    const groups = await this.prisma.modifierGroup.findMany({
      where: { outletId },
      include: {
        options: {
          orderBy: { createdAt: 'asc' },
          include: {
            inventoryItem: { select: { id: true, name: true, baseUnit: true } },
          },
        },
        menus: {
          where: { isActive: true },
          select: { menuItem: { select: { code: true, name: true } } },
        },
      },
      orderBy: [{ isActive: 'desc' }, { title: 'asc' }],
    });
    return groups.map((group) => ({
      id: group.id,
      code: group.code,
      title: group.title,
      isActive: group.isActive,
      menuCodes: group.menus.map((mapping) => mapping.menuItem.code),
      menuNames: group.menus.map((mapping) => mapping.menuItem.name),
      options: group.options.map((option) => ({
        id: option.id,
        name: option.name,
        priceAdjustment: option.priceAdjustment,
        inventoryItemId: option.inventoryItemId,
        inventoryItem: option.inventoryItem,
        isActive: option.isActive,
      })),
    }));
  }

  async createModifierGroup(outletId: string, input: CreateModifierGroupDto) {
    const title = input.title.trim();
    const optionNames = input.options.map((option) => option.name.trim());
    if (
      !title ||
      title.length > 120 ||
      optionNames.some((name) => !name || name.length > 120) ||
      new Set(optionNames.map((name) => name.toLocaleLowerCase())).size !==
        optionNames.length
    ) {
      throw new ConflictException(
        'Modifier titles and option names must be unique and non-empty',
      );
    }
    const inventoryItemIds = input.options
      .map((option) => option.inventoryItemId)
      .filter((id): id is string => id !== undefined);
    const inventoryItems = inventoryItemIds.length
      ? await this.prisma.inventoryItem.findMany({
          where: { outletId, isActive: true, id: { in: inventoryItemIds } },
          select: { id: true },
        })
      : [];
    if (inventoryItems.length !== inventoryItemIds.length) {
      throw new NotFoundException('Active inventory item not found');
    }
    const id = randomUUID();
    const group = await this.prisma.modifierGroup.create({
      data: {
        id,
        outletId,
        code: id,
        title,
        options: {
          create: input.options.map((option, index) => ({
            id: randomUUID(),
            code: `option-${index}-${randomUUID()}`,
            name: option.name.trim(),
            priceAdjustment: option.priceAdjustment,
            ...(option.inventoryItemId
              ? { inventoryItemId: option.inventoryItemId }
              : {}),
          })),
        },
      },
      include: { options: true },
    });
    return {
      id: group.id,
      code: group.code,
      title: group.title,
      isActive: group.isActive,
      options: group.options,
    };
  }

  async updateModifierGroup(
    outletId: string,
    id: string,
    input: UpdateModifierGroupDto,
  ) {
    const result = await this.prisma.modifierGroup.updateMany({
      where: { id, outletId },
      data: {
        ...(input.title !== undefined ? { title: input.title.trim() } : {}),
        ...(input.isActive !== undefined ? { isActive: input.isActive } : {}),
      },
    });
    if (!result.count) throw new NotFoundException('Modifier group not found');
    return this.prisma.modifierGroup.findFirstOrThrow({
      where: { id, outletId },
      include: { options: true },
    });
  }

  async attachModifierGroup(
    outletId: string,
    menuCode: string,
    input: AttachModifierGroupDto,
  ) {
    const menu = await this.prisma.menuItem.findFirst({
      where: { outletId, code: menuCode },
      select: { id: true },
    });
    if (!menu) throw new NotFoundException('Menu item not found');
    const group = await this.prisma.modifierGroup.findFirst({
      where: { id: input.groupId, outletId, isActive: true },
      include: { options: { where: { isActive: true } } },
    });
    if (!group) throw new NotFoundException('Active modifier group not found');
    if (input.modifierIds.length > group.options.length) {
      throw new ConflictException(
        'Modifier selection limit exceeds active options',
      );
    }
    const modifierIds = input.modifierIds.map((id) => id.trim());
    const optionIds = new Set(group.options.map((option) => option.id));
    if (
      modifierIds.some((id) => !id) ||
      new Set(modifierIds).size !== modifierIds.length ||
      modifierIds.some((id) => !optionIds.has(id))
    ) {
      throw new ConflictException(
        'Selected options must belong to this active modifier group',
      );
    }
    if (
      input.minSelections > input.maxSelections ||
      input.maxSelections < 1 ||
      input.maxSelections > modifierIds.length ||
      (input.required && input.minSelections < 1)
    ) {
      throw new ConflictException('Invalid modifier selection limits');
    }
    return this.prisma.$transaction(async (tx) => {
      const mapping = await tx.menuModifierGroup.upsert({
        where: {
          outletId_menuItemId_groupId: {
            outletId,
            menuItemId: menu.id,
            groupId: group.id,
          },
        },
        create: {
          outletId,
          menuItemId: menu.id,
          groupId: group.id,
          required: input.required,
          minSelections: input.minSelections,
          maxSelections: input.maxSelections,
          isActive: input.isActive ?? true,
        },
        update: {
          required: input.required,
          minSelections: input.minSelections,
          maxSelections: input.maxSelections,
          isActive: input.isActive ?? true,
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
        (input.priceOverrides ?? []).map((row) => [
          row.modifierId,
          row.priceAdjustmentOverride,
        ]),
      );
      if (
        [...explicitOverrides.keys()].some((id) => !modifierIds.includes(id))
      ) {
        throw new ConflictException(
          'Price overrides must reference selected options in this modifier group',
        );
      }
      await tx.menuModifierGroupOption.deleteMany({
        where: { outletId, menuGroupId: mapping.id },
      });
      await tx.menuModifierGroupOption.createMany({
        data: modifierIds.map((modifierId, sortOrder) => ({
          outletId,
          menuGroupId: mapping.id,
          groupId: group.id,
          modifierId,
          sortOrder,
          priceAdjustmentOverride: explicitOverrides.has(modifierId)
            ? explicitOverrides.get(modifierId)
            : (existingOverrideById.get(modifierId) ?? null),
        })),
      });
      return mapping;
    });
  }

  async detachModifierGroup(
    outletId: string,
    menuCode: string,
    groupId: string,
  ) {
    const mapping = await this.prisma.menuModifierGroup.findFirst({
      where: { outletId, groupId, menuItem: { code: menuCode } },
      select: { id: true },
    });
    if (!mapping)
      throw new NotFoundException('Menu modifier mapping not found');
    await this.prisma.menuModifierGroup.update({
      where: { id_outletId_groupId: { id: mapping.id, outletId, groupId } },
      data: { isActive: false },
    });
    return { archived: true };
  }

  private resolveMappedModifierGroups(item: {
    modifierGroups: Prisma.JsonValue;
    modifierMappings?: Array<{
      group: { id: string; title: string };
      required: boolean;
      minSelections: number;
      maxSelections: number;
      options: Array<{
        sortOrder: number;
        priceAdjustmentOverride: number | null;
        modifier: {
          id: string;
          name: string;
          priceAdjustment: number;
          inventoryItemId: string | null;
        };
      }>;
    }>;
  }) {
    if (item.modifierMappings === undefined) return item.modifierGroups;
    return item.modifierMappings.map((mapping) => ({
      id: mapping.group.id,
      title: mapping.group.title,
      required: mapping.required,
      minSelections: mapping.minSelections,
      maxSelections: mapping.maxSelections,
      options: [...mapping.options]
        .sort((left, right) => left.sortOrder - right.sortOrder)
        .map((row) => ({
          id: row.modifier.id,
          name: row.modifier.name,
          priceAdjustment:
            row.priceAdjustmentOverride ?? row.modifier.priceAdjustment,
          priceAdjustmentOverride: row.priceAdjustmentOverride,
          inventoryItemId: row.modifier.inventoryItemId,
        })),
    }));
  }

  async create(outletId: string, input: CreateMenuItemDto) {
    this.assertModifierGroups(input.modifierGroups ?? []);
    if (input.modifierGroups?.length) {
      throw new ConflictException(
        'Create reusable modifier groups and attach them after creating the menu',
      );
    }
    try {
      const item = await this.prisma.$transaction(async (tx) => {
        const created = await tx.menuItem.create({
          data: {
            outletId,
            code: input.code.trim(),
            name: input.name.trim(),
            category: input.category?.trim() || 'Menu',
            description: input.description?.trim() ?? '',
            price: input.price,
            accent: input.accent ?? 0xffb8865a,
            targetMarginPercent: input.targetMarginPercent ?? 60,
            manualHpp: input.manualHpp ?? null,
            modifierGroups: [],
            recipeKnown: false,
            recipeUnknownSince: new Date(),
          },
        });
        await tx.menuAvailabilityEvent.create({
          data: {
            outletId,
            menuItemId: created.id,
            isAvailable: true,
            source: 'UNKNOWN',
            reason: 'Initial catalog state; prior history unknown',
            startsAt: created.createdAt,
          },
        });
        await tx.menuPriceHistory.create({
          data: {
            outletId,
            menuItemId: created.id,
            price: input.price,
            validFrom: created.createdAt,
          },
        });
        return created;
      });
      return this.toClientItem(item);
    } catch (error) {
      if (this.isUniqueConstraintError(error)) {
        throw new ConflictException('Menu item code already exists');
      }
      throw error;
    }
  }

  async update(outletId: string, code: string, input: UpdateMenuItemDto) {
    if (input.modifierGroups?.length) {
      throw new ConflictException(
        'Use reusable modifier groups instead of editing inline modifier JSON',
      );
    }
    await this.prisma.$transaction(async (tx) => {
      const current = await tx.menuItem.findFirst({
        where: { code, outletId },
        select: { id: true, price: true },
      });
      if (!current) throw new NotFoundException('Menu item not found');
      const result = await tx.menuItem.updateMany({
        where: { code, outletId },
        data: {
          ...(input.name !== undefined ? { name: input.name.trim() } : {}),
          ...(input.category !== undefined
            ? { category: input.category.trim() }
            : {}),
          ...(input.description !== undefined
            ? { description: input.description.trim() }
            : {}),
          ...(input.accent !== undefined ? { accent: input.accent } : {}),
          ...(input.price !== undefined ? { price: input.price } : {}),
          ...(input.targetMarginPercent !== undefined
            ? { targetMarginPercent: input.targetMarginPercent }
            : {}),
          ...(input.manualHpp !== undefined
            ? { manualHpp: input.manualHpp }
            : {}),
        },
      });
      if (!result.count) throw new NotFoundException('Menu item not found');
      if (input.price !== undefined && !current.price.equals(input.price)) {
        const now = new Date();
        await tx.menuPriceHistory.updateMany({
          where: { outletId, menuItemId: current.id, validTo: null },
          data: { validTo: now },
        });
        await tx.menuPriceHistory.create({
          data: {
            outletId,
            menuItemId: current.id,
            price: input.price,
            validFrom: now,
          },
        });
      }
    });
    const item = await this.prisma.menuItem.findFirstOrThrow({
      where: { code, outletId },
      include: { modifierMappings: this.modifierMappingInclude },
    });
    return this.toClientItem(item, this.resolveMappedModifierGroups(item));
  }

  async setAvailability(
    outletId: string,
    code: string,
    active: boolean,
    actorUserId?: string,
  ) {
    const item = await this.prisma.$transaction(async (tx) => {
      const itemBefore = await tx.menuItem.findFirst({
        where: { code, outletId },
        select: { id: true, status: true },
      });
      if (!itemBefore) throw new NotFoundException('Menu item not found');
      if (itemBefore.status !== (active ? 'ACTIVE' : 'INACTIVE')) {
        const latest = await tx.menuAvailabilityEvent.findFirst({
          where: { outletId, menuItemId: itemBefore.id },
          orderBy: [{ startsAt: 'desc' }, { id: 'desc' }],
          select: { isAvailable: true, source: true },
        });
        if (!active && latest?.source === 'STOCK_OUT') {
          throw new ConflictException(
            'Menu is already unavailable due to stockout',
          );
        }
        await transitionMenuAvailability(tx, {
          outletId,
          menuItemId: itemBefore.id,
          isAvailable: active,
          source: 'MANUAL',
          reason: 'Menu status changed by operator',
          actorUserId,
        });
      }
      return tx.menuItem.findFirstOrThrow({
        where: { code, outletId },
        include: {
          modifierMappings: this.modifierMappingInclude,
          recipeSizeVariants: {
            where: { isActive: true },
            orderBy: { sortOrder: 'asc' },
            include: { lines: { include: { inventoryItem: true, componentRecipe: { include: { lines: { include: { inventoryItem: true } } } } } } },
          },
        },
      });
    });
    return this.toClientItem(
      item,
      this.resolveMappedModifierGroups(item),
      (item.recipeSizeVariants ?? []).map((variant) => ({
        id: variant.id,
        name: variant.name,
        sortOrder: variant.sortOrder,
        hpp: variant.manualHpp ?? this.sizeVariantHpp(variant.lines),
      })),
    );
  }

  private assertModifierGroups(
    groups:
      | CreateMenuItemDto['modifierGroups']
      | UpdateMenuItemDto['modifierGroups'],
  ): void {
    const groupIds = new Set<string>();
    const modifierIds = new Set<string>();
    for (const group of groups ?? []) {
      if (
        !group.id.trim() ||
        !group.title.trim() ||
        groupIds.has(group.id.trim())
      ) {
        throw new ConflictException(
          'Menu modifier group identifiers must be unique',
        );
      }
      groupIds.add(group.id.trim());
      if (
        group.minSelections > group.maxSelections ||
        (group.required && group.minSelections < 1) ||
        group.maxSelections > group.options.length
      ) {
        throw new ConflictException(
          `Invalid selection limit for ${group.title}`,
        );
      }
      for (const option of group.options) {
        if (
          !option.id.trim() ||
          !option.name.trim() ||
          modifierIds.has(option.id.trim())
        ) {
          throw new ConflictException(
            'Menu modifier identifiers must be unique',
          );
        }
        modifierIds.add(option.id.trim());
      }
    }
  }

  private sizeVariantHpp(
    lines: Array<{
      quantity: Prisma.Decimal;
      inventoryItem: { averageUnitCost: Prisma.Decimal; isActive: boolean } | null;
      componentRecipe?: {
        lines: Array<{
          modifierId: string;
          quantity: Prisma.Decimal;
          inventoryItem: { averageUnitCost: Prisma.Decimal };
        }>;
      } | null;
    }>,
  ): number {
    return Math.round(
      lines.reduce((sum, line) => {
        if (line.componentRecipe) {
          const subrecipeHpp = line.componentRecipe.lines
            .filter((subLine) => subLine.modifierId === '')
            .reduce(
              (total, subLine) =>
                total +
                subLine.quantity.toNumber() *
                  subLine.inventoryItem.averageUnitCost.toNumber(),
              0,
            );
          return sum + subrecipeHpp * line.quantity.toNumber();
        }
        const unitCost = line.inventoryItem!.averageUnitCost.toNumber();
        if (!line.inventoryItem!.isActive || unitCost <= 0) {
          throw new ConflictException(
            'Size recipe uses an inactive ingredient or missing purchase cost',
          );
        }
        return sum + line.quantity.toNumber() * unitCost;
      }, 0),
    );
  }

  private toClientItem(
    item: {
      id: string;
      code: string;
      name: string;
      category: string;
      description: string;
      accent: number;
      price: Prisma.Decimal;
      status: 'ACTIVE' | 'INACTIVE';
      modifierGroups: Prisma.JsonValue;
      targetMarginPercent: number;
      manualHpp: number | null;
    },
    modifierGroups: unknown = item.modifierGroups,
    sizeVariants: Array<{
      id: string;
      name: string;
      sortOrder: number;
      hpp: number;
    }> = [],
  ) {
    const price = item.price.toNumber();
    if (!Number.isSafeInteger(price) || price < 0 || price > 2147483647) {
      throw new ConflictException('Menu item price must be an integer in IDR');
    }
    return {
      id: item.code,
      code: item.code,
      name: item.name,
      price,
      targetMarginPercent: item.targetMarginPercent,
      manualHpp: item.manualHpp,
      active: item.status === 'ACTIVE',
      category: item.category,
      description: item.description,
      accent: item.accent,
      modifierGroups,
      sizeVariants,
    };
  }

  /**
   * Ingredients whose available stock (on hand minus reserved) cannot cover one
   * serving. One serving is the base recipe, its sub-recipes, and the regular
   * (no size) or first active size, mirroring how an order deducts stock.
   * Quantities for the same ingredient are summed before comparing.
   */
  private servingNeeds(item: {
    inventoryRecipes?: Array<{
      lines: Array<{
        quantity: Prisma.Decimal;
        inventoryItem: ShortageInventoryItem;
      }>;
      components: Array<{
        quantity: Prisma.Decimal;
        componentRecipe: {
          lines: Array<{
            quantity: Prisma.Decimal;
            inventoryItem: ShortageInventoryItem;
          }>;
        };
      }>;
    }>;
    recipeSizeVariants?: Array<{
      lines: Array<{
        quantity: Prisma.Decimal;
        inventoryItem: ShortageInventoryItem | null;
        componentRecipe?: {
          lines: Array<{
            quantity: Prisma.Decimal;
            inventoryItem: ShortageInventoryItem;
          }>;
        } | null;
      }>;
    }>;
  }) {
    const recipe = item.inventoryRecipes?.[0];
    const needs = new Map<string, { item: ShortageInventoryItem; quantity: Prisma.Decimal }>();
    const add = (line: { quantity: Prisma.Decimal; inventoryItem: ShortageInventoryItem | null }, multiplier = new Prisma.Decimal(1)) => {
      if (!line.inventoryItem) return;
      const current = needs.get(line.inventoryItem.id);
      const quantity = new Prisma.Decimal(line.quantity).mul(multiplier);
      needs.set(line.inventoryItem.id, {
        item: line.inventoryItem,
        quantity: current ? current.quantity.add(quantity) : quantity,
      });
    };

    for (const line of recipe?.lines ?? []) add(line);
    for (const component of recipe?.components ?? []) {
      for (const line of component.componentRecipe.lines) {
        add(line, new Prisma.Decimal(component.quantity));
      }
    }
    const size = item.recipeSizeVariants?.[0];
    for (const sizeLine of size?.lines ?? []) {
      if (sizeLine.componentRecipe) {
        for (const line of sizeLine.componentRecipe.lines) {
          add(line, new Prisma.Decimal(sizeLine.quantity));
        }
        continue;
      }
      add(sizeLine);
    }

    return [...needs.values()].filter(({ item: inventory }) => inventory.isActive);
  }

  private oneServingShortages(item: Parameters<MenuService['servingNeeds']>[0]) {
    return this.servingNeeds(item)
      .map(({ item: inventory, quantity }) => {
        const available = inventory.onHand.sub(inventory.reservedQuantity);
        return {
          inventoryItemId: inventory.id,
          name: inventory.name,
          baseUnit: inventory.baseUnit,
          availableQuantity: available.toNumber(),
          requiredQuantity: quantity.toNumber(),
        };
      })
      .filter((line) => line.availableQuantity < line.requiredQuantity);
  }

  /**
   * Full servings the tightest ingredient can still cover. Null when the item
   * has no tracked recipe, so the menu can show that it is not tracked.
   */
  private maxServings(item: Parameters<MenuService['servingNeeds']>[0]): number | null {
    const needs = this.servingNeeds(item);
    if (needs.length === 0) return null;
    let max = Infinity;
    for (const { item: inventory, quantity } of needs) {
      const perServing = quantity.toNumber();
      if (perServing <= 0) continue;
      const available = inventory.onHand.sub(inventory.reservedQuantity).toNumber();
      max = Math.min(max, Math.floor(available / perServing));
    }
    return Number.isFinite(max) ? Math.max(0, max) : null;
  }

  private isUniqueConstraintError(error: unknown): boolean {
    return (
      error instanceof Prisma.PrismaClientKnownRequestError &&
      error.code === 'P2002'
    );
  }
}
