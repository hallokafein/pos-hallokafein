import { createHash } from 'node:crypto';
import {
  ConflictException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { Prisma } from '../generated/prisma/client.js';
import { MenuAvailabilitySource } from '../generated/prisma/enums.js';
import { transitionMenuAvailability } from '../menu/menu-availability.js';
import { PrismaService } from '../prisma/prisma.service.js';
import {
  CreateMenuAvailabilityEventDto,
  CreateOperatingExpenseDto,
  CreatePurchaseOrderDto,
  SaveHolidayDto,
  UpdatePurchaseOrderStatusDto,
} from './forecasting-data.dto.js';

@Injectable()
export class ForecastingDataService {
  constructor(private readonly prisma: PrismaService) {}

  listPurchaseOrders(outletId: string) {
    return this.prisma.purchaseOrder.findMany({
      where: { outletId },
      include: {
        supplier: { select: { id: true, code: true, name: true } },
        lines: {
          include: {
            inventoryItem: {
              select: { id: true, code: true, name: true, baseUnit: true },
            },
          },
        },
      },
      orderBy: [{ createdAt: 'desc' }, { id: 'desc' }],
      take: 500,
    });
  }

  async createPurchaseOrder(
    outletId: string,
    userId: string,
    input: CreatePurchaseOrderDto,
  ) {
    const lines = [...input.lines].sort((a, b) =>
      a.inventoryItemId.localeCompare(b.inventoryItemId),
    );
    if (
      new Set(lines.map((line) => line.inventoryItemId)).size !== lines.length
    ) {
      throw new ConflictException(
        'Purchase order cannot contain duplicate inventory items',
      );
    }
    const requestHash = this.hash({
      supplierId: input.supplierId,
      expectedAt: input.expectedAt
        ? new Date(input.expectedAt).toISOString()
        : null,
      orderNumber: input.orderNumber?.trim() || null,
      notes: input.notes?.trim() || null,
      lines,
    });
    const unique = {
      outletId_idempotencyKey: {
        outletId,
        idempotencyKey: input.idempotencyKey,
      },
    };
    const existing = await this.prisma.purchaseOrder.findUnique({
      where: unique,
      include: { lines: true },
    });
    if (existing) {
      if (existing.requestHash !== requestHash)
        throw new ConflictException(
          'Idempotency key was already used for another purchase order',
        );
      return existing;
    }
    const itemIds = lines.map((line) => line.inventoryItemId);
    const [supplier, items] = await Promise.all([
      this.prisma.supplier.findFirst({
        where: { id: input.supplierId, outletId, isActive: true },
      }),
      this.prisma.inventoryItem.findMany({
        where: { outletId, id: { in: itemIds }, isActive: true },
        select: { id: true },
      }),
    ]);
    if (!supplier) throw new NotFoundException('Supplier not found');
    if (items.length !== itemIds.length)
      throw new NotFoundException('Inventory item not found');
    try {
      return await this.prisma.purchaseOrder.create({
        data: {
          // Nested create butuh `connect`, bukan kolom FK mentah.
          outlet: { connect: { id: outletId } },
          supplier: { connect: { id: supplier.id } },
          status: 'DRAFT',
          orderNumber: input.orderNumber?.trim() || null,
          expectedAt: input.expectedAt ? new Date(input.expectedAt) : null,
          notes: input.notes?.trim() || null,
          idempotencyKey: input.idempotencyKey,
          requestHash,
          createdBy: { connect: { id: userId } },
          lines: {
            create: lines.map((line) => ({
              inventoryItemId: line.inventoryItemId,
              quantityOrdered: new Prisma.Decimal(line.quantity),
              unitCost: line.unitCost,
            })),
          },
        },
        include: { lines: true },
      });
    } catch (error) {
      if (this.isUniqueError(error)) {
        const raced = await this.prisma.purchaseOrder.findUnique({
          where: unique,
          include: { lines: true },
        });
        if (raced?.requestHash === requestHash) return raced;
        if (raced)
          throw new ConflictException(
            'Idempotency key was already used for another purchase order',
          );
      }
      throw error;
    }
  }

  async updatePurchaseOrderStatus(
    outletId: string,
    id: string,
    input: UpdatePurchaseOrderStatusDto,
  ) {
    const order = await this.prisma.purchaseOrder.findFirst({
      where: { id, outletId },
    });
    if (!order) throw new NotFoundException('Purchase order not found');
    const allowed: Record<string, string[]> = {
      DRAFT: ['ORDERED', 'CANCELLED'],
      ORDERED: ['CANCELLED'],
      PARTIALLY_RECEIVED: ['CANCELLED'],
      RECEIVED: [],
      CANCELLED: [],
    };
    if (input.status === order.status) return order;
    if (!allowed[order.status]?.includes(input.status)) {
      throw new ConflictException(
        'Purchase order status transition is not allowed; receive stock through inventory receipts and do not mark it received here',
      );
    }
    return this.prisma.purchaseOrder.update({
      where: { id },
      data: {
        status: input.status,
        ...(input.status === 'ORDERED' ? { orderedAt: new Date() } : {}),
      },
      include: { lines: true },
    });
  }

  listHolidays(outletId: string, from?: string, to?: string) {
    return this.prisma.holidayCalendar.findMany({
      where: {
        outletId,
        ...(from || to
          ? {
              date: {
                ...(from
                  ? { gte: new Date(`${from.slice(0, 10)}T00:00:00.000Z`) }
                  : {}),
                ...(to
                  ? { lte: new Date(`${to.slice(0, 10)}T00:00:00.000Z`) }
                  : {}),
              },
            }
          : {}),
      },
      orderBy: [{ date: 'asc' }],
      take: 500,
    });
  }

  async saveHoliday(outletId: string, userId: string, input: SaveHolidayDto) {
    const date = new Date(`${input.date.slice(0, 10)}T00:00:00.000Z`);
    const name = input.name.trim();
    if (!name) throw new ConflictException('Holiday name is required');
    return this.prisma.holidayCalendar.upsert({
      where: { outletId_date: { outletId, date } },
      create: {
        outletId,
        date,
        name,
        isOpen: input.isOpen ?? false,
        notes: input.notes?.trim() || null,
        createdById: userId,
      },
      update: {
        name,
        isOpen: input.isOpen ?? false,
        notes: input.notes?.trim() || null,
      },
    });
  }

  listExpenses(outletId: string, from?: string, to?: string) {
    return this.prisma.operatingExpense.findMany({
      where: {
        outletId,
        ...(from || to
          ? {
              occurredAt: {
                ...(from ? { gte: new Date(from) } : {}),
                ...(to ? { lt: new Date(to) } : {}),
              },
            }
          : {}),
      },
      orderBy: [{ occurredAt: 'desc' }, { id: 'desc' }],
      take: 1000,
    });
  }

  async createExpense(
    outletId: string,
    userId: string,
    input: CreateOperatingExpenseDto,
  ) {
    const occurredAt = new Date(input.occurredAt);
    const category = input.category.trim();
    if (!category) throw new ConflictException('Expense category is required');
    const requestHash = this.hash({
      occurredAt: occurredAt.toISOString(),
      category,
      description: input.description?.trim() || null,
      amount: input.amount,
    });
    const unique = {
      outletId_idempotencyKey: {
        outletId,
        idempotencyKey: input.idempotencyKey,
      },
    };
    const existing = await this.prisma.operatingExpense.findUnique({
      where: unique,
    });
    if (existing) {
      if (existing.requestHash !== requestHash)
        throw new ConflictException(
          'Idempotency key was already used for another expense',
        );
      return existing;
    }
    try {
      return await this.prisma.operatingExpense.create({
        data: {
          outletId,
          createdById: userId,
          occurredAt,
          category,
          description: input.description?.trim() || null,
          amount: input.amount,
          idempotencyKey: input.idempotencyKey,
          requestHash,
        },
      });
    } catch (error) {
      if (this.isUniqueError(error)) {
        const raced = await this.prisma.operatingExpense.findUnique({
          where: unique,
        });
        if (raced?.requestHash === requestHash) return raced;
        if (raced)
          throw new ConflictException(
            'Idempotency key was already used for another expense',
          );
      }
      throw error;
    }
  }

  listAvailability(outletId: string, from?: string, to?: string) {
    const fromAt = from ? new Date(from) : undefined;
    const toAt = to ? new Date(to) : undefined;
    return this.prisma.menuAvailabilityEvent.findMany({
      where: {
        outletId,
        ...(fromAt || toAt
          ? {
              ...(toAt ? { startsAt: { lt: toAt } } : {}),
              ...(fromAt
                ? { OR: [{ endsAt: null }, { endsAt: { gt: fromAt } }] }
                : {}),
            }
          : {}),
      },
      include: { menuItem: { select: { code: true, name: true } } },
      orderBy: [{ startsAt: 'desc' }, { id: 'desc' }],
      take: 1000,
    });
  }

  async createAvailabilityEvent(
    outletId: string,
    userId: string,
    input: CreateMenuAvailabilityEventDto,
  ) {
    const startsAt = new Date();
    const menuItem = await this.prisma.menuItem.findFirst({
      where: { outletId, code: input.menuCode },
    });
    if (!menuItem) throw new NotFoundException('Menu item not found');
    if (input.source !== MenuAvailabilitySource.MANUAL) {
      throw new ConflictException(
        'Only MANUAL availability changes can be submitted by an operator',
      );
    }
    return this.prisma.$transaction(
      async (tx) => {
        const event = await transitionMenuAvailability(tx, {
          outletId,
          menuItemId: menuItem.id,
          isAvailable: input.isAvailable,
          source: 'MANUAL',
          reason: input.reason?.trim() || null,
          actorUserId: userId,
          at: startsAt,
        });
        if (!event) {
          return tx.menuAvailabilityEvent.findFirstOrThrow({
            where: { outletId, menuItemId: menuItem.id, endsAt: null },
            include: { menuItem: { select: { code: true, name: true } } },
          });
        }
        return tx.menuAvailabilityEvent.findFirstOrThrow({
          where: {
            outletId,
            menuItemId: menuItem.id,
            startsAt: event.startsAt,
          },
          include: { menuItem: { select: { code: true, name: true } } },
        });
      },
      { isolationLevel: 'Serializable' },
    );
  }

  async recordPriceHistory(
    outletId: string,
    menuItemId: string,
    price: number,
    tx: Prisma.TransactionClient,
  ) {
    const now = new Date();
    const current = await tx.menuPriceHistory.findFirst({
      where: { outletId, menuItemId, validTo: null },
      orderBy: { validFrom: 'desc' },
    });
    if (current?.price === price) return;
    if (current)
      await tx.menuPriceHistory.update({
        where: { id: current.id },
        data: { validTo: now },
      });
    await tx.menuPriceHistory.create({
      data: { outletId, menuItemId, price, validFrom: now },
    });
  }

  private hash(value: unknown): string {
    return createHash('sha256').update(JSON.stringify(value)).digest('hex');
  }

  private isUniqueError(error: unknown): boolean {
    return (
      error instanceof Prisma.PrismaClientKnownRequestError &&
      error.code === 'P2002'
    );
  }
}
