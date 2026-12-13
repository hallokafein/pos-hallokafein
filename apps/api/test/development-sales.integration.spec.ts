import { execFileSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import path from 'node:path';
import { Client } from 'pg';
import { PrismaPg } from '@prisma/adapter-pg';
import { Prisma, PrismaClient } from '../src/generated/prisma/client.js';
import { DevelopmentService } from '../src/development/development.service.js';
import type { InventoryService } from '../src/inventory/inventory.service.js';
import type { PrismaService } from '../src/prisma/prisma.service.js';

const databaseUrl = process.env.POSTGRES_TEST_DATABASE_URL;
const postgresDescribe = databaseUrl ? describe : describe.skip;

/// Migrasi mentah membuat tabel di skema aktif, jadi tiap uji memakai database
/// sementara sendiri, bukan skema terpisah.
function withDatabase(url: string, database: string) {
  const parsed = new URL(url);
  parsed.pathname = `/${database}`;
  parsed.searchParams.delete('schema');
  return parsed.toString();
}

postgresDescribe('DevelopmentService sales totals', () => {
  let database: string;
  let schemaUrl: string;
  let admin: Client;
  let prisma: PrismaClient;
  let service: DevelopmentService;
  let outletId: string;
  let developmentId: string;
  let menuItemId: string;

  beforeAll(async () => {
    if (!databaseUrl) return;
    database = `pos_rd_${randomUUID().replaceAll('-', '')}`;
    schemaUrl = withDatabase(databaseUrl, database);
    admin = new Client({ connectionString: databaseUrl });
    await admin.connect();
    await admin.query(`CREATE DATABASE "${database}"`);

    const prismaCli = path.resolve(
      process.cwd(),
      '../../node_modules/prisma/build/index.js',
    );
    execFileSync(
      process.execPath,
      [prismaCli, 'migrate', 'deploy', '--config', 'prisma.config.ts'],
      {
        cwd: process.cwd(),
        env: { ...process.env, DATABASE_URL: schemaUrl },
        stdio: 'pipe',
      },
    );

    prisma = new PrismaClient({
      adapter: new PrismaPg({ connectionString: schemaUrl }),
    });
    await prisma.$connect();
    service = new DevelopmentService(
      prisma as unknown as PrismaService,
      {} as InventoryService,
    );

    const outlet = await prisma.outlet.create({
      data: { name: 'Sales integration outlet' },
    });
    outletId = outlet.id;
    const menuItem = await prisma.menuItem.create({
      data: {
        outletId,
        code: 'rnd-sales-latte',
        name: 'RnD sales latte',
        category: 'Coffee',
        description: '',
        price: new Prisma.Decimal(10000),
      },
    });
    menuItemId = menuItem.id;
    const development = await prisma.menuDevelopment.create({
      data: {
        outletId,
        name: 'Draf penjualan',
        status: 'APPROVED',
        menuItemId,
        approvedAt: new Date('2026-12-01T00:00:00Z'),
      },
    });
    developmentId = development.id;

    let day = 0;
    const order = async (
      quantity: number,
      options?: { isVoid?: boolean; refundQuantity?: number },
    ) => {
      day += 1;
      const row = await prisma.order.create({
        data: {
          outletId,
          idempotencyKey: `sales-${randomUUID()}`,
          idempotencyHash: 'hash',
          paymentMethod: 'CASH',
          localDay: `2026-12-0${day}`,
          localHour: 10,
          subtotalAmount: quantity * 10000,
          totalAmount: quantity * 10000,
        },
      });
      const line = await prisma.orderLine.create({
        data: {
          orderId: row.id,
          outletId,
          productId: 'rnd-sales-latte',
          menuItemId,
          name: 'RnD sales latte',
          quantity,
          unitPrice: 10000,
          total: quantity * 10000,
          options: [],
        },
      });
      if (options?.isVoid) {
        await prisma.orderFinancialEvent.create({
          data: {
            outletId,
            orderId: row.id,
            type: 'VOID',
            amount: 0,
            reason: 'Uji integrasi',
            idempotencyKey: `event-${randomUUID()}`,
          },
        });
      }
      if (options?.refundQuantity) {
        // Refund sebagian: hanya 1 porsi yang dikembalikan.
        await prisma.orderFinancialEvent.create({
          data: {
            outletId,
            orderId: row.id,
            type: 'REFUND',
            amount: options.refundQuantity * 10000,
            reason: 'Uji integrasi',
            idempotencyKey: `event-${randomUUID()}`,
            allocations: [
              {
                orderLineId: line.id,
                quantity: options.refundQuantity,
                amount: options.refundQuantity * 10000,
              },
            ],
          },
        });
      }
    };

    await order(2);
    await order(5, { isVoid: true });
    await order(4, { refundQuantity: 1 });
  }, 180_000);

  afterAll(async () => {
    if (prisma) await prisma.$disconnect();
    if (admin) {
      if (database) {
        await admin.query(`DROP DATABASE IF EXISTS "${database}" WITH (FORCE)`);
      }
      await admin.end();
    }
  });

  it('tidak menghitung pesanan void dan hanya mengurangi porsi refund', async () => {
    const rows = await service.list(outletId);
    const row = rows.find((item) => item.id === developmentId);

    // 2 porsi bersih + 4 porsi dengan 1 porsi di-refund. Pesanan void (5) hilang.
    expect(row?.soldQuantity).toBe(5);
    expect(row?.soldRevenue).toBe(50000);
  });
});
