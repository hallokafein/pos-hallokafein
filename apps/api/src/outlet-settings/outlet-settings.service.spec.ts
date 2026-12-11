import { jest } from '@jest/globals';
import { BadRequestException } from '@nestjs/common';
import type { PrismaService } from '../prisma/prisma.service.js';
import type { BusinessHourDto } from './outlet-settings.dto.js';
import {
  businessHoursError,
  revenueTargetDateError,
} from './outlet-settings.rules.js';
import { OutletSettingsService } from './outlet-settings.service.js';

const OUTLET_ID = '11111111-1111-4111-8111-111111111111';
// 10 Desember 2026 10:00 WIB (03:00 UTC).
const NOW = new Date('2026-12-10T03:00:00Z');

const TARGET_ROW = {
  effectiveFrom: new Date('2026-12-01T00:00:00.000Z'),
  amount: 1_500_000,
  updatedAt: new Date('2026-12-01T02:10:00.000Z'),
};

const HOURS: BusinessHourDto[] = [
  0, 1, 2, 3, 4, 5, 6,
].map((weekday) => ({
  weekday,
  isClosed: weekday === 6,
  openMinute: weekday === 6 ? 0 : 420,
  closeMinute: weekday === 6 ? 0 : 1320,
}));

const setup = (rows: { targets?: unknown[]; hours?: unknown[] } = {}) => {
  const findUnique = jest.fn<(...args: unknown[]) => Promise<unknown>>();
  findUnique.mockResolvedValue({ timezone: 'Asia/Jakarta' });
  const targetFindMany = jest.fn<(...args: unknown[]) => Promise<unknown[]>>();
  targetFindMany.mockResolvedValue(rows.targets ?? [TARGET_ROW]);
  const upsert = jest.fn<(...args: unknown[]) => Promise<unknown>>();
  upsert.mockResolvedValue(TARGET_ROW);
  const targetDeleteMany = jest.fn<(...args: unknown[]) => Promise<unknown>>();
  targetDeleteMany.mockResolvedValue({ count: 1 });
  const hourFindMany = jest.fn<(...args: unknown[]) => Promise<unknown[]>>();
  hourFindMany.mockResolvedValue(
    rows.hours ??
      HOURS.map(({ weekday, isClosed, openMinute, closeMinute }) => ({
        weekday,
        isClosed,
        openMinute,
        closeMinute,
      })),
  );
  const deleteMany = jest.fn<(...args: unknown[]) => Promise<unknown>>();
  deleteMany.mockResolvedValue({ count: 7 });
  const createMany = jest.fn<(...args: unknown[]) => Promise<unknown>>();
  createMany.mockResolvedValue({ count: 7 });
  const transaction = jest.fn(
    async (callback: (tx: unknown) => Promise<unknown>) =>
      callback({ outletBusinessHour: { deleteMany, createMany } }),
  );
  const prisma = {
    outlet: { findUnique },
    outletRevenueTarget: {
      findMany: targetFindMany,
      upsert,
      deleteMany: targetDeleteMany,
    },
    outletBusinessHour: { findMany: hourFindMany },
    $transaction: transaction,
  } as unknown as PrismaService;
  return {
    service: new OutletSettingsService(prisma),
    findUnique,
    targetFindMany,
    upsert,
    targetDeleteMany,
    hourFindMany,
    deleteMany,
    createMany,
    transaction,
  };
};

