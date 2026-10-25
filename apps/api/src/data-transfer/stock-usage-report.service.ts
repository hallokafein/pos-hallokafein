import { BadRequestException } from '@nestjs/common';
import ExcelJS from 'exceljs';
import type { CellValue, Worksheet } from 'exceljs';
import type { PrismaService } from '../prisma/prisma.service.js';
import { reconcileStockMovements } from '../inventory/stock-reconciliation.js';

const MAX_REPORT_ROWS_PER_SHEET = 20_000;
const MAX_REPORT_ROWS = 50_000;
const MAX_REPORT_BYTES = 20 * 1024 * 1024;
const DAY_MILLISECONDS = 24 * 60 * 60 * 1000;

export interface ReportDateRange {
  from?: string;
  to?: string;
}

interface UtcBounds {
  from?: Date;
  toExclusive?: Date;
  label: string;
}

const REPORT_SHEETS = {
  summary: ['Informasi', 'Nilai', 'Keterangan'],
  inventory: [
    'Nama bahan baku',
    'Kode bahan',
    'Kategori',
    'Satuan dasar',
    'Stok sekarang',
    'Batas stok minimum',
    'Harga pokok rata-rata / satuan (Rp)',
    'Jumlah terpakai dalam periode',
    'Biaya pemakaian aktual (Rp)',
  ],
  recipes: [
    'Nama menu',
    'Kode menu',
    'Status menu',
    'Harga jual menu (Rp)',
    'Nama resep',
    'Nama bahan baku',
    'Kode bahan',
    'Satuan',
    'Takaran per menu',
    'Modifier',
    'Estimasi biaya bahan saat ini (Rp)',
    'Keterangan',
  ],
  sales: [
    'ID transaksi',
    'Kunci transaksi',
    'Waktu transaksi (UTC)',
    'Waktu outlet lokal',
    'Zona waktu outlet',
    'Tanggal lokal',
    'Jam lokal',
    'Kanal',
    'Waktu diterima server (UTC)',
    'Status pesanan',
    'Metode pembayaran dicatat',
    'Mata uang',
    'Subtotal (Rp)',
    'Diskon (Rp)',
    'Biaya layanan (Rp)',
    'Pajak (Rp)',
    'Pembulatan (Rp)',
    'Total transaksi (Rp)',
    'Uang diterima (Rp)',
    'Kembalian (Rp)',
  ],
  saleLines: [
    'ID transaksi',
    'Waktu transaksi (UTC)',
    'Waktu diterima server (UTC)',
    'Nama menu saat transaksi',
    'Kode menu',
    'Kategori saat transaksi',
    'Jumlah',
    'Harga satuan (Rp)',
    'Diskon item (Rp)',
    'Total item (Rp)',
    'Modifier / pilihan',
    'Snapshot modifier dan harga (JSON)',
    'Harga dasar menu (Rp)',
    'Tambahan harga modifier (Rp)',
    'Diskon/promo (JSON)',
    'Pajak item (Rp)',
    'HPP snapshot per menu (Rp)',
    'Versi resep',
  ],
  reconciliation: [
    'ID bahan',
    'Nama bahan',
    'Kode bahan',
    'Satuan',
    'Pemakaian teoritis',
    'Snapshot lengkap',
    'Pemakaian aktual penjualan',
    'Variance aktual - teoritis',
    'Waste',
    'Adjustment bersih',
    'Penerimaan',
    'Nilai pemakaian penjualan tercatat (Rp)',
    'Nilai waste tercatat (Rp)',
    'Nilai adjustment bersih tercatat (Rp)',
    'Nilai penerimaan tercatat (Rp)',
    'Nilai mutasi tercatat (Rp)',
  ],
  availability: [
    'Kode menu',
    'Nama menu',
    'Tersedia',
    'Mulai (UTC)',
    'Selesai (UTC)',
    'Alasan',
    'Sumber',
  ],
  usage: [
    'Waktu stok dipotong (UTC)',
    'ID transaksi',
    'Kunci transaksi',
    'Nama menu saat transaksi',
    'Jumlah menu terjual',
    'Nama bahan baku',
    'Kode bahan',
    'Jenis mutasi',
    'Alasan mutasi',
    'Nama historis tersedia',
    'Jumlah terpakai',
    'Satuan',
    'Harga pokok saat pemakaian (Rp/satuan)',
    'Biaya pemakaian aktual (Rp)',
    'ID gerakan stok',
  ],
  financial: [
    'Waktu event (UTC)',
    'ID event',
    'Kunci event',
    'ID transaksi',
    'Kunci transaksi',
    'Jenis event',
    'Jumlah (Rp)',
    'Mata uang',
    'Alasan',
    'Metode pembayaran dicatat',
    'Alokasi item (JSON)',
    'Keterangan',
  ],
} as const;

