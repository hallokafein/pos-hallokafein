import { execFileSync, spawnSync } from 'node:child_process';
import { jest } from '@jest/globals';
import { randomUUID } from 'node:crypto';
import path from 'node:path';
import { Client } from 'pg';
import { PrismaPg } from '@prisma/adapter-pg';
import { Prisma, PrismaClient } from '../src/generated/prisma/client.js';
import {
  deletionSql,
  OUTLET_TABLE_DELETE_ORDER,
} from '../src/cli/delete-test-outlet.service.js';

/**
 * Menjalankan CLI `delete-test-outlet` sungguhan (proses terpisah) terhadap
 * PostgreSQL, lalu memeriksa isi database. Fokusnya dua hal yang tidak bisa
 * dibuktikan unit test: seluruh baris outlet demo benar-benar hilang dalam satu
 * transaksi, dan outlet lain di database yang sama tidak tersentuh.
 *
 * Membutuhkan POSTGRES_TEST_DATABASE_URL. Tanpa itu suite ini di-skip.
 * Suite memakai schema `public` database uji dan selalu membersihkan outlet yang
 * dibuatnya sendiri; jangan arahkan ke database produksi.
 */
jest.setTimeout(180_000);

const databaseUrl = process.env.POSTGRES_TEST_DATABASE_URL;
const postgresDescribe = databaseUrl ? describe : describe.skip;
const apiDirectory = process.cwd();

type Fixture = {
  outletId: string;
  userId: string;
  orderId: string;
  inventoryItemId: string;
  menuItemId: string;
};

async function createFixture(
  prisma: PrismaClient,
  options: { name: string; codePrefix: string; orderKey: string },
): Promise<Fixture> {
  const outlet = await prisma.outlet.create({
    data: { name: options.name, timezone: 'Asia/Jakarta' },
  });
  const user = await prisma.user.create({
    data: {
      outletId: outlet.id,
      name: 'Owner integration',
      email: `${options.codePrefix.toLowerCase()}-${randomUUID()}@it.test`,
      passwordHash: 'integration-test-hash',
      role: 'OWNER',
    },
  });
  const item = await prisma.inventoryItem.create({
    data: {
      outletId: outlet.id,
      code: `${options.codePrefix}-BEANS`,
      name: 'Biji kopi',
      baseUnit: 'GRAM',
      onHand: new Prisma.Decimal(1000),
      averageUnitCost: new Prisma.Decimal(120),
    },
  });
  const menu = await prisma.menuItem.create({
    data: {
      outletId: outlet.id,
      code: `${options.codePrefix}-LATTE`,
      name: 'Latte',
      price: new Prisma.Decimal(25000),
    },
  });
  const recipe = await prisma.inventoryRecipe.create({
    data: { outletId: outlet.id, name: 'Latte', menuItemId: menu.id },
  });
  await prisma.recipeLine.create({
    data: {
      outletId: outlet.id,
      recipeId: recipe.id,
      menuItemId: menu.id,
      inventoryItemId: item.id,
      quantity: new Prisma.Decimal(18),
    },
  });
  const order = await prisma.order.create({
    data: {
      outletId: outlet.id,
      idempotencyKey: options.orderKey,
      idempotencyHash: `${options.codePrefix.toLowerCase()}-${randomUUID()}`,
      paymentMethod: 'CASH',
      localDay: '2026-10-01',
      localHour: 9,
      subtotalAmount: 25000,
      totalAmount: 25000,
      createdById: user.id,
    },
  });

  return {
    outletId: outlet.id,
    userId: user.id,
    orderId: order.id,
    inventoryItemId: item.id,
    menuItemId: menu.id,
  };
}

function cliArgs(fixture: Fixture, outletName: string, databaseName: string) {
  return [
    '--outlet',
    fixture.outletId,
    '--confirm-outlet-name',
    outletName,
    '--confirm-database',
    databaseName,
  ];
}

function runCli(args: string[], url: string) {
  return spawnSync(
    process.execPath,
    ['--import', 'tsx', 'src/cli/delete-test-outlet.ts', ...args],
    {
      cwd: apiDirectory,
      env: { ...process.env, DATABASE_URL: url },
      encoding: 'utf8',
    },
  );
}

