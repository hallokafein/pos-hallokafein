// Evaluasi klasifikasi untuk keputusan restock (pengadaan) dan risiko
// kekurangan stok (pengendalian stok). Ground truth memakai permintaan aktual
// pada horizon lead time, sedangkan prediksi memakai keputusan aturan yang
// sudah ada di restock-rules.ts. Keduanya sengaja tidak berbagi input supaya
// metrik tidak sirkular.

import type { RestockStatus } from './restock-rules.js';

export type RestockDecisionLabel = RestockStatus | 'NONE';

export type StockoutRiskSample = {
  /** Keputusan aturan restock pada hari evaluasi: URGENT, REORDER, atau NONE. */
  predicted: RestockDecisionLabel;
  /** Apakah stok benar-benar habis dalam horizon lead time. */
  actualStockout: boolean;
};

export type BinaryClassificationMetrics = {
  samples: number;
  actualPositives: number;
  predictedPositives: number;
  truePositives: number;
  falsePositives: number;
  trueNegatives: number;
  falseNegatives: number;
  /** TP / (TP + FP); 0 bila tidak ada prediksi positif. */
  precision: number;
  /** TP / (TP + FN); 0 bila tidak ada aktual positif. */
  recall: number;
  /** Rata-rata harmonik precision dan recall; 0 bila keduanya 0. */
  f1: number;
  accuracy: number;
};

export type StockoutRiskEvaluation = {
  samples: number;
  actualStockouts: number;
  /** Positif hanya bila aturan memberi status URGENT. */
  urgentOnly: BinaryClassificationMetrics;
  /** Positif bila aturan memberi saran apa pun (URGENT atau REORDER). */
  anySuggestion: BinaryClassificationMetrics;
};

/**
 * Hari ke berapa stok habis bila permintaan aktual `futureDemand` diterapkan
 * tanpa pembelian. `null` berarti stok cukup sampai akhir horizon.
 *
 * Hari dianggap habis hanya bila stok tidak bisa memenuhi permintaan hari itu;
 * stok yang tersisa tepat 0 setelah permintaan terakhir masih dianggap cukup.
 */
export function daysUntilStockout(
  availableQuantity: number,
  futureDemand: number[],
): number | null {
  let stock = Math.max(0, availableQuantity);
  for (let index = 0; index < futureDemand.length; index += 1) {
    const demand = Math.max(0, futureDemand[index] ?? 0);
    if (stock < demand) return index + 1;
    stock -= demand;
  }
  return null;
}

export function binaryMetrics(
  predicted: boolean[],
  actual: boolean[],
): BinaryClassificationMetrics {
  if (predicted.length !== actual.length) {
    throw new Error('predicted dan actual harus panjangnya sama');
  }
  let truePositives = 0;
  let falsePositives = 0;
  let trueNegatives = 0;
  let falseNegatives = 0;
  for (let index = 0; index < predicted.length; index += 1) {
    if (predicted[index] && actual[index]) truePositives += 1;
    else if (predicted[index]) falsePositives += 1;
    else if (actual[index]) falseNegatives += 1;
    else trueNegatives += 1;
  }
  const samples = predicted.length;
  const precision =
    truePositives + falsePositives === 0
      ? 0
      : truePositives / (truePositives + falsePositives);
  const recall =
    truePositives + falseNegatives === 0
      ? 0
      : truePositives / (truePositives + falseNegatives);
  const f1 =
    precision + recall === 0
      ? 0
      : (2 * precision * recall) / (precision + recall);
  return {
    samples,
    actualPositives: truePositives + falseNegatives,
    predictedPositives: truePositives + falsePositives,
    truePositives,
    falsePositives,
    trueNegatives,
    falseNegatives,
    precision,
    recall,
    f1,
    accuracy: samples === 0 ? 0 : (truePositives + trueNegatives) / samples,
  };
}

export function evaluateStockoutRisk(
  samples: StockoutRiskSample[],
): StockoutRiskEvaluation {
  const actual = samples.map((sample) => sample.actualStockout);
  const urgent = samples.map((sample) => sample.predicted === 'URGENT');
  const anySuggestion = samples.map((sample) => sample.predicted !== 'NONE');
  return {
    samples: samples.length,
    actualStockouts: actual.filter(Boolean).length,
    urgentOnly: binaryMetrics(urgent, actual),
    anySuggestion: binaryMetrics(anySuggestion, actual),
  };
}
