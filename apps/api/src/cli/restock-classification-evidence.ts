// Bukti evaluasi klasifikasi untuk rekomendasi pengadaan dan pengendalian
// stok. Script ini memakai aturan restock yang sebenarnya (bukan salinan
// rumus) dan membandingkan keputusannya dengan permintaan aktual pada horizon
// lead time.
//
// Jalankan dari apps/api: npm run restock:evidence

import fs from 'node:fs';
import path from 'node:path';
import {
  buildRestockSuggestions,
  RESTOCK_DEMAND_WINDOW_DAYS,
  RESTOCK_LEAD_TIME_DAYS,
  type RestockInput,
} from '../analytics/restock-rules.js';
import {
  daysUntilStockout,
  evaluateStockoutRisk,
  type StockoutRiskSample,
} from '../analytics/restock-evaluation.js';

const DAYS = 180;
const SEED = 42;
const WINDOW = RESTOCK_DEMAND_WINDOW_DAYS;
const LEAD = RESTOCK_LEAD_TIME_DAYS;

type SyntheticItem = {
  code: string;
  name: string;
  baseUnit: string;
  averageDailyUsage: number;
  weeklyAmplitude: number;
  /** Perubahan permintaan per hari, mis. 0,0015 = naik 0,15% per hari. */
  dailyTrend: number;
  seed: number;
};

const ITEMS: SyntheticItem[] = [
  { code: 'SUSU-01', name: 'Susu full cream', baseUnit: 'MILLILITER', averageDailyUsage: 4200, weeklyAmplitude: 0.22, dailyTrend: 0.0012, seed: 11 },
  { code: 'KOPI-01', name: 'Biji kopi arabika', baseUnit: 'GRAM', averageDailyUsage: 1800, weeklyAmplitude: 0.18, dailyTrend: -0.0008, seed: 23 },
  { code: 'GULA-01', name: 'Gula aren cair', baseUnit: 'MILLILITER', averageDailyUsage: 900, weeklyAmplitude: 0.12, dailyTrend: 0, seed: 37 },
  { code: 'CUP-16', name: 'Cup 16 oz', baseUnit: 'EACH', averageDailyUsage: 320, weeklyAmplitude: 0.28, dailyTrend: 0.0018, seed: 41 },
  { code: 'SIRUP-01', name: 'Sirup vanilla', baseUnit: 'MILLILITER', averageDailyUsage: 1200, weeklyAmplitude: 0.2, dailyTrend: -0.0012, seed: 53 },
  { code: 'OAT-01', name: 'Susu oat', baseUnit: 'MILLILITER', averageDailyUsage: 600, weeklyAmplitude: 0.3, dailyTrend: 0.0005, seed: 67 },
];

/** Buffer stok yang dipakai sebagai reorder level: 12 hari pemakaian. */
const REORDER_BUFFER_DAYS = 12;

