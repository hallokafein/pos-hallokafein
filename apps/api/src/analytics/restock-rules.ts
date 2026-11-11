// Rule-based restock suggestions. These are advisory only: nothing here writes
// to inventory, purchase orders or stock movements. Owners decide what to buy.

export const RESTOCK_DEMAND_WINDOW_DAYS = 28;
export const RESTOCK_LEAD_TIME_DAYS = 7;
export const RESTOCK_TARGET_COVER_DAYS = 30;

export type RestockStatus = 'URGENT' | 'REORDER';

export type RestockInput = {
  inventoryItemId: string;
  code: string;
  name: string;
  baseUnit: string;
  isActive: boolean;
  onHand: number;
  reservedQuantity: number;
  reorderLevel: number;
  averageUnitCost: number;
  // Total SALE_CONSUMPTION quantity over the demand window (positive number).
  consumedInWindow: number;
};

export type RestockSuggestion = {
  inventoryItemId: string;
  code: string;
  name: string;
  baseUnit: string;
  status: RestockStatus;
  availableQuantity: number;
  reorderLevel: number;
  averageDailyUsage: number;
  coverDays: number | null;
  suggestedQuantity: number;
  estimatedCost: number;
  reasons: string[];
};

export type RestockOptions = {
  demandWindowDays?: number;
  leadTimeDays?: number;
  targetCoverDays?: number;
};

import { round2, round3 } from './rounding.js';

/**
 * Suggests what to restock. Rules, in order:
 * 1. Inactive items are skipped.
 * 2. URGENT when projected cover (available / average daily usage) is shorter
 *    than the lead time, so stock is likely to run out before a delivery lands.
 * 3. REORDER when a reorder level is configured and available quantity is at
 *    or below it.
 * Items that match neither rule produce no suggestion.
 * suggestedQuantity tops stock up to the target cover, or to the reorder level
 * when there is no recorded usage.
 */
export function buildRestockSuggestions(
  items: RestockInput[],
  options: RestockOptions = {},
): RestockSuggestion[] {
  const windowDays = options.demandWindowDays ?? RESTOCK_DEMAND_WINDOW_DAYS;
  const leadTimeDays = options.leadTimeDays ?? RESTOCK_LEAD_TIME_DAYS;
  const targetCoverDays =
    options.targetCoverDays ?? RESTOCK_TARGET_COVER_DAYS;
  const isWholeUnit = (unit: string) => unit === 'EACH';

  const suggestions: RestockSuggestion[] = [];
  for (const item of items) {
    if (!item.isActive) continue;

    const availableQuantity = Math.max(0, item.onHand - item.reservedQuantity);
    const averageDailyUsage =
      windowDays > 0 ? Math.max(0, item.consumedInWindow) / windowDays : 0;
    const coverDays =
      averageDailyUsage > 0 ? availableQuantity / averageDailyUsage : null;

    const reasons: string[] = [];
    let status: RestockStatus | null = null;
    if (coverDays !== null && coverDays < leadTimeDays) {
      status = 'URGENT';
      reasons.push(
        `Stok cukup sekitar ${round2(coverDays)} hari, lebih pendek dari lead time ${leadTimeDays} hari`,
      );
    }
    // Tanpa reorder level, ambang stok tidak dikonfigurasi; jangan mengarang
    // saran hanya karena stoknya nol.
    if (item.reorderLevel > 0 && availableQuantity <= item.reorderLevel) {
      status = status ?? 'REORDER';
      reasons.push(
        `Stok tersedia ${round3(availableQuantity)} ${item.baseUnit} sudah sampai reorder level ${round3(item.reorderLevel)}`,
      );
    }
    if (status === null) continue;

    const targetQuantity =
      averageDailyUsage > 0
        ? averageDailyUsage * targetCoverDays
        : item.reorderLevel;
    let suggestedQuantity = Math.max(0, targetQuantity - availableQuantity);
    suggestedQuantity = isWholeUnit(item.baseUnit)
      ? Math.ceil(suggestedQuantity)
      : round3(suggestedQuantity);

    suggestions.push({
      inventoryItemId: item.inventoryItemId,
      code: item.code,
      name: item.name,
      baseUnit: item.baseUnit,
      status,
      availableQuantity: round3(availableQuantity),
      reorderLevel: round3(item.reorderLevel),
      averageDailyUsage: round3(averageDailyUsage),
      coverDays: coverDays === null ? null : round2(coverDays),
      suggestedQuantity,
      estimatedCost: round2(suggestedQuantity * item.averageUnitCost),
      reasons,
    });
  }

  const order: Record<RestockStatus, number> = { URGENT: 0, REORDER: 1 };
  return suggestions.sort(
    (a, b) =>
      order[a.status] - order[b.status] || a.code.localeCompare(b.code),
  );
}
