import { createHash } from 'node:crypto';

export const FORECAST_SEED_DAYS = 120;
export const FORECAST_SEED_PREFIX = 'forecast-demo-v1';

export class ForecastSeedError extends Error {
  constructor(
    readonly code:
      | 'DATABASE_NOT_STAGING'
      | 'INVALID_ARGUMENT'
      | 'SEED_ALREADY_EXISTS',
    message: string,
  ) {
    super(message);
    this.name = 'ForecastSeedError';
  }
}

export type StagingDatabaseTarget = {
  databaseName: string;
  host: string;
};

export function parseStagingDatabaseTarget(
  connectionString: string,
  options: {
    deploymentEnvironment?: string;
    allowlistedDatabaseNames?: string[];
    databaseHostAllowlist?: string[];
  } = {},
): StagingDatabaseTarget {
  let url: URL;
  try {
    url = new URL(connectionString);
  } catch {
    throw new ForecastSeedError(
      'DATABASE_NOT_STAGING',
      'DATABASE_URL tidak valid; seed hanya diizinkan pada database staging/test/dev.',
    );
  }

  if (!['postgres:', 'postgresql:'].includes(url.protocol) || !url.hostname) {
    throw new ForecastSeedError(
      'DATABASE_NOT_STAGING',
      'Seed hanya diizinkan pada PostgreSQL yang memenuhi allowlist target staging/test/dev.',
    );
  }

  let databaseName: string;
  try {
    databaseName = decodeURIComponent(url.pathname.replace(/^\//, ''));
  } catch {
    throw new ForecastSeedError(
      'DATABASE_NOT_STAGING',
      'Nama database pada DATABASE_URL tidak valid.',
    );
  }

  const hasSafeSuffix = /(?:_|-)(staging|stage|test|dev)$/i.test(databaseName);
  const hostAllowlist = options.databaseHostAllowlist ?? [];
  const explicitlyAllowedForStaging =
    options.deploymentEnvironment === 'staging' &&
    options.allowlistedDatabaseNames?.includes(databaseName) === true &&
    (hostAllowlist.length === 0 || hostAllowlist.includes(url.hostname));
  if (!databaseName || (!hasSafeSuffix && !explicitlyAllowedForStaging)) {
    throw new ForecastSeedError(
      'DATABASE_NOT_STAGING',
      'Database ditolak. Nama harus berakhiran _staging, _stage, _test, atau _dev, ' +
        'atau tercantum persis dalam allowlist khusus environment staging. ' +
        'Jika FORECAST_SEED_ALLOWED_DATABASE_HOSTS diisi, host database juga wajib tercantum.',
    );
  }
  return { databaseName, host: url.hostname };
}

export function assertDatabaseConfirmation(
  confirmation: string | undefined,
  databaseName: string,
): void {
  if (confirmation !== databaseName) {
    throw new ForecastSeedError(
      'DATABASE_NOT_STAGING',
      `Konfirmasi tidak cocok. Jalankan ulang dengan --confirm-database ${databaseName}.`,
    );
  }
}

export function assertIsoDay(day: string): void {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(day)) {
    throw new ForecastSeedError(
      'INVALID_ARGUMENT',
      'Tanggal harus menggunakan format YYYY-MM-DD.',
    );
  }
  const parsed = new Date(`${day}T00:00:00.000Z`);
  if (
    Number.isNaN(parsed.getTime()) ||
    parsed.toISOString().slice(0, 10) !== day
  ) {
    throw new ForecastSeedError('INVALID_ARGUMENT', 'Tanggal tidak valid.');
  }
}

export function deterministicSeedHash(seed: string): string {
  return createHash('sha256').update(seed).digest('hex');
}

export function deterministicSeedUuid(seed: string): string {
  const bytes = createHash('sha256').update(seed).digest().subarray(0, 16);
  bytes[6] = (bytes[6] & 0x0f) | 0x50;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = bytes.toString('hex');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
}

export type ForecastSeedDay = {
  day: string;
  quantityMilli: number;
  orderId: string;
  orderLineId: string;
  movementId: string;
  orderKey: string;
  movementKey: string;
};

export type ForecastSeedSeries = {
  prefix: string;
  openingMovementId: string;
  openingMovementKey: string;
  days: ForecastSeedDay[];
  totalQuantityMilli: number;
};

export function buildForecastSeedSeries(
  outletId: string,
  inventoryItemId: string,
  endDay: string,
): ForecastSeedSeries {
  assertIsoDay(endDay);
  const prefix = `${FORECAST_SEED_PREFIX}:${outletId}:${inventoryItemId}`;
  const end = new Date(`${endDay}T00:00:00.000Z`);
  const days: ForecastSeedDay[] = [];

  for (let index = FORECAST_SEED_DAYS - 1; index >= 0; index -= 1) {
    const date = new Date(end.getTime() - index * 24 * 60 * 60 * 1000);
    const day = date.toISOString().slice(0, 10);
    const weekday = date.getUTCDay();
    const isWeekend = weekday === 0 || weekday === 6;
    const weekPhase =
      Math.floor(date.getTime() / (7 * 24 * 60 * 60 * 1000)) % 2;
    // One menu line consumes a fixed 5 g; daily demand is 1–3 whole menu sales.
    const quantityMilli = (1 + Number(isWeekend) + weekPhase) * 5000;
    const orderKey = `${prefix}:order:${day}`;
    const movementKey = `${prefix}:consumption:${day}`;
    days.push({
      day,
      quantityMilli,
      orderId: deterministicSeedUuid(orderKey),
      orderLineId: deterministicSeedUuid(`${orderKey}:line`),
      movementId: deterministicSeedUuid(movementKey),
      orderKey,
      movementKey,
    });
  }

  const openingMovementKey = `${prefix}:opening`;
  return {
    prefix,
    openingMovementId: deterministicSeedUuid(openingMovementKey),
    openingMovementKey,
    days,
    totalQuantityMilli: days.reduce(
      (sum, entry) => sum + entry.quantityMilli,
      0,
    ),
  };
}

export function localNoonUtc(day: string, timezone: string): Date {
  assertIsoDay(day);
  const desired = new Date(`${day}T12:00:00.000Z`);
  const formatter = new Intl.DateTimeFormat('en-CA', {
    timeZone: timezone,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
    hourCycle: 'h23',
  });

  // Iterate the timezone offset until the UTC instant corresponds to local noon.
  for (let attempt = 0; attempt < 4; attempt += 1) {
    const parts = formatter.formatToParts(desired);
    const partValue = (type: string) =>
      parts.find((part) => part.type === type)?.value;
    const localDay = ['year', 'month', 'day']
      .map((type) => partValue(type))
      .join('-');
    const localWallTime = `${localDay}T${partValue('hour')}:${partValue('minute')}:${partValue('second')}.000Z`;
    const targetWallTime = `${day}T12:00:00.000Z`;
    const adjustment =
      new Date(targetWallTime).getTime() - new Date(localWallTime).getTime();
    if (adjustment === 0) return desired;
    desired.setTime(desired.getTime() + adjustment);
  }

  throw new ForecastSeedError(
    'INVALID_ARGUMENT',
    'Timezone outlet tidak dapat digunakan untuk membentuk tanggal seed.',
  );
}
