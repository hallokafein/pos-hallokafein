/**
 * Batas hari untuk data analytics. Kolom `local_day` di warehouse memakai
 * timezone outlet, jadi "hari ini" juga harus dihitung dengan timezone itu,
 * bukan UTC. Modul ini murni (tanpa I/O) supaya mudah diuji.
 */

export const DEFAULT_OUTLET_TIMEZONE = 'Asia/Jakarta';

const pad = (value: number) => String(value).padStart(2, '0');

const isValidTimeZone = (timeZone: string) => {
  try {
    new Intl.DateTimeFormat('en-US', { timeZone }).format(new Date());
    return true;
  } catch {
    return false;
  }
};

/** Timezone outlet yang tidak dikenal diganti default, bukan melempar error. */
export function resolveTimeZone(timeZone: string | null | undefined): string {
  return timeZone && isValidTimeZone(timeZone)
    ? timeZone
    : DEFAULT_OUTLET_TIMEZONE;
}

type ZonedParts = {
  year: number;
  month: number;
  day: number;
  hour: number;
  minute: number;
  second: number;
};

const zonedParts = (instant: Date, timeZone: string): ZonedParts => {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone,
    hourCycle: 'h23',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
  }).formatToParts(instant);
  const value = (type: string) =>
    Number(parts.find((part) => part.type === type)?.value ?? NaN);
  return {
    year: value('year'),
    month: value('month'),
    day: value('day'),
    hour: value('hour'),
    minute: value('minute'),
    second: value('second'),
  };
};

/** Tanggal kalender (YYYY-MM-DD) dari sebuah instan pada timezone tertentu. */
export function localIsoDay(instant: Date, timeZone: string): string {
  const { year, month, day } = zonedParts(instant, resolveTimeZone(timeZone));
  return `${year}-${pad(month)}-${pad(day)}`;
}

/** Jam lokal (HH:mm) dari sebuah instan pada timezone tertentu. */
export function localIsoTime(instant: Date, timeZone: string): string {
  const { hour, minute } = zonedParts(instant, resolveTimeZone(timeZone));
  return `${pad(hour)}:${pad(minute)}`;
}

const zoneOffsetMs = (instant: Date, timeZone: string): number => {
  const { year, month, day, hour, minute, second } = zonedParts(
    instant,
    timeZone,
  );
  const asUtc = Date.UTC(year, month - 1, day, hour, minute, second);
  return asUtc - Math.floor(instant.getTime() / 1000) * 1000;
};

/** Instan UTC saat hari `isoDay` dimulai (00:00) di timezone tersebut. */
export function zonedDayStart(isoDay: string, timeZone: string): Date {
  const zone = resolveTimeZone(timeZone);
  const [year, month, day] = isoDay.split('-').map(Number);
  const utcMidnight = Date.UTC(year, month - 1, day);
  let guess = utcMidnight;
  // Dua iterasi: offset bisa berubah bila dinding jam bergeser (DST).
  for (let attempt = 0; attempt < 2; attempt += 1) {
    guess = utcMidnight - zoneOffsetMs(new Date(guess), zone);
  }
  return new Date(guess);
}

/** Geser tanggal ISO sejumlah hari tanpa terpengaruh timezone. */
export function addIsoDays(isoDay: string, days: number): string {
  const date = new Date(`${isoDay}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() + days);
  return date.toISOString().slice(0, 10);
}
