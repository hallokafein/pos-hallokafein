import { Injectable } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service.js';
import {
  buildRestockSuggestions,
  RESTOCK_DEMAND_WINDOW_DAYS,
  RESTOCK_LEAD_TIME_DAYS,
  RESTOCK_TARGET_COVER_DAYS,
  type RestockSuggestion,
} from './restock-rules.js';

const DAY_MS = 24 * 60 * 60 * 1000;

export type RestockSuggestionsResponse = {
  generatedAt: string;
  demandWindowDays: number;
  leadTimeDays: number;
  targetCoverDays: number;
  advisory: string;
  suggestions: RestockSuggestion[];
};

@Injectable()
export class RestockService {
  constructor(private readonly prisma: PrismaService) {}

  async getSuggestions(
    outletId: string,
    now: Date = new Date(),
  ): Promise<RestockSuggestionsResponse> {
    const since = new Date(now.getTime() - RESTOCK_DEMAND_WINDOW_DAYS * DAY_MS);

    const [items, consumption] = await Promise.all([
      this.prisma.inventoryItem.findMany({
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
      }),
      this.prisma.stockMovement.groupBy({
        by: ['inventoryItemId'],
        where: {
          outletId,
          kind: 'SALE_CONSUMPTION',
          createdAt: { gte: since },
        },
        _sum: { quantityDelta: true },
      }),
    ]);

    const consumedById = new Map(
      consumption.map((row) => [
        row.inventoryItemId,
        -Number(row._sum.quantityDelta ?? 0),
      ]),
    );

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
}
