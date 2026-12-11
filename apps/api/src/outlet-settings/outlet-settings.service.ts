import { BadRequestException, Injectable } from '@nestjs/common';
import { DEFAULT_OUTLET_TIMEZONE } from '../analytics/local-day.js';
import { PrismaService } from '../prisma/prisma.service.js';
import type {
  BusinessHoursDto,
  RevenueTargetDto,
} from './outlet-settings.dto.js';
import {
  businessHoursError,
  isoDateError,
  revenueTargetDateError,
} from './outlet-settings.rules.js';

type RevenueTargetView = {
  effectiveFrom: string;
  amount: number;
  updatedAt: string;
};

type BusinessHourView = {
  weekday: number;
  isClosed: boolean;
  openMinute: number;
  closeMinute: number;
};

type OutletSettingsResponse = {
  timezone: string;
  revenueTargets: RevenueTargetView[];
  businessHours: BusinessHourView[];
};

const toIsoDay = (value: Date): string => value.toISOString().slice(0, 10);
const fromIsoDay = (value: string): Date => new Date(`${value}T00:00:00.000Z`);

@Injectable()
export class OutletSettingsService {
  constructor(private readonly prisma: PrismaService) {}

  async getSettings(outletId: string): Promise<OutletSettingsResponse> {
    const [outlet, revenueTargets, businessHours] = await Promise.all([
      this.prisma.outlet.findUnique({
        where: { id: outletId },
        select: { timezone: true },
      }),
      this.listTargets(outletId),
      this.listHours(outletId),
    ]);
    return {
      timezone: outlet?.timezone ?? DEFAULT_OUTLET_TIMEZONE,
      revenueTargets,
      businessHours,
    };
  }

  /**
   * Menulis satu target. Tanggal yang sama dengan baris lama diganti, bukan
   * ditambah, supaya daftar tetap satu nilai per tanggal.
   */
  async putRevenueTarget(
    outletId: string,
    dto: RevenueTargetDto,
    now: Date = new Date(),
  ): Promise<RevenueTargetView[]> {
    const error = revenueTargetDateError(dto.effectiveFrom, now);
    if (error) throw new BadRequestException(error);

    const effectiveFrom = fromIsoDay(dto.effectiveFrom);
    await this.prisma.outletRevenueTarget.upsert({
      where: { outletId_effectiveFrom: { outletId, effectiveFrom } },
      create: { outletId, effectiveFrom, amount: dto.amount },
      update: { amount: dto.amount },
    });
    return this.listTargets(outletId);
  }

  /**
   * Menghapus target pada satu tanggal. Hanya format tanggal yang dicek, karena
   * tanggal lampau maupun jauh ke depan tetap sesuatu yang mungkin dihapus.
   * Tanggal tanpa target tidak membuat galat.
   */
  async deleteRevenueTarget(
    outletId: string,
    effectiveFrom: string,
  ): Promise<RevenueTargetView[]> {
    const error = isoDateError(effectiveFrom);
    if (error) throw new BadRequestException(error);

    await this.prisma.outletRevenueTarget.deleteMany({
      where: { outletId, effectiveFrom: fromIsoDay(effectiveFrom) },
    });
    return this.listTargets(outletId);
  }

  /**
   * Mengganti seluruh jam buka dalam satu transaksi. Tidak ada keadaan
   * setengah tersimpan bila salah satu baris gagal.
   */
  async putBusinessHours(
    outletId: string,
    dto: BusinessHoursDto,
  ): Promise<BusinessHourView[]> {
    const error = businessHoursError(dto.hours);
    if (error) throw new BadRequestException(error);

    await this.prisma.$transaction(async (tx) => {
      await tx.outletBusinessHour.deleteMany({ where: { outletId } });
      await tx.outletBusinessHour.createMany({
        // Hari tutup tidak menyimpan menit, supaya tidak terbaca sebagai jam buka.
        data: dto.hours.map((hour) => ({
          outletId,
          weekday: hour.weekday,
          isClosed: hour.isClosed,
          openMinute: hour.isClosed ? 0 : hour.openMinute,
          closeMinute: hour.isClosed ? 0 : hour.closeMinute,
        })),
      });
    });
    return this.listHours(outletId);
  }

  private async listTargets(outletId: string): Promise<RevenueTargetView[]> {
    const rows = await this.prisma.outletRevenueTarget.findMany({
      where: { outletId },
      orderBy: { effectiveFrom: 'asc' },
      select: { effectiveFrom: true, amount: true, updatedAt: true },
    });
    return rows.map((row) => ({
      effectiveFrom: toIsoDay(row.effectiveFrom),
      amount: row.amount,
      updatedAt: row.updatedAt.toISOString(),
    }));
  }

  private async listHours(outletId: string): Promise<BusinessHourView[]> {
    const rows = await this.prisma.outletBusinessHour.findMany({
      where: { outletId },
      orderBy: { weekday: 'asc' },
      select: {
        weekday: true,
        isClosed: true,
        openMinute: true,
        closeMinute: true,
      },
    });
    return rows.map((row) => ({
      weekday: row.weekday,
      isClosed: row.isClosed,
      openMinute: row.openMinute,
      closeMinute: row.closeMinute,
    }));
  }
}
