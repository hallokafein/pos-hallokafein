import { jest } from '@jest/globals';
import { ConflictException } from '@nestjs/common';
import { Prisma } from '../generated/prisma/client.js';
import { MenuService } from './menu.service.js';

describe('MenuService', () => {
  const findMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const findFirstOrThrow = jest.fn<(...args: never[]) => Promise<unknown>>();
  const create = jest.fn<(...args: never[]) => Promise<unknown>>();
  const updateMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const menuModifierGroupFindMany =
    jest.fn<(...args: never[]) => Promise<unknown>>();
  const menuItemFindFirst = jest.fn<(...args: never[]) => Promise<unknown>>();
  const menuItemTxFindFirst = jest.fn<(...args: never[]) => Promise<unknown>>();
  const inventoryItemFindMany =
    jest.fn<(...args: never[]) => Promise<unknown>>();
  const modifierOptionFindMany =
    jest.fn<(...args: never[]) => Promise<unknown>>();
  const modifierOptionCreate =
    jest.fn<(...args: never[]) => Promise<unknown>>();
  const modifierOptionUpdateMany =
    jest.fn<(...args: never[]) => Promise<unknown>>();
  const modifierOptionFindFirstOrThrow =
    jest.fn<(...args: never[]) => Promise<unknown>>();
  const modifierOptionFindFirst =
    jest.fn<(...args: never[]) => Promise<unknown>>();
  const prisma = {
    $transaction: jest.fn(
      async (operation: (tx: unknown) => Promise<unknown>) =>
        operation({
          menuAvailabilityEvent: {
            create: jest.fn(async () => ({})),
          },
          menuPriceHistory: {
            create: jest.fn(async () => ({})),
            updateMany: jest.fn(async () => ({ count: 1 })),
            findFirst: jest.fn(async () => null),
          },
          menuItem: {
            findFirst: menuItemTxFindFirst,
            updateMany,
            create,
            findFirstOrThrow,
          },
          menuModifierGroup: {
            findMany: menuModifierGroupFindMany,
            upsert: jest.fn(async () => ({ id: 'mapping-1' })),
          },
          menuModifierGroupOption: {
            deleteMany: jest.fn(async () => ({ count: 0 })),
            createMany: jest.fn(async () => ({ count: 1 })),
          },
        }),
    ),
    menuModifierGroup: {
      findFirst: jest.fn(async () => ({ id: 'mapping-1' })),
      update: jest.fn(async () => ({})),
    },
    menuModifierGroupOption: { count: jest.fn(async () => 0) },
    menuAvailabilityEvent: { create: jest.fn(async () => ({})) },
    inventoryItem: {
      findMany: inventoryItemFindMany,
    },
    menuItem: {
      findMany,
      findFirstOrThrow,
      findFirst: menuItemFindFirst,
      create,
      updateMany,
    },
    modifierGroup: {
      findMany: modifierOptionFindMany,
      create: modifierOptionCreate,
      updateMany: modifierOptionUpdateMany,
      findFirstOrThrow: modifierOptionFindFirstOrThrow,
      findFirst: modifierOptionFindFirst,
    },
  };
  const service = new MenuService(prisma as never);
  const item = {
    id: 'uuid-item',
    outletId: 'outlet-1',
    code: 'espresso',
    name: 'Espresso',
    category: 'Kopi',
    description: 'Single origin',
    accent: 0xffb8865a,
    price: new Prisma.Decimal(18000),
    targetMarginPercent: 60,
    status: 'ACTIVE',
    modifierGroups: [],
    modifierMappings: [],
    recipeSizeVariants: [],
  };

  beforeEach(() => jest.clearAllMocks());

  it('lists only menu rows scoped to the authenticated outlet', async () => {
    findMany.mockResolvedValueOnce([item]);

    await expect(service.list('outlet-1')).resolves.toEqual([
      expect.objectContaining({
        id: 'espresso',
        code: 'espresso',
        price: 18000,
        active: true,
      }),
    ]);
    expect(findMany).toHaveBeenCalledWith(
      expect.objectContaining({ where: { outletId: 'outlet-1' } }),
    );
  });

  it('reports ingredients that cannot cover one serving of the base recipe', async () => {
    const ingredient = (
      id: string,
      name: string,
      onHand: string,
      reserved: string,
    ) => ({
      id,
      name,
      baseUnit: 'g',
      isActive: true,
      onHand: new Prisma.Decimal(onHand),
      reservedQuantity: new Prisma.Decimal(reserved),
    });
    findMany.mockResolvedValueOnce([
      {
        ...item,
        inventoryRecipes: [
          {
            lines: [
              {
                quantity: new Prisma.Decimal(18),
                inventoryItem: ingredient('coffee', 'Kopi', '100', '90'),
              },
              {
                quantity: new Prisma.Decimal(200),
                inventoryItem: ingredient('milk', 'Susu', '500', '0'),
              },
            ],
            components: [],
          },
        ],
        recipeSizeVariants: [],
      },
    ]);

    const [listed] = await service.list('outlet-1');

    expect(listed.stockShortages).toEqual([
      {
        inventoryItemId: 'coffee',
        name: 'Kopi',
        baseUnit: 'g',
        availableQuantity: 10,
        requiredQuantity: 18,
      },
    ]);
  });

  it('reports how many full servings the tightest ingredient covers', async () => {
    const ingredient = (id: string, name: string, onHand: string) => ({
      id,
      name,
      baseUnit: 'g',
      isActive: true,
      onHand: new Prisma.Decimal(onHand),
      reservedQuantity: new Prisma.Decimal(0),
    });
    findMany.mockResolvedValueOnce([
      {
        ...item,
        inventoryRecipes: [
          {
            lines: [
              {
                quantity: new Prisma.Decimal(18),
                inventoryItem: ingredient('coffee', 'Kopi', '100'),
              },
              {
                quantity: new Prisma.Decimal(200),
                inventoryItem: ingredient('milk', 'Susu', '500'),
              },
            ],
            components: [],
          },
        ],
        recipeSizeVariants: [],
      },
    ]);

    const [listed] = await service.list('outlet-1');

    // Coffee covers 100 / 18 = 5 servings, milk covers 500 / 200 = 2. Milk limits it.
    expect(listed.maxServings).toBe(2);
    expect(listed.stockShortages).toEqual([]);
  });

  it('flags sub-recipe and size-variant ingredients that are short', async () => {
    const ingredient = (
      id: string,
      name: string,
      onHand: string,
      reserved: string,
    ) => ({
      id,
      name,
      baseUnit: 'g',
      isActive: true,
      onHand: new Prisma.Decimal(onHand),
      reservedQuantity: new Prisma.Decimal(reserved),
    });
    findMany.mockResolvedValueOnce([
      {
        ...item,
        inventoryRecipes: [
          {
            lines: [],
            components: [
              {
                quantity: new Prisma.Decimal(2),
                componentRecipe: {
                  lines: [
                    {
                      quantity: new Prisma.Decimal(10),
                      inventoryItem: ingredient('syrup', 'Sirup', '15', '0'),
                    },
                  ],
                },
              },
            ],
          },
        ],
        recipeSizeVariants: [
          {
            lines: [
              {
                quantity: new Prisma.Decimal(30),
                inventoryItem: {
                  ...ingredient('cup', 'Gelas', '20', '0'),
                  averageUnitCost: new Prisma.Decimal(100),
                },
                componentRecipe: null,
              },
            ],
          },
        ],
      },
    ]);

    const [listed] = await service.list('outlet-1');

    expect(listed.stockShortages).toEqual([
      expect.objectContaining({ name: 'Sirup', requiredQuantity: 20 }),
      expect.objectContaining({ name: 'Gelas', requiredQuantity: 30 }),
    ]);
  });

  it('creates outlet-owned catalog rows and stores modifiers', async () => {
    create.mockResolvedValueOnce(item);

    await service.create('outlet-1', {
      code: 'espresso',
      name: ' Espresso ',
      category: 'Kopi',
      price: 18000,
      targetMarginPercent: 65,
      modifierGroups: [],
    });

    expect(create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        outletId: 'outlet-1',
        code: 'espresso',
        name: 'Espresso',
        price: 18000,
        targetMarginPercent: 65,
        modifierGroups: [],
      }),
    });
  });

  it('rejects modifier identifiers that differ only by whitespace', async () => {
    await expect(
      service.create('outlet-1', {
        code: 'espresso',
        name: 'Espresso',
        price: 18000,
        modifierGroups: [
          {
            id: ' milk ',
            title: 'Milk',
            required: false,
            minSelections: 0,
            maxSelections: 1,
            options: [{ id: ' oat ', name: 'Oat milk', priceAdjustment: 0 }],
          },
          {
            id: 'milk',
            title: 'Milk duplicate',
            required: false,
            minSelections: 0,
            maxSelections: 1,
            options: [],
          },
        ],
      }),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(create).not.toHaveBeenCalled();
  });

  it('rejects duplicate menu modifier identifiers in legacy input', async () => {
    await expect(
      service.create('outlet-1', {
        code: 'espresso',
        name: 'Espresso',
        price: 18000,
        modifierGroups: [
          {
            id: 'milk',
            title: 'Milk',
            required: false,
            minSelections: 0,
            maxSelections: 1,
            options: [{ id: 'oat', name: 'Oat', priceAdjustment: 0 }],
          },
          {
            id: 'size',
            title: 'Size',
            required: false,
            minSelections: 0,
            maxSelections: 1,
            options: [{ id: 'oat', name: 'Large', priceAdjustment: 1000 }],
          },
        ],
      }),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(create).not.toHaveBeenCalled();
  });

  it('creates outlet-scoped reusable modifier groups with option prices', async () => {
    modifierOptionCreate.mockResolvedValueOnce({
      id: 'group-1',
      code: 'group-1',
      title: 'Milk',
      isActive: true,
      options: [{ id: 'oat', name: 'Oat', priceAdjustment: 5000 }],
    });
    const result = await service.createModifierGroup('outlet-1', {
      title: ' Milk ',
      options: [{ name: ' Oat ', priceAdjustment: 5000 }],
    });

    expect(modifierOptionCreate).toHaveBeenCalledWith(
      expect.objectContaining({
        data: {
          id: expect.any(String),
          outletId: 'outlet-1',
          code: expect.any(String),
          title: 'Milk',
          options: {
            create: [
              {
                id: expect.any(String),
                code: expect.stringMatching(/^option-0-/),
                name: 'Oat',
                priceAdjustment: 5000,
              },
            ],
          },
        },
        include: { options: true },
      }),
    );
    expect(result).toMatchObject({ title: 'Milk' });
  });

  it('stores an outlet-scoped inventory default on modifier options', async () => {
    inventoryItemFindMany.mockResolvedValueOnce([{ id: 'milk-1' }]);
    modifierOptionCreate.mockResolvedValueOnce({
      id: 'group-2',
      code: 'group-2',
      title: 'Milk',
      isActive: true,
      options: [
        {
          id: 'oat-option',
          name: 'Oat',
          priceAdjustment: 500,
          inventoryItemId: 'milk-1',
        },
      ],
    });

    await service.createModifierGroup('outlet-1', {
      title: 'Milk',
      options: [
        { name: 'Oat', priceAdjustment: 500, inventoryItemId: 'milk-1' },
      ],
    });

    expect(inventoryItemFindMany).toHaveBeenCalledWith({
      where: { outletId: 'outlet-1', isActive: true, id: { in: ['milk-1'] } },
      select: { id: true },
    });
    expect(modifierOptionCreate).toHaveBeenCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({
          options: {
            create: [
              expect.objectContaining({
                name: 'Oat',
                inventoryItemId: 'milk-1',
              }),
            ],
          },
        }),
      }),
    );
  });

  it('rejects an inventory default from another outlet', async () => {
    inventoryItemFindMany.mockResolvedValueOnce([]);

    await expect(
      service.createModifierGroup('outlet-1', {
        title: 'Milk',
        options: [
          { name: 'Oat', priceAdjustment: 0, inventoryItemId: 'foreign-milk' },
        ],
      }),
    ).rejects.toMatchObject({ status: 404 });
    expect(modifierOptionCreate).not.toHaveBeenCalled();
  });

  it('lists menu modifier configuration using stable outlet option IDs', async () => {
    findMany.mockResolvedValueOnce([
      {
        ...item,
        recipeSizeVariants: [],
        modifierMappings: [
          {
            required: false,
            minSelections: 0,
            maxSelections: 1,
            options: [
              {
                sortOrder: 0,
                modifier: {
                  id: 'oat',
                  name: 'Oat',
                  priceAdjustment: 5000,
                  inventoryItemId: 'milk-1',
                },
              },
            ],
            group: { id: 'milk', title: 'Milk' },
          },
        ],
      },
    ]);

    await expect(service.list('outlet-1')).resolves.toMatchObject([
      {
        modifierGroups: [
          {
            id: 'milk',
            title: 'Milk',
            minSelections: 0,
            options: [
              {
                id: 'oat',
                name: 'Oat',
                priceAdjustment: 5000,
                inventoryItemId: 'milk-1',
              },
            ],
          },
        ],
      },
    ]);
  });

  it('rejects foreign menu modifier group references', async () => {
    menuItemFindFirst.mockResolvedValueOnce({ id: 'uuid-item' });
    modifierOptionFindFirst.mockResolvedValueOnce({
      id: 'foreign-group',
      options: [{ id: 'other-option' }],
    });
    await expect(
      service.attachModifierGroup('outlet-1', 'espresso', {
        groupId: 'foreign-group',
        modifierIds: ['foreign-option'],
        required: false,
        minSelections: 0,
        maxSelections: 1,
      }),
    ).rejects.toMatchObject({ status: 409 });
  });

  it('converts duplicate outlet menu codes into a conflict response', async () => {
    create.mockRejectedValueOnce(
      new Prisma.PrismaClientKnownRequestError('Duplicate', {
        code: 'P2002',
        clientVersion: '7.10.0',
      }),
    );

    await expect(
      service.create('outlet-1', {
        code: 'espresso',
        name: 'Espresso',
        price: 18000,
      }),
    ).rejects.toBeInstanceOf(ConflictException);
  });

  it('updates and changes availability only in the matching outlet', async () => {
    menuItemTxFindFirst.mockResolvedValueOnce({
      id: 'uuid-item',
      price: new Prisma.Decimal(18000),
      status: 'ACTIVE',
    });
    updateMany.mockResolvedValueOnce({ count: 1 });
    findFirstOrThrow.mockResolvedValueOnce({
      ...item,
      price: new Prisma.Decimal(19000),
    });

    await service.update('outlet-1', 'espresso', {
      price: 19000,
      targetMarginPercent: 72,
    });

    expect(updateMany).toHaveBeenCalledWith({
      where: { code: 'espresso', outletId: 'outlet-1' },
      data: { price: 19000, targetMarginPercent: 72 },
    });
  });
});
