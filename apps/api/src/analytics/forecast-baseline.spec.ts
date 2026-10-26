import { describe, expect, it } from '@jest/globals';
import {
  evaluateMovingAverage,
  movingAverageForecast,
  toDailySeries,
} from './forecast-baseline.js';

describe('toDailySeries', () => {
  it('fills days without rows with zero and sums duplicate days', () => {
    const series = toDailySeries(
      [
        { day: '2026-10-01', quantity: 5 },
        { day: '2026-10-01', quantity: 2 },
        { day: '2026-10-03', quantity: 4 },
      ],
      '2026-10-01',
      '2026-10-04',
    );
    expect(series).toEqual([7, 0, 4, 0]);
  });

  it('returns an empty series when the range is inverted', () => {
    expect(toDailySeries([], '2026-10-05', '2026-10-01')).toEqual([]);
  });
});

describe('movingAverageForecast', () => {
  it('averages the last `window` values', () => {
    expect(movingAverageForecast([1, 2, 3, 4, 5], 2)).toBe(4.5);
  });

  it('uses the whole history when it is shorter than the window', () => {
    expect(movingAverageForecast([2, 4], 7)).toBe(3);
  });

  it('returns null for empty history', () => {
    expect(movingAverageForecast([], 7)).toBeNull();
  });

  it('rejects an invalid window', () => {
    expect(() => movingAverageForecast([1], 0)).toThrow();
    expect(() => movingAverageForecast([1], 1.5)).toThrow();
  });
});

describe('evaluateMovingAverage', () => {
  it('computes MAE and MAPE walk-forward without using the day being predicted', () => {
    // window=2. Forecasts: t=2 -> (10+20)/2=15 vs 30 (err 15); t=3 -> (20+30)/2=25 vs 20 (err 5).
    const result = evaluateMovingAverage([10, 20, 30, 20], 2);
    expect(result.forecastedDays).toBe(2);
    expect(result.mae).toBe(10);
    // MAPE: 15/30=50%, 5/20=25% -> mean 37.5%
    expect(result.mape).toBeCloseTo(37.5, 10);
    expect(result.mapeSkippedDays).toBe(0);
  });

  it('skips zero-usage days in MAPE but keeps them in MAE', () => {
    // window=1. t=1 -> forecast 5 vs actual 0 (err 5, skipped for MAPE); t=2 -> forecast 0 vs actual 10 (err 10, MAPE 100%).
    const result = evaluateMovingAverage([5, 0, 10], 1);
    expect(result.forecastedDays).toBe(2);
    expect(result.mae).toBe(7.5);
    expect(result.mape).toBe(100);
    expect(result.mapeSkippedDays).toBe(1);
  });

  it('returns null MAPE when every actual is zero', () => {
    const result = evaluateMovingAverage([0, 0, 0], 1);
    expect(result.mape).toBeNull();
    expect(result.mae).toBe(0);
  });

  it('forecasts nothing when the series is not longer than the window', () => {
    expect(evaluateMovingAverage([1, 2], 2)).toEqual({
      forecastedDays: 0,
      mae: 0,
      mape: null,
      mapeSkippedDays: 0,
    });
  });
});
