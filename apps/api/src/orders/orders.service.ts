import {
  ConflictException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { createHash } from 'node:crypto';
import { Prisma } from '../generated/prisma/client.js';
import type { OrderChannel } from '../generated/prisma/enums.js';
import { PrismaService } from '../prisma/prisma.service.js';
import {
  CreateFinancialEventDto,
  CreateOrderDto,
  ListOrdersQueryDto,
  QuoteDiscountDto,
} from './order.dto.js';
import { planFifoPackageConsumption } from '../inventory/package-lifecycle.js';

interface RecipeSnapshotLine {
  inventoryItemId: string;
  code: string;
  name: string;
  baseUnit: 'GRAM' | 'MILLILITER' | 'EACH';
  quantity: string;
  unitCostSnapshot: number;
}

interface ServerOrderLine {
  productId: string;
  menuItemId: string;
  sizeVariantId: string | null;
  name: string;
  category: string;
  hpp: number | null;
  quantity: number;
  unitPrice: number;
  total: number;
  discountAmount: number;
  discountPresetIds: string[];
  taxAmount: number;
  modifierIds: string[];
  options: string[];
  recipeSnapshot: RecipeSnapshotLine[];
  menuPriceSnapshot: number;
  modifierIdsSnapshot: string[];
  discountSnapshot: Prisma.InputJsonValue | null;
  taxSnapshot: number;
  recipeVersionId: string | null;
  recipeVersionContentHash: string;
  modifierPriceSnapshot: number;
  modifierSnapshot: Array<{
    id: string;
    name: string;
    priceAdjustment: number;
  }>;
}

interface ServerOrderAmounts {
  subtotal: number;
  discount: number;
  serviceCharge: number;
  tax: number;
  roundingAdjustment: number;
  total: number;
}

interface ResolvedOrder {
  lines: ServerOrderLine[];
  amounts: ServerOrderAmounts;
  amountReceived: number | null;
  change: number | null;
  discountPreset: {
    id: string;
    name: string;
    type: 'PERCENT' | 'FIXED_AMOUNT';
    value: number;
    menuCodes: string[];
  } | null;
  discountPresets: Array<{
    id: string;
    name: string;
    type: 'PERCENT' | 'FIXED_AMOUNT';
    value: number;
    menuCodes: string[];
    amount: number;
  }>;
  serverReceivedAt: Date;
}

export const ORDER_PRICING_POLICY = Object.freeze({
  discountPercent: 0,
  taxPercent: 11,
});
const MAX_ORDER_AMOUNT = 2147483647;

const priceAsIntegerIdr = (price: Prisma.Decimal): number => {
  const amount = price.toNumber();
  if (
    !Number.isSafeInteger(amount) ||
    amount < 0 ||
    amount > MAX_ORDER_AMOUNT
  ) {
    throw new ConflictException('Menu item has an invalid IDR price');
  }
  return amount;
};

const validateModifierPricing = (priceAdjustment: number): void => {
  if (
    !Number.isSafeInteger(priceAdjustment) ||
    priceAdjustment < 0 ||
    priceAdjustment > MAX_ORDER_AMOUNT
  ) {
    throw new ConflictException('Menu modifier has an invalid IDR price');
  }
};

const ensureOrderAmount = (amount: number, label: string): number => {
  if (
    !Number.isSafeInteger(amount) ||
    amount < 0 ||
    amount > MAX_ORDER_AMOUNT
  ) {
    throw new ConflictException(`${label} exceeds the supported IDR limit`);
  }
  return amount;
};

const assertSnapshotMatchesServerAmount = (
  supplied: number | undefined,
  expected: number | null,
  label: string,
): void => {
  if (supplied !== undefined && supplied !== expected) {
    throw new ConflictException(
      `${label} does not match the server-calculated amount`,
    );
  }
};

const roundedPercent = (amount: number, percent: number): number =>
  Math.floor((amount * percent + 50) / 100);

export const roundPayableTotal = (
  amount: number,
): { total: number; adjustment: number } => {
  if (!Number.isSafeInteger(amount) || amount < 0) {
    throw new ConflictException('Order total before rounding is invalid');
  }
  const total = Math.floor((amount + 500) / 1000) * 1000;
  const adjustment = total - amount;
  if (!Number.isSafeInteger(adjustment) || Math.abs(adjustment) > 500) {
    throw new ConflictException('Order rounding adjustment is invalid');
  }
  return { total, adjustment };
};

const orderLevelRoundingRefund = (
  allocations: Prisma.JsonValue,
): number => {
  if (!Array.isArray(allocations)) return 0;
  let total = 0;
  for (const row of allocations) {
    if (!row || typeof row !== 'object' || Array.isArray(row)) continue;
    const adjustment = (row as Prisma.JsonObject).roundingAdjustment;
    if (typeof adjustment === 'number') total += adjustment;
  }
  return total;
};

const orderRoundingRefundAllocation = (adjustment: number) => ({
  orderLineId: null,
  quantity: null,
  roundingAdjustment: adjustment,
  amount: adjustment,
});

const remainingRoundingAdjustment = (
  events: Array<{ type: string; allocations: Prisma.JsonValue }>,
): number =>
  events
    .filter((event) => event.type === 'REFUND')
    .reduce(
      (total, event) => total + orderLevelRoundingRefund(event.allocations),
      0,
    );

const isCompleteQuantityRefund = (
  order: { lines: Array<{ id: string; quantity: number }> },
  selected: Map<string, number>,
  priorEvents: Array<{ type: string; allocations: Prisma.JsonValue }>,
): boolean => {
  const refundedByLine = new Map<string, number>();
  for (const event of priorEvents) {
    if (event.type !== 'REFUND' || !Array.isArray(event.allocations)) continue;
    for (const row of event.allocations) {
      if (!row || typeof row !== 'object' || Array.isArray(row)) continue;
      const allocation = row as Prisma.JsonObject;
      if (
        typeof allocation.orderLineId === 'string' &&
        typeof allocation.quantity === 'number' &&
        allocation.quantity > 0
      ) {
        refundedByLine.set(
          allocation.orderLineId,
          (refundedByLine.get(allocation.orderLineId) ?? 0) +
            allocation.quantity,
        );
      }
    }
  }
  return (
    order.lines.length > 0 &&
    order.lines.every(
      (line) =>
        (refundedByLine.get(line.id) ?? 0) + (selected.get(line.id) ?? 0) >=
        line.quantity,
    )
  );
};

const proportionalRoundingShare = (
  adjustment: number,
  amount: number,
  total: number,
): number => (total > 0 ? Math.trunc((adjustment * amount) / total) : 0);

const calculateOrderAmounts = (subtotal: number): ServerOrderAmounts => {
  ensureOrderAmount(subtotal, 'Order subtotal');
  const discount = roundedPercent(
    subtotal,
    ORDER_PRICING_POLICY.discountPercent,
  );
  const serviceCharge = 0;
  const tax = roundedPercent(
    subtotal - discount,
    ORDER_PRICING_POLICY.taxPercent,
  );
  const rawTotal = ensureOrderAmount(
    subtotal - discount + serviceCharge + tax,
    'Order total before rounding',
  );
  const rounded = roundPayableTotal(rawTotal);
  const total = ensureOrderAmount(rounded.total, 'Order total');
  ensureOrderAmount(discount, 'Order discount');
  ensureOrderAmount(tax, 'Order tax');
  return {
    subtotal,
    discount,
    serviceCharge,
    tax,
    roundingAdjustment: rounded.adjustment,
    total,
  };
};

const stableJson = (value: unknown): string => {
  if (Array.isArray(value)) return `[${value.map(stableJson).join(',')}]`;
  if (value !== null && typeof value === 'object') {
    const object = value as Record<string, unknown>;
    return `{${Object.keys(object)
      .filter((key) => object[key] !== undefined)
      .sort()
      .map((key) => `${JSON.stringify(key)}:${stableJson(object[key])}`)
      .join(',')}}`;
  }
  return JSON.stringify(value);
};

@Injectable()
export class OrdersService {
  constructor(private readonly prisma: PrismaService) {}

  private orderStockRequirements(
    lines: Array<{ recipeSnapshot: Prisma.JsonValue; quantity: number }>,
  ) {
    return lines.map((line) => {
      const requirements = new Map<
        string,
        {
          inventoryItemId: string;
          code: string;
          name: string;
          baseUnit: string;
          quantity: Prisma.Decimal;
        }
      >();
      if (!Array.isArray(line.recipeSnapshot)) return requirements;
      for (const entry of line.recipeSnapshot) {
        if (!entry || typeof entry !== 'object' || Array.isArray(entry)) {
          throw new ConflictException('Order recipe snapshot is invalid');
        }
        const row = entry as Prisma.JsonObject;
        if (
          typeof row.inventoryItemId !== 'string' ||
          typeof row.code !== 'string' ||
          typeof row.name !== 'string' ||
          typeof row.baseUnit !== 'string' ||
          typeof row.quantity !== 'string'
        ) {
          throw new ConflictException('Order recipe snapshot is invalid');
        }
        const quantity = new Prisma.Decimal(row.quantity).mul(line.quantity);
        if (!quantity.gt(0)) {
          throw new ConflictException('Order recipe quantity must be positive');
        }
        const current = requirements.get(row.inventoryItemId);
        requirements.set(row.inventoryItemId, {
          inventoryItemId: row.inventoryItemId,
          code: row.code,
          name: row.name,
          baseUnit: row.baseUnit,
          quantity: (current?.quantity ?? new Prisma.Decimal(0)).add(quantity),
        });
      }
      return requirements;
    });
  }

  async create(outletId: string, input: CreateOrderDto, actorUserId?: string) {
    const idempotencyHash = this.hashOrderRequest(input);
    const uniqueOrder = {
      outletId_idempotencyKey: {
        outletId,
        idempotencyKey: input.idempotencyKey,
      },
    };
    const existing = await this.prisma.order.findUnique({
      where: uniqueOrder,
      include: { lines: true, financialEvents: true },
    });
    if (existing) {
      if (
        existing.idempotencyHash !== idempotencyHash &&
        !this.matchesPersistedRequest(existing, input)
      ) {
        throw new ConflictException(
          'Idempotency key was already used for another order',
        );
      }
      return this.toClientOrder(existing);
    }

    const resolved = await this.resolveOrder(outletId, input);
    try {
      const created = await this.withSerializableRetry(() =>
        this.prisma.$transaction(
          async (tx) => {
            const lineRequirements = this.orderStockRequirements(
              resolved.lines.map((line) => ({
                recipeSnapshot:
                  line.recipeSnapshot as unknown as Prisma.JsonValue,
                quantity: line.quantity,
              })),
            );
            const totalByItem = new Map<
              string,
              {
                inventoryItemId: string;
                name: string;
                quantity: Prisma.Decimal;
              }
            >();
            for (const requirements of lineRequirements) {
              for (const requirement of requirements.values()) {
                const current = totalByItem.get(requirement.inventoryItemId);
                totalByItem.set(requirement.inventoryItemId, {
                  inventoryItemId: requirement.inventoryItemId,
                  name: requirement.name,
                  quantity: (current?.quantity ?? new Prisma.Decimal(0)).add(
                    requirement.quantity,
                  ),
                });
              }
            }
            for (const requirement of [...totalByItem.values()].sort((a, b) =>
              a.inventoryItemId.localeCompare(b.inventoryItemId),
            )) {
              const changed = await tx.$executeRaw`
              UPDATE "inventory_items"
              SET "reserved_quantity" = "reserved_quantity" + ${requirement.quantity},
                  "updated_at" = CURRENT_TIMESTAMP
              WHERE "id" = ${requirement.inventoryItemId}::uuid
                AND "outlet_id" = ${outletId}::uuid
                AND "is_active" = TRUE
                AND "on_hand" - "reserved_quantity" >= ${requirement.quantity}
            `;
              if (changed !== 1) {
                const item = await tx.inventoryItem.findFirst({
                  where: { id: requirement.inventoryItemId, outletId },
                  select: { onHand: true, reservedQuantity: true },
                });
                const available = item
                  ? item.onHand.sub(item.reservedQuantity)
                  : new Prisma.Decimal(0);
                throw new ConflictException(
                  `Insufficient stock for ${requirement.name}: ${available.toString()} available, ${requirement.quantity.toString()} required`,
                );
              }
            }

            const outlet = await tx.outlet.findUniqueOrThrow({
              where: { id: outletId },
              select: { timezone: true },
            });
            const localTime = new Intl.DateTimeFormat('en-CA', {
              timeZone: outlet.timezone,
              year: 'numeric',
              month: '2-digit',
              day: '2-digit',
              hour: '2-digit',
              hourCycle: 'h23',
            }).formatToParts(new Date(input.createdAt));
            const localPart = (type: string) =>
              localTime.find((part) => part.type === type)?.value ?? '00';
            const recipeVersionIds = await Promise.all(
              resolved.lines.map(async (line) => {
                if (!line.menuItemId || line.recipeSnapshot.length === 0)
                  return null;
                const contentHash = line.recipeVersionContentHash;
                const matchingVersion = await tx.menuRecipeVersion.findFirst({
                  where: { outletId, menuItemId: line.menuItemId, contentHash },
                  orderBy: { version: 'desc' },
                  select: { id: true, contentHash: true, validFrom: true },
                });
                if (matchingVersion) return matchingVersion.id;
                const activeVersion = await tx.menuRecipeVersion.findFirst({
                  where: {
                    outletId,
                    menuItemId: line.menuItemId,
                    validTo: null,
                  },
                  orderBy: { version: 'desc' },
                  select: { id: true, contentHash: true, validFrom: true },
                });
                const versionAt = resolved.serverReceivedAt;
                if (activeVersion) {
                  if (activeVersion.validFrom >= versionAt)
                    throw new ConflictException(
                      'An order cannot rewrite a recipe version that already became effective',
                    );
                  await tx.menuRecipeVersion.update({
                    where: { id: activeVersion.id },
                    data: { validTo: versionAt },
                  });
                }
                const version = await tx.menuRecipeVersion.create({
                  data: {
                    outletId,
                    menuItemId: line.menuItemId,
                    contentHash,
                    version:
                      (await tx.menuRecipeVersion.count({
                        where: { outletId, menuItemId: line.menuItemId },
                      })) + 1,
                    validFrom: versionAt,
                    source: 'ORDER_SNAPSHOT',
                    components: {
                      create: line.recipeSnapshot.map((component) => ({
                        inventoryItemId: component.inventoryItemId,
                        ingredientCode: component.code,
                        ingredientName: component.name,
                        baseUnit: component.baseUnit,
                        quantityPerMenu: new Prisma.Decimal(component.quantity),
                        unitCostSnapshot: new Prisma.Decimal(
                          component.unitCostSnapshot,
                        ),
                        modifierIds: line.modifierIds,
                        modifierId: line.modifierIds[0] ?? '',
                        modifierName: line.options.join(', '),
                      })),
                    },
                  },
                  select: { id: true },
                });
                return version.id;
              }),
            );
            const created = await tx.order.create({
              data: {
                outletId,
                ...(actorUserId ? { createdById: actorUserId } : {}),
                idempotencyKey: input.idempotencyKey,
                idempotencyHash,
                createdAt: new Date(input.createdAt),
                timezoneSnapshot: outlet.timezone,
                localDay: `${localPart('year')}-${localPart('month')}-${localPart('day')}`,
                localHour: Number(localPart('hour')) % 24,
                serverReceivedAt: resolved.serverReceivedAt,
                ...(resolved.discountPresets.length > 0
                  ? {
                      ...(resolved.discountPreset
                        ? { discountPresetId: resolved.discountPreset.id }
                        : {}),
                      discountSnapshot: {
                        type: 'AUTOMATIC_PRODUCT_DISCOUNT',
                        amount: resolved.amounts.discount,
                        presets: resolved.discountPresets,
                        acceptedAt: resolved.serverReceivedAt.toISOString(),
                      } as Prisma.InputJsonValue,
                    }
                  : {}),
                paymentMethod: input.paymentMethod,
                channel: (input.channel ?? 'UNKNOWN') as OrderChannel,
                fulfillmentStatus: 'PROCESSING',
                subtotalAmount: resolved.amounts.subtotal,
                discountAmount: resolved.amounts.discount,
                serviceCharge: resolved.amounts.serviceCharge,
                taxAmount: resolved.amounts.tax,
                roundingAdjustment: resolved.amounts.roundingAdjustment,
                totalAmount: resolved.amounts.total,
                amountReceived: resolved.amountReceived,
                changeAmount: resolved.change,
                statusEvents: {
                  create: {
                    outlet: { connect: { id: outletId } },
                    ...(actorUserId
                      ? { actor: { connect: { id: actorUserId } } }
                      : {}),
                    fromStatus: null,
                    toStatus: 'PROCESSING',
                  },
                },
                lines: {
                  create: resolved.lines.map((line) => ({
                    ...(line.menuItemId
                      ? {
                          menuItem: {
                            connect: {
                              id_outletId: { id: line.menuItemId, outletId },
                            },
                          },
                        }
                      : {}),
                    productId: line.productId,
                    name: line.name,
                    quantity: line.quantity,
                    unitPrice: line.unitPrice,
                    total: line.total,
                    discountAmount: line.discountAmount,
                    options: line.options,
                    modifierIds: line.modifierIds,
                    ...(line.sizeVariantId
                      ? { sizeVariantId: line.sizeVariantId }
                      : {}),
                    recipeSnapshot:
                      line.recipeSnapshot as unknown as Prisma.InputJsonValue,
                    categorySnapshot: line.category,
                    hppSnapshot: line.hpp,
                    recipeSnapshotKnown: line.recipeSnapshot.length > 0,
                    menuPriceSnapshot: line.menuPriceSnapshot,
                    modifierIdsSnapshot:
                      line.modifierIdsSnapshot as Prisma.InputJsonValue,
                    discountSnapshot: line.discountSnapshot ?? Prisma.JsonNull,
                    taxSnapshot: line.taxSnapshot,
                    promoCodeSnapshot:
                      line.discountPresetIds.length === 1
                        ? line.discountPresetIds[0]
                        : null,
                    modifierPriceSnapshot: line.modifierPriceSnapshot,
                    modifierSnapshot:
                      line.modifierSnapshot as unknown as Prisma.InputJsonValue,
                    recipeVersion: recipeVersionIds[
                      resolved.lines.indexOf(line)
                    ]
                      ? {
                          connect: {
                            id_outletId: {
                              id: recipeVersionIds[
                                resolved.lines.indexOf(line)
                              ]!,
                              outletId,
                            },
                          },
                        }
                      : undefined,
                  })),
                },
              },
              include: { lines: true, financialEvents: true },
            });
            for (const [index, requirements] of lineRequirements.entries()) {
              const createdLine = created.lines[index];
              const resolvedLine = resolved.lines[index];
              if (resolvedLine.recipeSnapshot.length > 0) {
                await tx.transactionItemComponent.createMany({
                  data: resolvedLine.recipeSnapshot.map((component) => ({
                    outletId,
                    orderLineId: createdLine.id,
                    inventoryItemId: component.inventoryItemId,
                    ingredientCode: component.code,
                    ingredientName: component.name,
                    baseUnit: component.baseUnit,
                    modifierId: resolvedLine.modifierIds[0] ?? '',
                    modifierName: resolvedLine.options.join(', '),
                    modifierIds: resolvedLine.modifierIds,
                    quantityPerMenu: new Prisma.Decimal(component.quantity),
                    totalQuantity: new Prisma.Decimal(component.quantity).mul(
                      resolvedLine.quantity,
                    ),
                    unitCostSnapshot: new Prisma.Decimal(
                      component.unitCostSnapshot,
                    ),
                  })),
                });
              }
              for (const requirement of requirements.values()) {
                await tx.inventoryReservation.create({
                  data: {
                    outletId,
                    orderLineId: createdLine.id,
                    inventoryItemId: requirement.inventoryItemId,
                    quantity: requirement.quantity,
                  },
                });
              }
            }
            return created;
          },
          { isolationLevel: 'Serializable' },
        ),
      );
      return this.toClientOrder({ ...created, lines: created.lines });
    } catch (error) {
      const raced = await this.prisma.order.findUnique({
        where: uniqueOrder,
        include: { lines: true, financialEvents: true },
      });
      if (raced) {
        if (
          raced.idempotencyHash !== idempotencyHash &&
          !this.matchesPersistedRequest(raced, input)
        ) {
          throw new ConflictException(
            'Idempotency key was already used for another order',
          );
        }
        return this.toClientOrder(raced);
      }
      throw error;
    }
  }

  async list(outletId: string, query: ListOrdersQueryDto) {
    if (query.from && query.to && new Date(query.from) >= new Date(query.to)) {
      throw new ConflictException('Order range end must be after its start');
    }
    const limit = Math.min(Math.max(Number(query.limit ?? 100), 1), 500);
    const rows = await this.prisma.order.findMany({
      where: {
        outletId,
        ...(query.from || query.to
          ? {
              createdAt: {
                ...(query.from ? { gte: new Date(query.from) } : {}),
                ...(query.to ? { lt: new Date(query.to) } : {}),
              },
            }
          : {}),
      },
      include: { lines: true, financialEvents: true },
      orderBy: [{ createdAt: 'desc' }, { id: 'desc' }],
      take: limit,
      ...(query.cursor
        ? {
            cursor: {
              outletId_idempotencyKey: {
                outletId,
                idempotencyKey: query.cursor,
              },
            },
            skip: 1,
          }
        : {}),
    });
    return {
      orders: rows.map((row) => this.toClientOrder(row)),
      nextCursor:
        rows.length === limit ? (rows.at(-1)?.idempotencyKey ?? null) : null,
    };
  }

  async updateFulfillment(
    outletId: string,
    id: string,
    status: 'PROCESSING' | 'COMPLETED',
    actorUserId?: string,
  ) {
    if (status === 'PROCESSING') {
      const current = await this.prisma.order.findUnique({
        where: { outletId_idempotencyKey: { outletId, idempotencyKey: id } },
        include: { lines: true, financialEvents: true },
      });
      if (!current) throw new NotFoundException('Order not found');
      if (current.fulfillmentStatus === 'COMPLETED') {
        throw new ConflictException('Completed orders cannot be reopened');
      }
      return this.toClientOrder(current);
    }

    const row = await this.withSerializableRetry(() =>
      this.prisma.$transaction(
        async (tx) => {
          const uniqueOrder = {
            outletId_idempotencyKey: { outletId, idempotencyKey: id },
          };
          const current = await tx.order.findUnique({
            where: uniqueOrder,
            include: { lines: true, financialEvents: true },
          });
          if (!current) throw new NotFoundException('Order not found');
          if (current.fulfillmentStatus === 'COMPLETED') return current;
          if (current.financialEvents.some((event) => event.type === 'VOID')) {
            throw new ConflictException('Voided orders cannot be completed');
          }

          const reservations = await tx.inventoryReservation.findMany({
            where: { outletId, orderLine: { orderId: current.id } },
            orderBy: [{ inventoryItemId: 'asc' }, { orderLineId: 'asc' }],
          });
          const activeByLineItem = new Map(
            reservations
              .filter((reservation) => reservation.status === 'ACTIVE')
              .map((reservation) => [
                `${reservation.orderLineId}:${reservation.inventoryItemId}`,
                reservation,
              ]),
          );
          const hasReservations = reservations.length > 0;
          if (
            hasReservations &&
            reservations.some((reservation) => reservation.status !== 'ACTIVE')
          ) {
            throw new ConflictException(
              'Order stock reservation is inconsistent',
            );
          }

          const changed = await tx.order.updateMany({
            where: {
              outletId,
              idempotencyKey: id,
              fulfillmentStatus: 'PROCESSING',
            },
            data: { fulfillmentStatus: status },
          });
          if (changed.count !== 1) {
            throw new ConflictException(
              'Order fulfillment changed concurrently',
            );
          }

          for (const line of current.lines) {
            const requirements = await this.stockRequirements(
              tx,
              outletId,
              line.recipeSnapshot,
              line.quantity,
            );
            for (const requirement of requirements) {
              const reservation = activeByLineItem.get(
                `${line.id}:${requirement.inventoryItemId}`,
              );
              if (hasReservations && !reservation) {
                throw new ConflictException(
                  `Order stock reservation is missing for ${requirement.name}`,
                );
              }
              if (
                reservation &&
                !reservation.quantity.equals(requirement.quantity)
              ) {
                throw new ConflictException(
                  `Order stock reservation is inconsistent for ${requirement.name}`,
                );
              }
              const tracked = requirement.openedShelfLifeDays != null;
              const inventory = await tx.inventoryItem.findFirst({
                where: {
                  id: requirement.inventoryItemId,
                  outletId,
                  isActive: true,
                },
                select: { onHand: true, reservedQuantity: true },
              });
              const available = inventory
                ? inventory.onHand.sub(inventory.reservedQuantity)
                : new Prisma.Decimal(0);
              const packageAvailable = tracked
                ? await this.unexpiredTrackedStock(
                    tx,
                    outletId,
                    requirement.inventoryItemId,
                  )
                : available;
              if (
                !reservation &&
                (available.lt(requirement.quantity) ||
                  packageAvailable.lt(requirement.quantity))
              ) {
                throw new ConflictException(
                  `Insufficient available stock for ${requirement.name}: ${available.toString()} available, ${requirement.quantity.toString()} required`,
                );
              }
              if (reservation && tracked) {
                const released = await tx.inventoryItem.updateMany({
                  where: {
                    id: requirement.inventoryItemId,
                    outletId,
                    reservedQuantity: { gte: requirement.quantity },
                  },
                  data: {
                    reservedQuantity: { decrement: requirement.quantity },
                  },
                });
                if (released.count !== 1) {
                  throw new ConflictException(
                    `Stock reservation is inconsistent for ${requirement.name}`,
                  );
                }
              }
              if (tracked) {
                await this.consumeTrackedPackages(
                  tx,
                  outletId,
                  actorUserId,
                  id,
                  line.id,
                  requirement,
                );
              } else {
                const inventoryUpdate = await tx.inventoryItem.updateMany({
                  where: {
                    id: requirement.inventoryItemId,
                    outletId,
                    isActive: true,
                    onHand: { gte: requirement.quantity },
                    reservedQuantity: reservation
                      ? { gte: requirement.quantity }
                      : { lte: available.sub(requirement.quantity) },
                  },
                  data: {
                    onHand: { decrement: requirement.quantity },
                    ...(reservation
                      ? {
                          reservedQuantity: { decrement: requirement.quantity },
                        }
                      : {}),
                  },
                });
                if (inventoryUpdate.count !== 1) {
                  throw new ConflictException(
                    `Insufficient stock for ${requirement.name}`,
                  );
                }
              }
              if (reservation) {
                await tx.inventoryReservation.update({
                  where: { id: reservation.id },
                  data: { status: 'CONSUMED' },
                });
                activeByLineItem.delete(
                  `${line.id}:${requirement.inventoryItemId}`,
                );
              }
              await tx.stockMovement.create({
                data: {
                  outletId,
                  inventoryItemId: requirement.inventoryItemId,
                  kind: 'SALE_CONSUMPTION',
                  quantityDelta: requirement.quantity.negated(),
                  unitCostSnapshot: requirement.unitCost,
                  valueDelta: requirement.quantity
                    .mul(requirement.unitCost)
                    .negated(),
                  idempotencyKey: `sale:${id}:line:${line.id}:item:${requirement.inventoryItemId}`,
                  orderLineId: line.id,
                  createdById: actorUserId,
                },
              });
            }
          }

          if (hasReservations && activeByLineItem.size > 0) {
            throw new ConflictException(
              'Order stock reservation was not fully consumed',
            );
          }

          await tx.orderStatusEvent.create({
            data: {
              outletId,
              orderId: current.id,
              actorUserId,
              fromStatus: current.fulfillmentStatus,
              toStatus: 'COMPLETED',
            },
          });
          return tx.order.findUniqueOrThrow({
            where: uniqueOrder,
            include: { lines: true, financialEvents: true },
          });
        },
        { isolationLevel: 'Serializable' },
      ),
    );
    return this.toClientOrder(row);
  }

  async voidOrder(
    outletId: string,
    id: string,
    actorUserId: string,
    input: CreateFinancialEventDto,
  ) {
    return this.recordFinancialEvent(outletId, id, actorUserId, input, 'VOID');
  }

  async refundOrder(
    outletId: string,
    id: string,
    actorUserId: string,
    input: CreateFinancialEventDto,
  ) {
    return this.recordFinancialEvent(
      outletId,
      id,
      actorUserId,
      input,
      'REFUND',
    );
  }

  private async recordFinancialEvent(
    outletId: string,
    id: string,
    actorUserId: string,
    input: CreateFinancialEventDto,
    type: 'VOID' | 'REFUND',
  ) {
    const reason = input.reason.trim();
    const idempotencyKey = input.idempotencyKey.trim();
    if (reason.length < 3 || reason.length > 500) {
      throw new ConflictException('Reason must contain 3 to 500 characters');
    }
    if (!idempotencyKey) {
      throw new ConflictException('Idempotency key is required');
    }
    if (
      type === 'VOID' &&
      (input.amount !== undefined || input.lines !== undefined)
    ) {
      throw new ConflictException(
        'Void events cannot include refund amounts or lines',
      );
    }
    if (
      type === 'REFUND' &&
      input.lines !== undefined &&
      input.lines.length === 0
    ) {
      throw new ConflictException(
        'At least one refund line quantity is required',
      );
    }
    try {
      return await this.withSerializableRetry(() =>
        this.prisma.$transaction(
          async (tx) => {
            const order = await tx.order.findFirst({
              where: { outletId, idempotencyKey: id },
              include: { lines: true, financialEvents: true },
            });
            if (!order) throw new NotFoundException('Order not found');
            const prior = await tx.orderFinancialEvent.findFirst({
              where: { outletId, idempotencyKey },
            });
            if (prior) {
              if (
                prior.orderId !== order.id ||
                prior.type !== type ||
                prior.reason !== reason ||
                (input.amount !== undefined && prior.amount !== input.amount) ||
                (type === 'REFUND' &&
                  (input.lines !== undefined
                    ? !this.sameRefundSelection(input.lines, prior.allocations)
                    : this.hasQuantitySelection(prior.allocations)))
              ) {
                throw new ConflictException(
                  'Idempotency key was already used for another financial event',
                );
              }
              return { ...prior, recordedOnly: type === 'REFUND' };
            }
            const voided = order.financialEvents.some(
              (event) => event.type === 'VOID',
            );
            const refunded = order.financialEvents
              .filter((event) => event.type === 'REFUND')
              .reduce((sum, event) => sum + event.amount, 0);
            let amount: number;
            let allocations: Array<{
              orderLineId: string | null;
              quantity?: number | null;
              grossAmount?: number;
              discountAmount?: number;
              taxAmount?: number;
              serviceCharge?: number;
              netAmount?: number;
              roundingAdjustment?: number;
              amount: number;
            }> = [];

            if (type === 'VOID') {
              if (
                order.fulfillmentStatus !== 'PROCESSING' ||
                voided ||
                refunded > 0
              ) {
                throw new ConflictException(
                  'Only an unrefunded PROCESSING order can be voided once',
                );
              }
              amount = order.totalAmount;
            } else {
              if (voided || order.fulfillmentStatus !== 'COMPLETED') {
                throw new ConflictException(
                  'Only completed, non-voided orders can be refunded',
                );
              }
              const remaining = order.totalAmount - refunded;
              if (input.lines?.length && input.amount !== undefined) {
                throw new ConflictException(
                  'Choose line quantities or an amount, not both',
                );
              }
              if (input.lines) {
                allocations = this.selectedRefundAllocations(
                  order,
                  input.lines,
                  order.financialEvents,
                );
                if (
                  (order.roundingAdjustment ?? 0) !==
                    remainingRoundingAdjustment(order.financialEvents) &&
                  isCompleteQuantityRefund(
                    order,
                    new Map(
                      input.lines.map((line) => [
                        line.orderLineId,
                        line.quantity,
                      ]),
                    ),
                    order.financialEvents,
                  )
                ) {
                  allocations.push(
                    orderRoundingRefundAllocation(
                      (order.roundingAdjustment ?? 0) -
                        remainingRoundingAdjustment(order.financialEvents),
                    ),
                  );
                }
                amount = allocations.reduce(
                  (sum, allocation) => sum + allocation.amount,
                  0,
                );
              } else {
                amount = input.amount ?? remaining;
                allocations = this.allocateRefund(
                  amount,
                  order,
                  order.financialEvents,
                );
              }
              if (
                !Number.isSafeInteger(amount) ||
                amount < 1 ||
                amount > remaining
              ) {
                throw new ConflictException(
                  `Refund exceeds remaining refundable balance of ${remaining} IDR`,
                );
              }
            }

            if (type === 'VOID') {
              const reservations = await tx.inventoryReservation.findMany({
                where: { outletId, orderLine: { orderId: order.id } },
                orderBy: [{ inventoryItemId: 'asc' }, { orderLineId: 'asc' }],
              });
              if (
                reservations.some(
                  (reservation) => reservation.status !== 'ACTIVE',
                )
              ) {
                throw new ConflictException(
                  'Order stock reservation is inconsistent and cannot be released',
                );
              }
              const quantityByItem = new Map<string, Prisma.Decimal>();
              for (const reservation of reservations) {
                quantityByItem.set(
                  reservation.inventoryItemId,
                  (
                    quantityByItem.get(reservation.inventoryItemId) ??
                    new Prisma.Decimal(0)
                  ).add(reservation.quantity),
                );
              }
              for (const [inventoryItemId, quantity] of [
                ...quantityByItem,
              ].sort(([a], [b]) => a.localeCompare(b))) {
                const released = await tx.inventoryItem.updateMany({
                  where: {
                    id: inventoryItemId,
                    outletId,
                    reservedQuantity: { gte: quantity },
                  },
                  data: { reservedQuantity: { decrement: quantity } },
                });
                if (released.count !== 1) {
                  throw new ConflictException(
                    'Stock reservation is inconsistent and cannot be released',
                  );
                }
              }
              if (reservations.length > 0) {
                const changed = await tx.inventoryReservation.updateMany({
                  where: {
                    outletId,
                    id: {
                      in: reservations.map((reservation) => reservation.id),
                    },
                    status: 'ACTIVE',
                  },
                  data: { status: 'RELEASED' },
                });
                if (changed.count !== reservations.length) {
                  throw new ConflictException(
                    'Stock reservation changed while being released',
                  );
                }
              }
            }

            const event = await tx.orderFinancialEvent.create({
              data: {
                outletId,
                orderId: order.id,
                actorUserId,
                type,
                amount,
                currency: order.currency,
                reason,
                paymentMethod: type === 'REFUND' ? order.paymentMethod : null,
                idempotencyKey,
                allocations: allocations as unknown as Prisma.InputJsonValue,
              },
            });
            return {
              ...event,
              recordedOnly: type === 'REFUND',
              remainingRefundable:
                type === 'REFUND' ? order.totalAmount - refunded - amount : 0,
            };
          },
          { isolationLevel: 'Serializable' },
        ),
      );
    } catch (error) {
      if (
        !(error instanceof Error) ||
        !('code' in error) ||
        error.code !== 'P2002'
      ) {
        throw error;
      }
      const raced = await this.prisma.orderFinancialEvent.findFirst({
        where: { outletId, idempotencyKey },
      });
      const racedOrder = await this.prisma.order.findFirst({
        where: { outletId, idempotencyKey: id },
        select: { id: true },
      });
      if (
        !raced ||
        !racedOrder ||
        raced.orderId !== racedOrder.id ||
        raced.type !== type ||
        raced.reason !== reason ||
        (input.amount !== undefined && raced.amount !== input.amount) ||
        (type === 'REFUND' &&
          (input.lines !== undefined
            ? !this.sameRefundSelection(input.lines, raced.allocations)
            : this.hasQuantitySelection(raced.allocations)))
      ) {
        throw new ConflictException(
          'Idempotency key was already used for another financial event',
        );
      }
      return { ...raced, recordedOnly: type === 'REFUND' };
    }
  }

  private sameRefundSelection(
    selected: Array<{ orderLineId: string; quantity: number }>,
    allocations: Prisma.JsonValue,
  ): boolean {
    if (!Array.isArray(allocations)) return false;
    const actual = allocations.flatMap((row) => {
      if (!row || typeof row !== 'object' || Array.isArray(row)) return [];
      const item = row as Prisma.JsonObject;
      return typeof item.orderLineId === 'string' &&
        typeof item.quantity === 'number' &&
        item.quantity > 0
        ? [{ orderLineId: item.orderLineId, quantity: item.quantity }]
        : [];
    });
    if (
      selected.length === 0 ||
      new Set(selected.map((line) => line.orderLineId)).size !== selected.length
    )
      return false;
    const normalize = (
      items: Array<{ orderLineId: string; quantity: number }>,
    ) =>
      items.slice().sort((a, b) => a.orderLineId.localeCompare(b.orderLineId));
    return (
      JSON.stringify(normalize(selected)) === JSON.stringify(normalize(actual))
    );
  }

  private hasQuantitySelection(allocations: Prisma.JsonValue): boolean {
    return (
      Array.isArray(allocations) &&
      allocations.some(
        (row) =>
          row !== null &&
          typeof row === 'object' &&
          !Array.isArray(row) &&
          typeof (row as Prisma.JsonObject).quantity === 'number' &&
          ((row as Prisma.JsonObject).quantity as number) > 0,
      )
    );
  }

  private financialLineValues(order: {
    discountAmount: number;
    taxAmount: number;
    serviceCharge: number;
    lines: Array<{
      id: string;
      total: number;
      quantity: number;
      discountAmount?: number | null;
    }>;
  }) {
    const distribute = (total: number, weights: number[]): number[] => {
      const denominator = weights.reduce((sum, weight) => sum + weight, 0);
      if (weights.length === 0) return [];
      let allocated = 0;
      return weights.map((weight, index) => {
        const value =
          index === weights.length - 1
            ? total - allocated
            : denominator === 0
              ? 0
              : Math.floor((total * weight) / denominator);
        allocated += value;
        return value;
      });
    };
    const gross = order.lines.map((line) => line.total);
    const hasSnapshot = order.lines.every(
      (line) => line.discountAmount != null,
    );
    const discounts = hasSnapshot
      ? order.lines.map((line) => line.discountAmount!)
      : distribute(order.discountAmount, gross);
    if (discounts.some((value, index) => value < 0 || value > gross[index])) {
      throw new ConflictException('Order line discount snapshot is invalid');
    }
    if (
      discounts.reduce((sum, value) => sum + value, 0) !== order.discountAmount
    ) {
      throw new ConflictException(
        'Order line discount snapshots do not reconcile',
      );
    }
    const taxes = distribute(
      order.taxAmount,
      gross.map((value, index) => value - discounts[index]),
    );
    const serviceCharges = distribute(order.serviceCharge, gross);
    const net = gross.map(
      (value, index) =>
        value - discounts[index] + taxes[index] + serviceCharges[index],
    );
    return { gross, discounts, taxes, serviceCharges, net };
  }

  private selectedRefundAllocations(
    order: {
      subtotalAmount: number;
      roundingAdjustment?: number;
      lines: Array<{
        id: string;
        total: number;
        quantity: number;
        discountAmount?: number | null;
      }>;
      discountAmount: number;
      taxAmount: number;
      serviceCharge: number;
      totalAmount: number;
    },
    selectedLines: Array<{ orderLineId: string; quantity: number }>,
    priorEvents: Array<{ type: string; allocations: Prisma.JsonValue }>,
  ): Array<{
    orderLineId: string | null;
    quantity: number | null;
    grossAmount?: number;
    discountAmount?: number;
    taxAmount?: number;
    serviceCharge?: number;
    netAmount?: number;
    roundingAdjustment?: number;
    amount: number;
  }> {
    if (
      priorEvents.some(
        (event) =>
          event.type === 'REFUND' &&
          Array.isArray(event.allocations) &&
          event.allocations.some(
            (allocation) =>
              allocation !== null &&
              typeof allocation === 'object' &&
              !Array.isArray(allocation) &&
              (allocation as Prisma.JsonObject).quantity == null,
          ),
      )
    ) {
      throw new ConflictException(
        'Quantity-based refunds cannot follow a refund recorded only by amount',
      );
    }
    const selectedById = new Map(
      selectedLines.map((line) => [line.orderLineId, line.quantity]),
    );
    if (selectedById.size !== selectedLines.length) {
      throw new ConflictException('Refund line selections must be unique');
    }
    const { gross, discounts, taxes, serviceCharges, net } =
      this.financialLineValues(order);
    if (
      gross.reduce((sum, value) => sum + value, 0) !== order.subtotalAmount ||
      net.reduce((sum, value) => sum + value, 0) !==
        order.totalAmount - (order.roundingAdjustment ?? 0)
    ) {
      throw new ConflictException(
        'Order line totals cannot support refund allocation',
      );
    }
    if (
      [...selectedById.keys()].some(
        (id) => !order.lines.some((line) => line.id === id),
      )
    ) {
      throw new ConflictException(
        'Refund selection references an unknown order line',
      );
    }

    const priorByLine = new Map<
      string,
      {
        quantity: number;
        grossAmount: number;
        discountAmount: number;
        taxAmount: number;
        serviceCharge: number;
      }
    >();
    for (const event of priorEvents) {
      if (event.type !== 'REFUND' || !Array.isArray(event.allocations))
        continue;
      for (const allocation of event.allocations) {
        if (
          !allocation ||
          typeof allocation !== 'object' ||
          Array.isArray(allocation)
        )
          continue;
        const row = allocation as Prisma.JsonObject;
        if (
          typeof row.orderLineId !== 'string' ||
          typeof row.quantity !== 'number' ||
          row.quantity <= 0
        )
          continue;
        const prior = priorByLine.get(row.orderLineId) ?? {
          quantity: 0,
          grossAmount: 0,
          discountAmount: 0,
          taxAmount: 0,
          serviceCharge: 0,
        };
        prior.quantity += row.quantity;
        for (const field of [
          'grossAmount',
          'discountAmount',
          'taxAmount',
          'serviceCharge',
        ] as const) {
          if (typeof row[field] === 'number') prior[field] += row[field];
        }
        priorByLine.set(row.orderLineId, prior);
      }
    }

    const lineAllocations = order.lines.map((line, index) => {
      const quantity = selectedById.get(line.id) ?? 0;
      const prior = priorByLine.get(line.id) ?? {
        quantity: 0,
        grossAmount: 0,
        discountAmount: 0,
        taxAmount: 0,
        serviceCharge: 0,
      };
      const remainingQuantity = line.quantity - prior.quantity;
      if (quantity < 0 || quantity > remainingQuantity) {
        throw new ConflictException(
          `Refund quantity exceeds remaining quantity for line ${line.id}`,
        );
      }
      if (quantity === 0) {
        return {
          orderLineId: line.id,
          quantity,
          grossAmount: 0,
          discountAmount: 0,
          taxAmount: 0,
          serviceCharge: 0,
          netAmount: 0,
          amount: 0,
        };
      }
      const component = (original: number, previouslyAllocated: number) =>
        quantity === remainingQuantity
          ? original - previouslyAllocated
          : Math.floor((original * quantity) / line.quantity);
      const grossAmount = component(gross[index], prior.grossAmount);
      const discountAmount = component(discounts[index], prior.discountAmount);
      const taxAmount = component(taxes[index], prior.taxAmount);
      const serviceCharge = component(
        serviceCharges[index],
        prior.serviceCharge,
      );
      const netAmount =
        grossAmount - discountAmount + taxAmount + serviceCharge;
      return {
        orderLineId: line.id,
        quantity,
        grossAmount,
        discountAmount,
        taxAmount,
        serviceCharge,
        netAmount,
        amount: netAmount,
      };
    });
    return lineAllocations;
  }

  private allocateRefund(
    amount: number,
    order: {
      subtotalAmount: number;
      discountAmount: number;
      taxAmount: number;
      serviceCharge: number;
      roundingAdjustment?: number;
      totalAmount: number;
      lines: Array<{ id: string; total: number; quantity: number }>;
    },
    priorEvents: Array<{
      type: string;
      amount: number;
      allocations: Prisma.JsonValue;
    }>,
  ): Array<{
    orderLineId: string | null;
    quantity: null;
    grossAmount?: number;
    discountAmount?: number;
    taxAmount?: number;
    serviceCharge?: number;
    netAmount?: number;
    roundingAdjustment?: number;
    amount: number;
  }> {
    const { gross, net } = this.financialLineValues(order);
    if (
      amount < 1 ||
      amount > MAX_ORDER_AMOUNT ||
      gross.reduce((sum, value) => sum + value, 0) !== order.subtotalAmount ||
      net.reduce((sum, value) => sum + value, 0) !==
        order.totalAmount - (order.roundingAdjustment ?? 0)
    ) {
      throw new ConflictException(
        'Order line totals cannot support refund allocation',
      );
    }
    const roundingAdjustment = order.roundingAdjustment ?? 0;
    const priorRoundingRefund = remainingRoundingAdjustment(priorEvents);
    const remainingAdjustment = roundingAdjustment - priorRoundingRefund;
    if (Math.abs(remainingAdjustment) > 500) {
      throw new ConflictException('Order rounding refund allocation is invalid');
    }
    const remainingBalance =
      order.totalAmount -
      priorEvents
        .filter((event) => event.type === 'REFUND')
        .reduce((sum, event) => sum + event.amount, 0);
    const adjustmentRefund =
      amount === remainingBalance
        ? remainingAdjustment
        : Math.max(
            Math.min(
              proportionalRoundingShare(
                roundingAdjustment,
                amount,
                order.totalAmount,
              ),
              Math.max(remainingAdjustment, 0),
            ),
            Math.min(remainingAdjustment, 0),
          );
    const rawRefundAmount = amount - adjustmentRefund;
    const rawOrderTotal = order.totalAmount - roundingAdjustment;
    let allocatedNet = 0;
    const refundValues = order.lines.map((line, index) => {
      const value =
        index === order.lines.length - 1
          ? rawRefundAmount - allocatedNet
          : rawOrderTotal === 0
            ? 0
            : Math.floor((rawRefundAmount * net[index]) / rawOrderTotal);
      allocatedNet += value;
      return value;
    });
    const allocateComponent = (total: number): number[] => {
      const target =
        rawOrderTotal === 0
          ? 0
          : Math.floor((total * rawRefundAmount) / rawOrderTotal);
      const positive = refundValues
        .map((value, index) => (value > 0 ? index : -1))
        .filter((index) => index >= 0);
      let allocated = 0;
      return refundValues.map((value, index) => {
        if (value === 0 || positive.length === 0) return 0;
        const finalPositive = index === positive[positive.length - 1];
        const share = finalPositive
          ? target - allocated
          : Math.floor((target * value) / rawRefundAmount);
        allocated += share;
        return share;
      });
    };
    const discountAllocations = allocateComponent(order.discountAmount);
    const taxAllocations = allocateComponent(order.taxAmount);
    const serviceAllocations = allocateComponent(order.serviceCharge);
    const allocations: Array<{
      orderLineId: string | null;
      quantity: null;
      grossAmount?: number;
      discountAmount?: number;
      taxAmount?: number;
      serviceCharge?: number;
      netAmount?: number;
      roundingAdjustment?: number;
      amount: number;
    }> = order.lines.map((line, index) => {
      const netAmount = refundValues[index];
      const discountAmount = discountAllocations[index];
      const taxAmount = taxAllocations[index];
      const serviceCharge = serviceAllocations[index];
      return {
        orderLineId: line.id,
        quantity: null,
        grossAmount: netAmount + discountAmount - taxAmount - serviceCharge,
        discountAmount,
        taxAmount,
        serviceCharge,
        netAmount,
        amount: netAmount,
      };
    });
    if (adjustmentRefund !== 0) {
      allocations.push(orderRoundingRefundAllocation(adjustmentRefund));
    }
    return allocations;
  }

  async calculateDiscount(outletId: string, input: QuoteDiscountDto) {
    const resolved = await this.resolveOrder(outletId, {
      idempotencyKey: 'discount-quote',
      createdAt: new Date().toISOString(),
      paymentMethod: 'QRIS' as CreateOrderDto['paymentMethod'],
      lines: input.lines as CreateOrderDto['lines'],
    });
    return {
      ...resolved.amounts,
      discountPreset: resolved.discountPreset,
      appliedPresets: resolved.discountPresets,
      lines: resolved.lines.map((line) => ({
        productId: line.productId,
        quantity: line.quantity,
        total: line.total,
        discountAmount: line.discountAmount,
      })),
    };
  }

  private async stockRequirements(
    tx: Prisma.TransactionClient,
    outletId: string,
    snapshot: Prisma.JsonValue,
    quantity: number,
  ) {
    if (!Array.isArray(snapshot)) return [];
    const byInventoryItem = new Map<
      string,
      { inventoryItemId: string; name: string; quantity: Prisma.Decimal }
    >();
    for (const entry of snapshot) {
      if (!entry || typeof entry !== 'object' || Array.isArray(entry)) {
        throw new ConflictException('Order recipe snapshot is invalid');
      }
      const row = entry as Prisma.JsonObject;
      if (
        typeof row.inventoryItemId !== 'string' ||
        typeof row.name !== 'string' ||
        typeof row.quantity !== 'string'
      ) {
        throw new ConflictException('Order recipe snapshot is invalid');
      }
      const requiredQuantity = new Prisma.Decimal(row.quantity).mul(quantity);
      const existing = byInventoryItem.get(row.inventoryItemId);
      byInventoryItem.set(row.inventoryItemId, {
        inventoryItemId: row.inventoryItemId,
        name: row.name,
        quantity: (existing?.quantity ?? new Prisma.Decimal(0)).add(
          requiredQuantity,
        ),
      });
    }
    const items = await tx.inventoryItem.findMany({
      where: {
        id: { in: [...byInventoryItem.keys()] },
        outletId,
        isActive: true,
      },
      select: {
        id: true,
        name: true,
        averageUnitCost: true,
        openedShelfLifeDays: true,
        packageQuantity: true,
        baseUnit: true,
      },
    });
    const itemById = new Map(items.map((item) => [item.id, item]));
    return [...byInventoryItem.values()].map((requirement) => {
      const item = itemById.get(requirement.inventoryItemId);
      if (!item) {
        throw new ConflictException(
          `Inventory item ${requirement.name} no longer exists`,
        );
      }
      return {
        ...requirement,
        unitCost: item.averageUnitCost,
        openedShelfLifeDays: item.openedShelfLifeDays,
        packageQuantity: item.packageQuantity,
        baseUnit: item.baseUnit,
      };
    });
  }

  private async unexpiredTrackedStock(
    tx: Prisma.TransactionClient,
    outletId: string,
    inventoryItemId: string,
  ): Promise<Prisma.Decimal> {
    const now = new Date();
    const [opened, sealed] = await Promise.all([
      tx.openedInventoryPackage.aggregate({
        where: {
          outletId,
          inventoryItemId,
          status: 'OPEN',
          useByAt: { gt: now },
          remainingQuantity: { gt: 0 },
        },
        _sum: { remainingQuantity: true },
      }),
      tx.inventoryPackageLot.findMany({
        where: {
          outletId,
          inventoryItemId,
          sealedCount: { gt: 0 },
          OR: [
            { supplierExpiresAt: null },
            { supplierExpiresAt: { gte: now } },
          ],
        },
        select: { packageQuantity: true, sealedCount: true },
      }),
    ]);
    return (opened._sum.remainingQuantity ?? new Prisma.Decimal(0)).add(
      sealed.reduce(
        (total, lot) => total.add(lot.packageQuantity.mul(lot.sealedCount)),
        new Prisma.Decimal(0),
      ),
    );
  }

  private async consumeTrackedPackages(
    tx: Prisma.TransactionClient,
    outletId: string,
    actorUserId: string | undefined,
    orderId: string,
    orderLineId: string,
    requirement: {
      inventoryItemId: string;
      name: string;
      quantity: Prisma.Decimal;
      unitCost: Prisma.Decimal;
      openedShelfLifeDays: number | null;
      packageQuantity: Prisma.Decimal | null;
      baseUnit: string;
    },
  ) {
    const now = new Date();
    const expiredOpened = await tx.openedInventoryPackage.findMany({
      where: {
        outletId,
        inventoryItemId: requirement.inventoryItemId,
        status: 'OPEN',
        remainingQuantity: { gt: 0 },
        useByAt: { lte: now },
      },
    });
    const expiredLots = await tx.inventoryPackageLot.findMany({
      where: {
        outletId,
        inventoryItemId: requirement.inventoryItemId,
        sealedCount: { gt: 0 },
        supplierExpiresAt: { lt: now },
      },
    });
    let expiredQuantity = new Prisma.Decimal(0);
    for (const pkg of expiredOpened) {
      expiredQuantity = expiredQuantity.add(pkg.remainingQuantity);
      await tx.openedInventoryPackage.update({
        where: { id: pkg.id },
        data: {
          remainingQuantity: 0,
          status: 'EXPIRED',
          discardedAt: now,
          discardReason: 'Expired before sale',
        },
      });
      await tx.stockMovement.create({
        data: {
          outletId,
          inventoryItemId: requirement.inventoryItemId,
          kind: 'WASTE',
          quantityDelta: pkg.remainingQuantity.negated(),
          unitCostSnapshot: requirement.unitCost,
          valueDelta: pkg.remainingQuantity.mul(requirement.unitCost).negated(),
          idempotencyKey: `expiry:opened:${pkg.id}`,
          requestHash: null,
          reason: 'Expired opened package',
          createdById: actorUserId,
        },
      });
    }
    for (const lot of expiredLots) {
      const quantity = lot.packageQuantity.mul(lot.sealedCount);
      expiredQuantity = expiredQuantity.add(quantity);
      await tx.inventoryPackageLot.update({
        where: { id: lot.id },
        data: { sealedCount: 0 },
      });
      await tx.stockMovement.create({
        data: {
          outletId,
          inventoryItemId: requirement.inventoryItemId,
          kind: 'WASTE',
          quantityDelta: quantity.negated(),
          unitCostSnapshot: requirement.unitCost,
          valueDelta: quantity.mul(requirement.unitCost).negated(),
          idempotencyKey: `expiry:sealed:${lot.id}`,
          requestHash: null,
          reason: 'Expired sealed package',
          createdById: actorUserId,
        },
      });
    }

    const opened = await tx.openedInventoryPackage.findMany({
      where: {
        outletId,
        inventoryItemId: requirement.inventoryItemId,
        status: 'OPEN',
        useByAt: { gt: now },
        remainingQuantity: { gt: 0 },
      },
      orderBy: [{ useByAt: 'asc' }, { openedAt: 'asc' }],
    });
    const sealed = await tx.inventoryPackageLot.findMany({
      where: {
        outletId,
        inventoryItemId: requirement.inventoryItemId,
        sealedCount: { gt: 0 },
        OR: [{ supplierExpiresAt: null }, { supplierExpiresAt: { gte: now } }],
      },
      orderBy: [{ supplierExpiresAt: 'asc' }, { receivedAt: 'asc' }],
    });
    let consumption: ReturnType<typeof planFifoPackageConsumption>;
    try {
      consumption = planFifoPackageConsumption(
        requirement.quantity,
        opened,
        sealed,
      );
    } catch {
      throw new ConflictException(
        `Insufficient unexpired stock for ${requirement.name}`,
      );
    }

    for (const consumed of consumption.opened) {
      await tx.openedInventoryPackage.update({
        where: { id: consumed.id },
        data: {
          remainingQuantity: consumed.remaining,
          ...(consumed.remaining.isZero() ? { status: 'EMPTY' as const } : {}),
        },
      });
    }
    const openedPerLot = new Map<string, number>();
    const sealedLotsById = new Map(sealed.map((lot) => [lot.id, lot]));
    for (const consumed of consumption.sealed) {
      const sourceLot = sealedLotsById.get(consumed.lotId);
      if (!sourceLot) {
        throw new ConflictException(
          'Package consumption references an unknown lot',
        );
      }
      const openedAt = new Date();
      const useByAt = new Date(
        openedAt.getTime() + requirement.openedShelfLifeDays! * 86400000,
      );
      await tx.openedInventoryPackage.create({
        data: {
          outletId,
          inventoryItemId: requirement.inventoryItemId,
          lotId: consumed.lotId,
          originalQuantity: sourceLot.packageQuantity,
          remainingQuantity: consumed.remaining,
          status: consumed.remaining.isZero() ? 'EMPTY' : 'OPEN',
          discardReason: consumed.remaining.isZero()
            ? 'Package empty after sale consumption'
            : null,
          openedById: actorUserId ?? null,
          idempotencyKey: `sale-open:${orderId}:${orderLineId}:${requirement.inventoryItemId}:${consumed.lotId}:${consumed.packageIndex}`,
          openedAt,
          useByAt,
        },
      });
      openedPerLot.set(
        consumed.lotId,
        (openedPerLot.get(consumed.lotId) ?? 0) + 1,
      );
    }
    for (const [lotId, count] of openedPerLot) {
      await tx.inventoryPackageLot.update({
        where: { id: lotId },
        data: { sealedCount: { decrement: count } },
      });
    }
    const totalReduction = expiredQuantity.add(requirement.quantity);
    const changed = await tx.inventoryItem.updateMany({
      where: {
        id: requirement.inventoryItemId,
        outletId,
        isActive: true,
        onHand: { gte: totalReduction },
      },
      data: { onHand: { decrement: totalReduction } },
    });
    if (changed.count !== 1) {
      throw new ConflictException(
        `Stock package total is inconsistent for ${requirement.name}`,
      );
    }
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

  private matchesPersistedRequest(
    row: {
      createdAt: Date;
      paymentMethod: 'CASH' | 'QRIS';
      amountReceived: number | null;
      discountPresetId?: string | null;
      lines: Array<{
        productId: string;
        quantity: number;
        options: unknown;
        modifierIds: Prisma.JsonValue;
        sizeVariantId?: string | null;
      }>;
    },
    input: CreateOrderDto,
  ): boolean {
    if (
      row.createdAt.toISOString() !== new Date(input.createdAt).toISOString() ||
      row.paymentMethod !== input.paymentMethod ||
      (input.paymentMethod === 'CASH' &&
        row.amountReceived !== input.amountReceived) ||
      row.lines.length !== input.lines.length
    ) {
      return false;
    }
    const canonical = (
      lines: Array<{
        productId: string;
        quantity: number;
        options?: unknown;
        modifierIds?: unknown;
        sizeVariantId?: string | null;
      }>,
    ) =>
      lines
        .map((line) =>
          stableJson({
            productId: line.productId,
            quantity: line.quantity,
            sizeVariantId: line.sizeVariantId ?? null,
            options: Array.isArray(line.options)
              ? [...line.options].sort()
              : [],
            modifierIds: Array.isArray(line.modifierIds)
              ? [...line.modifierIds].sort()
              : [],
          }),
        )
        .sort();
    const persisted = canonical(row.lines);
    const requested = canonical(input.lines);
    if (persisted.every((line, index) => line === requested[index]))
      return true;
    const legacyRequested = canonical(input.lines);
    const legacyPersisted = canonical(
      row.lines.map((line) => ({
        ...line,
        modifierIds: [],
      })),
    );
    return legacyPersisted.every(
      (line, index) => line === legacyRequested[index],
    );
  }

  private hashOrderRequest(input: CreateOrderDto): string {
    const request = {
      idempotencyKey: input.idempotencyKey,
      createdAt: input.createdAt,
      paymentMethod: input.paymentMethod,
      amountReceived:
        input.paymentMethod === 'CASH' ? input.amountReceived : null,
      lines: input.lines.map((line) => ({
        productId: line.productId,
        quantity: line.quantity,
        sizeVariantId: line.sizeVariantId ?? null,
        modifierIds:
          line.modifierIds && line.modifierIds.length > 0
            ? [...line.modifierIds].sort()
            : null,
        options:
          line.modifierIds && line.modifierIds.length > 0
            ? null
            : [...(line.options ?? [])].sort(),
      })),
    };
    return createHash('sha256').update(stableJson(request)).digest('hex');
  }

  private sizeVariantHpp(
    lines: Array<{
      quantity: Prisma.Decimal | number;
      inventoryItem: {
        averageUnitCost: Prisma.Decimal | number;
        isActive: boolean;
      } | null;
      componentRecipe?: {
        lines: Array<{
          modifierId: string;
          quantity: Prisma.Decimal | number;
          inventoryItem: { averageUnitCost: Prisma.Decimal | number };
        }>;
      } | null;
    }>,
  ): number {
    if (
      lines.some(
        (line) =>
          line.inventoryItem != null &&
          (!line.inventoryItem.isActive ||
            Number(line.inventoryItem.averageUnitCost) <= 0),
      )
    ) {
      throw new ConflictException(
        'Ukuran menggunakan bahan nonaktif atau tanpa biaya pembelian valid.',
      );
    }
    const hpp = Math.round(
      lines.reduce((sum, line) => {
        if (line.componentRecipe) {
          const subrecipeHpp = line.componentRecipe.lines
            .filter((subLine) => subLine.modifierId === '')
            .reduce(
              (total, subLine) =>
                total +
                Number(subLine.quantity) *
                  Number(subLine.inventoryItem.averageUnitCost),
              0,
            );
          return sum + subrecipeHpp * Number(line.quantity);
        }
        return (
          sum +
          Number(line.quantity) * Number(line.inventoryItem!.averageUnitCost)
        );
      }, 0),
    );
    return ensureOrderAmount(hpp, 'Size HPP');
  }

  private async resolveOrder(
    outletId: string,
    input: CreateOrderDto,
  ): Promise<ResolvedOrder> {
    const productIds = [...new Set(input.lines.map((line) => line.productId))];
    const products = await this.prisma.menuItem.findMany({
      where: { outletId, code: { in: productIds }, status: 'ACTIVE' },
      include: {
        modifierMappings: {
          where: { isActive: true, group: { isActive: true } },
          orderBy: { sortOrder: 'asc' },
          include: {
            group: { include: { options: { where: { isActive: true } } } },
            options: {
              where: { isActive: true, modifier: { isActive: true } },
              orderBy: { sortOrder: 'asc' },
              include: { modifier: true },
            },
          },
        },
        inventoryRecipes: {
          include: {
            sizes: {
              orderBy: { sortOrder: 'asc' },
              include: { lines: { include: { inventoryItem: true, componentRecipe: { include: { lines: { include: { inventoryItem: true } } } } } } },
            },
            lines: {
              include: { inventoryItem: true, replacesInventoryItem: true },
            },
            components: {
              include: {
                componentRecipe: {
                  include: {
                    lines: {
                      include: {
                        inventoryItem: true,
                        replacesInventoryItem: true,
                      },
                    },
                    components: { select: { id: true } },
                  },
                },
              },
            },
          },
        },
        recipeLines: {
          include: { inventoryItem: true, replacesInventoryItem: true },
        },
        recipeSizeVariants: {
          orderBy: { sortOrder: 'asc' },
          include: { lines: { include: { inventoryItem: true, componentRecipe: { include: { lines: { include: { inventoryItem: true } } } } } } },
        },
      },
    });
    const productById = new Map(
      products.map((product) => [product.code, product]),
    );
    const lines = input.lines.map((line): ServerOrderLine => {
      const product = productById.get(line.productId);
      if (!product) {
        throw new ConflictException(
          `Menu item ${line.productId} is unavailable for this outlet`,
        );
      }
      const recipe = product.inventoryRecipes?.[0];
      const sizeVariants = recipe?.sizes ?? product.recipeSizeVariants ?? [];
      const selectedSize = line.sizeVariantId
        ? sizeVariants.find((variant) => variant.id === line.sizeVariantId)
        : undefined;
      if (sizeVariants.length > 0 && !selectedSize) {
        throw new ConflictException(
          `Choose a valid size for ${product.code}`,
        );
      }
      if (sizeVariants.length === 0 && line.sizeVariantId) {
        throw new ConflictException(
          `Menu ${product.code} does not have size variants`,
        );
      }
      const sizePriceAdjustment = selectedSize?.priceAdjustment ?? 0;
      const basePrice = ensureOrderAmount(
        priceAsIntegerIdr(product.price) + sizePriceAdjustment,
        'Order unit price',
      );
      const recipeLinesForPricing = recipe?.lines ?? product.recipeLines ?? [];
      const groups =
        product.modifierMappings !== undefined
          ? product.modifierMappings.map((mapping) => ({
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
              })),
            }))
          : this.parseModifierGroups(product.modifierGroups);
      if (product.modifierMappings !== undefined) {
      const configuredOptionIds = new Set(
        product.modifierMappings.flatMap((mapping) =>
          mapping.options.map((row) => row.modifier.id),
        ),
      );
      const droppedModifierLines = (
          product.inventoryRecipes?.[0]?.lines ??
          product.recipeLines ??
          []
        ).filter(
          (recipeLine) =>
            recipeLine.modifierId !== '' &&
            !configuredOptionIds.has(recipeLine.modifierId),
        );
        if (droppedModifierLines.length > 0) {
          throw new ConflictException(
            'Modifier mappings cannot be removed while recipe options still use them; remove those option ingredients first',
          );
        }
      }
      const groupIds = groups.map((group) => group.id);
      const allModifiers = groups.flatMap((group) => group.options);
      const modifierIdentifiers = allModifiers.map((option) => option.id);
      if (
        new Set(groupIds).size !== groupIds.length ||
        new Set(modifierIdentifiers).size !== modifierIdentifiers.length ||
        groups.some(
          (group) =>
            (group.required && group.maxSelections < 1) ||
            group.maxSelections > group.options.length,
        )
      ) {
        throw new ConflictException('Menu modifier configuration is invalid');
      }
      if (line.modifierIds?.length && line.options) {
        const modifiersById = new Map(
          allModifiers.map((option) => [option.id, option]),
        );
        const modifierOnlyIds = line.modifierIds.filter(
          (modifierId) => !modifierId.startsWith('size:'),
        );
        const resolvedLabels = modifierOnlyIds.map(
          (modifierId) => modifiersById.get(modifierId)?.name,
        );
        const requestedLabels = [...line.options].sort();
        const resolvedOptionLabels = [...resolvedLabels]
          .filter((name): name is string => name !== undefined)
          .sort();
        const optionsMatch =
          stableJson(resolvedOptionLabels) === stableJson(requestedLabels) ||
          (!!selectedSize &&
            stableJson([...resolvedOptionLabels, selectedSize.name].sort()) ===
              stableJson(requestedLabels));
        if (
          resolvedLabels.some((name) => name === undefined) ||
          !optionsMatch
        ) {
          throw new ConflictException(
            'Modifier identifiers do not match labels',
          );
        }
      }
      const modifierIds =
        line.modifierIds && line.modifierIds.length > 0
          ? line.modifierIds.filter((modifierId) =>
              modifierId.startsWith('size:')
                ? selectedSize?.id === modifierId.substring('size:'.length)
                : true,
            )
          : this.resolveLegacyModifierIds(
              (line.options ?? []).filter(
                (option) => !selectedSize || option !== selectedSize.name,
              ),
              groups,
            );

      if (new Set(modifierIds).size !== modifierIds.length) {
        throw new ConflictException('Duplicate menu modifier');
      }
      const selectedModifiers = modifierIds.map((modifierId) => {
        const matches = groups.flatMap((group) =>
          group.options.filter((option) => option.id === modifierId),
        );
        if (matches.length !== 1) {
          throw new ConflictException(`Unknown modifier ${modifierId}`);
        }
        const optionLines = recipeLinesForPricing.filter(
          (recipeLine) => recipeLine.modifierId === modifierId,
        );
        if (optionLines.length === 0) return matches[0];
        if (
          optionLines.some(
            (recipeLine) =>
              !recipeLine.inventoryItem.isActive ||
              Number(recipeLine.inventoryItem.averageUnitCost) <= 0,
          )
        ) {
          throw new ConflictException(
            `Modifier ${matches[0].name} uses an inactive ingredient or missing purchase cost`,
          );
        }
        const replacedIds = new Set(
          optionLines
            .map((recipeLine) => recipeLine.replacesInventoryItemId)
            .filter((id): id is string => id !== null),
        );
        const replacedHpp = recipeLinesForPricing
          .filter((recipeLine) =>
            replacedIds.has(recipeLine.inventoryItemId),
          )
          .reduce(
            (sum, recipeLine) =>
              sum +
              Number(recipeLine.quantity) *
                Number(recipeLine.inventoryItem.averageUnitCost),
            0,
          );
        const optionHpp = optionLines.reduce(
          (sum, recipeLine) =>
            sum +
            Number(recipeLine.quantity) *
              Number(recipeLine.inventoryItem.averageUnitCost),
          0,
        );
        const hppAdjustment = Math.max(
          0,
          Math.round(optionHpp - replacedHpp),
        );
        return {
          ...matches[0],
          priceAdjustment: ensureOrderAmount(
            hppAdjustment,
            'Modifier HPP price',
          ),
        };
      });
      for (const group of groups) {
        const selectedCount = selectedModifiers.filter((modifier) =>
          group.options.some((option) => option.id === modifier.id),
        ).length;
        const minSelections = group.minSelections ?? (group.required ? 1 : 0);
        if (
          selectedCount < minSelections ||
          selectedCount > group.maxSelections
        ) {
          throw new ConflictException(`Invalid selection for ${group.title}`);
        }
      }
      const unitPrice = ensureOrderAmount(
        selectedModifiers.reduce(
          (sum, modifier) => sum + modifier.priceAdjustment,
          basePrice,
        ),
        'Order unit price',
      );
      const total = ensureOrderAmount(
        unitPrice * line.quantity,
        'Order line total',
      );
      assertSnapshotMatchesServerAmount(
        line.unitPrice,
        unitPrice,
        `Unit price for ${product.code}`,
      );
      assertSnapshotMatchesServerAmount(
        line.total,
        total,
        `Line total for ${product.code}`,
      );

      const recipeLines = recipeLinesForPricing;
      const baseLines = recipeLines.filter(
        (recipeLine) => recipeLine.modifierId === '',
      );
      const selectedModifierLines = recipeLines.filter((recipeLine) =>
        modifierIds.includes(recipeLine.modifierId),
      );
      const activeOptionIds = new Set(
        (product.modifierMappings ?? []).flatMap((mapping) =>
          mapping.options.map((row) => row.modifier.id),
        ),
      );
      if (
        product.modifierMappings !== undefined &&
        selectedModifierLines.some(
          (line) => !activeOptionIds.has(line.modifierId),
        )
      ) {
        throw new ConflictException(
          'Recipe references a modifier option that is no longer active on this menu',
        );
      }
      const replacedBaseItemIds = new Set(
        selectedModifierLines
          .map((recipeLine) => recipeLine.replacesInventoryItemId)
          .filter((id): id is string => id !== null),
      );
      if (
        replacedBaseItemIds.size !==
        selectedModifierLines.filter(
          (line) => line.replacesInventoryItemId !== null,
        ).length
      ) {
        throw new ConflictException(
          'Only one selected modifier may replace each base ingredient',
        );
      }
      const selectedRecipeLines = [
        ...baseLines.filter(
          (recipeLine) => !replacedBaseItemIds.has(recipeLine.inventoryItemId),
        ),
        ...selectedModifierLines,
      ];
      for (const selected of selectedModifierLines) {
        if (
          selected.replacesInventoryItemId &&
          (!selected.replacesInventoryItem ||
            !baseLines.some(
              (base) =>
                base.inventoryItemId === selected.replacesInventoryItemId,
            ) ||
            selected.inventoryItem.baseUnit !==
              selected.replacesInventoryItem.baseUnit)
        ) {
          throw new ConflictException(
            'Modifier replacement must reference a base ingredient in the same recipe and use the same unit',
          );
        }
      }
      const components = recipe?.components ?? [];
      const selectedRecipeCount =
        selectedRecipeLines.length + components.length;
      if (product.inventoryTracked && selectedRecipeCount === 0) {
        throw new ConflictException(
          `Inventory recipe is missing for ${product.code}`,
        );
      }
      if (
        selectedRecipeLines.some(
          (recipeLine) => !recipeLine.inventoryItem.isActive,
        )
      ) {
        throw new ConflictException(
          `Inventory recipe for ${product.code} uses an inactive item`,
        );
      }
      const expandedLines = selectedRecipeLines.map((recipeLine) => ({
        inventoryItem: recipeLine.inventoryItem,
        quantity: new Prisma.Decimal(recipeLine.quantity),
      }));
      if (selectedSize) {
        for (const sizeLine of selectedSize.lines) {
          if (sizeLine.componentRecipe) {
            for (const subLine of sizeLine.componentRecipe.lines) {
              if (subLine.modifierId !== '') {
                continue;
              }
              expandedLines.push({
                inventoryItem: subLine.inventoryItem,
                quantity: new Prisma.Decimal(subLine.quantity).mul(
                  sizeLine.quantity,
                ),
              });
            }
            continue;
          }
          if (!sizeLine.inventoryItem!.isActive) {
            throw new ConflictException(
              `Size ${selectedSize.name} uses an inactive inventory item`,
            );
          }
          expandedLines.push({
            inventoryItem: sizeLine.inventoryItem!,
            quantity: new Prisma.Decimal(sizeLine.quantity),
          });
        }
      }
      for (const component of components) {
        const child = component.componentRecipe;
        if (child.components.length > 0) {
          throw new ConflictException(
            `Subrecipe ${child.name} exceeds the supported one-level nesting`,
          );
        }
        const componentQuantity = new Prisma.Decimal(component.quantity);
        for (const recipeLine of child.lines) {
          if (recipeLine.modifierId !== '') {
            throw new ConflictException(
              `Subrecipe ${child.name} cannot contain modifier-specific ingredients`,
            );
          }
          if (!recipeLine.inventoryItem.isActive) {
            throw new ConflictException(
              `Subrecipe ${child.name} uses an inactive inventory item`,
            );
          }
          expandedLines.push({
            inventoryItem: recipeLine.inventoryItem,
            quantity: new Prisma.Decimal(recipeLine.quantity).mul(
              componentQuantity,
            ),
          });
        }
      }
      const byInventoryItem = new Map<
        string,
        {
          inventoryItem: (typeof expandedLines)[number]['inventoryItem'];
          quantity: Prisma.Decimal;
        }
      >();
      for (const line of expandedLines) {
        const current = byInventoryItem.get(line.inventoryItem.id);
        byInventoryItem.set(line.inventoryItem.id, {
          inventoryItem: line.inventoryItem,
          quantity: (current?.quantity ?? new Prisma.Decimal(0)).add(
            line.quantity,
          ),
        });
      }
      const flattenedRecipeLines = [...byInventoryItem.values()];
      const recipeSnapshot: RecipeSnapshotLine[] = flattenedRecipeLines.map(
        (line) => ({
          inventoryItemId: line.inventoryItem.id,
          code: line.inventoryItem.code,
          name: line.inventoryItem.name,
          baseUnit: line.inventoryItem.baseUnit,
          quantity: line.quantity.toString(),
          unitCostSnapshot: line.inventoryItem.averageUnitCost.toNumber(),
        }),
      );
      const hpp =
        flattenedRecipeLines.length === 0 ||
        flattenedRecipeLines.some(
          (recipeLine) =>
            Number(recipeLine.inventoryItem.averageUnitCost ?? 0) <= 0,
        )
          ? null
          : Math.round(
              flattenedRecipeLines.reduce(
                (sum, recipeLine) =>
                  sum +
                  recipeLine.quantity.toNumber() *
                    Number(recipeLine.inventoryItem.averageUnitCost),
                0,
              ),
            );
      const options = [
        ...(selectedSize ? [selectedSize.name] : []),
        ...selectedModifiers.map((modifier) => modifier.name),
      ];
      const modifierSnapshot = selectedModifiers.map((modifier) => ({
        id: modifier.id,
        name: modifier.name,
        priceAdjustment: modifier.priceAdjustment,
      }));
      const recipeVersionContentHash = createHash('sha256')
        .update(
          stableJson({
            recipe: recipeSnapshot,
            modifiers: modifierSnapshot,
            sizeVariantId: selectedSize?.id ?? null,
          }),
        )
        .digest('hex');
      return {
        productId: product.code,
        menuItemId: product.id,
        sizeVariantId: selectedSize?.id ?? null,
        name: product.name,
        category: product.category ?? 'Menu',
        hpp:
          product.manualHpp != null
            ? product.manualHpp +
              (selectedSize
                ? (selectedSize.manualHpp ??
                  this.sizeVariantHpp(selectedSize.lines))
                : 0)
            : hpp,
        quantity: line.quantity,
        unitPrice,
        total,
        discountAmount: 0,
        discountPresetIds: [],
        taxAmount: 0,
        modifierIds,
        options,
        recipeSnapshot,
        menuPriceSnapshot: priceAsIntegerIdr(product.price),
        modifierIdsSnapshot: modifierIds,
        discountSnapshot: null,
        taxSnapshot: 0,
        recipeVersionId: null,
        recipeVersionContentHash,
        modifierPriceSnapshot: Math.max(0, unitPrice - basePrice),
        modifierSnapshot: [
          ...(selectedSize
            ? [{
                id: `size:${selectedSize.id}`,
                name: selectedSize.name,
                priceAdjustment: sizePriceAdjustment,
              }]
            : []),
          ...modifierSnapshot,
        ],
      };
    });

    const subtotal = lines.reduce((sum, line) => sum + line.total, 0);
    const baseAmounts = calculateOrderAmounts(subtotal);
    const serverReceivedAt = new Date();
    const activePresets = await this.prisma.discountPreset.findMany({
      where: {
        outletId,
        isActive: true,
        startsAt: { lte: serverReceivedAt },
        endsAt: { gt: serverReceivedAt },
      },
      include: {
        menuItems: { include: { menuItem: { select: { code: true } } } },
      },
      orderBy: [{ startsAt: 'desc' }, { id: 'asc' }],
    });
    const appliedPresetsById = new Map<
      string,
      {
        id: string;
        name: string;
        type: 'PERCENT' | 'FIXED_AMOUNT';
        value: number;
        menuCodes: string[];
        amount: number;
      }
    >();
    let discount = 0;
    for (const line of lines) {
      const candidates = activePresets
        .map((preset) => {
          const menuCodes = preset.menuItems
            .map(({ menuItem }) => menuItem.code)
            .sort();
          const eligible =
            menuCodes.length === 0 || menuCodes.includes(line.productId);
          const unitAmount = !eligible
            ? 0
            : preset.type === 'PERCENT'
              ? roundedPercent(line.unitPrice, preset.value)
              : Math.min(line.unitPrice, preset.value);
          return { preset, menuCodes, unitAmount };
        })
        .filter((candidate) => candidate.unitAmount > 0)
        .sort(
          (left, right) =>
            right.unitAmount - left.unitAmount ||
            right.preset.startsAt.getTime() - left.preset.startsAt.getTime() ||
            left.preset.id.localeCompare(right.preset.id),
        );
      const selected = candidates[0];
      if (!selected) {
        line.discountAmount = 0;
        continue;
      }
      const allocatedAmount = ensureOrderAmount(
        selected.unitAmount * line.quantity,
        'Order line discount',
      );
      line.discountAmount = allocatedAmount;
      line.discountPresetIds = [selected.preset.id];
      discount += allocatedAmount;
      const aggregate = appliedPresetsById.get(selected.preset.id) ?? {
        id: selected.preset.id,
        name: selected.preset.name,
        type: selected.preset.type,
        value: selected.preset.value,
        menuCodes: selected.menuCodes,
        amount: 0,
      };
      aggregate.amount += allocatedAmount;
      appliedPresetsById.set(selected.preset.id, aggregate);
      line.discountSnapshot = {
        type: 'AUTOMATIC_PRODUCT_DISCOUNT',
        allocatedAmount,
        presets: [
          {
            presetId: selected.preset.id,
            name: selected.preset.name,
            type: selected.preset.type,
            value: selected.preset.value,
            unitAmount: selected.unitAmount,
            quantity: line.quantity,
            allocatedAmount,
            menuCodes: selected.menuCodes,
          },
        ],
      } as Prisma.InputJsonValue;
    }
    const discountPresets = [...appliedPresetsById.values()].sort((a, b) =>
      a.id.localeCompare(b.id),
    );
    const discountPreset: ResolvedOrder['discountPreset'] =
      discountPresets.length === 1
        ? {
            id: discountPresets[0].id,
            name: discountPresets[0].name,
            type: discountPresets[0].type,
            value: discountPresets[0].value,
            menuCodes: discountPresets[0].menuCodes,
          }
        : null;
    const tax = roundedPercent(
      subtotal - discount,
      ORDER_PRICING_POLICY.taxPercent,
    );
    const taxWeights = lines.map((line) => line.total - line.discountAmount);
    const taxDenominator = taxWeights.reduce((sum, value) => sum + value, 0);
    let allocatedTax = 0;
    lines.forEach((line, index) => {
      line.taxAmount =
        index === lines.length - 1
          ? tax - allocatedTax
          : taxDenominator === 0
            ? 0
            : Math.floor((tax * taxWeights[index]) / taxDenominator);
      allocatedTax += line.taxAmount;
      line.taxSnapshot = line.taxAmount;
      line.discountSnapshot =
        line.discountAmount > 0 ? line.discountSnapshot : null;
    });
    ensureOrderAmount(subtotal, 'Order subtotal');
    ensureOrderAmount(discount, 'Order discount');
    ensureOrderAmount(tax, 'Order tax');
    const rawTotal = ensureOrderAmount(
      subtotal - discount + baseAmounts.serviceCharge + tax,
      'Order total before rounding',
    );
    const rounded = roundPayableTotal(rawTotal);
    const total = ensureOrderAmount(rounded.total, 'Order total');
    ensureOrderAmount(discount, 'Order discount');
    ensureOrderAmount(tax, 'Order tax');
    const amounts = {
      subtotal,
      discount,
      serviceCharge: baseAmounts.serviceCharge,
      tax,
      roundingAdjustment: rounded.adjustment,
      total,
    };
    const amountReceived =
      input.paymentMethod === 'CASH' ? (input.amountReceived ?? null) : null;
    if (
      input.paymentMethod === 'CASH' &&
      (amountReceived === null ||
        !Number.isSafeInteger(amountReceived) ||
        amountReceived < amounts.total)
    ) {
      throw new ConflictException('Cash received amount is below order total');
    }
    if (amountReceived !== null && amountReceived > MAX_ORDER_AMOUNT) {
      throw new ConflictException(
        'Cash received amount exceeds the supported limit',
      );
    }
    const change =
      amountReceived === null ? null : amountReceived - amounts.total;
    assertSnapshotMatchesServerAmount(
      input.subtotal,
      amounts.subtotal,
      'Subtotal',
    );
    assertSnapshotMatchesServerAmount(
      input.discount,
      amounts.discount,
      'Discount',
    );
    assertSnapshotMatchesServerAmount(
      input.serviceCharge,
      amounts.serviceCharge,
      'Service charge',
    );
    assertSnapshotMatchesServerAmount(input.tax, amounts.tax, 'Tax');
    assertSnapshotMatchesServerAmount(
      input.total,
      amounts.total,
      'Order total',
    );
    assertSnapshotMatchesServerAmount(input.change, change, 'Change');
    return {
      lines,
      amounts,
      amountReceived,
      change,
      discountPreset,
      discountPresets,
      serverReceivedAt,
    };
  }

  private parseModifierGroups(value: Prisma.JsonValue): Array<{
    id: string;
    title: string;
    required: boolean;
    minSelections: number;
    maxSelections: number;
    options: Array<{ id: string; name: string; priceAdjustment: number }>;
  }> {
    if (!Array.isArray(value)) {
      throw new ConflictException('Menu modifier configuration is invalid');
    }
    return value.map((entry) => {
      if (!entry || typeof entry !== 'object' || Array.isArray(entry)) {
        throw new ConflictException('Menu modifier configuration is invalid');
      }
      const group = entry as Prisma.JsonObject;
      if (
        typeof group.id !== 'string' ||
        typeof group.title !== 'string' ||
        typeof group.required !== 'boolean' ||
        (group.minSelections !== undefined &&
          (typeof group.minSelections !== 'number' ||
            !Number.isInteger(group.minSelections) ||
            group.minSelections < 0)) ||
        typeof group.maxSelections !== 'number' ||
        !Number.isInteger(group.maxSelections) ||
        group.maxSelections < 0 ||
        !Array.isArray(group.options)
      ) {
        throw new ConflictException('Menu modifier configuration is invalid');
      }
      return {
        id: group.id,
        title: group.title,
        required: group.required,
        minSelections:
          typeof group.minSelections === 'number'
            ? group.minSelections
            : group.required
              ? 1
              : 0,
        maxSelections: group.maxSelections,
        options: group.options.map((value) => {
          if (!value || typeof value !== 'object' || Array.isArray(value)) {
            throw new ConflictException(
              'Menu modifier configuration is invalid',
            );
          }
          const option = value as Prisma.JsonObject;
          if (
            typeof option.id !== 'string' ||
            typeof option.name !== 'string' ||
            typeof option.priceAdjustment !== 'number'
          ) {
            throw new ConflictException(
              'Menu modifier configuration is invalid',
            );
          }
          validateModifierPricing(option.priceAdjustment);
          return {
            id: option.id,
            name: option.name,
            priceAdjustment: option.priceAdjustment,
          };
        }),
      };
    });
  }

  private resolveLegacyModifierIds(
    labels: string[],
    groups: Array<{
      id: string;
      title: string;
      required: boolean;
      minSelections: number;
      maxSelections: number;

      options: Array<{ id: string; name: string; priceAdjustment: number }>;
    }>,
  ): string[] {
    return labels.map((label) => {
      const matches = groups.flatMap((group) =>
        group.options.filter((option) => option.name === label),
      );
      if (matches.length !== 1) {
        throw new ConflictException(`Unknown or ambiguous modifier ${label}`);
      }
      return matches[0].id;
    });
  }

  private toClientOrder(row: {
    idempotencyKey: string;
    createdAt: Date;
    discountPresetId?: string | null;
    serverReceivedAt?: Date | null;
    discountSnapshot?: Prisma.JsonValue | null;
    financialEvents?: Array<{
      id: string;
      type: 'VOID' | 'REFUND';
      amount: number;
      reason: string;
      occurredAt: Date;
      actorUserId: string | null;
      paymentMethod: 'CASH' | 'QRIS' | null;
      allocations: Prisma.JsonValue;
      currency?: string;
    }>;
    paymentMethod: 'CASH' | 'QRIS';
    channel?: OrderChannel;
    fulfillmentStatus: 'PROCESSING' | 'COMPLETED';
    subtotalAmount: number;
    discountAmount: number;
    serviceCharge: number;
    taxAmount: number;
    roundingAdjustment?: number;
    totalAmount: number;
    amountReceived: number | null;
    changeAmount: number | null;
    lines: Array<{
      id: string;
      productId: string;
      name: string;
      quantity: number;
      unitPrice: number;
      total: number;
      discountAmount?: number | null;
      taxAmount?: number | null;
      options: unknown;
      modifierIds: Prisma.JsonValue;
      recipeSnapshot: Prisma.JsonValue;
      categorySnapshot?: string | null;
      hppSnapshot?: number | null;
    }>;
  }) {
    return {
      id: row.idempotencyKey,
      createdAt: row.createdAt.toISOString(),
      serverReceivedAt: row.serverReceivedAt?.toISOString() ?? null,
      discountPresetId: row.discountPresetId ?? null,
      discountSnapshot: row.discountSnapshot ?? null,
      financialDisposition: row.financialEvents?.some(
        (event) => event.type === 'VOID',
      )
        ? 'VOID'
        : null,
      voidReason:
        row.financialEvents?.find((event) => event.type === 'VOID')?.reason ??
        null,
      financialEvents:
        row.financialEvents?.map((event) => ({
          id: event.id,
          type: event.type,
          amount: event.amount,
          currency: event.currency ?? 'IDR',
          reason: event.reason,
          occurredAt: event.occurredAt.toISOString(),
          actorUserId: event.actorUserId,
          paymentMethod: event.paymentMethod,
          allocations: event.allocations,
          recordedOnly: event.type === 'REFUND',
        })) ?? [],
      paymentMethod: row.paymentMethod.toLowerCase(),
      fulfillmentStatus: row.fulfillmentStatus.toLowerCase(),
      subtotal: row.subtotalAmount,
      discount: row.discountAmount,
      serviceCharge: row.serviceCharge,
      tax: row.taxAmount,
      roundingAdjustment: row.roundingAdjustment ?? 0,
      total: row.totalAmount,
      amountReceived: row.amountReceived,
      change: row.changeAmount,
      syncStatus: 'synced',
      lines: row.lines.map((line) => ({
        id: line.id,
        productId: line.productId,
        name: line.name,
        quantity: line.quantity,
        unitPrice: line.unitPrice,
        total: line.total,
        discountAmount: line.discountAmount ?? null,
        options: line.options as string[],
        modifierIds: line.modifierIds as string[],
        recipeSnapshot: line.recipeSnapshot,
        categorySnapshot: line.categorySnapshot ?? null,
        hppSnapshot: line.hppSnapshot ?? null,
      })),
    };
  }
}
