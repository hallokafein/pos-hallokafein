import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { jest } from '@jest/globals';
import { ConflictException, NotFoundException } from '@nestjs/common';
import { DevelopmentService } from './development.service.js';

type AnyFn = (...args: never[]) => Promise<unknown>;

function ingredient(id: string, name: string, cost: number, unit = 'GRAM') {
  return {
    id,
    outletId: 'outlet-1',
    name,
    baseUnit: unit,
    averageUnitCost: { toString: () => cost.toFixed(2), valueOf: () => cost },
    isActive: true,
  };
}

function draftRow(overrides: Record<string, unknown> = {}) {
  return {
    id: 'draft-1',
    outletId: 'outlet-1',
    name: 'Es kopi kelapa',
    category: 'Kopi',
    description: '',
    cupSize: 'REGULAR',
    targetMarginPercent: 60,
    status: 'DRAFT',
    notes: null,
    decisionNote: null,
    menuItemId: null,
    approvedAt: null,
    createdAt: new Date('2026-12-14T02:00:00Z'),
    updatedAt: new Date('2026-12-14T02:00:00Z'),
    lines: [
      {
        id: 'line-1',
        outletId: 'outlet-1',
        developmentId: 'draft-1',
        inventoryItemId: 'item-bean',
        quantity: { toString: () => '18.000', valueOf: () => 18 },
        inventoryItem: ingredient('item-bean', 'Biji arabika', 250, 'GRAM'),
      },
      {
        id: 'line-2',
        outletId: 'outlet-1',
        developmentId: 'draft-1',
        inventoryItemId: 'item-coconut',
        quantity: { toString: () => '120.000', valueOf: () => 120 },
        inventoryItem: ingredient('item-coconut', 'Kelapa parut', 25, 'GRAM'),
      },
    ],
    menuItem: null,
    trials: [] as Record<string, unknown>[],
    ...overrides,
  };
}

