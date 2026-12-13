import {
  BadRequestException,
  ConflictException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { Prisma } from '../generated/prisma/client.js';
import { PrismaService } from '../prisma/prisma.service.js';
import {
  CreateMonthlyStocktakeDto,
  ReopenMonthlyStocktakeDto,
  UpdateMonthlyStocktakeCountDto,
} from './monthly-stocktake.dto.js';

const roundMoney = (value: number) => Math.round(value * 100) / 100;
const numberOf = (value: number | Prisma.Decimal) => Number(value);

const validatePeriod = (period: string): Date => {
  if (!/^\d{4}-(0[1-9]|1[0-2])$/.test(period)) {
    throw new BadRequestException('Period must use YYYY-MM format');
  }
  const [year, month] = period.split('-').map(Number);
  return new Date(Date.UTC(year, month - 1, 1));
};

const nextPeriod = (period: string): string => {
  const date = validatePeriod(period);
  date.setUTCMonth(date.getUTCMonth() + 1);
  return date.toISOString().slice(0, 7);
};

const zonedMidnightUtc = (day: string, timeZone: string): Date => {
  const target = `${day}T00:00:00`;
  let guess = new Date(`${target}Z`);
  for (let attempt = 0; attempt < 3; attempt += 1) {
    const parts = new Intl.DateTimeFormat('en-GB', {
      timeZone,
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit',
      hourCycle: 'h23',
    }).formatToParts(guess);
    const get = (type: string) => Number(parts.find((part) => part.type === type)?.value);
    const represented = Date.UTC(
      get('year'),
      get('month') - 1,
      get('day'),
      get('hour') === 24 ? 0 : get('hour'),
      get('minute'),
      get('second'),
    );
    guess = new Date(guess.getTime() + Date.parse(`${target}Z`) - represented);
  }
  return guess;
};

@Injectable()
export class MonthlyStocktakeService {
  constructor(private readonly prisma: PrismaService) {}

  async list(outletId: string) {
    return this.prisma.monthlyStocktake.findMany({
      where: { outletId },
      include: {
        lines: { orderBy: [{ itemCodeSnapshot: 'asc' }] },
        events: { orderBy: [{ occurredAt: 'asc' }] },
      },
      orderBy: [{ periodKey: 'desc' }, { revision: 'desc' }],
      take: 24,
    });
  }

  async create(outletId: string, actorId: string, input: CreateMonthlyStocktakeDto) {
    const nextKey = nextPeriod(input.periodKey);
    const timezone = await this.timezone(outletId);
    const startAt = zonedMidnightUtc(`${input.periodKey}-01`, timezone);
    const cutoffAt = zonedMidnightUtc(`${nextKey}-01`, timezone);
    if (cutoffAt > new Date()) {
      throw new ConflictException('Stocktake draft can only be created after the period cutoff');
    }

    const existing = await this.prisma.monthlyStocktake.findFirst({
      where: { outletId, periodKey: input.periodKey, status: { not: 'SUPERSEDED' } },
      select: { id: true },
    });
    if (existing) throw new ConflictException('A stocktake already exists for this period');

    const [items, periodMovements, beforePeriodMovements, afterCutoffMovements, previous] = await Promise.all([
      this.prisma.inventoryItem.findMany({
        where: { outletId, isActive: true },
        orderBy: [{ code: 'asc' }, { id: 'asc' }],
      }),
      this.prisma.stockMovement.findMany({
        where: { outletId, createdAt: { gte: startAt, lt: cutoffAt } },
        select: { inventoryItemId: true, quantityDelta: true, valueDelta: true },
        orderBy: [{ createdAt: 'asc' }, { id: 'asc' }],
      }),
      this.prisma.stockMovement.findMany({
        where: { outletId, createdAt: { lt: startAt } },
        distinct: ['inventoryItemId'],
        orderBy: [{ inventoryItemId: 'asc' }, { createdAt: 'asc' }, { id: 'asc' }],
        select: { inventoryItemId: true, unitCostSnapshot: true },
      }),
      this.prisma.stockMovement.findMany({
        where: { outletId, createdAt: { gte: cutoffAt } },
        select: { inventoryItemId: true, quantityDelta: true },
      }),
      this.prisma.monthlyStocktake.findFirst({
        where: { outletId, status: 'APPROVED', cutoffAt: { lte: startAt } },
        orderBy: [{ cutoffAt: 'desc' }, { revision: 'desc' }],
        select: { id: true },
      }),
    ]);

    const periodLedger = new Map<string, { quantity: number; value: number }>();
    for (const movement of periodMovements) {
      const row = periodLedger.get(movement.inventoryItemId) ?? { quantity: 0, value: 0 };
      row.quantity += numberOf(movement.quantityDelta);
      row.value += numberOf(movement.valueDelta);
      periodLedger.set(movement.inventoryItemId, row);
    }
    const initialIds = new Set(beforePeriodMovements.map((movement) => movement.inventoryItemId));
    const initialCostByItem = new Map(beforePeriodMovements.map((movement) => [movement.inventoryItemId, numberOf(movement.unitCostSnapshot)]));
    const afterByItem = new Map<string, number>();
    for (const movement of afterCutoffMovements) {
      afterByItem.set(movement.inventoryItemId, (afterByItem.get(movement.inventoryItemId) ?? 0) + numberOf(movement.quantityDelta));
    }

    const lines = items.map((item) => {
      const bookQuantity = numberOf(item.onHand) - (afterByItem.get(item.id) ?? 0);
      const itemLedger = periodLedger.get(item.id) ?? { quantity: 0, value: 0 };
      const completeCurrentPeriodHistory = !initialIds.has(item.id) && Math.abs(itemLedger.quantity - bookQuantity) <= 0.001;
      const unitCost = initialCostByItem.get(item.id) ?? numberOf(item.averageUnitCost);
      const costKnown = unitCost > 0 && (initialIds.has(item.id) || completeCurrentPeriodHistory);
      return {
        outletId,
        inventoryItemId: item.id,
        itemCodeSnapshot: item.code,
        itemNameSnapshot: item.name,
        categorySnapshot: item.category,
        baseUnitSnapshot: item.baseUnit,
        bookQuantity: new Prisma.Decimal(bookQuantity.toFixed(3)),
        unitCostSnapshot: new Prisma.Decimal(unitCost.toFixed(2)),
        bookValue: new Prisma.Decimal(roundMoney(bookQuantity * unitCost).toFixed(2)),
        costKnownSnapshot: costKnown,
      };
    });

    const created = await this.prisma.$transaction(async (tx) => {
      const current = await tx.monthlyStocktake.findFirst({
        where: { outletId, periodKey: input.periodKey, status: { not: 'SUPERSEDED' } },
        select: { id: true },
      });
      if (current) throw new ConflictException('A stocktake already exists for this period');
      return tx.monthlyStocktake.create({
        data: {
          // Nested create butuh `connect`, bukan kolom FK mentah.
          outlet: { connect: { id: outletId } },
          periodKey: input.periodKey,
          kind: input.kind ?? (previous ? 'MONTHLY' : 'BASELINE'),
          timezoneSnapshot: timezone,
          cutoffAt,
          createdBy: { connect: { id: actorId } },
          ...(previous
            ? { previousStocktake: { connect: { id: previous.id } } }
            : {}),
          lines: { create: lines.map(({ outletId: _outletId, ...line }) => line) },
          events: {
            create: {
              actor: { connect: { id: actorId } },
              type: 'CREATED',
              details: { rosterCount: lines.length, startAt: startAt.toISOString() },
            },
          },
        },
        include: { lines: true },
      });
    }, { isolationLevel: 'Serializable' });
    return this.withSummary(created);
  }

  async updateCount(
    outletId: string,
    actorId: string,
    id: string,
    inventoryItemId: string,
    input: UpdateMonthlyStocktakeCountDto,
  ) {
    return this.withSerializableRetry(() => this.prisma.$transaction(async (tx) => {
      const stocktake = await tx.monthlyStocktake.findFirst({
        where: { id, outletId },
        select: { id: true, status: true, cutoffAt: true },
      });
      if (!stocktake) throw new NotFoundException('Stocktake not found');
      if (stocktake.status !== 'DRAFT') throw new ConflictException('Only a draft stocktake can be counted');
      const line = await tx.monthlyStocktakeLine.findFirst({
        where: { outletId, stocktakeId: id, inventoryItemId },
      });
      if (!line) throw new NotFoundException('Inventory item is not in this stocktake roster');
      if (line.baseUnitSnapshot === 'EACH' && !Number.isInteger(input.physicalQuantity)) {
        throw new BadRequestException('Countable inventory quantity must be an integer');
      }
      if (new Date() > stocktake.cutoffAt) {
        const [item, afterCutoff] = await Promise.all([
          tx.inventoryItem.findFirst({ where: { id: inventoryItemId, outletId }, select: { onHand: true } }),
          tx.stockMovement.findMany({
            where: { outletId, inventoryItemId, createdAt: { gte: stocktake.cutoffAt } },
            select: { quantityDelta: true },
          }),
        ]);
        if (!item) throw new NotFoundException('Inventory item not found');
        const reconstructedCutoff = numberOf(item.onHand) - afterCutoff.reduce((sum, row) => sum + numberOf(row.quantityDelta), 0);
        // Stok satuan utuh hanya bisa bilangan bulat. Sisa pecahan di buku
        // (mis. 176,72 cup) berasal dari pembulatan resep, jadi dibulatkan dulu.
        const expectedCutoff = line.baseUnitSnapshot === 'EACH'
          ? Math.round(reconstructedCutoff)
          : reconstructedCutoff;
        if (Math.abs(input.physicalQuantity - expectedCutoff) > 0.001) {
          throw new ConflictException('A delayed count differs from the reconstructed cutoff balance; pause posting and recount at a controlled cutoff before approval');
        }
      }
      const updated = await tx.monthlyStocktakeLine.update({
        where: { outletId_stocktakeId_inventoryItemId: { outletId, stocktakeId: id, inventoryItemId } },
        data: {
          physicalQuantity: new Prisma.Decimal(input.physicalQuantity),
          countedAt: new Date(),
          countedById: actorId,
          note: input.note?.trim() || null,
        },
      });
      await tx.monthlyStocktakeEvent.create({
        data: {
          outletId,
          stocktakeId: id,
          actorId,
          type: 'COUNT_UPDATED',
          details: { inventoryItemId, physicalQuantity: input.physicalQuantity, note: input.note?.trim() ?? null },
        },
      });
      return updated;
    }, { isolationLevel: 'Serializable' }));
  }

  async approve(outletId: string, actorId: string, id: string) {
    return this.withSerializableRetry(() => this.prisma.$transaction(async (tx) => {
      const stocktake = await tx.monthlyStocktake.findFirst({
        where: { id, outletId },
        include: { lines: true },
      });
      if (!stocktake) throw new NotFoundException('Stocktake not found');
      if (stocktake.status === 'APPROVED') return this.withSummary(stocktake);
      if (stocktake.status !== 'DRAFT') throw new ConflictException('Stocktake revision is not approvable');
      const missing = stocktake.lines.filter((line) => line.physicalQuantity === null);
      if (missing.length) throw new ConflictException(`${missing.length} inventory items still need an explicit physical count`);

      const afterCutoffMovements = await tx.stockMovement.findMany({
        where: { outletId, createdAt: { gte: stocktake.cutoffAt } },
        select: { inventoryItemId: true, quantityDelta: true },
      });
      const afterByItem = new Map<string, number>();
      for (const movement of afterCutoffMovements) {
        afterByItem.set(movement.inventoryItemId, (afterByItem.get(movement.inventoryItemId) ?? 0) + numberOf(movement.quantityDelta));
      }
      const previousRevision = stocktake.revision > 1 && stocktake.previousStocktakeId
        ? await tx.monthlyStocktake.findFirst({
            where: { id: stocktake.previousStocktakeId, outletId },
            include: { lines: true },
          })
        : null;
      const previousCounts = new Map(previousRevision?.lines.map((line) => [line.inventoryItemId, numberOf(line.countAtCutoff ?? 0)]) ?? []);

      for (const line of stocktake.lines) {
        const item = await tx.inventoryItem.findFirst({ where: { id: line.inventoryItemId, outletId } });
        if (!item) throw new ConflictException(`Inventory item ${line.itemCodeSnapshot} is no longer available`);
        const expectedCurrent = numberOf(line.bookQuantity) + (afterByItem.get(item.id) ?? 0);
        if (Math.abs(expectedCurrent - numberOf(item.onHand)) > 0.001) {
          throw new ConflictException(`Stock ledger changed for ${line.itemCodeSnapshot}; reload and review the count before approval`);
        }
        if (item.openedShelfLifeDays !== null) {
          throw new ConflictException(`Package-tracked inventory ${line.itemCodeSnapshot} must be reconciled by package lot before approval`);
        }
        const count = numberOf(line.physicalQuantity!);
        const previousCount = previousRevision ? previousCounts.get(item.id) : undefined;
        if (previousRevision && previousCount === undefined) {
          throw new ConflictException(`Inventory ${line.itemCodeSnapshot} was added after the previous close; reconcile its opening balance first`);
        }
        const deltaAtCutoff = previousRevision ? count - previousCount! : count - numberOf(line.bookQuantity);
        if (!line.costKnownSnapshot && Math.abs(deltaAtCutoff) > 0.001) {
          throw new ConflictException(`Cost baseline is unknown for ${line.itemCodeSnapshot}; resolve its cost before posting a stock variance`);
        }
        const currentDelta = previousRevision
          ? count - previousCount! - (afterByItem.get(item.id) ?? 0)
          : deltaAtCutoff;
        const bookedQuantity = item.onHand.add(new Prisma.Decimal(currentDelta.toFixed(3)));
        // Satuan utuh disimpan sebagai bilangan bulat; selisih pecahan sisa
        // resep ikut dibereskan di gerakan penyesuaian.
        const nextQuantity = line.baseUnitSnapshot === 'EACH'
          ? new Prisma.Decimal(Math.round(numberOf(bookedQuantity)))
          : bookedQuantity;
        const appliedDelta = numberOf(nextQuantity) - numberOf(item.onHand);
        if (nextQuantity.lt(item.reservedQuantity) || nextQuantity.isNegative()) {
          throw new ConflictException(`Count for ${line.itemCodeSnapshot} would put stock below active reservations`);
        }
        if (Math.abs(appliedDelta) > 0.001) {
          const update = await tx.inventoryItem.updateMany({
            where: { id: item.id, outletId, onHand: item.onHand },
            data: { onHand: nextQuantity },
          });
          if (update.count !== 1) throw new ConflictException('Inventory changed during approval; retry after refreshing');
          await tx.stockMovement.create({
            data: {
              outletId,
              inventoryItemId: item.id,
              kind: 'ADJUSTMENT',
              quantityDelta: new Prisma.Decimal(appliedDelta.toFixed(3)),
              unitCostSnapshot: item.averageUnitCost,
              valueDelta: new Prisma.Decimal(appliedDelta.toFixed(3)).mul(item.averageUnitCost),
              idempotencyKey: `stocktake:${id}:${item.id}`,
              requestHash: `${stocktake.periodKey}:${stocktake.revision}:${count}`,
              reason: `Monthly stocktake ${stocktake.periodKey} revision ${stocktake.revision}`,
              createdById: actorId,
            },
          });
        }
        await tx.monthlyStocktakeLine.update({
          where: { outletId_stocktakeId_inventoryItemId: { outletId, stocktakeId: id, inventoryItemId: item.id } },
          data: {
            countAtCutoff: line.physicalQuantity,
            closingValue: new Prisma.Decimal(roundMoney(count * numberOf(line.unitCostSnapshot)).toFixed(2)),
          },
        });
      }

      const approved = await tx.monthlyStocktake.update({
        where: { id_outletId: { id, outletId } },
        data: { status: 'APPROVED', approvedById: actorId, approvedAt: new Date() },
        include: { lines: true },
      });
      await tx.monthlyStocktakeEvent.create({
        data: { outletId, stocktakeId: id, actorId, type: 'APPROVED', details: { revision: stocktake.revision } },
      });
      return this.withSummary(approved);
    }, { isolationLevel: 'Serializable' }));
  }

  async reopen(outletId: string, actorId: string, id: string, input: ReopenMonthlyStocktakeDto) {
    return this.withSerializableRetry(() => this.prisma.$transaction(async (tx) => {
      const current = await tx.monthlyStocktake.findFirst({
        where: { id, outletId },
        include: { lines: true },
      });
      if (!current) throw new NotFoundException('Stocktake not found');
      if (current.status !== 'APPROVED') throw new ConflictException('Only an approved stocktake can be reopened');

      const laterApproved = await tx.monthlyStocktake.findFirst({
        where: { outletId, status: 'APPROVED', cutoffAt: { gt: current.cutoffAt } },
        select: { id: true, periodKey: true },
      });
      if (laterApproved) {
        throw new ConflictException(`A later period (${laterApproved.periodKey}) is already closed; reopen and restate periods chronologically`);
      }
      const priorRevisions = await tx.monthlyStocktake.findMany({
        where: { outletId, periodKey: current.periodKey },
        select: { revision: true },
        orderBy: { revision: 'desc' },
        take: 1,
      });
      const nextRevision = (priorRevisions[0]?.revision ?? current.revision) + 1;
      const revision = await tx.monthlyStocktake.create({
        data: {
          outlet: { connect: { id: outletId } },
          periodKey: current.periodKey,
          kind: current.kind,
          revision: nextRevision,
          timezoneSnapshot: current.timezoneSnapshot,
          cutoffAt: current.cutoffAt,
          previousStocktake: { connect: { id: current.id } },
          createdBy: { connect: { id: actorId } },
          reopenedReason: input.reason.trim(),
          lines: {
            create: current.lines.map((line) => ({
              inventoryItemId: line.inventoryItemId,
              itemCodeSnapshot: line.itemCodeSnapshot,
              itemNameSnapshot: line.itemNameSnapshot,
              categorySnapshot: line.categorySnapshot,
              baseUnitSnapshot: line.baseUnitSnapshot,
              bookQuantity: line.bookQuantity,
              unitCostSnapshot: line.unitCostSnapshot,
              bookValue: line.bookValue,
              costKnownSnapshot: line.costKnownSnapshot,
            })),
          },
          events: {
            create: {
              actor: { connect: { id: actorId } },
              type: 'REOPENED',
              reason: input.reason.trim(),
              details: { previousRevision: current.revision },
            },
          },
        },
        include: { lines: true },
      });
      await tx.monthlyStocktake.update({
        where: { id_outletId: { id, outletId } },
        data: { status: 'SUPERSEDED' },
      });
      await tx.monthlyStocktakeEvent.create({
        data: {
          outletId,
          stocktakeId: id,
          actorId,
          type: 'SUPERSEDED',
          reason: input.reason.trim(),
          details: { replacementId: revision.id, revision: nextRevision },
        },
      });
      return this.withSummary(revision);
    }, { isolationLevel: 'Serializable' }));
  }

  async report(outletId: string, periodKey: string) {
    validatePeriod(periodKey);
    const timezone = await this.timezone(outletId);
    const start = zonedMidnightUtc(`${periodKey}-01`, timezone);
    const stocktake = await this.prisma.monthlyStocktake.findFirst({
      where: { outletId, periodKey, status: 'APPROVED' },
      include: {
        lines: { orderBy: [{ itemCodeSnapshot: 'asc' }] },
        approvedBy: { select: { id: true, name: true } },
      },
      orderBy: { revision: 'desc' },
    });
    if (!stocktake) {
      return { periodKey, status: 'NOT_AVAILABLE', message: 'Periode belum disetujui melalui opname.', items: [] };
    }
    const previous = stocktake.kind === 'BASELINE'
      ? null
      : await this.prisma.monthlyStocktake.findFirst({
          where: { outletId, status: 'APPROVED', cutoffAt: { lte: start } },
          include: { lines: true },
          orderBy: [{ cutoffAt: 'desc' }, { revision: 'desc' }],
        });
    const movements = await this.prisma.stockMovement.findMany({
      where: { outletId, createdAt: { gte: start, lt: stocktake.cutoffAt } },
      select: { inventoryItemId: true, kind: true, quantityDelta: true, valueDelta: true },
    });
    type ItemMovements = {
      receiptValue: number; receiptQty: number;
      wasteValue: number; wasteQty: number;
      adjustmentValue: number; adjustmentQty: number;
      saleValue: number; saleQty: number;
    };
    const movementByItem = new Map<string, ItemMovements>();
    for (const movement of movements) {
      const row = movementByItem.get(movement.inventoryItemId) ?? {
        receiptValue: 0, receiptQty: 0, wasteValue: 0, wasteQty: 0,
        adjustmentValue: 0, adjustmentQty: 0, saleValue: 0, saleQty: 0,
      };
      const quantity = numberOf(movement.quantityDelta);
      const value = numberOf(movement.valueDelta);
      if (movement.kind === 'RECEIPT') {
        row.receiptQty += quantity;
        row.receiptValue += Math.abs(value);
      } else if (movement.kind === 'WASTE') {
        row.wasteQty += Math.abs(quantity);
        row.wasteValue += Math.abs(value);
      } else if (movement.kind === 'ADJUSTMENT') {
        row.adjustmentQty += quantity;
        row.adjustmentValue += value;
      } else if (movement.kind === 'SALE_CONSUMPTION') {
        row.saleQty += Math.abs(quantity);
        row.saleValue += Math.abs(value);
      }
      movementByItem.set(movement.inventoryItemId, row);
    }

    const orders = await this.prisma.order.findMany({
      where: {
        outletId,
        fulfillmentStatus: 'COMPLETED',
        createdAt: { gte: start, lt: stocktake.cutoffAt },
        financialEvents: { none: { outletId, type: 'VOID' } },
      },
      select: {
        lines: {
          where: { outletId },
          select: {
            quantity: true,
            hppSnapshot: true,
            recipeSnapshotKnown: true,
            transactionComponents: {
              select: { inventoryItemId: true, totalQuantity: true, unitCostSnapshot: true },
            },
          },
        },
      },
    });
    let theoreticalHpp = 0;
    let hppCompleteLines = 0;
    let totalSoldLines = 0;
    const theoreticalUsage = new Map<string, number>();
    const theoreticalUsageValue = new Map<string, number>();
    for (const order of orders) {
      for (const line of order.lines) {
        totalSoldLines += 1;
        const costIncomplete = line.transactionComponents.some(
          (component) => component.inventoryItemId !== null && component.unitCostSnapshot === null,
        );
        if (line.hppSnapshot === null || !line.recipeSnapshotKnown || costIncomplete) continue;
        theoreticalHpp += line.hppSnapshot * line.quantity;
        hppCompleteLines += 1;
        for (const component of line.transactionComponents) {
          if (component.inventoryItemId === null) continue;
          theoreticalUsage.set(
            component.inventoryItemId,
            (theoreticalUsage.get(component.inventoryItemId) ?? 0) + numberOf(component.totalQuantity),
          );
          if (component.unitCostSnapshot !== null) {
            theoreticalUsageValue.set(
              component.inventoryItemId,
              (theoreticalUsageValue.get(component.inventoryItemId) ?? 0)
                + numberOf(component.totalQuantity) * numberOf(component.unitCostSnapshot),
            );
          }
        }
      }
    }

    const openingLines = new Map(previous?.lines.map((line) => [line.inventoryItemId, line]) ?? []);
    const rows = stocktake.lines.map((line) => {
      const movement = movementByItem.get(line.inventoryItemId) ?? {
        receiptValue: 0, receiptQty: 0, wasteValue: 0, wasteQty: 0,
        adjustmentValue: 0, adjustmentQty: 0, saleValue: 0, saleQty: 0,
      };
      const opening = openingLines.get(line.inventoryItemId);
      return {
        inventoryItemId: line.inventoryItemId,
        code: line.itemCodeSnapshot,
        name: line.itemNameSnapshot,
        category: line.categorySnapshot,
        unit: line.baseUnitSnapshot,
        openingQuantity: opening?.countAtCutoff == null ? null : numberOf(opening.countAtCutoff),
        openingValue: opening?.closingValue == null ? null : numberOf(opening.closingValue),
        receiptsQuantity: roundMoney(movement.receiptQty),
        receiptsValue: roundMoney(movement.receiptValue),
        theoreticalUsageQuantity: roundMoney(theoreticalUsage.get(line.inventoryItemId) ?? 0),
        theoreticalUsageValue: roundMoney(theoreticalUsageValue.get(line.inventoryItemId) ?? 0),
        recordedSaleConsumptionQuantity: roundMoney(movement.saleQty),
        recordedSaleConsumptionValue: roundMoney(movement.saleValue),
        wasteQuantity: roundMoney(movement.wasteQty),
        wasteValue: roundMoney(movement.wasteValue),
        adjustmentQuantity: roundMoney(movement.adjustmentQty),
        adjustmentValue: roundMoney(movement.adjustmentValue),
        bookQuantityAtCutoff: numberOf(line.bookQuantity),
        physicalQuantity: line.countAtCutoff == null ? null : numberOf(line.countAtCutoff),
        varianceQuantity: line.countAtCutoff == null
          ? null
          : roundMoney(numberOf(line.countAtCutoff) - numberOf(line.bookQuantity)),
        unitCostAtCutoff: numberOf(line.unitCostSnapshot),
        costKnown: line.costKnownSnapshot,
        closingValue: line.closingValue == null ? null : numberOf(line.closingValue),
      };
    });
    const openingCoverageComplete = previous !== null
      && previous.lines.every((line) => line.costKnownSnapshot && line.closingValue !== null);
    const openingValue = openingCoverageComplete
      ? previous.lines.reduce((sum, line) => sum + numberOf(line.closingValue!), 0)
      : null;
    const receiptValue = rows.reduce((sum, row) => sum + row.receiptsValue, 0);
    const closingValue = rows.reduce((sum, row) => sum + (row.closingValue ?? 0), 0);
    const closingCoverageComplete = stocktake.lines.every(
      (line) => line.costKnownSnapshot && line.closingValue !== null,
    );
    const cogsActual = openingValue === null || !closingCoverageComplete
      ? null
      : roundMoney(openingValue + receiptValue - closingValue);

    return {
      periodKey,
      period: { start: start.toISOString(), endExclusive: stocktake.cutoffAt.toISOString(), timezone },
      status: stocktake.revision > 1 ? 'REVISED_FINAL' : 'FINAL',
      revision: stocktake.revision,
      approvedAt: stocktake.approvedAt?.toISOString() ?? null,
      approvedBy: stocktake.approvedBy,
      coverage: {
        itemCount: rows.length,
        counted: rows.filter((row) => row.physicalQuantity !== null).length,
        withoutKnownUnitCost: stocktake.lines.filter((line) => !line.costKnownSnapshot).length,
        hppLines: hppCompleteLines,
        salesLines: totalSoldLines,
        hppRatio: totalSoldLines === 0 ? 1 : hppCompleteLines / totalSoldLines,
      },
      totals: {
        openingValue,
        receiptsValue: roundMoney(receiptValue),
        closingValue: roundMoney(closingValue),
        cogsActual,
        theoreticalHpp: roundMoney(theoreticalHpp),
        actualVsTheoretical: cogsActual === null ? null : roundMoney(cogsActual - theoreticalHpp),
        wasteValue: roundMoney(rows.reduce((sum, row) => sum + row.wasteValue, 0)),
        adjustmentValue: roundMoney(rows.reduce((sum, row) => sum + row.adjustmentValue, 0)),
      },
      note: 'COGS operasional berdasarkan persediaan dan opname; mencakup waste/selisih, tidak mencakup tenaga kerja, overhead, atau landed cost yang tidak dicatat. Bukan laporan akuntansi tersertifikasi.',
      items: rows,
    };
  }

  private async timezone(outletId: string) {
    const outlet = await this.prisma.outlet.findUnique({
      where: { id: outletId },
      select: { timezone: true },
    });
    if (!outlet) throw new NotFoundException('Outlet not found');
    try {
      new Intl.DateTimeFormat('en-US', { timeZone: outlet.timezone }).format(new Date());
    } catch {
      throw new BadRequestException('Outlet timezone is invalid');
    }
    return outlet.timezone;
  }

  private withSummary<
    T extends {
      lines: Array<{
        physicalQuantity: Prisma.Decimal | null;
        bookQuantity: Prisma.Decimal;
        unitCostSnapshot: Prisma.Decimal;
      }>;
    },
  >(stocktake: T) {
    const counted = stocktake.lines.filter((line) => line.physicalQuantity !== null).length;
    return {
      ...stocktake,
      summary: {
        itemCount: stocktake.lines.length,
        counted,
        uncounted: stocktake.lines.length - counted,
        bookValue: roundMoney(stocktake.lines.reduce(
          (sum, line) => sum + numberOf(line.bookQuantity) * numberOf(line.unitCostSnapshot),
          0,
        )),
        varianceValue: roundMoney(stocktake.lines.reduce((sum, line) => sum + (
          line.physicalQuantity === null
            ? 0
            : (numberOf(line.physicalQuantity) - numberOf(line.bookQuantity)) * numberOf(line.unitCostSnapshot)
        ), 0)),
      },
    };
  }

  private async withSerializableRetry<T>(operation: () => Promise<T>): Promise<T> {
    for (let attempt = 0; ; attempt += 1) {
      try {
        return await operation();
      } catch (error) {
        if (!(error instanceof Error && 'code' in error && error.code === 'P2034') || attempt >= 2) {
          throw error;
        }
      }
    }
  }
}
