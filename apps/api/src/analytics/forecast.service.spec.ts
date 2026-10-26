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
};

function setup(rows: { day: string; quantity: number }[] = []) {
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
    expect(result.evaluation).toEqual(EVALUATION);
  });

  it('maps a 400 from the Python service to BadRequestException', async () => {
    const { service } = setup();
    mockFetch(400, { error: 'Data kurang' });

    await expect(service.evaluateItem(OUTLET_ID, ITEM_ID, NOW)).rejects.toThrow(
      BadRequestException,
    );
  });

  it('maps an unreachable Python service to ServiceUnavailableException', async () => {
    const { service } = setup();
    globalThis.fetch = jest
      .fn<(...args: unknown[]) => Promise<Response>>()
      .mockRejectedValue(new Error('ECONNREFUSED')) as unknown as typeof fetch;

    await expect(service.evaluateItem(OUTLET_ID, ITEM_ID, NOW)).rejects.toThrow(
      ServiceUnavailableException,
    );
  });
});
