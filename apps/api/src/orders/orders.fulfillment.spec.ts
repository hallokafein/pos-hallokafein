import { jest } from '@jest/globals';
import { Prisma } from '../generated/prisma/client.js';
import { OrdersService } from './orders.service.js';

describe('OrdersService fulfillment reservations', () => {
  const transaction = jest.fn<(...args: never[]) => Promise<unknown>>();
  const findUnique = jest.fn<(...args: never[]) => Promise<unknown>>();
  const orderUpdateMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const inventoryFindMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const inventoryFindFirst = jest.fn<(...args: never[]) => Promise<unknown>>();
  const inventoryUpdateMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const reservationFindMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const reservationUpdate = jest.fn<(...args: never[]) => Promise<unknown>>();
  const stockMovementCreate = jest.fn<(...args: never[]) => Promise<unknown>>();
  const statusEventCreate = jest.fn<(...args: never[]) => Promise<unknown>>();
  const order = {
    id: 'order-uuid',
    idempotencyKey: 'order-key',
    createdAt: new Date('2026-10-10T12:00:00.000Z'),
    fulfillmentStatus: 'PROCESSING',
    paymentMethod: 'QRIS',
    subtotalAmount: 2000,
    discountAmount: 0,
    serviceCharge: 0,
    taxAmount: 220,
    totalAmount: 2220,
    amountReceived: null,
    changeAmount: null,
    lines: [
      {
        id: 'line-uuid',
        productId: 'latte',
        name: 'Latte',
        quantity: 2,
        unitPrice: 1000,
        total: 2000,
        options: [],
        modifierIds: [],
        recipeSnapshot: [
          {
            inventoryItemId: 'beans-uuid',
            name: 'Coffee beans',
            quantity: '10',
          },
        ],
      },
    ],
    financialEvents: [],
  };
  const tx = {
    order: {
      findUnique,
      findUniqueOrThrow: findUnique,
      updateMany: orderUpdateMany,
    },
    inventoryReservation: {
      findMany: reservationFindMany,
      update: reservationUpdate,
    },
    inventoryItem: {
      findMany: inventoryFindMany,
      findFirst: inventoryFindFirst,
      updateMany: inventoryUpdateMany,
    },
    stockMovement: { create: stockMovementCreate },
    orderStatusEvent: { create: statusEventCreate },
  };
  const service = new OrdersService({ $transaction: transaction } as never);

  beforeEach(() => {
    jest.clearAllMocks();
    findUnique
      .mockResolvedValueOnce({ ...order, fulfillmentStatus: 'PROCESSING' })
      .mockResolvedValueOnce({ ...order, fulfillmentStatus: 'COMPLETED' });
    orderUpdateMany.mockResolvedValue({ count: 1 });
    inventoryFindMany.mockResolvedValue([
      {
        id: 'beans-uuid',
        name: 'Coffee beans',
        averageUnitCost: new Prisma.Decimal(5),
        openedShelfLifeDays: null,
        packageQuantity: null,
        baseUnit: 'GRAM',
      },
    ]);
    inventoryFindFirst.mockResolvedValue({
      onHand: new Prisma.Decimal(100),
      reservedQuantity: new Prisma.Decimal(80),
    });
    inventoryUpdateMany.mockResolvedValue({ count: 1 });
    reservationFindMany.mockResolvedValue([
      {
        id: 'reservation-uuid',
        outletId: 'outlet-uuid',
        orderLineId: 'line-uuid',
        inventoryItemId: 'beans-uuid',
        quantity: new Prisma.Decimal(20),
        status: 'ACTIVE',
      },
    ]);
    reservationUpdate.mockResolvedValue({ status: 'CONSUMED' });
    stockMovementCreate.mockResolvedValue({});
    statusEventCreate.mockResolvedValue({});
    transaction.mockImplementation(async (...args: never[]) => {
      const [callback] = args as unknown as [
        (client: typeof tx) => Promise<unknown>,
      ];
      return callback(tx);
    });
  });

  it('consumes its own reservation while preserving other orders’ reservations', async () => {
    const result = await service.updateFulfillment(
      'outlet-uuid',
      'order-key',
      'COMPLETED',
      'actor-uuid',
    );

    expect(result.fulfillmentStatus).toBe('completed');
    expect(inventoryUpdateMany).toHaveBeenCalledWith({
      where: {
        id: 'beans-uuid',
        outletId: 'outlet-uuid',
        isActive: true,
        onHand: { gte: new Prisma.Decimal(20) },
        reservedQuantity: { gte: new Prisma.Decimal(20) },
      },
      data: {
        onHand: { decrement: new Prisma.Decimal(20) },
        reservedQuantity: { decrement: new Prisma.Decimal(20) },
      },
    });
    expect(reservationUpdate).toHaveBeenCalledWith({
      where: { id: 'reservation-uuid' },
      data: { status: 'CONSUMED' },
    });
    expect(stockMovementCreate).toHaveBeenCalledTimes(1);
    expect(statusEventCreate).toHaveBeenCalledTimes(1);
  });
});
