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
  description: string;
  price: number;
  /** Relative popularity used to distribute daily orders. */
  weight: number;
  recipe: { ingredientKey: string; quantity: number }[];
};

/**
 * Bahan baku kafe sungguhan dengan satuan dan harga beli per satuan dasar
 * (rupiah) yang masuk akal untuk pemasok di Jakarta pada 2026. Setiap bahan
 * dipakai minimal satu resep, jadi tidak ada baris yang berakhir tanpa
 * pemakaian.
 */
export const SCENARIO_INGREDIENTS: IngredientDefinition[] = [
  {
    key: 'beans',
    code: 'DEMO-SCN-BEANS',
    name: 'Biji Kopi Arabika Gayo 1 kg',
    category: 'Biji Kopi',
    type: 'FOOD',
    baseUnit: 'GRAM',
    unitCost: 190,
  },
  {
    key: 'robusta',
    code: 'DEMO-SCN-ROBUSTA',
    name: 'Biji Kopi Robusta Lampung 1 kg',
    category: 'Biji Kopi',
    type: 'FOOD',
    baseUnit: 'GRAM',
    unitCost: 145,
  },
  {
    key: 'milk',
    code: 'DEMO-SCN-MILK',
    name: 'Susu UHT Full Cream 1 L',
    category: 'Susu',
    type: 'FOOD',
    baseUnit: 'MILLILITER',
    unitCost: 22,
  },
  {
    key: 'skim',
    code: 'DEMO-SCN-SKIM',
    name: 'Susu UHT Low Fat 1 L',
    category: 'Susu',
    type: 'FOOD',
    baseUnit: 'MILLILITER',
    unitCost: 24,
  },
  {
    key: 'palm',
    code: 'DEMO-SCN-SUGAR',
    name: 'Sirup Gula Aren 1 L',
    category: 'Sirup',
    type: 'FOOD',
    baseUnit: 'MILLILITER',
    unitCost: 30,
  },
  {
    key: 'vanilla',
    code: 'DEMO-SCN-VANILLA',
    name: 'Sirup Vanila 1 L',
    category: 'Sirup',
    type: 'FOOD',
    baseUnit: 'MILLILITER',
    unitCost: 34,
  },
  {
    key: 'caramel',
    code: 'DEMO-SCN-CARAMEL',
    name: 'Saus Karamel 1 L',
    category: 'Sirup',
    type: 'FOOD',
    baseUnit: 'MILLILITER',
    unitCost: 42,
  },
  {
    key: 'matcha',
    code: 'DEMO-SCN-MATCHA',
    name: 'Matcha Powder Premium 500 g',
    category: 'Bubuk Minuman',
    type: 'FOOD',
    baseUnit: 'GRAM',
    unitCost: 560,
  },
  {
    key: 'chocolate',
    code: 'DEMO-SCN-CHOCO',
    name: 'Cokelat Bubuk Belgia 1 kg',
    category: 'Bubuk Minuman',
    type: 'FOOD',
    baseUnit: 'GRAM',
    unitCost: 96,
  },
  {
    key: 'tea',
    code: 'DEMO-SCN-TEA',
    name: 'Teh Hitam Tubruk 500 g',
    category: 'Teh',
    type: 'FOOD',
    baseUnit: 'GRAM',
    unitCost: 110,
  },
  {
    key: 'ice',
    code: 'DEMO-SCN-ICE',
    name: 'Es Batu Kristal',
    category: 'Bahan Dingin',
    type: 'FOOD',
    baseUnit: 'GRAM',
    unitCost: 1,
  },
  {
    key: 'cup8',
    code: 'DEMO-SCN-CUP-8OZ',
    name: 'Cup Kertas 8 oz',
    category: 'Kemasan',
    type: 'PACKAGING',
    baseUnit: 'EACH',
    unitCost: 950,
  },
  {
    key: 'lid8',
    code: 'DEMO-SCN-LID-8OZ',
    name: 'Tutup Cup 8 oz',
    category: 'Kemasan',
    type: 'PACKAGING',
    baseUnit: 'EACH',
    unitCost: 260,
  },
  {
    key: 'cup22',
    code: 'DEMO-SCN-CUP-22OZ',
    name: 'Cup Plastik 22 oz',
    category: 'Kemasan',
    type: 'PACKAGING',
    baseUnit: 'EACH',
    unitCost: 1250,
  },
  {
    key: 'lid22',
    code: 'DEMO-SCN-LID-22OZ',
    name: 'Tutup Cup 22 oz',
    category: 'Kemasan',
    type: 'PACKAGING',
    baseUnit: 'EACH',
    unitCost: 320,
  },
  {
    key: 'straw',
    code: 'DEMO-SCN-STRAW',
    name: 'Sedotan Kertas',
    category: 'Kemasan',
    type: 'PACKAGING',
    baseUnit: 'EACH',
    unitCost: 210,
  },
];

