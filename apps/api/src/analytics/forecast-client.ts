import {
  BadRequestException,
  ServiceUnavailableException,
} from '@nestjs/common';

export const FORECAST_TIMEOUT_MS = 15_000;

export type ForecastMetrics = {
  mae: number;
  rmse: number;
  mape: number | null;
  /** Koefisien determinasi `1 − SS_res/SS_tot`; `null` bila seluruh aktual sama. */
  r2: number | null;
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

export type ForecastEvaluation = {
  randomForest: ForecastMetrics;
  movingAverage7: ForecastMetrics;
  movingAverage28: ForecastMetrics;
  horizonDays: number;
  folds: number;
};

export type ForecastServiceResult = ForecastEvaluation & {
  forecast: ForecastFuture;
};

/**
 * Satu-satunya jalur panggilan ke layanan Python. Dipakai oleh forecast bahan
 * dan forecast penjualan menu supaya pemetaan error tetap sama.
 */
export async function callForecastService(body: {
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
      (payload as { error?: string } | null)?.error ??
        'Permintaan prediksi tidak valid.',
    );
  }
  if (
    !response.ok ||
    !payload ||
    !('randomForest' in payload) ||
    !('forecast' in payload)
  ) {
    throw new ServiceUnavailableException(
      'Layanan prediksi gagal memproses data.',
    );
  }
  return payload as ForecastServiceResult;
}
