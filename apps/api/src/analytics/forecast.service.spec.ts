import { jest } from '@jest/globals';
import { BadRequestException, ServiceUnavailableException } from '@nestjs/common';
import type { AnalyticsService } from './analytics.service.js';
import { ForecastService } from './forecast.service.js';

const OUTLET_ID = '11111111-1111-4111-8111-111111111111';
const ITEM_ID = '22222222-2222-4222-8222-222222222222';
const NOW = new Date('2026-10-25T08:00:00Z');

const EVALUATION = {
  randomForest: { mae: 1, rmse: 2, mape: 3, mapeSkippedDays: 0, forecastedDays: 42 },
  movingAverage7: { mae: 1, rmse: 2, mape: 3, mapeSkippedDays: 0, forecastedDays: 42 },
  movingAverage28: { mae: 1, rmse: 2, mape: 3, mapeSkippedDays: 0, forecastedDays: 42 },
  horizonDays: 14,
  folds: 3,
  forecast: {
    horizonDays: 14,
    days: Array.from({ length: 14 }, (_, index) => `2026-10-${String(26 + index).padStart(2, '0')}`),
    randomForest: Array(14).fill(4),
    movingAverage7: Array(14).fill(4),
    movingAverage28: Array(14).fill(4),
  },
};

function makeRows(count: number, endDay = 25) {
  return Array.from({ length: count }, (_, index) => ({
    day: new Date(Date.UTC(2026, 9, endDay - index)).toISOString().slice(0, 10),
    quantity: index + 1,
  })).reverse();
}

function setup(rows: { day: string; quantity: number }[] = makeRows(14)) {
  const getConsumptionSeries = jest.fn<(...args: unknown[]) => Promise<unknown[]>>();
  getConsumptionSeries.mockResolvedValue(rows);
  const analytics = { getConsumptionSeries } as unknown as AnalyticsService;
  return { service: new ForecastService(analytics), getConsumptionSeries };
}

function mockFetch(status: number, body: unknown) {
  const fetchMock = jest.fn<(...args: unknown[]) => Promise<Response>>();
  fetchMock.mockResolvedValue(
    new Response(JSON.stringify(body), {
      status,
      headers: { 'Content-Type': 'application/json' },
    }),
  );
  globalThis.fetch = fetchMock as unknown as typeof fetch;
  return fetchMock;
}

describe('ForecastService', () => {
  const originalFetch = globalThis.fetch;
  afterEach(() => {
    globalThis.fetch = originalFetch;
  });

  it('requests a 120-day history ending today for the given item', async () => {
    const { service, getConsumptionSeries } = setup();
    mockFetch(200, EVALUATION);

    await service.evaluateItem(OUTLET_ID, ITEM_ID, NOW);

    expect(getConsumptionSeries).toHaveBeenCalledWith(OUTLET_ID, ITEM_ID, {
      from: '2026-06-28',
      to: '2026-10-25',
    });
  });

  it('sends a dense daily series with zeros for days without consumption', async () => {
    const { service } = setup([
      ...makeRows(12, 22),
      { day: '2026-10-23', quantity: 5 },
      { day: '2026-10-25', quantity: 2 },
    ]);
    const fetchMock = mockFetch(200, EVALUATION);

    const result = await service.evaluateItem(OUTLET_ID, ITEM_ID, NOW);

    const [, init] = fetchMock.mock.calls[0] as [string, RequestInit];
    const sent = JSON.parse(String(init.body)) as {
      days: string[];
      quantities: number[];
    };
    expect(sent.days).toHaveLength(120);
    expect(sent.quantities).toHaveLength(120);
    expect(sent.days[0]).toBe('2026-06-28');
    expect(sent.days[119]).toBe('2026-10-25');
    expect(sent.quantities.slice(-3)).toEqual([5, 0, 2]);
    expect(result.historyDays).toBe(120);
    expect(result.evaluation).toEqual({
      randomForest: EVALUATION.randomForest,
      movingAverage7: EVALUATION.movingAverage7,
      movingAverage28: EVALUATION.movingAverage28,
      horizonDays: EVALUATION.horizonDays,
      folds: EVALUATION.folds,
    });
    expect(result.forecast).toEqual(EVALUATION.forecast);
    expect(result.forecast.days).toHaveLength(14);
  });

  it('rejects items with fewer than 14 observed consumption days', async () => {
    const { service, getConsumptionSeries } = setup([
      { day: '2026-10-25', quantity: 2 },
    ]);
    const fetchMock = mockFetch(200, EVALUATION);

    await expect(service.evaluateItem(OUTLET_ID, ITEM_ID, NOW)).rejects.toThrow(
      BadRequestException,
    );
    expect(fetchMock).not.toHaveBeenCalled();
    expect(getConsumptionSeries).toHaveBeenCalledTimes(1);
  });

  it('maps a 400 from the Python service to BadRequestException', async () => {
    const { service } = setup();
    mockFetch(400, { error: 'Data kurang' });

    await expect(service.evaluateItem(OUTLET_ID, ITEM_ID, NOW)).rejects.toThrow(
      BadRequestException,
    );
  });

  it('maps an unreachable Python service to ServiceUnavailableException', async () => {
    const { service } = setup(makeRows(14));
    globalThis.fetch = jest
      .fn<(...args: unknown[]) => Promise<Response>>()
      .mockRejectedValue(new Error('ECONNREFUSED')) as unknown as typeof fetch;

    await expect(service.evaluateItem(OUTLET_ID, ITEM_ID, NOW)).rejects.toThrow(
      ServiceUnavailableException,
    );
  });
});
