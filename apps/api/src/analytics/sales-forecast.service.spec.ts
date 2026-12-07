import { jest } from '@jest/globals';
import type { PrismaService } from '../prisma/prisma.service.js';
import type { AnalyticsService } from './analytics.service.js';
import { SalesForecastService } from './sales-forecast.service.js';

const OUTLET_ID = '11111111-1111-4111-8111-111111111111';
const NOW = new Date('2026-10-25T08:00:00Z');

const EVALUATION = {
  randomForest: {
    mae: 1,
    rmse: 2,
    mape: 3,
    r2: 0.5,
    mapeSkippedDays: 0,
    forecastedDays: 42,
  },
  movingAverage7: {
    mae: 1,
    rmse: 2,
    mape: 3,
    r2: 0.4,
    mapeSkippedDays: 0,
    forecastedDays: 42,
  },
  movingAverage28: {
    mae: 1,
    rmse: 2,
    mape: 3,
    r2: 0.3,
    mapeSkippedDays: 0,
    forecastedDays: 42,
  },
  horizonDays: 14,
  folds: 3,
  forecast: {
    horizonDays: 14,
    days: Array.from(
      { length: 14 },
      (_, index) => `2026-10-${String(26 + index).padStart(2, '0')}`,
    ),
    randomForest: Array(14).fill(3),
    movingAverage7: Array(14).fill(2),
    movingAverage28: Array(14).fill(1),
  },
};

const day = (offset: number) =>
  new Date(NOW.getTime() - offset * 24 * 60 * 60 * 1000)
    .toISOString()
    .slice(0, 10);

function rowsFor(
  menuCode: string,
  productName: string,
  days: number,
  units: number,
) {
  return Array.from({ length: days }, (_, index) => ({
    day: day(index),
    menuCode,
    productName,
    units,
  }));
}

function setup(rows: ReturnType<typeof rowsFor>) {
  const getMenuDailySeries =
    jest.fn<(...args: unknown[]) => Promise<unknown[]>>();
  getMenuDailySeries.mockResolvedValue(rows);
  const findUnique = jest.fn<(...args: unknown[]) => Promise<unknown>>();
  findUnique.mockResolvedValue({ timezone: 'Asia/Jakarta' });
  const analytics = { getMenuDailySeries } as unknown as AnalyticsService;
  const prisma = { outlet: { findUnique } } as unknown as PrismaService;
  return {
    service: new SalesForecastService(analytics, prisma),
    getMenuDailySeries,
  };
}

function mockFetch() {
  const fetchMock = jest.fn<(...args: unknown[]) => Promise<Response>>();
  // Satu body Response hanya bisa dibaca sekali, dan service memanggil ML
  // sekali per menu. Buat respons baru untuk setiap panggilan.
  fetchMock.mockImplementation(
    async () =>
      new Response(JSON.stringify(EVALUATION), {
        status: 200,
        headers: { 'Content-Type': 'application/json' },
      }),
  );
  globalThis.fetch = fetchMock as unknown as typeof fetch;
  return fetchMock;
}

describe('SalesForecastService', () => {
  const originalFetch = globalThis.fetch;
  afterEach(() => {
    globalThis.fetch = originalFetch;
  });

  it('forecasts the best-selling menus and keeps the rest as skipped', async () => {
    const { service, getMenuDailySeries } = setup([
      ...rowsFor('LATTE', 'Latte', 31, 5),
      ...rowsFor('TEA', 'Teh', 31, 2),
      ...rowsFor('NEW', 'Menu Baru', 3, 9),
    ]);
    const fetchMock = mockFetch();

    const result = await service.evaluateTopMenus(OUTLET_ID, 2, NOW);

    expect(getMenuDailySeries).toHaveBeenCalledWith(OUTLET_ID, {
      from: '2026-06-27',
      to: '2026-10-24',
    });
    expect(result.historyDays).toBe(120);
    expect(result.menus.map((menu) => menu.menuCode)).toEqual(['LATTE', 'TEA']);
    expect(result.menus[0]).toMatchObject({
      productName: 'Latte',
      activeDays: 31,
      unitsLast28Days: 140,
      forecastTotalUnits: 42,
      averageDailyUnits: 3,
    });
    expect(result.menus[0].forecast.units).toHaveLength(14);
    expect(result.menus[0].history.days).toHaveLength(120);
    expect(result.menus[0].history.units).toHaveLength(120);
    expect(result.menus[0].history.units.slice(-30)).toEqual(Array(30).fill(5));
    expect(result.menus[0].history.units[0]).toBe(0);
    expect(result.skipped).toEqual([
      expect.objectContaining({ menuCode: 'NEW', activeDays: 3 }),
    ]);
    expect(fetchMock).toHaveBeenCalledTimes(2);

    const [, init] = fetchMock.mock.calls[0] as [string, RequestInit];
    const sent = JSON.parse(String(init.body)) as { days: string[] };
    expect(sent.days).toHaveLength(120);
  });

  it("keeps today's partial sales out of the 28-day ranking", async () => {
    const { service } = setup([
      ...rowsFor('LATTE', 'Latte', 31, 5),
      { day: day(0), menuCode: 'LATTE', productName: 'Latte', units: 1000 },
    ]);
    mockFetch();

    const result = await service.evaluateTopMenus(OUTLET_ID, 1, NOW);

    expect(result.menus[0].unitsLast28Days).toBe(140);
    const days = result.menus[0].history.days;
    expect(days[days.length - 1]).toBe('2026-10-24');
  });

  it('returns no menus when every menu has too little history', async () => {
    const { service } = setup(rowsFor('NEW', 'Menu Baru', 5, 1));
    const fetchMock = mockFetch();

    const result = await service.evaluateTopMenus(OUTLET_ID, 3, NOW);

    expect(result.menus).toEqual([]);
    expect(result.skipped).toHaveLength(1);
    expect(fetchMock).not.toHaveBeenCalled();
  });
});
