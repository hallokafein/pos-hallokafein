import { BadRequestException } from '@nestjs/common';
import {
  addIsoDays,
  DEFAULT_OUTLET_TIMEZONE,
  localIsoDay,
  localIsoTime,
} from './local-day.js';

const DAY_PATTERN = /^\d{4}-\d{2}-\d{2}$/;
const TIME_PATTERN = /^([01]\d|2[0-3]):([0-5]\d)$/;

export type SalesComparisonQuery = { day?: string; until?: string };

export type SalesComparisonWindow = {
  /** Hari yang dibandingkan, biasanya hari ini. */
  day: string;
  /** Jam potong `HH:mm`, dipakai dua sisi. */
  until: string;
  /** Hari sebelumnya, dipotong pada jam yang sama. */
  previousDay: string;
};

/** Menit sejak tengah malam dari `HH:mm`. */
export function minutesOfTime(until: string): number {
  const [hour, minute] = until.split(':').map(Number);
  return hour * 60 + minute;
}

/**
 * Potongan yang sama untuk dua sisi: `day` dan hari sebelumnya, keduanya
 * sampai `until`. Tanpa `day`, dipakai hari ini; tanpa `until`, dipakai jam
 * lokal saat ini.
 */
export function resolveSalesComparison(
  query: SalesComparisonQuery,
  now: Date = new Date(),
  timeZone?: string,
): SalesComparisonWindow {
  const zone = timeZone ?? DEFAULT_OUTLET_TIMEZONE;
  const day = query.day ?? localIsoDay(now, zone);
  const until = query.until ?? localIsoTime(now, zone);

  if (!DAY_PATTERN.test(day) || Number.isNaN(Date.parse(`${day}T00:00:00Z`))) {
    throw new BadRequestException('Tanggal tidak valid. Gunakan format YYYY-MM-DD.');
  }
  if (!TIME_PATTERN.test(until) || minutesOfTime(until) > 24 * 60 - 1) {
    throw new BadRequestException('Jam tidak valid. Gunakan format HH:mm.');
  }

  return { day, until, previousDay: addIsoDays(day, -1) };
}
