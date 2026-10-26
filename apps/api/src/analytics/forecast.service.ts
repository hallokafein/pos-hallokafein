import {
  BadRequestException,
  Injectable,
  ServiceUnavailableException,
} from '@nestjs/common';
import { AnalyticsService, type AnalyticsRange } from './analytics.service.js';
import { toDailySeries } from './forecast-baseline.js';

const DAY_MS = 24 * 60 * 60 * 1000;
export const FORECAST_HISTORY_DAYS = 120;
const FORECAST_TIMEOUT_MS = 15_000;

const toIsoDay = (date: Date) => date.toISOString().slice(0, 10);

export type ForecastEvaluation = {
  randomForest: ForecastMetrics;
  movingAverage7: ForecastMetrics;
  movingAverage28: ForecastMetrics;
  horizonDays: number;
  folds: number;
};

export type ForecastMetrics = {
  mae: number;
  rmse: number;
  mape: number | null;
  mapeSkippedDays: number;
  forecastedDays: number;
};

export type ForecastFuture = {
  horizonDays: number;
  days: string[];
  randomForest: number[];
  movingAverage7: number[];
  movingAverage28: number[];
};

type ForecastServiceResult = ForecastEvaluation & {
  forecast: ForecastFuture;
};

export type ForecastResponse = {
  inventoryItemId: string;
  range: AnalyticsRange;
  historyDays: number;
  evaluation: ForecastEvaluation;
  forecast: ForecastFuture;
};

@Injectable()
export class ForecastService {
  constructor(private readonly analytics: AnalyticsService) {}

  async evaluateItem(
    outletId: string,
    inventoryItemId: string,
    now: Date = new Date(),
  ): Promise<ForecastResponse> {
    const range: AnalyticsRange = {
      from: toIsoDay(new Date(now.getTime() - (FORECAST_HISTORY_DAYS - 1) * DAY_MS)),
      to: toIsoDay(now),
    };
    const rows = await this.analytics.getConsumptionSeries(
      outletId,
      inventoryItemId,
      range,
    );
    const days: string[] = [];
    const cursor = new Date(`${range.from}T00:00:00Z`);
    const end = new Date(`${range.to}T00:00:00Z`);
    while (cursor <= end) {
      days.push(toIsoDay(cursor));
      cursor.setUTCDate(cursor.getUTCDate() + 1);
    }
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
    const result = await this.callForecastService({ days, quantities });
    return {
      inventoryItemId,
      range,
      historyDays: days.length,
      evaluation: {
        randomForest: result.randomForest,
        movingAverage7: result.movingAverage7,
        movingAverage28: result.movingAverage28,
        horizonDays: result.horizonDays,
        folds: result.folds,
      },
      forecast: result.forecast,
    };
  }

  private async callForecastService(body: {
    days: string[];
    quantities: number[];
  }): Promise<ForecastServiceResult> {
    const baseUrl = process.env.ML_FORECAST_URL ?? 'http://127.0.0.1:8001';
    let response: Response;
    try {
      response = await fetch(`${baseUrl}/evaluate`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(FORECAST_TIMEOUT_MS),
      });
    } catch {
      throw new ServiceUnavailableException(
        'Layanan prediksi tidak dapat dihubungi.',
      );
    }

    const payload = (await response.json().catch(() => null)) as
      | { error?: string }
      | ForecastServiceResult
      | null;
    if (response.status === 400) {
      throw new BadRequestException(
        (payload as { error?: string } | null)?.error ?? 'Permintaan prediksi tidak valid.',
      );
    }
    if (
      !response.ok ||
      !payload ||
      !('randomForest' in payload) ||
      !('forecast' in payload)
    ) {
      throw new ServiceUnavailableException('Layanan prediksi gagal memproses data.');
    }
    return payload as ForecastServiceResult;
  }
}
