import {
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { Prisma } from '../generated/prisma/client.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { CreateBrewRatingDto, CreateBrewSampleDto } from './brew.dto.js';

const DEFAULT_LIMIT = 50;
const MAX_LIMIT = 200;

function labelForMedian(median: number | null) {
  if (median == null) return null;
  if (median <= 2) return 'SOFT';
  if (median <= 3) return 'MEDIUM';
  return 'STRONG';
}

function medianOf(scores: number[]) {
  if (scores.length === 0) return null;
  const sorted = [...scores].sort((left, right) => left - right);
  const middle = Math.floor(sorted.length / 2);
  if (sorted.length % 2 === 1) return sorted[middle]!;
  return (sorted[middle - 1]! + sorted[middle]!) / 2;
}

@Injectable()
export class BrewService {
  constructor(private readonly prisma: PrismaService) {}

  async listSamples(outletId: string, limit?: number) {
    const take = Math.min(
      Math.max(Number(limit) || DEFAULT_LIMIT, 1),
      MAX_LIMIT,
    );
    const samples = await this.prisma.brewSample.findMany({
      where: { outletId },
      include: this.sampleInclude,
      orderBy: [{ brewedAt: 'desc' }],
      take,
    });
    return samples.map((sample) => this.toSummary(sample));
  }

  async createSample(
    outletId: string,
    actorUserId: string,
    input: CreateBrewSampleDto,
  ) {
    const [menu, bean] = await Promise.all([
      this.prisma.menuItem.findFirst({
        where: { id: input.menuItemId, outletId },
        select: { id: true },
      }),
      this.prisma.inventoryItem.findFirst({
        where: { id: input.beanItemId, outletId },
        select: { id: true, beanSpecies: true, roastLevel: true },
      }),
    ]);
    if (!menu) throw new NotFoundException('Menu item not found');
    if (!bean) throw new NotFoundException('Bean item not found');

    const dose = new Prisma.Decimal(input.doseGram);
    const ratio = new Prisma.Decimal(input.yieldMl)
      .div(dose)
      .toDecimalPlaces(3, Prisma.Decimal.ROUND_HALF_UP);
    const shotCount = Math.max(1, Math.round(input.doseGram / 18));

    const created = await this.prisma.brewSample.create({
      data: {
        outletId,
        menuItemId: input.menuItemId,
        beanItemId: input.beanItemId,
        beanSpecies: bean.beanSpecies,
        roastLevel: bean.roastLevel,
        doseGram: dose,
        yieldMl: new Prisma.Decimal(input.yieldMl),
        ratio,
        shotCount,
        servingMl: input.servingMl,
        grindSetting: input.grindSetting?.trim() || null,
        brewSeconds:
          input.brewSeconds == null
            ? null
            : new Prisma.Decimal(input.brewSeconds),
        modifierCodes: input.modifierCodes ?? [],
        tdsPercent:
          input.tdsPercent == null
            ? null
            : new Prisma.Decimal(input.tdsPercent),
        sessionId: input.sessionId?.trim() || null,
        notes: input.notes?.trim() || null,
        brewedAt: input.brewedAt ? new Date(input.brewedAt) : new Date(),
        createdById: actorUserId,
      },
      include: this.sampleInclude,
    });
    return this.toSummary(created);
  }

  async saveRating(
    outletId: string,
    panelistId: string,
    sampleId: string,
    input: CreateBrewRatingDto,
  ) {
    const sample = await this.prisma.brewSample.findFirst({
      where: { id: sampleId, outletId },
      select: { id: true },
    });
    if (!sample) throw new NotFoundException('Brew sample not found');

    await this.prisma.brewRating.upsert({
      where: {
        brewSampleId_panelistId: {
          brewSampleId: sampleId,
          panelistId,
        },
      },
      create: {
        outletId,
        brewSampleId: sampleId,
        panelistId,
        score: input.score,
        notes: input.notes?.trim() || null,
      },
      update: {
        score: input.score,
        notes: input.notes?.trim() || null,
      },
    });

    const updated = await this.prisma.brewSample.findFirst({
      where: { id: sampleId, outletId },
      include: this.sampleInclude,
    });
    if (!updated) throw new NotFoundException('Brew sample not found');
    return this.toSummary(updated);
  }

  private get sampleInclude() {
    return {
      menuItem: { select: { id: true, name: true } },
      beanItem: {
        select: { id: true, name: true, beanSpecies: true, roastLevel: true },
      },
      createdBy: { select: { id: true, name: true } },
      ratings: {
        select: { panelistId: true, score: true, notes: true, updatedAt: true },
        orderBy: { createdAt: 'asc' },
      },
    } satisfies Prisma.BrewSampleInclude;
  }

  private toSummary(
    sample: Prisma.BrewSampleGetPayload<{
      include: {
        menuItem: { select: { id: true; name: true } };
        beanItem: {
          select: {
            id: true;
            name: true;
            beanSpecies: true;
            roastLevel: true;
          };
        };
        createdBy: { select: { id: true; name: true } };
        ratings: {
          select: {
            panelistId: true;
            score: true;
            notes: true;
            updatedAt: true;
          };
        };
      };
    }>,
  ) {
    const scores = sample.ratings.map((rating) => rating.score);
    const median = medianOf(scores);
    return {
      id: sample.id,
      brewedAt: sample.brewedAt,
      sessionId: sample.sessionId,
      menu: sample.menuItem,
      bean: {
        id: sample.beanItem.id,
        name: sample.beanItem.name,
        species: sample.beanSpecies ?? sample.beanItem.beanSpecies,
        roastLevel: sample.roastLevel ?? sample.beanItem.roastLevel,
      },
      doseGram: Number(sample.doseGram),
      yieldMl: Number(sample.yieldMl),
      ratio: Number(sample.ratio),
      shotCount: sample.shotCount,
      servingMl: sample.servingMl,
      grindSetting: sample.grindSetting,
      brewSeconds:
        sample.brewSeconds == null ? null : Number(sample.brewSeconds),
      modifierCodes: sample.modifierCodes,
      tdsPercent: sample.tdsPercent == null ? null : Number(sample.tdsPercent),
      notes: sample.notes,
      createdBy: sample.createdBy,
      ratings: sample.ratings.map((rating) => ({
        panelistId: rating.panelistId,
        score: rating.score,
        notes: rating.notes,
        updatedAt: rating.updatedAt,
      })),
      ratingCount: scores.length,
      medianScore: median,
      label: labelForMedian(median),
    };
  }
}
