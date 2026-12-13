import { execFileSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import path from 'node:path';
import { Client } from 'pg';
import { PrismaPg } from '@prisma/adapter-pg';
import { Prisma, PrismaClient } from '../src/generated/prisma/client.js';
import { ForecastingDataService } from '../src/forecasting-data/forecasting-data.service.js';
import { InventoryService } from '../src/inventory/inventory.service.js';
import { MonthlyStocktakeService } from '../src/inventory/monthly-stocktake.service.js';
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

function previousPeriod(now = new Date()): string {
  const date = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 1));
  date.setUTCMonth(date.getUTCMonth() - 1);
  return date.toISOString().slice(0, 7);
}

postgresDescribe('Penerimaan barang, purchase order, dan stocktake', () => {
  let database: string;
  let admin: Client;
  let prisma: PrismaClient;
  let inventory: InventoryService;
  let forecasting: ForecastingDataService;
  let stocktakes: MonthlyStocktakeService;
  let outletId: string;
  let userId: string;
  let supplierId: string;
  let beansId: string;
  let cupsId: string;

  beforeAll(async () => {
    if (!databaseUrl) return;
    database = `pos_recv_${randomUUID().replaceAll('-', '')}`;
    const schemaUrl = withDatabase(databaseUrl, database);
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
    const prismaService = prisma as unknown as PrismaService;
    inventory = new InventoryService(prismaService);
    forecasting = new ForecastingDataService(prismaService);
    stocktakes = new MonthlyStocktakeService(prismaService);

    const outlet = await prisma.outlet.create({
      data: { name: 'Outlet uji penerimaan', timezone: 'Asia/Jakarta' },
    });
    outletId = outlet.id;
    const owner = await prisma.user.create({
      data: {
        outletId,
        name: 'Owner uji',
        email: `owner-${randomUUID()}@example.test`,
        passwordHash: 'scrypt$salt$hash',
        ownerPinHash: 'scrypt$salt$pin',
        role: 'OWNER',
      },
    });
    userId = owner.id;
    const supplier = await prisma.supplier.create({
      data: {
        outletId,
        code: 'SUP-UJI',
        name: 'PT Pemasok Uji',
        phone: '0812-0000-0000',
      },
    });
    supplierId = supplier.id;
    const beans = await prisma.inventoryItem.create({
      data: {
        outletId,
        code: 'UJI-BEANS',
        name: 'Biji Kopi Uji',
        category: 'Biji Kopi',
        type: 'FOOD',
        baseUnit: 'GRAM',
        onHand: new Prisma.Decimal(0),
        reorderLevel: new Prisma.Decimal(1000),
        averageUnitCost: new Prisma.Decimal(190),
      },
    });
    beansId = beans.id;
    // Satuan utuh sering berisi pecahan sisa pembulatan resep.
    const cups = await prisma.inventoryItem.create({
      data: {
        outletId,
        code: 'UJI-CUP',
        name: 'Cup Uji',
        category: 'Kemasan',
        type: 'PACKAGING',
        baseUnit: 'EACH',
        onHand: new Prisma.Decimal('176.72'),
        reorderLevel: new Prisma.Decimal(50),
        averageUnitCost: new Prisma.Decimal(950),
      },
    });
    cupsId = cups.id;

    // Saldo awal sebelum periode uji. Gerakan ini menjadi dasar biaya saat
    // stocktake menghitung selisih stok.
    const openingAt = new Date(Date.now() - 70 * 24 * 60 * 60 * 1000);
    for (const opening of [
      { id: beansId, quantity: 1000, cost: 190 },
      { id: cupsId, quantity: 200, cost: 950 },
    ]) {
      await prisma.stockMovement.create({
        data: {
          outletId,
          inventoryItemId: opening.id,
          kind: 'RECEIPT',
          quantityDelta: new Prisma.Decimal(opening.quantity),
          unitCostSnapshot: new Prisma.Decimal(opening.cost),
          valueDelta: new Prisma.Decimal(opening.quantity * opening.cost),
          idempotencyKey: `opening-${opening.id}`,
          reason: 'Saldo awal uji',
          createdById: userId,
          createdAt: openingAt,
        },
      });
    }
    await prisma.inventoryItem.update({
      where: { id: beansId },
      data: { onHand: new Prisma.Decimal(1000) },
    });
    await prisma.inventoryItem.update({
      where: { id: cupsId },
      data: { onHand: new Prisma.Decimal('376.72') },
    });
  }, 180_000);

  afterAll(async () => {
    if (prisma) await prisma.$disconnect();
    if (admin) {
      if (database) {
        await admin.query(`DROP DATABASE IF EXISTS "${database}"`);
      }
      await admin.end();
    }
  });

  it('membuat penerimaan barang tanpa error outletId', async () => {
    const receipt = await inventory.receiveGoods(outletId, userId, {
      idempotencyKey: `rcv-${randomUUID()}`,
      supplierId,
      reference: 'SJ-UJI-1',
      lines: [{ inventoryItemId: beansId, quantity: 1000, unitCost: 190 }],
    });

    expect(receipt.reference).toBe('SJ-UJI-1');
    expect(receipt.lines).toHaveLength(1);
    expect(receipt.lines[0].quantity.toString()).toBe('1000');
    const item = await prisma.inventoryItem.findUniqueOrThrow({
      where: { id: beansId },
    });
    expect(item.onHand.toString()).toBe('2000');
    const movement = await prisma.stockMovement.findFirstOrThrow({
      where: {
        outletId,
        inventoryItemId: beansId,
        kind: 'RECEIPT',
        goodsReceiptId: receipt.id,
      },
    });
    expect(movement.goodsReceiptId).toBe(receipt.id);
    expect(movement.reason).toBeNull();
  });

  it('membuat purchase order dengan baris barang', async () => {
    const order = await forecasting.createPurchaseOrder(outletId, userId, {
      idempotencyKey: `po-${randomUUID()}`,
      supplierId,
      orderNumber: 'PO-UJI-1',
      expectedAt: '2026-12-20',
      lines: [{ inventoryItemId: beansId, quantity: 2000, unitCost: 192 }],
    });

    expect(order.status).toBe('DRAFT');
    expect(order.orderNumber).toBe('PO-UJI-1');
    expect(order.lines).toHaveLength(1);
    expect(order.lines[0].quantityOrdered.toString()).toBe('2000');
  });

  it('menghitung dan menyetujui stocktake termasuk bahan satuan utuh', async () => {
    const periodKey = previousPeriod();
    const draft = await stocktakes.create(outletId, userId, {
      periodKey,
      kind: 'MONTHLY',
    });
    expect(draft.status).toBe('DRAFT');
    expect(draft.lines).toHaveLength(2);

    const beansLine = draft.lines.find(
      (line) => line.inventoryItemId === beansId,
    )!;
    const cupsLine = draft.lines.find(
      (line) => line.inventoryItemId === cupsId,
    )!;

    // Penerimaan barang terjadi setelah cutoff, jadi saldo cutoff 1000 gram.
    await stocktakes.updateCount(outletId, userId, draft.id, beansId, {
      physicalQuantity: Number(beansLine.bookQuantity),
    });
    // 377 diterima walau buku stok 376,72 cup.
    await stocktakes.updateCount(outletId, userId, draft.id, cupsId, {
      physicalQuantity: 377,
    });

    const approved = await stocktakes.approve(outletId, userId, draft.id);
    expect(approved.status).toBe('APPROVED');

    const beans = await prisma.inventoryItem.findUniqueOrThrow({
      where: { id: beansId },
    });
    // 1000 saldo awal + 1000 dari penerimaan tetap utuh.
    expect(beans.onHand.toString()).toBe('2000');
    const cups = await prisma.inventoryItem.findUniqueOrThrow({
      where: { id: cupsId },
    });
    expect(cups.onHand.toString()).toBe('377');
  });
});