describe('OutletSettingsService', () => {
  it('returns timezone, targets and hours, with dates as YYYY-MM-DD', async () => {
    const { service } = setup();

    const result = await service.getSettings(OUTLET_ID);

    expect(result.timezone).toBe('Asia/Jakarta');
    expect(result.revenueTargets).toEqual([
      {
        effectiveFrom: '2026-12-01',
        amount: 1_500_000,
        updatedAt: '2026-12-01T02:10:00.000Z',
      },
    ]);
    expect(result.businessHours).toHaveLength(7);
    expect(result.businessHours[6]).toEqual({
      weekday: 6,
      isClosed: true,
      openMinute: 0,
      closeMinute: 0,
    });
  });

  it('returns empty lists when nothing is set yet', async () => {
    const { service } = setup({ targets: [], hours: [] });

    const result = await service.getSettings(OUTLET_ID);

    expect(result.revenueTargets).toEqual([]);
    expect(result.businessHours).toEqual([]);
  });

  it('falls back to the default timezone when the outlet is missing', async () => {
    const { service, findUnique } = setup();
    findUnique.mockResolvedValue(null);

    const result = await service.getSettings(OUTLET_ID);

    expect(result.timezone).toBe('Asia/Jakarta');
  });

  it('stores one target per date with a UTC date value', async () => {
    const { service, upsert } = setup();

    await service.putRevenueTarget(
      OUTLET_ID,
      { effectiveFrom: '2026-12-15', amount: 1_750_000 },
      NOW,
    );

    const [args] = upsert.mock.calls[0] as unknown as [
      {
        where: { outletId_effectiveFrom: { outletId: string; effectiveFrom: Date } };
        create: { effectiveFrom: Date; amount: number };
        update: { amount: number };
      },
    ];
    expect(args.where.outletId_effectiveFrom.outletId).toBe(OUTLET_ID);
    expect(args.where.outletId_effectiveFrom.effectiveFrom.toISOString()).toBe(
      '2026-12-15T00:00:00.000Z',
    );
    expect(args.create.amount).toBe(1_750_000);
    expect(args.update).toEqual({ amount: 1_750_000 });
  });

  it('rejects a target date more than one year ahead', async () => {
    const { service, upsert } = setup();

    await expect(
      service.putRevenueTarget(
        OUTLET_ID,
        { effectiveFrom: '2028-01-01', amount: 100_000 },
        NOW,
      ),
    ).rejects.toBeInstanceOf(BadRequestException);
    expect(upsert).not.toHaveBeenCalled();
  });

  it('rejects an impossible date such as 31 February', async () => {
    const { service, upsert } = setup();

    await expect(
      service.putRevenueTarget(
        OUTLET_ID,
        { effectiveFrom: '2027-02-31', amount: 100_000 },
        NOW,
      ),
    ).rejects.toBeInstanceOf(BadRequestException);
    expect(upsert).not.toHaveBeenCalled();
  });

  it('deletes only the matching outlet and date', async () => {
    const { service, targetDeleteMany } = setup();

    await service.deleteRevenueTarget(OUTLET_ID, '2026-12-01');

    const [args] = targetDeleteMany.mock.calls[0] as unknown as [
      { where: { outletId: string; effectiveFrom: Date } },
    ];
    expect(args.where.outletId).toBe(OUTLET_ID);
    expect(args.where.effectiveFrom.toISOString()).toBe(
      '2026-12-01T00:00:00.000Z',
    );
  });

  it('deletes a target dated far ahead instead of rejecting it', async () => {
    const { service, targetDeleteMany } = setup();

    await service.deleteRevenueTarget(OUTLET_ID, '2030-01-01');

    expect(targetDeleteMany).toHaveBeenCalledTimes(1);
  });

  it('rejects a malformed date when deleting', async () => {
    const { service, targetDeleteMany } = setup();

    await expect(
      service.deleteRevenueTarget(OUTLET_ID, '2026-13-01'),
    ).rejects.toBeInstanceOf(BadRequestException);
    expect(targetDeleteMany).not.toHaveBeenCalled();
  });

  it('replaces all seven days in one transaction', async () => {
    const { service, deleteMany, createMany, transaction } = setup();

    await service.putBusinessHours(OUTLET_ID, { hours: HOURS });

    expect(transaction).toHaveBeenCalledTimes(1);
    expect(deleteMany).toHaveBeenCalledTimes(1);
    const [data] = createMany.mock.calls[0] as unknown as [
      { data: { outletId: string; weekday: number }[] },
    ];
    expect(data.data).toHaveLength(7);
    expect(data.data.every((row) => row.outletId === OUTLET_ID)).toBe(true);
  });

  it('zeroes the minutes of a closed day before saving', async () => {
    const { service, createMany } = setup();
    const hours = HOURS.map((hour) =>
      hour.weekday === 3
        ? { ...hour, isClosed: true, openMinute: 600, closeMinute: 900 }
        : hour,
    );

    await service.putBusinessHours(OUTLET_ID, { hours });

    const [data] = createMany.mock.calls[0] as unknown as [
      { data: { weekday: number; isClosed: boolean; openMinute: number }[] },
    ];
    const wednesday = data.data.find((row) => row.weekday === 3);
    expect(wednesday).toMatchObject({
      isClosed: true,
      openMinute: 0,
      closeMinute: 0,
    });
  });

  it('rejects a duplicate weekday before touching the database', async () => {
    const { service, transaction } = setup();
    const hours = HOURS.map((hour) =>
      hour.weekday === 5 ? { ...hour, weekday: 4 } : hour,
    );

    await expect(
      service.putBusinessHours(OUTLET_ID, { hours }),
    ).rejects.toBeInstanceOf(BadRequestException);
    expect(transaction).not.toHaveBeenCalled();
  });

  it('rejects hours where open equals close', async () => {
    const { service, transaction } = setup();
    const hours = HOURS.map((hour) =>
      hour.weekday === 2 ? { ...hour, closeMinute: 420 } : hour,
    );

    await expect(
      service.putBusinessHours(OUTLET_ID, { hours }),
    ).rejects.toBeInstanceOf(BadRequestException);
    expect(transaction).not.toHaveBeenCalled();
  });
});

describe('outlet settings rules', () => {
  it('accepts a target date exactly one year ahead', () => {
    expect(revenueTargetDateError('2027-12-10', NOW)).toBeNull();
  });

  it('rejects a malformed target date', () => {
    expect(revenueTargetDateError('10-12-2026', NOW)).not.toBeNull();
  });

  it('accepts overnight hours where close is before open', () => {
    const hours = HOURS.map((hour) =>
      hour.weekday === 4
        ? { ...hour, openMinute: 1080, closeMinute: 120 }
        : hour,
    );
    expect(businessHoursError(hours)).toBeNull();
  });

  it('rejects a day outside 0-6', () => {
    const hours = HOURS.map((hour) =>
      hour.weekday === 0 ? { ...hour, weekday: 7 } : hour,
    );
    expect(businessHoursError(hours)).not.toBeNull();
  });

  it('ignores equal minutes on a closed day', () => {
    const hours = HOURS.map((hour) =>
      hour.weekday === 6
        ? { ...hour, isClosed: true, openMinute: 600, closeMinute: 600 }
        : hour,
    );
    expect(businessHoursError(hours)).toBeNull();
  });

  it('rejects fewer than seven days', () => {
    expect(businessHoursError(HOURS.slice(0, 6))).not.toBeNull();
  });
});