postgresDescribe('delete-test-outlet CLI against PostgreSQL', () => {
  let admin: Client;
  let prisma: PrismaClient;
  let databaseName: string;
  let demo: Fixture;
  let real: Fixture;
  const demoName = 'Hallo.Kafein Demo Integration';
  const realName = 'Outlet Produksi Integration';

  beforeAll(async () => {
    if (!databaseUrl) return;
    databaseName = decodeURIComponent(
      new URL(databaseUrl).pathname.replace(/^\//, ''),
    );

    admin = new Client({ connectionString: databaseUrl });
    await admin.connect();
    const existing = await admin.query<{ table: string | null }>(
      "SELECT to_regclass('public.orders') AS table",
    );
    if (!existing.rows[0]?.table) {
      // Migration analytics.* memakai CREATE SCHEMA IF NOT EXISTS tetapi CREATE
      // TABLE tanpa IF NOT EXISTS, jadi sisa run sebelumnya harus dibuang dulu.
      await admin.query('DROP SCHEMA IF EXISTS analytics CASCADE');
      const prismaCli = path.resolve(
        apiDirectory,
        '../../node_modules/prisma/build/index.js',
      );
      execFileSync(
        process.execPath,
        [prismaCli, 'migrate', 'deploy', '--config', 'prisma.config.ts'],
        {
          cwd: apiDirectory,
          env: { ...process.env, DATABASE_URL: databaseUrl },
          stdio: 'pipe',
        },
      );
    }

    prisma = new PrismaClient({
      adapter: new PrismaPg({ connectionString: databaseUrl }),
    });
    await prisma.$connect();

    demo = await createFixture(prisma, {
      name: demoName,
      codePrefix: 'DEMO-SCN',
      orderKey: `forecast-scenario-v1:${randomUUID()}:order:2026-10-01`,
    });
    real = await createFixture(prisma, {
      name: realName,
      codePrefix: 'REAL',
      orderKey: `kasir-${Date.now()}-integration`,
    });
  });

  afterAll(async () => {
    if (!databaseUrl) return;
    try {
      if (prisma) {
        if (real) {
          await prisma.$transaction(async (tx) => {
            for (const entry of OUTLET_TABLE_DELETE_ORDER) {
              await tx.$executeRawUnsafe(deletionSql(entry), real.outletId);
            }
            await tx.outlet.deleteMany({ where: { id: real.outletId } });
          });
        }
        if (demo) {
          // Demo outlet seharusnya sudah terhapus; ini jaring bila sebuah test
          // berhenti sebelum langkah --apply.
          await prisma.$transaction(async (tx) => {
            for (const entry of OUTLET_TABLE_DELETE_ORDER) {
              await tx.$executeRawUnsafe(deletionSql(entry), demo.outletId);
            }
            await tx.outlet.deleteMany({ where: { id: demo.outletId } });
          });
        }
        await prisma.$disconnect();
      }
    } finally {
      await admin?.end();
    }
  });

  it('runs a dry run that lists the outlet and deletes nothing', () => {
    const result = runCli(cliArgs(demo, demoName, databaseName), databaseUrl!);

    expect(result.status).toBe(0);
    expect(result.stdout).toContain('Mode       : DRY RUN');
    expect(result.stdout).toContain(demoName);
    expect(result.stdout).toContain('DRY RUN: tidak ada yang dihapus');
  });

  it('refuses a real outlet and leaves every row in place', async () => {
    const result = runCli(
      [...cliArgs(real, realName, databaseName), '--apply'],
      databaseUrl!,
    );

    expect(result.status).toBe(1);
    expect(result.stderr).toContain('bukan outlet demo');
    expect(await prisma.outlet.count({ where: { id: real.outletId } })).toBe(1);
    expect(
      await prisma.order.count({ where: { outletId: real.outletId } }),
    ).toBe(1);
    expect(
      await prisma.menuItem.count({ where: { outletId: real.outletId } }),
    ).toBe(1);
    expect(
      await prisma.inventoryItem.count({
        where: { outletId: real.outletId },
      }),
    ).toBe(1);
    expect(
      await prisma.user.count({ where: { outletId: real.outletId } }),
    ).toBe(1);
  });

  it('refuses a demo outlet that holds rows in a table the seed never writes', async () => {
    await prisma.supplier.create({
      data: {
        outletId: demo.outletId,
        code: 'REAL-SUPPLIER',
        name: 'Supplier non-demo',
      },
    });

    const result = runCli(
      [...cliArgs(demo, demoName, databaseName), '--apply'],
      databaseUrl!,
    );

    expect(result.status).toBe(1);
    expect(result.stdout).toContain('suppliers: 1 baris');
    expect(await prisma.outlet.count({ where: { id: demo.outletId } })).toBe(1);
    expect(
      await prisma.supplier.count({ where: { outletId: demo.outletId } }),
    ).toBe(1);

    await prisma.supplier.deleteMany({ where: { outletId: demo.outletId } });
  });

  it('deletes the demo outlet end to end and leaves the other outlet intact', async () => {
    const result = runCli(
      [...cliArgs(demo, demoName, databaseName), '--apply'],
      databaseUrl!,
    );

    expect(result.status).toBe(0);
    expect(result.stdout).toContain('Penghapusan selesai');

    expect(await prisma.outlet.count({ where: { id: demo.outletId } })).toBe(0);
    for (const [label, count] of [
      [
        'orders',
        await prisma.order.count({ where: { outletId: demo.outletId } }),
      ],
      [
        'order_lines',
        await prisma.orderLine.count({ where: { outletId: demo.outletId } }),
      ],
      [
        'recipe_lines',
        await prisma.recipeLine.count({ where: { outletId: demo.outletId } }),
      ],
      [
        'inventory_items',
        await prisma.inventoryItem.count({
          where: { outletId: demo.outletId },
        }),
      ],
      [
        'menu_items',
        await prisma.menuItem.count({ where: { outletId: demo.outletId } }),
      ],
      [
        'users',
        await prisma.user.count({ where: { outletId: demo.outletId } }),
      ],
    ] as [string, number][]) {
      expect(`${label}=${count}`).toBe(`${label}=0`);
    }

    expect(await prisma.outlet.count({ where: { id: real.outletId } })).toBe(1);
    expect(
      await prisma.order.count({ where: { outletId: real.outletId } }),
    ).toBe(1);
    expect(
      await prisma.recipeLine.count({ where: { outletId: real.outletId } }),
    ).toBe(1);
    expect(
      await prisma.menuItem.count({ where: { outletId: real.outletId } }),
    ).toBe(1);
    expect(
      await prisma.inventoryItem.count({
        where: { outletId: real.outletId },
      }),
    ).toBe(1);
    expect(
      await prisma.user.count({ where: { outletId: real.outletId } }),
    ).toBe(1);
  });
});
