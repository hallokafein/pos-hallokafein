import path from 'node:path';
import { PrismaPg } from '@prisma/adapter-pg';
import dotenv from 'dotenv';
import { runAnalyticsEtl } from '../analytics/analytics-etl.js';
import { PrismaClient } from '../generated/prisma/client.js';

const cliEntryPath = process.argv[1] ?? '';
const apiDirectory = path.resolve(path.dirname(cliEntryPath), '../..');

function parseOutletArgument(argv: string[]): string | undefined {
  const index = argv.indexOf('--outlet');
  if (index === -1) return undefined;
  const outletId = argv[index + 1];
  if (!outletId || outletId.startsWith('--')) {
    throw new Error('Gunakan: npm run analytics:etl -- --outlet <outletId>');
  }
  return outletId;
}

async function run(): Promise<void> {
  const argv = process.argv.slice(2);
  if (argv.includes('--help') || argv.includes('-h')) {
    console.log('Muat ulang data warehouse analytics (idempotent).');
    console.log('  npm run analytics:etl                      semua outlet');
    console.log('  npm run analytics:etl -- --outlet <id>     satu outlet');
    return;
  }

  dotenv.config({ path: path.join(apiDirectory, '.env.local'), quiet: true });
  dotenv.config({ path: path.join(apiDirectory, '.env'), quiet: true });

  const connectionString = process.env.DATABASE_URL;
  if (!connectionString) {
    throw new Error(
      'DATABASE_URL belum diatur di apps/api/.env.local atau apps/api/.env.',
    );
  }

  const outletId = parseOutletArgument(argv);
  const prisma = new PrismaClient({
    adapter: new PrismaPg({ connectionString }),
  });
  try {
    const results = await runAnalyticsEtl(prisma, { outletId });
    for (const result of results) {
      console.log(
        `${result.outletId}: item=${result.inventoryItems} penjualan=${result.saleLines} ` +
          `event=${result.financialEvents} gerakan_stok=${result.stockMovements} ` +
          `(sumber ${result.from.toISOString()} s.d. ${result.to.toISOString()})`,
      );
    }
    console.log(`Selesai. Outlet diproses: ${results.length}.`);
  } finally {
    await prisma.$disconnect();
  }
}

run().catch((error: unknown) => {
  console.error(
    error instanceof Error
      ? error.message
      : 'ETL analytics gagal. Periksa koneksi database dan migrasi.',
  );
  process.exitCode = 1;
});
