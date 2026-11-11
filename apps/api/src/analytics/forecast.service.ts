import {
  BadRequestException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service.js';
import { AnalyticsService, type AnalyticsRange } from './analytics.service.js';
import { isoDaysBetween, toDailySeries } from './forecast-baseline.js';
import {
  callForecastService,
  type ForecastEvaluation,
  type ForecastFuture,
} from './forecast-client.js';
import { addIsoDays, localIsoDay, resolveTimeZone } from './local-day.js';
import { RESTOCK_TARGET_COVER_DAYS } from './restock-rules.js';
import { round3 } from './rounding.js';

export type {
  ForecastEvaluation,
  ForecastFuture,
  ForecastMetrics,
} from './forecast-client.js';

export const FORECAST_HISTORY_DAYS = 120;
export const FORECAST_PATTERN_DAYS = 28;
const ANOMALY_LIMIT = 5;
const WEEKDAY_LABELS = [
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  'Jumat',
  'Sabtu',
  'Minggu',
];

export type ForecastHistory = {
  days: string[];
  quantities: number[];
  unit: string;
};

export type ForecastWeekdayAverage = {
  weekday: string;
  average: number;
  days: number;
};

export type ForecastAnomaly = {
  day: string;
  actual: number;
  expected: number;
  direction: 'SPIKE' | 'DROP';
};

export type ForecastStockInsight = {
  baseUnit: string;
  availableQuantity: number;
  reorderLevel: number;
  averageDailyForecast: number;
  coverDays: number | null;
  stockoutDay: string | null;
  suggestedPurchaseQuantity: number;
  estimatedCost: number;
  targetCoverDays: number;
};

export type ForecastInsights = {
  weekdayPattern: ForecastWeekdayAverage[];
  peakWeekday: string | null;
  quietWeekday: string | null;
  anomalies: ForecastAnomaly[];
  stock: ForecastStockInsight;
  advisory: string;
};

export type ForecastResponse = {
  inventoryItemId: string;
  range: AnalyticsRange;
  historyDays: number;
  history: ForecastHistory;
  evaluation: ForecastEvaluation;
  forecast: ForecastFuture;
  insights: ForecastInsights;
};

const mean = (values: number[]) =>
  values.length === 0 ? 0 : values.reduce((sum, value) => sum + value, 0) / values.length;
/** Senin = 0 sampai Minggu = 6, sama seperti fitur `weekday` di layanan Python. */
const weekdayIndex = (day: string) =>
  (new Date(`${day}T00:00:00Z`).getUTCDay() + 6) % 7;

@Injectable()
export class ForecastService {
  constructor(
    private readonly analytics: AnalyticsService,
    private readonly prisma: PrismaService,
  ) {}

  async evaluateItem(
    outletId: string,
    inventoryItemId: string,
    now: Date = new Date(),
  ): Promise<ForecastResponse> {
    const [item, outlet] = await Promise.all([
      this.prisma.inventoryItem.findFirst({
        where: { id: inventoryItemId, outletId },
        select: {
          baseUnit: true,
          onHand: true,
          reservedQuantity: true,
          reorderLevel: true,
          averageUnitCost: true,
        },
      }),
      this.prisma.outlet.findUnique({
        where: { id: outletId },
        select: { timezone: true },
      }),
    ]);
    const timeZone = resolveTimeZone(outlet?.timezone);
    // Hari berjalan belum lengkap: riwayat berakhir di hari lokal terakhir yang
    // utuh supaya model tidak belajar dari pemakaian setengah hari.
    const historyEnd = addIsoDays(localIsoDay(now, timeZone), -1);
    const range: AnalyticsRange = {
      from: addIsoDays(historyEnd, -(FORECAST_HISTORY_DAYS - 1)),
      to: historyEnd,
    };
    if (!item) {
      throw new NotFoundException('Bahan tidak ditemukan pada outlet ini.');
    }

    const rows = await this.analytics.getConsumptionSeries(
      outletId,
      inventoryItemId,
      range,
    );
    const days = isoDaysBetween(range.from, range.to);
    const quantities = toDailySeries(
      rows.map((row) => ({ day: row.day, quantity: row.quantity })),
      range.from,
      range.to,
    );

    if (rows.length < 14) {
      throw new BadRequestException(
        'Data konsumsi belum cukup: minimal 14 hari dengan pemakaian diperlukan.',
      );
    }
    const result = await callForecastService({ days, quantities });
    return {
      inventoryItemId,
      range,
      historyDays: days.length,
      history: { days, quantities, unit: item.baseUnit },
      evaluation: {
        randomForest: result.randomForest,
        movingAverage7: result.movingAverage7,
        movingAverage28: result.movingAverage28,
        horizonDays: result.horizonDays,
        folds: result.folds,
      },
      forecast: result.forecast,
      insights: {
        ...this.buildPatternInsights(days, quantities),
        stock: this.buildStockInsight(
          item,
          result.forecast.randomForest,
          now,
          timeZone,
        ),
        advisory:
          'Estimasi dari forecast pemakaian bahan. Bukan purchase order dan tidak mengubah stok.',
      },
    };
  }

  private buildPatternInsights(
    days: string[],
    quantities: number[],
  ): Pick<
    ForecastInsights,
    'weekdayPattern' | 'peakWeekday' | 'quietWeekday' | 'anomalies'
  > {
    const windowStart = Math.max(0, days.length - FORECAST_PATTERN_DAYS);
    const buckets = WEEKDAY_LABELS.map(() => ({ total: 0, days: 0 }));
    for (let index = windowStart; index < days.length; index += 1) {
      const bucket = buckets[weekdayIndex(days[index])];
      bucket.total += quantities[index] ?? 0;
      bucket.days += 1;
    }
    const weekdayPattern = WEEKDAY_LABELS.map((weekday, index) => ({
      weekday,
      average: round3(buckets[index].total / Math.max(1, buckets[index].days)),
      days: buckets[index].days,
    }));
    const observed = weekdayPattern.filter(
      (entry) => entry.days > 0 && entry.average > 0,
    );
    const peak = observed.reduce<ForecastWeekdayAverage | null>(
      (best, entry) => (best === null || entry.average > best.average ? entry : best),
      null,
    );
    const quiet = observed.reduce<ForecastWeekdayAverage | null>(
      (best, entry) => (best === null || entry.average < best.average ? entry : best),
      null,
    );

    const anomalies: ForecastAnomaly[] = [];
    for (let index = FORECAST_PATTERN_DAYS; index < quantities.length; index += 1) {
      const window = quantities.slice(index - FORECAST_PATTERN_DAYS, index);
      // Jangan menilai anomali dari baseline yang hampir seluruhnya nol: awal
      // pemakaian baru akan tampak seperti lonjakan padahal bukan.
      if (window.filter((value) => value > 0).length < 14) continue;
      const expected = mean(window);
      if (expected <= 0) continue;
      const actual = quantities[index] ?? 0;
      const deviation = Math.abs(actual - expected);
      const sigma = Math.sqrt(
        mean(window.map((value) => (value - expected) ** 2)),
      );
      // Hanya lonjakan/penurunan yang jelas: minimal 1 unit dan 2 simpangan baku.
      // Baseline yang stabil (sigma 0) tetap bisa dinilai dari selisih 1 unit.
      if (deviation < Math.max(1, 2 * sigma)) continue;
      if (actual > expected) {
        anomalies.push({
          day: days[index],
          actual: round3(actual),
          expected: round3(expected),
          direction: 'SPIKE',
        });
      } else if (actual < expected) {
        anomalies.push({
          day: days[index],
          actual: round3(actual),
          expected: round3(expected),
          direction: 'DROP',
        });
      }
    }

    return {
      weekdayPattern,
      peakWeekday: peak?.weekday ?? null,
      quietWeekday: quiet?.weekday ?? null,
      anomalies: anomalies.slice(-ANOMALY_LIMIT).reverse(),
    };
  }

  private buildStockInsight(
    item: {
      baseUnit: string;
      onHand: { toString(): string };
      reservedQuantity: { toString(): string };
      reorderLevel: { toString(): string };
      averageUnitCost: { toString(): string };
    },
    forecast: number[],
    now: Date,
    timeZone: string,
  ): ForecastStockInsight {
    const onHand = Number(item.onHand.toString());
    const reservedQuantity = Number(item.reservedQuantity.toString());
    const reorderLevel = Number(item.reorderLevel.toString());
    const averageUnitCost = Number(item.averageUnitCost.toString());
    const availableQuantity = Math.max(0, onHand - reservedQuantity);
    const averageDailyForecast = round3(mean(forecast));
    const coverDays =
      averageDailyForecast > 0
        ? round3(availableQuantity / averageDailyForecast)
        : null;
    const stockoutDay =
      coverDays === null
        ? null
        : addIsoDays(localIsoDay(now, timeZone), Math.floor(coverDays));
    const targetQuantity = averageDailyForecast * RESTOCK_TARGET_COVER_DAYS;
    const rawPurchase = Math.max(0, targetQuantity - availableQuantity);
    const suggestedPurchaseQuantity =
      item.baseUnit === 'EACH' ? Math.ceil(rawPurchase) : round3(rawPurchase);

    return {
      baseUnit: item.baseUnit,
      availableQuantity: round3(availableQuantity),
      reorderLevel: round3(reorderLevel),
      averageDailyForecast,
      coverDays,
      stockoutDay,
      suggestedPurchaseQuantity,
      estimatedCost: Math.round(suggestedPurchaseQuantity * averageUnitCost * 100) / 100,
      targetCoverDays: RESTOCK_TARGET_COVER_DAYS,
    };
  }
}
