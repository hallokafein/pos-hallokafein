import { jest } from '@jest/globals';
import {
  BadRequestException,
  NotFoundException,
  ServiceUnavailableException,
} from '@nestjs/common';
import type { AnalyticsService } from './analytics.service.js';
import { ForecastService } from './forecast.service.js';
import type { PrismaService } from '../prisma/prisma.service.js';

const OUTLET_ID = '11111111-1111-4111-8111-111111111111';
const ITEM_ID = '22222222-2222-4222-8222-222222222222';
const NOW = new Date('2026-10-25T08:00:00Z');

const EVALUATION = {
  randomForest: { mae: 1, rmse: 2, mape: 3, r2: 0.5, mapeSkippedDays: 0, forecastedDays: 42 },
  movingAverage7: { mae: 1, rmse: 2, mape: 3, r2: 0.5, mapeSkippedDays: 0, forecastedDays: 42 },
  movingAverage28: { mae: 1, rmse: 2, mape: 3, r2: 0.5, mapeSkippedDays: 0, forecastedDays: 42 },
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

const ITEM = {
  baseUnit: 'GRAM',
  onHand: { toString: () => '40' },
  reservedQuantity: { toString: () => '0' },
  reorderLevel: { toString: () => '10' },
  averageUnitCost: { toString: () => '1000' },
};

function makeRows(count: number, endDay = 25, quantity = (index: number) => index + 1) {
  return Array.from({ length: count }, (_, index) => ({
    day: new Date(Date.UTC(2026, 9, endDay - index)).toISOString().slice(0, 10),
    quantity: quantity(index),
  })).reverse();
}

function setup(rows: { day: string; quantity: number }[] = makeRows(14), item: unknown = ITEM) {
  const getConsumptionSeries = jest.fn<(...args: unknown[]) => Promise<unknown[]>>();
  getConsumptionSeries.mockResolvedValue(rows);
  const findFirst = jest.fn<(...args: unknown[]) => Promise<unknown>>();
  findFirst.mockResolvedValue(item);
  const findUnique = jest.fn<(...args: unknown[]) => Promise<unknown>>();
  findUnique.mockResolvedValue({ timezone: 'Asia/Jakarta' });
  const analytics = { getConsumptionSeries } as unknown as AnalyticsService;
  const prisma = {
    inventoryItem: { findFirst },
    outlet: { findUnique },
  } as unknown as PrismaService;
  return {
    service: new ForecastService(analytics, prisma),
    getConsumptionSeries,
    findFirst,
    findUnique,
  };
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

  it('requests a 120-day history ending yesterday, the last complete local day', async () => {
    const { service, getConsumptionSeries } = setup();
    mockFetch(200, EVALUATION);

    await service.evaluateItem(OUTLET_ID, ITEM_ID, NOW);

    expect(getConsumptionSeries).toHaveBeenCalledWith(OUTLET_ID, ITEM_ID, {
      from: '2026-06-27',
      to: '2026-10-24',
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
    expect(sent.days[0]).toBe('2026-06-27');
    expect(sent.days[119]).toBe('2026-10-24');
    expect(sent.quantities.slice(-3)).toEqual([1, 5, 0]);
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

  it('returns the actual series so the app can draw history against the forecast', async () => {
    const { service } = setup(makeRows(14));
    mockFetch(200, EVALUATION);

    const result = await service.evaluateItem(OUTLET_ID, ITEM_ID, NOW);

    expect(result.history.days).toHaveLength(120);
    expect(result.history.quantities).toHaveLength(120);
    expect(result.history.unit).toBe('GRAM');
    expect(result.history.days[119]).toBe('2026-10-24');
    expect(result.history.quantities[119]).toBe(2);
  });

  it("excludes today's incomplete usage from the history", async () => {
    const { service } = setup(
      makeRows(29, 25, (index) => (index === 0 ? 999 : 7)),
    );
    const fetchMock = mockFetch(200, EVALUATION);

    const result = await service.evaluateItem(OUTLET_ID, ITEM_ID, NOW);

    expect(result.history.days[119]).toBe('2026-10-24');
    expect(result.history.quantities[119]).toBe(7);
    const [, init] = fetchMock.mock.calls[0] as [string, RequestInit];
    const sent = JSON.parse(String(init.body)) as { quantities: number[] };
    expect(sent.quantities[119]).toBe(7);
  });

  it('summarises the weekday pattern from the last 28 days', async () => {
    const { service } = setup(makeRows(29, 25, () => 7));
    mockFetch(200, EVALUATION);

    const result = await service.evaluateItem(OUTLET_ID, ITEM_ID, NOW);

    expect(result.insights.weekdayPattern).toHaveLength(7);
    expect(
      result.insights.weekdayPattern.reduce((sum, day) => sum + day.days, 0),
    ).toBe(28);
    for (const day of result.insights.weekdayPattern) {
      expect(day.average).toBe(7);
    }
    expect(result.insights.peakWeekday).toBe('Senin');
    expect(result.insights.quietWeekday).toBe('Senin');
    expect(result.insights.anomalies).toEqual([]);
  });

  it('flags a day that spikes well above its trailing average', async () => {
    const { service } = setup(
      makeRows(30, 25, (index) => (index === 1 ? 21 : 7)),
    );
    mockFetch(200, EVALUATION);

    const result = await service.evaluateItem(OUTLET_ID, ITEM_ID, NOW);

    expect(result.insights.anomalies).toHaveLength(1);
    expect(result.insights.anomalies[0]).toMatchObject({
      day: '2026-10-24',
      actual: 21,
      expected: 7,
      direction: 'SPIKE',
    });
  });

  it('estimates stock cover and a purchase quantity from the forecast', async () => {
    const { service } = setup();
    mockFetch(200, EVALUATION);

    const result = await service.evaluateItem(OUTLET_ID, ITEM_ID, NOW);

    expect(result.insights.stock).toMatchObject({
      baseUnit: 'GRAM',
      availableQuantity: 40,
      averageDailyForecast: 4,
      coverDays: 10,
      stockoutDay: '2026-11-04',
      suggestedPurchaseQuantity: 80,
      estimatedCost: 80000,
      targetCoverDays: 30,
    });
    expect(result.insights.advisory).toContain('Bukan purchase order');
  });

  it('rejects items that do not belong to the outlet', async () => {
    const { service, findFirst } = setup(makeRows(14), null);
    mockFetch(200, EVALUATION);

    await expect(service.evaluateItem(OUTLET_ID, ITEM_ID, NOW)).rejects.toThrow(
      NotFoundException,
    );
    expect(findFirst).toHaveBeenCalledWith({
      where: { id: ITEM_ID, outletId: OUTLET_ID },
      select: {
        baseUnit: true,
        onHand: true,
        reservedQuantity: true,
        reorderLevel: true,
        averageUnitCost: true,
      },
    });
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
