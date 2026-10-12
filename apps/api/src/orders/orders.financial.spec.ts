import { jest } from '@jest/globals';
import { ConflictException } from '@nestjs/common';
import { Prisma } from '../generated/prisma/client.js';
import { OrdersService } from './orders.service.js';

describe('OrdersService financial events', () => {
  const transaction = jest.fn<(...args: never[]) => Promise<unknown>>();
  const service = new OrdersService({ $transaction: transaction } as never);
  const reservationFindMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const reservationUpdateMany =
    jest.fn<(...args: never[]) => Promise<unknown>>();
  const inventoryUpdateMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const tx = {
    inventoryReservation: {
      findMany: reservationFindMany,
      updateMany: reservationUpdateMany,
    },
    inventoryItem: { updateMany: inventoryUpdateMany },
    order: { findFirst: jest.fn<(...args: never[]) => Promise<unknown>>() },
    orderFinancialEvent: {
      findFirst: jest.fn<(...args: never[]) => Promise<unknown>>(),
      create: jest.fn<(...args: never[]) => Promise<unknown>>(),
    },
  };
  const input = { idempotencyKey: 'event-1', reason: 'Incorrect order' };
  const order = {
    id: 'order-uuid',
    fulfillmentStatus: 'PROCESSING',
    subtotalAmount: 1000,
    discountAmount: 0,
    taxAmount: 0,
    serviceCharge: 0,
    totalAmount: 1000,
    paymentMethod: 'CASH',
    lines: [
      { id: 'line-a', total: 600, quantity: 1 },
      { id: 'line-b', total: 400, quantity: 1 },
    ],
    financialEvents: [] as Array<{ type: string; amount: number }>,
  };

  beforeEach(() => {
    jest.clearAllMocks();
    tx.order.findFirst.mockResolvedValue(order);
    reservationFindMany.mockResolvedValue([]);
    reservationUpdateMany.mockResolvedValue({ count: 1 });
    inventoryUpdateMany.mockResolvedValue({ count: 1 });
    tx.orderFinancialEvent.findFirst.mockResolvedValue(null);
    tx.orderFinancialEvent.create.mockImplementation(async (args: never) => {
      const data = (args as unknown as { data: Record<string, unknown> }).data;
      return { id: 'event-uuid', occurredAt: new Date(), ...data };
    });
    transaction.mockImplementation(async (...args: never[]) => {
      const [callback] = args as unknown as [
        (client: typeof tx) => Promise<unknown>,
      ];
      return callback(tx);
    });
  });

  it('records a one-time void for an uncompleted order with trusted actor and outlet', async () => {
    const result = await service.voidOrder(
      'outlet-a',
      'order-1',
      'user-a',
      input,
    );
    expect(tx.orderFinancialEvent.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        outletId: 'outlet-a',
        orderId: 'order-uuid',
        actorUserId: 'user-a',
        type: 'VOID',
        amount: 1000,
        reason: 'Incorrect order',
        idempotencyKey: 'event-1',
      }),
    });
    expect(result).toMatchObject({
      type: 'VOID',
      amount: 1000,
      recordedOnly: false,
    });
  });

  it('releases active stock reservations once when voiding a processing order', async () => {
    reservationUpdateMany.mockResolvedValueOnce({ count: 2 });
    reservationFindMany.mockResolvedValueOnce([
      {
        id: 'reservation-a',
        status: 'ACTIVE',
        quantity: new Prisma.Decimal(30),
        inventoryItemId: 'beans',
      },
      {
        id: 'reservation-b',
        status: 'ACTIVE',
        quantity: new Prisma.Decimal(20),
        inventoryItemId: 'beans',
      },
    ]);

    await service.voidOrder('outlet-a', 'order-1', 'user-a', input);

    expect(inventoryUpdateMany).toHaveBeenCalledWith({
      where: {
        id: 'beans',
        outletId: 'outlet-a',
        reservedQuantity: { gte: new Prisma.Decimal(50) },
      },
      data: { reservedQuantity: { decrement: new Prisma.Decimal(50) } },
    });
    expect(reservationUpdateMany).toHaveBeenCalledWith({
      where: {
        outletId: 'outlet-a',
        id: { in: ['reservation-a', 'reservation-b'] },
        status: 'ACTIVE',
      },
      data: { status: 'RELEASED' },
    });
    expect(tx.orderFinancialEvent.create).toHaveBeenCalledTimes(1);
  });

  it('rejects inconsistent reservation release and rolls back the financial event', async () => {
    reservationFindMany.mockResolvedValueOnce([
      {
        id: 'reservation-a',
        status: 'ACTIVE',
        quantity: new Prisma.Decimal(50),
        inventoryItemId: 'beans',
      },
    ]);
    inventoryUpdateMany.mockResolvedValueOnce({ count: 0 });

    await expect(
      service.voidOrder('outlet-a', 'order-1', 'user-a', input),
    ).rejects.toThrow('reservation is inconsistent');
    expect(tx.orderFinancialEvent.create).not.toHaveBeenCalled();
  });

  it('rejects void after completion and rejects a repeated void', async () => {
    tx.order.findFirst.mockResolvedValueOnce({
      ...order,
      fulfillmentStatus: 'COMPLETED',
    });
    await expect(
      service.voidOrder('outlet-a', 'order-1', 'user-a', input),
    ).rejects.toBeInstanceOf(ConflictException);
    tx.order.findFirst.mockResolvedValueOnce({
      ...order,
      financialEvents: [{ type: 'VOID', amount: 1000 }],
    });
    await expect(
      service.voidOrder('outlet-a', 'order-1', 'user-a', input),
    ).rejects.toBeInstanceOf(ConflictException);
  });

  it('records refunds up to the remaining order balance and marks them manual', async () => {
    tx.order.findFirst.mockResolvedValueOnce({
      ...order,
      fulfillmentStatus: 'COMPLETED',
      financialEvents: [{ type: 'REFUND', amount: 300 }],
    });
    const result = await service.refundOrder('outlet-a', 'order-1', 'user-a', {
      ...input,
      amount: 700,
    });
    expect(tx.orderFinancialEvent.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        type: 'REFUND',
        amount: 700,
        paymentMethod: 'CASH',
        allocations: expect.arrayContaining([
          expect.objectContaining({
            orderLineId: 'line-a',
            amount: 420,
            netAmount: 420,
            quantity: null,
          }),
          expect.objectContaining({
            orderLineId: 'line-b',
            amount: 280,
            netAmount: 280,
            quantity: null,
          }),
        ]),
      }),
    });
    expect(result).toMatchObject({
      recordedOnly: true,
      remainingRefundable: 0,
    });
  });

  it('records positive rounding separately on the final quantity-based refund', async () => {
    const roundedOrder = {
      ...order,
      subtotalAmount: 20605,
      discountAmount: 0,
      taxAmount: 2267,
      roundingAdjustment: 128,
      totalAmount: 23000,
      lines: [{ id: 'line-a', total: 20605, quantity: 1 }],
    };
    tx.order.findFirst.mockResolvedValueOnce({
      ...roundedOrder,
      fulfillmentStatus: 'COMPLETED',
      financialEvents: [],
    });

    const result = await service.refundOrder('outlet-a', 'order-1', 'user-a', {
      ...input,
      lines: [{ orderLineId: 'line-a', quantity: 1 }],
    });

    expect(result).toMatchObject({ amount: 23000, remainingRefundable: 0 });
    expect(tx.orderFinancialEvent.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        amount: 23000,
        allocations: expect.arrayContaining([
          expect.objectContaining({ orderLineId: 'line-a', amount: 22872 }),
          expect.objectContaining({
            orderLineId: null,
            quantity: null,
            roundingAdjustment: 128,
            amount: 128,
          }),
        ]),
      }),
    });
  });

  it('records negative rounding separately on the final amount-based refund', async () => {
    const roundedOrder = {
      ...order,
      subtotalAmount: 20000,
      discountAmount: 0,
      taxAmount: 2200,
      roundingAdjustment: -200,
      totalAmount: 22000,
      lines: [{ id: 'line-a', total: 20000, quantity: 1 }],
    };
    tx.order.findFirst.mockResolvedValueOnce({
      ...roundedOrder,
      fulfillmentStatus: 'COMPLETED',
      financialEvents: [],
    });

    const result = await service.refundOrder('outlet-a', 'order-1', 'user-a', input);

    expect(result).toMatchObject({ amount: 22000, remainingRefundable: 0 });
    expect(tx.orderFinancialEvent.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        amount: 22000,
        allocations: expect.arrayContaining([
          expect.objectContaining({ orderLineId: 'line-a', amount: 22200 }),
          expect.objectContaining({
            orderLineId: null,
            quantity: null,
            roundingAdjustment: -200,
            amount: -200,
          }),
        ]),
      }),
    });
  });

  it('records deterministic discount and tax line allocations for selected quantities', async () => {
    tx.order.findFirst.mockResolvedValueOnce({
      ...order,
      fulfillmentStatus: 'COMPLETED',
      subtotalAmount: 1000,
      discountAmount: 100,
      taxAmount: 110,
      serviceCharge: 0,
      totalAmount: 1010,
      lines: [{ ...order.lines[0], quantity: 2 }, order.lines[1]],
      financialEvents: [],
    });
    const result = await service.refundOrder('outlet-a', 'order-1', 'user-a', {
      ...input,
      lines: [{ orderLineId: 'line-a', quantity: 1 }],
    });
    expect(result).toMatchObject({ amount: 303, recordedOnly: true });
    expect(tx.orderFinancialEvent.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        allocations: [
          {
            orderLineId: 'line-a',
            quantity: 1,
            grossAmount: 300,
            discountAmount: 30,
            taxAmount: 33,
            serviceCharge: 0,
            netAmount: 303,
            amount: 303,
          },
          {
            orderLineId: 'line-b',
            quantity: 0,
            grossAmount: 0,
            discountAmount: 0,
            taxAmount: 0,
            serviceCharge: 0,
            netAmount: 0,
            amount: 0,
          },
        ],
      }),
    });
  });

  it('returns the same quantity refund for a semantically identical idempotent retry', async () => {
    const selected = [{ orderLineId: 'line-a', quantity: 1 }];
    tx.order.findFirst.mockResolvedValueOnce({
      ...order,
      fulfillmentStatus: 'COMPLETED',
      lines: [{ ...order.lines[0], quantity: 2 }, order.lines[1]],
      financialEvents: [],
    });
    await service.refundOrder('outlet-a', 'order-1', 'user-a', {
      ...input,
      lines: selected,
    });
    const allocations = tx.orderFinancialEvent.create.mock
      .calls[0][0] as unknown as {
      data: { allocations: unknown };
    };
    tx.orderFinancialEvent.findFirst.mockResolvedValueOnce({
      id: 'event-uuid',
      orderId: 'order-uuid',
      type: 'REFUND',
      amount: 300,
      reason: 'Incorrect order',
      allocations: allocations.data.allocations,
    });
    await expect(
      service.refundOrder('outlet-a', 'order-1', 'user-a', {
        ...input,
        lines: selected,
      }),
    ).resolves.toMatchObject({ id: 'event-uuid', recordedOnly: true });
  });

  it('rejects refunds above remaining balance and refund on a void', async () => {
    tx.order.findFirst.mockResolvedValueOnce({
      ...order,
      fulfillmentStatus: 'COMPLETED',
      financialEvents: [{ type: 'REFUND', amount: 900 }],
    });
    await expect(
      service.refundOrder('outlet-a', 'order-1', 'user-a', {
        ...input,
        amount: 101,
      }),
    ).rejects.toBeInstanceOf(ConflictException);
    tx.order.findFirst.mockResolvedValueOnce({
      ...order,
      fulfillmentStatus: 'COMPLETED',
      financialEvents: [{ type: 'VOID', amount: 1000 }],
    });
    await expect(
      service.refundOrder('outlet-a', 'order-1', 'user-a', input),
    ).rejects.toBeInstanceOf(ConflictException);
  });

  it('returns the original event for an identical idempotent retry and rejects changed payload', async () => {
    tx.orderFinancialEvent.findFirst.mockResolvedValueOnce({
      id: 'event-uuid',
      orderId: 'order-uuid',
      type: 'VOID',
      amount: 1000,
      reason: 'Incorrect order',
    });
    await expect(
      service.voidOrder('outlet-a', 'order-1', 'user-a', input),
    ).resolves.toMatchObject({ id: 'event-uuid' });
    tx.orderFinancialEvent.findFirst.mockResolvedValueOnce({
      id: 'event-uuid',
      orderId: 'order-uuid',
      type: 'VOID',
      amount: 1000,
      reason: 'Incorrect order',
    });
    await expect(
      service.refundOrder('outlet-a', 'order-1', 'user-a', input),
    ).rejects.toBeInstanceOf(ConflictException);
  });
});
