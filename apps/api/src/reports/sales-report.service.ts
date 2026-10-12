import { BadRequestException, Injectable } from '@nestjs/common';
import { Prisma } from '../generated/prisma/client.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { SalesReportQueryDto } from './sales-report.dto.js';
import { reconcileStockMovements } from '../inventory/stock-reconciliation.js';

const DAY_MS = 24 * 60 * 60 * 1000;
const MAX_RANGE_DAYS = 366;
const ORDER_BATCH_SIZE = 1_000;
type TrendInterval = 'day' | 'week' | 'month';
const dayLabel = (value: Date): string => value.toISOString().slice(0, 10);

const trendIntervalForDays = (days: number): TrendInterval =>
  days <= 90 ? 'day' : days <= 730 ? 'week' : 'month';

const trendBucket = (day: string, interval: TrendInterval) => {
  const date = utcDay(day);
  if (interval === 'day') return { date: day, label: day };
  if (interval === 'month') {
    const month = `${day.slice(0, 7)}-01`;
    return { date: month, label: day.slice(0, 7) };
  }
  const weekday = date.getUTCDay();
  const mondayOffset = (weekday + 6) % 7;
  const monday = dayLabel(addDays(date, -mondayOffset));
  return { date: monday, label: `Minggu ${monday}` };
};

const newTrendBucket = () => ({
  gross: 0,
  refunds: 0,
  net: 0,
  transactions: 0,
  units: 0,
});

const compareBucketDate = (a: string, b: string) => a.localeCompare(b);
const addDays = (value: Date, days: number): Date =>
  new Date(value.getTime() + days * DAY_MS);
const utcDay = (value: string): Date => {
  const date = new Date(`${value}T00:00:00.000Z`);
  if (!Number.isFinite(date.getTime()) || dayLabel(date) !== value) {
    throw new BadRequestException(
      'Report dates must be valid YYYY-MM-DD dates',
    );
  }
  return date;
};

const partsInTimeZone = (value: Date, timeZone: string) => {
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    weekday: 'short',
    hourCycle: 'h23',
  }).formatToParts(value);
  const get = (type: string) => parts.find((part) => part.type === type)?.value;
  const day = `${get('year')}-${get('month')}-${get('day')}`;
  const weekday = get('weekday') ?? 'Unknown';
  const hour = Number(get('hour') ?? 0);
  return { day, weekday, hour: hour === 24 ? 0 : hour };
};

