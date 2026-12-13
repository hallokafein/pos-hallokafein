import {
  ConflictException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { Prisma } from '../generated/prisma/client.js';
import { InventoryService } from '../inventory/inventory.service.js';
import { PrismaService } from '../prisma/prisma.service.js';
import {
  CreateDevelopmentTrialDto,
  CreateMenuDevelopmentDto,
  DevelopmentLineDto,
  UpdateMenuDevelopmentDto,
} from './development.dto.js';

const OPEN_STATUSES = ['DRAFT', 'TESTING'] as const;

const developmentInclude = {
  lines: {
    include: {
      inventoryItem: {
        select: {
          id: true,
          name: true,
          baseUnit: true,
          averageUnitCost: true,
        },
      },
    },
    orderBy: { createdAt: 'asc' },
  },
  menuItem: { select: { id: true, name: true, code: true, price: true } },
  trials: { orderBy: { brewedAt: 'desc' } },
} satisfies Prisma.MenuDevelopmentInclude;

type DevelopmentRow = Prisma.MenuDevelopmentGetPayload<{
  include: typeof developmentInclude;
}>;

@Injectable()
export class DevelopmentService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly inventory: InventoryService,
  ) {}

  private readonly include = developmentInclude;

  async list(outletId: string) {
    const rows = await this.prisma.menuDevelopment.findMany({
      where: { outletId },
      include: this.include,
      orderBy: [{ updatedAt: 'desc' }],
    });
    return rows.map((row) => this.toClient(row));
  }

  async create(
    outletId: string,
    actorUserId: string,
    input: CreateMenuDevelopmentDto,
  ) {
    const lines = this.normalizeLines(input.lines);
    await this.assertIngredients(outletId, lines);
    const created = await this.prisma.menuDevelopment.create({
      data: {
        outletId,
        name: input.name.trim(),
        category: input.category?.trim() || 'Menu',
        description: input.description?.trim() ?? '',
        targetMarginPercent: input.targetMarginPercent ?? 60,
        notes: input.notes?.trim() || null,
        createdById: actorUserId,
        lines: { create: lines },
      },
      include: this.include,
    });
    return this.toClient(created);
  }

  async update(
    outletId: string,
    id: string,
    input: UpdateMenuDevelopmentDto,
  ) {
    const current = await this.prisma.menuDevelopment.findFirst({
      where: { id, outletId },
      select: { id: true, status: true },
    });
    if (!current) throw new NotFoundException('Draf menu tidak ditemukan');
    if (current.status === 'APPROVED' || current.status === 'REJECTED') {
      throw new ConflictException(
        'Draf yang sudah diputuskan tidak bisa diubah',
      );
    }

    const lines = input.lines ? this.normalizeLines(input.lines) : null;
    if (lines) await this.assertIngredients(outletId, lines);

    await this.prisma.$transaction(async (tx) => {
      await tx.menuDevelopment.update({
        where: { id },
        data: {
          ...(input.name !== undefined ? { name: input.name.trim() } : {}),
          ...(input.category !== undefined
            ? { category: input.category.trim() || 'Menu' }
            : {}),
          ...(input.description !== undefined
            ? { description: input.description.trim() }
            : {}),
          ...(input.targetMarginPercent !== undefined
            ? { targetMarginPercent: input.targetMarginPercent }
            : {}),
          ...(input.notes !== undefined
            ? { notes: input.notes.trim() || null }
            : {}),
        },
      });
      if (lines) {
        await tx.menuDevelopmentLine.deleteMany({
          where: { outletId, developmentId: id },
        });
        await tx.menuDevelopmentLine.createMany({
          data: lines.map((line) => ({ ...line, outletId, developmentId: id })),
        });
      }
    });

    return this.get(outletId, id);
  }

  async addTrial(
    outletId: string,
    actorUserId: string,
    id: string,
    input: CreateDevelopmentTrialDto,
  ) {
    const development = await this.prisma.menuDevelopment.findFirst({
      where: { id, outletId },
      select: { id: true, status: true },
    });
    if (!development) throw new NotFoundException('Draf menu tidak ditemukan');
    if (development.status === 'APPROVED' || development.status === 'REJECTED') {
      throw new ConflictException(
        'Draf yang sudah diputuskan tidak bisa diuji lagi',
      );
    }

    const dose =
      input.doseGram == null ? null : new Prisma.Decimal(input.doseGram);
    const water =
      input.waterMl == null ? null : new Prisma.Decimal(input.waterMl);
    await this.prisma.menuDevelopmentTrial.create({
      data: {
        outletId,
        developmentId: id,
        doseGram: dose,
        waterMl: water,
        ratio:
          dose && water
            ? water.div(dose).toDecimalPlaces(3, Prisma.Decimal.ROUND_HALF_UP)
            : null,
        brewTempC:
          input.brewTempC == null ? null : new Prisma.Decimal(input.brewTempC),
        brewSeconds: input.brewSeconds ?? null,
        grindSetting: input.grindSetting?.trim() || null,
        servingMl: input.servingMl ?? null,
        score: input.score,
        notes: input.notes?.trim() || null,
        createdById: actorUserId,
      },
    });
    return this.get(outletId, id);
  }

  async submit(outletId: string, id: string) {
    const result = await this.prisma.menuDevelopment.updateMany({
      where: { id, outletId, status: 'DRAFT' },
      data: { status: 'TESTING' },
    });
    if (result.count === 0) {
      throw new ConflictException(
        'Hanya draf berstatus DRAFT yang bisa diajukan untuk diuji',
      );
    }
    return this.get(outletId, id);
  }

  async approve(outletId: string, actorUserId: string, id: string) {
    const development = await this.prisma.menuDevelopment.findFirst({
      where: { id, outletId },
      include: { lines: true, trials: { select: { id: true } } },
    });
    if (!development) throw new NotFoundException('Draf menu tidak ditemukan');
    if (development.status === 'APPROVED' || development.menuItemId) {
      throw new ConflictException('Draf ini sudah menjadi menu');
    }
    if (development.status === 'REJECTED') {
      throw new ConflictException('Draf yang ditolak tidak bisa disetujui');
    }
    if (development.lines.length === 0) {
      throw new ConflictException('Draf menu belum punya bahan');
    }
    if (development.trials.length === 0) {
      throw new ConflictException(
        'Catat minimal satu uji coba sebelum menyetujui menu',
      );
    }

    // Kunci draf dulu, supaya dua permintaan setuju tidak membuat dua menu.
    const claim = await this.prisma.menuDevelopment.updateMany({
      where: { id, outletId, menuItemId: null, status: { in: [...OPEN_STATUSES] } },
      data: {
        status: 'APPROVED',
        approvedById: actorUserId,
        approvedAt: new Date(),
        decisionNote: null,
      },
    });
    if (claim.count === 0) {
      throw new ConflictException('Draf ini sudah diputuskan');
    }

    // Menu dan resep dibuat oleh alur resep yang sudah ada, supaya harga,
    // riwayat harga, dan versi resep mengikuti aturan yang sama.
    let recipeId: string | null = null;
    try {
      const recipe = await this.inventory.createRecipe(
        outletId,
        {
          name: development.name,
          category: development.category,
          createMenu: true,
          targetMarginPercent: development.targetMarginPercent,
          lines: development.lines.map((line) => ({
            inventoryItemId: line.inventoryItemId,
            quantity: Number(line.quantity),
          })),
        },
        'OWNER',
      );
      recipeId = recipe.id;
      if (!recipe.menuItemId) {
        throw new ConflictException('Menu baru tidak terbentuk dari resep');
      }
      const description = development.description.trim();
      if (description) {
        await this.prisma.menuItem.update({
          where: { id: recipe.menuItemId },
          data: { description },
        });
      }
      const updated = await this.prisma.menuDevelopment.update({
        where: { id },
        data: { menuItemId: recipe.menuItemId },
        include: this.include,
      });
      return this.toClient(updated);
    } catch (error) {
      // Batalkan semua jejak: menu yang telanjur dibuat dan penguncian draf.
      if (recipeId) {
        await this.inventory.deleteRecipe(outletId, recipeId).catch(() => {});
      }
      await this.prisma.menuDevelopment
        .updateMany({
          where: { id, menuItemId: null },
          data: {
            status: development.status,
            approvedById: null,
            approvedAt: null,
          },
        })
        .catch(() => {});
      throw error;
    }
  }

  async reject(
    outletId: string,
    actorUserId: string,
    id: string,
    reason: string,
  ) {
    const result = await this.prisma.menuDevelopment.updateMany({
      where: { id, outletId, status: { in: [...OPEN_STATUSES] } },
      data: {
        status: 'REJECTED',
        decisionNote: reason.trim(),
        approvedById: actorUserId,
        approvedAt: new Date(),
      },
    });
    if (result.count === 0) {
      throw new ConflictException('Draf ini sudah diputuskan');
    }
    return this.get(outletId, id);
  }

  async remove(outletId: string, id: string) {
    const result = await this.prisma.menuDevelopment.deleteMany({
      where: {
        id,
        outletId,
        status: { in: ['DRAFT', 'REJECTED'] },
        menuItemId: null,
      },
    });
    if (result.count === 0) {
      throw new ConflictException(
        'Hanya draf baru atau draf yang ditolak bisa dihapus',
      );
    }
    return { deleted: true };
  }

  private async get(outletId: string, id: string) {
    const row = await this.prisma.menuDevelopment.findFirst({
      where: { id, outletId },
      include: this.include,
    });
    if (!row) throw new NotFoundException('Draf menu tidak ditemukan');
    return this.toClient(row);
  }

  private normalizeLines(lines: DevelopmentLineDto[]) {
    const ids = lines.map((line) => line.inventoryItemId);
    if (new Set(ids).size !== ids.length) {
      throw new ConflictException('Bahan yang sama dipakai lebih dari sekali');
    }
    return lines.map((line) => ({
      inventoryItemId: line.inventoryItemId,
      quantity: new Prisma.Decimal(line.quantity),
    }));
  }

  private async assertIngredients(
    outletId: string,
    lines: { inventoryItemId: string }[],
  ) {
    const ids = lines.map((line) => line.inventoryItemId);
    const items = await this.prisma.inventoryItem.findMany({
      where: { outletId, id: { in: ids }, isActive: true },
      select: { id: true },
    });
    if (items.length !== ids.length) {
      throw new ConflictException(
        'Ada bahan yang tidak ditemukan atau sudah nonaktif',
      );
    }
  }

  private toClient(row: DevelopmentRow) {
    const lines = row.lines.map((line) => ({
      id: line.id,
      inventoryItemId: line.inventoryItemId,
      ingredientName: line.inventoryItem.name,
      baseUnit: line.inventoryItem.baseUnit,
      quantity: Number(line.quantity),
      unitCost: Number(line.inventoryItem.averageUnitCost),
    }));
    const hpp = Math.round(
      lines.reduce((total, line) => total + line.quantity * line.unitCost, 0),
    );
    const margin = row.targetMarginPercent;
    const suggestedPrice =
      margin >= 100 || hpp <= 0 ? 0 : Math.round((hpp * 100) / (100 - margin));

        const trials = row.trials.map((trial) => ({
      id: trial.id,
      doseGram: trial.doseGram == null ? null : Number(trial.doseGram),
      waterMl: trial.waterMl == null ? null : Number(trial.waterMl),
      brewTempC: trial.brewTempC == null ? null : Number(trial.brewTempC),
      brewSeconds: trial.brewSeconds,
      grindSetting: trial.grindSetting,
      servingMl: trial.servingMl,
      ratio: trial.ratio == null ? null : Number(trial.ratio),
      score: trial.score,
      notes: trial.notes,
      brewedAt: trial.brewedAt.toISOString(),
    }));


    return {
      id: row.id,
      name: row.name,
      category: row.category,
      description: row.description,
      targetMarginPercent: margin,
      status: row.status,
      notes: row.notes,
      decisionNote: row.decisionNote,
      menuItemId: row.menuItemId,
      menuName: row.menuItem?.name ?? null,
      menuCode: row.menuItem?.code ?? null,
      menuPrice: row.menuItem ? Number(row.menuItem.price) : null,
      approvedAt: row.approvedAt?.toISOString() ?? null,
      hpp,
      suggestedPrice,
      lines,
      trialCount: trials.length,
      averageScore: trials.length
        ? Math.round(
            (trials.reduce((total, trial) => total + trial.score, 0) /
              trials.length) *
              10,
          ) / 10
        : null,
      latestTrial: trials[0] ?? null,
    };
  }
}
