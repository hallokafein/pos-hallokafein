import { Logger, Injectable } from '@nestjs/common';
import { Cron, CronExpression } from '@nestjs/schedule';
import { PrismaService } from '../prisma/prisma.service.js';
import { runAnalyticsEtl } from './analytics-etl.js';

export const ANALYTICS_ETL_ENABLED_ENV = 'ANALYTICS_ETL_SCHEDULE_ENABLED';

// Arbitrary constant key for pg_try_advisory_xact_lock. Shared by every API instance so
// only one of them runs the scheduled ETL at a time. Released automatically on commit/rollback.
export const ANALYTICS_ETL_LOCK_KEY = 4217001;

@Injectable()
export class AnalyticsEtlScheduler {
  private readonly logger = new Logger(AnalyticsEtlScheduler.name);
  private running = false;

  constructor(private readonly prisma: PrismaService) {}

  protected runEtl(prisma: PrismaService) {
    return runAnalyticsEtl(prisma);
  }

  /**
   * Runs `work` only if this instance wins the cluster-wide advisory lock.
   * Returns null when another instance is already running the ETL.
   */
  protected async withClusterLock<T>(
    work: () => Promise<T>,
  ): Promise<T | null> {
    return this.prisma.$transaction(
      async (tx) => {
        const rows = await tx.$queryRaw<{ locked: boolean }[]>`
          SELECT pg_try_advisory_xact_lock(${ANALYTICS_ETL_LOCK_KEY}) AS locked`;
        if (!rows[0]?.locked) return null;
        return work();
      },
      { timeout: 10 * 60_000, maxWait: 10_000 },
    );
  }

  @Cron(CronExpression.EVERY_30_MINUTES, { name: 'analytics-etl' })
  async runScheduled(): Promise<void> {
    if (process.env[ANALYTICS_ETL_ENABLED_ENV] !== 'true') return;
    if (this.running) {
      this.logger.warn('Analytics ETL masih berjalan; jadwal ini dilewati.');
      return;
    }
    this.running = true;
    try {
      const results = await this.withClusterLock(() => this.runEtl(this.prisma));
      if (results === null) {
        this.logger.warn('Analytics ETL sedang berjalan di instance lain; jadwal ini dilewati.');
        return;
      }
      this.logger.log(`Analytics ETL selesai untuk ${results.length} outlet.`);
    } catch (error) {
      this.logger.error(
        'Analytics ETL terjadwal gagal',
        error instanceof Error ? error.stack : String(error),
      );
    } finally {
      this.running = false;
    }
  }
}
