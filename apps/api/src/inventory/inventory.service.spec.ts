import { jest } from '@jest/globals';
import { createHash } from 'node:crypto';
import { plainToInstance } from 'class-transformer';
import { validateSync } from 'class-validator';
import {
  ConflictException,
  ForbiddenException,
  NotFoundException,
} from '@nestjs/common';
import { Prisma } from '../generated/prisma/client.js';
import { SaveInventoryRecipeDto } from './inventory.dto.js';
import { InventoryService } from './inventory.service.js';

describe('InventoryService', () => {
  const discountPreset = {
    findMany: jest.fn<(...args: never[]) => Promise<unknown>>(),
    create: jest.fn<(...args: never[]) => Promise<unknown>>(),
    findFirst: jest.fn<(...args: never[]) => Promise<unknown>>(),
    update: jest.fn<(...args: never[]) => Promise<unknown>>(),
    updateMany: jest.fn<(...args: never[]) => Promise<unknown>>(),
    findFirstOrThrow: jest.fn<(...args: never[]) => Promise<unknown>>(),
  };
  const orderCount = jest.fn<(...args: never[]) => Promise<unknown>>();
  const itemFindMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const itemFindFirstRecord = jest.fn<(...args: never[]) => Promise<unknown>>();
  const itemCreate = jest.fn<(...args: never[]) => Promise<unknown>>();
  const itemUpdateRecord = jest.fn<(...args: never[]) => Promise<unknown>>();
  const itemUpdateMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const itemFindFirstOrThrow =
    jest.fn<(...args: never[]) => Promise<unknown>>();
  const recipeLineCount = jest.fn<(...args: never[]) => Promise<unknown>>();
  const itemUpdate = jest.fn<(...args: never[]) => Promise<unknown>>();
  const movementCreate = jest.fn<(...args: never[]) => Promise<unknown>>();
  const transaction = jest.fn<(...args: never[]) => Promise<unknown>>();
  const receiptFindUnique = jest.fn<(...args: never[]) => Promise<unknown>>();
  const packageLotFindUnique =
    jest.fn<(...args: never[]) => Promise<unknown>>();
  const packageLotCount = jest.fn<(...args: never[]) => Promise<unknown>>();
  const packageLotFindFirst = jest.fn<(...args: never[]) => Promise<unknown>>();
  const packageLotFindMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const openedPackageAggregate =
    jest.fn<(...args: never[]) => Promise<unknown>>();
  const openedPackageCount = jest.fn<(...args: never[]) => Promise<unknown>>();
  const movementFindUnique = jest.fn<(...args: never[]) => Promise<unknown>>();
  const menuFindFirst = jest.fn<(...args: never[]) => Promise<unknown>>();
  const menuFindMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const supplierFindMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const movementFindMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const recipeFindMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const recipeFindFirst = jest.fn<(...args: never[]) => Promise<unknown>>();
  const sizeVariantCreate = jest.fn<(...args: never[]) => Promise<unknown>>();
  const sizeVariantUpdateMany =
    jest.fn<(...args: never[]) => Promise<unknown>>();
  const sizeVariantCount = jest.fn<(...args: never[]) => Promise<unknown>>();
  const recipeComponentCount =
    jest.fn<(...args: never[]) => Promise<unknown>>();
  const recipeComponentCreateMany =
    jest.fn<(...args: never[]) => Promise<unknown>>();
  const recipeComponentDeleteMany =
    jest.fn<(...args: never[]) => Promise<unknown>>();
  const inventoryItemDeleteMany =
    jest.fn<(...args: never[]) => Promise<unknown>>();
  const inventoryRecipeDelete =
    jest.fn<(...args: never[]) => Promise<unknown>>();
  const menuUpdate = jest.fn<(...args: never[]) => Promise<unknown>>();
  const menuDelete = jest.fn<(...args: never[]) => Promise<unknown>>();
  const receiptLineCount = jest.fn<(...args: never[]) => Promise<unknown>>();
  const movementCount = jest.fn<(...args: never[]) => Promise<unknown>>();
  const service = new InventoryService({
    discountPreset,
    order: { count: orderCount },
    inventoryItem: {
      findMany: itemFindMany,
      findFirst: itemFindFirstRecord,
      findFirstOrThrow: itemFindFirstOrThrow,
      create: itemCreate,
      update: itemUpdateRecord,
      updateMany: itemUpdateMany,
      deleteMany: inventoryItemDeleteMany,
    },
    $transaction: transaction,
    goodsReceipt: { findUnique: receiptFindUnique },
    goodsReceiptLine: { count: receiptLineCount },
    inventoryPackageLot: {
      findUnique: packageLotFindUnique,
      findFirst: packageLotFindFirst,
      findMany: packageLotFindMany,
      count: packageLotCount,
    },
    openedInventoryPackage: {
      count: openedPackageCount,
      aggregate: openedPackageAggregate,
    },
    stockMovement: {
      findMany: movementFindMany,
      findUnique: movementFindUnique,
      count: movementCount,
      create: movementCreate,
    },
    supplier: { findMany: supplierFindMany },
    menuItem: {
      findFirst: menuFindFirst,
      findMany: menuFindMany,
      update: menuUpdate,
      delete: menuDelete,
    },
    inventoryRecipe: {
      findMany: recipeFindMany,
      findFirst: recipeFindFirst,
      delete: inventoryRecipeDelete,
    },
    recipeComponent: {
      count: recipeComponentCount,
      createMany: recipeComponentCreateMany,
      deleteMany: recipeComponentDeleteMany,
    },
    recipeLine: { count: recipeLineCount },
    recipeSizeVariant: {
      create: sizeVariantCreate,
      updateMany: sizeVariantUpdateMany,
      count: sizeVariantCount,
    },
    modifierOption: { count: jest.fn(async () => 0) },
  } as never);

  beforeEach(() => jest.clearAllMocks());

  describe('recipe menu category validation', () => {
    const validInput = {
      name: 'Latte',
      category: 'Coffee',
      menuCode: 'latte',
      lines: [{ inventoryItemId: 'milk', quantity: 150 }],
    };

    it('trims category values during request transformation', () => {
      const input = plainToInstance(SaveInventoryRecipeDto, {
        ...validInput,
        category: '  Coffee  ',
      });
      expect(input.category).toBe('Coffee');
      expect(validateSync(input)).toEqual([]);
    });

    it.each(['', '   ', 'x'.repeat(81)])(
      'rejects invalid categories in DTO validation (%j)',
      (category) => {
        const input = plainToInstance(SaveInventoryRecipeDto, {
          ...validInput,
          category,
        });
        expect(validateSync(input).map((error) => error.property)).toContain(
          'category',
        );
      },
    );

    it.each(['', '   ', 'x'.repeat(81)])(
      'rejects invalid category input (%j) before writing',
      async (category) => {
        await expect(
          service.createRecipe('outlet-1', { ...validInput, category }),
        ).rejects.toBeInstanceOf(ConflictException);
        expect(menuFindFirst).not.toHaveBeenCalled();
        expect(transaction).not.toHaveBeenCalled();
      },
    );
  });

  describe('discount preset management', () => {
    const presetInput = {
      name: 'Happy hour',
      type: 'PERCENT' as const,
      value: 15,
      startsAt: '2026-10-01T00:00:00.000Z',
      endsAt: '2026-10-02T00:00:00.000Z',
      isActive: true,
    };

    it('lists outlet-scoped presets and validates preset type/value/window', async () => {
      discountPreset.findMany.mockResolvedValueOnce([]);
      await service.listDiscountPresets('outlet-1');
      expect(discountPreset.findMany).toHaveBeenCalledWith({
        where: { outletId: 'outlet-1' },
        include: { menuItems: { include: { menuItem: true } } },
        orderBy: [{ isActive: 'desc' }, { startsAt: 'desc' }, { name: 'asc' }],
      });
      discountPreset.create.mockResolvedValueOnce({
        id: 'preset-1',
        menuItems: [],
      });
      await service.createDiscountPreset('outlet-1', presetInput);
      expect(discountPreset.create).toHaveBeenCalledWith({
        data: expect.objectContaining({
          outletId: 'outlet-1',
          name: 'Happy hour',
          value: 15,
        }),
        include: { menuItems: { include: { menuItem: true } } },
      });
      await expect(
        service.createDiscountPreset('outlet-1', {
          ...presetInput,
          value: 101,
        }),
      ).rejects.toBeInstanceOf(ConflictException);
      await expect(
        service.createDiscountPreset('outlet-1', {
          ...presetInput,
          endsAt: presetInput.startsAt,
        }),
      ).rejects.toBeInstanceOf(ConflictException);
    });

    it('creates menu-scoped presets without passing the parent outlet ID to nested rows', async () => {
      menuFindMany.mockResolvedValueOnce([
        { id: 'menu-item-1', code: 'latte' },
      ]);
      discountPreset.create.mockResolvedValueOnce({
        id: 'preset-1',
        menuItems: [],
      });

      await service.createDiscountPreset('outlet-1', {
        ...presetInput,
        menuCodes: ['latte'],
      });

      expect(menuFindMany).toHaveBeenCalledWith({
        where: {
          outletId: 'outlet-1',
          code: { in: ['latte'] },
          status: 'ACTIVE',
        },
        select: { id: true, code: true },
      });
      expect(discountPreset.create).toHaveBeenCalledWith({
        data: expect.objectContaining({
          outletId: 'outlet-1',
          menuItems: { create: [{ menuItemId: 'menu-item-1' }] },
        }),
        include: { menuItems: { include: { menuItem: true } } },
      });
    });

    it('prevents changes to preset terms after any order has referenced it', async () => {
      discountPreset.findFirst.mockResolvedValueOnce({
        id: 'preset-1',
        type: 'PERCENT',
        value: 10,
        startsAt: new Date('2026-10-01T00:00:00.000Z'),
        endsAt: new Date('2026-10-02T00:00:00.000Z'),
      });
      orderCount.mockResolvedValueOnce(1);
      await expect(
        service.updateDiscountPreset('outlet-1', 'preset-1', presetInput),
      ).rejects.toBeInstanceOf(ConflictException);
    });

    it('archives through outlet-scoped soft deactivation', async () => {
      discountPreset.updateMany.mockResolvedValueOnce({ count: 1 });
      discountPreset.findFirstOrThrow.mockResolvedValueOnce({
        id: 'preset-1',
        isActive: false,
        menuItems: [],
      });
      await expect(
        service.archiveDiscountPreset('outlet-1', 'preset-1'),
      ).resolves.toMatchObject({ isActive: false });
      expect(discountPreset.updateMany).toHaveBeenCalledWith({
        where: { id: 'preset-1', outletId: 'outlet-1', isActive: true },
        data: { isActive: false },
      });
    });
  });

  it('creates categorized materials and records opening quantity and cost atomically', async () => {
    const item = { id: 'milk', onHand: 1000, averageUnitCost: 35 };
    const movement = { id: 'opening-movement' };
    const packageLotCreate = jest.fn<(...args: never[]) => Promise<unknown>>();
    const openedPackageCreate =
      jest.fn<(...args: never[]) => Promise<unknown>>();
    const packageLotUpdate = jest.fn<(...args: never[]) => Promise<unknown>>();
    const tx = {
      inventoryItem: {
        create: itemCreate,
        update: itemUpdate,
        updateMany: itemUpdateMany,
        findFirstOrThrow: itemFindFirstOrThrow,
      },
      stockMovement: { create: movementCreate },
      inventoryPackageLot: {
        create: packageLotCreate,
        update: packageLotUpdate,
        findMany: packageLotFindMany,
      },
      openedInventoryPackage: { create: openedPackageCreate },
    };
    transaction.mockImplementation(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (client: typeof tx) => Promise<unknown>,
      ];
      return operation(tx);
    });
    itemCreate.mockResolvedValueOnce({ id: 'milk' });
    itemUpdate.mockResolvedValueOnce(item);
    movementCreate.mockResolvedValueOnce(movement);

    await expect(
      service.createItem('outlet-1', 'owner-1', {
        name: 'Susu full cream',
        baseUnit: 'MILLILITER',
        category: 'Susu',
        packageLabel: 'box',
        packageQuantity: 980,
        initialStock: 9800,
        initialUnitCost: 35,
        nutrition: { takaranSaji: '100 ml', protein: '3 g' },
      }),
    ).resolves.toBe(item);
    expect(transaction).toHaveBeenCalledTimes(1);
    expect(itemCreate).toHaveBeenCalledWith({
      data: expect.objectContaining({
        outletId: 'outlet-1',
        code: expect.stringMatching(/^SUSU-FULL-CREAM-[A-F0-9]{8}$/),
        name: 'Susu full cream',
        category: 'Susu',
        packageLabel: 'box',
        packageQuantity: 980,
        onHand: 0,
        averageUnitCost: 0,
      }),
    });
    expect(itemUpdate).toHaveBeenCalledWith({
      where: { id: 'milk' },
      data: { onHand: expect.anything(), averageUnitCost: expect.anything() },
    });
    const updateData = (
      itemUpdate.mock.calls[0]?.[0] as {
        data: {
          onHand: { toString(): string };
          averageUnitCost: { toString(): string };
        };
      }
    ).data;
    expect(updateData.onHand.toString()).toBe('9800');
    expect(updateData.averageUnitCost.toString()).toBe('35');
    const movementData = (
      movementCreate.mock.calls[0]?.[0] as {
        data: {
          quantityDelta: { toString(): string };
          unitCostSnapshot: { toString(): string };
          valueDelta: { toString(): string };
        };
      }
    ).data;
    expect(movementData.quantityDelta.toString()).toBe('9800');
    expect(movementData.unitCostSnapshot.toString()).toBe('35');
    expect(movementData.valueDelta.toString()).toBe('343000');
    expect(movementCreate).toHaveBeenCalledWith({
      data: expect.objectContaining({
        outletId: 'outlet-1',
        inventoryItemId: 'milk',
        quantityDelta: expect.anything(),
        valueDelta: expect.anything(),
        createdById: 'owner-1',
        reason: 'Stok awal',
      }),
    });
  });

  it('registers opening sealed packages without weighing loose stock', async () => {
    const item = { id: 'milk', onHand: new Prisma.Decimal(3000) };
    const lot = { id: 'opening-lot' };
    const packageLotCreate = jest.fn<(...args: never[]) => Promise<unknown>>();
    const openedPackageCreate =
      jest.fn<(...args: never[]) => Promise<unknown>>();
    const packageLotUpdate = jest.fn<(...args: never[]) => Promise<unknown>>();
    const tx = {
      inventoryItem: {
        create: itemCreate.mockResolvedValueOnce({ id: 'milk' }),
        update: itemUpdate.mockResolvedValueOnce(item),
      },
      stockMovement: {
        create: movementCreate.mockResolvedValueOnce({ id: 'opening-stock' }),
      },
      inventoryPackageLot: {
        create: packageLotCreate.mockResolvedValueOnce(lot),
        update: packageLotUpdate.mockResolvedValueOnce({}),
      },
      openedInventoryPackage: {
        create: openedPackageCreate.mockResolvedValueOnce({ id: 'opened' }),
      },
    };
    transaction.mockImplementation(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (client: typeof tx) => Promise<unknown>,
      ];
      return operation(tx);
    });

    await expect(
      service.createItem('outlet-1', 'owner-1', {
        name: 'Susu',
        baseUnit: 'MILLILITER',
        category: 'Susu',
        packageLabel: 'kotak',
        packageQuantity: 1000,
        openedShelfLifeDays: 3,
        initialPackageCount: 3,
        initialPackageCost: 32000,
      }),
    ).resolves.toBe(item);
    expect(itemUpdate).toHaveBeenCalledWith({
      where: { id: 'milk' },
      data: {
        onHand: new Prisma.Decimal(3000),
        averageUnitCost: new Prisma.Decimal(32),
      },
    });
    expect(movementCreate).toHaveBeenCalledWith({
      data: expect.objectContaining({
        quantityDelta: new Prisma.Decimal(3000),
        unitCostSnapshot: new Prisma.Decimal(32),
        valueDelta: new Prisma.Decimal(96000),
      }),
    });
    expect(packageLotCreate).toHaveBeenCalledWith({
      data: expect.objectContaining({
        inventoryItemId: 'milk',
        packageQuantity: new Prisma.Decimal(1000),
        sealedCount: 3,
      }),
    });
    expect(openedPackageCreate).not.toHaveBeenCalled();
    expect(packageLotUpdate).not.toHaveBeenCalled();
    expect(itemCreate).toHaveBeenCalledWith({
      data: expect.objectContaining({
        openedShelfLifeDays: 3,
        onHand: 0,
      }),
    });
  });

  it('does not enable shelf-life tracking on loose opening stock', async () => {
    await expect(
      service.createItem('outlet-1', 'owner-1', {
        name: 'Susu',
        baseUnit: 'MILLILITER',
        category: 'Susu',
        packageLabel: 'box',
        packageQuantity: 1000,
        openedShelfLifeDays: 5,
        initialStock: 1000,
        initialUnitCost: 10,
      }),
    ).rejects.toThrow('cannot be combined with loose opening stock');
    expect(transaction).not.toHaveBeenCalled();
  });

  it('preserves idempotent package receipt input across unique retries', async () => {
    const packageLotCreate = jest.fn<(...args: never[]) => Promise<unknown>>();
    const inventoryUpdate = jest.fn<(...args: never[]) => Promise<unknown>>();
    const movementRecordCreate =
      jest.fn<(...args: never[]) => Promise<unknown>>();
    const tx = {
      inventoryItem: {
        findFirst: jest
          .fn<(...args: never[]) => Promise<unknown>>()
          .mockResolvedValue({
            id: 'milk',
            baseUnit: 'MILLILITER',
            packageQuantity: new Prisma.Decimal(1000),
            openedShelfLifeDays: 5,
            onHand: new Prisma.Decimal(0),
            averageUnitCost: new Prisma.Decimal(0),
          }),
        update: inventoryUpdate.mockResolvedValue({}),
        updateMany: itemUpdateMany.mockResolvedValue({ count: 1 }),
      },
      inventoryPackageLot: {
        create: packageLotCreate.mockResolvedValue({ id: 'lot-1' }),
        findUnique: packageLotFindUnique,
      },
      stockMovement: {
        create: movementRecordCreate.mockResolvedValue({ id: 'movement-1' }),
      },
      inventoryRecipe: { findMany: recipeFindMany },
      menuItem: { findMany: jest.fn(async () => []) },
      menuAvailabilityEvent: { findFirst: jest.fn(async () => null) },
      recipeComponent: { count: recipeComponentCount },
      recipeSizeVariant: { count: jest.fn(async () => 0) },
    };
    transaction.mockImplementation(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (client: typeof tx) => Promise<unknown>,
      ];
      return operation(tx);
    });
    packageLotFindUnique.mockResolvedValue(null);
    movementFindUnique.mockResolvedValue(null);

    await expect(
      service.receivePackages('outlet-1', 'owner-1', 'milk', {
        idempotencyKey: 'receipt-key-0001',
        packageCount: 2,
        packageCost: 32000,
        supplierExpiresAt: '2026-12-31T00:00:00.000Z',
      }),
    ).resolves.toMatchObject({ id: 'lot-1' });
    expect(packageLotCreate).toHaveBeenCalledWith({
      data: expect.objectContaining({
        outletId: 'outlet-1',
        inventoryItemId: 'milk',
        sealedCount: 2,
        supplierExpiresAt: new Date('2026-12-31T23:59:59.999Z'),
      }),
    });
    expect(inventoryUpdate).not.toHaveBeenCalled();
    expect(itemUpdateMany).toHaveBeenCalledTimes(1);
    expect(movementRecordCreate).toHaveBeenCalledWith({
      data: expect.objectContaining({
        kind: 'RECEIPT',
        quantityDelta: new Prisma.Decimal(2000),
        unitCostSnapshot: new Prisma.Decimal(32),
        valueDelta: new Prisma.Decimal(64000),
      }),
    });
    expect(itemUpdateMany).toHaveBeenCalledWith({
      where: {
        id: 'milk',
        outletId: 'outlet-1',
        onHand: new Prisma.Decimal(0),
      },
      data: {
        onHand: new Prisma.Decimal(2000),
        averageUnitCost: new Prisma.Decimal(32),
      },
    });
  });

  it('rejects tracked receipt while legacy untracked sealed stock remains', async () => {
    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'milk',
      outletId: 'outlet-1',
      baseUnit: 'MILLILITER',
      packageLabel: 'box',
      packageQuantity: new Prisma.Decimal(1000),
      openedShelfLifeDays: null,
      onHand: new Prisma.Decimal(0),
    });
    packageLotCount.mockResolvedValueOnce(1);

    await expect(
      service.updateItem('outlet-1', 'milk', { openedShelfLifeDays: 5 }),
    ).rejects.toThrow('untracked package stock remains');
    expect(itemUpdateRecord).not.toHaveBeenCalled();
  });

  it('does not disable tracking while open or sealed package records remain', async () => {
    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'milk',
      outletId: 'outlet-1',
      baseUnit: 'MILLILITER',
      packageLabel: 'box',
      packageQuantity: new Prisma.Decimal(1000),
      openedShelfLifeDays: 5,
      onHand: new Prisma.Decimal(0),
    });
    packageLotCount.mockResolvedValueOnce(0).mockResolvedValueOnce(1);
    openedPackageCount.mockResolvedValueOnce(1);

    await expect(
      service.updateItem('outlet-1', 'milk', { openedShelfLifeDays: null }),
    ).rejects.toThrow('cannot be disabled while package stock remains');
    expect(itemUpdateRecord).not.toHaveBeenCalled();
  });

  it('requires package name and quantity to be configured together', async () => {
    await expect(
      service.createItem('outlet-1', 'owner-1', {
        name: 'Susu',
        baseUnit: 'MILLILITER',
        category: 'Susu',
        packageLabel: 'box',
      }),
    ).rejects.toThrow('Package label and quantity must be configured together');
    await expect(
      service.createItem('outlet-1', 'owner-1', {
        name: 'Susu',
        baseUnit: 'MILLILITER',
        category: 'Susu',
        packageQuantity: 980,
      }),
    ).rejects.toThrow('Package label and quantity must be configured together');
    expect(transaction).not.toHaveBeenCalled();
  });

  it('persists flexible package configuration when updating an item', async () => {
    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'milk',
      outletId: 'outlet-1',
      baseUnit: 'MILLILITER',
      onHand: new Prisma.Decimal(9800),
      packageLabel: null,
      packageQuantity: null,
    });
    itemUpdateRecord.mockResolvedValueOnce({
      id: 'milk',
      packageLabel: 'box',
      packageQuantity: new Prisma.Decimal(980),
    });

    await expect(
      service.updateItem('outlet-1', 'milk', {
        packageLabel: 'box',
        packageQuantity: 980,
      }),
    ).resolves.toMatchObject({ packageLabel: 'box' });
    expect(itemUpdateRecord).toHaveBeenCalledWith({
      where: { id: 'milk' },
      data: { packageLabel: 'box', packageQuantity: 980 },
    });
  });

  it('rejects incomplete package edits without persisting them', async () => {
    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'milk',
      outletId: 'outlet-1',
      baseUnit: 'MILLILITER',
      onHand: new Prisma.Decimal(9800),
      packageLabel: null,
      packageQuantity: null,
    });

    await expect(
      service.updateItem('outlet-1', 'milk', { packageLabel: 'box' }),
    ).rejects.toThrow('Package label and quantity must be configured together');
    expect(itemUpdateRecord).not.toHaveBeenCalled();
  });

  it('requires whole-number opening and package quantities for countable items', async () => {
    await expect(
      service.createItem('outlet-1', 'owner-1', {
        name: 'Cup',
        baseUnit: 'EACH',
        category: 'Perlengkapan',
        initialStock: 1.5,
        initialUnitCost: 10000,
      }),
    ).rejects.toThrow('Countable inventory quantity must be an integer');
    await expect(
      service.createItem('outlet-1', 'owner-1', {
        name: 'Cup',
        baseUnit: 'EACH',
        category: 'Perlengkapan',
        packageLabel: 'box',
        packageQuantity: 1.5,
      }),
    ).rejects.toThrow('Countable package quantity must be an integer');
    expect(transaction).not.toHaveBeenCalled();
  });

  it('rejects fractional package quantities when changing an item to EACH', async () => {
    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'milk',
      outletId: 'outlet-1',
      baseUnit: 'MILLILITER',
      onHand: new Prisma.Decimal(0),
      packageLabel: 'box',
      packageQuantity: new Prisma.Decimal(1.5),
    });

    await expect(
      service.updateItem('outlet-1', 'milk', { baseUnit: 'EACH' }),
    ).rejects.toThrow('Countable package quantity must be an integer');
    expect(itemUpdateRecord).not.toHaveBeenCalled();
  });

  it('generates an inventory code from the entered name when omitted', async () => {
    transaction.mockImplementation(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (client: {
          inventoryItem: { create: typeof itemCreate };
        }) => Promise<unknown>,
      ];
      return operation({ inventoryItem: { create: itemCreate } });
    });
    itemCreate.mockResolvedValueOnce({ id: 'milk' });

    await expect(
      service.createItem('outlet-1', 'owner-1', {
        name: 'Susu full cream',
        baseUnit: 'MILLILITER',
        category: 'Susu',
      }),
    ).resolves.toEqual({ id: 'milk' });
    const data = (
      itemCreate.mock.calls[0]?.[0] as {
        data: { code: string };
      }
    ).data;
    expect(data.code).toMatch(/^SUSU-FULL-CREAM-[A-F0-9]{8}$/);
  });

  it('requires an opening cost and whole-number stock for countable items', async () => {
    await expect(
      service.createItem('outlet-1', 'owner-1', {
        name: '  ',
        baseUnit: 'GRAM',
        category: 'Kopi',
      }),
    ).rejects.toBeInstanceOf(ConflictException);
    await expect(
      service.createItem('outlet-1', 'owner-1', {
        name: 'Beans',
        baseUnit: 'GRAM',
        category: '   ',
      }),
    ).rejects.toBeInstanceOf(ConflictException);
    await expect(
      service.createItem('outlet-1', 'owner-1', {
        name: 'Beans',
        baseUnit: 'GRAM',
        category: 'Kopi',
        initialStock: 100,
      }),
    ).rejects.toBeInstanceOf(ConflictException);
    await expect(
      service.createItem('outlet-1', 'owner-1', {
        name: 'Zero-cost beans',
        baseUnit: 'GRAM',
        category: 'Kopi',
        initialStock: 10,
        initialUnitCost: 0,
      }),
    ).rejects.toBeInstanceOf(ConflictException);
    await expect(
      service.createItem('outlet-1', 'owner-1', {
        name: 'Cup',
        baseUnit: 'EACH',
        category: 'Perlengkapan',
        initialStock: 1.5,
        initialUnitCost: 10000,
      }),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(transaction).not.toHaveBeenCalled();
  });

  it('rejects a nonzero initial cost when opening stock is empty', async () => {
    await expect(
      service.createItem('outlet-1', 'owner-1', {
        name: 'Beans',
        baseUnit: 'GRAM',
        category: 'Kopi',
        initialUnitCost: 1,
      }),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(transaction).not.toHaveBeenCalled();
  });

  it('returns physical, reserved, and available quantities in the inventory view', async () => {
    const items = [
      {
        id: 'beans',
        outletId: 'outlet-1',
        averageUnitCost: 100,
        onHand: new Prisma.Decimal(1000),
        reservedQuantity: new Prisma.Decimal(300),
      },
    ];
    itemFindMany.mockResolvedValueOnce(items);
    await expect(service.listItems('outlet-1')).resolves.toEqual([
      { ...items[0], availableQuantity: new Prisma.Decimal(700) },
    ]);
    expect(itemFindMany).toHaveBeenCalledWith({
      where: { outletId: 'outlet-1' },
      include: {
        packageLots: {
          orderBy: [{ supplierExpiresAt: 'asc' }, { receivedAt: 'asc' }],
        },
        openedPackages: {
          where: { status: 'OPEN' },
          orderBy: [{ useByAt: 'asc' }],
        },
        beanProfile: true,
      },
      orderBy: [{ isActive: 'desc' }, { name: 'asc' }],
    });
  });

  it('persists edits to an inventory item form onto its database record', async () => {
    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'beans',
      outletId: 'outlet-1',
      baseUnit: 'GRAM',
      isActive: true,
      onHand: new Prisma.Decimal(0),
    });
    itemUpdateRecord.mockResolvedValueOnce({
      id: 'beans',
      name: 'House blend',
      category: 'Kopi',
      reorderLevel: new Prisma.Decimal(250),
      packageLabel: 'box',
      packageQuantity: new Prisma.Decimal(980),
      nutrition: { protein: '2 g' },
    });

    await expect(
      service.updateItem('outlet-1', 'beans', {
        name: 'House blend',
        category: 'Kopi',
        reorderLevel: 250,
        nutrition: { protein: '2 g' },
      }),
    ).resolves.toMatchObject({ id: 'beans', name: 'House blend' });

    expect(itemFindFirstRecord).toHaveBeenCalledWith({
      where: { id: 'beans', outletId: 'outlet-1' },
    });
    expect(itemUpdateRecord).toHaveBeenCalledWith({
      where: { id: 'beans' },
      data: {
        name: 'House blend',
        category: 'Kopi',
        reorderLevel: 250,
        nutrition: { protein: '2 g' },
      },
    });
  });

  it('updates nutrition fields without clearing unspecified existing metadata', async () => {
    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'beans',
      outletId: 'outlet-1',
      baseUnit: 'GRAM',
      onHand: new Prisma.Decimal(0),
      isActive: true,
    });
    itemUpdateRecord.mockResolvedValueOnce({ id: 'beans' });

    await service.updateItem('outlet-1', 'beans', {
      name: 'Beans',
      nutrition: { protein: '2 g' },
    });

    expect(itemUpdateRecord).toHaveBeenCalledWith({
      where: { id: 'beans' },
      data: { name: 'Beans', nutrition: { protein: '2 g' } },
    });
  });

  it('records the label scan as the nutrition source when it is saved', async () => {
    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'beans',
      outletId: 'outlet-1',
      baseUnit: 'GRAM',
      onHand: new Prisma.Decimal(0),
      isActive: true,
    });
    itemUpdateRecord.mockResolvedValueOnce({ id: 'beans' });

    await service.updateItem('outlet-1', 'beans', {
      nutrition: { takaranSaji: '100 ml', gula: '5 g' },
      nutritionSource: 'LABEL_OCR',
    });

    expect(itemUpdateRecord).toHaveBeenCalledWith({
      where: { id: 'beans' },
      data: {
        nutrition: { takaranSaji: '100 ml', gula: '5 g' },
        nutritionSource: 'LABEL_OCR',
        nutritionVerifiedAt: expect.any(Date),
      },
    });
  });

  it('rejects package tracking edits that would rewrite package history', async () => {
    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'milk',
      outletId: 'outlet-1',
      baseUnit: 'MILLILITER',
      onHand: new Prisma.Decimal(1000),
      isActive: true,
      packageLabel: 'box',
      packageQuantity: new Prisma.Decimal(1000),
      openedShelfLifeDays: 5,
    });
    packageLotCount.mockResolvedValueOnce(1);

    await expect(
      service.updateItem('outlet-1', 'milk', { packageQuantity: 900 }),
    ).rejects.toThrow('cannot change after package tracking has started');
    expect(itemUpdateRecord).not.toHaveBeenCalled();
  });

  it('clears optional nutrition fields when editing inventory metadata', async () => {
    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'beans',
      outletId: 'outlet-1',
      baseUnit: 'GRAM',
      onHand: new Prisma.Decimal(0),
      isActive: true,
    });
    itemUpdateRecord.mockResolvedValueOnce({ id: 'beans', nutrition: null });

    await service.updateItem('outlet-1', 'beans', {
      name: 'Beans',
      clearNutrition: true,
    });

    expect(itemUpdateRecord).toHaveBeenCalledWith({
      where: { id: 'beans' },
      data: {
        name: 'Beans',
        nutrition: Prisma.JsonNull,
        nutritionSource: null,
        nutritionVerifiedAt: null,
      },
    });
  });

  it('rejects invalid or unsafe inventory metadata updates', async () => {
    itemFindFirstRecord.mockResolvedValue({
      id: 'beans',
      outletId: 'outlet-1',
      baseUnit: 'GRAM',
      onHand: new Prisma.Decimal(0),
      isActive: true,
    });

    await expect(
      service.updateItem('outlet-1', 'beans', { name: '  ' }),
    ).rejects.toBeInstanceOf(ConflictException);
    await expect(
      service.updateItem('outlet-1', 'beans', { category: '  ' }),
    ).rejects.toBeInstanceOf(ConflictException);
    await expect(
      service.updateItem('outlet-1', 'beans', { isActive: false }),
    ).rejects.toThrow('Use the deactivate endpoint');
    expect(itemUpdateRecord).not.toHaveBeenCalled();
  });

  it('reactivates an archived inventory item without changing stock', async () => {
    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'beans',
      outletId: 'outlet-1',
      baseUnit: 'GRAM',
      isActive: false,
      onHand: new Prisma.Decimal(0),
      reservedQuantity: new Prisma.Decimal(0),
    });
    itemUpdateRecord.mockResolvedValueOnce({
      id: 'beans',
      isActive: true,
      onHand: new Prisma.Decimal(0),
    });

    await expect(
      service.updateItem('outlet-1', 'beans', { isActive: true }),
    ).resolves.toMatchObject({ id: 'beans', isActive: true });
    expect(itemUpdateRecord).toHaveBeenCalledWith({
      where: { id: 'beans' },
      data: { isActive: true },
    });
  });

  it('does not reactivate an archived inventory item while it has stock', async () => {
    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'beans',
      outletId: 'outlet-1',
      baseUnit: 'GRAM',
      isActive: false,
      onHand: new Prisma.Decimal(1),
      reservedQuantity: new Prisma.Decimal(0),
    });

    await expect(
      service.updateItem('outlet-1', 'beans', { isActive: true }),
    ).rejects.toThrow('Clear current stock');
    expect(itemUpdateRecord).not.toHaveBeenCalled();
  });

  it('archives inventory only when its stock and recipe/package history are clear', async () => {
    const tx = {
      recipeLine: { count: recipeLineCount },
      modifierOption: { count: jest.fn(async () => 0) },
      openedInventoryPackage: { count: openedPackageCount },
      inventoryPackageLot: { findMany: packageLotFindMany },
      inventoryItem: {
        updateMany: itemUpdateMany,
        findFirstOrThrow: itemFindFirstOrThrow,
      },
    };
    transaction.mockImplementation(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (client: typeof tx) => Promise<unknown>,
      ];
      return operation(tx);
    });
    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'beans',
      outletId: 'outlet-1',
      isActive: true,
      onHand: new Prisma.Decimal(0),
      reservedQuantity: new Prisma.Decimal(0),
    });
    recipeLineCount.mockResolvedValueOnce(0);
    openedPackageCount.mockResolvedValueOnce(0);
    packageLotFindMany.mockResolvedValueOnce([]);
    itemUpdateMany.mockResolvedValueOnce({ count: 1 });
    itemFindFirstOrThrow.mockResolvedValueOnce({
      id: 'beans',
      isActive: false,
    });

    await expect(service.deactivateItem('outlet-1', 'beans')).resolves.toEqual({
      id: 'beans',
      isActive: false,
    });
    expect(recipeLineCount).toHaveBeenCalledWith({
      where: { outletId: 'outlet-1', inventoryItemId: 'beans' },
    });
    expect(openedPackageCount).toHaveBeenCalledWith({
      where: { outletId: 'outlet-1', inventoryItemId: 'beans', status: 'OPEN' },
    });
    expect(packageLotFindMany).toHaveBeenCalledWith({
      where: {
        outletId: 'outlet-1',
        inventoryItemId: 'beans',
        sealedCount: { gt: 0 },
      },
      select: { id: true, sealedCount: true },
    });
    expect(itemUpdateMany).toHaveBeenCalledWith({
      where: {
        id: 'beans',
        outletId: 'outlet-1',
        isActive: true,
        onHand: 0,
        reservedQuantity: 0,
      },
      data: { isActive: false },
    });
  });

  it('does not archive stock, recipe-linked, open-package, or sealed-package inventory', async () => {
    const tx = {
      recipeLine: { count: recipeLineCount },
      modifierOption: { count: jest.fn(async () => 0) },
      openedInventoryPackage: { count: openedPackageCount },
      inventoryPackageLot: { findMany: packageLotFindMany },
      inventoryItem: {
        updateMany: itemUpdateMany,
        findFirstOrThrow: itemFindFirstOrThrow,
      },
    };
    transaction.mockImplementation(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (client: typeof tx) => Promise<unknown>,
      ];
      return operation(tx);
    });

    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'beans',
      outletId: 'outlet-1',
      isActive: true,
      onHand: new Prisma.Decimal(10),
      reservedQuantity: new Prisma.Decimal(0),
    });
    await expect(service.deactivateItem('outlet-1', 'beans')).rejects.toThrow(
      'Stock and reservations must be zero',
    );

    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'beans',
      outletId: 'outlet-1',
      isActive: true,
      onHand: new Prisma.Decimal(0),
      reservedQuantity: new Prisma.Decimal(0),
    });
    recipeLineCount.mockResolvedValueOnce(1);
    await expect(service.deactivateItem('outlet-1', 'beans')).rejects.toThrow(
      'Remove this item from menu recipes',
    );

    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'beans',
      outletId: 'outlet-1',
      isActive: true,
      onHand: new Prisma.Decimal(0),
      reservedQuantity: new Prisma.Decimal(0),
    });
    recipeLineCount.mockResolvedValueOnce(0);
    openedPackageCount.mockResolvedValueOnce(1);
    await expect(service.deactivateItem('outlet-1', 'beans')).rejects.toThrow(
      'Close or discard opened packages',
    );
    expect(itemUpdateRecord).not.toHaveBeenCalled();

    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'beans',
      outletId: 'outlet-1',
      isActive: true,
      onHand: new Prisma.Decimal(0),
      reservedQuantity: new Prisma.Decimal(0),
    });
    recipeLineCount.mockResolvedValueOnce(0);
    openedPackageCount.mockResolvedValueOnce(0);
    packageLotFindMany.mockResolvedValueOnce([
      { id: 'sealed-lot', sealedCount: 1 },
    ]);
    await expect(service.deactivateItem('outlet-1', 'beans')).rejects.toThrow(
      'Discard remaining sealed packages',
    );
    expect(itemUpdateMany).not.toHaveBeenCalled();
  });

  it('filters stock movements by item and half-open date range', async () => {
    const from = new Date('2026-01-01T00:00:00.000Z');
    const to = new Date('2026-01-08T00:00:00.000Z');
    const movements = [
      {
        id: 'movement-1',
        unitCostSnapshot: 25,
        valueDelta: 500,
        inventoryItem: { id: 'item-1', averageUnitCost: 25 },
        orderLine: {
          name: 'Latte',
          recipeSnapshot: [
            { name: 'Biji kopi', quantity: '18', baseUnit: 'GRAM' },
          ],
        },
      },
    ];
    movementFindMany.mockResolvedValueOnce(movements);
    await expect(
      service.listMovements('outlet-1', 'item-1', from, to),
    ).resolves.toEqual(movements);
    expect(movementFindMany).toHaveBeenCalledWith({
      where: {
        outletId: 'outlet-1',
        inventoryItemId: 'item-1',
        createdAt: { gte: from, lt: to },
      },
      include: {
        inventoryItem: true,
        orderLine: {
          select: {
            id: true,
            name: true,
            productId: true,
            quantity: true,
            recipeSnapshot: true,
            order: { select: { idempotencyKey: true } },
          },
        },
      },
      orderBy: [{ createdAt: 'desc' }, { id: 'desc' }],
      take: 500,
    });
  });

  it('hard-deletes an unreferenced inventory item', async () => {
    const tx = {
      inventoryItem: {
        findFirst: itemFindFirstRecord,
        deleteMany: inventoryItemDeleteMany,
        updateMany: itemUpdateMany,
      },
      recipeLine: { count: recipeLineCount },
      modifierOption: { count: jest.fn(async () => 0) },
      goodsReceiptLine: { count: receiptLineCount },
      stockMovement: { count: movementCount },
      inventoryPackageLot: {
        count: jest
          .fn<(...args: never[]) => Promise<unknown>>()
          .mockResolvedValue(0),
      },
      openedInventoryPackage: {
        count: jest
          .fn<(...args: never[]) => Promise<unknown>>()
          .mockResolvedValue(0),
      },
    };
    transaction.mockImplementation(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (client: typeof tx) => Promise<unknown>,
      ];
      return operation(tx);
    });
    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'unused',
      outletId: 'outlet-1',
      isActive: true,
      onHand: new Prisma.Decimal(0),
      reservedQuantity: new Prisma.Decimal(0),
    });
    recipeLineCount.mockResolvedValueOnce(0);
    receiptLineCount.mockResolvedValueOnce(0);
    movementCount.mockResolvedValueOnce(0);
    inventoryItemDeleteMany.mockResolvedValueOnce({ count: 1 });

    await expect(
      service.deleteItem('outlet-1', 'unused'),
    ).resolves.toMatchObject({ deleted: true, archived: false });
    expect(inventoryItemDeleteMany).toHaveBeenCalledWith({
      where: { id: 'unused', outletId: 'outlet-1', onHand: 0 },
    });
  });

  it('archives inventory history and blocks deletion while stock or recipe use remains', async () => {
    const tx = {
      inventoryItem: {
        findFirst: itemFindFirstRecord,
        updateMany: itemUpdateMany,
        deleteMany: inventoryItemDeleteMany,
      },
      modifierOption: { count: jest.fn(async () => 0) },
      $executeRaw: jest
        .fn<(...args: never[]) => Promise<unknown>>()
        .mockResolvedValue(1),
      recipeLine: { count: recipeLineCount },
      goodsReceiptLine: { count: receiptLineCount },
      stockMovement: { count: movementCount },
      inventoryPackageLot: {
        count: (args: { where: { sealedCount?: unknown } }) =>
          args.where.sealedCount
            ? Promise.resolve(0)
            : packageLotCount({ where: args.where } as never),
      },
      openedInventoryPackage: {
        count: (args: { where: { status?: string } }) =>
          args.where.status
            ? openedPackageCount({ where: args.where } as never)
            : Promise.resolve(0),
      },
    };
    transaction.mockImplementation(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (client: typeof tx) => Promise<unknown>,
      ];
      return operation(tx);
    });
    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'used',
      outletId: 'outlet-1',
      isActive: true,
      onHand: new Prisma.Decimal(0),
      reservedQuantity: new Prisma.Decimal(0),
    });
    recipeLineCount.mockResolvedValueOnce(0);
    receiptLineCount.mockResolvedValueOnce(1);
    movementCount.mockResolvedValueOnce(1);
    packageLotCount.mockResolvedValueOnce(0);
    openedPackageCount.mockResolvedValueOnce(0);
    itemUpdateMany.mockResolvedValueOnce({ count: 1 });

    await expect(service.deleteItem('outlet-1', 'used')).resolves.toMatchObject(
      {
        deleted: false,
        archived: true,
        message: expect.stringContaining('riwayat penerimaan'),
      },
    );
    expect(itemUpdateMany).toHaveBeenCalledWith({
      where: { id: 'used', outletId: 'outlet-1', isActive: true, onHand: 0 },
      data: { isActive: false },
    });

    itemFindFirstRecord.mockResolvedValueOnce({
      id: 'active',
      outletId: 'outlet-1',
      isActive: true,
      onHand: new Prisma.Decimal(0),
      reservedQuantity: new Prisma.Decimal(0),
    });
    recipeLineCount.mockResolvedValueOnce(1);
    receiptLineCount.mockResolvedValueOnce(0);
    movementCount.mockResolvedValueOnce(0);
    packageLotCount.mockResolvedValueOnce(0);
    openedPackageCount.mockResolvedValueOnce(0);
    await expect(service.deleteItem('outlet-1', 'active')).rejects.toThrow(
      'masih dipakai di resep',
    );
  });

  it('hard-deletes an unused recipe and only deletes a linked menu without order history', async () => {
    const tx = {
      inventoryRecipe: {
        findFirst: recipeFindFirst,
        delete: inventoryRecipeDelete,
      },
      orderLine: { count: jest.fn<(...args: never[]) => Promise<unknown>>() },
      recipeComponent: { count: recipeComponentCount },
      menuItem: { delete: menuDelete, update: menuUpdate },
      menuAvailabilityEvent: { deleteMany: jest.fn() },
      menuPriceHistory: { deleteMany: jest.fn() },
      menuRecipeVersion: { deleteMany: jest.fn() },
      discountPresetMenu: { deleteMany: jest.fn() },
      menuDevelopment: { updateMany: jest.fn() },
    };
    transaction.mockImplementation(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (client: typeof tx) => Promise<unknown>,
      ];
      return operation(tx);
    });
    recipeFindFirst.mockResolvedValueOnce({
      id: 'recipe-1',
      outletId: 'outlet-1',
      menuItemId: 'menu-1',
    });
    tx.orderLine.count.mockResolvedValueOnce(0);
    recipeComponentCount.mockResolvedValueOnce(0);
    inventoryRecipeDelete.mockResolvedValueOnce({});
    menuDelete.mockResolvedValueOnce({});

    await expect(
      service.deleteRecipe('outlet-1', 'recipe-1'),
    ).resolves.toMatchObject({ deleted: true, menuDeleted: true });
    expect(inventoryRecipeDelete).toHaveBeenCalledWith({
      where: { id: 'recipe-1' },
    });
    expect(menuDelete).toHaveBeenCalledWith({ where: { id: 'menu-1' } });
    for (const model of [
      'menuAvailabilityEvent',
      'menuPriceHistory',
      'menuRecipeVersion',
      'discountPresetMenu',
    ] as const) {
      expect(tx[model].deleteMany).toHaveBeenCalledWith({
        where: { outletId: 'outlet-1', menuItemId: 'menu-1' },
      });
    }
    expect(tx.menuDevelopment.updateMany).toHaveBeenCalledWith({
      where: { outletId: 'outlet-1', menuItemId: 'menu-1' },
      data: { menuItemId: null },
    });
  });

  it('keeps a linked menu inactive when recipe deletion would orphan order history', async () => {
    const tx = {
      inventoryRecipe: {
        findFirst: recipeFindFirst,
        delete: inventoryRecipeDelete,
      },
      orderLine: { count: jest.fn<(...args: never[]) => Promise<unknown>>() },
      recipeComponent: { count: recipeComponentCount },
      menuItem: { delete: menuDelete, update: menuUpdate },
    };
    transaction.mockImplementation(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (client: typeof tx) => Promise<unknown>,
      ];
      return operation(tx);
    });
    recipeFindFirst.mockResolvedValueOnce({
      id: 'recipe-2',
      outletId: 'outlet-1',
      menuItemId: 'menu-2',
    });
    tx.orderLine.count.mockResolvedValueOnce(2);
    recipeComponentCount.mockResolvedValueOnce(0);
    inventoryRecipeDelete.mockResolvedValueOnce({});
    menuUpdate.mockResolvedValueOnce({});

    await expect(
      service.deleteRecipe('outlet-1', 'recipe-2'),
    ).resolves.toMatchObject({
      deleted: true,
      menuDeleted: false,
      menuArchived: true,
      message: expect.stringContaining('riwayat order'),
    });
    expect(menuUpdate).toHaveBeenCalledWith({
      where: { id: 'menu-2' },
      data: { status: 'INACTIVE', inventoryTracked: false },
    });
    expect(menuDelete).not.toHaveBeenCalled();
  });

  it('blocks deleting a recipe that is used as a component', async () => {
    const tx = {
      inventoryRecipe: {
        findFirst: recipeFindFirst,
        delete: inventoryRecipeDelete,
      },
      recipeComponent: { count: recipeComponentCount },
    };
    transaction.mockImplementationOnce(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (client: typeof tx) => Promise<unknown>,
      ];
      return operation(tx);
    });
    recipeFindFirst.mockResolvedValueOnce({
      id: 'espresso-recipe',
      outletId: 'outlet-1',
      menuItemId: null,
    });
    recipeComponentCount.mockResolvedValueOnce(1);

    await expect(
      service.deleteRecipe('outlet-1', 'espresso-recipe'),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(inventoryRecipeDelete).not.toHaveBeenCalled();
  });

  it('rejects invalid or cross-outlet subrecipes without opening a write transaction', async () => {
    menuFindFirst.mockResolvedValueOnce({
      id: 'latte-menu',
      modifierGroups: [],
    });
    menuFindFirst.mockResolvedValueOnce({
      id: 'latte-menu',
      modifierGroups: [],
    });
    recipeFindMany.mockResolvedValueOnce([]);
    await expect(
      service.createRecipe(
        'outlet-1',
        {
          name: 'Latte',
          menuCode: 'latte',
          createMenu: false,
          lines: [],
          components: [{ recipeId: 'foreign-recipe', quantity: 1 }],
        },
        'OWNER',
      ),
    ).rejects.toBeInstanceOf(NotFoundException);
    expect(transaction).not.toHaveBeenCalled();

    recipeFindMany.mockResolvedValueOnce([
      {
        id: 'espresso',
        sizes: [],
        components: [{ id: 'nested-component' }],
        lines: [
          {
            inventoryItemId: 'beans',
            modifierId: '',
            quantity: new Prisma.Decimal(18),
            inventoryItem: {
              averageUnitCost: new Prisma.Decimal(3),
              isActive: true,
            },
          },
        ],
      },
    ]);
    await expect(
      service.createRecipe(
        'outlet-1',
        {
          name: 'Latte',
          menuCode: 'latte',
          createMenu: false,
          lines: [],
          components: [{ recipeId: 'espresso', quantity: 1 }],
        },
        'OWNER',
      ),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(transaction).not.toHaveBeenCalled();
  });

  it('expands subrecipe HPP and lists eligible components for the mobile editor', async () => {
    recipeFindMany.mockResolvedValueOnce([
      {
        id: 'espresso-recipe',
        name: 'Espresso',
        menuItemId: null,
        sizes: [],
        components: [],
        menuItem: null,
        lines: [
          {
            inventoryItemId: 'beans',
            modifierId: '',
            quantity: new Prisma.Decimal(18),
            inventoryItem: {
              id: 'beans',
              name: 'Coffee beans',
              baseUnit: 'GRAM',
              averageUnitCost: new Prisma.Decimal(3),
              isActive: true,
            },
          },
        ],
      },
      {
        id: 'latte-recipe',
        name: 'Latte',
        menuItemId: 'latte-menu',
        usedIn: [],
        components: [
          {
            id: 'latte-espresso',
            componentRecipeId: 'espresso-recipe',
            quantity: new Prisma.Decimal(1),
            componentRecipe: {
              id: 'espresso-recipe',
              name: 'Espresso',
              sizes: [],
              menuItem: null,
              lines: [
                {
                  inventoryItemId: 'beans',
                  modifierId: '',
                  quantity: new Prisma.Decimal(18),
                  inventoryItem: {
                    id: 'beans',
                    name: 'Coffee beans',
                    baseUnit: 'GRAM',
                    averageUnitCost: new Prisma.Decimal(3),
                    isActive: true,
                  },
                },
              ],
              components: [],
            },
          },
        ],
        menuItem: {
          id: 'latte-menu',
          code: 'latte',
          name: 'Latte',
          category: 'Coffee',
          inventoryTracked: true,
          modifierGroups: [],
          price: 100,
          targetMarginPercent: 60,
        },
        sizes: [],
        lines: [
          {
            inventoryItemId: 'milk',
            modifierId: '',
            quantity: new Prisma.Decimal(150),
            inventoryItem: {
              id: 'milk',
              name: 'Milk',
              baseUnit: 'MILLILITER',
              averageUnitCost: new Prisma.Decimal(2),
              isActive: true,
            },
          },
        ],
      },
    ]);

    const recipes = await service.listRecipes('outlet-1');
    expect(recipes[1]).toMatchObject({
      availableSubrecipes: [
        { id: 'espresso-recipe', name: 'Espresso', hpp: 54 },
      ],
      hpp: 354,
      components: [
        {
          id: 'latte-espresso',
          recipeId: 'espresso-recipe',
          recipe: {
            id: 'espresso-recipe',
            name: 'Espresso',
            menuCode: null,
            menuName: null,
            lines: [
              {
                inventoryItemId: 'beans',
                modifierId: '',
                quantity: new Prisma.Decimal(18),
              },
            ],
          },
        },
      ],
    });
  });

  it('returns cost data for recipes as part of the shared inventory view', async () => {
    recipeFindMany.mockResolvedValueOnce([
      {
        id: 'recipe-1',
        name: 'Latte',
        menuItemId: 'menu-1',
        sizes: [],
        components: [],
        usedIn: [],
        menuItem: {
          id: 'menu-1',
          code: 'latte',
          name: 'Latte',
          inventoryTracked: true,
          modifierGroups: [],
          price: 100,
          targetMarginPercent: 60,
        },
        lines: [
          {
            inventoryItemId: 'beans',
            modifierId: '',
            quantity: 18,
            inventoryItem: {
              id: 'beans',
              name: 'Coffee beans',
              baseUnit: 'GRAM',
              averageUnitCost: 24,
            },
          },
        ],
      },
    ]);

    await expect(service.listRecipes('outlet-1')).resolves.toEqual([
      {
        id: 'recipe-1',
        code: 'latte',
        name: 'Latte',
        menuCode: 'latte',
        menuItemId: 'menu-1',
        menuName: 'Latte',
        category: 'Menu',
        price: 100,
        targetMarginPercent: 60,
        inventoryTracked: true,
        modifierGroups: [],
        isSubrecipe: false,
        availableSubrecipes: [],
        hpp: 432,
        variantCosts: [],
        sizeVariants: [],
        components: [],
        lines: [
          {
            inventoryItemId: 'beans',
            modifierId: '',
            quantity: 18,
            inventoryItem: {
              id: 'beans',
              name: 'Coffee beans',
              baseUnit: 'GRAM',
              averageUnitCost: 24,
            },
          },
        ],
      },
    ]);
    expect(recipeFindMany).toHaveBeenCalledWith({
      where: { outletId: 'outlet-1' },
      orderBy: [{ name: 'asc' }, { id: 'asc' }],
      include: {
        menuItem: {
          include: {
            modifierMappings: {
              where: { isActive: true },
              include: {
                group: true,
                options: {
                  where: { isActive: true },
                  include: {
                    modifier: {
                      include: { inventoryItem: true },
                    },
                  },
                },
              },
            },
          },
        },
        lines: {
          include: { inventoryItem: true, replacesInventoryItem: true },
          orderBy: [{ modifierId: 'asc' }, { inventoryItemId: 'asc' }],
        },
        sizes: {
          where: { isActive: true },
          orderBy: [{ sortOrder: 'asc' }, { id: 'asc' }],
          include: {
            lines: {
              include: {
                inventoryItem: true,
                componentRecipe: {
                  include: { lines: { include: { inventoryItem: true } } },
                },
              },
            },
          },
        },
        components: {
          include: {
            componentRecipe: {
              include: {
                menuItem: true,
                lines: { include: { inventoryItem: true } },
                components: { select: { id: true } },
              },
            },
          },
          orderBy: [{ componentRecipeId: 'asc' }],
        },
      },
    });
  });

  it('creates a named recipe, categories its milk measure and links it to a menu atomically', async () => {
    const menuItem = { id: 'menu-id', modifierGroups: [] };
    menuFindFirst.mockResolvedValueOnce(menuItem);
    itemFindMany.mockResolvedValueOnce([
      { id: 'milk', baseUnit: 'MILLILITER', isActive: true },
    ]);
    const versionCreate = jest
      .fn<
        (args: {
          data: {
            outletId: string;
            components: { create: Array<Record<string, unknown>> };
          };
        }) => Promise<unknown>
      >()
      .mockResolvedValue({ id: 'version-1' });
    const tx = {
      inventoryRecipe: {
        create: jest
          .fn<() => Promise<unknown>>()
          .mockResolvedValue({ id: 'recipe-1' }),
        findUniqueOrThrow: jest.fn<() => Promise<unknown>>().mockResolvedValue({
          id: 'recipe-1',
          lines: [
            {
              modifierId: '',
              replacesInventoryItemId: null,
              quantity: new Prisma.Decimal(18),
              inventoryItem: {
                id: 'beans',
                code: 'beans',
                name: 'Beans',
                baseUnit: 'GRAM',
                averageUnitCost: new Prisma.Decimal(3),
              },
            },
            {
              modifierId: '',
              replacesInventoryItemId: null,
              quantity: new Prisma.Decimal(150),
              inventoryItem: {
                id: 'milk',
                code: 'milk',
                name: 'Milk',
                baseUnit: 'MILLILITER',
                averageUnitCost: new Prisma.Decimal(35),
              },
            },
          ],
          components: [],
        }),
      },
      menuRecipeVersion: {
        findFirst: jest.fn<() => Promise<unknown>>().mockResolvedValue(null),
        count: jest.fn<() => Promise<unknown>>().mockResolvedValue(0),
        create: versionCreate,
      },
      recipeLine: {
        createMany: jest
          .fn<() => Promise<unknown>>()
          .mockResolvedValue({ count: 1 }),
      },
      recipeComponent: {
        createMany: jest.fn<() => Promise<unknown>>().mockResolvedValue({
          count: 0,
        }),
      },
      menuItem: {
        findMany: jest.fn<() => Promise<unknown>>().mockResolvedValue([]),
        update: jest.fn<() => Promise<unknown>>().mockResolvedValue({}),
      },
      menuAvailabilityEvent: {
        create: jest.fn<() => Promise<unknown>>().mockResolvedValue({}),
        findFirst: jest.fn<() => Promise<unknown>>().mockResolvedValue(null),
      },
    };
    transaction.mockImplementation(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (client: typeof tx) => Promise<unknown>,
      ];
      return operation(tx);
    });

    await expect(
      service.createRecipe('outlet-1', {
        name: 'Latte vanilla',
        category: 'Kopi Susu',
        menuCode: 'latte',
        lines: [{ inventoryItemId: 'milk', quantity: 150 }],
      }),
    ).resolves.toMatchObject({ id: 'recipe-1' });
    const versionCreateData = versionCreate.mock.calls[0][0].data;
    expect(versionCreateData.outletId).toBe('outlet-1');
    expect(versionCreateData.components.create.length).toBeGreaterThan(0);
    expect(
      versionCreateData.components.create.every(
        (component) => !('outletId' in component),
      ),
    ).toBe(true);
    expect(tx.inventoryRecipe.create).toHaveBeenCalledWith({
      data: {
        outletId: 'outlet-1',
        name: 'Latte vanilla',
        menuItemId: 'menu-id',
        brewBaseId: null,
        targetYieldMl: null,
      },
    });
    expect(tx.recipeLine.createMany).toHaveBeenCalledWith({
      data: [
        expect.objectContaining({
          outletId: 'outlet-1',
          recipeId: 'recipe-1',
          menuItemId: 'menu-id',
          inventoryItemId: 'milk',
          modifierId: '',
          quantity: expect.any(Prisma.Decimal),
        }),
      ],
    });
    expect(tx.menuItem.update).toHaveBeenCalledWith({
      where: { id: 'menu-id' },
      data: {
        category: 'Kopi Susu',
        inventoryTracked: true,
        recipeKnown: true,
        recipeUnknownSince: null,
      },
    });
  });

  it('creates an active cashier menu and links a new Owner recipe in one transaction', async () => {
    itemFindMany.mockResolvedValueOnce([
      {
        id: 'beans',
        baseUnit: 'GRAM',
        isActive: true,
        averageUnitCost: new Prisma.Decimal(3),
      },
    ]);
    const menuCreate = jest
      .fn<(...args: never[]) => Promise<unknown>>()
      .mockResolvedValue({
        id: 'menu-new',
        code: 'kopi-susu',
        name: 'Kopi Susu',
        price: 135,
        status: 'ACTIVE',
        inventoryTracked: true,
        modifierGroups: [],
      });
    const menuFindFirstInTransaction = jest
      .fn<(...args: never[]) => Promise<unknown>>()
      .mockResolvedValueOnce({ id: 'menu-existing' })
      .mockResolvedValueOnce(null);
    const recipeCreate = jest
      .fn<(...args: never[]) => Promise<unknown>>()
      .mockResolvedValue({ id: 'recipe-new' });
    const recipeFindUniqueOrThrow = jest
      .fn<(...args: never[]) => Promise<unknown>>()
      .mockResolvedValue({
        id: 'recipe-new',
        menuItemId: 'menu-new',
        lines: [
          {
            modifierId: '',
            replacesInventoryItemId: null,
            quantity: new Prisma.Decimal(18),
            inventoryItem: {
              id: 'beans',
              code: 'beans',
              name: 'Beans',
              baseUnit: 'GRAM',
              averageUnitCost: new Prisma.Decimal(3),
            },
          },
        ],
        components: [],
      });
    const lineCreateMany = jest
      .fn<(...args: never[]) => Promise<unknown>>()
      .mockResolvedValue({ count: 1 });
    const tx = {
      menuItem: {
        findFirst: menuFindFirstInTransaction,
        findMany: jest.fn<() => Promise<unknown>>().mockResolvedValue([]),
        update: jest.fn<() => Promise<unknown>>().mockResolvedValue({}),
        create: menuCreate,
      },
      menuAvailabilityEvent: {
        create: jest.fn<() => Promise<unknown>>().mockResolvedValue({}),
      },
      menuPriceHistory: {
        create: jest.fn<() => Promise<unknown>>().mockResolvedValue({}),
      },
      menuRecipeVersion: {
        findFirst: jest.fn<() => Promise<unknown>>().mockResolvedValue(null),
        count: jest.fn<() => Promise<unknown>>().mockResolvedValue(0),
        create: jest
          .fn<() => Promise<unknown>>()
          .mockResolvedValue({ id: 'version-1' }),
      },
      inventoryRecipe: {
        create: recipeCreate,
        findUniqueOrThrow: recipeFindUniqueOrThrow.mockResolvedValue({
          id: 'recipe-new',
          menuItemId: 'menu-new',
          lines: [
            {
              modifierId: '',
              replacesInventoryItemId: null,
              quantity: new Prisma.Decimal(18),
              inventoryItem: {
                id: 'beans',
                code: 'beans',
                name: 'Beans',
                baseUnit: 'GRAM',
                averageUnitCost: new Prisma.Decimal(3),
              },
            },
          ],
          components: [],
        }),
      },
      recipeLine: { createMany: lineCreateMany },
    };
    transaction.mockImplementation(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (client: typeof tx) => Promise<unknown>,
      ];
      return operation(tx);
    });

    await expect(
      service.createRecipe(
        'outlet-1',
        {
          name: 'Café Susu',
          category: 'Signature',
          createMenu: true,
          targetMarginPercent: 60,
          lines: [{ inventoryItemId: 'beans', quantity: 18 }],
        },
        'OWNER',
      ),
    ).resolves.toMatchObject({ id: 'recipe-new', menuItemId: 'menu-new' });

    expect(menuFindFirstInTransaction).toHaveBeenNthCalledWith(1, {
      where: { outletId: 'outlet-1', code: 'cafe-susu' },
      select: { id: true },
    });
    expect(menuFindFirstInTransaction).toHaveBeenNthCalledWith(2, {
      where: { outletId: 'outlet-1', code: 'cafe-susu-2' },
      select: { id: true },
    });
    expect(menuCreate).toHaveBeenCalledWith({
      data: {
        outletId: 'outlet-1',
        code: 'cafe-susu-2',
        name: 'Café Susu',
        category: 'Signature',
        description: '',
        price: 135,
        targetMarginPercent: 60,
        modifierGroups: [],
        inventoryTracked: true,
        status: 'ACTIVE',
        recipeKnown: true,
        recipeUnknownSince: null,
      },
    });
    expect(recipeCreate).toHaveBeenCalledWith({
      data: {
        outletId: 'outlet-1',
        name: 'Café Susu',
        menuItemId: 'menu-new',
        brewBaseId: null,
        targetYieldMl: null,
      },
    });
    expect(lineCreateMany).toHaveBeenCalledWith({
      data: [
        expect.objectContaining({
          menuItemId: 'menu-new',
          recipeId: 'recipe-new',
          inventoryItemId: 'beans',
        }),
      ],
    });
    expect(transaction).toHaveBeenCalledTimes(1);
  });

  it('calculates HPP and persists the margin-based menu price with a new recipe', async () => {
    menuFindFirst.mockResolvedValueOnce({ id: 'menu-id', modifierGroups: [] });
    itemFindMany.mockResolvedValueOnce([
      {
        id: 'beans',
        baseUnit: 'GRAM',
        isActive: true,
        averageUnitCost: new Prisma.Decimal(3),
      },
      {
        id: 'milk',
        baseUnit: 'MILLILITER',
        isActive: true,
        averageUnitCost: new Prisma.Decimal(35),
      },
    ]);
    const tx = {
      inventoryRecipe: {
        create: jest
          .fn<() => Promise<unknown>>()
          .mockResolvedValue({ id: 'recipe-1' }),
        findUniqueOrThrow: jest.fn<() => Promise<unknown>>().mockResolvedValue({
          id: 'recipe-1',
          lines: [
            {
              modifierId: '',
              replacesInventoryItemId: null,
              quantity: new Prisma.Decimal(18),
              inventoryItem: {
                id: 'beans',
                code: 'beans',
                name: 'Beans',
                baseUnit: 'GRAM',
                averageUnitCost: new Prisma.Decimal(3),
              },
            },
            {
              modifierId: '',
              replacesInventoryItemId: null,
              quantity: new Prisma.Decimal(150),
              inventoryItem: {
                id: 'milk',
                code: 'milk',
                name: 'Milk',
                baseUnit: 'MILLILITER',
                averageUnitCost: new Prisma.Decimal(35),
              },
            },
          ],
          components: [],
        }),
      },
      menuRecipeVersion: {
        findFirst: jest.fn<() => Promise<unknown>>().mockResolvedValue(null),
        count: jest.fn<() => Promise<unknown>>().mockResolvedValue(0),
        create: jest
          .fn<() => Promise<unknown>>()
          .mockResolvedValue({ id: 'version-1' }),
      },
      recipeLine: {
        createMany: jest
          .fn<() => Promise<unknown>>()
          .mockResolvedValue({ count: 2 }),
      },
      recipeComponent: {
        createMany: jest.fn<() => Promise<unknown>>().mockResolvedValue({
          count: 0,
        }),
      },
      menuItem: {
        findMany: jest.fn<() => Promise<unknown>>().mockResolvedValue([]),
        update: jest.fn<() => Promise<unknown>>().mockResolvedValue({}),
      },
      menuAvailabilityEvent: {
        create: jest.fn<() => Promise<unknown>>().mockResolvedValue({}),
        findFirst: jest.fn<() => Promise<unknown>>().mockResolvedValue(null),
      },
    };
    transaction.mockImplementation(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (client: typeof tx) => Promise<unknown>,
      ];
      return operation(tx);
    });

    await expect(
      service.createRecipe(
        'outlet-1',
        {
          name: 'Latte',
          category: 'Coffee',
          menuCode: 'latte',
          targetMarginPercent: 60,
          lines: [
            { inventoryItemId: 'beans', quantity: 18 },
            { inventoryItemId: 'milk', quantity: 150 },
          ],
        },
        'OWNER',
      ),
    ).resolves.toMatchObject({ id: 'recipe-1' });
    expect(tx.menuItem.update).toHaveBeenCalledWith({
      where: { id: 'menu-id' },
      data: {
        category: 'Coffee',
        inventoryTracked: true,
        recipeKnown: true,
        recipeUnknownSince: null,
        price: 13260,
        targetMarginPercent: 60,
      },
    });
    const pricing = (tx.menuItem.update as jest.Mock).mock.calls.find(
      ([argument]) =>
        (argument as { data?: { price?: number } }).data?.price !== undefined,
    )?.[0] as { data: { price: number; targetMarginPercent: number } };
    expect(pricing.data.price).toBe(13260);
    expect(pricing.data.targetMarginPercent).toBe(60);
  });

  it('recalculates and persists menu pricing when an Owner edits recipe quantities', async () => {
    recipeFindFirst.mockResolvedValueOnce({
      id: 'recipe-1',
      menuItemId: 'menu-id',
      menuItem: { id: 'menu-id' },
      sizes: [],
      components: [],
      lines: [],
    });
    menuFindFirst.mockResolvedValueOnce({ id: 'menu-id', modifierGroups: [] });
    itemFindMany.mockResolvedValueOnce([
      {
        id: 'beans',
        baseUnit: 'GRAM',
        isActive: true,
        averageUnitCost: new Prisma.Decimal(3),
      },
      {
        id: 'milk',
        baseUnit: 'MILLILITER',
        isActive: true,
        averageUnitCost: new Prisma.Decimal(35),
      },
    ]);
    const recipeUpdate = jest
      .fn<() => Promise<unknown>>()
      .mockResolvedValue({ id: 'recipe-1' });
    const menuUpdate = jest.fn<() => Promise<unknown>>().mockResolvedValue({});
    const tx = {
      recipeLine: {
        deleteMany: jest
          .fn<() => Promise<unknown>>()
          .mockResolvedValue({ count: 2 }),
        createMany: jest
          .fn<() => Promise<unknown>>()
          .mockResolvedValue({ count: 2 }),
      },
      recipeComponent: {
        deleteMany: jest
          .fn<() => Promise<unknown>>()
          .mockResolvedValue({ count: 0 }),
      },
      recipeSizeVariant: {
        updateMany: sizeVariantUpdateMany.mockResolvedValue({ count: 0 }),
        create: sizeVariantCreate.mockResolvedValue({}),
      },
      menuItem: {
        update: menuUpdate,
        findMany: jest.fn<() => Promise<unknown>>().mockResolvedValue([]),
      },
      menuAvailabilityEvent: {
        create: jest.fn<() => Promise<unknown>>().mockResolvedValue({}),
        findFirst: jest.fn<() => Promise<unknown>>().mockResolvedValue(null),
      },
      inventoryRecipe: { update: recipeUpdate },
    };
    transaction.mockImplementation(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (client: typeof tx) => Promise<unknown>,
      ];
      return operation(tx);
    });

    await expect(
      service.updateRecipe(
        'outlet-1',
        'recipe-1',
        {
          name: 'Latte',
          category: 'Coffee',
          menuCode: 'latte',
          targetMarginPercent: 60,
          lines: [
            { inventoryItemId: 'beans', quantity: 18 },
            { inventoryItemId: 'milk', quantity: 150 },
          ],
        },
        'OWNER',
      ),
    ).resolves.toMatchObject({ id: 'recipe-1' });
    expect(menuUpdate).toHaveBeenCalledWith({
      where: { id: 'menu-id' },
      data: {
        category: 'Coffee',
        inventoryTracked: true,
        recipeKnown: true,
        recipeUnknownSince: null,
        price: 13260,
        targetMarginPercent: 60,
      },
    });
    expect(recipeUpdate).toHaveBeenCalled();
  });

  it('prevents Barista from setting menu pricing without blocking recipe edits', async () => {
    await expect(
      service.createRecipe(
        'outlet-1',
        {
          name: 'Latte',
          category: 'Coffee',
          menuCode: 'latte',
          targetMarginPercent: 60,
          lines: [{ inventoryItemId: 'beans', quantity: 18 }],
        },
        'BARISTA',
      ),
    ).rejects.toBeInstanceOf(ForbiddenException);
    expect(menuFindFirst).not.toHaveBeenCalled();
    expect(transaction).not.toHaveBeenCalled();

    await expect(
      service.createRecipe(
        'outlet-1',
        {
          name: 'Standalone Barista recipe',
          category: 'Menu',
          lines: [{ inventoryItemId: 'beans', quantity: 18 }],
        },
        'BARISTA',
      ),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(transaction).not.toHaveBeenCalled();

    const baristaMenuCreate = jest
      .fn<(...args: never[]) => Promise<unknown>>()
      .mockResolvedValue({
        id: 'barista-menu',
        code: 'barista-latte',
        name: 'Barista Latte',
        category: 'Kopi barista',
        price: 135,
        targetMarginPercent: 60,
      });
    const baristaMenuFind = jest
      .fn<(...args: never[]) => Promise<unknown>>()
      .mockResolvedValue(null);
    const baristaRecipeCreate = jest
      .fn<(...args: never[]) => Promise<unknown>>()
      .mockResolvedValue({ id: 'barista-recipe' });
    const baristaRecipeResult = jest
      .fn<(...args: never[]) => Promise<unknown>>()
      .mockResolvedValue({
        id: 'barista-recipe',
        menuItemId: 'barista-menu',
        menuItem: { id: 'barista-menu' },
        lines: [],
        components: [],
      });
    const baristaLineCreate = jest
      .fn<(...args: never[]) => Promise<unknown>>()
      .mockResolvedValue({ count: 1 });
    const baristaComponentCreate = jest
      .fn<(...args: never[]) => Promise<unknown>>()
      .mockResolvedValue({ count: 0 });
    const baristaTx = {
      menuItem: {
        create: baristaMenuCreate,
        findFirst: baristaMenuFind,
        findMany: jest.fn<() => Promise<unknown>>().mockResolvedValue([]),
        update: jest.fn<() => Promise<unknown>>().mockResolvedValue({}),
      },
      menuAvailabilityEvent: {
        create: jest.fn<() => Promise<unknown>>().mockResolvedValue({}),
        findFirst: jest.fn<() => Promise<unknown>>().mockResolvedValue(null),
      },
      menuPriceHistory: {
        create: jest
          .fn<(...args: never[]) => Promise<unknown>>()
          .mockResolvedValue({}),
      },
      menuRecipeVersion: {
        findFirst: jest
          .fn<(...args: never[]) => Promise<unknown>>()
          .mockResolvedValue(null),
        count: jest
          .fn<(...args: never[]) => Promise<unknown>>()
          .mockResolvedValue(0),
        create: jest
          .fn<(...args: never[]) => Promise<unknown>>()
          .mockResolvedValue({ id: 'version-1' }),
      },
      recipeComponent: { createMany: baristaComponentCreate },
      inventoryRecipe: {
        create: baristaRecipeCreate,
        findUniqueOrThrow: baristaRecipeResult,
      },
      recipeSizeVariant: { create: jest.fn(async () => ({})) },
      recipeLine: { createMany: baristaLineCreate },
    };
    itemFindMany.mockResolvedValueOnce([
      {
        id: 'beans',
        baseUnit: 'GRAM',
        isActive: true,
        averageUnitCost: new Prisma.Decimal(3),
      },
    ]);
    transaction.mockImplementationOnce(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (client: typeof baristaTx) => Promise<unknown>,
      ];
      return operation(baristaTx);
    });

    await expect(
      service.createRecipe(
        'outlet-1',
        {
          name: 'Barista Latte',
          category: 'Kopi barista',
          createMenu: true,
          lines: [{ inventoryItemId: 'beans', quantity: 18 }],
        },
        'BARISTA',
      ),
    ).resolves.toMatchObject({
      id: 'barista-recipe',
      menuItemId: 'barista-menu',
    });
    expect(baristaMenuCreate).toHaveBeenCalledWith({
      data: expect.objectContaining({
        name: 'Barista Latte',
        category: 'Kopi barista',
        price: 135,
        targetMarginPercent: 60,
        status: 'ACTIVE',
      }),
    });
    expect(baristaRecipeCreate).toHaveBeenCalledWith({
      data: {
        outletId: 'outlet-1',
        name: 'Barista Latte',
        menuItemId: 'barista-menu',
        brewBaseId: null,
        targetYieldMl: null,
      },
    });
    expect(baristaLineCreate).toHaveBeenCalled();

    await expect(
      service.createRecipe(
        'outlet-1',
        {
          name: 'Barista cannot price',
          category: 'Menu',
          createMenu: true,
          targetMarginPercent: 35,
          lines: [{ inventoryItemId: 'beans', quantity: 18 }],
        },
        'BARISTA',
      ),
    ).rejects.toBeInstanceOf(ForbiddenException);

    await expect(
      service.updateRecipe(
        'outlet-1',
        'recipe-1',
        {
          name: 'Latte',
          category: 'Coffee',
          menuCode: 'latte',
          targetMarginPercent: 60,
          lines: [{ inventoryItemId: 'beans', quantity: 20 }],
        },
        'BARISTA',
      ),
    ).rejects.toBeInstanceOf(ForbiddenException);

    const updateMenuCreate = jest
      .fn<(...args: never[]) => Promise<unknown>>()
      .mockResolvedValue({ id: 'updated-menu', price: 135 });
    const updateMenuFind = jest
      .fn<(...args: never[]) => Promise<unknown>>()
      .mockResolvedValue(null);
    const updateRecipeLines = {
      deleteMany: jest
        .fn<(...args: never[]) => Promise<unknown>>()
        .mockResolvedValue({ count: 1 }),
      createMany: jest
        .fn<(...args: never[]) => Promise<unknown>>()
        .mockResolvedValue({ count: 1 }),
    };
    const updateRecipeRecord = jest
      .fn<(...args: never[]) => Promise<unknown>>()
      .mockResolvedValue({
        id: 'recipe-existing',
        menuItemId: 'updated-menu',
        menuItem: { id: 'updated-menu' },
        lines: [],
        components: [],
      });
    const updateTx = {
      menuItem: {
        create: updateMenuCreate,
        findFirst: updateMenuFind,
        findMany: jest.fn<() => Promise<unknown>>().mockResolvedValue([]),
      },
      menuAvailabilityEvent: {
        create: jest.fn<() => Promise<unknown>>().mockResolvedValue({}),
      },
      menuPriceHistory: {
        create: jest
          .fn<(...args: never[]) => Promise<unknown>>()
          .mockResolvedValue({}),
      },
      menuRecipeVersion: {
        findFirst: jest
          .fn<(...args: never[]) => Promise<unknown>>()
          .mockResolvedValue(null),
        count: jest
          .fn<(...args: never[]) => Promise<unknown>>()
          .mockResolvedValue(0),
        create: jest
          .fn<(...args: never[]) => Promise<unknown>>()
          .mockResolvedValue({ id: 'version-1' }),
      },
      recipeLine: updateRecipeLines,
      recipeComponent: {
        deleteMany: recipeComponentDeleteMany,
        createMany: recipeComponentCreateMany,
      },
      recipeSizeVariant: {
        updateMany: jest
          .fn<() => Promise<unknown>>()
          .mockResolvedValue({ count: 0 }),
        create: jest.fn<() => Promise<unknown>>().mockResolvedValue({}),
      },
      inventoryRecipe: { update: updateRecipeRecord },
    };
    recipeFindFirst.mockResolvedValueOnce({
      id: 'recipe-existing',
      menuItemId: null,
      menuItem: null,
      sizes: [],
      components: [],
      lines: [],
    });
    itemFindMany.mockResolvedValueOnce([
      {
        id: 'beans',
        baseUnit: 'GRAM',
        isActive: true,
        averageUnitCost: new Prisma.Decimal(3),
      },
    ]);
    transaction.mockImplementationOnce(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (client: typeof updateTx) => Promise<unknown>,
      ];
      return operation(updateTx);
    });

    await expect(
      service.updateRecipe(
        'outlet-1',
        'recipe-existing',
        {
          name: 'Barista Latte',
          category: 'Kopi barista',
          createMenu: true,
          lines: [{ inventoryItemId: 'beans', quantity: 18 }],
        },
        'BARISTA',
      ),
    ).resolves.toMatchObject({
      id: 'recipe-existing',
      menuItemId: 'updated-menu',
    });
    expect(updateMenuCreate).toHaveBeenCalledWith({
      data: expect.objectContaining({
        name: 'Barista Latte',
        category: 'Kopi barista',
        price: 135,
        targetMarginPercent: 60,
        status: 'ACTIVE',
      }),
    });
    expect(updateRecipeRecord).toHaveBeenCalledWith(
      expect.objectContaining({
        data: { name: 'Barista Latte', menuItemId: 'updated-menu' },
      }),
    );
  });

  it('rejects fractional countable recipe amounts and duplicate ingredients', async () => {
    menuFindFirst.mockResolvedValueOnce({ id: 'menu-id', modifierGroups: [] });
    itemFindMany.mockResolvedValueOnce([
      { id: 'cup', baseUnit: 'EACH', isActive: true },
    ]);
    await expect(
      service.createRecipe('outlet-1', {
        name: 'Cup recipe',
        menuCode: 'coffee',
        lines: [{ inventoryItemId: 'cup', quantity: 1.5 }],
      }),
    ).rejects.toBeInstanceOf(ConflictException);
    await expect(
      service.createRecipe('outlet-1', {
        name: 'Duplicate',
        lines: [
          { inventoryItemId: 'milk', quantity: 1 },
          { inventoryItemId: 'milk', quantity: 2 },
        ],
      }),
    ).rejects.toBeInstanceOf(ConflictException);
  });

  it('returns full supplier details for shared inventory operations', async () => {
    supplierFindMany.mockResolvedValueOnce([
      {
        id: 'supplier-1',
        outletId: 'outlet-1',
        name: 'Supplier',
        phone: 'secret phone',
        notes: 'private note',
      },
    ]);
    await expect(service.listSuppliers('outlet-1')).resolves.toEqual([
      {
        id: 'supplier-1',
        outletId: 'outlet-1',
        name: 'Supplier',
        phone: 'secret phone',
        notes: 'private note',
      },
    ]);
  });

  it('rejects recipe references to another outlet inventory item', async () => {
    menuFindFirst.mockResolvedValueOnce({ id: 'menu-id', modifierGroups: [] });
    itemFindMany.mockResolvedValueOnce([]);
    await expect(
      service.createRecipe('outlet-1', {
        name: 'Recipe',
        menuCode: 'latte',
        lines: [{ inventoryItemId: 'other-outlet-item', quantity: 18 }],
      }),
    ).rejects.toBeInstanceOf(NotFoundException);
  });

  it('rejects duplicate inventory/modifier entries in one recipe', async () => {
    menuFindFirst.mockResolvedValueOnce({ id: 'menu-id', modifierGroups: [] });
    await expect(
      service.createRecipe('outlet-1', {
        name: 'Recipe',
        menuCode: 'latte',
        lines: [
          { inventoryItemId: 'inventory-1', quantity: 18 },
          { inventoryItemId: 'inventory-1', quantity: 20 },
        ],
      }),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(itemFindMany).not.toHaveBeenCalled();
  });

  it('returns an existing receipt only for the same idempotent payload', async () => {
    const receipt = { requestHash: '' };
    const input = {
      idempotencyKey: 'receipt-key-001',
      supplierId: 'supplier-1',
      reference: 'INV-1',
      lines: [{ inventoryItemId: 'item-1', quantity: 2, unitCost: 5000 }],
    };
    const hash = createHash('sha256')
      .update(
        JSON.stringify({
          supplierId: input.supplierId,
          reference: input.reference,
          lines: input.lines,
        }),
      )
      .digest('hex');
    receipt.requestHash = hash;
    receiptFindUnique.mockResolvedValueOnce(receipt);
    await expect(
      service.receiveGoods('outlet-1', 'owner-1', input),
    ).resolves.toBe(receipt);
  });

  it('receives package-priced stock without shelf-life tracking at its converted base-unit cost', async () => {
    const inventoryUpdate = jest.fn<(...args: never[]) => Promise<unknown>>();
    const movementRecordCreate =
      jest.fn<(...args: never[]) => Promise<unknown>>();
    const tx = {
      inventoryItem: {
        findMany: jest
          .fn<(...args: never[]) => Promise<unknown>>()
          .mockResolvedValue([
            {
              id: 'milk',
              baseUnit: 'MILLILITER',
              openedShelfLifeDays: null,
              onHand: new Prisma.Decimal(500),
              averageUnitCost: new Prisma.Decimal(25),
            },
          ]),
        update: inventoryUpdate.mockResolvedValue({}),
      },
      stockMovement: {
        create: movementRecordCreate.mockResolvedValue({ id: 'movement-1' }),
      },
      inventoryRecipe: { findMany: recipeFindMany },
      menuItem: { findMany: jest.fn(async () => []) },
      menuAvailabilityEvent: { findFirst: jest.fn(async () => null) },
      recipeComponent: { count: recipeComponentCount },
      recipeSizeVariant: { count: jest.fn(async () => 0) },
    };
    transaction.mockImplementation(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (client: typeof tx) => Promise<unknown>,
      ];
      return operation(tx);
    });
    movementFindMany.mockResolvedValue([]);

    await expect(
      service.receiveManualStock('outlet-1', 'owner-1', {
        idempotencyKey: 'package-receipt-001',
        reference: '2 box susu',
        lines: [{ inventoryItemId: 'milk', quantity: 2000, totalCost: 70000 }],
      }),
    ).resolves.toEqual({ movements: [{ id: 'movement-1' }] });

    expect(inventoryUpdate).toHaveBeenCalledWith({
      where: { id: 'milk' },
      data: {
        onHand: new Prisma.Decimal(2500),
        averageUnitCost: new Prisma.Decimal(33),
      },
    });
    expect(movementRecordCreate).toHaveBeenCalledWith({
      data: expect.objectContaining({
        kind: 'RECEIPT',
        quantityDelta: new Prisma.Decimal(2000),
        unitCostSnapshot: new Prisma.Decimal(35),
        valueDelta: new Prisma.Decimal(70000),
        reason: '2 box susu',
        createdById: 'owner-1',
      }),
      include: { inventoryItem: true },
    });
  });

  it('returns an existing manual receipt only when the request matches', async () => {
    const input = {
      idempotencyKey: 'manual-receipt-001',
      reference: 'counter purchase',
      lines: [{ inventoryItemId: 'item-1', quantity: 2, totalCost: 10000 }],
    };
    const hash = createHash('sha256')
      .update(
        JSON.stringify({
          reference: input.reference,
          lines: input.lines,
        }),
      )
      .digest('hex');
    const movement = { requestHash: hash, inventoryItemId: 'item-1' };
    movementFindMany.mockResolvedValueOnce([movement]);
    await expect(
      service.receiveManualStock('outlet-1', 'owner-1', input),
    ).resolves.toEqual({ movements: [movement] });
    expect(movementFindMany).toHaveBeenCalledWith({
      where: {
        outletId: 'outlet-1',
        idempotencyKey: {
          in: [
            `manual-receipt:${createHash('sha256')
              .update(JSON.stringify(input.idempotencyKey))
              .digest('hex')}:0`,
          ],
        },
      },
      include: { inventoryItem: true },
      orderBy: { idempotencyKey: 'asc' },
    });
  });

  it('rejects a manual receipt key reused for different payload data', async () => {
    movementFindMany.mockResolvedValueOnce([{ requestHash: 'different' }]);
    await expect(
      service.receiveManualStock('outlet-1', 'owner-1', {
        idempotencyKey: 'manual-receipt-001',
        lines: [{ inventoryItemId: 'item-1', quantity: 2, totalCost: 10000 }],
      }),
    ).rejects.toBeInstanceOf(ConflictException);
  });

  it('rejects reuse of an idempotency key for different receipt data', async () => {
    receiptFindUnique.mockResolvedValueOnce({ requestHash: 'another-payload' });
    await expect(
      service.receiveGoods('outlet-1', 'owner-1', {
        idempotencyKey: 'receipt-key-001',
        supplierId: 'supplier-1',
        lines: [{ inventoryItemId: 'item-1', quantity: 2, unitCost: 5000 }],
      }),
    ).rejects.toBeInstanceOf(ConflictException);
  });
});
