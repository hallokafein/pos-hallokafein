import { describe, expect, it } from '@jest/globals';
import {
  binaryMetrics,
  daysUntilStockout,
  evaluateStockoutRisk,
  type StockoutRiskSample,
} from './restock-evaluation.js';

describe('daysUntilStockout', () => {
  it('returns null when stock covers the whole horizon', () => {
    expect(daysUntilStockout(10, [4, 6])).toBeNull();
  });

  it('reports the first day demand cannot be met', () => {
    expect(daysUntilStockout(10, [4, 7])).toBe(2);
  });

  it('treats zero stock with demand as an immediate stockout', () => {
    expect(daysUntilStockout(0, [1])).toBe(1);
  });

  it('survives zero demand days', () => {
    expect(daysUntilStockout(0, [0, 0, 1])).toBe(3);
  });
});

describe('binaryMetrics', () => {
  it('reports perfect scores for a perfect classifier', () => {
    const metrics = binaryMetrics([true, false, true], [true, false, true]);
    expect(metrics.precision).toBe(1);
    expect(metrics.recall).toBe(1);
    expect(metrics.f1).toBe(1);
    expect(metrics.accuracy).toBe(1);
  });

  it('scores zero precision and recall when nothing is predicted', () => {
    const metrics = binaryMetrics([false, false], [true, true]);
    expect(metrics.precision).toBe(0);
    expect(metrics.recall).toBe(0);
    expect(metrics.f1).toBe(0);
    expect(metrics.accuracy).toBe(0);
    expect(metrics.falseNegatives).toBe(2);
  });

  it('computes precision, recall, F1 and accuracy from the confusion counts', () => {
    // TP=2, FP=1, FN=1, TN=2 => P=2/3, R=2/3, F1=2/3, accuracy=4/6.
    const metrics = binaryMetrics(
      [true, true, true, false, false, false],
      [true, true, false, true, false, false],
    );
    expect(metrics.truePositives).toBe(2);
    expect(metrics.falsePositives).toBe(1);
    expect(metrics.falseNegatives).toBe(1);
    expect(metrics.trueNegatives).toBe(2);
    expect(metrics.precision).toBeCloseTo(2 / 3);
    expect(metrics.recall).toBeCloseTo(2 / 3);
    expect(metrics.f1).toBeCloseTo(2 / 3);
    expect(metrics.accuracy).toBeCloseTo(4 / 6);
  });

  it('returns zeros instead of NaN for an empty sample', () => {
    const metrics = binaryMetrics([], []);
    expect(metrics.samples).toBe(0);
    expect(metrics.f1).toBe(0);
    expect(metrics.accuracy).toBe(0);
  });

  it('rejects mismatched lengths', () => {
    expect(() => binaryMetrics([true], [])).toThrow();
  });
});

describe('evaluateStockoutRisk', () => {
  const samples: StockoutRiskSample[] = [
    { predicted: 'URGENT', actualStockout: true },
    { predicted: 'URGENT', actualStockout: false },
    { predicted: 'REORDER', actualStockout: true },
    { predicted: 'REORDER', actualStockout: false },
    { predicted: 'NONE', actualStockout: false },
  ];

  it('evaluates URGENT-only and any-suggestion policies on the same truth', () => {
    const evaluation = evaluateStockoutRisk(samples);
    expect(evaluation.samples).toBe(5);
    expect(evaluation.actualStockouts).toBe(2);
    expect(evaluation.urgentOnly.truePositives).toBe(1);
    expect(evaluation.urgentOnly.falsePositives).toBe(1);
    expect(evaluation.urgentOnly.falseNegatives).toBe(1);
    expect(evaluation.urgentOnly.f1).toBe(0.5);
    expect(evaluation.anySuggestion.truePositives).toBe(2);
    expect(evaluation.anySuggestion.falsePositives).toBe(2);
    expect(evaluation.anySuggestion.recall).toBe(1);
  });
});
