import { createHash } from 'node:crypto';
import {
  assertIsoDay,
  deterministicSeedUuid,
  ForecastSeedError,
  localNoonUtc,
} from './forecast-test-seed.service.js';
import { round3 } from '../analytics/rounding.js';

export const SCENARIO_SEED_DAYS = 120;
export const SCENARIO_SEED_PREFIX = 'forecast-scenario-v1';

export type ScenarioUnit = 'GRAM' | 'MILLILITER' | 'EACH';
export type ScenarioIngredientType = 'FOOD' | 'PACKAGING';
export type ScenarioPaymentMethod = 'CASH' | 'QRIS';
export type ScenarioChannel = 'ONSITE' | 'PICKUP';

type IngredientDefinition = {
  key: string;
  code: string;
  name: string;
  category: string;
  type: ScenarioIngredientType;
  baseUnit: ScenarioUnit;
  unitCost: number;
};

type MenuDefinition = {
  key: string;
  code: string;
  name: string;
  category: string;
  price: number;
  /** Relative popularity used to distribute daily orders. */
  weight: number;
  recipe: { ingredientKey: string; quantity: number }[];
};

export const SCENARIO_INGREDIENTS: IngredientDefinition[] = [
  {
    key: 'beans',
    code: 'DEMO-SCN-BEANS',
    name: 'Biji Kopi House Blend',
    category: 'Coffee',
    type: 'FOOD',
    baseUnit: 'GRAM',
    unitCost: 180,
  },
  {
    key: 'milk',
    code: 'DEMO-SCN-MILK',
    name: 'Susu Segar',
    category: 'Dairy',
    type: 'FOOD',
    baseUnit: 'MILLILITER',
    unitCost: 20,
  },
  {
    key: 'sugar',
    code: 'DEMO-SCN-SUGAR',
    name: 'Gula Aren Cair',
    category: 'Sweetener',
    type: 'FOOD',
    baseUnit: 'MILLILITER',
    unitCost: 35,
  },
  {
    key: 'ice',
    code: 'DEMO-SCN-ICE',
    name: 'Es Batu',
    category: 'Others',
    type: 'FOOD',
    baseUnit: 'GRAM',
    unitCost: 1,
  },
  {
    key: 'matcha',
    code: 'DEMO-SCN-MATCHA',
    name: 'Matcha Powder',
    category: 'Non-Coffee',
    type: 'FOOD',
    baseUnit: 'GRAM',
    unitCost: 400,
  },
  {
    key: 'chocolate',
    code: 'DEMO-SCN-CHOCO',
    name: 'Cokelat Bubuk',
    category: 'Non-Coffee',
    type: 'FOOD',
    baseUnit: 'GRAM',
    unitCost: 75,
  },
  {
    key: 'cup',
    code: 'DEMO-SCN-CUP',
    name: 'Cup Kertas 12 oz',
    category: 'Packaging',
    type: 'PACKAGING',
    baseUnit: 'EACH',
    unitCost: 1300,
  },
  {
    key: 'lid',
    code: 'DEMO-SCN-LID',
    name: 'Tutup Cup',
    category: 'Packaging',
    type: 'PACKAGING',
    baseUnit: 'EACH',
    unitCost: 300,
  },
];

