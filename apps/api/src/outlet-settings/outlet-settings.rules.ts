/**
 * Aturan murni untuk setelan outlet. Tidak menyentuh database supaya bisa diuji
 * tanpa Prisma dan supaya pesan galatnya sama di semua jalur.
 */

export type BusinessHourInput = {
  weekday: number;
  isClosed: boolean;
  openMinute: number;
  closeMinute: number;
};

const INVALID_DATE = 'Tanggal target tidak valid. Gunakan format YYYY-MM-DD.';

/** Galat bila tanggal bukan tanggal nyata berformat YYYY-MM-DD, atau `null`. */
export function isoDateError(value: string): string | null {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return INVALID_DATE;
  const parsed = new Date(`${value}T00:00:00.000Z`);
  const isRealDate =
    Number.isFinite(parsed.getTime()) &&
    parsed.toISOString().slice(0, 10) === value;
  return isRealDate ? null : INVALID_DATE;
}

/**
 * Tanggal berlaku target harus tanggal nyata dan tidak lebih dari satu tahun
 * ke depan. Tanggal lampau selalu boleh: itu cara mengisi riwayat.
 */
export function revenueTargetDateError(
  effectiveFrom: string,
  now: Date = new Date(),
): string | null {
  const formatError = isoDateError(effectiveFrom);
  if (formatError) return formatError;
  const limit = new Date(
    Date.UTC(now.getUTCFullYear() + 1, now.getUTCMonth(), now.getUTCDate()),
  );
  if (Date.parse(`${effectiveFrom}T00:00:00.000Z`) > limit.getTime()) {
    return 'Tanggal target tidak boleh lebih dari satu tahun ke depan.';
  }
  return null;
}

/**
 * Jam buka harus lengkap tujuh hari, tanpa hari ganda. Hari tutup boleh punya
 * menit apa saja karena nilainya diabaikan; hari buka tidak boleh punya jam
 * mulai sama dengan jam tutup.
 */
export function businessHoursError(
  hours: readonly BusinessHourInput[],
): string | null {
  if (hours.length !== 7) {
    return 'Jam buka harus berisi tujuh hari.';
  }
  const seen = new Set<number>();
  for (const hour of hours) {
    if (!Number.isInteger(hour.weekday) || hour.weekday < 0 || hour.weekday > 6) {
      return 'Hari harus 0 (Senin) sampai 6 (Minggu).';
    }
    if (seen.has(hour.weekday)) {
      return `Hari ${hour.weekday} ditulis lebih dari sekali.`;
    }
    seen.add(hour.weekday);
    if (!hour.isClosed && hour.openMinute === hour.closeMinute) {
      return `Jam buka hari ${hour.weekday} tidak boleh sama dengan jam tutup.`;
    }
  }
  return null;
}