/**
 * Menu kafe sungguhan: harga, deskripsi, dan resep gramasi seperti kartu menu
 * dan buku resep bar. Kode tetap berawalan DEMO agar pembersihan outlet demo
 * dapat melacak setiap baris.
 */
export const SCENARIO_MENUS: MenuDefinition[] = [
  {
    key: 'espresso',
    code: 'DEMO-ESP',
    name: 'Espresso',
    category: 'Espresso Bar',
    description: 'Satu shot 30 ml dari biji Arabika Gayo, diseduh 25 detik.',
    price: 18000,
    weight: 0.9,
    recipe: [
      { ingredientKey: 'beans', quantity: 18 },
      { ingredientKey: 'cup8', quantity: 1 },
      { ingredientKey: 'lid8', quantity: 1 },
    ],
  },
  {
    key: 'americano',
    code: 'DEMO-AME',
    name: 'Americano',
    category: 'Espresso Bar',
    description: 'Espresso dengan air panas, disajikan 240 ml.',
    price: 22000,
    weight: 1.4,
    recipe: [
      { ingredientKey: 'beans', quantity: 18 },
      { ingredientKey: 'cup8', quantity: 1 },
      { ingredientKey: 'lid8', quantity: 1 },
    ],
  },
  {
    key: 'latte',
    code: 'DEMO-LAT',
    name: 'Cafe Latte',
    category: 'Kopi Susu',
    description: 'Espresso dengan 150 ml susu full cream kukus.',
    price: 28000,
    weight: 1.9,
    recipe: [
      { ingredientKey: 'beans', quantity: 18 },
      { ingredientKey: 'milk', quantity: 150 },
      { ingredientKey: 'cup8', quantity: 1 },
      { ingredientKey: 'lid8', quantity: 1 },
    ],
  },
  {
    key: 'flat-white',
    code: 'DEMO-FLW',
    name: 'Flat White',
    category: 'Kopi Susu',
    description: 'Espresso ganda dengan susu kukus pekat dan busa tipis.',
    price: 30000,
    weight: 1.2,
    recipe: [
      { ingredientKey: 'beans', quantity: 18 },
      { ingredientKey: 'milk', quantity: 120 },
      { ingredientKey: 'cup8', quantity: 1 },
      { ingredientKey: 'lid8', quantity: 1 },
    ],
  },
  {
    key: 'cappuccino',
    code: 'DEMO-CAP',
    name: 'Cappuccino',
    category: 'Kopi Susu',
    description: 'Espresso, 90 ml susu kukus, dan busa tebal 180 ml.',
    price: 28000,
    weight: 1.1,
    recipe: [
      { ingredientKey: 'beans', quantity: 18 },
      { ingredientKey: 'milk', quantity: 90 },
      { ingredientKey: 'cup8', quantity: 1 },
      { ingredientKey: 'lid8', quantity: 1 },
    ],
  },
  {
    key: 'es-kopi-susu',
    code: 'DEMO-EKS',
    name: 'Es Kopi Susu Gula Aren',
    category: 'Kopi Susu',
    description: 'Espresso dingin, 100 ml susu, dan sirup gula aren.',
    price: 24000,
    weight: 1.8,
    recipe: [
      { ingredientKey: 'beans', quantity: 18 },
      { ingredientKey: 'milk', quantity: 100 },
      { ingredientKey: 'palm', quantity: 15 },
      { ingredientKey: 'ice', quantity: 120 },
      { ingredientKey: 'cup22', quantity: 1 },
      { ingredientKey: 'lid22', quantity: 1 },
      { ingredientKey: 'straw', quantity: 1 },
    ],
  },
  {
    key: 'caramel-macchiato',
    code: 'DEMO-CRM',
    name: 'Caramel Macchiato',
    category: 'Kopi Susu',
    description: 'Latte vanila dingin dengan saus karamel di atasnya.',
    price: 32000,
    weight: 1,
    recipe: [
      { ingredientKey: 'beans', quantity: 18 },
      { ingredientKey: 'milk', quantity: 150 },
      { ingredientKey: 'caramel', quantity: 15 },
      { ingredientKey: 'vanilla', quantity: 10 },
      { ingredientKey: 'ice', quantity: 100 },
      { ingredientKey: 'cup22', quantity: 1 },
      { ingredientKey: 'lid22', quantity: 1 },
      { ingredientKey: 'straw', quantity: 1 },
    ],
  },
  {
    key: 'vanilla-latte',
    code: 'DEMO-VNL',
    name: 'Vanilla Latte',
    category: 'Kopi Susu',
    description: 'Latte dengan sirup vanila, disajikan panas atau dingin.',
    price: 30000,
    weight: 0.9,
    recipe: [
      { ingredientKey: 'beans', quantity: 18 },
      { ingredientKey: 'milk', quantity: 150 },
      { ingredientKey: 'vanilla', quantity: 12 },
      { ingredientKey: 'cup22', quantity: 1 },
      { ingredientKey: 'lid22', quantity: 1 },
      { ingredientKey: 'straw', quantity: 1 },
    ],
  },
  {
    key: 'skinny-latte',
    code: 'DEMO-LFM',
    name: 'Skinny Latte',
    category: 'Kopi Susu',
    description: 'Latte dengan susu low fat, tanpa tambahan gula.',
    price: 30000,
    weight: 0.4,
    recipe: [
      { ingredientKey: 'beans', quantity: 18 },
      { ingredientKey: 'skim', quantity: 150 },
      { ingredientKey: 'cup8', quantity: 1 },
      { ingredientKey: 'lid8', quantity: 1 },
    ],
  },
  {
    key: 'matcha',
    code: 'DEMO-MAT',
    name: 'Matcha Latte',
    category: 'Non-Kopi',
    description: 'Matcha premium, susu, dan gula aren, disajikan dingin.',
    price: 32000,
    weight: 0.9,
    recipe: [
      { ingredientKey: 'matcha', quantity: 6 },
      { ingredientKey: 'milk', quantity: 150 },
      { ingredientKey: 'palm', quantity: 8 },
      { ingredientKey: 'ice', quantity: 100 },
      { ingredientKey: 'cup22', quantity: 1 },
      { ingredientKey: 'lid22', quantity: 1 },
      { ingredientKey: 'straw', quantity: 1 },
    ],
  },
  {
    key: 'chocolate',
    code: 'DEMO-CHO',
    name: 'Cokelat Panas',
    category: 'Non-Kopi',
    description: 'Cokelat bubuk Belgia dengan 160 ml susu panas.',
    price: 27000,
    weight: 0.6,
    recipe: [
      { ingredientKey: 'chocolate', quantity: 25 },
      { ingredientKey: 'milk', quantity: 160 },
      { ingredientKey: 'cup8', quantity: 1 },
      { ingredientKey: 'lid8', quantity: 1 },
    ],
  },
  {
    key: 'es-teh',
    code: 'DEMO-TEA',
    name: 'Es Teh Manis',
    category: 'Teh',
    description: 'Teh hitam seduh panas dengan gula aren dan es batu.',
    price: 12000,
    weight: 0.7,
    recipe: [
      { ingredientKey: 'tea', quantity: 5 },
      { ingredientKey: 'palm', quantity: 10 },
      { ingredientKey: 'ice', quantity: 150 },
      { ingredientKey: 'cup22', quantity: 1 },
      { ingredientKey: 'lid22', quantity: 1 },
      { ingredientKey: 'straw', quantity: 1 },
    ],
  },
  {
    key: 'kopi-tubruk',
    code: 'DEMO-TRB',
    name: 'Kopi Tubruk',
    category: 'Espresso Bar',
    description: 'Robusta Lampung diseduh langsung di gelas dengan gula aren.',
    price: 16000,
    weight: 0.5,
    recipe: [
      { ingredientKey: 'robusta', quantity: 15 },
      { ingredientKey: 'palm', quantity: 5 },
      { ingredientKey: 'cup8', quantity: 1 },
      { ingredientKey: 'lid8', quantity: 1 },
    ],
  },
];

