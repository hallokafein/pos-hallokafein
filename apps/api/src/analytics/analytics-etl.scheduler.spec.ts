import { jest } from '@jest/globals';
import type { PrismaService } from '../prisma/prisma.service.js';
import type { EtlOutletResult } from './analytics-etl.js';
import {
  AnalyticsEtlScheduler,
  ANALYTICS_ETL_ENABLED_ENV,
  ANALYTICS_ETL_LOCK_KEY,
} from './analytics-etl.scheduler.js';

type EtlRunner = (prisma: PrismaService) => Promise<EtlOutletResult[]>;

const outletResult = {
  outletId: 'a',
  from: new Date(0),
  to: new Date(0),
  inventoryItems: 0,
  saleLines: 0,
  financialEvents: 0,
  stockMovements: 0,
} as EtlOutletResult;

// Fake Prisma: $transaction runs the callback with a tx whose advisory lock result is controlled per test.
function fakePrisma(locked: boolean) {
  const queryRaw = jest.fn<(...args: unknown[]) => Promise<{ locked: boolean }[]>>();
  queryRaw.mockResolvedValue([{ locked }]);
  const tx = { $queryRaw: queryRaw };
  const $transaction = jest.fn(
    (fn: (t: typeof tx) => Promise<unknown>) => fn(tx),
  );
  return { prisma: { $transaction } as unknown as PrismaService, queryRaw };
}

class TestScheduler extends AnalyticsEtlScheduler {
  readonly etl = jest.fn<EtlRunner>();

  protected override runEtl(prisma: PrismaService): Promise<EtlOutletResult[]> {
    return this.etl(prisma);
  }
}

describe('AnalyticsEtlScheduler', () => {
  const originalFlag = process.env[ANALYTICS_ETL_ENABLED_ENV];

  afterEach(() => {
    if (originalFlag === undefined) delete process.env[ANALYTICS_ETL_ENABLED_ENV];
    else process.env[ANALYTICS_ETL_ENABLED_ENV] = originalFlag;
  });

  it('does nothing when the schedule flag is not set to true', async () => {
    delete process.env[ANALYTICS_ETL_ENABLED_ENV];
    const { prisma, queryRaw } = fakePrisma(true);
    const scheduler = new TestScheduler(prisma);
    await scheduler.runScheduled();
    expect(scheduler.etl).not.toHaveBeenCalled();
    expect(queryRaw).not.toHaveBeenCalled();
  });

  it('takes the cluster advisory lock and runs the ETL when enabled', async () => {
    process.env[ANALYTICS_ETL_ENABLED_ENV] = 'true';
    const { prisma, queryRaw } = fakePrisma(true);
    const scheduler = new TestScheduler(prisma);
    scheduler.etl.mockResolvedValue([outletResult]);
    await scheduler.runScheduled();
    expect(queryRaw).toHaveBeenCalledTimes(1);
    expect(queryRaw.mock.calls[0]).toContain(ANALYTICS_ETL_LOCK_KEY);
    expect(scheduler.etl).toHaveBeenCalledWith(prisma);
  });

  it('skips the ETL when another instance holds the lock', async () => {
    process.env[ANALYTICS_ETL_ENABLED_ENV] = 'true';
    const { prisma } = fakePrisma(false);
    const scheduler = new TestScheduler(prisma);
    await scheduler.runScheduled();
    expect(scheduler.etl).not.toHaveBeenCalled();
  });

  it('skips a tick while a previous run in this process is still going', async () => {
    process.env[ANALYTICS_ETL_ENABLED_ENV] = 'true';
    const { prisma } = fakePrisma(true);
    const scheduler = new TestScheduler(prisma);
    let release!: () => void;
    scheduler.etl.mockImplementation(
      () => new Promise((resolve) => (release = () => resolve([]))),
    );
    const first = scheduler.runScheduled();
    await scheduler.runScheduled();
    expect(scheduler.etl).toHaveBeenCalledTimes(1);
    release();
    await first;
  });

  it('logs failures and recovers for the next tick', async () => {
    process.env[ANALYTICS_ETL_ENABLED_ENV] = 'true';
    const { prisma } = fakePrisma(true);
    const scheduler = new TestScheduler(prisma);
    scheduler.etl
      .mockRejectedValueOnce(new Error('db down'))
      .mockResolvedValueOnce([]);
    await expect(scheduler.runScheduled()).resolves.toBeUndefined();
    await scheduler.runScheduled();
    expect(scheduler.etl).toHaveBeenCalledTimes(2);
  });
});