export const SCENARIO_MENUS: MenuDefinition[] = [
  {
    key: 'espresso',
    code: 'DEMO-ESP',
    name: 'Espresso',
    category: 'Coffee',
    price: 18000,
    weight: 0.9,
    recipe: [
      { ingredientKey: 'beans', quantity: 18 },
      { ingredientKey: 'cup', quantity: 1 },
      { ingredientKey: 'lid', quantity: 1 },
    ],
  },
  {
    key: 'americano',
    code: 'DEMO-AME',
    name: 'Americano',
    category: 'Coffee',
    price: 22000,
    weight: 1.4,
    recipe: [
      { ingredientKey: 'beans', quantity: 18 },
      { ingredientKey: 'cup', quantity: 1 },
      { ingredientKey: 'lid', quantity: 1 },
    ],
  },
  {
    key: 'latte',
    code: 'DEMO-LAT',
    name: 'Cafe Latte',
    category: 'Coffee',
    price: 28000,
    weight: 1.9,
    recipe: [
      { ingredientKey: 'beans', quantity: 18 },
      { ingredientKey: 'milk', quantity: 150 },
      { ingredientKey: 'cup', quantity: 1 },
      { ingredientKey: 'lid', quantity: 1 },
    ],
  },
  {
    key: 'cappuccino',
    code: 'DEMO-CAP',
    name: 'Cappuccino',
    category: 'Coffee',
    price: 28000,
    weight: 1.1,
    recipe: [
      { ingredientKey: 'beans', quantity: 18 },
      { ingredientKey: 'milk', quantity: 90 },
      { ingredientKey: 'cup', quantity: 1 },
      { ingredientKey: 'lid', quantity: 1 },
    ],
  },
  {
    key: 'matcha',
    code: 'DEMO-MAT',
    name: 'Matcha Latte',
    category: 'Non-Coffee',
    price: 30000,
    weight: 0.9,
    recipe: [
      { ingredientKey: 'matcha', quantity: 6 },
      { ingredientKey: 'milk', quantity: 150 },
      { ingredientKey: 'sugar', quantity: 8 },
      { ingredientKey: 'ice', quantity: 100 },
      { ingredientKey: 'cup', quantity: 1 },
      { ingredientKey: 'lid', quantity: 1 },
    ],
  },
  {
    key: 'chocolate',
    code: 'DEMO-CHO',
    name: 'Cokelat Panas',
    category: 'Non-Coffee',
    price: 27000,
    weight: 0.6,
    recipe: [
      { ingredientKey: 'chocolate', quantity: 25 },
      { ingredientKey: 'milk', quantity: 160 },
      { ingredientKey: 'sugar', quantity: 6 },
      { ingredientKey: 'cup', quantity: 1 },
      { ingredientKey: 'lid', quantity: 1 },
    ],
  },
  {
    key: 'es-kopi-susu',
    code: 'DEMO-EKS',
    name: 'Es Kopi Susu Gula Aren',
    category: 'Coffee',
    price: 24000,
    weight: 1.8,
    recipe: [
      { ingredientKey: 'beans', quantity: 18 },
      { ingredientKey: 'milk', quantity: 100 },
      { ingredientKey: 'sugar', quantity: 12 },
      { ingredientKey: 'ice', quantity: 120 },
      { ingredientKey: 'cup', quantity: 1 },
      { ingredientKey: 'lid', quantity: 1 },
    ],
  },
];

/** Sunday-first demand multipliers; Saturday is the busiest day. */
const WEEKDAY_DEMAND = [0.72, 0.82, 0.9, 1, 1.18, 1.55, 1.32];
const BASE_ORDERS_PER_DAY = 16;
const OPEN_HOURS = [
  8, 9, 9, 10, 10, 11, 12, 12, 12, 13, 13, 14, 15, 15, 16, 17, 18, 19, 19, 20,
];
const PROMO_START_INDEX = 82;
const PROMO_END_INDEX = 88;

export type ScenarioIngredient = IngredientDefinition & {
  id: string;
  reorderLevel: number;
  totalUsage: number;
  openingQuantity: number;
  onHand: number;
};

export type ScenarioMenu = {
  key: string;
  id: string;
  code: string;
  name: string;
  category: string;
  price: number;
  weight: number;
  hpp: number;
  recipe: { ingredientKey: string; quantity: number; unitCost: number }[];
};

export type ScenarioComponent = {
  id: string;
  ingredientKey: string;
  quantityPerMenu: number;
  totalQuantity: number;
  unitCost: number;
};

export type ScenarioOrderLine = {
  id: string;
  menuKey: string;
  productId: string;
  name: string;
  category: string;
  quantity: number;
  unitPrice: number;
  total: number;
  hpp: number;
  components: ScenarioComponent[];
};

export type ScenarioOrder = {
  id: string;
  key: string;
  day: string;
  hour: number;
  paymentMethod: ScenarioPaymentMethod;
  channel: ScenarioChannel;
  subtotal: number;
  total: number;
  occurredAt: Date;
  lines: ScenarioOrderLine[];
};

export type ScenarioDay = {
  day: string;
  weekday: number;
  closed: boolean;
  orders: ScenarioOrder[];
};

export type ForecastScenarioSeed = {
  prefix: string;
  startDay: string;
  endDay: string;
  days: ScenarioDay[];
  ingredients: ScenarioIngredient[];
  menus: ScenarioMenu[];
  totals: {
    orders: number;
    lines: number;
    components: number;
    movements: number;
    units: number;
  };
};

/**
 * Small deterministic PRNG (mulberry32) seeded from SHA-256 so re-running the
 * seed with the same outlet and end day produces byte-identical fixture data.
 */
