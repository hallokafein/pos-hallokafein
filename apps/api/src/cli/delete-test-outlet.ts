import path from 'node:path';
import { PrismaPg } from '@prisma/adapter-pg';
import dotenv from 'dotenv';
import { Prisma, PrismaClient } from '../generated/prisma/client.js';
import {
  assertDatabaseConfirmation,
  assertDeletionDatabaseAllowed,
  assertOutletNameConfirmation,
  applyOutletDeletion,
  countOutletRows,
  deleteOutletHelp,
  findDemoViolations,
  OUTLET_DELETE_ALLOWED_DATABASE_ENV,
  OutletDeletionError,
  parseDatabaseTarget,
  parseDeleteOutletArgs,
  type RowCounts,
} from './delete-test-outlet.service.js';

const apiDirectory = path.resolve(
  path.dirname(process.argv[1] ?? process.cwd()),
  '../..',
);

function countOf(counts: RowCounts, table: string): number {
  return counts.get(table) ?? 0;
}

function totalOf(counts: RowCounts): number {
  let total = 0;
  for (const value of counts.values()) total += value;
  return total;
}

function warehouseTotal(counts: RowCounts): number {
  return (
    countOf(counts, 'analytics.fact_sale_line') +
    countOf(counts, 'analytics.fact_stock_movement') +
    countOf(counts, 'analytics.fact_financial_event') +
    countOf(counts, 'analytics.dim_inventory_item') +
    countOf(counts, 'analytics.etl_watermark')
  );
}

function printSummary(label: string, counts: RowCounts): void {
  console.log(
    `${label}: ${countOf(counts, 'orders')} order, ${countOf(counts, 'order_lines')} order line, ` +
      `${countOf(counts, 'transaction_item_components')} komponen, ${countOf(counts, 'stock_movements')} gerakan stok`,
  );
  console.log(
    `Katalog    : ${countOf(counts, 'inventory_items')} bahan, ${countOf(counts, 'menu_items')} menu, ` +
      `${countOf(counts, 'inventory_recipes')} resep (${countOf(counts, 'recipe_lines')} baris resep), ` +
      `${countOf(counts, 'recipe_size_variants')} varian ukuran`,
  );
  console.log(
    `Operasional: ${countOf(counts, 'suppliers')} supplier, ${countOf(counts, 'purchase_orders')} purchase order, ` +
      `${countOf(counts, 'goods_receipts')} penerimaan, ${countOf(counts, 'monthly_stocktakes')} stocktake, ` +
      `${countOf(counts, 'operating_expenses')} biaya, ${countOf(counts, 'holiday_calendar')} hari libur`,
  );
  console.log(
    `Pengguna   : ${countOf(counts, 'users')} akun, ${countOf(counts, 'auth_sessions')} sesi`,
  );
  console.log(`Warehouse  : ${warehouseTotal(counts)} baris analytics`);
  console.log(`Total baris: ${totalOf(counts)} (belum termasuk baris outlet)`);
}

async function collectSample(
  prisma: PrismaClient,
  outletId: string,
): Promise<{
  orderIdempotencyKeys: string[];
  inventoryItemCodes: string[];
  menuItemCodes: string[];
}> {
  const [orders, items, menus] = await Promise.all([
    prisma.order.findMany({
      where: { outletId },
      select: { idempotencyKey: true },
    }),
    prisma.inventoryItem.findMany({
      where: { outletId },
      select: { code: true },
    }),
    prisma.menuItem.findMany({ where: { outletId }, select: { code: true } }),
  ]);
  return {
    orderIdempotencyKeys: orders.map((order) => order.idempotencyKey),
    inventoryItemCodes: items.map((item) => item.code),
    menuItemCodes: menus.map((menu) => menu.code),
  };
}

async function run(): Promise<void> {
  const parsed = parseDeleteOutletArgs(process.argv.slice(2));
  if (parsed.help) {
    console.log(deleteOutletHelp());
    return;
  }

  dotenv.config({ path: path.join(apiDirectory, '.env.local'), quiet: true });
  dotenv.config({ path: path.join(apiDirectory, '.env'), quiet: true });
  const connectionString = process.env.DATABASE_URL;
  if (!connectionString) {
    throw new Error(
      'DATABASE_URL belum diatur pada apps/api/.env.local atau apps/api/.env.',
    );
  }

  const allowlistedDatabaseNames = (
    process.env[OUTLET_DELETE_ALLOWED_DATABASE_ENV] ?? ''
  )
    .split(',')
    .map((name) => name.trim())
    .filter(Boolean);
  const target = parseDatabaseTarget(connectionString);
  assertDeletionDatabaseAllowed(target.databaseName, allowlistedDatabaseNames);
  assertDatabaseConfirmation(parsed.confirmation, target.databaseName);

  const prisma = new PrismaClient({
    adapter: new PrismaPg({ connectionString }),
  });
  try {
    await prisma.$connect();

    const outlet = await prisma.outlet.findUnique({
      where: { id: parsed.outletId },
      select: { id: true, name: true, timezone: true },
    });
    if (!outlet) {
      throw new OutletDeletionError(
        'OUTLET_NOT_FOUND',
        'Outlet tidak ditemukan. Tidak ada data yang dihapus.',
      );
    }
    assertOutletNameConfirmation(parsed.outletNameConfirmation, outlet.name);

    const sample = await collectSample(prisma, outlet.id);
    const violations = findDemoViolations(sample);
    const counts = await countOutletRows(prisma, outlet.id);

    console.log(
      parsed.apply ? 'Mode       : HAPUS (--apply)' : 'Mode       : DRY RUN',
    );
    console.log(`Database   : ${target.databaseName} @ ${target.host}`);
    console.log(
      `Outlet     : ${outlet.name} (${outlet.id}, ${outlet.timezone})`,
    );
    printSummary('Ditemukan  ', counts);

    if (violations.length > 0) {
      console.log(
        '\nOutlet ini berisi data yang bukan fixture demo, jadi TIDAK dihapus:',
      );
      for (const violation of violations) {
        console.log(
          `  - ${violation.label}: ${violation.examples.join(', ')}${violation.examples.length === 5 ? ', ...' : ''}`,
        );
      }
      throw new OutletDeletionError(
        'NOT_A_DEMO_OUTLET',
        'Penghapusan dibatalkan: outlet bukan outlet demo. Tidak ada perubahan.',
      );
    }

    if (!parsed.apply) {
      console.log(
        '\nDRY RUN: tidak ada yang dihapus. Jalankan ulang dengan --apply (backup database lebih dulu).',
      );
      return;
    }

    const deleted = await applyOutletDeletion(prisma, outlet.id);
    console.log('\nPenghapusan selesai.');
    printSummary('Dihapus    ', deleted);
    console.log(`Dihapus    : 1 baris outlet (${outlet.name})`);
  } finally {
    await prisma.$disconnect();
  }
}

if (
  path.basename(process.argv[1] ?? '').replace(/\.(?:js|ts)$/, '') ===
  'delete-test-outlet'
) {
  run().catch((error: unknown) => {
    if (error instanceof OutletDeletionError) {
      console.error(error.message);
    } else if (error instanceof Prisma.PrismaClientKnownRequestError) {
      console.error(
        `Penghapusan gagal (kode ${error.code}). Tidak ada perubahan yang di-commit; periksa log database bila berlanjut.`,
      );
    } else {
      console.error(
        error instanceof Error
          ? error.message
          : 'Penghapusan gagal. Tidak ada detail sensitif yang ditampilkan.',
      );
    }
    process.exitCode = 1;
  });
}
