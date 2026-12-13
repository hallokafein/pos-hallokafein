import {
  ConflictException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { mkdir, readFile, unlink, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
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
const VOID_EVENTS = ['VOID'] as const;
const PHOTO_MIMES = ['image/jpeg', 'image/png', 'image/webp'] as const;

/// Foto baru ditulis ke folder ini, bukan ke database. Di kontainer, arahkan
/// RND_PHOTO_DIR ke volume agar foto tidak hilang saat image dibangun ulang.
const photoDir = () =>
  process.env.RND_PHOTO_DIR ?? join(process.cwd(), 'rnd-photos');

/// Foto tidak ikut diambil saat daftar dimuat; penanda ada foto memakai mime.
const trialSelect = {
  id: true,
  doseGram: true,
  waterMl: true,
  brewTempC: true,
  brewSeconds: true,
  grindSetting: true,
  servingMl: true,
  ratio: true,
  score: true,
  aroma: true,
  acidity: true,
  body: true,
  sweetness: true,
  aftertaste: true,
  taster: true,
  nextStep: true,
  costIdr: true,
  stockIssue: true,
  photoMime: true,
  notes: true,
  brewedAt: true,
} satisfies Prisma.MenuDevelopmentTrialSelect;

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
  trials: { orderBy: { brewedAt: 'desc' }, select: trialSelect },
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
    const approved = rows.filter(
      (row) => row.status === 'APPROVED' && row.menuItemId && row.approvedAt,
    );
    if (approved.length === 0) {
      return rows.map((row) => this.withSold(this.toClient(row), null));
    }
    // Satu hitungan untuk semua menu yang lolos, bukan satu query per menu.
    const sold = await this.soldByMenu(
      outletId,
      approved.map((row) => ({
        menuItemId: row.menuItemId as string,
        approvedAt: row.approvedAt as Date,
      })),
    );
    return rows.map((row) => {
      const client = this.toClient(row);
      if (row.status !== 'APPROVED' || !row.menuItemId) {
        return this.withSold(client, null);
      }
      return this.withSold(client, sold.get(row.menuItemId) ?? null);
    });
  }

  /// Terjual = baris pesanan setelah menu lolos, dikurangi porsi yang di-refund.
  /// Pesanan yang di-void tidak dihitung sama sekali.
  private async soldByMenu(
    outletId: string,
    approved: Array<{ menuItemId: string; approvedAt: Date }>,
  ) {
    const sold = new Map<string, { quantity: number; total: number }>();
    if (approved.length === 0) return sold;
    const window = approved.map((row) => ({
      menuItemId: row.menuItemId,
      order: { createdAt: { gte: row.approvedAt } },
    }));
    const totals = await this.prisma.orderLine.groupBy({
      by: ['menuItemId'],
      where: {
        outletId,
        OR: window,
        order: {
          financialEvents: { none: { type: { in: [...VOID_EVENTS] } } },
        },
      },
      _sum: { quantity: true, total: true },
    });
    for (const row of totals) {
      if (!row.menuItemId) continue;
      sold.set(row.menuItemId, {
        quantity: row._sum.quantity ?? 0,
        total: row._sum.total ?? 0,
      });
    }

    // Refund sebagian mengurangi takaran dan uang sebesar porsi yang kembali.
    const refunds = await this.prisma.orderFinancialEvent.findMany({
      where: {
        outletId,
        type: 'REFUND',
        order: {
          lines: { some: { menuItemId: { in: [...sold.keys()] } } },
        },
      },
      select: { allocations: true },
    });
    const refundedQuantity = new Map<string, number>();
    const refundedAmount = new Map<string, number>();
    for (const event of refunds) {
      if (!Array.isArray(event.allocations)) continue;
      for (const raw of event.allocations) {
        if (!raw || typeof raw !== 'object' || Array.isArray(raw)) continue;
        const row = raw as Prisma.JsonObject;
        if (typeof row.orderLineId !== 'string') continue;
        if (typeof row.quantity === 'number') {
          refundedQuantity.set(
            row.orderLineId,
            (refundedQuantity.get(row.orderLineId) ?? 0) + row.quantity,
          );
        }
        if (typeof row.amount === 'number') {
          refundedAmount.set(
            row.orderLineId,
            (refundedAmount.get(row.orderLineId) ?? 0) + row.amount,
          );
        }
      }
    }
    if (refundedAmount.size === 0) return sold;
    const lines = await this.prisma.orderLine.findMany({
      where: {
        outletId,
        id: { in: [...refundedAmount.keys()] },
        OR: window,
        order: {
          financialEvents: { none: { type: { in: [...VOID_EVENTS] } } },
        },
      },
      select: { id: true, menuItemId: true },
    });
    for (const line of lines) {
      if (!line.menuItemId) continue;
      const current = sold.get(line.menuItemId) ?? { quantity: 0, total: 0 };
      current.quantity -= refundedQuantity.get(line.id) ?? 0;
      current.total -= refundedAmount.get(line.id) ?? 0;
      sold.set(line.menuItemId, current);
    }
    return sold;
  }

  private withSold(
    client: ReturnType<DevelopmentService['toClient']>,
    sum: { quantity: number | null; total: number | null } | null,
  ) {
    return {
      ...client,
      soldQuantity: sum?.quantity ?? null,
      soldRevenue: sum?.total ?? null,
    };
  }

  /// Menu yang sudah lolos dilengkapi angka penjualan sejak tanggal persetujuan.
  private async withSales(outletId: string, row: DevelopmentRow) {
    const client = this.toClient(row);
    if (row.status !== 'APPROVED' || !row.menuItemId || !row.approvedAt) {
      return this.withSold(client, null);
    }
    const sold = await this.soldByMenu(outletId, [
      { menuItemId: row.menuItemId, approvedAt: row.approvedAt },
    ]);
    return this.withSold(client, sold.get(row.menuItemId) ?? null);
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
        cupSize: input.cupSize ?? 'REGULAR',
        targetMarginPercent: input.targetMarginPercent ?? 60,
        notes: input.notes?.trim() || null,
        createdById: actorUserId,
        lines: { create: lines },
      },
      include: this.include,
    });
    return this.toClient(created);
  }

  async update(outletId: string, id: string, input: UpdateMenuDevelopmentDto) {
    const current = await this.prisma.menuDevelopment.findFirst({
      where: { id, outletId },
      select: {
        id: true,
        status: true,
        lines: { select: { inventoryItemId: true, quantity: true } },
      },
    });
    if (!current) throw new NotFoundException('Draf menu tidak ditemukan');
    if (current.status === 'APPROVED' || current.status === 'REJECTED') {
      throw new ConflictException(
        'Draf yang sudah diputuskan tidak bisa diubah',
      );
    }

    const lines = input.lines ? this.normalizeLines(input.lines) : null;
    if (lines) await this.assertIngredients(outletId, lines);
    // Takaran yang sama tidak menaikkan nomor versi resep.
    const linesChanged = lines != null && !this.linesEqual(current.lines, lines);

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
          ...(input.cupSize !== undefined ? { cupSize: input.cupSize } : {}),
          ...(linesChanged ? { revision: { increment: 1 } } : {}),
          ...(input.targetMarginPercent !== undefined
            ? { targetMarginPercent: input.targetMarginPercent }
            : {}),
          ...(input.notes !== undefined
            ? { notes: input.notes.trim() || null }
            : {}),
        },
      });
      if (linesChanged) {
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
      select: { id: true, name: true, status: true },
    });
    if (!development) throw new NotFoundException('Draf menu tidak ditemukan');
    if (
      development.status === 'APPROVED' ||
      development.status === 'REJECTED'
    ) {
      throw new ConflictException(
        'Draf yang sudah diputuskan tidak bisa diuji lagi',
      );
    }

    const dose =
      input.doseGram == null ? null : new Prisma.Decimal(input.doseGram);
    const water =
      input.waterMl == null ? null : new Prisma.Decimal(input.waterMl);
    const lines = await this.prisma.menuDevelopmentLine.findMany({
      where: { outletId, developmentId: id },
      include: {
        inventoryItem: {
          select: { id: true, name: true, averageUnitCost: true },
        },
      },
    });
    const costIdr = Math.round(
      lines.reduce(
        (total, line) =>
          total + Number(line.quantity) * Number(line.inventoryItem.averageUnitCost),
        0,
      ),
    );
    const trial = await this.prisma.menuDevelopmentTrial.create({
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
        aroma: input.aroma ?? null,
        acidity: input.acidity ?? null,
        body: input.body ?? null,
        sweetness: input.sweetness ?? null,
        aftertaste: input.aftertaste ?? null,
        taster: input.taster?.trim() || null,
        nextStep: input.nextStep?.trim() || null,
        costIdr,
        notes: input.notes?.trim() || null,
        createdById: actorUserId,
      },
    });
    // Bahan yang dipakai saat uji ikut mengurangi stok. Kalau stok tidak cukup,
    // uji tetap tersimpan supaya catatan rasa tidak hilang, tetapi alasannya
    // dicatat agar biaya uji tidak terlihat sudah masuk ke stok.
    const stockIssues: string[] = [];
    for (const line of lines) {
      await this.inventory
        .adjustStock(outletId, actorUserId, line.inventoryItem.id, {
          quantityDelta: -Number(line.quantity),
          reason: `Uji RnD ${development.name}`.trim(),
          idempotencyKey: `rnd-trial:${trial.id}:${line.inventoryItem.id}`,
        })
        .catch((error: unknown) => {
          stockIssues.push(
            `${line.inventoryItem.name}: ${this.stockIssueReason(error)}`,
          );
        });
    }
    if (stockIssues.length) {
      await this.prisma.menuDevelopmentTrial.update({
        where: { id: trial.id },
        data: { stockIssue: stockIssues.join('; ') },
      });
    }
    return { ...(await this.get(outletId, id)), trialId: trial.id };
  }

  private linesEqual(
    current: { inventoryItemId: string; quantity: Prisma.Decimal }[],
    next: { inventoryItemId: string; quantity: Prisma.Decimal }[],
  ) {
    if (current.length !== next.length) return false;
    const byItem = new Map(
      current.map((line) => [line.inventoryItemId, Number(line.quantity)]),
    );
    return next.every(
      (line) => byItem.get(line.inventoryItemId) === Number(line.quantity),
    );
  }

  /// Alasan singkat berbahasa Indonesia untuk baris uji yang stoknya gagal
  /// dipotong. Pesan asli layanan stok berbahasa Inggris.
  private stockIssueReason(error: unknown): string {
    const detail = error instanceof Error ? error.message : '';
    if (/below 0|insufficient|stok .*tidak|tidak cukup/i.test(detail)) {
      return 'stok bahan tidak cukup';
    }
    return 'stok tidak bisa dipotong';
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
      where: {
        id,
        outletId,
        menuItemId: null,
        status: { in: [...OPEN_STATUSES] },
      },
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
    // Bahan dari uji yang sudah dicatat tetap dianggap terpakai; stok tidak
    // dikembalikan saat draf dihapus.
    const trials = await this.prisma.menuDevelopmentTrial.findMany({
      where: { developmentId: id, outletId, photoKey: { not: null } },
      select: { photoKey: true },
    });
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
    // Berkas foto ikut dihapus supaya folder tidak menumpuk berkas yatim.
    await Promise.all(
      trials.map((trial) =>
        trial.photoKey
          ? unlink(join(photoDir(), trial.photoKey)).catch(() => undefined)
          : null,
      ),
    );
    return { deleted: true };
  }

  private async get(outletId: string, id: string) {
    const row = await this.prisma.menuDevelopment.findFirst({
      where: { id, outletId },
      include: this.include,
    });
    if (!row) throw new NotFoundException('Draf menu tidak ditemukan');
    return this.withSales(outletId, row);
  }

  async saveTrialPhoto(
    outletId: string,
    trialId: string,
    file: { buffer: Buffer; mimetype: string },
  ) {
    if (!(PHOTO_MIMES as readonly string[]).includes(file.mimetype)) {
      throw new ConflictException('Foto harus berformat JPEG, PNG, atau WebP');
    }
    const trial = await this.prisma.menuDevelopmentTrial.findFirst({
      where: { id: trialId, outletId },
      select: { id: true },
    });
    if (!trial) throw new NotFoundException('Uji coba tidak ditemukan');
    // Kunci disimpan dengan pemisah "/" supaya sama di Windows dan Linux.
    const key = `${outletId}/${trialId}.bin`;
    const fullPath = join(photoDir(), outletId, `${trialId}.bin`);
    await mkdir(dirname(fullPath), { recursive: true });
    await writeFile(fullPath, file.buffer);
    await this.prisma.menuDevelopmentTrial.update({
      where: { id: trialId },
      data: { photoKey: key, photoMime: file.mimetype, photo: null },
    });
    return { saved: true };
  }

  async readTrialPhoto(outletId: string, trialId: string) {
    const trial = await this.prisma.menuDevelopmentTrial.findFirst({
      where: { id: trialId, outletId },
      select: { photo: true, photoKey: true, photoMime: true },
    });
    const mime = trial?.photoMime ?? 'image/jpeg';
    if (trial?.photoKey) {
      // Foto lama yang belum dipindah masih ada di kolom photo.
      const data = await readFile(join(photoDir(), trial.photoKey)).catch(
        () => null,
      );
      if (data) return { data, mime };
    }
    if (!trial?.photo) throw new NotFoundException('Foto tidak ditemukan');
    return { data: trial.photo, mime };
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
      aroma: trial.aroma,
      acidity: trial.acidity,
      body: trial.body,
      sweetness: trial.sweetness,
      aftertaste: trial.aftertaste,
      taster: trial.taster,
      nextStep: trial.nextStep,
      costIdr: trial.costIdr,
      stockIssue: trial.stockIssue,
      hasPhoto: Boolean(trial.photoMime),
      notes: trial.notes,
      brewedAt: trial.brewedAt.toISOString(),
    }));

    return {
      id: row.id,
      name: row.name,
      category: row.category,
      description: row.description,
      cupSize: row.cupSize,
      revision: row.revision,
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
      trials,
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