describe('DevelopmentService', () => {
  const findMany = jest.fn<AnyFn>();
  const findFirst = jest.fn<AnyFn>();
  const create = jest.fn<AnyFn>();
  const update = jest.fn<AnyFn>();
  const updateMany = jest.fn<AnyFn>();
  const deleteMany = jest.fn<AnyFn>();
  const inventoryItemFindMany = jest.fn<AnyFn>();
  const lineDeleteMany = jest.fn<AnyFn>();
  const lineCreateMany = jest.fn<AnyFn>();
  const lineFindMany = jest.fn<AnyFn>();
  const adjustStock = jest.fn<AnyFn>();
  const menuItemUpdate = jest.fn<AnyFn>();
  const trialCreate = jest.fn<AnyFn>();
  const trialUpdate = jest.fn<AnyFn>();
  const trialFindFirst = jest.fn<AnyFn>();
  const trialFindMany = jest.fn<AnyFn>();
  const createRecipe = jest.fn<AnyFn>();
  const deleteRecipe = jest.fn<AnyFn>();
  const orderLineGroupBy = jest.fn<AnyFn>();
  const orderLineFindMany = jest.fn<AnyFn>();
  const refundFindMany = jest.fn<AnyFn>();

  const prisma = {
    menuDevelopment: {
      findMany,
      findFirst,
      create,
      update,
      updateMany,
      deleteMany,
    },
    menuDevelopmentLine: {
      deleteMany: lineDeleteMany,
      createMany: lineCreateMany,
      findMany: lineFindMany,
    },
    menuItem: { update: menuItemUpdate },
    orderLine: { groupBy: orderLineGroupBy, findMany: orderLineFindMany },
    orderFinancialEvent: { findMany: refundFindMany },
    menuDevelopmentTrial: {
      create: trialCreate,
      update: trialUpdate,
      findFirst: trialFindFirst,
      findMany: trialFindMany,
    },
    inventoryItem: { findMany: inventoryItemFindMany },
    $transaction: jest.fn(
      async (operation: (tx: unknown) => Promise<unknown>) =>
        operation({
          menuDevelopment: { update },
          menuDevelopmentLine: {
            deleteMany: lineDeleteMany,
            createMany: lineCreateMany,
          },
        }),
    ),
  };

  const service = new DevelopmentService(
    prisma as never,
    { createRecipe, deleteRecipe, adjustStock } as never,
  );

  beforeEach(() => {
    jest.clearAllMocks();
    deleteRecipe.mockResolvedValue({ deleted: true });
    updateMany.mockResolvedValue({ count: 1 });
    trialCreate.mockResolvedValue({ id: 'trial-new' });
    trialUpdate.mockResolvedValue({});
    lineFindMany.mockResolvedValue([]);
  });

  it('menolak bahan yang tidak ditemukan atau nonaktif', async () => {
    inventoryItemFindMany.mockResolvedValue([{ id: 'item-bean' }]);

    await expect(
      service.create('outlet-1', 'user-1', {
        name: 'Es kopi kelapa',
        lines: [
          { inventoryItemId: 'item-bean', quantity: 18 },
          { inventoryItemId: 'item-gone', quantity: 120 },
        ],
      }),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(create).not.toHaveBeenCalled();
  });

  it('menolak bahan yang dipakai dua kali', async () => {
    await expect(
      service.create('outlet-1', 'user-1', {
        name: 'Es kopi kelapa',
        lines: [
          { inventoryItemId: 'item-bean', quantity: 18 },
          { inventoryItemId: 'item-bean', quantity: 10 },
        ],
      }),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(inventoryItemFindMany).not.toHaveBeenCalled();
  });

  it('membuat draf dengan HPP dan harga saran dari harga bahan', async () => {
    inventoryItemFindMany.mockResolvedValue([
      { id: 'item-bean' },
      { id: 'item-coconut' },
    ]);
    create.mockResolvedValue(draftRow());

    const result = await service.create('outlet-1', 'user-1', {
      name: 'Es kopi kelapa',
      lines: [
        { inventoryItemId: 'item-bean', quantity: 18 },
        { inventoryItemId: 'item-coconut', quantity: 120 },
      ],
    });

    // 18 g x Rp250 + 120 g x Rp25 = Rp7.500, harga saran 60% = Rp18.750
    expect(result.hpp).toBe(7500);
    expect(result.suggestedPrice).toBe(18750);
    expect(result.status).toBe('DRAFT');
    expect(result.lines).toHaveLength(2);
    expect(update).not.toHaveBeenCalled();
  });

  it('menyimpan ukuran gelas pada draf', async () => {
    inventoryItemFindMany.mockResolvedValue([{ id: 'item-bean' }]);
    create.mockResolvedValue(draftRow({ cupSize: 'LARGE' }));

    const result = await service.create('outlet-1', 'user-1', {
      name: 'Es kopi kelapa',
      cupSize: 'LARGE',
      lines: [{ inventoryItemId: 'item-bean', quantity: 18 }],
    });

    const call = create.mock.calls[0] as unknown as [
      { data: { cupSize: string } },
    ];
    expect(call[0].data.cupSize).toBe('LARGE');
    expect(result.cupSize).toBe('LARGE');
  });

  it('PATCH tanpa cupSize tidak mengubah ukuran gelas tersimpan', async () => {
    findFirst
      .mockResolvedValueOnce({ id: 'draft-1', status: 'DRAFT' })
      .mockResolvedValueOnce(draftRow({ cupSize: 'LARGE' }));
    update.mockResolvedValue(draftRow({ cupSize: 'LARGE' }));

    const result = await service.update('outlet-1', 'draft-1', {
      name: 'Es kopi kelapa besar',
    });

    const call = update.mock.calls[0] as unknown as [
      { data: Record<string, unknown> },
    ];
    expect(call[0].data).not.toHaveProperty('cupSize');
    expect(result.cupSize).toBe('LARGE');
  });

  it('menyetujui draf lewat alur resep lalu menandai menu', async () => {
    findFirst.mockResolvedValue(
      draftRow({ status: 'TESTING', trials: [{ id: 'trial-1' }] }),
    );
    createRecipe.mockResolvedValue({ id: 'recipe-1', menuItemId: 'menu-1' });
    update.mockResolvedValue(
      draftRow({
        status: 'APPROVED',
        menuItemId: 'menu-1',
        menuItem: {
          id: 'menu-1',
          name: 'Es kopi kelapa',
          code: 'es-kopi-kelapa',
          price: 18750,
        },
        approvedAt: new Date('2026-12-14T03:00:00Z'),
      }),
    );

    const result = await service.approve('outlet-1', 'user-owner', 'draft-1');

    expect(createRecipe).toHaveBeenCalledWith(
      'outlet-1',
      expect.objectContaining({
        name: 'Es kopi kelapa',
        createMenu: true,
        targetMarginPercent: 60,
        lines: [
          { inventoryItemId: 'item-bean', quantity: 18 },
          { inventoryItemId: 'item-coconut', quantity: 120 },
        ],
      }),
      'OWNER',
    );
    const claim = updateMany.mock.calls[0] as unknown as [
      { data: { status: string } },
    ];
    expect(claim[0].data.status).toBe('APPROVED');
    const save = update.mock.calls[0] as unknown as [
      { data: { menuItemId: string } },
    ];
    expect(save[0].data.menuItemId).toBe('menu-1');
    expect(result.menuItemId).toBe('menu-1');
    expect(result.status).toBe('APPROVED');
  });

  it('tidak menyetujui draf dua kali', async () => {
    findFirst.mockResolvedValue(
      draftRow({
        status: 'APPROVED',
        menuItemId: 'menu-1',
        trials: [{ id: 'trial-1' }],
      }),
    );

    await expect(
      service.approve('outlet-1', 'user-owner', 'draft-1'),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(createRecipe).not.toHaveBeenCalled();
  });

  it('menolak persetujuan bila belum ada uji coba', async () => {
    findFirst.mockResolvedValue(draftRow({ status: 'TESTING' }));

    await expect(
      service.approve('outlet-1', 'user-owner', 'draft-1'),
    ).rejects.toThrow('Catat minimal satu uji coba sebelum menyetujui menu');
    expect(createRecipe).not.toHaveBeenCalled();
  });

  it('menyimpan uji coba dengan rasio dari dosis dan air', async () => {
    findFirst
      .mockResolvedValueOnce({ id: 'draft-1', status: 'DRAFT' })
      .mockResolvedValueOnce(
        draftRow({
          trials: [
            {
              id: 'trial-1',
              doseGram: 18,
              waterMl: 300,
              ratio: 16.667,
              score: 8,
              brewSeconds: 150,
              brewTempC: 93,
              servingMl: 250,
              grindSetting: '1.4',
              notes: 'Manis pas',
              brewedAt: new Date('2026-12-14T04:00:00Z'),
            },
          ],
        }),
      );

    lineFindMany.mockResolvedValue([
      {
        quantity: { toString: () => '18.000', valueOf: () => 18 },
        inventoryItem: {
          id: 'item-bean',
          averageUnitCost: { toString: () => '250', valueOf: () => 250 },
        },
      },
    ]);
    adjustStock.mockResolvedValue({});

    const result = await service.addTrial('outlet-1', 'user-1', 'draft-1', {
      doseGram: 18,
      waterMl: 300,
      aroma: 7,
      taster: 'Rina',
      nextStep: 'Giling lebih halus',
      score: 8,
    });

    const saved = trialCreate.mock.calls[0] as unknown as [
      {
        data: {
          ratio: { toString(): string };
          score: number;
          costIdr: number;
          aroma: number;
          taster: string;
          nextStep: string;
        };
      },
    ];
    expect(saved[0].data.score).toBe(8);
    expect(saved[0].data.ratio.toString()).toBe('16.667');
    expect(saved[0].data.aroma).toBe(7);
    expect(saved[0].data.taster).toBe('Rina');
    expect(saved[0].data.nextStep).toBe('Giling lebih halus');
    expect(saved[0].data.costIdr).toBe(4500);
    expect(adjustStock).toHaveBeenCalledWith(
      'outlet-1',
      'user-1',
      'item-bean',
      expect.objectContaining({ quantityDelta: -18 }),
    );
    expect(result.trialCount).toBe(1);
    expect(result.averageScore).toBe(8);
  });

  it('mencatat alasan saat stok uji tidak terpotong', async () => {
    findFirst.mockResolvedValue(draftRow());
    lineFindMany.mockResolvedValue([
      {
        quantity: { toString: () => '18.000', valueOf: () => 18 },
        inventoryItem: {
          id: 'item-bean',
          name: 'Biji arabika',
          averageUnitCost: { toString: () => '250', valueOf: () => 250 },
        },
      },
    ]);
    adjustStock.mockRejectedValue(new ConflictException('Stok tidak cukup'));

    await service.addTrial('outlet-1', 'user-1', 'draft-1', { score: 7 });

    const saved = trialUpdate.mock.calls[0] as unknown as [
      { where: { id: string }; data: { stockIssue: string } },
    ];
    expect(saved[0].where.id).toBe('trial-new');
    expect(saved[0].data.stockIssue).toBe(
      'Biji arabika: stok bahan tidak cukup',
    );
  });

  it('memakai alasan Indonesia untuk kegagalan stok lain', async () => {
    findFirst.mockResolvedValue(draftRow());
    lineFindMany.mockResolvedValue([
      {
        quantity: { toString: () => '18.000', valueOf: () => 18 },
        inventoryItem: {
          id: 'item-bean',
          name: 'Biji arabika',
          averageUnitCost: { toString: () => '250', valueOf: () => 250 },
        },
      },
    ]);
    adjustStock.mockRejectedValue(new Error('Something exploded'));

    await service.addTrial('outlet-1', 'user-1', 'draft-1', { score: 7 });

    const saved = trialUpdate.mock.calls[0] as unknown as [
      { data: { stockIssue: string } },
    ];
    expect(saved[0].data.stockIssue).toBe(
      'Biji arabika: stok tidak bisa dipotong',
    );
  });

  it('menolak uji coba pada draf yang sudah disetujui', async () => {
    findFirst.mockResolvedValue({ id: 'draft-1', status: 'APPROVED' });

    await expect(
      service.addTrial('outlet-1', 'user-1', 'draft-1', { score: 9 }),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(trialCreate).not.toHaveBeenCalled();
  });

  it('menolak persetujuan kedua saat draf sudah dikunci', async () => {
    findFirst.mockResolvedValue(
      draftRow({ status: 'TESTING', trials: [{ id: 'trial-1' }] }),
    );
    updateMany.mockResolvedValue({ count: 0 });

    await expect(
      service.approve('outlet-1', 'user-owner', 'draft-1'),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(createRecipe).not.toHaveBeenCalled();
  });

  it('menghapus menu lagi bila draf gagal ditandai', async () => {
    findFirst.mockResolvedValue(
      draftRow({ status: 'TESTING', trials: [{ id: 'trial-1' }] }),
    );
    createRecipe.mockResolvedValue({ id: 'recipe-1', menuItemId: 'menu-1' });
    update.mockRejectedValue(new Error('database down'));

    await expect(
      service.approve('outlet-1', 'user-owner', 'draft-1'),
    ).rejects.toThrow('database down');
    expect(deleteRecipe).toHaveBeenCalledWith('outlet-1', 'recipe-1');
  });

  it('menolak draf yang sudah diputuskan', async () => {
    updateMany.mockResolvedValue({ count: 0 });

    await expect(
      service.reject('outlet-1', 'user-owner', 'draft-1', 'Terlalu manis'),
    ).rejects.toBeInstanceOf(ConflictException);
  });

  it('mengembalikan id uji yang baru dibuat', async () => {
    findFirst
      .mockResolvedValueOnce({ id: 'draft-1', name: 'Es kopi', status: 'DRAFT' })
      .mockResolvedValueOnce(draftRow());
    lineFindMany.mockResolvedValue([]);

    const result = await service.addTrial('outlet-1', 'user-1', 'draft-1', {
      score: 7,
    });

    expect(result.trialId).toBe('trial-new');
  });

  it('tidak menaikkan versi resep bila takaran sama', async () => {
    update.mockResolvedValue({ id: 'draft-1' });
    findFirst.mockResolvedValue(draftRow());
    inventoryItemFindMany.mockResolvedValue([
      { id: 'item-bean' },
      { id: 'item-coconut' },
    ]);

    await service.update('outlet-1', 'draft-1', {
      lines: [
        { inventoryItemId: 'item-bean', quantity: 18 },
        { inventoryItemId: 'item-coconut', quantity: 120 },
      ],
    });

    const saved = update.mock.calls[0] as unknown as [
      { data: Record<string, unknown> },
    ];
    expect(saved[0].data.revision).toBeUndefined();
  });

  it('menulis foto baru ke folder, bukan ke database', async () => {
    const dir = await mkdtemp(join(tmpdir(), 'rnd-foto-'));
    process.env.RND_PHOTO_DIR = dir;
    try {
      trialFindFirst.mockResolvedValue({ id: 'trial-1' });

      await service.saveTrialPhoto('outlet-1', 'trial-1', {
        buffer: Buffer.from('isi-foto'),
        mimetype: 'image/png',
      });

      expect(
        await readFile(join(dir, 'outlet-1', 'trial-1.bin'), 'utf8'),
      ).toBe('isi-foto');
      expect(trialUpdate).toHaveBeenCalledWith({
        where: { id: 'trial-1' },
        data: {
          photoKey: 'outlet-1/trial-1.bin',
          photoMime: 'image/png',
          photo: null,
        },
      });
    } finally {
      delete process.env.RND_PHOTO_DIR;
      await rm(dir, { recursive: true, force: true });
    }
  });

  it('membaca foto dari kunci berkas', async () => {
    const dir = await mkdtemp(join(tmpdir(), 'rnd-foto-'));
    process.env.RND_PHOTO_DIR = dir;
    try {
      const { mkdir, writeFile } = await import('node:fs/promises');
      await mkdir(join(dir, 'outlet-1'), { recursive: true });
      await writeFile(join(dir, 'outlet-1', 'trial-1.bin'), 'dari-berkas');
      trialFindFirst.mockResolvedValue({
        photo: null,
        photoKey: 'outlet-1/trial-1.bin',
        photoMime: 'image/jpeg',
      });

      const photo = await service.readTrialPhoto('outlet-1', 'trial-1');

      expect(photo.data.toString()).toBe('dari-berkas');
      expect(photo.mime).toBe('image/jpeg');
    } finally {
      delete process.env.RND_PHOTO_DIR;
      await rm(dir, { recursive: true, force: true });
    }
  });

  it('menolak foto selain JPEG, PNG, dan WebP', async () => {
    await expect(
      service.saveTrialPhoto('outlet-1', 'trial-1', {
        buffer: Buffer.from('<svg/>'),
        mimetype: 'image/svg+xml',
      }),
    ).rejects.toBeInstanceOf(ConflictException);
  });

  it('tidak menghitung pesanan yang dibatalkan sebagai penjualan', async () => {
    findMany.mockResolvedValue([
      draftRow({
        status: 'APPROVED',
        menuItemId: 'menu-1',
        approvedAt: new Date('2026-12-01T00:00:00Z'),
      }),
    ]);
    orderLineGroupBy.mockResolvedValue([
      { menuItemId: 'menu-1', _sum: { quantity: 3, total: 45000 } },
    ]);
    refundFindMany.mockResolvedValue([]);

    const rows = await service.list('outlet-1');

    const call = orderLineGroupBy.mock.calls[0] as unknown as [
      { where: { order: { financialEvents: { none: { type: unknown } } } } },
    ];
    expect(call[0].where.order.financialEvents.none.type).toEqual({
      in: ['VOID'],
    });
    expect(rows[0].soldQuantity).toBe(3);
  });

  it('mengurangi hanya porsi yang di-refund dari penjualan', async () => {
    findMany.mockResolvedValue([
      draftRow({
        status: 'APPROVED',
        menuItemId: 'menu-1',
        approvedAt: new Date('2026-12-01T00:00:00Z'),
      }),
    ]);
    orderLineGroupBy.mockResolvedValue([
      { menuItemId: 'menu-1', _sum: { quantity: 4, total: 40000 } },
    ]);
    refundFindMany.mockResolvedValue([
      {
        allocations: [
          { orderLineId: 'line-a', quantity: 1, amount: 10000 },
        ],
      },
    ]);
    orderLineFindMany.mockResolvedValue([
      { id: 'line-a', menuItemId: 'menu-1' },
    ]);

    const rows = await service.list('outlet-1');

    expect(rows[0].soldQuantity).toBe(3);
    expect(rows[0].soldRevenue).toBe(30000);
  });

  it('menghapus berkas foto saat draf dihapus', async () => {
    const { mkdir, writeFile, access } = await import('node:fs/promises');
    const dir = await mkdtemp(join(tmpdir(), 'rnd-hapus-'));
    process.env.RND_PHOTO_DIR = dir;
    try {
      const file = join(dir, 'outlet-1', 'trial-1.bin');
      await mkdir(join(dir, 'outlet-1'), { recursive: true });
      await writeFile(file, 'foto');
      trialFindMany.mockResolvedValue([
        { photoKey: 'outlet-1/trial-1.bin' },
      ]);
      deleteMany.mockResolvedValue({ count: 1 });

      await service.remove('outlet-1', 'draft-1');

      await expect(access(file)).rejects.toThrow();
    } finally {
      delete process.env.RND_PHOTO_DIR;
      await rm(dir, { recursive: true, force: true });
    }
  });

  it('mengembalikan 404 saat draf tidak ada', async () => {
    findFirst.mockResolvedValue(null);

    await expect(
      service.update('outlet-1', 'draft-1', { name: 'Baru' }),
    ).rejects.toBeInstanceOf(NotFoundException);
  });
});