/** PRNG kecil dan deterministik supaya bukti bisa direproduksi. */
function mulberry32(seed: number): () => number {
  let state = seed >>> 0;
  return () => {
    state = (state + 0x6d2b79f5) >>> 0;
    let t = state;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const mean = (values: number[]) =>
  values.length === 0 ? 0 : values.reduce((sum, value) => sum + value, 0) / values.length;

/**
 * Deret permintaan harian sintetis: tren + pola mingguan + noise 30% +
 * lonjakan promo sesekali. Lonjakan membuat permintaan 7 hari ke depan tidak
 * bisa disimpulkan hanya dari rata-rata 28 hari.
 */
function demandSeries(item: SyntheticItem): number[] {
  const random = mulberry32(item.seed + SEED);
  return Array.from({ length: DAYS }, (_, day) => {
    const weekly =
      1 + item.weeklyAmplitude * Math.sin((2 * Math.PI * (day % 7)) / 7);
    const trend = 1 + item.dailyTrend * day;
    const noise = 1 + (random() - 0.5) * 0.3;
    const promo = random() < 0.02 ? 1.6 : 1;
    return Math.max(
      0,
      Math.round(item.averageDailyUsage * weekly * trend * noise * promo),
    );
  });
}

type SampleRow = StockoutRiskSample & {
  itemCode: string;
  day: string;
  availableQuantity: number;
  reorderLevel: number;
  averageDailyUsage: number;
  stockoutInDays: number | null;
};

function isoDay(offset: number): string {
  const day = new Date(Date.UTC(2026, 0, 1));
  day.setUTCDate(day.getUTCDate() + offset);
  return day.toISOString().slice(0, 10);
}

function buildSamples(): SampleRow[] {
  const rows: SampleRow[] = [];
  ITEMS.forEach((item, itemIndex) => {
    const quantities = demandSeries(item);
    // Posisi stok tidak tersedia di repo, jadi setiap hari evaluasi diberi
    // cover 0,5-20 hari secara deterministik. Keputusan tetap dihitung oleh
    // buildRestockSuggestions dengan input yang sama seperti produksi.
    const random = mulberry32(item.seed + 1000);
    for (let t = WINDOW; t <= quantities.length - LEAD; t += 1) {
      const history = quantities.slice(t - WINDOW, t);
      const recentMean = mean(history);
      const coverDays = 0.5 + random() * 19.5;
      const availableQuantity = Math.round(recentMean * coverDays);
      const reorderLevel = Math.round(recentMean * REORDER_BUFFER_DAYS);
      const input: RestockInput = {
        inventoryItemId: `${item.code}-${itemIndex}`,
        code: item.code,
        name: item.name,
        baseUnit: item.baseUnit,
        isActive: true,
        onHand: availableQuantity,
        reservedQuantity: 0,
        reorderLevel,
        averageUnitCost: 50,
        consumedInWindow: history.reduce((sum, value) => sum + value, 0),
      };
      const suggestion = buildRestockSuggestions([input])[0];
      const stockoutInDays = daysUntilStockout(
        availableQuantity,
        quantities.slice(t, t + LEAD),
      );
      rows.push({
        itemCode: item.code,
        day: isoDay(t),
        availableQuantity,
        reorderLevel,
        averageDailyUsage: Math.round(recentMean * 100) / 100,
        predicted: suggestion?.status ?? 'NONE',
        actualStockout: stockoutInDays !== null,
        stockoutInDays,
      });
    }
  });
  return rows;
}

const pct = (value: number) => `${(value * 100).toFixed(2)}%`;
const num = (value: number) => value.toFixed(4);

function printMetrics(
  title: string,
  metrics: ReturnType<typeof evaluateStockoutRisk>['urgentOnly'],
): void {
  console.log(`\n${title}`);
  console.log(
    `  Sampel           : ${metrics.samples} | aktual habis: ${metrics.actualPositives} | diprediksi positif: ${metrics.predictedPositives}`,
  );
  console.log(
    `  TP / FP / FN / TN: ${metrics.truePositives} / ${metrics.falsePositives} / ${metrics.falseNegatives} / ${metrics.trueNegatives}`,
  );
  console.log(
    `  Precision        : ${pct(metrics.precision)} | Recall: ${pct(metrics.recall)} | F1: ${num(metrics.f1)}`,
  );
  console.log(`  Accuracy         : ${pct(metrics.accuracy)}`);
}

function main(): void {
  const samples = buildSamples();
  const evaluation = evaluateStockoutRisk(samples);
  const counts = { URGENT: 0, REORDER: 0, NONE: 0 };
  for (const sample of samples) counts[sample.predicted] += 1;

  console.log('=== Evaluasi Klasifikasi: Pengadaan & Pengendalian Stok ===');
  console.log(
    `Data       : sintetis ${ITEMS.length} bahan x ${DAYS} hari (seed ${SEED}), permintaan berpola mingguan + noise`,
  );
  console.log(
    `Sampel     : ${evaluation.samples} keputusan (${WINDOW} hari riwayat + ${LEAD} hari horizon per titik)`,
  );
  console.log(
    `Ground truth: stok habis dalam ${LEAD} hari menurut permintaan aktual (bukan rata-rata)`,
  );
  console.log(
    `Keputusan  : URGENT ${counts.URGENT}, REORDER ${counts.REORDER}, NONE ${counts.NONE}`,
  );
  printMetrics(
    `Kebijakan A - hanya URGENT sebagai "perlu pengadaan"`,
    evaluation.urgentOnly,
  );
  printMetrics(
    `Kebijakan B - semua saran (URGENT + REORDER) sebagai "perlu pengadaan"`,
    evaluation.anySuggestion,
  );
  console.log(
    '\nCatatan: F1 sah di sini karena label adalah kejadian nyata pada horizon ke depan.',
  );
  console.log(
    'Prediksi memakai rata-rata 28 hari; label memakai permintaan aktual, jadi tidak sirkular.',
  );

  const apiDirectory = path.resolve(
    path.dirname(process.argv[1] ?? process.cwd()),
    '../..',
  );
  const outputDir = path.resolve(apiDirectory, '../../docs/evidence/model');
  fs.mkdirSync(outputDir, { recursive: true });
  const payload = {
    generatedAt: new Date().toISOString(),
    method:
      'Klasifikasi biner: prediksi keputusan aturan restock vs kejadian stok habis dalam lead time menurut permintaan aktual.',
    dataSource: 'synthetic',
    seed: SEED,
    items: ITEMS.map((item) => item.code),
    historyDays: DAYS,
    demandWindowDays: WINDOW,
    leadTimeDays: LEAD,
    samples: evaluation.samples,
    actualStockouts: evaluation.actualStockouts,
    predictedCounts: counts,
    variants: {
      urgentOnly: evaluation.urgentOnly,
      anySuggestion: evaluation.anySuggestion,
    },
    notes: [
      'Posisi stok per titik evaluasi disampling deterministik (cover 0,5-20 hari) karena repo tidak menyimpan riwayat on-hand.',
      'Label memakai permintaan aktual 7 hari ke depan, bukan rata-rata, sehingga metrik mengukur mutu keputusan.',
      'Data sintetis: angka ini bukan klaim akurasi pada outlet nyata.',
    ],
  };
  const jsonPath = path.join(outputDir, 'restock-classification.json');
  fs.writeFileSync(jsonPath, `${JSON.stringify(payload, null, 2)}\n`);

  const header = [
    'item_code',
    'day',
    'available_quantity',
    'reorder_level',
    'average_daily_usage',
    'decision',
    'actual_stockout',
    'stockout_in_days',
  ].join(',');
  const csv = [
    header,
    ...samples.map((row) =>
      [
        row.itemCode,
        row.day,
        row.availableQuantity,
        row.reorderLevel,
        row.averageDailyUsage,
        row.predicted,
        row.actualStockout,
        row.stockoutInDays ?? '',
      ].join(','),
    ),
  ].join('\n');
  const csvPath = path.join(outputDir, 'restock-classification.csv');
  fs.writeFileSync(csvPath, `${csv}\n`);

  console.log(`\nJSON : ${jsonPath}`);
  console.log(`CSV  : ${csvPath}`);
}

if (
  path
    .basename(process.argv[1] ?? '')
    .replace(/\.(?:js|ts)$/, '') === 'restock-classification-evidence'
) {
  main();
}