const timestampUtc = (value: Date | null | undefined): string =>
  value ? value.toISOString() : '';
const partsInTimeZone = (value: Date, timeZone: string) => {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
    hourCycle: 'h23',
  }).formatToParts(value);
  const part = (type: string) =>
    parts.find((entry) => entry.type === type)?.value ?? '00';
  const day = `${part('year')}-${part('month')}-${part('day')}`;
  const hour = part('hour');
  return {
    day,
    hour: Number(hour) % 24,
    timestamp: `${day}T${hour}:${part('minute')}:${part('second')}`,
  };
};
const roundDecimal = (value: number, scale: number): number =>
  Number(value.toFixed(scale));

const jsonText = (value: unknown): string => {
  if (value == null) return '';
  if (typeof value === 'string') return value;
  return JSON.stringify(value) ?? '';
};
const unitLabel = (unit: string): string =>
  ({ GRAM: 'g', MILLILITER: 'ml', EACH: 'pcs' })[unit] ?? unit;
const orderStatusLabel = (status: string): string =>
  ({ PROCESSING: 'Diproses', COMPLETED: 'Selesai' })[status] ?? status;
const paymentLabel = (method: string | null | undefined): string =>
  ({ CASH: 'Tunai', QRIS: 'QRIS · dicatat' })[method ?? ''] ?? method ?? '';
const eventLabel = (type: string): string =>
  ({ REFUND: 'Refund dicatat', VOID: 'Void dicatat' })[type] ?? type;
const utcBounds = ({ from, to }: ReportDateRange): UtcBounds => {
  if ((from == null) !== (to == null)) {
    throw new BadRequestException(
      'Tanggal mulai dan tanggal akhir harus diisi bersamaan (format YYYY-MM-DD UTC).',
    );
  }
  if (from == null || to == null) return { label: 'Semua histori tersedia' };
  const parseDay = (input: string, label: string): Date => {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(input)) {
      throw new BadRequestException(`${label} harus berformat YYYY-MM-DD.`);
    }
    const date = new Date(`${input}T00:00:00.000Z`);
    if (
      !Number.isFinite(date.getTime()) ||
      date.toISOString().slice(0, 10) !== input
    ) {
      throw new BadRequestException(`${label} bukan tanggal UTC yang valid.`);
    }
    return date;
  };
  const start = parseDay(from, 'Tanggal mulai');
  const end = parseDay(to, 'Tanggal akhir');
  if (start > end) {
    throw new BadRequestException(
      'Tanggal mulai tidak boleh setelah tanggal akhir.',
    );
  }
  return {
    from: start,
    toExclusive: new Date(end.getTime() + DAY_MILLISECONDS),
    label: `${from} s.d. ${to} (UTC, inklusif)`,
  };
};

const dateFilter = (bounds: UtcBounds) =>
  bounds.from || bounds.toExclusive
    ? {
        ...(bounds.from ? { gte: bounds.from } : {}),
        ...(bounds.toExclusive ? { lt: bounds.toExclusive } : {}),
      }
    : undefined;

const addTable = (
  workbook: ExcelJS.Workbook,
  name: string,
  headers: readonly string[],
  rows: CellValue[][],
): Worksheet => {
  const sheet = workbook.addWorksheet(name);
  sheet.addRow([...headers]);
  sheet.getRow(1).font = { bold: true, color: { argb: 'FFFFFFFF' } };
  sheet.getRow(1).fill = {
    type: 'pattern',
    pattern: 'solid',
    fgColor: { argb: 'FF315B49' },
  };
  sheet.views = [{ state: 'frozen', ySplit: 1 }];
  sheet.autoFilter = { from: 'A1', to: `${columnName(headers.length)}1` };
  headers.forEach((header, index) => {
    sheet.getColumn(index + 1).width = Math.min(
      Math.max(header.length + 3, 16),
      38,
    );
  });
  for (const row of rows) sheet.addRow(row);
  return sheet;
};

const columnName = (column: number): string => {
  let result = '';
  let value = column;
  while (value > 0) {
    const remainder = (value - 1) % 26;
    result = String.fromCharCode(65 + remainder) + result;
    value = Math.floor((value - 1) / 26);
  }
  return result;
};

const modifierName = (groups: unknown, modifierId: string): string => {
  if (!modifierId || !Array.isArray(groups)) return '';
  for (const group of groups) {
    if (!group || typeof group !== 'object' || !('options' in group)) continue;
    const options = (group as { options?: unknown }).options;
    if (!Array.isArray(options)) continue;
    for (const option of options) {
      if (
        option &&
        typeof option === 'object' &&
        'id' in option &&
        option.id === modifierId &&
        'name' in option &&
        typeof option.name === 'string'
      )
        return option.name;
    }
  }
  return modifierId;
};

