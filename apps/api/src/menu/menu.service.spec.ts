import { jest } from '@jest/globals';
import { ConflictException } from '@nestjs/common';
import { Prisma } from '../generated/prisma/client.js';
import { MenuService } from './menu.service.js';

describe('MenuService', () => {
  const findMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const findFirstOrThrow = jest.fn<(...args: never[]) => Promise<unknown>>();
  const create = jest.fn<(...args: never[]) => Promise<unknown>>();
  const updateMany = jest.fn<(...args: never[]) => Promise<unknown>>();
  const prisma = {
    menuItem: { findMany, findFirstOrThrow, create, updateMany },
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
            maxSelections: 1,
            options: [{ id: ' oat ', name: 'Oat milk', priceAdjustment: 0 }],
          },
          {
            id: 'milk',
            title: 'Milk duplicate',
            required: false,
            maxSelections: 1,
            options: [],
          },
        ],
      }),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(create).not.toHaveBeenCalled();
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
