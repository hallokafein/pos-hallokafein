import { Prisma } from '../generated/prisma/client.js';

export interface FifoOpenedPackage {
  id: string;
  remainingQuantity: Prisma.Decimal;
}

export interface FifoSealedLot {
  id: string;
  packageQuantity: Prisma.Decimal;
  sealedCount: number;
}

export interface FifoPackageConsumption {
  opened: Array<{
    id: string;
    quantity: Prisma.Decimal;
    remaining: Prisma.Decimal;
  }>;
  sealed: Array<{
    lotId: string;
    packageIndex: number;
    opened: Prisma.Decimal;
    remaining: Prisma.Decimal;
  }>;
}

export function planFifoPackageConsumption(
  requiredQuantity: Prisma.Decimal,
  openedPackages: FifoOpenedPackage[],
  sealedLots: FifoSealedLot[],
): FifoPackageConsumption {
  if (!requiredQuantity.gt(0)) return { opened: [], sealed: [] };
  if (
    openedPackages.some((pkg) => pkg.remainingQuantity.lt(0)) ||
    sealedLots.some(
      (lot) =>
        lot.sealedCount < 0 ||
        !Number.isInteger(lot.sealedCount) ||
        !lot.packageQuantity.gt(0),
    )
  ) {
    throw new Error('Invalid package inventory state');
  }

  let remaining = requiredQuantity;
  const opened: FifoPackageConsumption['opened'] = [];
  for (const pkg of openedPackages) {
    if (remaining.isZero()) break;
    const consumed = Prisma.Decimal.min(remaining, pkg.remainingQuantity);
    if (consumed.isZero()) continue;
    opened.push({
      id: pkg.id,
      quantity: consumed,
      remaining: pkg.remainingQuantity.sub(consumed),
    });
    remaining = remaining.sub(consumed);
  }

  const sealed: FifoPackageConsumption['sealed'] = [];
  for (const lot of sealedLots) {
    for (
      let packageIndex = 0;
      packageIndex < lot.sealedCount && remaining.gt(0);
      packageIndex++
    ) {
      const opened = Prisma.Decimal.min(remaining, lot.packageQuantity);
      sealed.push({
        lotId: lot.id,
        packageIndex,
        opened,
        remaining: lot.packageQuantity.sub(opened),
      });
      remaining = remaining.sub(opened);
    }
    if (remaining.isZero()) break;
  }

  if (remaining.gt(0)) throw new Error('Insufficient unexpired package stock');
  return { opened, sealed };
}