const zonedMidnightUtc = (date: Date, timeZone: string): Date => {
  const target = `${dayLabel(date)}T00:00:00`;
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
    const get = (type: string) =>
      Number(parts.find((part) => part.type === type)?.value);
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

type ReportOrder = {
  id: string;
  createdAt: Date;
  fulfillmentStatus: 'PROCESSING' | 'COMPLETED';
  paymentMethod: 'CASH' | 'QRIS';
  subtotalAmount: number;
  discountAmount: number;
  roundingAdjustment?: number;
  totalAmount: number;
  financialEvents: Array<{
    type: 'VOID' | 'REFUND';
    amount: number;
    allocations: Prisma.JsonValue;
    occurredAt: Date;
  }>;
  lines: Array<{
    id: string;
    name: string;
    productId: string;
    quantity: number;
    total: number;
    discountAmount: number | null;
    categorySnapshot: string | null;
    hppSnapshot: number | null;
    recipeSnapshot: Prisma.JsonValue;
  }>;
};

type RefundLineAllocation = {
  orderLineId: string;
  grossAmount?: number;
  discountAmount?: number;
  taxAmount?: number;
  serviceCharge?: number;
  netAmount?: number;
  amount?: number;
  quantity?: number | null;
};

const objectRows = (value: Prisma.JsonValue): Record<string, unknown>[] =>
  Array.isArray(value)
    ? value.filter(
        (row): row is Prisma.JsonObject =>
          row !== null && typeof row === 'object' && !Array.isArray(row),
      )
    : [];

@Injectable()
export class SalesReportService {
  constructor(private readonly prisma: PrismaService) {}

  async getReport(
    outletId: string,
    query: SalesReportQueryDto,
    includeOwnerAnalytics: boolean,
  ) {
    const allHistory = query.allHistory === 'true';
    if ((query.from == null) !== (query.to == null)) {
      throw new BadRequestException('Both from and to dates are required');
    }
    if (allHistory && (query.from != null || query.to != null)) {
      throw new BadRequestException(
        'All-history reports cannot be combined with dates',
      );
    }

    const outlet = await this.prisma.outlet.findUnique({
      where: { id: outletId },
      select: { id: true, timezone: true },
    });
    if (!outlet)
      throw new BadRequestException('Outlet reporting timezone is unavailable');

    let timeZone = outlet.timezone;
    let timezoneWarning: string | null = null;
    try {
      new Intl.DateTimeFormat('en-US', { timeZone }).format(new Date());
    } catch {
      timeZone = 'UTC';
      timezoneWarning =
        'Zona waktu outlet tidak valid; tampilan menggunakan UTC.';
    }

    let from: Date;
    let toExclusive: Date;
    let periodStart: Date;
    let periodEnd: Date;
    if (query.from && query.to) {
      const fromDay = utcDay(query.from);
      const toDay = utcDay(query.to);
      if (toDay < fromDay) {
        throw new BadRequestException(
          'Report range end must not precede its start',
        );
      }
      const days =
        Math.floor((toDay.getTime() - fromDay.getTime()) / DAY_MS) + 1;
      if (days > MAX_RANGE_DAYS) {
        throw new BadRequestException(
          `Report range cannot exceed ${MAX_RANGE_DAYS} days`,
        );
      }
      from = zonedMidnightUtc(fromDay, timeZone);
      toExclusive = zonedMidnightUtc(addDays(toDay, 1), timeZone);
      periodStart = fromDay;
      periodEnd = addDays(toDay, 1);
    } else {
      const nowLocal = partsInTimeZone(new Date(), timeZone);
      const today = utcDay(nowLocal.day);
      if (allHistory) {
        const earliest = await this.prisma.order.findFirst({
          where: { outletId },
          orderBy: [{ createdAt: 'asc' }, { id: 'asc' }],
          select: { createdAt: true },
        });
        periodStart = earliest
          ? utcDay(partsInTimeZone(earliest.createdAt, timeZone).day)
          : today;
        periodEnd = addDays(today, 1);
        from = zonedMidnightUtc(periodStart, timeZone);
        toExclusive = zonedMidnightUtc(periodEnd, timeZone);
      } else {
        periodStart = addDays(today, -29);
        periodEnd = addDays(today, 1);
        from = zonedMidnightUtc(periodStart, timeZone);
        toExclusive = zonedMidnightUtc(periodEnd, timeZone);
      }
    }

    const duration = periodEnd.getTime() - periodStart.getTime();
    const periodDays = Math.max(1, Math.ceil(duration / DAY_MS));
    const trendInterval = trendIntervalForDays(periodDays);
    const priorStart = addDays(periodStart, -periodDays);
    const priorFrom = zonedMidnightUtc(priorStart, timeZone);
    const priorTo = from!;

    const priorRaw =
      includeOwnerAnalytics && !allHistory
        ? await this.prisma.order.findMany({
            where: { outletId, createdAt: { gte: priorFrom, lt: priorTo } },
            select: {
              id: true,
              totalAmount: true,
              financialEvents: {
                where: { outletId },
                select: { type: true, amount: true },
              },
            },
            take: 50_001,
          })
        : [];

    if (!allHistory) {
      from = zonedMidnightUtc(periodStart, timeZone);
      toExclusive = zonedMidnightUtc(periodEnd, timeZone);
    }

    if (priorRaw.length > 50_000) {
      throw new BadRequestException(
        'Periode laporan terlalu besar; pilih rentang yang lebih pendek',
      );
    }

    let orderCount = 0;
    let validTransactionCount = 0;
    let gross = 0;
    let refunds = 0;
    let roundingAdjustmentTotal = 0;
    let voidedAmount = 0;
    const paymentGroups = {
      CASH: { count: 0, amount: 0 },
      QRIS: { count: 0, amount: 0 },
    };
    const categoryGroups = new Map<
      string,
      { units: number; gross: number; net: number }
    >();
    const productGroups = new Map<
      string,
      {
        productId: string;
        name: string;
        units: number;
        gross: number;
        net: number;
        hpp: number;
        hppCovered: number;
      }
    >();
    const hourGroups = Array.from({ length: 24 }, () => ({
      transactions: 0,
      units: 0,
      gross: 0,
      net: 0,
    }));
    const weekdayGroups = new Map<
      string,
      { transactions: number; units: number; gross: number; net: number }
    >();
    const daily = new Map<
      string,
      {
        gross: number;
        refunds: number;
        net: number;
        transactions: number;
        units: number;
      }
    >();
    const trendBuckets = new Map<
      string,
      ReturnType<typeof newTrendBucket> & { label: string }
    >();
    const topMenuGroups = new Map<string, { name: string; units: number }>();
    let lineCount = 0;
    let hppCovered = 0;
    let snapshotCategoryMissing = 0;
    let snapshotRefundAllocationMissing = 0;

    const processOrders = (page: unknown[]) => {
      for (const rawOrder of page) {
        const order = rawOrder as ReportOrder;
        orderCount += 1;
        const isVoided = order.financialEvents.some(
          (event) => event.type === 'VOID',
        );
        if (isVoided) {
          voidedAmount += order.totalAmount;
          continue;
        }
        validTransactionCount += 1;
        gross += order.totalAmount;
        roundingAdjustmentTotal += order.roundingAdjustment ?? 0;
        const eventDate = partsInTimeZone(order.createdAt, timeZone);
        const orderRefunds = order.financialEvents
          .filter((event) => event.type === 'REFUND')
          .reduce((sum, event) => sum + event.amount, 0);
        paymentGroups[order.paymentMethod].count += 1;
        paymentGroups[order.paymentMethod].amount +=
          order.totalAmount - orderRefunds;
        refunds += orderRefunds;
        const bucketKey = trendBucket(eventDate.day, trendInterval);
        const bucket = trendBuckets.get(bucketKey.date) ?? {
          ...newTrendBucket(),
          label: bucketKey.label,
        };
        bucket.gross += order.totalAmount;
        bucket.refunds += orderRefunds;
        bucket.net += order.totalAmount - orderRefunds;
        bucket.transactions += 1;
        trendBuckets.set(bucketKey.date, bucket);
        const day = (trendInterval === 'day'
          ? daily.get(eventDate.day)
          : null) ?? {
          gross: 0,
          refunds: 0,
          net: 0,
          transactions: 0,
          units: 0,
        };
        day.gross += order.totalAmount;
        day.refunds += orderRefunds;
        day.net += order.totalAmount - orderRefunds;
        day.transactions += 1;
        const weekday = weekdayGroups.get(eventDate.weekday) ?? {
          transactions: 0,
          units: 0,
          gross: 0,
          net: 0,
        };
        weekday.transactions += 1;
        hourGroups[eventDate.hour].transactions += 1;
        hourGroups[eventDate.hour].gross += order.totalAmount;
        hourGroups[eventDate.hour].net += order.totalAmount - orderRefunds;
        if (trendInterval === 'day') daily.set(eventDate.day, day);
        weekdayGroups.set(eventDate.weekday, weekday);

        const allocatedRefunds = new Map<
          string,
          { gross: number; discount: number; net: number; quantity: number }
        >();
        for (const event of order.financialEvents.filter(
          (row) => row.type === 'REFUND',
        )) {
          const allocations = objectRows(
            event.allocations as Prisma.JsonValue,
          ) as RefundLineAllocation[];
          if (allocations.length === 0) {
            snapshotRefundAllocationMissing += 1;
            continue;
          }
          for (const allocation of allocations) {
            if (!allocation.orderLineId) continue;
            const old = allocatedRefunds.get(allocation.orderLineId) ?? {
              gross: 0,
              discount: 0,
              net: 0,
              quantity: 0,
            };
            old.gross += allocation.grossAmount ?? 0;
            old.discount += allocation.discountAmount ?? 0;
            old.net += allocation.netAmount ?? allocation.amount ?? 0;
            old.quantity += allocation.quantity ?? 0;
            allocatedRefunds.set(allocation.orderLineId, old);
          }
        }

        for (const line of order.lines) {
          lineCount += 1;
          const refundsForLine = allocatedRefunds.get(line.id);
          const product = productGroups.get(line.productId) ?? {
            productId: line.productId,
            name: line.name,
            units: 0,
            gross: 0,
            net: 0,
            hpp: 0,
            hppCovered: 0,
          };
          const lineGross = line.total;
          const menu = topMenuGroups.get(line.productId) ?? {
            name: line.name,
            units: 0,
          };
          menu.units += line.quantity - (refundsForLine?.quantity ?? 0);
          topMenuGroups.set(line.productId, menu);
          const lineDiscount = line.discountAmount ?? 0;
          const lineNet = lineGross - lineDiscount - (refundsForLine?.net ?? 0);
          product.units += line.quantity - (refundsForLine?.quantity ?? 0);
          product.gross += lineGross;
          product.net += lineNet;
          if (line.hppSnapshot !== null) {
            product.hpp += line.hppSnapshot * line.quantity;
            product.hppCovered += 1;
            hppCovered += 1;
          }
          if (
            line.categorySnapshot == null ||
            line.categorySnapshot.trim() === ''
          )
            snapshotCategoryMissing += 1;
          const category =
            line.categorySnapshot?.trim() || 'Uncategorized / legacy';
          const categoryRow = categoryGroups.get(category) ?? {
            units: 0,
            gross: 0,
            net: 0,
          };
          categoryRow.units += line.quantity - (refundsForLine?.quantity ?? 0);
          categoryRow.gross += lineGross;
          categoryRow.net += lineNet;
          categoryGroups.set(category, categoryRow);
          const netUnits = line.quantity - (refundsForLine?.quantity ?? 0);
          day.units += netUnits;
          weekday.units += netUnits;
          hourGroups[eventDate.hour].units += netUnits;
          bucket.units += netUnits;
          productGroups.set(line.productId, product);
        }
        if (trendInterval === 'day') daily.set(eventDate.day, day);
        weekdayGroups.set(eventDate.weekday, weekday);
      }
    };

    const orderWhere: Record<string, unknown> = {
      outletId,
      createdAt: { gte: from!, lt: toExclusive! },
    };
    let cursor: { id: string; createdAt: Date } | undefined;
    while (true) {
      const page = await this.prisma.order.findMany({
        where: {
          ...orderWhere,
          ...(cursor
            ? {
                OR: [
                  { createdAt: { gt: cursor.createdAt } },
                  { createdAt: cursor.createdAt, id: { gt: cursor.id } },
                ],
              }
            : {}),
        },
        select: {
          id: true,
          createdAt: true,
          fulfillmentStatus: true,
          paymentMethod: true,
          subtotalAmount: true,
          discountAmount: true,
          roundingAdjustment: true,
          totalAmount: true,
          financialEvents: {
            where: { outletId },
            select: {
              type: true,
              amount: true,
              allocations: true,
              occurredAt: true,
            },
          },
          lines: {
            where: { outletId },
            select: {
              id: true,
              name: true,
              productId: true,
              quantity: true,
              total: true,
              discountAmount: true,
              categorySnapshot: true,
              hppSnapshot: true,
              recipeSnapshot: true,
            },
          },
        },
        orderBy: [{ createdAt: 'asc' }, { id: 'asc' }],
        take: ORDER_BATCH_SIZE,
      });
      if (page.length === 0) break;
      processOrders(page);
      const last = page[page.length - 1] as { id: string; createdAt: Date };
      cursor = { id: last.id, createdAt: last.createdAt };
      if (!allHistory && page.length < ORDER_BATCH_SIZE) break;
    }

    const net = gross - refunds;
    const base = {
      period: {
        from: from!.toISOString(),
        toExclusive: toExclusive!.toISOString(),
        timezone: timeZone,
        localFrom: dayLabel(periodStart),
        localTo: dayLabel(addDays(periodEnd, -1)),
      },
      dataQuality: {
        timezoneWarning,
        acceptedTransactions: validTransactionCount,
        voidedTransactions: orderCount - validTransactionCount,
        pendingTransactions: 0,
        categorySnapshotCoverage:
          lineCount === 0
            ? 1
            : (lineCount - snapshotCategoryMissing) / lineCount,
      },
      summary: {
        transactions: validTransactionCount,
        roundingAdjustment: roundingAdjustmentTotal,
        payments: {
          total: net,
          cash: { ...paymentGroups.CASH },
          qris: {
            ...paymentGroups.QRIS,
            label: 'QRIS dicatat manual — belum terverifikasi',
          },
        },
      },
      operational: {
        trendInterval,
        trend: [...trendBuckets.entries()]
          .sort(([a], [b]) => compareBucketDate(a, b))
          .map(([date, value]) => ({
            date,
            label: value.label,
            transactions: value.transactions,
            units: value.units,
          })),
        products: [...topMenuGroups.entries()]
          .map(([productId, product]) => ({ productId, ...product }))
          .sort((a, b) => b.units - a.units || a.name.localeCompare(b.name)),
        daily:
          trendInterval === 'day'
            ? [...daily.entries()].map(([date, value]) => ({
                date,
                transactions: value.transactions,
                units: value.units,
              }))
            : [],
        categories: [...categoryGroups.entries()].map(([category, value]) => ({
          category,
          units: value.units,
        })),
        hours: hourGroups.map((value, hour) => ({
          hour,
          transactions: value.transactions,
          units: value.units,
        })),
        weekdays: [...weekdayGroups.entries()].map(([weekday, value]) => ({
          weekday,
          transactions: value.transactions,
          units: value.units,
        })),
      },
    };

    if (!includeOwnerAnalytics) return base;

    const priorOrders = priorRaw as Array<{
      totalAmount: number;
      financialEvents: Array<{ type: string; amount: number }>;
    }>;
    const priorValid = priorOrders.filter(
      (order) => !order.financialEvents.some((event) => event.type === 'VOID'),
    );
    const priorGross = priorValid.reduce(
      (sum, order) => sum + order.totalAmount,
      0,
    );
    const priorRefunds = priorValid.reduce(
      (sum, order) =>
        sum +
        order.financialEvents
          .filter((event) => event.type === 'REFUND')
          .reduce((value, event) => value + event.amount, 0),
      0,
    );
    const priorNet = priorGross - priorRefunds;
    const salesGrowth =
      !allHistory && priorNet > 0 ? ((net - priorNet) / priorNet) * 100 : null;
    const reconciliationMovements: Array<{
      kind: 'RECEIPT' | 'ADJUSTMENT' | 'SALE_CONSUMPTION' | 'WASTE';
      quantityDelta: number;
      valueDelta: number;
      inventoryItem: {
        id: string;
        name: string;
        code: string;
        baseUnit: string;
      };
      orderLine?: {
        recipeSnapshotKnown: boolean;
        transactionComponents: Array<{
          inventoryItemId: string | null;
          totalQuantity: number;
        }>;
      } | null;
    }> = [];
    const movementPageSize = 1_000;
    let movementCursor: { id: string; createdAt: Date } | undefined;
    while (true) {
      const movementPage = await this.prisma.stockMovement.findMany({
        where: {
          outletId,
          createdAt: { gte: from!, lt: toExclusive! },
          ...(movementCursor
            ? {
                OR: [
                  { createdAt: { gt: movementCursor.createdAt } },
                  {
                    createdAt: movementCursor.createdAt,
                    id: { gt: movementCursor.id },
                  },
                ],
              }
            : {}),
        },
        select: {
          id: true,
          createdAt: true,
          kind: true,
          quantityDelta: true,
          valueDelta: true,
          inventoryItem: {
            select: { id: true, name: true, code: true, baseUnit: true },
          },
          orderLine: {
            select: {
              recipeSnapshotKnown: true,
              transactionComponents: {
                select: { inventoryItemId: true, totalQuantity: true },
              },
            },
          },
        },
        orderBy: [{ createdAt: 'asc' }, { id: 'asc' }],
        take: movementPageSize,
      });
      for (const movement of movementPage) {
        reconciliationMovements.push({
          ...movement,
          quantityDelta: Number(movement.quantityDelta),
          valueDelta: Number(movement.valueDelta),
          orderLine: movement.orderLine
            ? {
                recipeSnapshotKnown: movement.orderLine.recipeSnapshotKnown,
                transactionComponents:
                  movement.orderLine.transactionComponents.map((component) => ({
                    inventoryItemId: component.inventoryItemId,
                    totalQuantity: Number(component.totalQuantity),
                  })),
              }
            : null,
        });
      }
      if (movementPage.length < movementPageSize) break;
      const lastMovement = movementPage[movementPage.length - 1] as {
        id: string;
        createdAt: Date;
      };
      movementCursor = {
        id: lastMovement.id,
        createdAt: lastMovement.createdAt,
      };
    }

    return {
      ...base,
      owner: {
        revenue: {
          gross,
          roundingAdjustment: roundingAdjustmentTotal,
          refunds,
          net,
          voided: voidedAmount,
        },
        averageOrderValue:
          validTransactionCount === 0
            ? null
            : Math.round(net / validTransactionCount),
        growth: {
          previousNet: priorNet,
          previousVoided: priorOrders.filter((order) =>
            order.financialEvents.some((event) => event.type === 'VOID'),
          ).length,
          previousTransactions: priorValid.length,
          percent: salesGrowth,
          comparable: !allHistory && priorNet > 0,
          note: allHistory
            ? 'Seluruh histori tidak memiliki satu periode pembanding yang setara.'
            : priorNet > 0
              ? null
              : 'Baseline periode sebelumnya nol atau tidak tersedia.',
        },
        trendInterval,
        trend: [...trendBuckets.entries()]
          .sort(([a], [b]) => compareBucketDate(a, b))
          .map(([date, value]) => ({ date, ...value })),
        categories: [...categoryGroups.entries()].map(([category, value]) => ({
          category,
          ...value,
        })),
        products: [...productGroups.values()].map((value) => ({
          name: value.name,
          productId: value.productId,
          units: value.units,
          gross: value.gross,
          net: value.net,
          hpp: value.hpp,
          grossProfit: value.net - value.hpp,
          marginPercent:
            value.net > 0 ? ((value.net - value.hpp) / value.net) * 100 : null,
          hppCoverage: lineCount === 0 ? 0 : value.hppCovered,
        })),
        hours: hourGroups.map((value, hour) => ({ hour, ...value })),
        weekdays: [...weekdayGroups.entries()].map(([weekday, value]) => ({
          weekday,
          ...value,
        })),
        payments: {
          cash: paymentGroups.CASH,
          qris: paymentGroups.QRIS,
          qrisNote: 'QRIS dicatat manual — belum terverifikasi.',
        },
        profitabilityCoverage: {
          lines: lineCount,
          hppLines: hppCovered,
          ratio: lineCount === 0 ? 0 : hppCovered / lineCount,
          refundAllocationEventsMissing: snapshotRefundAllocationMissing,
        },
        inventoryVsSales: reconcileStockMovements(reconciliationMovements).map(
          (row) => ({
            ...row,
            theoreticalUsage: Number(row.theoreticalUsage.toFixed(3)),
            actualSaleConsumption: Number(row.actualSaleConsumption.toFixed(3)),
            variance:
              row.variance === null ? null : Number(row.variance.toFixed(3)),
            waste: Number(row.waste.toFixed(3)),
            adjustment: Number(row.adjustment.toFixed(3)),
            receipts: Number(row.receipts.toFixed(3)),
            recordedMovementValue: Number(row.recordedMovementValue.toFixed(2)),
          }),
        ),
      },
      periodComparison: allHistory
        ? null
        : {
            days: periodDays,
            previousFrom: priorFrom.toISOString(),
            previousToExclusive: from!.toISOString(),
          },
    };
  }
}
