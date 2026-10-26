import {
  assertDatabaseConfirmation,
  buildForecastSeedSeries,
  deterministicSeedHash,
  deterministicSeedUuid,
  ForecastSeedError,
  FORECAST_SEED_DAYS,
  localNoonUtc,
  parseStagingDatabaseTarget,
} from './forecast-test-seed.service.js';

describe('forecast test seed safeguards', () => {
  it.each([
    ['postgresql://seed:secret@localhost:5432/hallo_staging', 'hallo_staging'],
    [
      'postgres://seed:secret@db.example:5432/hallo_test?sslmode=require',
      'hallo_test',
    ],
    ['postgresql://seed:secret@localhost:5432/hallo-dev', 'hallo-dev'],
  ])('accepts staging/test database %s', (url, databaseName) => {
    expect(parseStagingDatabaseTarget(url)).toMatchObject({
      databaseName,
      host: expect.any(String),
    });
  });

  it('accepts a database without a safe suffix only with an exact staging allowlist', () => {
    const connectionString =
      'postgresql://seed:secret@db.example:5432/hallo_kafein';

    expect(() => parseStagingDatabaseTarget(connectionString)).toThrow(
      ForecastSeedError,
    );
    expect(
      parseStagingDatabaseTarget(connectionString, {
        deploymentEnvironment: 'staging',
        allowlistedDatabaseNames: ['hallo_kafein'],
      }),
    ).toMatchObject({ databaseName: 'hallo_kafein', host: 'db.example' });
    expect(() =>
      parseStagingDatabaseTarget(connectionString, {
        deploymentEnvironment: 'production',
        allowlistedDatabaseNames: ['hallo_kafein'],
      }),
    ).toThrow(ForecastSeedError);
    expect(() =>
      parseStagingDatabaseTarget(connectionString, {
        deploymentEnvironment: 'staging',
        allowlistedDatabaseNames: ['hallo_kafein_prod'],
      }),
    ).toThrow(ForecastSeedError);
    expect(() =>
      parseStagingDatabaseTarget(connectionString, {
        deploymentEnvironment: 'staging',
        allowlistedDatabaseNames: ['hallo_kafein'],
        databaseHostAllowlist: ['localhost'],
      }),
    ).toThrow(ForecastSeedError);
    expect(
      parseStagingDatabaseTarget(connectionString, {
        deploymentEnvironment: 'staging',
        allowlistedDatabaseNames: ['hallo_kafein'],
        databaseHostAllowlist: ['db.example'],
      }),
    ).toMatchObject({ databaseName: 'hallo_kafein', host: 'db.example' });
  });

  it.each([
    'postgresql://seed:secret@db.example:5432/production',
    'postgresql://seed:secret@db.example:5432/hallo_staging_backup',
    'postgresql://seed:secret@db.example:5432/hallo_testing',
    'mysql://seed:secret@db.example:3306/hallo_staging',
    'not a connection string',
  ])('rejects database target %s without echoing credentials', (url) => {
    expect(() => parseStagingDatabaseTarget(url)).toThrow(ForecastSeedError);
    try {
      parseStagingDatabaseTarget(url);
    } catch (error) {
      expect((error as Error).message).not.toContain('secret');
    }
  });

  it('requires exact explicit database confirmation', () => {
    expect(() =>
      assertDatabaseConfirmation('hallo_staging', 'hallo_staging'),
    ).not.toThrow();
    expect(() =>
      assertDatabaseConfirmation('hallo-prod', 'hallo_staging'),
    ).toThrow('Konfirmasi tidak cocok');
  });
});

describe('forecast seed fixture generation', () => {
  const outletId = '94db91c1-3478-4b8b-a32f-46ba0f3cd426';
  const inventoryItemId = 'bc4ea811-96a2-45fb-a607-6b779ce5f26f';

  it('creates a deterministic 120-day inclusive series with daily demand patterns', () => {
    const first = buildForecastSeedSeries(
      outletId,
      inventoryItemId,
      '2026-10-25',
    );
    const second = buildForecastSeedSeries(
      outletId,
      inventoryItemId,
      '2026-10-25',
    );

    expect(first.days).toHaveLength(FORECAST_SEED_DAYS);
    expect(first.days[0].day).toBe('2026-06-28');
    expect(first.days.at(-1)?.day).toBe('2026-10-25');
    expect(second).toEqual(first);
    expect(new Set(first.days.map((day) => day.quantityMilli))).toEqual(
      new Set([5000, 10000, 15000]),
    );
    expect(first.days.every((day) => day.quantityMilli % 5000 === 0)).toBe(
      true,
    );
    expect(new Set(first.days.map((day) => day.orderId)).size).toBe(
      FORECAST_SEED_DAYS,
    );
  });

  it('uses stable UUIDs and a full SHA-256 order hash', () => {
    expect(deterministicSeedUuid('fixture')).toBe(
      deterministicSeedUuid('fixture'),
    );
    expect(deterministicSeedUuid('fixture')).not.toBe(
      deterministicSeedUuid('other'),
    );
    expect(deterministicSeedHash('fixture')).toMatch(/^[0-9a-f]{64}$/);
  });

  it('creates timestamps at noon on the outlet local day', () => {
    const jakarta = localNoonUtc('2026-10-25', 'Asia/Jakarta');
    expect(jakarta.toISOString()).toBe('2026-10-25T05:00:00.000Z');

    const losAngeles = localNoonUtc('2026-10-25', 'America/Los_Angeles');
    expect(losAngeles.toISOString()).toBe('2026-10-25T19:00:00.000Z');
  });

  it.each(['2026-02-30', '25-10-2026', ''])(
    'rejects invalid date %s',
    (day) => {
      expect(() =>
        buildForecastSeedSeries(outletId, inventoryItemId, day),
      ).toThrow(ForecastSeedError);
    },
  );
});
