import { describe, expect, it } from '@jest/globals';
import {
  buildRestockSuggestions,
  type RestockInput,
} from './restock-rules.js';
import { resolveAnalyticsRange } from './analytics.service.js';

const base: RestockInput = {
  inventoryItemId: 'item-1',
  code: 'SUSU-01',
  name: 'Susu full cream',
  baseUnit: 'MILLILITER',
  isActive: true,
  onHand: 10000,
  reservedQuantity: 0,
  reorderLevel: 2000,
  averageUnitCost: 0.02,
  consumedInWindow: 28000, // 1000/day over 28 days
};

describe('buildRestockSuggestions', () => {
  it('flags URGENT when cover is shorter than the lead time', () => {
    // 10000 / 1000 per day = 10 days cover, lead time 7 => not urgent yet.
    expect(buildRestockSuggestions([base])).toEqual([]);

    const [suggestion] = buildRestockSuggestions([
      { ...base, onHand: 5000 }, // 5 days cover < 7 lead time
    ]);
    expect(suggestion.status).toBe('URGENT');
    expect(suggestion.coverDays).toBe(5);
    // target 30 days * 1000 = 30000, minus available 5000 => 25000
    expect(suggestion.suggestedQuantity).toBe(25000);
    expect(suggestion.estimatedCost).toBe(500); // 25000 * 0.02
  });

  it('flags REORDER when available stock is at or below reorder level without usage', () => {
    const [suggestion] = buildRestockSuggestions([
      {
        ...base,
        consumedInWindow: 0,
        onHand: 2000,
        reorderLevel: 2000,
      },
    ]);
    expect(suggestion.status).toBe('REORDER');
    expect(suggestion.coverDays).toBeNull();
    expect(suggestion.suggestedQuantity).toBe(0);
  });

  it('subtracts reserved quantity from available stock', () => {
    const [suggestion] = buildRestockSuggestions([
      { ...base, onHand: 3000, reservedQuantity: 2500 }, // available 500 => urgent
    ]);
    expect(suggestion.availableQuantity).toBe(500);
    expect(suggestion.status).toBe('URGENT');
  });

  it('skips inactive items and items with healthy stock', () => {
    expect(
      buildRestockSuggestions([{ ...base, isActive: false, onHand: 0 }]),
    ).toEqual([]);
  });

  it('does not flag items without a reorder level or recorded usage', () => {
    expect(
      buildRestockSuggestions([
        { ...base, onHand: 0, reorderLevel: 0, consumedInWindow: 0 },
      ]),
    ).toEqual([]);
  });

  it('rounds EACH items up to whole units', () => {
    const [suggestion] = buildRestockSuggestions([
      {
        ...base,
        code: 'GELAS',
        baseUnit: 'EACH',
        onHand: 1,
        reorderLevel: 0,
        consumedInWindow: 28,
      },
    ]);
    // usage 1/day, target 30, available 1 => 29 exactly
    expect(suggestion.suggestedQuantity).toBe(29);
    expect(Number.isInteger(suggestion.suggestedQuantity)).toBe(true);
  });

  it('sorts URGENT before REORDER, then by code', () => {
    const result = buildRestockSuggestions([
      { ...base, code: 'B', consumedInWindow: 0, onHand: 0 },
      { ...base, code: 'C', onHand: 5000 },
      { ...base, code: 'A', onHand: 5000 },
    ]);
    expect(result.map((row) => `${row.status}:${row.code}`)).toEqual([
      'URGENT:A',
      'URGENT:C',
      'REORDER:B',
    ]);
  });
});

describe('resolveAnalyticsRange', () => {
  const now = new Date('2026-10-21T10:00:00Z');

  it('defaults to the last 30 days ending today', () => {
    expect(resolveAnalyticsRange({}, now)).toEqual({
      from: '2026-09-22',
      to: '2026-10-21',
    });
  });

  it('rejects from after to', () => {
    expect(() =>
      resolveAnalyticsRange({ from: '2026-10-02', to: '2026-10-01' }, now),
    ).toThrow();
  });

  it('rejects ranges longer than 366 days', () => {
    expect(() =>
      resolveAnalyticsRange({ from: '2025-01-01', to: '2026-10-21' }, now),
    ).toThrow();
  });
});
