import { jest } from '@jest/globals';
import ExcelJS from 'exceljs';
import { Prisma } from '../generated/prisma/client.js';
import type { PrismaService } from '../prisma/prisma.service.js';
import { StockUsageReportService } from './stock-usage-report.service.js';

const OUTLET_ID = '11111111-1111-4111-8111-111111111111';
const ORDER_ID = '22222222-2222-4222-8222-222222222222';
const LINE_ID = '33333333-3333-4333-8333-333333333333';
const MOVEMENT_ID = '44444444-4444-4444-8444-444444444444';
const EVENT_ID = '55555555-5555-4555-8555-555555555555';
const START = new Date('2026-10-05T00:00:00.000Z');
const END_EXCLUSIVE = new Date('2026-10-07T00:00:00.000Z');

describe('StockUsageReportService', () => {
  const makeDatabase = () => {
    const movement = {
      id: MOVEMENT_ID,
      outletId: OUTLET_ID,
      inventoryItemId: 'beans-id',
      kind: 'SALE_CONSUMPTION',
      inventoryItem: {
        id: 'beans-id',
        outletId: OUTLET_ID,
        code: 'beans',
        name: 'Biji kopi saat ini',
        category: 'Kopi',
        baseUnit: 'GRAM',
        onHand: new Prisma.Decimal('840'),
        reorderLevel: new Prisma.Decimal('200'),
        averageUnitCost: new Prisma.Decimal('0.15'),
      },
      orderLineId: LINE_ID,
      orderLine: {
        id: LINE_ID,
        productId: 'latte',
        name: 'Latte saat transaksi',
        categorySnapshot: 'Kopi',
        quantity: 2,
        recipeSnapshotKnown: true,
        transactionComponents: [
          {
            inventoryItemId: 'beans-id',
            totalQuantity: new Prisma.Decimal('36'),
          },
        ],
        recipeSnapshot: [
          {
            inventoryItemId: 'beans-id',
            code: 'beans',
            name: 'Biji kopi historis',
            baseUnit: 'GRAM',
            quantity: '18',
          },
        ],
        order: {
          id: ORDER_ID,
          idempotencyKey: 'order-key',
          createdAt: new Date('2026-10-05T18:30:00.000Z'),
          serverReceivedAt: new Date('2026-10-06T02:00:00.000Z'),
        },
      },
      createdAt: new Date('2026-10-05T18:31:00.000Z'),
      quantityDelta: new Prisma.Decimal('-36'),
      unitCostSnapshot: new Prisma.Decimal('0.12'),
      valueDelta: new Prisma.Decimal('-4.32'),
    };
    const order = {
      id: ORDER_ID,
      outletId: OUTLET_ID,
      idempotencyKey: 'order-key',
      createdAt: new Date('2026-10-05T18:30:00.000Z'),
      serverReceivedAt: new Date('2026-10-06T02:00:00.000Z'),
      fulfillmentStatus: 'COMPLETED',
      paymentMethod: 'QRIS',
      currency: 'IDR',
      subtotalAmount: 56000,
      discountAmount: 0,
      serviceCharge: 0,
      taxAmount: 6160,
      roundingAdjustment: -160,
      totalAmount: 62000,
      amountReceived: null,
      changeAmount: null,
      lines: [
        {
          id: LINE_ID,
          productId: 'latte',
          name: 'Latte saat transaksi',
          categorySnapshot: 'Kopi',
          quantity: 2,
          unitPrice: 28000,
          discountAmount: 0,
          total: 56000,
          options: ['Panas'],
          hppSnapshot: 8500,
        },
      ],
    };
    const menu = {
      id: 'menu-id',
      outletId: OUTLET_ID,
      code: 'latte',
      name: 'Latte master terkini',
      category: 'Minuman',
      price: new Prisma.Decimal('28000'),
      status: 'ACTIVE',
      modifierGroups: [
        { id: 'temperature', options: [{ id: 'hot', name: 'Panas' }] },
      ],
    };
    const inventoryItem = {
      ...movement.inventoryItem,
      name: 'Biji kopi saat ini',
      quantityDelta: movement.quantityDelta,
      valueDelta: movement.valueDelta,
    };
    const db = {
      outlet: {
        findUniqueOrThrow: jest.fn(async () => ({
          id: OUTLET_ID,
          name: 'Kafe',
          timezone: 'Asia/Jakarta',
        })),
      },
      menuItem: {
        findMany: jest.fn(async () => [
          menu,
          {
            ...menu,
            id: 'menu-without-recipe',
            code: 'tea',
            name: 'Menu tanpa resep',
          },
        ]),
      },
      inventoryItem: { findMany: jest.fn(async () => [inventoryItem]) },
      inventoryRecipe: {
        findMany: jest.fn(async () => [
          {
            id: 'recipe-id',
            outletId: OUTLET_ID,
            menuItemId: 'menu-id',
            name: 'Resep latte terkini',
            menuItem: menu,
            lines: [
              {
                modifierId: '',
                quantity: new Prisma.Decimal('20'),
                inventoryItem,
              },
              {
                modifierId: 'hot',
                quantity: new Prisma.Decimal('5'),
                inventoryItem: {
                  ...inventoryItem,
                  code: 'milk',
                  name: 'Susu',
                  baseUnit: 'MILLILITER',
                  averageUnitCost: new Prisma.Decimal('0.02'),
                },
              },
            ],
            sizes: [
              {
                id: 'size-large',
                name: 'Large',
                sortOrder: 0,
                isActive: true,
                lines: [
                  {
                    quantity: new Prisma.Decimal('2'),
                    inventoryItem: inventoryItem,
                    componentRecipe: null,
                  },
                  {
                    quantity: new Prisma.Decimal('2'),
                    inventoryItem: null,
                    componentRecipe: {
                      name: 'Susu segar',
                      lines: [
                        {
                          modifierId: '',
                          quantity: new Prisma.Decimal('50'),
                          inventoryItem: {
                            ...inventoryItem,
                            code: 'milk',
                            name: 'Susu',
                            baseUnit: 'MILLILITER',
                            averageUnitCost: new Prisma.Decimal('0.02'),
                          },
                        },
                      ],
                    },
                  },
                ],
              },
            ],
          },
        ]),
      },
      order: { findMany: jest.fn(async () => [order]) },
      purchaseOrder: { findMany: jest.fn(async () => []) },
      holidayCalendar: { findMany: jest.fn(async () => []) },
      operatingExpense: { findMany: jest.fn(async () => []) },
      menuAvailabilityEvent: { findMany: jest.fn(async () => []) },
      menuPriceHistory: { findMany: jest.fn(async () => []) },
      menuRecipeVersion: { findMany: jest.fn(async () => []) },
      stockMovement: { findMany: jest.fn(async () => [movement]) },
      orderFinancialEvent: {
        findMany: jest.fn(async () => [
          {
            id: EVENT_ID,
            idempotencyKey: 'refund-key',
            orderId: ORDER_ID,
            order: { id: ORDER_ID, idempotencyKey: 'order-key' },
            type: 'REFUND',
            amount: 10000,
            currency: 'IDR',
            reason: 'Pesanan salah',
            paymentMethod: 'QRIS',
            allocations: [{ orderLineId: LINE_ID, quantity: 1 }],
            occurredAt: new Date('2026-10-06T03:00:00.000Z'),
          },
        ]),
      },
    };
    return { db, order, movement };
  };

  it('exports readable sheets with distinct current, historical, UTC, and local values', async () => {
    const { db } = makeDatabase();
    const service = new StockUsageReportService(db as unknown as PrismaService);
    const bytes = await service.export(OUTLET_ID);
    const workbook = new ExcelJS.Workbook();
    await workbook.xlsx.load(bytes as never);

    expect(workbook.worksheets.map((sheet) => sheet.name)).toEqual([
      'Ringkasan',
      'Bahan Baku',
      'Resep Menu',
      'Penjualan',
      'Rincian Penjualan',
      'Pemakaian Bahan',
      'Refund-Void',
      'Pembelian',
      'Hari Khusus',
      'Biaya Operasional',
      'Rekonsiliasi Stok',
      'Ketersediaan Menu',
      'Riwayat Harga',
      'Versi Resep',
    ]);
    expect(
      workbook.worksheets.every((sheet) => sheet.state === 'visible'),
    ).toBe(true);
    expect(workbook.getWorksheet('KamusData')).toBeUndefined();

    const summary = workbook.getWorksheet('Ringkasan')!;
    expect(summary.getRow(2).getCell(2).value).toBe('Kafe');
    expect(summary.getColumn(2).values).toContain('Semua histori tersedia');

    const inventory = workbook.getWorksheet('Bahan Baku')!;
    expect(inventory.getRow(2).values).toEqual([
      undefined,
      'Biji kopi saat ini',
      'beans',
      'Kopi',
      'g',
      840,
      200,
      0.15,
      36,
      4.32,
    ]);

    const recipes = workbook.getWorksheet('Resep Menu')!;
    expect(recipes.getRow(1).getCell(1).value).toBe('Nama menu');
    expect(recipes.getRow(1).getCell(6).value).toBe('Nama bahan baku');
    expect(recipes.getRow(2).getCell(1).value).toBe('Latte master terkini');
    expect(recipes.getRow(2).getCell(6).value).toBe('Biji kopi saat ini');
    expect(recipes.getRow(2).getCell(9).value).toBe(20);
    expect(recipes.getRow(2).getCell(12).value).toContain('Estimasi biaya');
    expect(recipes.getRow(3).getCell(10).value).toBe('Panas');
    expect(recipes.getRow(3).getCell(11).value).toBe(0.1);

    expect(recipes.getRow(4).getCell(10).value).toBe('Ukuran Large');
    expect(recipes.getRow(4).getCell(6).value).toBe('Biji kopi saat ini');
    expect(recipes.getRow(4).getCell(9).value).toBe(2);
    expect(recipes.getRow(4).getCell(11).value).toBe(0.3);
    expect(recipes.getRow(5).getCell(6).value).toBe('Susu (subresep Susu segar)');
    expect(recipes.getRow(5).getCell(9).value).toBe(100);
    expect(recipes.getRow(5).getCell(11).value).toBe(2);

    expect(recipes.getRow(6).getCell(1).value).toBe('Menu tanpa resep');
    expect(recipes.getRow(6).getCell(12).value).toBe('Belum ada resep master.');

    const sales = workbook.getWorksheet('Penjualan')!;
    expect(sales.getRow(2).getCell(3).value).toBe('2026-10-05T18:30:00.000Z');
    expect(sales.getRow(2).getCell(4).value).toBe('2026-10-06T01:30:00');
    expect(sales.getRow(2).getCell(5).value).toBe('Asia/Jakarta');
    expect(sales.getRow(2).getCell(6).value).toBe('2026-10-06');
    expect(sales.getRow(2).getCell(7).value).toBe(1);
    expect(sales.getRow(2).getCell(9).value).toBe('2026-10-06T02:00:00.000Z');
    expect(sales.getRow(2).getCell(11).value).toBe('QRIS · dicatat');
    expect(sales.getRow(2).getCell(17).value).toBe(-160);
    expect(sales.getRow(2).getCell(18).value).toBe(62000);

    const saleLines = workbook.getWorksheet('Rincian Penjualan')!;
    expect(saleLines.getRow(2).getCell(4).value).toBe('Latte saat transaksi');
    expect(saleLines.getRow(2).getCell(7).value).toBe(2);
    expect(saleLines.getRow(2).getCell(17).value).toBe(8500);

    const usage = workbook.getWorksheet('Pemakaian Bahan')!;
    expect(usage.getRow(2).getCell(1).value).toBe('2026-10-05T18:31:00.000Z');
    expect(usage.getRow(2).getCell(6).value).toBe('Biji kopi saat ini');
    expect(usage.getRow(2).getCell(8).value).toBe('SALE_CONSUMPTION');
    expect(usage.getRow(2).getCell(10).value).toBe('Ya');
    expect(usage.getRow(2).getCell(11).value).toBe(36);
    expect(usage.getRow(2).getCell(13).value).toBe(0.12);
    expect(usage.getRow(2).getCell(14).value).toBe(4.32);

    const reconciliation = workbook.getWorksheet('Rekonsiliasi Stok')!;
    expect(reconciliation.getRow(1).getCell(13).value).toBe(
      'Nilai waste tercatat (Rp)',
    );
    expect(reconciliation.getRow(2).getCell(6).value).toBe('Ya');
    expect(reconciliation.getRow(2).getCell(8).value).toBe(0);
    expect(reconciliation.getRow(2).getCell(13).value).toBe(0);

    const events = workbook.getWorksheet('Refund-Void')!;
    expect(events.getRow(2).getCell(1).value).toBe('2026-10-06T03:00:00.000Z');
    expect(events.getRow(2).getCell(6).value).toBe('Refund dicatat');
    expect(events.getRow(2).getCell(12).value).toContain('bukan bukti dana');
  });

  it('filters histories by inclusive UTC dates and keeps current snapshots unfiltered', async () => {
    const { db } = makeDatabase();
    const service = new StockUsageReportService(db as unknown as PrismaService);
    await service.export(OUTLET_ID, { from: '2026-10-05', to: '2026-10-06' });

    const expectedUtcRange = { gte: START, lt: END_EXCLUSIVE };
    expect(db.order.findMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: { outletId: OUTLET_ID, createdAt: expectedUtcRange },
      }),
    );
    expect(db.stockMovement.findMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: {
          outletId: OUTLET_ID,
          kind: { in: ['SALE_CONSUMPTION', 'WASTE', 'ADJUSTMENT', 'RECEIPT'] },
          createdAt: expectedUtcRange,
        },
      }),
    );
    expect(db.orderFinancialEvent.findMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: { outletId: OUTLET_ID, occurredAt: expectedUtcRange },
      }),
    );
    expect(db.inventoryItem.findMany).toHaveBeenCalledWith(
      expect.objectContaining({ where: { outletId: OUTLET_ID } }),
    );
    expect(db.inventoryRecipe.findMany).toHaveBeenCalledWith(
      expect.objectContaining({ where: { outletId: OUTLET_ID } }),
    );
  });

  it.each([
    [{ from: '2026-10-05' }, 'Tanggal mulai dan tanggal akhir'],
    [{ to: '2026-10-06' }, 'Tanggal mulai dan tanggal akhir'],
    [{ from: '2026-02-30', to: '2026-03-01' }, 'bukan tanggal UTC yang valid'],
    [{ from: '2026-10-07', to: '2026-10-06' }, 'tidak boleh setelah'],
    [{ from: '2026-10-05T00:00:00Z', to: '2026-10-06' }, 'YYYY-MM-DD'],
  ])(
    'rejects invalid range %# before querying data',
    async (range, message) => {
      const { db } = makeDatabase();
      const service = new StockUsageReportService(
        db as unknown as PrismaService,
      );
      await expect(service.export(OUTLET_ID, range)).rejects.toThrow(message);
      expect(db.outlet.findUniqueOrThrow).not.toHaveBeenCalled();
    },
  );
});
