import { Injectable } from '@nestjs/common';
import { AnalyticsService, type AnalyticsRange } from './analytics.service.js';
import { toDailySeries } from './forecast-baseline.js';
import {
  callForecastService,
  type ForecastEvaluation,
} from './forecast-client.js';

const DAY_MS = 24 * 60 * 60 * 1000;
export const SALES_FORECAST_HISTORY_DAYS = 120;
export const SALES_FORECAST_DEFAULT_LIMIT = 3;
export const SALES_FORECAST_MAX_LIMIT = 5;
/** Menu dengan riwayat lebih pendek dari ini dilewati, bukan dipaksa diprediksi. */
export const SALES_FORECAST_MIN_ACTIVE_DAYS = 14;
const RECENT_WINDOW_DAYS = 28;

export type SalesForecastMenu = {
  menuCode: string;
  productName: string;
  activeDays: number;
  unitsLast28Days: number;
  averageDailyUnits: number;
  forecastTotalUnits: number;
  historyDays: number;
  /** Unit aktual per hari pada rentang riwayat, sudah padat (hari tanpa penjualan = 0). */
  history: { days: string[]; units: number[] };
  evaluation: ForecastEvaluation;
  forecast: {
    days: string[];
    units: number[];
    movingAverage7: number[];
    movingAverage28: number[];
  };
};

export type SkippedMenu = {
  menuCode: string;
  productName: string;
  activeDays: number;
  reason: string;
};

export type SalesForecastResponse = {
  range: AnalyticsRange;
  historyDays: number;
  limit: number;
  menus: SalesForecastMenu[];
  skipped: SkippedMenu[];
};

const round3 = (value: number) => Math.round(value * 1000) / 1000;
const round2 = (value: number) => Math.round(value * 100) / 100;
const toIsoDay = (date: Date) => date.toISOString().slice(0, 10);

@Injectable()
export class SalesForecastService {
  constructor(private readonly analytics: AnalyticsService) {}

  /**
   * Prediksi unit menu per hari. Memakai layanan Python yang sama dengan
   * forecast bahan, tetapi deretnya unit menu dari `analytics.fact_sale_line`.
   */
  async evaluateTopMenus(
    outletId: string,
    limit: number = SALES_FORECAST_DEFAULT_LIMIT,
    now: Date = new Date(),
  ): Promise<SalesForecastResponse> {
    const range: AnalyticsRange = {
      from: toIsoDay(
        new Date(now.getTime() - (SALES_FORECAST_HISTORY_DAYS - 1) * DAY_MS),
      ),
      to: toIsoDay(now),
    };
    const rows = await this.analytics.getMenuDailySeries(outletId, range);

    type Series = {
      menuCode: string;
      productName: string;
      unitsByDay: Map<string, number>;
      activeDays: number;
      unitsLast28Days: number;
    };
    const byMenu = new Map<string, Series>();
    for (const row of rows) {
      const existing = byMenu.get(row.menuCode) ?? {
        menuCode: row.menuCode,
        productName: row.productName ?? row.menuCode,
        unitsByDay: new Map<string, number>(),
        activeDays: 0,
        unitsLast28Days: 0,
      };
      existing.productName = row.productName ?? existing.productName;
      existing.unitsByDay.set(row.day, row.units);
      existing.activeDays += 1;
      byMenu.set(row.menuCode, existing);
    }

    const recentCutoff = toIsoDay(
      new Date(now.getTime() - (RECENT_WINDOW_DAYS - 1) * DAY_MS),
    );
    const series = [...byMenu.values()]
      .map((entry) => ({
        ...entry,
        unitsLast28Days: [...entry.unitsByDay.entries()]
          .filter(([day]) => day >= recentCutoff)
          .reduce((sum, [, units]) => sum + units, 0),
      }))
      .sort(
        (a, b) =>
          b.unitsLast28Days - a.unitsLast28Days || b.activeDays - a.activeDays,
      );

    const eligible = series.filter(
      (entry) => entry.activeDays >= SALES_FORECAST_MIN_ACTIVE_DAYS,
    );
    const skipped: SkippedMenu[] = series
      .filter((entry) => entry.activeDays < SALES_FORECAST_MIN_ACTIVE_DAYS)
      .map((entry) => ({
        menuCode: entry.menuCode,
        productName: entry.productName,
        activeDays: entry.activeDays,
        reason: `Riwayat menu kurang dari ${SALES_FORECAST_MIN_ACTIVE_DAYS} hari penjualan.`,
      }));

    const menus: SalesForecastMenu[] = [];
    for (const entry of eligible.slice(0, limit)) {
      const days: string[] = [];
      const cursor = new Date(`${range.from}T00:00:00Z`);
      const end = new Date(`${range.to}T00:00:00Z`);
      while (cursor <= end) {
        days.push(toIsoDay(cursor));
        cursor.setUTCDate(cursor.getUTCDate() + 1);
      }
      const quantities = toDailySeries(
        [...entry.unitsByDay.entries()].map(([day, quantity]) => ({
          day,
          quantity,
        })),
        range.from,
        range.to,
      );
      const result = await callForecastService({ days, quantities });
      const units = result.forecast.randomForest;
      menus.push({
        menuCode: entry.menuCode,
        productName: entry.productName,
        activeDays: entry.activeDays,
        unitsLast28Days: round2(entry.unitsLast28Days),
        averageDailyUnits: round3(
          units.length === 0
            ? 0
            : units.reduce((sum, value) => sum + value, 0) / units.length,
        ),
        forecastTotalUnits: round2(
          units.reduce((sum, value) => sum + value, 0),
        ),
        historyDays: days.length,
        history: { days, units: quantities },
        evaluation: {
          randomForest: result.randomForest,
          movingAverage7: result.movingAverage7,
          movingAverage28: result.movingAverage28,
          horizonDays: result.horizonDays,
          folds: result.folds,
        },
        forecast: {
          days: result.forecast.days,
          units,
          movingAverage7: result.forecast.movingAverage7,
          movingAverage28: result.forecast.movingAverage28,
        },
      });
    }

    return {
      range,
      historyDays: SALES_FORECAST_HISTORY_DAYS,
      limit,
      menus,
      skipped,
    };
  }
}