export function createScenarioRandom(seed: string): () => number {
  const hash = createHash('sha256').update(seed).digest();
  let state = hash.readUInt32LE(0) || 1;
  return () => {
    state = (state + 0x6d2b79f5) >>> 0;
    let value = state;
    value = Math.imul(value ^ (value >>> 15), value | 1);
    value ^= value + Math.imul(value ^ (value >>> 7), value | 61);
    return ((value ^ (value >>> 14)) >>> 0) / 4294967296;
  };
}

function pickLineCount(roll: number): number {
  return roll < 0.3 ? 1 : 2;
}

function pickQuantity(roll: number): number {
  return roll < 0.72 ? 1 : 2;
}

function demandOrders(index: number, weekday: number, random: () => number) {
  // Outlet tutup setiap Senin. Hari tutup yang tetap membuat model bisa
  // mempelajarinya; tutup acak hanya menambah galat yang tak terprediksi.
  if (weekday === 1) return 0;
  const trend = 1 + 0.003 * index;
  const wave = 1 + 0.1 * Math.sin((index / 30) * Math.PI * 2);
  const promo =
    index >= PROMO_START_INDEX && index <= PROMO_END_INDEX ? 1.3 : 1;
  // Jitter kecil saja: pola mingguan, tren, dan gelombang harus dominan agar
  // evaluasi model belajar sinyalnya, bukan derau harian.
  const noise = 0.97 + random() * 0.06;
  const raw =
    BASE_ORDERS_PER_DAY *
    WEEKDAY_DEMAND[weekday] *
    trend *
    wave *
    promo *
    noise;
  return Math.max(3, Math.round(raw));
}

/**
 * Builds a deterministic 120-day cafe scenario: a small menu catalog with
 * ingredient recipes plus the transactions that consume those ingredients.
 * The forecast history therefore comes from menu sales instead of one
 * hand-written consumption number per day.
 */
