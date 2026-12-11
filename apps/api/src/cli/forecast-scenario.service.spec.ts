import {
  buildForecastScenario,
  SCENARIO_INGREDIENTS,
  SCENARIO_MENUS,
  SCENARIO_SEED_DAYS,
} from './forecast-scenario.service.js';
import { ForecastSeedError } from './forecast-test-seed.service.js';
import {
  forecastScenarioHelp,
  parseScenarioArgs,
} from './forecast-scenario-seed.js';

const outletId = '94db91c1-3478-4b8b-a32f-46ba0f3cd426';
const endDay = '2026-10-26';

const jakartaDay = (date: Date) =>
  new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Jakarta',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(date);

describe('forecast scenario fixture', () => {
  const scenario = buildForecastScenario(outletId, endDay);

  it('creates a deterministic inclusive 120-day window', () => {
    const repeat = buildForecastScenario(outletId, endDay);
    expect(repeat).toEqual(scenario);
    expect(scenario.days).toHaveLength(SCENARIO_SEED_DAYS);
    expect(scenario.startDay).toBe('2026-06-29');
    expect(scenario.days[0].day).toBe(scenario.startDay);
    expect(scenario.days.at(-1)?.day).toBe(endDay);
    expect(new Set(scenario.days.map((day) => day.day)).size).toBe(
      SCENARIO_SEED_DAYS,
    );
  });

  it.each(['2026-02-30', '26-10-2026', ''])(
    'rejects invalid end day %s',
    (day) => {
      expect(() => buildForecastScenario(outletId, day)).toThrow(
        ForecastSeedError,
      );
    },
  );

  it('sells every demo menu with realistic, uneven popularity', () => {
    const units = new Map<string, number>();
    for (const day of scenario.days) {
      for (const order of day.orders) {
        for (const line of order.lines) {
          units.set(
            line.menuKey,
            (units.get(line.menuKey) ?? 0) + line.quantity,
          );
        }
      }
    }
    expect([...units.keys()].sort()).toEqual(
      SCENARIO_MENUS.map((menu) => menu.key).sort(),
    );
    expect(units.get('latte')!).toBeGreaterThan(units.get('espresso')!);
    expect(new Set(units.values()).size).toBeGreaterThan(1);
    expect(scenario.totals.units).toBe(
      [...units.values()].reduce((sum, value) => sum + value, 0),
    );
  });

  it('follows weekday demand with Saturday as the busiest day', () => {
    const totals = Array.from({ length: 7 }, () => ({ orders: 0, days: 0 }));
    for (const day of scenario.days) {
      totals[day.weekday].orders += day.orders.length;
      totals[day.weekday].days += 1;
    }
    const average = (weekday: number) =>
      totals[weekday].orders / totals[weekday].days;
    expect(average(6)).toBeGreaterThan(average(1));
    expect(average(6)).toBeGreaterThan(average(2));
    expect(average(0)).toBeLessThan(average(5));
    // Outlet tutup setiap Senin, dan hanya Senin. Hari tutup yang tetap ini
    // bisa dipelajari model; tutup acak akan merusak evaluasi.
    const closedDays = scenario.days.filter((day) => day.closed);
    expect(closedDays.length).toBeGreaterThan(0);
    expect(closedDays.every((day) => day.weekday === 1)).toBe(true);
    expect(scenario.days.filter((day) => !day.closed).length).toBeGreaterThan(
      SCENARIO_SEED_DAYS * 0.83,
    );
    expect(scenario.totals.orders).toBeGreaterThan(1500);
    expect(scenario.totals.orders).toBeLessThan(3500);
  });

  it('keeps order amounts consistent with their menu lines', () => {
    for (const day of scenario.days) {
      for (const order of day.orders) {
        const subtotal = order.lines.reduce((sum, line) => sum + line.total, 0);
        expect(order.subtotal).toBe(subtotal);
        expect(order.total).toBe(subtotal);
        expect(order.hour).toBeGreaterThanOrEqual(8);
        expect(order.hour).toBeLessThanOrEqual(20);
        expect(jakartaDay(order.occurredAt)).toBe(day.day);
        expect(new Set(order.lines.map((line) => line.menuKey)).size).toBe(
          order.lines.length,
        );
        for (const line of order.lines) {
          const menu = scenario.menus.find(
            (item) => item.key === line.menuKey,
          )!;
          expect(line.unitPrice).toBe(menu.price);
          expect(line.total).toBe(menu.price * line.quantity);
          expect(line.hpp).toBe(menu.hpp * line.quantity);
          expect(line.components).toHaveLength(menu.recipe.length);
        }
      }
    }
  });

  it('derives ingredient consumption from recipes instead of a fixed amount', () => {
    const expected = new Map<string, number>();
    for (const day of scenario.days) {
      for (const order of day.orders) {
        for (const line of order.lines) {
          const menu = scenario.menus.find(
            (item) => item.key === line.menuKey,
          )!;
          for (const recipeLine of menu.recipe) {
            expected.set(
              recipeLine.ingredientKey,
              (expected.get(recipeLine.ingredientKey) ?? 0) +
                recipeLine.quantity * line.quantity,
            );
          }
          for (const component of line.components) {
            expect(component.quantityPerMenu).toBeGreaterThan(0);
            expect(component.totalQuantity).toBe(
              Math.round(component.quantityPerMenu * line.quantity * 1000) /
                1000,
            );
          }
        }
      }
    }
    expect(scenario.ingredients).toHaveLength(SCENARIO_INGREDIENTS.length);
    for (const ingredient of scenario.ingredients) {
      expect(ingredient.totalUsage).toBeCloseTo(
        expected.get(ingredient.key) ?? 0,
        3,
      );
      expect(ingredient.onHand).toBeCloseTo(
        ingredient.openingQuantity - ingredient.totalUsage,
        3,
      );
      expect(ingredient.onHand).toBeGreaterThan(0);
      expect(ingredient.reorderLevel).toBeGreaterThan(0);
    }
    // Daily consumption must vary, otherwise the forecast demo looks flat.
    const beans = scenario.ingredients.find((item) => item.key === 'beans')!;
    expect(beans.totalUsage).toBeGreaterThan(0);
    const dailyBeans = new Set<number>();
    for (const day of scenario.days) {
      let grams = 0;
      for (const order of day.orders) {
        for (const line of order.lines) {
          for (const component of line.components) {
            if (component.ingredientKey === 'beans') {
              grams += component.totalQuantity;
            }
          }
        }
      }
      dailyBeans.add(Math.round(grams * 1000) / 1000);
    }
    expect(dailyBeans.size).toBeGreaterThan(20);
  });

  it('computes menu HPP from recipe costs', () => {
    for (const menu of scenario.menus) {
      const expected = Math.round(
        menu.recipe.reduce(
          (sum, line) => sum + line.quantity * line.unitCost,
          0,
        ),
      );
      expect(menu.hpp).toBe(expected);
      expect(menu.price).toBeGreaterThan(menu.hpp);
      expect(menu.hpp).toBeGreaterThan(0);
    }
  });

  it('uses unique ids for every inserted row', () => {
    const orderIds = new Set<string>();
    const lineIds = new Set<string>();
    const componentIds = new Set<string>();
    for (const day of scenario.days) {
      for (const order of day.orders) {
        orderIds.add(order.id);
        for (const line of order.lines) {
          lineIds.add(line.id);
          for (const component of line.components) {
            componentIds.add(component.id);
          }
        }
      }
    }
    expect(orderIds.size).toBe(scenario.totals.orders);
    expect(lineIds.size).toBe(scenario.totals.lines);
    expect(componentIds.size).toBe(scenario.totals.components);
    expect(new Set(scenario.ingredients.map((item) => item.id)).size).toBe(
      scenario.ingredients.length,
    );
    expect(new Set(scenario.menus.map((item) => item.id)).size).toBe(
      scenario.menus.length,
    );
  });
});