/** Sunday-first demand multipliers; Saturday is the busiest day. */
const WEEKDAY_DEMAND = [0.72, 0.82, 0.9, 1, 1.18, 1.55, 1.32];
const BASE_ORDERS_PER_DAY = 24;
const OPEN_HOURS = [
  8, 9, 9, 10, 10, 11, 12, 12, 12, 13, 13, 14, 15, 15, 16, 17, 18, 19, 19, 20,
];
const PROMO_START_INDEX = 82;
const PROMO_END_INDEX = 88;
/** Bahan dibeli ulang tiap dua minggu, seperti jadwal pemasok kafe. */
const RESTOCK_CYCLE_DAYS = 14;
/** Stok yang dipesan sedikit di atas kebutuhan dua minggu. */
const RESTOCK_BUFFER = 1.12;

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
  description: string;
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

/** Satu pembelian bahan: saldo pembuka dan pembelian ulang dua mingguan. */
export type ScenarioReceipt = {
  id: string;
  key: string;
  ingredientKey: string;
  kind: 'OPENING' | 'RESTOCK';
  day: string;
  quantity: number;
  unitCost: number;
  occurredAt: Date;
};

export type ForecastScenarioSeed = {
  prefix: string;
  startDay: string;
  endDay: string;
  days: ScenarioDay[];
  ingredients: ScenarioIngredient[];
  menus: ScenarioMenu[];
  receipts: ScenarioReceipt[];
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
  // Kafe buka setiap hari, termasuk Senin yang paling sepi. Tidak ada hari
  // kosong, sehingga laporan dan grafik tidak punya lubang data.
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
  return Math.max(6, Math.round(raw));
}

