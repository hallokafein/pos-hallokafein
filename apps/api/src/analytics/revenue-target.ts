/**
 * Target omzet per hari dari riwayat target. Murni supaya bisa diuji tanpa
 * database: daftar target datang dari `outlet_revenue_targets`.
 */

export type RevenueTargetEntry = {
  /** YYYY-MM-DD, tanggal mulai berlaku. */
  effectiveFrom: string;
  amount: number;
};

/**
 * Target yang berlaku pada `day`: baris terbaru dengan `effectiveFrom <= day`.
 * `null` bila belum ada target, bukan 0.
 */
export function targetAmountForDay(
  targets: readonly RevenueTargetEntry[],
  day: string,
): number | null {
  let amount: number | null = null;
  for (const target of targets) {
    if (target.effectiveFrom > day) break;
    amount = target.amount;
  }
  return amount;
}