describe('forecast scenario CLI arguments', () => {
  const outlet = '94db91c1-3478-4b8b-a32f-46ba0f3cd426';

  it('parses the documented arguments', () => {
    expect(
      parseScenarioArgs([
        '--outlet',
        outlet,
        '--user',
        ' Owner@Test.example ',
        '--confirm-database',
        'hallo_staging',
        '--through-day',
        '2026-10-26',
      ]),
    ).toEqual({
      help: false,
      outletId: outlet,
      email: 'owner@test.example',
      confirmation: 'hallo_staging',
      throughDay: '2026-10-26',
    });
  });

  it('supports --help without database arguments', () => {
    expect(parseScenarioArgs(['--help'])).toEqual({ help: true });
    expect(forecastScenarioHelp()).toContain('forecast-scenario-seed.js');
  });

  it('rejects missing, duplicated, or malformed arguments', () => {
    expect(() => parseScenarioArgs(['--outlet', outlet])).toThrow('Wajib');
    expect(() =>
      parseScenarioArgs([
        '--outlet',
        outlet,
        '--outlet',
        outlet,
        '--user',
        'owner@test.example',
        '--confirm-database',
        'hallo_staging',
      ]),
    ).toThrow('tidak boleh diulang');
    expect(() =>
      parseScenarioArgs([
        '--outlet',
        'bukan-uuid',
        '--user',
        'owner@test.example',
        '--confirm-database',
        'hallo_staging',
      ]),
    ).toThrow('UUID');
    expect(() =>
      parseScenarioArgs([
        '--outlet',
        outlet,
        '--user',
        'owner@test.example',
        '--confirm-database',
      ]),
    ).toThrow('Argumen tidak valid');
  });
});
