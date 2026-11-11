import { Injectable, Logger } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service.js';
import {
  addIsoDays,
  localIsoDay,
  resolveTimeZone,
  zonedDayStart,
} from './local-day.js';
import {
  buildRestockSuggestions,
  RESTOCK_DEMAND_WINDOW_DAYS,
  RESTOCK_LEAD_TIME_DAYS,
  RESTOCK_TARGET_COVER_DAYS,
  type RestockSuggestion,
} from './restock-rules.js';
import { round2, round3 } from './rounding.js';

export type RestockSuggestionsResponse = {
  generatedAt: string;
  demandWindowDays: number;
  leadTimeDays: number;
  targetCoverDays: number;
  advisory: string;
  suggestions: RestockSuggestion[];
};

export type ItemUsage = {
  inventoryItemId: string;
  code: string;
  name: string;
  baseUnit: string;
  availableQuantity: number;
  averageDailyUsage: number;
  coverDays: number | null;
};

export type ItemUsageResponse = {
  generatedAt: string;
  demandWindowDays: number;
  /** false ketika agregat pemakaian gagal dimuat; angka pemakaian diisi 0. */
  usageAvailable: boolean;
  items: ItemUsage[];
};

type UsageWindow = {
  items: {
    id: string;
    code: string;
    name: string;
    baseUnit: string;
    isActive: boolean;
    onHand: unknown;
    reservedQuantity: unknown;
    reorderLevel: unknown;
    averageUnitCost: unknown;
  }[];
  consumedById: Map<string, number>;
};

@Injectable()
export class RestockService {
  private readonly logger = new Logger(RestockService.name);

  constructor(private readonly prisma: PrismaService) {}

  /**
   * Bahan aktif outlet dan pemakaian resepnya pada 28 hari lokal yang sudah
   * lengkap. Hari berjalan belum mencerminkan pemakaian sehari penuh sehingga
   * rata-rata harian jadi terlalu rendah.
   */
  private async loadUsage(
    outletId: string,
    now: Date,
  ): Promise<UsageWindow> {
    const [items, consumedById] = await Promise.all([
      this.loadItems(outletId),
      this.loadConsumedById(outletId, now),
    ]);
    return { items, consumedById };
  }

  private loadItems(outletId: string) {
    return this.prisma.inventoryItem.findMany({
      where: { outletId, isActive: true },
      select: {
        id: true,
        code: true,
        name: true,
        baseUnit: true,
        isActive: true,
        onHand: true,
        reservedQuantity: true,
        reorderLevel: true,
        averageUnitCost: true,
      },
    });
  }

  /** Total pemakaian resep per bahan pada 28 hari lokal terakhir yang utuh. */
  private async loadConsumedById(
    outletId: string,
    now: Date,
  ): Promise<Map<string, number>> {
    const outlet = await this.prisma.outlet.findUnique({
      where: { id: outletId },
      select: { timezone: true },
    });
    const timeZone = resolveTimeZone(outlet?.timezone);
    const today = localIsoDay(now, timeZone);
    const windowStart = zonedDayStart(
      addIsoDays(today, -RESTOCK_DEMAND_WINDOW_DAYS),
      timeZone,
    );
    const windowEnd = zonedDayStart(today, timeZone);
    const consumption = await this.prisma.stockMovement.groupBy({
      by: ['inventoryItemId'],
      where: {
        outletId,
        kind: 'SALE_CONSUMPTION',
        createdAt: { gte: windowStart, lt: windowEnd },
      },
      _sum: { quantityDelta: true },
    });
    return new Map(
      consumption.map((row) => [
        row.inventoryItemId,
        -Number(row._sum.quantityDelta ?? 0),
      ]),
    );
  }

  async getSuggestions(
    outletId: string,
    now: Date = new Date(),
  ): Promise<RestockSuggestionsResponse> {
    const { items, consumedById } = await this.loadUsage(outletId, now);

    const suggestions = buildRestockSuggestions(
      items.map((item) => ({
        inventoryItemId: item.id,
        code: item.code,
        name: item.name,
        baseUnit: item.baseUnit,
        isActive: item.isActive,
        onHand: Number(item.onHand),
        reservedQuantity: Number(item.reservedQuantity),
        reorderLevel: Number(item.reorderLevel),
        averageUnitCost: Number(item.averageUnitCost),
        consumedInWindow: consumedById.get(item.id) ?? 0,
      })),
    );

    return {
      generatedAt: now.toISOString(),
      demandWindowDays: RESTOCK_DEMAND_WINDOW_DAYS,
      leadTimeDays: RESTOCK_LEAD_TIME_DAYS,
      targetCoverDays: RESTOCK_TARGET_COVER_DAYS,
      advisory:
        'Saran berbasis aturan dari stok dan pemakaian resep terkini. Tidak membuat purchase order atau mengubah stok.',
      suggestions,
    };
  }

  /**
   * Ringkasan pemakaian untuk semua bahan aktif, tanpa aturan restock. Dipakai
   * daftar forecast supaya pemilik bisa melihat semua bahan sekaligus tanpa
   * memanggil layanan prediksi untuk tiap bahan.
   */
  async getItemUsage(
    outletId: string,
    now: Date = new Date(),
  ): Promise<ItemUsageResponse> {
    const items = await this.loadItems(outletId);
    let consumedById = new Map<string, number>();
    let usageAvailable = true;
    try {
      consumedById = await this.loadConsumedById(outletId, now);
    } catch (error) {
      // Daftar bahan tetap berguna tanpa angka pemakaian; UI harus bisa
      // membedakan "belum ada pemakaian" dari "angka gagal dimuat".
      this.logger.warn(`Agregat pemakaian gagal dimuat: ${String(error)}`);
      usageAvailable = false;
    }

    const usage = items.map((item) => {
      const available = Math.max(
        0,
        Number(item.onHand) - Number(item.reservedQuantity),
      );
      const averageDailyUsage =
        Math.max(0, consumedById.get(item.id) ?? 0) / RESTOCK_DEMAND_WINDOW_DAYS;
      return {
        inventoryItemId: item.id,
        code: item.code,
        name: item.name,
        baseUnit: item.baseUnit,
        availableQuantity: round3(available),
        averageDailyUsage: round3(averageDailyUsage),
        coverDays:
          averageDailyUsage > 0
            ? round2(available / averageDailyUsage)
            : null,
      };
    });

    return {
      generatedAt: now.toISOString(),
      demandWindowDays: RESTOCK_DEMAND_WINDOW_DAYS,
      usageAvailable,
      items: usage.sort((a, b) => a.name.localeCompare(b.name)),
    };
  }
}
