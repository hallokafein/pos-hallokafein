import { Prisma } from '../generated/prisma/client.js';
import { planFifoPackageConsumption } from './package-lifecycle.js';

describe('planFifoPackageConsumption', () => {
  it('consumes opened packages by caller order before opening sealed packages', () => {
    const result = planFifoPackageConsumption(
      new Prisma.Decimal(8),
      [
        { id: 'opened-first', remainingQuantity: new Prisma.Decimal(3) },
        { id: 'opened-next', remainingQuantity: new Prisma.Decimal(4) },
      ],
      [
        {
          id: 'sealed',
          packageQuantity: new Prisma.Decimal(10),
          sealedCount: 1,
        },
      ],
    );
    expect(result.opened).toEqual([
      {
        id: 'opened-first',
        quantity: new Prisma.Decimal(3),
        remaining: new Prisma.Decimal(0),
      },
      {
        id: 'opened-next',
        quantity: new Prisma.Decimal(4),
        remaining: new Prisma.Decimal(0),
      },
    ]);
    expect(result.sealed).toEqual([
      {
        lotId: 'sealed',
        packageIndex: 0,
        opened: new Prisma.Decimal(1),
        remaining: new Prisma.Decimal(9),
      },
    ]);
  });

  it('rejects malformed package quantities and counts', () => {
    expect(() =>
      planFifoPackageConsumption(
        new Prisma.Decimal(1),
        [],
        [{ id: 'bad', packageQuantity: new Prisma.Decimal(0), sealedCount: 1 }],
      ),
    ).toThrow('Invalid package inventory state');
  });

  it('rejects consumption beyond opened and sealed stock', () => {
    expect(() =>
      planFifoPackageConsumption(
        new Prisma.Decimal(8),
        [{ id: 'opened', remainingQuantity: new Prisma.Decimal(2) }],
        [
          {
            id: 'sealed',
            packageQuantity: new Prisma.Decimal(5),
            sealedCount: 1,
          },
        ],
      ),
    ).toThrow('Insufficient unexpired package stock');
  });
});
