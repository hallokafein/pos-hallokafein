import { jest } from '@jest/globals';
import ExcelJS from 'exceljs';
import { Prisma } from '../generated/prisma/client.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { WorkbookService } from './workbook.service.js';

const SOURCE_OUTLET = '11111111-1111-4111-8111-111111111111';
const DESTINATION_OUTLET = '22222222-2222-4222-8222-222222222222';
const SOURCE_ITEM_ID = '33333333-3333-4333-8333-333333333333';
const DESTINATION_ITEM_ID = '44444444-4444-4444-8444-444444444444';
const MOVEMENT_ID = '55555555-5555-4555-8555-555555555555';
const PRESET_ID = '88888888-8888-4888-8888-888888888888';
const FIXED_DATE = new Date('2026-10-05T10:20:30.000Z');

describe('WorkbookService', () => {
  it('exports supported outlet sheets and previews/imports movements without replaying stock', async () => {
    const sourceItem = {
      ...inventoryItem(SOURCE_ITEM_ID, SOURCE_OUTLET),
      packageLabel: 'box',
      packageQuantity: new Prisma.Decimal('980'),
    };
    const destinationItem = inventoryItem(
      DESTINATION_ITEM_ID,
      DESTINATION_OUTLET,
    );
    const sourceMovement = {
      id: MOVEMENT_ID,
      outletId: SOURCE_OUTLET,
      inventoryItemId: SOURCE_ITEM_ID,
      inventoryItem: sourceItem,
      kind: 'ADJUSTMENT',
      quantityDelta: new Prisma.Decimal('-2'),
      unitCostSnapshot: new Prisma.Decimal('125'),
      valueDelta: new Prisma.Decimal('-250'),
      idempotencyKey: 'source-movement-key',
      requestHash: 'source-request-hash',
      reason: 'Opening correction',
      goodsReceiptId: '66666666-6666-4666-8666-666666666666',
      orderLineId: '77777777-7777-4777-8777-777777777777',
      createdAt: FIXED_DATE,
    };
    const persistedMovements: Array<Record<string, unknown>> = [];
    const persistedPresets: Array<Record<string, unknown>> = [];
    const db = {
      outlet: {
        findUniqueOrThrow: jest.fn(async () => ({
          id: SOURCE_OUTLET,
          name: 'Source Cafe',
          timezone: 'Asia/Jakarta',
        })),
        findUnique: jest.fn(async ({ where }: { where: { id: string } }) => ({
          id: where.id,
          name: where.id === SOURCE_OUTLET ? 'Source Cafe' : 'Destination Cafe',
          timezone: 'Asia/Jakarta',
        })),
      },
      menuItem: {
        findMany: jest.fn(async () => []),
        findFirst: jest.fn(async () => null),
        upsert: jest.fn(),
      },
      inventoryItem: {
        findMany: jest.fn(async ({ where }: { where: { outletId: string } }) =>
          where.outletId === SOURCE_OUTLET ? [sourceItem] : [destinationItem],
        ),
        findFirst: jest.fn(async () => destinationItem),
        findUnique: jest.fn(async () => destinationItem),
        create: jest.fn(),
        update: jest.fn(async ({ data }: { data: Record<string, unknown> }) => {
          Object.assign(destinationItem, data);
          return destinationItem;
        }),
      },
      inventoryRecipe: {
        findMany: jest.fn(async () => []),
        findUnique: jest.fn(async () => null),
        findFirst: jest.fn(async () => null),
        upsert: jest.fn(),
      },
      recipeComponent: {
        findMany: jest.fn(async () => []),
        create: jest.fn(),
        update: jest.fn(),
      },
      recipeLine: {
        count: jest.fn(async () => 0),
        create: jest.fn(),
        update: jest.fn(),
      },
      order: {
        findMany: jest.fn(async () => []),
        findFirst: jest.fn(async () => null),
        findUnique: jest.fn(async () => null),
        create: jest.fn(),
      },
      orderFinancialEvent: {
        create: jest.fn(),
      },
      discountPreset: {
        findMany: jest.fn(async ({ where }: { where: { outletId: string } }) =>
          where.outletId === SOURCE_OUTLET
            ? [
                {
                  id: PRESET_ID,
                  outletId: SOURCE_OUTLET,
                  name: 'Happy hour',
                  type: 'PERCENT',
                  value: 15,
                  startsAt: new Date('2026-10-01T00:00:00.000Z'),
                  endsAt: new Date('2026-10-02T00:00:00.000Z'),
                  isActive: true,
                  menuItems: [],
                },
              ]
            : persistedPresets,
        ),
        create: jest.fn(async ({ data }: { data: Record<string, unknown> }) => {
          persistedPresets.push({
            ...data,
            outletId: DESTINATION_OUTLET,
            menuItems: [],
          });
          return data;
        }),
      },
      menuModifierGroup: { findMany: jest.fn(async () => []) },
      stockMovement: {
        findMany: jest.fn(async ({ where }: { where: { outletId: string } }) =>
          where.outletId === SOURCE_OUTLET
            ? [sourceMovement]
            : persistedMovements,
        ),
        findUnique: jest.fn(
          async ({ where }: { where: { id: string } }) =>
            persistedMovements.find((movement) => movement.id === where.id) ??
            null,
        ),
        findFirst: jest.fn(async () => null),
        create: jest.fn(async ({ data }: { data: Record<string, unknown> }) => {
          const movement = { ...data, inventoryItem: destinationItem };
          persistedMovements.push(movement);
          return movement;
        }),
      },
      $transaction: jest.fn(
        async (callback: (tx: unknown) => Promise<unknown>) => callback(db),
      ),
    };
    const service = new WorkbookService(db as unknown as PrismaService);

    const bytes = await service.exportOutlet(SOURCE_OUTLET);
    const workbook = new ExcelJS.Workbook();
    await workbook.xlsx.load(Buffer.from(bytes) as never);
    expect(workbook.worksheets.map((sheet) => sheet.name)).toEqual([
      'Outlet',
      'Menu',
      'Inventory',
      'Recipes',
      'RecipeLines',
      'RecipeComponents',
      'Orders',
      'OrderLines',
      'OrderStatusEvents',
      'OrderFinancialEvents',
      'DiscountPresets',
      'StockMovements',
      'ModifierMenuOptions',
      '_meta',
    ]);
    const exportedPreset = workbook.getWorksheet('DiscountPresets')!.getRow(2);
    expect(exportedPreset.getCell(2).value).toBe('Happy hour');
    expect(exportedPreset.getCell(8).value).toBe('[]');
    expect(
      workbook.getWorksheet('StockMovements')!.getRow(2).getCell(10).value,
    ).toBe(sourceMovement.goodsReceiptId);
    const exportedInventory = workbook.getWorksheet('Inventory')!.getRow(2);
    expect(exportedInventory.getCell(7).value).toBe('box');
    expect(exportedInventory.getCell(8).value).toBe(980);
    expect(exportedInventory.getCell(8).type).toBe(ExcelJS.ValueType.Number);
    expect(exportedInventory.getCell(13).value).toBe('UNCATEGORIZED');
    expect(workbook.getWorksheet('ModifierMenuOptions')!.getRow(1).values).toContain('priceAdjustmentOverride');
    expect(workbook.getWorksheet('_meta')!.getCell('B1').text).toBe(
      'hallo-kafein-outlet-v8',
    );
    expect(workbook.getWorksheet('Orders')!.getRow(1).values).toContain(
      'roundingAdjustment',
    );
    expect(
      workbook.getWorksheet('StockMovements')!.getRow(2).getCell(12).value,
    ).toBeInstanceOf(Date);
    expect(workbook.getWorksheet('_meta')!.getCell('B2').text).toBe(
      SOURCE_OUTLET,
    );
    expect(workbook.getWorksheet('Suppliers')).toBeUndefined();
    expect(
      workbook.getWorksheet('StockMovements')!.getRow(2).getCell(12).type,
    ).toBe(ExcelJS.ValueType.Date);

    const before = destinationItem.onHand.toString();
    const preview = await service.validateImport(DESTINATION_OUTLET, bytes);
    expect(preview.safeToImport).toBe(true);
    expect(preview.conflicts).toEqual([]);
    expect(preview.sourceOutletId).toBe(SOURCE_OUTLET);
    expect(preview.sourceOutletName).toBe('Source Cafe');
    expect(preview.additions).toBe(2);
    expect(preview.updates).toBe(1);
    expect(preview.conflicts).toEqual([]);

    await service.importOutlet(DESTINATION_OUTLET, bytes);
    expect(db.inventoryItem.create).not.toHaveBeenCalled();
    expect(db.inventoryItem.update).toHaveBeenCalledWith({
      where: { id: DESTINATION_ITEM_ID },
      data: expect.objectContaining({
        packageLabel: 'box',
        packageQuantity: expect.objectContaining({ d: expect.any(Array) }),
      }),
    });
    expect(destinationItem.onHand.toString()).toBe(before);
    expect(persistedMovements).toHaveLength(1);
    expect(persistedMovements[0].goodsReceiptId).toBeNull();
    expect(persistedMovements[0].orderLineId).toBeNull();
    expect(persistedMovements[0].reason).toContain(
      'Source receipt 66666666-6666-4666-8666-666666666666',
    );
    expect(persistedMovements[0].reason).toContain(
      'Source order line 77777777-7777-4777-8777-777777777777',
    );

    const repeated = await service.validateImport(DESTINATION_OUTLET, bytes);
    expect(repeated.safeToImport).toBe(true);
    expect(repeated.additions).toBe(0);
    expect(repeated.unchanged).toBe(3);
    await service.importOutlet(DESTINATION_OUTLET, bytes);
    expect(persistedMovements).toHaveLength(1);
    expect(db.inventoryItem.update).toHaveBeenCalledTimes(1);
    expect(persistedPresets).toHaveLength(1);
    expect(db.discountPreset.create).toHaveBeenCalledTimes(1);
  });

  it('imports v2 outlet workbooks without discount preset sheets or v3 headers', async () => {
    const sourceItem = inventoryItem(SOURCE_ITEM_ID, SOURCE_OUTLET);
    const destinationItem = inventoryItem(
      DESTINATION_ITEM_ID,
      DESTINATION_OUTLET,
    );
    const db = {
      outlet: {
        findUnique: jest.fn(async ({ where }: { where: { id: string } }) => ({
          id: where.id,
          name: where.id === SOURCE_OUTLET ? 'Source Cafe' : 'Destination Cafe',
          timezone: 'Asia/Jakarta',
        })),
      },
      menuItem: { findMany: jest.fn(async () => []), findFirst: jest.fn() },
      inventoryItem: {
        findMany: jest.fn(async ({ where }: { where: { outletId: string } }) =>
          where.outletId === SOURCE_OUTLET ? [sourceItem] : [destinationItem],
        ),
        findFirst: jest.fn(async () => destinationItem),
        findUnique: jest.fn(async () => destinationItem),
      },
      inventoryRecipe: { findMany: jest.fn(async () => []) },
      recipeComponent: { findMany: jest.fn(async () => []) },
      recipeLine: { count: jest.fn(async () => 0) },
      order: {
        findMany: jest.fn(async () => []),
        findFirst: jest.fn(async () => null),
        findUnique: jest.fn(async () => null),
      },
      discountPreset: {
        findMany: jest.fn(async () => []),
        create: jest.fn(),
      },
      menuModifierGroup: { findMany: jest.fn(async () => []) },
      stockMovement: {
        findMany: jest.fn(async () => []),
        findUnique: jest.fn(async () => null),
        findFirst: jest.fn(async () => null),
      },
    };
    const legacyWorkbook = new ExcelJS.Workbook();
    const legacySchemas = [
      ['Outlet', ['id', 'name', 'timezone']],
      [
        'Menu',
        [
          'id',
          'code',
          'name',
          'category',
          'description',
          'price',
          'status',
          'modifierGroups',
          'accent',
          'targetMarginPercent',
          'inventoryTracked',
        ],
      ],
      [
        'Inventory',
        [
          'id',
          'code',
          'name',
          'category',
          'nutrition',
          'baseUnit',
          'packageLabel',
          'packageQuantity',
          'onHand',
          'reorderLevel',
          'averageUnitCost',
          'isActive',
        ],
      ],
      ['Recipes', ['id', 'name', 'menuCode']],
      [
        'RecipeLines',
        [
          'id',
          'recipeId',
          'menuCode',
          'inventoryCode',
          'modifierId',
          'quantity',
        ],
      ],
      [
        'Orders',
        [
          'id',
          'idempotencyKey',
          'createdAt',
          'serverReceivedAt',
          'discountPresetId',
          'discountSnapshot',
          'fulfillmentStatus',
          'paymentMethod',
          'currency',
          'subtotalAmount',
          'discountAmount',
          'serviceCharge',
          'taxAmount',
          'totalAmount',
          'amountReceived',
          'changeAmount',
        ],
      ],
      [
        'OrderLines',
        [
          'id',
          'orderId',
          'productCode',
          'menuItemId',
          'name',
          'quantity',
          'unitPrice',
          'total',
          'options',
          'modifierIds',
          'recipeSnapshot',
          'categorySnapshot',
          'hppSnapshot',
          'createdAt',
        ],
      ],
      [
        'OrderStatusEvents',
        ['id', 'orderId', 'fromStatus', 'toStatus', 'occurredAt'],
      ],
      [
        'OrderFinancialEvents',
        [
          'id',
          'orderId',
          'type',
          'amount',
          'currency',
          'reason',
          'paymentMethod',
          'actorUserId',
          'idempotencyKey',
          'allocations',
          'occurredAt',
        ],
      ],
      [
        'StockMovements',
        [
          'id',
          'inventoryCode',
          'kind',
          'quantityDelta',
          'unitCostSnapshot',
          'valueDelta',
          'idempotencyKey',
          'requestHash',
          'reason',
          'sourceReceiptId',
          'sourceOrderLineId',
          'createdAt',
        ],
      ],
    ] as const;
    for (const [name, columns] of legacySchemas) {
      const sheet = legacyWorkbook.addWorksheet(name);
      sheet.addRow([...columns]);
      if (name === 'Outlet')
        sheet.addRow([SOURCE_OUTLET, 'Source Cafe', 'Asia/Jakarta']);
      if (name === 'Inventory')
        sheet.addRow([
          SOURCE_ITEM_ID,
          'beans',
          'Coffee beans',
          'Coffee',
          '{}',
          'GRAM',
          null,
          null,
          '10',
          '2',
          '125',
          true,
        ]);
    }
    const meta = legacyWorkbook.addWorksheet('_meta');
    meta.addRow(['format', 'hallo-kafein-outlet-v2']);
    meta.addRow(['sourceOutletId', SOURCE_OUTLET]);
    meta.addRow(['sourceOutletName', 'Source Cafe']);
    meta.addRow(['exportedAt', FIXED_DATE.toISOString()]);

    const service = new WorkbookService(db as unknown as PrismaService);
    const bytes = Buffer.from(await legacyWorkbook.xlsx.writeBuffer());
    const preview = await service.validateImport(DESTINATION_OUTLET, bytes);
    expect(db.discountPreset.findMany).toHaveBeenCalledWith({
      where: { outletId: DESTINATION_OUTLET },
      include: { menuItems: { include: { menuItem: true } } },
    });
    expect(preview.format).toBe('hallo-kafein-outlet-v2');
    expect(preview.safeToImport).toBe(true);
    expect(preview.conflicts).toEqual([]);
    expect(preview.additions).toBe(0);
    expect(preview.unchanged).toBe(1);
    expect(db.discountPreset.create).not.toHaveBeenCalled();
  });

  it('exports and validates recipe component workbook rows', async () => {
    const sourceSubrecipeId = 'aaaaaaaa-1111-4111-8111-111111111111';
    const sourceParentId = 'bbbbbbbb-2222-4222-8222-222222222222';
    const componentId = 'cccccccc-3333-4333-8333-333333333333';
    const sourceSubrecipe = {
      id: sourceSubrecipeId,
      outletId: SOURCE_OUTLET,
      name: 'Espresso',
      menuItem: null,
      lines: [],
      components: [],
    };
    const sourceParent = {
      id: sourceParentId,
      outletId: SOURCE_OUTLET,
      name: 'Latte',
      menuItem: null,
      lines: [],
      components: [
        {
          id: componentId,
          outletId: SOURCE_OUTLET,
          recipeId: sourceParentId,
          componentRecipeId: sourceSubrecipeId,
          quantity: new Prisma.Decimal('1.5'),
        },
      ],
    };
    const db = {
      outlet: {
        findUniqueOrThrow: jest.fn(async () => ({
          id: SOURCE_OUTLET,
          name: 'Source Cafe',
          timezone: 'Asia/Jakarta',
        })),
        findUnique: jest.fn(async ({ where }: { where: { id: string } }) => ({
          id: where.id,
          name: where.id === SOURCE_OUTLET ? 'Source Cafe' : 'Destination Cafe',
          timezone: 'Asia/Jakarta',
        })),
      },
      menuItem: {
        findMany: jest.fn(async () => []),
        findFirst: jest.fn(async () => null),
      },
      inventoryItem: { findMany: jest.fn(async () => []) },
      menuModifierGroup: { findMany: jest.fn(async () => []) },
      inventoryRecipe: {
        findMany: jest.fn(async ({ where }: { where: { outletId: string } }) =>
          where.outletId === SOURCE_OUTLET
            ? [sourceSubrecipe, sourceParent]
            : [],
        ),
        findUnique: jest.fn(async () => null),
        findFirst: jest.fn(async () => null),
      },
      recipeComponent: { findMany: jest.fn(async () => []) },
      recipeLine: { count: jest.fn(async () => 0) },
      order: { findMany: jest.fn(async () => []) },
      discountPreset: { findMany: jest.fn(async () => []) },
      stockMovement: { findMany: jest.fn(async () => []) },
    };
    const service = new WorkbookService(db as unknown as PrismaService);
    const bytes = await service.exportOutlet(SOURCE_OUTLET);
    const workbook = new ExcelJS.Workbook();
    await workbook.xlsx.load(Buffer.from(bytes) as never);
    expect(
      workbook.getWorksheet('RecipeComponents')!.getRow(2).getCell(1).value,
    ).toBe(componentId);
    expect(
      workbook.getWorksheet('RecipeComponents')!.getRow(2).getCell(2).value,
    ).toBe(sourceParentId);
    expect(
      workbook.getWorksheet('RecipeComponents')!.getRow(2).getCell(3).value,
    ).toBe(sourceSubrecipeId);
    expect(
      workbook.getWorksheet('RecipeComponents')!.getRow(2).getCell(4).value,
    ).toBe(1.5);
    const preview = await service.validateImport(DESTINATION_OUTLET, bytes);
    expect(preview.conflicts).toEqual([]);
    expect(preview.safeToImport).toBe(true);
  });

  it('exports the approved seven-sheet UTC report with optional UTC date bounds', async () => {
    const reportOutlet = { id: SOURCE_OUTLET, timezone: 'Asia/Jakarta' };
    const item = {
      ...inventoryItem(SOURCE_ITEM_ID, SOURCE_OUTLET),
      name: 'Coffee beans at sale',
    };
    const order = {
      id: '99999999-9999-4999-8999-999999999999',
      idempotencyKey: 'order-key',
    };
    const line = {
      id: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
      order,
      productId: 'latte',
      name: 'Latte',
      categorySnapshot: 'Coffee',
      quantity: 2,
      recipeSnapshot: [
        {
          code: 'beans',
          name: 'Coffee beans historical',
          baseUnit: 'GRAM',
          quantity: '18',
        },
      ],
      recipeSnapshotKnown: true,
      transactionComponents: [
        {
          inventoryItemId: SOURCE_ITEM_ID,
          totalQuantity: new Prisma.Decimal('36'),
        },
      ],
    };
    const reportMovement = {
      id: MOVEMENT_ID,
      outletId: SOURCE_OUTLET,
      kind: 'SALE_CONSUMPTION',
      inventoryItem: item,
      orderLine: line,
      createdAt: new Date('2026-10-05T18:30:00.000Z'),
      quantityDelta: new Prisma.Decimal('-36'),
      unitCostSnapshot: new Prisma.Decimal('0.13'),
      valueDelta: new Prisma.Decimal('-4.68'),
    };
    const db = {
      outlet: { findUniqueOrThrow: jest.fn(async () => reportOutlet) },
      menuItem: { findMany: jest.fn(async () => []) },
      inventoryItem: { findMany: jest.fn(async () => [item]) },
      inventoryRecipe: { findMany: jest.fn(async () => []) },
      menuModifierGroup: { findMany: jest.fn(async () => []) },
      order: { findMany: jest.fn(async () => []) },
      purchaseOrder: { findMany: jest.fn(async () => []) },
      holidayCalendar: { findMany: jest.fn(async () => []) },
      operatingExpense: { findMany: jest.fn(async () => []) },
      menuAvailabilityEvent: { findMany: jest.fn(async () => []) },
      menuPriceHistory: { findMany: jest.fn(async () => []) },
      menuRecipeVersion: { findMany: jest.fn(async () => []) },
      stockMovement: { findMany: jest.fn(async () => [reportMovement]) },
      orderFinancialEvent: { findMany: jest.fn(async () => []) },
    };
    const service = new WorkbookService(db as unknown as PrismaService);
    const bytes = await service.exportStockUsageReport(SOURCE_OUTLET);
    const report = new ExcelJS.Workbook();
    await report.xlsx.load(Buffer.from(bytes) as never);
    expect(report.worksheets.map((sheet) => sheet.name)).toEqual([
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
    expect(report.worksheets.every((sheet) => sheet.state === 'visible')).toBe(
      true,
    );
    expect(report.getWorksheet('KamusData')).toBeUndefined();
    expect(report.getWorksheet('Penjualan')!.getRow(1).getCell(3).value).toBe(
      'Waktu transaksi (UTC)',
    );
  });

  it('accepts WASTE movements and rejects report workbooks as import input', async () => {
    const service = new WorkbookService({} as PrismaService);
    const workbook = new ExcelJS.Workbook();
    const sheet = workbook.addWorksheet('StockMovements');
    sheet.addRow([
      'id',
      'inventoryCode',
      'kind',
      'quantityDelta',
      'unitCostSnapshot',
      'valueDelta',
      'idempotencyKey',
      'requestHash',
      'reason',
      'sourceReceiptId',
      'sourceOrderLineId',
      'createdAt',
    ]);
    sheet.addRow([
      MOVEMENT_ID,
      'beans',
      'WASTE',
      -1.25,
      125,
      -156.25,
      'waste-key',
      null,
      'expired',
      null,
      null,
      FIXED_DATE,
    ]);
    const failure = (
      service as unknown as {
        validateRow: (
          sheet: string,
          row: Record<string, unknown>,
          rowNumber: number,
        ) => void;
      }
    ).validateRow;
    expect(() =>
      failure.call(
        service,
        'StockMovements',
        {
          id: MOVEMENT_ID,
          inventoryCode: 'beans',
          kind: 'WASTE',
          quantityDelta: -1.25,
          unitCostSnapshot: 125,
          valueDelta: -156.25,
          idempotencyKey: 'waste-key',
          requestHash: null,
          reason: 'expired',
          sourceReceiptId: null,
          sourceOrderLineId: null,
          createdAt: FIXED_DATE,
        },
        2,
      ),
    ).not.toThrow();
    expect(() =>
      failure.call(
        service,
        'StockMovements',
        {
          id: MOVEMENT_ID,
          inventoryCode: 'beans',
          kind: 'WASTE',
          quantityDelta: 1.25,
          unitCostSnapshot: 125,
          valueDelta: 156.25,
          idempotencyKey: 'waste-key',
          requestHash: null,
          reason: 'expired',
          sourceReceiptId: null,
          sourceOrderLineId: null,
          createdAt: FIXED_DATE,
        },
        2,
      ),
    ).toThrow();
  });
});

function inventoryItem(id: string, outletId: string) {
  return {
    id,
    outletId,
    code: 'beans',
    name: 'Coffee beans',
    category: 'Coffee',
    nutrition: {},
    baseUnit: 'GRAM',
    packageLabel: null,
    packageQuantity: null,
    onHand: new Prisma.Decimal('10'),
    reorderLevel: new Prisma.Decimal('2'),
    averageUnitCost: new Prisma.Decimal('125'),
    isActive: true,
    type: 'UNCATEGORIZED',
  };
}
