import {
  ConflictException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { Prisma } from '../generated/prisma/client.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { CreateMenuItemDto, UpdateMenuItemDto } from './menu.dto.js';

@Injectable()
export class MenuService {
  constructor(private readonly prisma: PrismaService) {}

  async list(outletId: string) {
    const items = await this.prisma.menuItem.findMany({
      where: { outletId },
      orderBy: [{ name: 'asc' }, { code: 'asc' }],
    });
    return items.map((item) => this.toClientItem(item));
  }

  async create(outletId: string, input: CreateMenuItemDto) {
    this.assertModifierGroups(input.modifierGroups ?? []);
    try {
      const item = await this.prisma.menuItem.create({
        data: {
          outletId,
          code: input.code.trim(),
          name: input.name.trim(),
          category: input.category?.trim() || 'Menu',
          description: input.description?.trim() ?? '',
          price: input.price,
          accent: input.accent ?? 0xffb8865a,
          targetMarginPercent: input.targetMarginPercent ?? 60,
          modifierGroups: (input.modifierGroups ??
            []) as unknown as Prisma.InputJsonValue,
        },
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
    if (input.modifierGroups !== undefined) {
      this.assertModifierGroups(input.modifierGroups);
    }
    const result = await this.prisma.menuItem.updateMany({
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
        ...(input.modifierGroups !== undefined
          ? {
              modifierGroups:
                input.modifierGroups as unknown as Prisma.InputJsonValue,
            }
          : {}),
      },
    });
    if (!result.count) throw new NotFoundException('Menu item not found');
    const item = await this.prisma.menuItem.findFirstOrThrow({
      where: { code, outletId },
    });
    return this.toClientItem(item);
  }

  async setAvailability(outletId: string, code: string, active: boolean) {
    const result = await this.prisma.menuItem.updateMany({
      where: { code, outletId },
      data: { status: active ? 'ACTIVE' : 'INACTIVE' },
    });
    if (!result.count) throw new NotFoundException('Menu item not found');
    const item = await this.prisma.menuItem.findFirstOrThrow({
      where: { code, outletId },
    });
    return this.toClientItem(item);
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
        (group.required && group.maxSelections < 1) ||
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

  private toClientItem(item: {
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
  }) {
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
      active: item.status === 'ACTIVE',
      category: item.category,
      description: item.description,
      accent: item.accent,
      modifierGroups: item.modifierGroups,
    };
  }

  private isUniqueConstraintError(error: unknown): boolean {
    return (
      error instanceof Prisma.PrismaClientKnownRequestError &&
      error.code === 'P2002'
    );
  }
}
