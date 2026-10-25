import { jest } from '@jest/globals';
import { ConflictException } from '@nestjs/common';
import { createHash } from 'node:crypto';
import { Prisma } from '../generated/prisma/client.js';
import {
  ORDER_PRICING_POLICY,
  OrdersService,
  roundPayableTotal,
} from './orders.service.js';
import { CreateOrderDto } from './order.dto.js';

describe('OrdersService', () => {
  const findUnique = jest.fn<(...args: never[]) => Promise<unknown>>();
  const create = jest.fn<(...args: never[]) => Promise<unknown>>();
  const findMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const menuFindMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const discountPresetFindMany =
    jest.fn<(...args: never[]) => Promise<unknown>>();
  const inventoryFindMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const inventoryUpdateMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const reservationFindMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const rawExecute = jest.fn<(...args: never[]) => Promise<unknown>>();
  const reservationCreate = jest.fn<(...args: never[]) => Promise<unknown>>();
  const versionFindFirst = jest.fn<(...args: never[]) => Promise<unknown>>();
  const versionCreate = jest.fn<(...args: never[]) => Promise<unknown>>();
  const versionCount = jest.fn<(...args: never[]) => Promise<unknown>>();
  const versionUpdate = jest.fn<(...args: never[]) => Promise<unknown>>();
  const outletFindUnique = jest.fn<(...args: never[]) => Promise<unknown>>();
  const transaction = jest.fn<(...args: never[]) => Promise<unknown>>();
  const prisma = {
    order: { findUnique, create, findMany },
    menuItem: { findMany: menuFindMany },
    discountPreset: { findMany: discountPresetFindMany },
    inventoryItem: { findMany: inventoryFindMany },
    $transaction: transaction,
  };
  const service = new OrdersService(prisma as never);

  const inventoryRecipeLine = {
    inventoryItemId: 'beans-id',
    modifierId: '',
    quantity: new Prisma.Decimal(18),
    inventoryItem: {
      id: 'beans-id',
      code: 'beans',
      name: 'Coffee beans',
      baseUnit: 'GRAM',
      averageUnitCost: new Prisma.Decimal(3),
      isActive: true,
    },
  };

  const espressoSubrecipeLine = {
    inventoryItemId: 'beans-id',
    modifierId: '',
    quantity: new Prisma.Decimal(18),
    inventoryItem: {
      id: 'beans-id',
      code: 'beans',
      name: 'Coffee beans',
      baseUnit: 'GRAM',
      averageUnitCost: new Prisma.Decimal(3),
      isActive: true,
    },
  };

  const milkRecipeLine = {
    inventoryItemId: 'milk-id',
    modifierId: '',
    quantity: new Prisma.Decimal(150),
    inventoryItem: {
      id: 'milk-id',
      code: 'milk',
      name: 'Milk',
      baseUnit: 'MILLILITER',
      averageUnitCost: new Prisma.Decimal(2),
      isActive: true,
    },
  };

  const product = {
    id: 'db-product-id',
    code: 'espresso',
    name: 'Espresso dari katalog',
    category: 'Kopi',
    description: '',
    accent: 0xffb8865a,
    price: new Prisma.Decimal(10000),
    status: 'ACTIVE',
    inventoryTracked: true,
    inventoryRecipes: [
      {
        lines: [inventoryRecipeLine],
        components: [],
      },
    ],
    recipeLines: [],
    modifierMappings: undefined,
    modifierGroups: [
      {
        id: 'milk',
        title: 'Susu',
        required: true,
        maxSelections: 1,
        options: [
          { id: 'fresh', name: 'Susu segar', priceAdjustment: 0 },
          { id: 'oat', name: 'Oat milk', priceAdjustment: 8000 },
        ],
      },
    ],
  };

  const input: CreateOrderDto = {
    idempotencyKey: 'order-device-0001',
    createdAt: '2026-10-02T10:00:00.000Z',
    paymentMethod: 'QRIS' as CreateOrderDto['paymentMethod'],
    fulfillmentStatus: 'COMPLETED' as CreateOrderDto['fulfillmentStatus'],
    subtotal: 36000,
    discount: 0,
    serviceCharge: 0,
    tax: 3960,
    total: 40000,
    amountReceived: undefined,
    change: undefined,
    lines: [
      {
        productId: 'espresso',
        name: 'Nama hasil manipulasi',
        quantity: 2,
        unitPrice: 18000,
        total: 36000,
        modifierIds: ['oat'],
        options: ['Oat milk'],
      },
    ],
  };

  const orderHash = (order: CreateOrderDto) => {
    const stable = (value: unknown): string => {
      if (Array.isArray(value)) return `[${value.map(stable).join(',')}]`;
      if (value !== null && typeof value === 'object') {
        const object = value as Record<string, unknown>;
        return `{${Object.keys(object)
          .filter((key) => object[key] !== undefined)
          .sort()
          .map((key) => `${JSON.stringify(key)}:${stable(object[key])}`)
          .join(',')}}`;
      }
      return JSON.stringify(value);
    };
    return createHash('sha256')
      .update(
        stable({
          idempotencyKey: order.idempotencyKey,
          createdAt: order.createdAt,
          paymentMethod: order.paymentMethod,
          subtotal: order.subtotal,
          discount: order.discount,
          serviceCharge: order.serviceCharge,
          tax: order.tax,
          total: order.total,
          amountReceived: order.amountReceived,
          change: order.change,
          lines: order.lines,
        }),
      )
      .digest('hex');
  };

  beforeEach(() => {
    jest.clearAllMocks();
    menuFindMany.mockResolvedValue([product]);
    discountPresetFindMany.mockResolvedValue([]);
    rawExecute.mockResolvedValue(1);
    inventoryUpdateMany.mockResolvedValue({ count: 1 });
    reservationFindMany.mockResolvedValue([]);
    reservationCreate.mockResolvedValue({});
    outletFindUnique.mockResolvedValue({ timezone: 'Asia/Jakarta' });
    versionFindFirst.mockResolvedValue(null);
    versionCount.mockResolvedValue(0);
    versionCreate.mockResolvedValue({ id: 'recipe-version-id' });
    versionUpdate.mockResolvedValue({ count: 1 });
    transaction.mockImplementation(async (...args: never[]) => {
      const [operation] = args as unknown as [
        (tx: {
          $executeRaw: typeof rawExecute;
          inventoryItem: {
            findFirst: typeof inventoryFindMany;
            updateMany: typeof inventoryUpdateMany;
          };
          order: { create: typeof create };
          inventoryReservation: {
            create: typeof reservationCreate;
            findMany: typeof reservationFindMany;
          };
          transactionItemComponent: {
            createMany: (...args: never[]) => Promise<unknown>;
          };
          menuRecipeVersion: {
            findFirst: typeof versionFindFirst;
            create: typeof versionCreate;
            count: typeof versionCount;
            update: typeof versionUpdate;
            updateMany: (...args: never[]) => Promise<unknown>;
          };
          outlet: { findUniqueOrThrow: typeof outletFindUnique };
        }) => Promise<unknown>,
      ];
      return operation({
        $executeRaw: rawExecute,
        inventoryItem: {
          findFirst: inventoryFindMany,
          updateMany: inventoryUpdateMany,
        },
        order: { create },
        inventoryReservation: {
          create: reservationCreate,
          findMany: reservationFindMany,
        },
        transactionItemComponent: {
          createMany: jest.fn(async () => ({ count: 1 })),
        },
        menuRecipeVersion: {
          findFirst: versionFindFirst,
          create: versionCreate,
          count: versionCount,
          update: versionUpdate,
          updateMany: jest
            .fn<(...args: never[]) => Promise<unknown>>()
            .mockResolvedValue({ count: 1 }),
        },
        outlet: { findUniqueOrThrow: outletFindUnique },
      });
    });
  });

  it('uses catalog prices, labels, and server-calculated totals', async () => {
    create.mockResolvedValueOnce({
      id: 'persisted-order-id',
      idempotencyKey: input.idempotencyKey,
      createdAt: new Date(input.createdAt),
      paymentMethod: 'QRIS',
      fulfillmentStatus: 'PROCESSING',
      subtotalAmount: 36000,
      discountAmount: 0,
      serviceCharge: 0,
      taxAmount: 3960,
      roundingAdjustment: 40,
      totalAmount: 40000,
      amountReceived: null,
      changeAmount: null,
      lines: [
        {
          id: 'line-id',
          productId: 'espresso',
          name: product.name,
          quantity: 2,
          unitPrice: 18000,
          total: 36000,
          options: ['Oat milk'],
          modifierIds: ['oat'],
        },
      ],
    });

    await service.create('outlet-id', input);

    expect(transaction).toHaveBeenCalledWith(expect.any(Function), {
      isolationLevel: 'Serializable',
    });
    expect(rawExecute).toHaveBeenCalledTimes(1);
    expect(reservationCreate).toHaveBeenCalledWith({
      data: {
        outletId: 'outlet-id',
        orderLineId: 'line-id',
        inventoryItemId: 'beans-id',
        quantity: new Prisma.Decimal(36),
      },
    });
    expect(menuFindMany).toHaveBeenCalledWith({
      where: {
        outletId: 'outlet-id',
        code: { in: ['espresso'] },
        status: 'ACTIVE',
      },
      include: {
        inventoryRecipes: {
          include: {
            sizes: {
              orderBy: { sortOrder: 'asc' },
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
            lines: {
              include: { inventoryItem: true, replacesInventoryItem: true },
            },
            components: {
              include: {
                componentRecipe: {
                  include: {
                    lines: {
                      include: {
                        inventoryItem: true,
                        replacesInventoryItem: true,
                      },
                    },
                    components: { select: { id: true } },
                  },
                },
              },
            },
          },
        },
        recipeLines: {
          include: { inventoryItem: true, replacesInventoryItem: true },
        },
        recipeSizeVariants: {
          orderBy: { sortOrder: 'asc' },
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
        modifierMappings: {
          where: { isActive: true, group: { isActive: true } },
          orderBy: { sortOrder: 'asc' },
          include: {
            group: { include: { options: { where: { isActive: true } } } },
            options: {
              where: { isActive: true, modifier: { isActive: true } },
              orderBy: { sortOrder: 'asc' },
              include: { modifier: true },
            },
          },
        },
      },
    });
    const createArgs = create.mock.calls[0][0] as {
      data: {
        channel: string;
        timezoneSnapshot: string;
        localDay: string;
        localHour: number;
        fulfillmentStatus: string;
        subtotalAmount: number;
        discountAmount: number;
        serviceCharge: number;
        taxAmount: number;
        roundingAdjustment: number;
        totalAmount: number;
        amountReceived: number | null;
        changeAmount: number | null;
        lines: { create: Array<Record<string, unknown>> };
      };
    };
    expect(createArgs.data.serviceCharge).toBe(0);
    expect(createArgs.data).toMatchObject({
      channel: 'UNKNOWN',
      timezoneSnapshot: 'Asia/Jakarta',
      localDay: '2026-10-02',
      localHour: 17,
      fulfillmentStatus: 'PROCESSING',
      subtotalAmount: 36000,
      discountAmount: 0,
      serviceCharge: 0,
      taxAmount: 3960,
      roundingAdjustment: 40,
      totalAmount: 40000,
      amountReceived: null,
      changeAmount: null,
    });
    expect(createArgs.data.lines.create).toEqual([
      expect.objectContaining({
        menuItem: {
          connect: {
            id_outletId: { id: 'db-product-id', outletId: 'outlet-id' },
          },
        },
        productId: 'espresso',
        name: product.name,
        quantity: 2,
        unitPrice: 18000,
        total: 36000,
        discountAmount: 0,
        options: ['Oat milk'],
        modifierIds: ['oat'],
        recipeSnapshot: [
          {
            inventoryItemId: 'beans-id',
            code: 'beans',
            name: 'Coffee beans',
            baseUnit: 'GRAM',
            quantity: '18',
            unitCostSnapshot: 3,
          },
        ],
        categorySnapshot: 'Kopi',
        hppSnapshot: 54,
        recipeVersion: {
          connect: {
            id_outletId: {
              id: 'recipe-version-id',
              outletId: 'outlet-id',
            },
          },
        },
        modifierIdsSnapshot: ['oat'],
        discountSnapshot: Prisma.JsonNull,
        promoCodeSnapshot: null,
        taxSnapshot: 3960,
        menuPriceSnapshot: 10000,
        modifierPriceSnapshot: 8000,
        modifierSnapshot: [
          { id: 'oat', name: 'Oat milk', priceAdjustment: 8000 },
        ],
      }),
    ]);
    expect(createArgs.data.lines.create[0]).not.toHaveProperty(
      'recipeVersionId',
    );
  });

  it.each([
    [18378, 20400, -400, 20000],
    [18469, 20501, 499, 21000],
    [18470, 20502, 498, 21000],
    [18604, 20650, 350, 21000],
    [18018, 20000, 0, 20000],
  ])(
    'rounds payable total for subtotal %i while preserving raw components',
    async (subtotal, rawTotal, adjustment, total) => {
      menuFindMany.mockResolvedValueOnce([
        {
          ...product,
          price: new Prisma.Decimal(subtotal),
          modifierGroups: [],
        },
      ]);
      create.mockResolvedValueOnce({
        id: 'rounded-order-id',
        idempotencyKey: input.idempotencyKey,
        createdAt: new Date(input.createdAt),
        paymentMethod: 'QRIS',
        fulfillmentStatus: 'PROCESSING',
        subtotalAmount: subtotal,
        discountAmount: 0,
        serviceCharge: 0,
        taxAmount: rawTotal - subtotal,
        roundingAdjustment: adjustment,
        totalAmount: total,
        amountReceived: null,
        changeAmount: null,
        lines: [{ id: 'rounded-line-id' }],
      });

      const result = await service.create('outlet-id', {
        ...input,
        subtotal: undefined,
        discount: undefined,
        serviceCharge: undefined,
        tax: undefined,
        total: undefined,
        change: undefined,
        lines: [
          { productId: 'espresso', quantity: 1, modifierIds: [], options: [] },
        ],
      });

      const args = create.mock.calls[0][0] as unknown as {
        data: Record<string, number>;
      };
      expect(args.data).toMatchObject({
        subtotalAmount: subtotal,
        taxAmount: rawTotal - subtotal,
        roundingAdjustment: adjustment,
        totalAmount: total,
      });
      expect(result).toMatchObject({
        subtotal,
        tax: rawTotal - subtotal,
        roundingAdjustment: adjustment,
        total,
      });
    },
  );

  it('returns rounded amounts from discount quotes', async () => {
    menuFindMany.mockResolvedValueOnce([
      { ...product, price: new Prisma.Decimal(18604), modifierGroups: [] },
    ]);

    const quote = await service.calculateDiscount('outlet-id', {
      lines: [
        { productId: 'espresso', quantity: 1, modifierIds: [], options: [] },
      ],
    });

    expect(quote).toMatchObject({
      subtotal: 18604,
      discount: 0,
      serviceCharge: 0,
      tax: 2046,
      roundingAdjustment: 350,
      total: 21000,
    });
  });

  it('applies an automatic discount only to its selected menu items', async () => {
    const espresso = {
      ...product,
      price: new Prisma.Decimal(10000),
      modifierGroups: [],
    };
    const latte = {
      ...product,
      id: 'latte-id',
      code: 'latte',
      name: 'Latte',
      price: new Prisma.Decimal(20000),
      modifierGroups: [],
      inventoryTracked: false,
      inventoryRecipes: [],
      recipeLines: [],
    };
    menuFindMany.mockResolvedValueOnce([espresso, latte]);
    discountPresetFindMany.mockResolvedValueOnce([
      {
        id: 'espresso-promo',
        name: 'Diskon Espresso',
        type: 'PERCENT',
        value: 15,
        startsAt: new Date(Date.now() - 60_000),
        endsAt: new Date(Date.now() + 60_000),
        menuItems: [{ menuItem: { code: 'espresso' } }],
      },
    ]);

    const quote = await service.calculateDiscount('outlet-id', {
      lines: [
        { productId: 'espresso', quantity: 2, modifierIds: [], options: [] },
        { productId: 'latte', quantity: 1, modifierIds: [], options: [] },
      ],
    });

    expect(quote).toMatchObject({
      subtotal: 40000,
      discount: 3000,
      appliedPresets: [
        {
          id: 'espresso-promo',
          name: 'Diskon Espresso',
          menuCodes: ['espresso'],
          amount: 3000,
        },
      ],
      lines: [
        {
          productId: 'espresso',
          quantity: 2,
          total: 20000,
          discountAmount: 3000,
        },
        { productId: 'latte', quantity: 1, total: 20000, discountAmount: 0 },
      ],
    });
    expect(discountPresetFindMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: expect.objectContaining({
          outletId: 'outlet-id',
          isActive: true,
        }),
        include: {
          menuItems: { include: { menuItem: { select: { code: true } } } },
        },
      }),
    );
  });

  it('persists cash tender and the exact server-calculated change with recipe snapshots', async () => {
    const cashInput = {
      ...input,
      subtotal: undefined,
      discount: undefined,
      serviceCharge: undefined,
      tax: undefined,
      total: undefined,
      change: undefined,
      paymentMethod: 'CASH' as CreateOrderDto['paymentMethod'],
      amountReceived: 50000,
      lines: [
        {
          productId: 'espresso',
          quantity: 1,
          modifierIds: [],
          options: [],
        },
      ],
    };
    menuFindMany.mockResolvedValueOnce([
      {
        ...product,
        price: new Prisma.Decimal(20605),
        modifierGroups: [],
      },
    ]);
    create.mockResolvedValueOnce({
      id: 'cash-order-id',
      idempotencyKey: cashInput.idempotencyKey,
      createdAt: new Date(cashInput.createdAt),
      paymentMethod: 'CASH',
      fulfillmentStatus: 'PROCESSING',
      subtotalAmount: 20605,
      discountAmount: 0,
      serviceCharge: 0,
      taxAmount: 2267,
      roundingAdjustment: 128,
      totalAmount: 23000,
      amountReceived: 50000,
      changeAmount: 27000,
      lines: [{ id: 'cash-line-id' }],
    });

    await service.create('outlet-id', cashInput);

    const orderArgs = create.mock.calls[0][0] as unknown as {
      data: {
        subtotalAmount: number;
        taxAmount: number;
        roundingAdjustment: number;
        totalAmount: number;
        amountReceived: number;
        changeAmount: number;
      };
    };
    expect(orderArgs.data).toMatchObject({
      subtotalAmount: 20605,
      taxAmount: 2267,
      roundingAdjustment: 128,
      totalAmount: 23000,
      amountReceived: 50000,
      changeAmount: 27000,
    });

    const versionArgs = versionCreate.mock.calls[0][0] as unknown as {
      data: {
        outletId: string;
        components: { create: Array<Record<string, unknown>> };
      };
    };
    expect(versionArgs.data.outletId).toBe('outlet-id');
    expect(versionArgs.data.components.create.length).toBeGreaterThan(0);
    expect(
      versionArgs.data.components.create.every(
        (component) => !('outletId' in component),
      ),
    ).toBe(true);
  });

  it('expands one subrecipe into a flattened base-stock and HPP snapshot', async () => {
    menuFindMany.mockResolvedValueOnce([
      {
        ...product,
        inventoryRecipes: [
          {
            lines: [milkRecipeLine],
            components: [
              {
                quantity: new Prisma.Decimal(1),
                componentRecipe: {
                  name: 'Espresso',
                  lines: [espressoSubrecipeLine],
                  components: [],
                },
              },
            ],
          },
        ],
      },
    ]);
    create.mockResolvedValueOnce({
      id: 'persisted-order-id',
      idempotencyKey: input.idempotencyKey,
      createdAt: new Date(input.createdAt),
      paymentMethod: 'QRIS',
      fulfillmentStatus: 'PROCESSING',
      subtotalAmount: 36000,
      discountAmount: 0,
      serviceCharge: 0,
      taxAmount: 3960,
      roundingAdjustment: 40,
      totalAmount: 40000,
      amountReceived: null,
      changeAmount: null,
      lines: [{ id: 'line-id' }],
    });

    await service.create('outlet-id', input);

    const createArgs = create.mock.calls[0][0] as {
      data: { lines: { create: Array<Record<string, unknown>> } };
    };
    expect(createArgs.data.lines.create[0]).toMatchObject({
      hppSnapshot: 354,
      recipeSnapshot: [
        {
          inventoryItemId: 'milk-id',
          code: 'milk',
          name: 'Milk',
          baseUnit: 'MILLILITER',
          quantity: '150',
        },
        {
          inventoryItemId: 'beans-id',
          code: 'beans',
          name: 'Coffee beans',
          baseUnit: 'GRAM',
          quantity: '18',
        },
      ],
    });
    expect(createArgs.data.lines.create[0].recipeSnapshot).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          inventoryItemId: 'milk-id',
          quantity: '150',
        }),
        expect.objectContaining({
          inventoryItemId: 'beans-id',
          quantity: '18',
        }),
      ]),
    );
  });

  it('reserves aggregate recipe quantities atomically before persisting the order', async () => {
    create.mockResolvedValueOnce({
      id: 'reserved-order',
      idempotencyKey: input.idempotencyKey,
      createdAt: new Date(input.createdAt),
      paymentMethod: 'QRIS',
      fulfillmentStatus: 'PROCESSING',
      subtotalAmount: 36000,
      discountAmount: 0,
      serviceCharge: 0,
      taxAmount: 3960,
      roundingAdjustment: 40,
      totalAmount: 40000,
      amountReceived: null,
      changeAmount: null,
      lines: [{ id: 'rounded-line-id' }],
    });

    await service.create('outlet-id', input);

    expect(rawExecute).toHaveBeenCalledTimes(1);
    expect(reservationCreate).toHaveBeenCalledTimes(1);
    expect(reservationCreate).toHaveBeenCalledWith({
      data: {
        outletId: 'outlet-id',
        orderLineId: 'rounded-line-id',
        inventoryItemId: 'beans-id',
        quantity: new Prisma.Decimal(36),
      },
    });
  });

  it('reuses the same request key and payload after an unknown checkout outcome', async () => {
    const orderResponse = {
      idempotencyKey: input.idempotencyKey,
      createdAt: new Date(input.createdAt),
      paymentMethod: 'QRIS',
      fulfillmentStatus: 'PROCESSING',
      subtotalAmount: 36000,
      discountAmount: 0,
      serviceCharge: 0,
      taxAmount: 3960,
      roundingAdjustment: 40,
      totalAmount: 40000,
      amountReceived: null,
      changeAmount: null,
      discountPresetId: null,
      lines: [
        {
          id: 'retry-line',
          productId: 'espresso',
          quantity: 2,
          options: ['Oat milk'],
          modifierIds: ['oat'],
        },
      ],
    };
    create.mockResolvedValueOnce(orderResponse);
    await service.create('outlet-id', input);
    findUnique.mockResolvedValueOnce(orderResponse);

    await expect(service.create('outlet-id', input)).resolves.toMatchObject({
      id: input.idempotencyKey,
    });
    expect(create).toHaveBeenCalledTimes(1);
    expect(rawExecute).toHaveBeenCalledTimes(1);
    expect(reservationCreate).toHaveBeenCalledTimes(1);
  });

  it('rejects a stock-short order before creating an order or reservations', async () => {
    rawExecute.mockResolvedValueOnce(0);
    inventoryFindMany.mockResolvedValueOnce({
      onHand: new Prisma.Decimal(100),
      reservedQuantity: new Prisma.Decimal(90),
    });

    await expect(service.create('outlet-id', input)).rejects.toThrow(
      '10 available, 36 required',
    );
    expect(create).not.toHaveBeenCalled();
    expect(reservationCreate).not.toHaveBeenCalled();
  });

  it.each([
    { id: 'regular', name: 'Regular', priceAdjustment: 0, unitPrice: 10000 },
    { id: 'medium', name: 'Medium', priceAdjustment: 3000, unitPrice: 13000 },
    { id: 'large', name: 'Large', priceAdjustment: 6000, unitPrice: 16000 },
  ])(
    'prices $name with its own adjustment and deducts its cup',
    async (size) => {
      const cup = {
        id: 'cup-id',
        code: 'cup',
        name: 'Cup 12 oz',
        baseUnit: 'EACH',
        averageUnitCost: new Prisma.Decimal(1500),
        isActive: true,
      };
      menuFindMany.mockResolvedValueOnce([
        {
          ...product,
          recipeSizeVariants: [
            {
              id: size.id,
              name: size.name,
              priceAdjustment: size.priceAdjustment,
              sortOrder: 0,
              lines: [
                { quantity: new Prisma.Decimal(1), inventoryItem: cup },
              ],
            },
          ],
        },
      ]);
      const tax = Math.floor(
        (size.unitPrice * ORDER_PRICING_POLICY.taxPercent + 50) / 100,
      );
      const rounded = roundPayableTotal(size.unitPrice + tax);
      const sizedInput = {
        ...input,
        subtotal: size.unitPrice,
        total: rounded.total,
        tax,
        lines: [
          {
            productId: 'espresso',
            name: product.name,
            quantity: 1,
            unitPrice: size.unitPrice,
            total: size.unitPrice,
            modifierIds: ['fresh'],
            options: [size.name, 'Susu segar'],
            sizeVariantId: size.id,
          },
        ],
      } as unknown as CreateOrderDto;
      create.mockResolvedValueOnce({
        id: 'sized-order',
        idempotencyKey: sizedInput.idempotencyKey,
        createdAt: new Date(sizedInput.createdAt),
        paymentMethod: 'QRIS',
        fulfillmentStatus: 'PROCESSING',
        subtotalAmount: size.unitPrice,
        discountAmount: 0,
        serviceCharge: 0,
        taxAmount: tax,
        roundingAdjustment: rounded.adjustment,
        totalAmount: rounded.total,
        amountReceived: null,
        changeAmount: null,
        lines: [{ id: 'sized-line-id' }],
      });

      await service.create('outlet-id', sizedInput);

      const createArgs = create.mock.calls[0][0] as {
        data: { lines: { create: Array<Record<string, unknown>> } };
      };
      expect(createArgs.data.lines.create[0]).toMatchObject({
        unitPrice: size.unitPrice,
        sizeVariantId: size.id,
        options: expect.arrayContaining([size.name]),
      });
      expect(reservationCreate).toHaveBeenCalledWith({
        data: {
          outletId: 'outlet-id',
          orderLineId: 'sized-line-id',
          inventoryItemId: 'cup-id',
          quantity: new Prisma.Decimal(1),
        },
      });
    },
  );

  it('deducts sub-recipe ingredients scaled by the size quantity', async () => {
    const milk = {
      id: 'milk-id',
      code: 'milk',
      name: 'Susu',
      baseUnit: 'ML',
      averageUnitCost: new Prisma.Decimal(20),
      isActive: true,
    };
    menuFindMany.mockResolvedValueOnce([
      {
        ...product,
        recipeSizeVariants: [
          {
            id: 'large',
            name: 'Large',
            priceAdjustment: 6000,
            sortOrder: 0,
            lines: [
              {
                quantity: new Prisma.Decimal(2),
                inventoryItem: null,
                componentRecipe: {
                  lines: [
                    { quantity: new Prisma.Decimal(50), inventoryItem: milk, modifierId: '' },
                  ],
                },
              },
            ],
          },
        ],
      },
    ]);
    const tax = Math.floor((16000 * ORDER_PRICING_POLICY.taxPercent + 50) / 100);
    const rounded = roundPayableTotal(16000 + tax);
    const sizedInput = {
      ...input,
      subtotal: 16000,
      total: rounded.total,
      tax,
      lines: [
        {
          productId: 'espresso',
          name: product.name,
          quantity: 1,
          unitPrice: 16000,
          total: 16000,
          modifierIds: ['fresh'],
          options: ['Susu segar'],
          sizeVariantId: 'large',
        },
      ],
    } as unknown as CreateOrderDto;
    create.mockResolvedValueOnce({
      id: 'sized-order',
      idempotencyKey: sizedInput.idempotencyKey,
      createdAt: new Date(sizedInput.createdAt),
      paymentMethod: 'QRIS',
      fulfillmentStatus: 'PROCESSING',
      subtotalAmount: 16000,
      discountAmount: 0,
      serviceCharge: 0,
      taxAmount: tax,
      roundingAdjustment: rounded.adjustment,
      totalAmount: rounded.total,
      amountReceived: null,
      changeAmount: null,
      lines: [{ id: 'sized-line-id' }],
    });

    await service.create('outlet-id', sizedInput);

    expect(reservationCreate).toHaveBeenCalledWith({
      data: {
        outletId: 'outlet-id',
        orderLineId: 'sized-line-id',
        inventoryItemId: 'milk-id',
        quantity: new Prisma.Decimal(100),
      },
    });
  });

  it('rejects forged line price snapshots instead of persisting them', async () => {
    const forged = {
      ...input,
      lines: [{ ...input.lines[0], unitPrice: 1, total: 2 }],
    };

    await expect(service.create('outlet-id', forged)).rejects.toBeInstanceOf(
      ConflictException,
    );
    expect(create).not.toHaveBeenCalled();
  });

  it('rejects stale menu prices for pending offline orders', async () => {
    const stale = {
      ...input,
      lines: [{ ...input.lines[0], unitPrice: 150, total: 300 }],
    };

    await expect(service.create('outlet-id', stale)).rejects.toBeInstanceOf(
      ConflictException,
    );
    expect(create).not.toHaveBeenCalled();
  });

  it('rejects products outside the outlet or unavailable products', async () => {
    menuFindMany.mockResolvedValueOnce([]);

    await expect(service.create('outlet-id', input)).rejects.toBeInstanceOf(
      ConflictException,
    );
    expect(create).not.toHaveBeenCalled();
  });

  it('does not resurrect legacy modifiers when reusable mappings are empty', async () => {
    menuFindMany.mockResolvedValueOnce([
      {
        ...product,
        modifierMappings: [],
      },
    ]);

    await expect(service.create('outlet-id', input)).rejects.toBeInstanceOf(
      ConflictException,
    );
    expect(create).not.toHaveBeenCalled();
  });

  it('rejects unknown or invalid modifier selections', async () => {
    const invalid = {
      ...input,
      lines: [
        { ...input.lines[0], modifierIds: ['forged'], options: undefined },
      ],
    };

    await expect(service.create('outlet-id', invalid)).rejects.toBeInstanceOf(
      ConflictException,
    );
    expect(create).not.toHaveBeenCalled();
  });

  it('requires cash tender at least equal to the server-computed total', async () => {
    const underpaid = {
      ...input,
      paymentMethod: 'CASH' as CreateOrderDto['paymentMethod'],
      amountReceived: 399,
      lines: [{ ...input.lines[0], unitPrice: 180, total: 360 }],
    };

    await expect(service.create('outlet-id', underpaid)).rejects.toBeInstanceOf(
      ConflictException,
    );
    expect(create).not.toHaveBeenCalled();
  });

  it('returns an identical persisted legacy order after a menu price changes', async () => {
    findUnique.mockResolvedValueOnce({
      idempotencyKey: input.idempotencyKey,
      idempotencyHash: orderHash(input),
      createdAt: new Date(input.createdAt),
      paymentMethod: 'QRIS',
      fulfillmentStatus: 'PROCESSING',
      subtotalAmount: 36000,
      discountAmount: 0,
      serviceCharge: 0,
      taxAmount: 3960,
      roundingAdjustment: 40,
      totalAmount: 40000,
      amountReceived: null,
      changeAmount: null,
      lines: [
        {
          productId: 'espresso',
          name: product.name,
          quantity: 2,
          unitPrice: 18000,
          total: 36000,
          options: ['Oat milk'],
          modifierIds: ['oat'],
        },
      ],
    });

    const result = await service.create('outlet-id', input);

    expect(result.total).toBe(40000);
    expect(menuFindMany).not.toHaveBeenCalled();
    expect(create).not.toHaveBeenCalled();
  });

  it('returns the mobile idempotency key as the pagination cursor', async () => {
    findMany.mockResolvedValueOnce([
      {
        idempotencyKey: 'HK-device-001',
        createdAt: new Date(input.createdAt),
        paymentMethod: 'QRIS',
        fulfillmentStatus: 'PROCESSING',
        subtotalAmount: 20000,
        discountAmount: 0,
        serviceCharge: 0,
        taxAmount: 2200,
        roundingAdjustment: -200,
        totalAmount: 22000,
        amountReceived: null,
        changeAmount: null,
        lines: [],
      },
    ]);

    const page = await service.list('outlet-id', { limit: '1' });

    expect(page.nextCursor).toBe('HK-device-001');
    expect(findMany).toHaveBeenCalledWith(
      expect.objectContaining({ take: 1, where: { outletId: 'outlet-id' } }),
    );
  });
});