export class StockUsageReportService {
  constructor(private readonly prisma: PrismaService) {}

  async export(outletId: string, range: ReportDateRange = {}): Promise<Buffer> {
    const bounds = utcBounds(range);
    const movementDateFilter = dateFilter(bounds);
    const [
      outlet,
      menus,
      inventory,
      recipes,
      orders,
      movements,
      financialEvents,
      purchaseOrders,
      holidays,
      expenses,
      availabilityEvents,
      priceHistory,
      recipeVersions,
    ] = await Promise.all([
      this.prisma.outlet.findUniqueOrThrow({
        where: { id: outletId },
        select: { id: true, name: true, timezone: true },
      }),
      this.prisma.menuItem.findMany({
        where: { outletId },
        orderBy: [{ name: 'asc' }, { code: 'asc' }],
      }),
      this.prisma.inventoryItem.findMany({
        where: { outletId },
        orderBy: [{ name: 'asc' }, { code: 'asc' }],
      }),
      this.prisma.inventoryRecipe.findMany({
        where: { outletId },
        include: {
          menuItem: true,
          lines: { include: { inventoryItem: true } },
          sizes: {
            where: { isActive: true },
            orderBy: [{ sortOrder: 'asc' }, { id: 'asc' }],
            include: {
              lines: {
                include: {
                  inventoryItem: true,
                  componentRecipe: {
                    include: { lines: { include: { inventoryItem: true } } },
                  },
                },
              },
            },
          },
        },
        orderBy: [{ name: 'asc' }, { id: 'asc' }],
      }),
      this.prisma.order.findMany({
        where: {
          outletId,
          ...(bounds.from || bounds.toExclusive
            ? { createdAt: dateFilter(bounds) }
            : {}),
        },
        include: { lines: true },
        orderBy: [{ createdAt: 'asc' }, { id: 'asc' }],
        take: MAX_REPORT_ROWS_PER_SHEET + 1,
      }),
      this.prisma.stockMovement.findMany({
        where: {
          outletId,
          kind: { in: ['SALE_CONSUMPTION', 'WASTE', 'ADJUSTMENT', 'RECEIPT'] },
          ...(movementDateFilter ? { createdAt: movementDateFilter } : {}),
        },
        include: {
          inventoryItem: true,
          orderLine: {
            include: {
              transactionComponents: true,
              order: {
                select: {
                  id: true,
                  idempotencyKey: true,
                  createdAt: true,
                  serverReceivedAt: true,
                },
              },
            },
          },
        },
        orderBy: [{ createdAt: 'asc' }, { id: 'asc' }],
        take: MAX_REPORT_ROWS_PER_SHEET + 1,
      }),
      this.prisma.orderFinancialEvent.findMany({
        where: {
          outletId,
          ...(bounds.from || bounds.toExclusive
            ? { occurredAt: dateFilter(bounds) }
            : {}),
        },
        include: { order: { select: { id: true, idempotencyKey: true } } },
        orderBy: [{ occurredAt: 'asc' }, { id: 'asc' }],
        take: MAX_REPORT_ROWS_PER_SHEET + 1,
      }),
      this.prisma.purchaseOrder.findMany({
        where: {
          outletId,
          ...(bounds.from || bounds.toExclusive
            ? { createdAt: dateFilter(bounds) }
            : {}),
        },
        include: {
          supplier: { select: { name: true } },
          lines: {
            include: {
              inventoryItem: {
                select: { code: true, name: true, baseUnit: true },
              },
            },
          },
        },
        orderBy: [{ createdAt: 'asc' }],
        take: MAX_REPORT_ROWS_PER_SHEET + 1,
      }),
      this.prisma.holidayCalendar.findMany({
        where: {
          outletId,
          ...(bounds.from || bounds.toExclusive
            ? {
                date: {
                  ...(bounds.from ? { gte: bounds.from } : {}),
                  ...(bounds.toExclusive ? { lt: bounds.toExclusive } : {}),
                },
              }
            : {}),
        },
        orderBy: [{ date: 'asc' }],
        take: MAX_REPORT_ROWS_PER_SHEET + 1,
      }),
      this.prisma.operatingExpense.findMany({
        where: {
          outletId,
          ...(bounds.from || bounds.toExclusive
            ? { occurredAt: dateFilter(bounds) }
            : {}),
        },
        orderBy: [{ occurredAt: 'asc' }],
        take: MAX_REPORT_ROWS_PER_SHEET + 1,
      }),
      this.prisma.menuAvailabilityEvent.findMany({
        where: {
          outletId,
          ...(bounds.from || bounds.toExclusive
            ? {
                ...(bounds.toExclusive
                  ? { startsAt: { lt: bounds.toExclusive } }
                  : {}),
                ...(bounds.from
                  ? { OR: [{ endsAt: null }, { endsAt: { gt: bounds.from } }] }
                  : {}),
              }
            : {}),
        },
        include: { menuItem: { select: { code: true, name: true } } },
        orderBy: [{ startsAt: 'asc' }],
        take: MAX_REPORT_ROWS_PER_SHEET + 1,
      }),
      this.prisma.menuPriceHistory.findMany({
        where: {
          outletId,
          ...(bounds.from || bounds.toExclusive
            ? { validFrom: dateFilter(bounds) }
            : {}),
        },
        include: { menuItem: { select: { code: true, name: true } } },
        orderBy: [{ validFrom: 'asc' }],
        take: MAX_REPORT_ROWS_PER_SHEET + 1,
      }),
      this.prisma.menuRecipeVersion.findMany({
        where: {
          outletId,
          ...(bounds.from || bounds.toExclusive
            ? { validFrom: dateFilter(bounds) }
            : {}),
        },
        include: {
          menuItem: { select: { code: true, name: true } },
          components: true,
        },
        orderBy: [{ validFrom: 'asc' }],
        take: MAX_REPORT_ROWS_PER_SHEET + 1,
      }),
    ]);
    const generatedAt = new Date();
    const recipeByMenuId = new Map(
      recipes.flatMap((recipe) =>
        recipe.menuItemId ? [[recipe.menuItemId, recipe] as const] : [],
      ),
    );
    const recipeRowsCount = menus.reduce((count, menu) => {
      const recipe = recipeByMenuId.get(menu.id);
      const sizeLineCount = (recipe?.sizes ?? []).reduce(
        (sum, size) =>
          sum +
          size.lines.reduce(
            (n, line) =>
              n +
              (line.componentRecipe
                ? Math.max(line.componentRecipe.lines.length, 1)
                : 1),
            0,
          ),
        0,
      );
      return count + Math.max(recipe?.lines.length ?? 0, 1) + sizeLineCount;
    }, 0);
    const reconciliation = reconcileStockMovements(
      movements.map((movement) => ({
        kind: movement.kind,
        quantityDelta: movement.quantityDelta,
        valueDelta: movement.valueDelta,
        inventoryItem: {
          id: movement.inventoryItem.id,
          code: movement.inventoryItem.code,
          name: movement.inventoryItem.name,
          baseUnit: movement.inventoryItem.baseUnit,
        },
        orderLine: movement.orderLine
          ? {
              recipeSnapshotKnown: movement.orderLine.recipeSnapshotKnown,
              transactionComponents:
                movement.orderLine.transactionComponents.map((component) => ({
                  inventoryItemId: component.inventoryItemId,
                  totalQuantity: component.totalQuantity,
                })),
            }
          : null,
      })),
    );
    const rowCounts: Array<[string, number]> = [
      ['Bahan Baku', inventory.length],
      ['Rekonsiliasi Stok', reconciliation.length],
      ['Resep Menu', recipeRowsCount],
      ['Penjualan', orders.length],
      [
        'Rincian Penjualan',
        orders.reduce((count, order) => count + order.lines.length, 0),
      ],
      ['Pemakaian Bahan', movements.length],
      ['Refund-Void', financialEvents.length],
      [
        'Pembelian',
        purchaseOrders.reduce(
          (count, order) => count + Math.max(order.lines.length, 1),
          0,
        ),
      ],
      ['Libur', holidays.length],
      ['Biaya Operasional', expenses.length],
      ['Ketersediaan Menu', availabilityEvents.length],
      ['Riwayat Harga', priceHistory.length],
      [
        'Versi Resep',
        recipeVersions.reduce(
          (count, version) => count + Math.max(version.components.length, 1),
          0,
        ),
      ],
    ];
    const oversized = rowCounts.find(
      ([, count]) => count > MAX_REPORT_ROWS_PER_SHEET,
    );
    if (oversized) {
      throw new BadRequestException(
        `Laporan melebihi batas ${MAX_REPORT_ROWS_PER_SHEET} baris pada sheet ${oversized[0]}; tidak ada data yang dipotong.`,
      );
    }
    if (
      rowCounts.reduce((sum, [, count]) => sum + count, 0) > MAX_REPORT_ROWS ||
      inventory.length + 1 > MAX_REPORT_ROWS_PER_SHEET ||
      recipeRowsCount + 1 > MAX_REPORT_ROWS_PER_SHEET ||
      orders.length + 1 > MAX_REPORT_ROWS_PER_SHEET ||
      orders.reduce((count, order) => count + order.lines.length, 0) + 1 >
        MAX_REPORT_ROWS_PER_SHEET ||
      movements.length + 1 > MAX_REPORT_ROWS_PER_SHEET ||
      financialEvents.length + 1 > MAX_REPORT_ROWS_PER_SHEET ||
      purchaseOrders.length + 1 > MAX_REPORT_ROWS_PER_SHEET ||
      holidays.length + 1 > MAX_REPORT_ROWS_PER_SHEET ||
      expenses.length + 1 > MAX_REPORT_ROWS_PER_SHEET ||
      availabilityEvents.length + 1 > MAX_REPORT_ROWS_PER_SHEET ||
      reconciliation.length + 1 > MAX_REPORT_ROWS_PER_SHEET ||
      priceHistory.length + 1 > MAX_REPORT_ROWS_PER_SHEET ||
      recipeVersions.length + 1 > MAX_REPORT_ROWS_PER_SHEET
    ) {
      throw new BadRequestException(
        `Laporan melebihi batas ${MAX_REPORT_ROWS} total baris; tidak ada data yang dipotong.`,
      );
    }

    const usageByInventory = new Map<
      string,
      { quantity: number; cost: number }
    >();
    for (const movement of movements) {
      const prior = usageByInventory.get(movement.inventoryItemId) ?? {
        quantity: 0,
        cost: 0,
      };
      if (movement.kind === 'SALE_CONSUMPTION') {
        prior.quantity = roundDecimal(
          prior.quantity + Math.abs(movement.quantityDelta.toNumber()),
          3,
        );
        prior.cost = roundDecimal(
          prior.cost + Math.abs(movement.valueDelta.toNumber()),
          2,
        );
      }
      usageByInventory.set(movement.inventoryItemId, prior);
    }

    const purchaseRows: CellValue[][] = purchaseOrders.flatMap((order) =>
      (order.lines.length ? order.lines : [null]).map((line) => [
        order.id,
        order.orderNumber ?? '',
        order.status,
        timestampUtc(order.orderedAt),
        timestampUtc(order.expectedAt),
        timestampUtc(order.receivedAt),
        order.supplier.name,
        line?.inventoryItem.name ?? '',
        line?.inventoryItem.code ?? '',
        line?.quantityOrdered.toNumber() ?? null,
        line?.quantityReceived.toNumber() ?? null,
        line?.unitCost.toNumber() ?? null,
      ]),
    );
    const holidayRows: CellValue[][] = holidays.map((holiday) => [
      holiday.date.toISOString().slice(0, 10),
      holiday.name,
      holiday.isOpen ? 'Buka' : 'Tutup',
      holiday.notes ?? '',
    ]);
    const expenseRows: CellValue[][] = expenses.map((expense) => [
      timestampUtc(expense.occurredAt),
      expense.category,
      expense.description ?? '',
      expense.amount,
      expense.idempotencyKey,
    ]);
    const availabilityRows: CellValue[][] = availabilityEvents.map((event) => [
      event.menuItem.code,
      event.menuItem.name,
      event.isAvailable ? 'Tersedia' : 'Tidak tersedia',
      timestampUtc(event.startsAt),
      timestampUtc(event.endsAt),
      event.reason ?? '',
      event.source,
    ]);
    const reconciliationRows: CellValue[][] = reconciliation.map((row) => [
      row.inventoryItemId,
      row.name,
      row.code,
      unitLabel(row.unit),
      roundDecimal(row.theoreticalUsage, 3),
      row.theoreticalComplete
        ? 'Ya'
        : 'Tidak; snapshot transaksi tidak diketahui',
      roundDecimal(row.actualSaleConsumption, 3),
      row.variance === null ? null : roundDecimal(row.variance, 3),
      roundDecimal(row.waste, 3),
      roundDecimal(row.adjustment, 3),
      roundDecimal(row.receipts, 3),
      roundDecimal(row.saleConsumptionValue, 2),
      roundDecimal(row.wasteValue, 2),
      roundDecimal(row.adjustmentValue, 2),
      roundDecimal(row.receiptValue, 2),
      roundDecimal(row.recordedMovementValue, 2),
    ]);
    const priceRows: CellValue[][] = priceHistory.map((price) => [
      price.menuItem.code,
      price.menuItem.name,
      price.price,
      timestampUtc(price.validFrom),
      timestampUtc(price.validTo),
      price.discountPercent,
      price.promoCode ?? '',
      price.source,
    ]);
    const recipeVersionRows: CellValue[][] = recipeVersions.flatMap((version) =>
      (version.components.length ? version.components : [null]).map(
        (component) => [
          version.menuItem.code,
          version.menuItem.name,
          version.version,
          version.contentHash,
          timestampUtc(version.validFrom),
          timestampUtc(version.validTo),
          version.source,
          component?.ingredientCode ?? '',
          component?.ingredientName ?? '',
          component?.baseUnit ? unitLabel(component.baseUnit) : '',
          component?.quantityPerMenu.toNumber() ?? null,
          jsonText(component?.modifierIds),
          component?.unitCostSnapshot?.toNumber() ?? null,
        ],
      ),
    );

    const inventoryRows: CellValue[][] = inventory.map((item) => {
      const usage = usageByInventory.get(item.id) ?? { quantity: 0, cost: 0 };
      return [
        item.name,
        item.code,
        item.category ?? '',
        unitLabel(item.baseUnit),
        item.onHand.toNumber(),
        item.reorderLevel.toNumber(),
        item.averageUnitCost.toNumber(),
        usage.quantity,
        usage.cost,
      ];
    });

    const recipeRows: CellValue[][] = [];
    for (const menu of menus) {
      const recipe = recipeByMenuId.get(menu.id);
      if (!recipe) {
        recipeRows.push([
          menu.name,
          menu.code,
          menu.status === 'ACTIVE' ? 'Aktif' : 'Nonaktif',
          menu.price.toNumber(),
          '',
          '',
          '',
          '',
          null,
          '',
          null,
          'Belum ada resep master.',
        ]);
        continue;
      }
      const lines = recipe.lines;
      if (lines.length === 0) {
        recipeRows.push([
          menu.name,
          menu.code,
          menu.status === 'ACTIVE' ? 'Aktif' : 'Nonaktif',
          menu.price.toNumber(),
          recipe.name,
          '',
          '',
          '',
          null,
          '',
          null,
          'Resep master belum memiliki bahan.',
        ]);
        continue;
      }
      for (const line of lines) {
        const quantity = line.quantity.toNumber();
        recipeRows.push([
          menu.name,
          menu.code,
          menu.status === 'ACTIVE' ? 'Aktif' : 'Nonaktif',
          menu.price.toNumber(),
          recipe!.name,
          line.inventoryItem.name,
          line.inventoryItem.code,
          unitLabel(line.inventoryItem.baseUnit),
          quantity,
          modifierName(menu.modifierGroups, line.modifierId),
          roundDecimal(
            quantity * line.inventoryItem.averageUnitCost.toNumber(),
            2,
          ),
          'Estimasi biaya resep dari harga pokok bahan saat ini.',
        ]);
      }
      for (const size of recipe.sizes ?? []) {
        for (const line of size.lines) {
          const ingredients = line.inventoryItem
            ? [{ item: line.inventoryItem, quantity: line.quantity.toNumber(), via: '' }]
            : (line.componentRecipe?.lines ?? []).map((child) => ({
                item: child.inventoryItem,
                quantity: child.quantity.toNumber() * line.quantity.toNumber(),
                via: ` (subresep ${line.componentRecipe!.name ?? ''})`,
              }));
          if (ingredients.length === 0) {
            recipeRows.push([
              menu.name,
              menu.code,
              menu.status === 'ACTIVE' ? 'Aktif' : 'Nonaktif',
              menu.price.toNumber(),
              recipe.name,
              '',
              '',
              '',
              null,
              `Ukuran ${size.name}`,
              null,
              'Subresep ukuran belum memiliki bahan.',
            ]);
          }
          for (const ingredient of ingredients) {
            recipeRows.push([
              menu.name,
              menu.code,
              menu.status === 'ACTIVE' ? 'Aktif' : 'Nonaktif',
              menu.price.toNumber(),
              recipe.name,
              `${ingredient.item.name}${ingredient.via}`,
              ingredient.item.code,
              unitLabel(ingredient.item.baseUnit),
              ingredient.quantity,
              `Ukuran ${size.name}`,
              roundDecimal(
                ingredient.quantity * ingredient.item.averageUnitCost.toNumber(),
                2,
              ),
              'Estimasi biaya ukuran dari harga pokok bahan saat ini.',
            ]);
          }
        }
      }
    }

    const salesRows: CellValue[][] = orders.map((order) => [
      order.id,
      order.idempotencyKey,
      timestampUtc(order.createdAt),
      partsInTimeZone(
        order.createdAt,
        order.timezoneSnapshot ?? outlet.timezone,
      ).timestamp,
      order.timezoneSnapshot ?? outlet.timezone,
      order.localDay ?? partsInTimeZone(order.createdAt, outlet.timezone).day,
      order.localHour ?? partsInTimeZone(order.createdAt, outlet.timezone).hour,
      order.channel ?? 'UNKNOWN',
      timestampUtc(order.serverReceivedAt),
      orderStatusLabel(order.fulfillmentStatus),
      paymentLabel(order.paymentMethod),
      order.currency.trim(),
      order.subtotalAmount,
      order.discountAmount,
      order.serviceCharge,
      order.taxAmount,
      order.roundingAdjustment ?? 0,
      order.totalAmount,
      order.amountReceived,
      order.changeAmount,
    ]);
    const salesLineRows: CellValue[][] = orders.flatMap((order) =>
      order.lines.map((line) => [
        order.id,
        timestampUtc(order.createdAt),
        timestampUtc(order.serverReceivedAt),
        line.name,
        line.productId,
        line.categorySnapshot ?? '',
        line.quantity,
        line.unitPrice,
        line.discountAmount,
        line.total,
        jsonText(line.options),
        jsonText(line.modifierSnapshot),
        line.menuPriceSnapshot,
        line.modifierPriceSnapshot,
        jsonText(line.discountSnapshot),
        line.taxSnapshot,
        line.hppSnapshot,
        line.recipeVersionId ?? '',
      ]),
    );
    const usageRows: CellValue[][] = movements.map((movement) => {
      const line = movement.orderLine?.order ? movement.orderLine : null;
      if (movement.kind !== 'SALE_CONSUMPTION') {
        return [
          timestampUtc(movement.createdAt),
          '',
          '',
          '',
          null,
          movement.inventoryItem.name,
          movement.inventoryItem.code,
          movement.kind,
          movement.reason ?? '',
          'Tidak berlaku',
          Math.abs(movement.quantityDelta.toNumber()),
          unitLabel(movement.inventoryItem.baseUnit),
          movement.unitCostSnapshot.toNumber(),
          Math.abs(movement.valueDelta.toNumber()),
          movement.id,
        ];
      }
      const snapshot = Array.isArray(line?.recipeSnapshot)
        ? line.recipeSnapshot
        : [];
      const requirement = snapshot.find((entry) => {
        if (!entry || typeof entry !== 'object' || Array.isArray(entry))
          return false;
        const row = entry as Record<string, unknown>;
        return (
          row.inventoryItemId === movement.inventoryItemId ||
          row.code === movement.inventoryItem.code
        );
      }) as Record<string, unknown> | undefined;
      const historicalName = typeof requirement?.name === 'string';
      const unit =
        typeof requirement?.baseUnit === 'string'
          ? unitLabel(requirement.baseUnit)
          : unitLabel(movement.inventoryItem.baseUnit);
      return [
        timestampUtc(movement.createdAt),
        line?.order.id ?? '',
        line?.order.idempotencyKey ?? '',
        line?.name ?? '',
        line?.quantity ?? null,
        movement.inventoryItem.name,
        movement.inventoryItem.code,
        movement.kind,
        movement.reason ?? '',
        historicalName ? 'Ya' : 'Tidak; memakai nama bahan saat ini',
        Math.abs(movement.quantityDelta.toNumber()),
        unit,
        movement.unitCostSnapshot.toNumber(),
        Math.abs(movement.valueDelta.toNumber()),
        movement.id,
      ];
    });
    const financialRows: CellValue[][] = financialEvents.map((event) => [
      timestampUtc(event.occurredAt),
      event.id,
      event.idempotencyKey,
      event.order.id,
      event.order.idempotencyKey,
      eventLabel(event.type),
      event.amount,
      event.currency.trim(),
      event.reason,
      paymentLabel(event.paymentMethod),
      jsonText(event.allocations),
      event.type === 'REFUND'
        ? 'Refund tercatat; bukan bukti dana dikembalikan dan tidak memulihkan stok.'
        : 'Void tercatat; total transaksi ditampilkan terpisah.',
    ]);

    const totalSales = orders.reduce(
      (sum, order) => sum + order.totalAmount,
      0,
    );
    const totalRefunds = financialEvents
      .filter((event) => event.type === 'REFUND')
      .reduce((sum, event) => sum + event.amount, 0);
    const totalUsageCost = movements
      .filter((movement) => movement.kind === 'SALE_CONSUMPTION')
      .reduce(
        (sum, movement) => sum + Math.abs(movement.valueDelta.toNumber()),
        0,
      );
    const summaryRows: CellValue[][] = [
      ['Nama outlet', outlet.name, 'Outlet ditentukan dari sesi Owner aktif.'],
      [
        'Cakupan histori UTC',
        bounds.label,
        'Filter transaksi memakai waktu transaksi; pemakaian dan event memakai waktu kejadian masing-masing.',
      ],
      [
        'File dibuat (UTC)',
        timestampUtc(generatedAt),
        'Seluruh timestamp ditampilkan sebagai teks ISO 8601 UTC berakhiran Z.',
      ],
      [
        'Snapshot bahan dan resep',
        timestampUtc(generatedAt),
        'Saldo stok, harga pokok rata-rata, dan resep adalah data terkini saat file dibuat; histori snapshot tidak tersedia.',
      ],
      [
        'Jumlah transaksi',
        orders.length,
        'Jumlah order menurut waktu transaksi (UTC).',
      ],
      [
        'Jumlah item terjual',
        orders.reduce(
          (sum, order) =>
            sum +
            order.lines.reduce((lineSum, line) => lineSum + line.quantity, 0),
          0,
        ),
        'Jumlah unit menu pada transaksi terpilih.',
      ],
      [
        'Total transaksi tercatat (Rp)',
        totalSales,
        'Jumlah total order; tidak dikurangi refund/void dan bukan rekonsiliasi pembayaran.',
      ],
      [
        'Refund tercatat (Rp)',
        totalRefunds,
        'Event refund yang dicatat; bukan bukti dana telah dikembalikan.',
      ],
      [
        'Biaya bahan terpakai tercatat (Rp)',
        roundDecimal(totalUsageCost, 2),
        'Jumlah nilai gerakan stok SALE_CONSUMPTION; bukan hitung ulang resep saat ini.',
      ],
      [
        'Penjelasan UTC',
        'UTC+00:00; Z berarti UTC.',
        'Waktu transaksi adalah saat transaksi dibuat di kasir. Waktu server adalah saat transaksi diterima/disinkronkan; dapat kosong atau lebih lambat.',
      ],
      [
        'Catatan refund dan void',
        'Dilaporkan terpisah.',
        'Refund/void tidak otomatis mengurangi penjualan yang ditampilkan atau membalik pemakaian stok. QRIS adalah metode yang dicatat, bukan bukti settlement.',
      ],
    ];

    const workbook = new ExcelJS.Workbook();
    workbook.creator = 'Hallo.Kafein POS';
    workbook.subject = `Laporan outlet ${outlet.name} (${bounds.label})`;
    workbook.properties.date1904 = false;
    addTable(workbook, 'Ringkasan', REPORT_SHEETS.summary, summaryRows);
    addTable(workbook, 'Bahan Baku', REPORT_SHEETS.inventory, inventoryRows);
    addTable(workbook, 'Resep Menu', REPORT_SHEETS.recipes, recipeRows);
    addTable(workbook, 'Penjualan', REPORT_SHEETS.sales, salesRows);
    addTable(
      workbook,
      'Rincian Penjualan',
      REPORT_SHEETS.saleLines,
      salesLineRows,
    );
    addTable(workbook, 'Pemakaian Bahan', REPORT_SHEETS.usage, usageRows);
    addTable(workbook, 'Refund-Void', REPORT_SHEETS.financial, financialRows);
    addTable(
      workbook,
      'Pembelian',
      [
        'ID PO',
        'Nomor PO',
        'Status',
        'Waktu pesan UTC',
        'Perkiraan tiba UTC',
        'Diterima UTC',
        'Pemasok',
        'Bahan',
        'Kode bahan',
        'Jumlah dipesan',
        'Jumlah diterima',
        'Biaya/satuan Rp',
      ],
      purchaseRows,
    );
    addTable(
      workbook,
      'Hari Khusus',
      ['Tanggal lokal', 'Nama', 'Status buka', 'Catatan'],
      holidayRows,
    );
    addTable(
      workbook,
      'Biaya Operasional',
      ['Waktu UTC', 'Kategori', 'Deskripsi', 'Jumlah Rp', 'Kunci idempotensi'],
      expenseRows,
    );
    addTable(
      workbook,
      'Rekonsiliasi Stok',
      REPORT_SHEETS.reconciliation,
      reconciliationRows,
    );
    addTable(
      workbook,
      'Ketersediaan Menu',
      REPORT_SHEETS.availability,
      availabilityRows,
    );
    addTable(
      workbook,
      'Riwayat Harga',
      [
        'Kode menu',
        'Nama menu',
        'Harga dasar Rp',
        'Mulai UTC',
        'Selesai UTC',
        'Diskon %',
        'Kode promo',
        'Sumber',
      ],
      priceRows,
    );
    addTable(
      workbook,
      'Versi Resep',
      [
        'Kode menu',
        'Nama menu',
        'Versi',
        'Hash konten',
        'Mulai UTC',
        'Selesai UTC',
        'Sumber',
        'Kode bahan',
        'Nama bahan',
        'Satuan',
        'Takaran/menu',
        'Modifier IDs',
        'Biaya/unit Rp',
      ],
      recipeVersionRows,
    );

    const bytes = Buffer.from(await workbook.xlsx.writeBuffer());
    if (bytes.length > MAX_REPORT_BYTES) {
      throw new BadRequestException(
        `File laporan melebihi batas ${MAX_REPORT_BYTES / (1024 * 1024)} MB; tidak ada data yang dipotong.`,
      );
    }
    return bytes;
  }
}
