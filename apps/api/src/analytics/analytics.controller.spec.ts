import { jest } from '@jest/globals';
import type { AuthenticatedRequest } from '../auth/auth.guard.js';
import { AnalyticsController } from './analytics.controller.js';
import type { AnalyticsService } from './analytics.service.js';
import type { ForecastService } from './forecast.service.js';
import type { RestockService } from './restock.service.js';
import type { SalesForecastService } from './sales-forecast.service.js';

const OUTLET_ID = '11111111-1111-4111-8111-111111111111';
const request = {
  identity: { outletId: OUTLET_ID },
} as unknown as AuthenticatedRequest;

function setup() {
  const analytics = {
    getSalesDaily: jest.fn<(...args: unknown[]) => Promise<unknown[]>>(),
    getMenuMonthly: jest.fn<(...args: unknown[]) => Promise<unknown[]>>(),
    getStockConsumption: jest.fn<(...args: unknown[]) => Promise<unknown[]>>(),
    getOutletTimeZone: jest.fn<(...args: unknown[]) => Promise<string>>(),
  };
  analytics.getSalesDaily.mockResolvedValue([{ day: '2026-10-03' }]);
  analytics.getMenuMonthly.mockResolvedValue([{ productId: 'p-1' }]);
  analytics.getStockConsumption.mockResolvedValue([{ day: '2026-10-05' }]);
  analytics.getOutletTimeZone.mockResolvedValue('Asia/Jakarta');
  const salesForecast = {
    evaluateTopMenus: jest.fn<(...args: unknown[]) => Promise<unknown>>(),
  };
  salesForecast.evaluateTopMenus.mockResolvedValue({ menus: [], skipped: [] });
  const restock = {
    getSuggestions: jest.fn<(...args: unknown[]) => Promise<unknown>>(),
    getItemUsage: jest.fn<(...args: unknown[]) => Promise<unknown>>(),
  };
  restock.getItemUsage.mockResolvedValue({ demandWindowDays: 28, items: [] });
  const controller = new AnalyticsController(
    analytics as unknown as AnalyticsService,
    restock as unknown as RestockService,
    {} as ForecastService,
    salesForecast as unknown as SalesForecastService,
  );
  return { controller, analytics, salesForecast, restock };
}

describe('AnalyticsController', () => {
  it('scopes sales-daily to the caller outlet and the requested range', async () => {
    const { controller, analytics } = setup();

    const result = await controller.salesDaily(request, {
      from: '2026-10-01',
      to: '2026-10-31',
    });

    expect(analytics.getSalesDaily).toHaveBeenCalledWith(OUTLET_ID, {
      from: '2026-10-01',
      to: '2026-10-31',
    });
    expect(analytics.getOutletTimeZone).toHaveBeenCalledWith(OUTLET_ID);
    expect(result).toEqual({
      range: { from: '2026-10-01', to: '2026-10-31' },
      rows: [{ day: '2026-10-03' }],
    });
  });

  it('defaults menu-monthly to a 30-day range when no dates are given', async () => {
    const { controller, analytics } = setup();

    const result = await controller.menuMonthly(request, {});

    const [outletId, range] = analytics.getMenuMonthly.mock.calls[0] as [
      string,
      { from: string; to: string },
    ];
    expect(outletId).toBe(OUTLET_ID);
    expect(range.to).toMatch(/^\d{4}-\d{2}-\d{2}$/);
    expect(range.from).toMatch(/^\d{4}-\d{2}-\d{2}$/);
    expect(result.range).toEqual(range);
    expect(result.rows).toEqual([{ productId: 'p-1' }]);
  });

  it('scopes stock-consumption to the caller outlet', async () => {
    const { controller, analytics } = setup();

    const result = await controller.stockConsumption(request, {
      from: '2026-10-05',
      to: '2026-10-05',
    });

    expect(analytics.getStockConsumption).toHaveBeenCalledWith(OUTLET_ID, {
      from: '2026-10-05',
      to: '2026-10-05',
    });
    expect(result.rows).toEqual([{ day: '2026-10-05' }]);
  });

  it('scopes item-usage to the caller outlet', async () => {
    const { controller, restock } = setup();

    const result = await controller.itemUsage(request);

    expect(restock.getItemUsage).toHaveBeenCalledWith(OUTLET_ID);
    expect(result).toEqual({ demandWindowDays: 28, items: [] });
  });

  it('scopes sales-forecast to the caller outlet and forwards the limit', async () => {
    const { controller, salesForecast } = setup();

    const result = await controller.salesForecastMenus(request, { limit: 2 });

    expect(salesForecast.evaluateTopMenus).toHaveBeenCalledWith(OUTLET_ID, 2);
    expect(result).toEqual({ menus: [], skipped: [] });
  });
});