/**
 * Builds a deterministic 120-day cafe scenario: a real menu catalog with
 * ingredient recipes, the transactions that consume those ingredients, and a
 * matching two-week purchase cycle. The forecast history therefore comes from
 * menu sales instead of one hand-written consumption number per day.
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
      description: menu.description,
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
  const usageByDay = new Map<string, number[]>(
    SCENARIO_INGREDIENTS.map((ingredient) => [
      ingredient.key,
      Array.from({ length: SCENARIO_SEED_DAYS }, () => 0),
    ]),
  );

  for (let index = SCENARIO_SEED_DAYS - 1; index >= 0; index -= 1) {
    const date = new Date(end.getTime() - index * 24 * 60 * 60 * 1000);
    const day = date.toISOString().slice(0, 10);
    const weekday = date.getUTCDay();
    const dayIndex = SCENARIO_SEED_DAYS - 1 - index;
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
          usageByDay.get(recipeLine.ingredientKey)![dayIndex] = round3(
            usageByDay.get(recipeLine.ingredientKey)![dayIndex] + totalQuantity,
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

  const receipts: ScenarioReceipt[] = [];
  const ingredients: ScenarioIngredient[] = SCENARIO_INGREDIENTS.map(
    (ingredient) => {
      const totalUsage = round3(usageByIngredient.get(ingredient.key) ?? 0);
      const dailyUsage = usageByDay.get(ingredient.key)!;
      let balance = 0;
      let openingQuantity = 0;
      for (
        let start = 0;
        start < SCENARIO_SEED_DAYS;
        start += RESTOCK_CYCLE_DAYS
      ) {
        const cycleEnd = Math.min(
          start + RESTOCK_CYCLE_DAYS,
          SCENARIO_SEED_DAYS,
        );
        let need = 0;
        for (let dayIndex = start; dayIndex < cycleEnd; dayIndex += 1) {
          need += dailyUsage[dayIndex];
        }
        const target = need * RESTOCK_BUFFER;
        const quantity = round3(
          Math.max(0, Math.ceil(target * 1000) / 1000 - balance),
        );
        if (quantity > 0) {
          const key = `${prefix}:receipt:${ingredient.key}:${start}`;
          receipts.push({
            id: deterministicSeedUuid(key),
            key,
            ingredientKey: ingredient.key,
            kind: start === 0 ? 'OPENING' : 'RESTOCK',
            day: days[start].day,
            quantity,
            unitCost: ingredient.unitCost,
            occurredAt: new Date(
              localNoonUtc(days[start].day, timezone).getTime() -
                (start === 0 ? 6 : 5) * 60 * 60 * 1000,
            ),
          });
          if (start === 0) openingQuantity = quantity;
          balance = round3(balance + quantity);
        }
        for (let dayIndex = start; dayIndex < cycleEnd; dayIndex += 1) {
          balance = round3(balance - dailyUsage[dayIndex]);
        }
      }
      return {
        ...ingredient,
        id: deterministicSeedUuid(`${prefix}:ingredient:${ingredient.key}`),
        reorderLevel: Math.max(
          1,
          Math.ceil((totalUsage / SCENARIO_SEED_DAYS) * 4),
        ),
        totalUsage,
        openingQuantity,
        onHand: Math.max(0, balance),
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
  totals.movements = totals.components + receipts.length;

  return {
    prefix,
    startDay: days[0].day,
    endDay,
    days,
    ingredients,
    menus,
    receipts,
    totals,
  };
}