export function buildForecastScenario(
  outletId: string,
  endDay: string,
  timezone = 'Asia/Jakarta',
): ForecastScenarioSeed {
  assertIsoDay(endDay);
  const prefix = `${SCENARIO_SEED_PREFIX}:${outletId}`;
  const ingredientById = new Map(
    SCENARIO_INGREDIENTS.map((ingredient) => [ingredient.key, ingredient]),
  );

  const menus: ScenarioMenu[] = SCENARIO_MENUS.map((menu) => {
    const recipe = menu.recipe.map((line) => {
      const ingredient = ingredientById.get(line.ingredientKey);
      if (!ingredient) {
        throw new ForecastSeedError(
          'INVALID_ARGUMENT',
          `Resep ${menu.code} memakai bahan yang tidak dikenal.`,
        );
      }
      return {
        ingredientKey: line.ingredientKey,
        quantity: line.quantity,
        unitCost: ingredient.unitCost,
      };
    });
    const hpp = Math.round(
      recipe.reduce((sum, line) => sum + line.quantity * line.unitCost, 0),
    );
    return {
      key: menu.key,
      id: deterministicSeedUuid(`${prefix}:menu:${menu.key}`),
      code: menu.code,
      name: menu.name,
      category: menu.category,
      price: menu.price,
      weight: menu.weight,
      hpp,
      recipe,
    };
  });

  // Dek menu berbobot: setiap menu muncul sebanyak bobotnya. Kursor berjalan
  // terus lintas hari sehingga porsi penjualan tiap menu mengikuti bobot dengan
  // mulus, bukan lompat-lompat karena undian acak per order.
  const menuDeck = menus.flatMap((menu) =>
    Array.from({ length: Math.max(1, Math.round(menu.weight)) }, () => menu),
  );
  let deckCursor = 0;

  const end = new Date(`${endDay}T00:00:00.000Z`);
  const days: ScenarioDay[] = [];
  const usageByIngredient = new Map<string, number>();

  for (let index = SCENARIO_SEED_DAYS - 1; index >= 0; index -= 1) {
    const date = new Date(end.getTime() - index * 24 * 60 * 60 * 1000);
    const day = date.toISOString().slice(0, 10);
    const weekday = date.getUTCDay();
    const random = createScenarioRandom(`${prefix}:day:${day}`);
    const orderCount = demandOrders(index, weekday, random);
    const midday = localNoonUtc(day, timezone);
    const orders: ScenarioOrder[] = [];
    // Rotasi low-discrepancy untuk pilihan menu dan jumlah: sebaran harian
    // mengikuti bobot menu dengan mulus, sehingga deret per menu bisa dibaca
    // model. Angka acak tetap dipakai untuk jam, pembayaran, dan kanal.
    let pick = 0;
    const roll = () => {
      pick += 1;
      return (pick * 0.6180339887498949) % 1;
    };

    for (let orderIndex = 0; orderIndex < orderCount; orderIndex += 1) {
      const key = `${prefix}:order:${day}:${orderIndex}`;
      const id = deterministicSeedUuid(key);
      const hour = OPEN_HOURS[Math.floor(random() * OPEN_HOURS.length)];
      const occurredAt = new Date(
        midday.getTime() + (hour - 12) * 60 * 60 * 1000,
      );
      const lineCount = pickLineCount(roll());
      const chosenMenus = new Set<string>();
      const lines: ScenarioOrderLine[] = [];

      for (let lineIndex = 0; lineIndex < lineCount; lineIndex += 1) {
        // A single order never repeats the same menu, so walk the deck until a
        // menu not chosen yet appears; fall back to the full catalog only if
        // every menu is already used.
        let menu = menuDeck[deckCursor % menuDeck.length];
        deckCursor += 1;
        for (
          let step = 0;
          step < menuDeck.length && chosenMenus.has(menu.key);
          step += 1
        ) {
          menu = menuDeck[deckCursor % menuDeck.length];
          deckCursor += 1;
        }
        if (chosenMenus.has(menu.key)) {
          menu = menus.find((candidate) => !chosenMenus.has(candidate.key))!;
        }
        chosenMenus.add(menu.key);
        const quantity = pickQuantity(roll());
        const lineId = deterministicSeedUuid(
          `${key}:line:${lineIndex}:${menu.key}`,
        );
        const components = menu.recipe.map((recipeLine) => {
          const totalQuantity = round3(recipeLine.quantity * quantity);
          const ingredient = ingredientById.get(recipeLine.ingredientKey)!;
          usageByIngredient.set(
            recipeLine.ingredientKey,
            (usageByIngredient.get(recipeLine.ingredientKey) ?? 0) +
              totalQuantity,
          );
          return {
            id: deterministicSeedUuid(
              `${key}:component:${lineIndex}:${recipeLine.ingredientKey}`,
            ),
            ingredientKey: recipeLine.ingredientKey,
            quantityPerMenu: recipeLine.quantity,
            totalQuantity,
            unitCost: ingredient.unitCost,
          };
        });
        lines.push({
          id: lineId,
          menuKey: menu.key,
          productId: menu.code,
          name: menu.name,
          category: menu.category,
          quantity,
          unitPrice: menu.price,
          total: menu.price * quantity,
          hpp: menu.hpp * quantity,
          components,
        });
      }

      const subtotal = lines.reduce((sum, line) => sum + line.total, 0);
      orders.push({
        id,
        key,
        day,
        hour,
        paymentMethod: random() < 0.58 ? 'QRIS' : 'CASH',
        channel: random() < 0.82 ? 'ONSITE' : 'PICKUP',
        subtotal,
        total: subtotal,
        occurredAt,
        lines,
      });
    }

    // Orders within a day should read chronologically in reports.
    orders.sort(
      (left, right) => left.occurredAt.getTime() - right.occurredAt.getTime(),
    );
    days.push({ day, weekday, closed: orderCount === 0, orders });
  }

  const ingredients: ScenarioIngredient[] = SCENARIO_INGREDIENTS.map(
    (ingredient) => {
      const totalUsage = round3(usageByIngredient.get(ingredient.key) ?? 0);
      const dailyAverage = totalUsage / SCENARIO_SEED_DAYS;
      const openingQuantity = Math.ceil(totalUsage * 1.35 * 1000) / 1000;
      return {
        ...ingredient,
        id: deterministicSeedUuid(`${prefix}:ingredient:${ingredient.key}`),
        reorderLevel: Math.ceil(dailyAverage * 7),
        totalUsage,
        openingQuantity,
        onHand: round3(openingQuantity - totalUsage),
      };
    },
  );

  const totals = days.reduce(
    (sum, day) => {
      for (const order of day.orders) {
        sum.orders += 1;
        for (const line of order.lines) {
          sum.lines += 1;
          sum.units += line.quantity;
          sum.components += line.components.length;
        }
      }
      return sum;
    },
    { orders: 0, lines: 0, components: 0, movements: 0, units: 0 },
  );
  totals.movements = totals.components + ingredients.length;

  return {
    prefix,
    startDay: days[0].day,
    endDay,
    days,
    ingredients,
    menus,
    totals,
  };
}
