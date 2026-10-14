import {
  BadRequestException,
  ConflictException,
  Injectable,
} from '@nestjs/common';
import { createHash } from 'node:crypto';
import ExcelJS from 'exceljs';
import type { CellValue } from 'exceljs';
import type {
  MenuItemStatus,
  InventoryItemType,
  InventoryUnit,
  FulfillmentStatus,
  PaymentMethod,
  OrderFinancialEventType,
  StockMovementKind,
} from '../generated/prisma/enums.js';
import { Prisma } from '../generated/prisma/client.js';
import { PrismaService } from '../prisma/prisma.service.js';
import {
  StockUsageReportService,
  type ReportDateRange,
} from './stock-usage-report.service.js';

const FORMAT_VERSION = 'hallo-kafein-outlet-v8';
const PREVIOUS_NATIVE_FORMAT_VERSION = 'hallo-kafein-outlet-v7';
const PRE_ROUNDING_FORMAT_VERSION = 'hallo-kafein-outlet-v6';
const LEGACY_FORMAT_VERSION = 'hallo-kafein-outlet-v4';
const PREVIOUS_FORMAT_VERSION = 'hallo-kafein-outlet-v3';
const OLDEST_FORMAT_VERSION = 'hallo-kafein-outlet-v2';
const NO_RECIPE_COMPONENTS_VERSION = 'hallo-kafein-outlet-v5';
const INTEGER_COLUMNS = new Set([
  'price',
  'accent',
  'targetMarginPercent',
  'subtotalAmount',
  'discountAmount',
  'serviceCharge',
  'taxAmount',
  'roundingAdjustment',
  'totalAmount',
  'amountReceived',
  'changeAmount',
  'quantity',
  'unitPrice',
  'total',
  'hppSnapshot',
  'amount',
  'value',
  'menuQuantitySold',
  'movementCount',
  'orderCount',
]);
const DECIMAL_COLUMNS = new Set([
  'packageQuantity',
  'onHand',
  'reorderLevel',
  'averageUnitCost',
  'quantityPerMenu',
  'quantityUsed',
  'quantityDelta',
  'unitCostSnapshot',
  'usageCost',
  'valueDelta',
]);
const DATE_COLUMNS = new Set([
  'createdAt',
  'serverReceivedAt',
  'occurredAt',
  'startsAt',
  'endsAt',
]);
const BOOLEAN_COLUMNS = new Set(['inventoryTracked', 'isActive']);
const MAX_WORKBOOK_BYTES = 20 * 1024 * 1024;
const MAX_WORKBOOK_ROWS = 50000;
const MAX_ROWS_PER_SHEET = 20000;
const UUID =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const SCHEMAS: Record<string, string[]> = {
  Outlet: ['id', 'name', 'timezone'],
  Menu: [
    'id',
    'code',
    'name',
    'category',
    'description',
    'price',
    'status',
    'modifierGroups',
    'accent',
    'targetMarginPercent',
    'inventoryTracked',
  ],
  Inventory: [
    'id',
    'code',
    'name',
    'category',
    'nutrition',
    'baseUnit',
    'packageLabel',
    'packageQuantity',
    'onHand',
    'reorderLevel',
    'averageUnitCost',
    'isActive',
    'type',
  ],
  Recipes: ['id', 'name', 'menuCode'],
  RecipeLines: [
    'id',
    'recipeId',
    'menuCode',
    'inventoryCode',
    'modifierId',
    'quantity',
  ],
  RecipeComponents: ['id', 'recipeId', 'componentRecipeId', 'quantity'],
  Orders: [
    'id',
    'idempotencyKey',
    'createdAt',
    'serverReceivedAt',
    'discountPresetId',
    'discountSnapshot',
    'fulfillmentStatus',
    'paymentMethod',
    'currency',
    'subtotalAmount',
    'discountAmount',
    'serviceCharge',
    'taxAmount',
    'roundingAdjustment',
    'totalAmount',
    'amountReceived',
    'changeAmount',
  ],
  OrderLines: [
    'id',
    'orderId',
    'productCode',
    'menuItemId',
    'name',
    'quantity',
    'unitPrice',
    'total',
    'discountAmount',
    'options',
    'modifierIds',
    'recipeSnapshot',
    'categorySnapshot',
    'hppSnapshot',
    'createdAt',
  ],
  OrderStatusEvents: ['id', 'orderId', 'fromStatus', 'toStatus', 'occurredAt'],
  OrderFinancialEvents: [
    'id',
    'orderId',
    'type',
    'amount',
    'currency',
    'reason',
    'paymentMethod',
    'actorUserId',
    'idempotencyKey',
    'allocations',
    'occurredAt',
  ],
  DiscountPresets: [
    'id',
    'name',
    'type',
    'value',
    'startsAt',
    'endsAt',
    'isActive',
    'menuCodes',
  ],
  StockMovements: [
    'id',
    'inventoryCode',
    'kind',
    'quantityDelta',
    'unitCostSnapshot',
    'valueDelta',
    'idempotencyKey',
    'requestHash',
    'reason',
    'sourceReceiptId',
    'sourceOrderLineId',
    'createdAt',
  ],
};
const SCHEMAS_WITH_PRESETS = {
  Outlet: SCHEMAS.Outlet,
  Menu: SCHEMAS.Menu,
  Inventory: SCHEMAS.Inventory,
  Recipes: SCHEMAS.Recipes,
  RecipeLines: SCHEMAS.RecipeLines,
  RecipeComponents: SCHEMAS.RecipeComponents,
  Orders: SCHEMAS.Orders,
  OrderLines: SCHEMAS.OrderLines,
  OrderStatusEvents: SCHEMAS.OrderStatusEvents,
  OrderFinancialEvents: SCHEMAS.OrderFinancialEvents,
  DiscountPresets: SCHEMAS.DiscountPresets,
  StockMovements: SCHEMAS.StockMovements,
};
const SCHEMAS_V8 = {
  ...SCHEMAS_WITH_PRESETS,
  ModifierMenuOptions: [
    'menuCode',
    'groupId',
    'groupTitle',
    'required',
    'minSelections',
    'maxSelections',
    'modifierId',
    'modifierCode',
    'modifierName',
    'globalPriceAdjustment',
    'priceAdjustmentOverride',
    'isActive',
    'sortOrder',
  ],
};
const SHEET_NAMES = [...Object.keys(SCHEMAS_V8), '_meta'];
const SCHEMAS_V7_BASE = {
  ...SCHEMAS_WITH_PRESETS,
  Inventory: SCHEMAS.Inventory.filter((column) => column !== 'type'),
};
const SHEET_NAMES_V7_BASE = [...Object.keys(SCHEMAS_V7_BASE), '_meta'];
const SCHEMAS_V7 = {
  ...SCHEMAS_WITH_PRESETS,
  Inventory: SCHEMAS.Inventory.filter((column) => column !== 'type'),
};
const SHEET_NAMES_V7 = [...Object.keys(SCHEMAS_V7), '_meta'];
const SCHEMAS_V6 = Object.fromEntries(
  Object.entries(SCHEMAS_V7).map(([name, columns]) => [
    name,
    name === 'Orders'
      ? columns.filter((column) => column !== 'roundingAdjustment')
      : columns,
  ]),
);
const SHEET_NAMES_V6 = [...Object.keys(SCHEMAS_V6), '_meta'];
const SCHEMAS_V2: Record<string, string[]> = Object.fromEntries(
  Object.entries(SCHEMAS_V6)
    .filter(
      ([name]) => name !== 'DiscountPresets' && name !== 'RecipeComponents',
    )
    .map(([name, columns]) => [
      name,
      name === 'OrderLines'
        ? columns.filter((column) => column !== 'discountAmount')
        : columns,
    ]),
);
const SHEET_NAMES_V2 = [...Object.keys(SCHEMAS_V2), '_meta'];
const SCHEMAS_V3 = Object.fromEntries(
  Object.entries(SCHEMAS_V6).filter(
    ([name]) => name !== 'DiscountPresets' && name !== 'RecipeComponents',
  ),
);
const SHEET_NAMES_V3 = [...Object.keys(SCHEMAS_V3), '_meta'];
const SCHEMAS_V4 = Object.fromEntries(
  Object.entries(SCHEMAS_V6).filter(
    ([name]) => name !== 'RecipeComponents',
  ),
);
const SHEET_NAMES_V4 = [...Object.keys(SCHEMAS_V4), '_meta'];
type Row = Record<string, unknown>;
type Change<T extends Row = Row> = {
  action: 'add' | 'update';
  identity: string;
  values: T;
};
type RecipePlan = {
  sourceId: string;
  targetId: string;
  name: string;
  menuItemId: string | null;
  menuCode: string;
  action: 'add' | 'update' | 'unchanged';
  lines: Array<{
    sourceId: string;
    inventoryCode: string;
    inventoryItemId: string | null;
    modifierId: string;
    quantity: string;
    action: 'add' | 'update' | 'unchanged';
    existingId?: string;
  }>;
  components: Array<{
    sourceId: string;
    componentRecipeSourceId: string;
    componentRecipeTargetId: string;
    quantity: string;
    action: 'add' | 'update' | 'unchanged';
    existingId?: string;
  }>;
};
type OrderPlan = {
  sourceId: string;
  targetId: string;
  idempotencyKey: string;
  fingerprint: string;
  row: Row;
  lines: Row[];
  events: Row[];
  financialEvents: Row[];
};
type MovementPlan = {
  row: Row;
  targetId: string;
  idempotencyKey: string;
  fingerprint: string;
};
type Database = PrismaService | Prisma.TransactionClient;
type ImportPlan = {
  formatVersion: string;
  sourceOutletId: string;
  sourceOutletName: string;
  totalRows: number;
  menuChanges: Change[];
  inventoryChanges: Change[];
  presets: Array<{
    sourceId: string;
    targetId: string;
    name: string;
    type: 'PERCENT' | 'FIXED_AMOUNT';
    value: number;
    startsAt: Date;
    endsAt: Date;
    isActive: boolean;
    menuCodes: string[];
  }>;
  recipes: RecipePlan[];
  orders: OrderPlan[];
  movements: MovementPlan[];
  conflicts: string[];
  warnings: string[];
  unchanged: number;
  additions: number;
  updates: number;
};
const columnName = (index: number): string => {
  let name = '';
  while (index > 0) {
    index--;
    name = String.fromCharCode(65 + (index % 26)) + name;
    index = Math.floor(index / 26);
  }
  return name;
};
const jsonText = (value: unknown): string => JSON.stringify(value ?? null);
const jsonValue = (
  value: unknown,
  sheet: string,
  row: number,
  column: string,
): unknown => {
  if (typeof value !== 'string') return value;
  try {
    return JSON.parse(value) as unknown;
  } catch {
    throw new BadRequestException(
      `${sheet} row ${row}: ${column} is not valid JSON`,
    );
  }
};
const canonical = (value: unknown): unknown => {
  if (Array.isArray(value)) return value.map(canonical);
  if (value && typeof value === 'object' && !(value instanceof Date))
    return Object.fromEntries(
      Object.keys(value)
        .sort()
        .map((key) => [key, canonical((value as Row)[key])]),
    );
  return value instanceof Date ? value.toISOString() : value;
};
const fingerprint = (value: unknown): string =>
  createHash('sha256')
    .update(JSON.stringify(canonical(value)))
    .digest('hex');
const stableId = (
  sourceOutletId: string,
  destinationOutletId: string,
  sheet: string,
  sourceId: string,
  formatVersion = FORMAT_VERSION,
): string => {
  const bytes = createHash('sha256')
    .update(
      `${formatVersion}:${sourceOutletId}:${destinationOutletId}:${sheet}:${sourceId}`,
    )
    .digest()
    .subarray(0, 16);
  bytes[6] = (bytes[6] & 0x0f) | 0x50;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = bytes.toString('hex');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
};
const stableKey = (
  sourceOutletId: string,
  kind: string,
  sourceId: string,
): string =>
  `wb:v1:${kind}:${createHash('sha256').update(`${sourceOutletId}:${kind}:${sourceId}`).digest('hex')}`;
const dateValue = (
  value: unknown,
  sheet: string,
  row: number,
  field: string,
): Date => {
  const date =
    value instanceof Date
      ? new Date(value.getTime())
      : new Date(String(value ?? ''));
  if (!Number.isFinite(date.getTime()))
    throw new BadRequestException(`${sheet} row ${row}: invalid ${field}`);
  return date;
};
const decimalNumber = (value: unknown): number => {
  const result = Number(value);
  return Number.isFinite(result) ? result : 0;
};
const normalizedDecimal = (value: unknown, scale: number): string =>
  decimalNumber(value).toFixed(scale);
const decimalScale = (sheet: string, column: string): number | null => {
  if (
    column === 'quantity' &&
    ['RecipeLines', 'RecipeComponents'].includes(sheet)
  )
    return 3;
  if (column === 'quantity' && sheet === 'Orders') return null;
  if (DECIMAL_COLUMNS.has(column))
    return [
      'averageUnitCost',
      'unitCostSnapshot',
      'usageCost',
      'valueDelta',
    ].includes(column)
      ? 2
      : 3;
  return null;
};
const nativeRowValue = (
  sheet: string,
  column: string,
  value: unknown,
): unknown => {
  if (value == null || value === '') return null;
  if (DATE_COLUMNS.has(column)) return dateValue(value, sheet, 0, column);
  if (BOOLEAN_COLUMNS.has(column)) return value;
  if (
    column === 'quantity' &&
    ['RecipeLines', 'RecipeComponents'].includes(sheet)
  )
    return Number(value);
  if (column === 'quantity' && sheet === 'Orders') return Number(value);
  if (INTEGER_COLUMNS.has(column)) return Number(value);
  if (decimalScale(sheet, column) !== null) return Number(value);
  return value;
};
const legacyRowValue = (
  sheet: string,
  column: string,
  value: unknown,
): unknown => {
  if (value == null) return null;
  if (DATE_COLUMNS.has(column) && value instanceof Date)
    return value.toISOString();
  if (decimalScale(sheet, column) !== null)
    return normalizedDecimal(value, decimalScale(sheet, column)!);
  if (
    (INTEGER_COLUMNS.has(column) ||
      (column === 'quantity' && ['OrderLines', 'Orders'].includes(sheet))) &&
    typeof value === 'number'
  )
    return String(value);
  return value;
};
const nativeImportRowValue = (
  sheet: string,
  column: string,
  value: unknown,
): unknown => {
  const schemaColumns = SCHEMAS[sheet as keyof typeof SCHEMAS];
  const notInSchema = !schemaColumns?.includes(column);
  if (
    column === 'movementAtUtc' &&
    (value === null || value === undefined || value === '')
  )
    return value;
  if (value === null || value === undefined || value === '') {
    if (
      !notInSchema &&
      !NULLABLE_COLUMNS.has(column) &&
      !(sheet === 'OrderLines' && column === 'discountAmount')
    )
      throw new BadRequestException(`${sheet}: required ${column} is blank`);
    return value;
  }
  if (DATE_COLUMNS.has(column)) {
    if (!(value instanceof Date))
      throw new BadRequestException(
        `${sheet}: ${column} must be an Excel date cell`,
      );
    return dateValue(value, sheet, 0, column);
  }
  if (BOOLEAN_COLUMNS.has(column)) {
    if (typeof value !== 'boolean')
      throw new BadRequestException(
        `${sheet}: ${column} must be a boolean cell`,
      );
    return value;
  }
  if (decimalScale(sheet, column) !== null) {
    if (typeof value !== 'number' || !Number.isFinite(value))
      throw new BadRequestException(
        `${sheet}: ${column} must be a numeric decimal cell`,
      );
    return normalizedDecimal(value, decimalScale(sheet, column)!);
  }
  if (
    INTEGER_COLUMNS.has(column) ||
    (column === 'quantity' && ['OrderLines', 'Orders'].includes(sheet))
  ) {
    if (typeof value !== 'number' || !Number.isSafeInteger(value))
      throw new BadRequestException(
        `${sheet}: ${column} must be a safe integer cell`,
      );
    return String(value);
  }
  if (typeof value !== 'string')
    throw new BadRequestException(`${sheet}: ${column} must be a text cell`);
  return value;
};
const NULLABLE_COLUMNS = new Set([
  'category',
  'nutrition',
  'packageLabel',
  'packageQuantity',
  'serverReceivedAt',
  'discountPresetId',
  'discountSnapshot',
  'amountReceived',
  'changeAmount',
  'menuItemId',
  'discountAmount',
  'categorySnapshot',
  'hppSnapshot',
  'fromStatus',
  'paymentMethod',
  'actorUserId',
  'requestHash',
  'reason',
  'sourceReceiptId',
  'sourceOrderLineId',
  'orderId',
  'orderKey',
  'orderLineId',
  'menuCode',
  'menuName',
  'menuCategory',
  'menuQuantitySold',
  'quantityPerMenu',
  'inventoryNameAtSale',
]);
function formatSchema(version: string) {
  if (version === FORMAT_VERSION)
    return { schemas: SCHEMAS_V8, sheets: SHEET_NAMES, native: true };
  if (version === PREVIOUS_NATIVE_FORMAT_VERSION)
    return { schemas: SCHEMAS_V7_BASE, sheets: SHEET_NAMES_V7_BASE, native: true };
  if (version === PRE_ROUNDING_FORMAT_VERSION)
    return {
      schemas: SCHEMAS_V6,
      sheets: SHEET_NAMES_V6,
      native: true,
    };
  if (version === NO_RECIPE_COMPONENTS_VERSION)
    return { schemas: SCHEMAS_V4, sheets: SHEET_NAMES_V4, native: true };
  if (version === LEGACY_FORMAT_VERSION)
    return { schemas: SCHEMAS_V4, sheets: SHEET_NAMES_V4, native: false };
  if (version === PREVIOUS_FORMAT_VERSION)
    return { schemas: SCHEMAS_V3, sheets: SHEET_NAMES_V3, native: false };
  if (version === OLDEST_FORMAT_VERSION)
    return { schemas: SCHEMAS_V2, sheets: SHEET_NAMES_V2, native: false };
  return null;
}
function remapFinancialAllocations(
  value: unknown,
  sourceOutletId: string,
  destinationOutletId: string,
  formatVersion: string,
): Prisma.InputJsonValue {
  if (!Array.isArray(value)) return [];
  return value.map((allocation) => {
    if (
      !allocation ||
      typeof allocation !== 'object' ||
      Array.isArray(allocation)
    )
      return allocation as Prisma.InputJsonValue;
    const row = allocation as Row;
    return typeof row.orderLineId === 'string' && UUID.test(row.orderLineId)
      ? ({
          ...row,
          orderLineId: stableId(
            sourceOutletId,
            destinationOutletId,
            'OrderLines',
            row.orderLineId,
            formatVersion,
          ),
        } as Prisma.InputJsonObject)
      : (row as Prisma.InputJsonObject);
  });
}
function receiptNote(row: Row): string | null {
  const note = [
    row.sourceReceiptId
      ? `Source receipt ${String(row.sourceReceiptId)} (supplier/receipt relation excluded)`
      : '',
    row.sourceOrderLineId
      ? `Source order line ${String(row.sourceOrderLineId)} (relation not recreated)`
      : '',
    String(row.reason ?? '').trim(),
  ]
    .filter(Boolean)
    .join('; ');
  return note ? note.slice(0, 300) : null;
}
function cellValue(value: CellValue | null | undefined): unknown {
  if (value == null) return null;
  if (value instanceof Date) return value;
  if (typeof value === 'object' && 'formula' in value)
    return { __formula: true };
  if (
    typeof value === 'object' &&
    'text' in value &&
    typeof value.text === 'string'
  )
    return value.text;
  if (typeof value === 'object' && 'hyperlink' in value)
    throw new BadRequestException(
      'Hyperlink cells are not accepted in a data workbook',
    );
  if (typeof value === 'object' && 'richText' in value)
    return value.richText.map((part) => part.text).join('');
  return value;
}
function assertZipExpansionWithinLimit(bytes: Buffer): void {
  const end = Math.max(0, bytes.length - 65557);
  let eocd = -1;
  for (let offset = bytes.length - 22; offset >= end; offset--)
    if (bytes.readUInt32LE(offset) === 0x06054b50) {
      eocd = offset;
      break;
    }
  if (eocd < 0)
    throw new BadRequestException('File is not a readable .xlsx workbook');
  const entries = bytes.readUInt16LE(eocd + 10);
  const centralOffset = bytes.readUInt32LE(eocd + 16);
  if (entries > 256 || centralOffset >= bytes.length)
    throw new BadRequestException('Workbook archive exceeds safe limits');
  let offset = centralOffset;
  let uncompressedTotal = 0;
  for (let index = 0; index < entries; index++) {
    if (offset + 46 > bytes.length || bytes.readUInt32LE(offset) !== 0x02014b50)
      throw new BadRequestException('Workbook archive is malformed');
    const compressedSize = bytes.readUInt32LE(offset + 20);
    const uncompressedSize = bytes.readUInt32LE(offset + 24);
    const nameLength = bytes.readUInt16LE(offset + 28);
    const extraLength = bytes.readUInt16LE(offset + 30);
    const commentLength = bytes.readUInt16LE(offset + 32);
    const diskStart = bytes.readUInt16LE(offset + 34);
    if (
      diskStart !== 0 ||
      compressedSize === 0xffffffff ||
      uncompressedSize === 0xffffffff
    )
      throw new BadRequestException(
        'Workbook archive uses unsupported ZIP extensions',
      );
    uncompressedTotal += uncompressedSize;
    if (uncompressedTotal > 100 * 1024 * 1024)
      throw new BadRequestException(
        'Workbook expands beyond the 100 MB safety limit',
      );
    if (
      uncompressedSize > 1024 * 1024 &&
      compressedSize > 0 &&
      uncompressedSize / compressedSize > 100
    )
      throw new BadRequestException('Workbook has an unsafe compression ratio');
    offset += 46 + nameLength + extraLength + commentLength;
  }
  if (offset > bytes.length)
    throw new BadRequestException('Workbook archive is malformed');
}
@Injectable()
export class WorkbookService {
  constructor(private readonly prisma: PrismaService) {}
  async exportOutlet(outletId: string): Promise<Buffer> {
    const [
      outlet,
      menus,
      inventory,
      recipes,
      orders,
      movements,
      discountPresets,
      modifierMappings,
    ] = await Promise.all([
      this.prisma.outlet.findUniqueOrThrow({ where: { id: outletId } }),
      this.prisma.menuItem.findMany({
        where: { outletId },
        orderBy: { code: 'asc' },
      }),
      this.prisma.inventoryItem.findMany({
        where: { outletId },
        orderBy: { code: 'asc' },
      }),
      this.prisma.inventoryRecipe.findMany({
        where: { outletId },
        include: {
          menuItem: true,
          lines: { include: { inventoryItem: true } },
          components: true,
        },
        orderBy: { id: 'asc' },
      }),
      this.prisma.order.findMany({
        where: { outletId },
        include: { lines: true, statusEvents: true, financialEvents: true },
        orderBy: { createdAt: 'asc' },
      }),
      this.prisma.stockMovement.findMany({
        where: { outletId },
        include: { inventoryItem: true },
        orderBy: { createdAt: 'asc' },
      }),
      this.prisma.discountPreset.findMany({
        where: { outletId },
        include: { menuItems: { include: { menuItem: true } } },
        orderBy: [{ startsAt: 'asc' }, { id: 'asc' }],
      }),
      this.prisma.menuModifierGroup.findMany({
        where: { outletId },
        include: {
          menuItem: { select: { code: true } },
          group: { select: { id: true, title: true } },
          options: {
            include: { modifier: { select: { id: true, code: true, name: true, priceAdjustment: true } } },
            orderBy: { sortOrder: 'asc' },
          },
        },
        orderBy: [{ menuItem: { code: 'asc' } }, { sortOrder: 'asc' }],
      }),
    ]);
    const rowCounts = {
      Outlet: 1,
      Menu: menus.length,
      Inventory: inventory.length,
      Recipes: recipes.length,
      RecipeLines: recipes.reduce(
        (sum, recipe) => sum + recipe.lines.length,
        0,
      ),
      RecipeComponents: recipes.reduce(
        (sum, recipe) => sum + recipe.components.length,
        0,
      ),
      Orders: orders.length,
      OrderLines: orders.reduce((sum, order) => sum + order.lines.length, 0),
      OrderStatusEvents: orders.reduce(
        (sum, order) => sum + order.statusEvents.length,
        0,
      ),
      OrderFinancialEvents: orders.reduce(
        (sum, order) => sum + order.financialEvents.length,
        0,
      ),
      StockMovements: movements.length,
      DiscountPresets: discountPresets.length,
      ModifierMenuOptions: modifierMappings.reduce(
        (sum, mapping) => sum + mapping.options.length,
        0,
      ),
    };
    const tooLarge = Object.entries(rowCounts).find(
      ([, count]) => count > MAX_ROWS_PER_SHEET,
    );
    if (tooLarge)
      throw new BadRequestException(
        `Outlet export exceeds ${MAX_ROWS_PER_SHEET} rows in ${tooLarge[0]}`,
      );
    if (
      Object.values(rowCounts).reduce((sum, count) => sum + count, 0) >
      MAX_WORKBOOK_ROWS
    )
      throw new BadRequestException(
        `Outlet export exceeds ${MAX_WORKBOOK_ROWS} total rows`,
      );
    const workbook = new ExcelJS.Workbook();
    workbook.creator = 'Hallo.Kafein POS';
    workbook.subject = `Outlet ${outlet.id} data backup`;
    workbook.properties.date1904 = false;
    for (const [name, columns] of Object.entries(SCHEMAS_V8)) {
      const sheet = workbook.addWorksheet(name);
      sheet.addRow(columns);
      sheet.getRow(1).font = { bold: true };
      sheet.views = [{ state: 'frozen', ySplit: 1 }];
      sheet.autoFilter = { from: 'A1', to: `${columnName(columns.length)}1` };
      columns.forEach((column, index) => {
        sheet.getColumn(index + 1).width = Math.min(
          Math.max(column.length + 3, 14),
          34,
        );
      });
    }
    const add = (name: string, row: Row) => {
      const columns = SCHEMAS[name];
      workbook.getWorksheet(name)!.addRow(
        columns.map((column) => {
          const value = row[column];
          return nativeRowValue(name, column, value);
        }),
      );
    };
    add('Outlet', {
      id: outlet.id,
      name: outlet.name,
      timezone: outlet.timezone,
    });
    for (const preset of discountPresets)
      add('DiscountPresets', {
        id: preset.id,
        name: preset.name,
        type: preset.type,
        value: preset.value,
        startsAt: preset.startsAt,
        endsAt: preset.endsAt,
        isActive: preset.isActive,
        menuCodes: jsonText(
          preset.menuItems.map(({ menuItem }) => menuItem.code).sort(),
        ),
      });
    for (const row of menus)
      add('Menu', {
        id: row.id,
        code: row.code,
        name: row.name,
        category: row.category,
        description: row.description,
        price: row.price,
        status: row.status as MenuItemStatus,
        modifierGroups: jsonText(row.modifierGroups),
        accent: row.accent,
        targetMarginPercent: row.targetMarginPercent,
        inventoryTracked: row.inventoryTracked,
      });
    for (const mapping of modifierMappings)
      for (const option of mapping.options)
        add('ModifierMenuOptions', {
          menuCode: mapping.menuItem.code,
          groupId: mapping.group.id,
          groupTitle: mapping.group.title,
          required: mapping.required,
          minSelections: mapping.minSelections,
          maxSelections: mapping.maxSelections,
          modifierId: option.modifier.id,
          modifierCode: option.modifier.code,
          modifierName: option.modifier.name,
          globalPriceAdjustment: option.modifier.priceAdjustment,
          priceAdjustmentOverride: option.priceAdjustmentOverride,
          isActive: option.isActive,
          sortOrder: option.sortOrder,
        });
    for (const row of inventory)
      add('Inventory', {
        id: row.id,
        code: row.code,
        name: row.name,
        category: row.category ?? '',
        nutrition: row.nutrition === null ? '' : jsonText(row.nutrition),
        baseUnit: row.baseUnit as InventoryUnit,
        packageLabel: row.packageLabel ?? '',
        packageQuantity: row.packageQuantity?.toNumber() ?? null,
        onHand: row.onHand.toNumber(),
        reorderLevel: row.reorderLevel.toNumber(),
        averageUnitCost: row.averageUnitCost.toNumber(),
        isActive: row.isActive,
        type: row.type,
      });
    for (const row of recipes) {

      add('Recipes', {
        id: row.id,
        name: row.name,
        menuCode: row.menuItem?.code ?? '',
      });
      for (const line of row.lines)
        add('RecipeLines', {
          id: line.id,
          recipeId: row.id,
          menuCode: row.menuItem?.code ?? '',
          inventoryCode: line.inventoryItem.code,
          modifierId: line.modifierId,
          quantity: line.quantity.toString(),
        });
      for (const component of row.components)
        add('RecipeComponents', {
          id: component.id,
          recipeId: row.id,
          componentRecipeId: component.componentRecipeId,
          quantity: component.quantity.toNumber(),
        });
    }
    for (const row of orders) {
      add('Orders', {
        id: row.id,
        idempotencyKey: row.idempotencyKey,
        createdAt: row.createdAt,
        serverReceivedAt: row.serverReceivedAt,
        discountPresetId: row.discountPresetId ?? '',
        discountSnapshot: jsonText(row.discountSnapshot),
        fulfillmentStatus: row.fulfillmentStatus,
        paymentMethod: row.paymentMethod,
        currency: row.currency,
        subtotalAmount: row.subtotalAmount,
        discountAmount: row.discountAmount,
        serviceCharge: row.serviceCharge,
        taxAmount: row.taxAmount,
        roundingAdjustment: row.roundingAdjustment ?? 0,
        totalAmount: row.totalAmount,
        amountReceived: row.amountReceived,
        changeAmount: row.changeAmount,
      });
      for (const line of row.lines)
        add('OrderLines', {
          id: line.id,
          orderId: row.id,
          productCode: line.productId,
          menuItemId: line.menuItemId,
          name: line.name,
          quantity: line.quantity,
          unitPrice: line.unitPrice,
          total: line.total,
          discountAmount: line.discountAmount,
          options: jsonText(line.options),
          modifierIds: jsonText(line.modifierIds),
          recipeSnapshot: jsonText(line.recipeSnapshot),
          categorySnapshot: line.categorySnapshot ?? '',
          hppSnapshot: line.hppSnapshot,
          createdAt: line.createdAt,
        });
      for (const event of row.financialEvents)
        add('OrderFinancialEvents', {
          id: event.id,
          orderId: row.id,
          type: event.type as OrderFinancialEventType,
          amount: event.amount,
          currency: event.currency ?? 'IDR',
          reason: event.reason,
          paymentMethod: event.paymentMethod ?? '',
          actorUserId: event.actorUserId ?? '',
          idempotencyKey: event.idempotencyKey,
          allocations: jsonText(event.allocations),
          occurredAt: event.occurredAt,
        });
      for (const event of row.statusEvents)
        add('OrderStatusEvents', {
          id: event.id,
          orderId: row.id,
          fromStatus: event.fromStatus,
          toStatus: event.toStatus,
          occurredAt: event.occurredAt,
        });
    }
    for (const row of movements)
      add('StockMovements', {
        id: row.id,
        inventoryCode: row.inventoryItem.code,
        kind: row.kind,
        quantityDelta: row.quantityDelta.toNumber(),
        unitCostSnapshot: row.unitCostSnapshot.toNumber(),
        valueDelta: row.valueDelta.toNumber(),
        idempotencyKey: row.idempotencyKey,
        requestHash: row.requestHash ?? '',
        reason: row.reason ?? '',
        sourceReceiptId: row.goodsReceiptId ?? '',
        sourceOrderLineId: row.orderLineId ?? '',
        createdAt: row.createdAt,
      });
    const meta = workbook.addWorksheet('_meta');
    meta.addRow(['format', FORMAT_VERSION]);
    meta.addRow(['sourceOutletId', outlet.id]);
    meta.addRow(['sourceOutletName', outlet.name]);
    meta.addRow(['exportedAt', new Date().toISOString()]);
    meta.addRow([
      'timestampConvention',
      'Date cells are UTC instants; Excel cells do not carry a timezone.',
    ]);
    meta.addRow([
      'importPolicy',
      'Destination is the authenticated session outlet. Imports only add/update; they never delete. Existing transaction history is immutable.',
    ]);
    meta.addRow([
      'supplierPolicy',
      'Supplier accounts and records are excluded. Receipt source identifiers are preserved as text only; supplier and receipt relations are not recreated.',
    ]);
    meta.addRow([
      'inventoryPolicy',
      'Inventory sheet is the stock/cost snapshot. Imported movement history is informational and does not replay stock deltas.',
    ]);
    meta.state = 'veryHidden';
    return Buffer.from(await workbook.xlsx.writeBuffer());
  }
  async exportStockUsageReport(
    outletId: string,
    range: ReportDateRange = {},
  ): Promise<Buffer> {
    return new StockUsageReportService(this.prisma).export(outletId, range);
  }

  async validateImport(outletId: string, bytes: Buffer) {
    const plan = await this.buildImportPlan(outletId, bytes, this.prisma);
    return this.preview(plan);
  }
  async importOutlet(outletId: string, bytes: Buffer) {
    return this.prisma.$transaction(
      async (tx) => {
        const plan = await this.buildImportPlan(outletId, bytes, tx);
        if (plan.conflicts.length)
          throw new ConflictException({
            message: 'Workbook contains conflicts. Nothing was imported.',
            conflicts: plan.conflicts,
            unchanged: plan.unchanged,
            warnings: plan.warnings,
          });
        const inventoryChanges = plan.inventoryChanges;
        for (const change of plan.menuChanges) {
          const row = change.values;
          await tx.menuItem.upsert({
            where: { outletId_code: { outletId, code: String(row.code) } },
            create: {
              outletId,
              code: String(row.code),
              name: String(row.name),
              category: String(row.category),
              description: String(row.description),
              price: new Prisma.Decimal(String(row.price)),
              status: row.status as MenuItemStatus,
              modifierGroups: row.modifierGroups as Prisma.InputJsonValue,
              accent: Number(row.accent),
              targetMarginPercent: Number(row.targetMarginPercent),
              inventoryTracked: Boolean(row.inventoryTracked),
            },
            update: {
              name: String(row.name),
              category: String(row.category),
              description: String(row.description),
              price: new Prisma.Decimal(String(row.price)),
              status: row.status as MenuItemStatus,
              modifierGroups: row.modifierGroups as Prisma.InputJsonValue,
              accent: Number(row.accent),
              targetMarginPercent: Number(row.targetMarginPercent),
              inventoryTracked: Boolean(row.inventoryTracked),
            },
          });
        }
        for (const change of inventoryChanges) {
          const row = change.values;
          const existing = await tx.inventoryItem.findFirst({
            where: { outletId, code: String(row.code) },
          });
          if (!existing) {
            await tx.inventoryItem.create({
              data: {
                outletId,
                code: String(row.code),
                name: String(row.name),
                category: row.category === '' ? null : String(row.category),
                nutrition:
                  row.nutrition === null ? Prisma.JsonNull : row.nutrition,
                baseUnit: row.baseUnit as InventoryUnit,
                packageLabel:
                  row.packageLabel === '' ? null : String(row.packageLabel),
                packageQuantity:
                  row.packageQuantity === ''
                    ? null
                    : new Prisma.Decimal(String(row.packageQuantity)),
                onHand: new Prisma.Decimal(String(row.onHand)),
                reorderLevel: new Prisma.Decimal(String(row.reorderLevel)),
                averageUnitCost: new Prisma.Decimal(
                  String(row.averageUnitCost),
                ),
                isActive: Boolean(row.isActive),
                type: (row.type || 'UNCATEGORIZED') as InventoryItemType,
              },
            });
          } else {
            await tx.inventoryItem.update({
              where: { id: existing.id },
              data: {
                name: String(row.name),
                category: row.category === '' ? null : String(row.category),
                nutrition:
                  row.nutrition === null ? Prisma.JsonNull : row.nutrition,
                baseUnit: row.baseUnit as InventoryUnit,
                packageLabel:
                  row.packageLabel === '' ? null : String(row.packageLabel),
                packageQuantity:
                  row.packageQuantity === ''
                    ? null
                    : new Prisma.Decimal(String(row.packageQuantity)),
                reorderLevel: new Prisma.Decimal(String(row.reorderLevel)),
                isActive: Boolean(row.isActive),
                type: (row.type || 'UNCATEGORIZED') as InventoryItemType,
              },
            });
          }
        }
        for (const preset of plan.presets) {
          const menuIds = preset.menuCodes.length
            ? await tx.menuItem.findMany({
                where: {
                  outletId,
                  code: { in: preset.menuCodes },
                  status: 'ACTIVE',
                },
                select: { id: true, code: true },
              })
            : [];
          if (menuIds.length !== preset.menuCodes.length)
            throw new ConflictException(
              'Discount preset menu selection changed during import; no changes were committed.',
            );
          await tx.discountPreset.create({
            data: {
              id: preset.targetId,
              outletId,
              name: preset.name,
              type: preset.type,
              value: preset.value,
              startsAt: preset.startsAt,
              endsAt: preset.endsAt,
              isActive: preset.isActive,
              menuItems: menuIds.length
                ? {
                    create: menuIds.map((menu) => ({
                      outletId,
                      menuItemId: menu.id,
                    })),
                  }
                : undefined,
            },
          });
        }
        const inventoryByCode = new Map(
          (await tx.inventoryItem.findMany({ where: { outletId } })).map(
            (item) => [item.code, item],
          ),
        );
        const menuByCode = new Map(
          (await tx.menuItem.findMany({ where: { outletId } })).map((item) => [
            item.code,
            item,
          ]),
        );
        for (const recipe of plan.recipes) {
          const recipeMenuItemId = recipe.menuCode
            ? (menuByCode.get(recipe.menuCode)?.id ?? null)
            : null;
          if (
            recipe.action !== 'unchanged' ||
            recipeMenuItemId !== recipe.menuItemId
          ) {
            await tx.inventoryRecipe.upsert({
              where: { id: recipe.targetId },
              create: {
                id: recipe.targetId,
                outletId,
                name: recipe.name,
                menuItemId: recipeMenuItemId,
              },
              update: { name: recipe.name, menuItemId: recipeMenuItemId },
            });
          }
          for (const component of recipe.components) {
            if (component.action === 'unchanged') continue;
            const data = {
              outletId,
              recipeId: recipe.targetId,
              componentRecipeId: component.componentRecipeTargetId,
              quantity: new Prisma.Decimal(component.quantity),
            };
            if (component.action === 'add') {
              await tx.recipeComponent.create({
                data: {
                  ...data,
                  id: stableId(
                    plan.sourceOutletId,
                    outletId,
                    'RecipeComponents',
                    component.sourceId,
                    plan.formatVersion,
                  ),
                },
              });
            } else {
              await tx.recipeComponent.update({
                where: { id: component.existingId },
                data: { quantity: data.quantity },
              });
            }
          }
          for (const line of recipe.lines) {
            if (line.action === 'unchanged') continue;
            const inventoryItemId = inventoryByCode.get(line.inventoryCode)?.id;
            if (!inventoryItemId)
              throw new ConflictException(
                `Inventory ${line.inventoryCode} disappeared during import; no changes were committed.`,
              );
            const data = {
              outletId,
              recipeId: recipe.targetId,
              menuItemId: recipeMenuItemId,
              inventoryItemId,
              modifierId: line.modifierId,
              quantity: new Prisma.Decimal(line.quantity),
            };
            if (line.action === 'add')
              await tx.recipeLine.create({
                data: {
                  ...data,
                  id: stableId(
                    plan.sourceOutletId,
                    outletId,
                    'RecipeLines',
                    line.sourceId,
                    plan.formatVersion,
                  ),
                },
              });
            else
              await tx.recipeLine.update({
                where: { id: line.existingId },
                data: { quantity: data.quantity },
              });
          }
          if (recipeMenuItemId && recipe.lines.length > 0) {
            const linkedMenu = [...menuByCode.values()].find(
              (menu) => menu.id === recipeMenuItemId,
            );
            if (linkedMenu)
              await tx.menuItem.update({
                where: { id: linkedMenu.id },
                data: { inventoryTracked: true },
              });
          }
        }
        for (const order of plan.orders) {
          await tx.order.create({
            data: {
              id: order.targetId,
              outletId,
              idempotencyKey: order.idempotencyKey,
              idempotencyHash: order.fingerprint,
              fulfillmentStatus: order.row
                .fulfillmentStatus as FulfillmentStatus,
              paymentMethod: order.row.paymentMethod as PaymentMethod,
              channel: 'UNKNOWN',
              timezoneSnapshot: 'Asia/Jakarta',
              localDay: dateValue(order.row.createdAt, 'Orders', 0, 'createdAt')
                .toISOString()
                .slice(0, 10),
              localHour: dateValue(
                order.row.createdAt,
                'Orders',
                0,
                'createdAt',
              ).getUTCHours(),
              currency: String(order.row.currency),
              discountPresetId: null,
              discountSnapshot:
                order.row.discountSnapshot == null ||
                order.row.discountSnapshot === ''
                  ? Prisma.JsonNull
                  : order.row.discountSnapshot,
              serverReceivedAt:
                order.row.serverReceivedAt === null ||
                order.row.serverReceivedAt === ''
                  ? null
                  : dateValue(
                      order.row.serverReceivedAt,
                      'Orders',
                      0,
                      'serverReceivedAt',
                    ),
              subtotalAmount: Number(order.row.subtotalAmount),
              discountAmount: Number(order.row.discountAmount),
              serviceCharge: Number(order.row.serviceCharge),
              taxAmount: Number(order.row.taxAmount),
              roundingAdjustment: Number(order.row.roundingAdjustment ?? 0),
              totalAmount: Number(order.row.totalAmount),
              amountReceived:
                order.row.amountReceived === null ||
                order.row.amountReceived === ''
                  ? null
                  : Number(order.row.amountReceived),
              changeAmount:
                order.row.changeAmount === null || order.row.changeAmount === ''
                  ? null
                  : Number(order.row.changeAmount),
              createdById: null,
              createdAt: dateValue(
                order.row.createdAt,
                'Orders',
                0,
                'createdAt',
              ),
              lines: {
                create: order.lines.map((line) => {
                  const menu = menuByCode.get(String(line.productCode));
                  return {
                    id: stableId(
                      plan.sourceOutletId,
                      outletId,
                      'OrderLines',
                      String(line.id),
                      plan.formatVersion,
                    ),
                    outletId,
                    productId: String(line.productCode),
                    menuItemId: menu?.id ?? null,
                    name: String(line.name),
                    quantity: Number(line.quantity),
                    unitPrice: Number(line.unitPrice),
                    total: Number(line.total),
                    discountAmount:
                      line.discountAmount === null || line.discountAmount === ''
                        ? null
                        : Number(line.discountAmount),
                    options: line.options as Prisma.InputJsonValue,
                    modifierIds: line.modifierIds as Prisma.InputJsonValue,
                    recipeSnapshot:
                      line.recipeSnapshot as Prisma.InputJsonValue,
                    categorySnapshot:
                      line.categorySnapshot === ''
                        ? null
                        : String(line.categorySnapshot),
                    hppSnapshot:
                      line.hppSnapshot === null || line.hppSnapshot === ''
                        ? null
                        : Number(line.hppSnapshot),
                    menuPriceSnapshot: Number(line.unitPrice),
                    modifierIdsSnapshot:
                      line.modifierIds as Prisma.InputJsonValue,
                    discountSnapshot: Prisma.JsonNull,
                    taxSnapshot: 0,
                    promoCodeSnapshot: null,
                    modifierPriceSnapshot: 0,
                    modifierSnapshot: Prisma.JsonNull,
                    createdAt: dateValue(
                      line.createdAt,
                      'OrderLines',
                      0,
                      'createdAt',
                    ),
                  };
                }),
              },
              statusEvents: {
                create: order.events.map((event) => ({
                  id: stableId(
                    plan.sourceOutletId,
                    outletId,
                    'OrderStatusEvents',
                    String(event.id),
                    plan.formatVersion,
                  ),
                  outletId,
                  outlet: { connect: { id: outletId } },
                  actorUserId: null,
                  fromStatus:
                    event.fromStatus === ''
                      ? null
                      : (event.fromStatus as FulfillmentStatus | null),
                  toStatus: event.toStatus as FulfillmentStatus,
                  occurredAt: dateValue(
                    event.occurredAt,
                    'OrderStatusEvents',
                    0,
                    'occurredAt',
                  ),
                })),
              },
            },
          });
          for (const event of order.financialEvents) {
            await tx.orderFinancialEvent.create({
              data: {
                id: stableId(
                  plan.sourceOutletId,
                  outletId,
                  'OrderFinancialEvents',
                  String(event.id),
                  plan.formatVersion,
                ),
                outletId,
                orderId: order.targetId,
                sourceActorUserId:
                  event.actorUserId === '' || event.actorUserId == null
                    ? null
                    : String(event.actorUserId),
                type: event.type as OrderFinancialEventType,
                amount: Number(event.amount),
                currency: String(event.currency),
                reason: String(event.reason),
                paymentMethod:
                  event.paymentMethod === ''
                    ? null
                    : (event.paymentMethod as PaymentMethod),
                idempotencyKey: stableKey(
                  plan.sourceOutletId,
                  'financial-event',
                  String(event.id),
                ),
                allocations: remapFinancialAllocations(
                  event.allocations,
                  plan.sourceOutletId,
                  outletId,
                  plan.formatVersion,
                ) as Prisma.InputJsonValue,
                occurredAt: dateValue(
                  event.occurredAt,
                  'OrderFinancialEvents',
                  0,
                  'occurredAt',
                ),
              },
            });
          }
        }
        for (const movement of plan.movements) {
          const row = movement.row;
          const item = inventoryByCode.get(String(row.inventoryCode));
          await tx.stockMovement.create({
            data: {
              id: movement.targetId,
              outletId,
              inventoryItemId: item!.id,
              kind: row.kind as StockMovementKind,
              quantityDelta: new Prisma.Decimal(String(row.quantityDelta)),
              unitCostSnapshot: new Prisma.Decimal(
                String(row.unitCostSnapshot),
              ),
              valueDelta: new Prisma.Decimal(String(row.valueDelta)),
              idempotencyKey: movement.idempotencyKey,
              requestHash: String(row.requestHash ?? '').trim() || null,
              reason: receiptNote(row),
              goodsReceiptId: null,
              orderLineId: null,
              createdById: null,
              createdAt: dateValue(
                row.createdAt,
                'StockMovements',
                0,
                'createdAt',
              ),
            },
          });
        }
        return {
          imported: plan.additions + plan.updates,
          additions: plan.additions,
          updates: plan.updates,
          unchanged: plan.unchanged,
          warnings: plan.warnings,
        };
      },
      {
        timeout: 120000,
        isolationLevel: Prisma.TransactionIsolationLevel.Serializable,
      },
    );
  }
  private preview(plan: ImportPlan) {
    return {
      format: plan.formatVersion,
      sourceOutletId: plan.sourceOutletId,
      sourceOutletName: plan.sourceOutletName,
      rows: plan.totalRows,
      additions: plan.additions,
      updates: plan.updates,
      unchanged: plan.unchanged,
      conflicts: plan.conflicts,
      warnings: plan.warnings,
      safeToImport: plan.conflicts.length === 0,
    };
  }
  private async buildImportPlan(
    outletId: string,
    bytes: Buffer,
    db: Database,
  ): Promise<ImportPlan> {
    if (bytes.length === 0 || bytes.length > MAX_WORKBOOK_BYTES)
      throw new BadRequestException(
        'Workbook must be between 1 byte and 20 MB',
      );
    let workbook;
    assertZipExpansionWithinLimit(bytes);
    try {
      workbook = new ExcelJS.Workbook();
      await workbook.xlsx.load(Buffer.from(bytes) as never);
    } catch {
      throw new BadRequestException('File is not a readable .xlsx workbook');
    }
    const meta = workbook.getWorksheet('_meta');
    const reportSheets = [
      'Ringkasan',
      'Bahan Baku',
      'Resep Menu',
      'Penjualan',
      'Rincian Penjualan',
      'Pemakaian Bahan',
      'Refund-Void',
    ];
    if (
      reportSheets.every((name) => workbook.getWorksheet(name)) ||
      workbook.getWorksheet('_report_meta') ||
      workbook.getWorksheet('PemakaianDetail') ||
      workbook.getWorksheet('RekapPemakaianHarian') ||
      workbook.getWorksheet('KamusData')
    )
      throw new BadRequestException(
        'File laporan stok bersifat baca saja dan tidak dapat diimpor sebagai backup outlet.',
      );
    if (!meta)
      throw new BadRequestException(
        'Workbook contains missing or unsupported sheets',
      );
    const formatVersion = meta.getCell('B1').text;
    const selectedFormat = formatSchema(formatVersion);
    const schemas = selectedFormat?.schemas;
    const sheetNames = selectedFormat?.sheets;
    if (
      !schemas ||
      !sheetNames ||
      workbook.worksheets.length !== sheetNames.length ||
      sheetNames.some((name) => !workbook.getWorksheet(name))
    ) {
      throw new BadRequestException(
        'Workbook contains missing or unsupported sheets',
      );
    }
    if (meta.rowCount > 9 || meta.columnCount > 2)
      throw new BadRequestException(
        'Workbook metadata sheet exceeds allowed bounds',
      );
    if (
      meta.getCell('B1').type === ExcelJS.ValueType.Formula ||
      meta.getCell('B2').type === ExcelJS.ValueType.Formula ||
      !schemas
    )
      throw new BadRequestException('Unsupported workbook format/version');
    const sourceOutletId = meta.getCell('B2').text;
    const sourceOutletName = meta.getCell('B3').text.trim();
    if (
      !UUID.test(sourceOutletId) ||
      !sourceOutletName ||
      sourceOutletName.length > 200
    )
      throw new BadRequestException(
        'Workbook source outlet metadata is invalid',
      );
    for (const address of ['B1', 'B2', 'B3']) {
      if (meta.getCell(address).type === ExcelJS.ValueType.Formula)
        throw new BadRequestException(
          'Workbook metadata formulas are not accepted',
        );
    }
    const outlet = await db.outlet.findUnique({ where: { id: outletId } });
    if (!outlet)
      throw new BadRequestException('Authenticated outlet does not exist');
    if (sourceOutletId === outletId)
      throw new BadRequestException(
        'Cannot import a workbook back into its source outlet',
      );
    if (
      selectedFormat.native &&
      meta.getCell('B5').text !==
        'Date cells are UTC instants; Excel cells do not carry a timezone.'
    )
      throw new BadRequestException(
        'Backup v4 timestamp convention is missing or unsupported',
      );
    const rows = new Map<string, Row[]>();
    let totalRows = 0;
    for (const [name, columns] of Object.entries(schemas)) {
      const sheet = workbook.getWorksheet(name)!;
      if (
        sheet.columnCount !== columns.length ||
        sheet.rowCount - 1 > MAX_ROWS_PER_SHEET
      )
        throw new BadRequestException(`${name} has an unexpected size`);
      const headers = sheet.getRow(1).values as unknown[];
      if (
        columns.some(
          (column, index) => String(headers[index + 1] ?? '') !== column,
        )
      )
        throw new BadRequestException(`Unexpected columns in ${name}`);
      const collected: Row[] = [];
      sheet.eachRow((row, rowNumber) => {
        if (rowNumber === 1) return;
        const values: unknown[] = [];
        for (let index = 0; index < columns.length; index++) {
          const cell = row.getCell(index + 1);
          if (cell.type === ExcelJS.ValueType.Formula)
            throw new BadRequestException(
              `${name} row ${rowNumber}: formulas are not accepted`,
            );
          const value = cellValue(cell.value);
          try {
            values.push(
              selectedFormat.native
                ? nativeImportRowValue(name, columns[index], value)
                : legacyRowValue(name, columns[index], value),
            );
          } catch (error) {
            if (error instanceof BadRequestException) {
              throw new BadRequestException(
                `${name} row ${rowNumber}: ${error.message}`,
              );
            }
            throw error;
          }
        }
        if (
          values.every(
            (value) => value === null || value === undefined || value === '',
          )
        )
          return;
        collected.push(
          Object.fromEntries(
            columns.map((column, index) => [column, values[index]]),
          ),
        );
      });
      totalRows += collected.length;
      rows.set(name, collected);
    }
    if (formatVersion === OLDEST_FORMAT_VERSION) {
      rows.set('DiscountPresets', []);
    }
    if (
      formatVersion !== FORMAT_VERSION &&
      formatVersion !== PREVIOUS_NATIVE_FORMAT_VERSION
    ) {
      rows.set('RecipeComponents', []);
    }
    if (totalRows > MAX_WORKBOOK_ROWS)
      throw new BadRequestException('Workbook exceeds total row limit');
    const presetRows = rows.get('DiscountPresets')!;
    const outletRows = rows.get('Outlet')!;
    if (
      outletRows.length !== 1 ||
      outletRows[0].id !== sourceOutletId ||
      String(outletRows[0].name ?? '').trim() !== sourceOutletName
    )
      throw new BadRequestException(
        'Outlet sheet does not match workbook metadata',
      );
    const conflicts: string[] = [];
    const warnings = [
      'Discount preset imports are skipped when their rules/menu scope differ from an existing or already-used destination preset; order history is immutable.',
      'User accounts, passwords, PINs, sessions, and suppliers are excluded. Historical discount terms are preserved as order snapshots; refund/void events preserve source actor IDs as text without recreating user accounts.',
      'Receipt and order-line source identifiers remain text only; supplier, receipt, user, and order-line relations are not recreated.',
      'Inventory on-hand and average cost are imported from the snapshot only when destination values match; new inventory uses the snapshot as its opening balance.',
      'Imported completed orders and stock-movement history do not replay inventory changes.',
    ];
    const menuChanges: Change[] = [];
    const inventoryChanges: Change[] = [];
    let unchanged = 0;
    let additions = 0;
    let updates = 0;
    const presetIds = new Set<string>();
    for (const [index, row] of presetRows.entries()) {
      const sourceId = String(row.id ?? '');
      if (!UUID.test(sourceId) || presetIds.has(sourceId)) {
        conflicts.push(
          `DiscountPresets row ${index + 2} has a missing, invalid, or duplicate id`,
        );
        continue;
      }
      presetIds.add(sourceId);
      try {
        this.validateRow('DiscountPresets', row, index + 2);
      } catch (error) {
        conflicts.push(
          error instanceof Error
            ? error.message
            : `DiscountPresets row ${index + 2} is invalid`,
        );
      }
      if (row.menuCodes != null && !Array.isArray(row.menuCodes)) {
        conflicts.push(
          `DiscountPresets row ${index + 2}: menuCodes must be an array`,
        );
      }
    }
    const menuRows = rows.get('Menu')!;
    const menuCodes = new Set();
    const existingMenus = new Map(
      (await db.menuItem.findMany({ where: { outletId } })).map((item) => [
        item.code,
        item,
      ]),
    );
    for (const [index, row] of menuRows.entries()) {
      try {
        this.validateRow('Menu', row, index + 2);
      } catch (error) {
        conflicts.push(
          error instanceof Error
            ? error.message
            : `Menu row ${index + 2} is invalid`,
        );
        continue;
      }
      const code = String(row.code).trim();
      if (menuCodes.has(code)) {
        conflicts.push(`Menu row ${index + 2} duplicates code ${code}`);
        continue;
      }
      menuCodes.add(code);
      const current = existingMenus.get(code);
      if (!current) {
        menuChanges.push({ action: 'add', identity: code, values: row });
        additions++;
      } else {
        const equal =
          current.name === row.name &&
          current.category === row.category &&
          current.description === row.description &&
          current.price.equals(String(row.price)) &&
          current.status === row.status &&
          fingerprint(current.modifierGroups) ===
            fingerprint(row.modifierGroups) &&
          current.accent === Number(row.accent) &&
          current.targetMarginPercent === Number(row.targetMarginPercent);
        if (equal) unchanged++;
        else {
          menuChanges.push({ action: 'update', identity: code, values: row });
          updates++;
        }
      }
    }
    const modifierOptionRows = rows.get('ModifierMenuOptions') ?? [];
    const validModifierMappings = new Set(
      (await db.menuModifierGroup.findMany({
        where: { outletId },
        include: {
          menuItem: { select: { code: true } },
          options: { select: { modifierId: true } },
        },
      })).flatMap((mapping) =>
        mapping.options.map(
          (option) => `${mapping.menuItem.code}:${mapping.groupId}:${option.modifierId}`,
        ),
      ),
    );
    const optionIdentities = new Set<string>();
    for (const [index, row] of modifierOptionRows.entries()) {
      try {
        this.validateRow('ModifierMenuOptions', row, index + 2);
        const menuCode = String(row.menuCode);
        if (!menuCodes.has(menuCode) && !existingMenus.has(menuCode)) {
          conflicts.push(
            `ModifierMenuOptions row ${index + 2} references missing menu ${menuCode}`,
          );
        }
        const identity = `${menuCode}:${row.groupId}:${row.modifierId}`;
        if (optionIdentities.has(identity)) {
          conflicts.push(
            `ModifierMenuOptions row ${index + 2} duplicates an option mapping`,
          );
        }
        optionIdentities.add(identity);
        if (!validModifierMappings.has(identity)) {
          conflicts.push(
            `ModifierMenuOptions row ${index + 2} cannot be mapped to an existing destination modifier group and option; attach groups before importing this sheet`,
          );
        }
      } catch (error) {
        conflicts.push(
          error instanceof Error
            ? error.message
            : `ModifierMenuOptions row ${index + 2} is invalid`,
        );
      }
    }
    const inventoryRows = rows.get('Inventory')!;
    const inventoryCodes = new Set();
    const currentInventory = new Map(
      (await db.inventoryItem.findMany({ where: { outletId } })).map((item) => [
        item.code,
        item,
      ]),
    );
    for (const [index, row] of inventoryRows.entries()) {
      try {
        this.validateRow('Inventory', row, index + 2);
      } catch (error) {
        conflicts.push(
          error instanceof Error
            ? error.message
            : `Inventory row ${index + 2} is invalid`,
        );
        continue;
      }
      const code = String(row.code).trim();
      if (inventoryCodes.has(code)) {
        conflicts.push(`Inventory row ${index + 2} duplicates code ${code}`);
        continue;
      }
      inventoryCodes.add(code);
      const current = currentInventory.get(code);
      if (!current) {
        inventoryChanges.push({ action: 'add', identity: code, values: row });
        additions++;
      } else if (
        !current.onHand.equals(String(row.onHand)) ||
        !current.averageUnitCost.equals(String(row.averageUnitCost))
      ) {
        conflicts.push(
          `Inventory ${code} stock/cost differs from the workbook snapshot; resolve it with a stock workflow before import.`,
        );
      } else if (
        current.baseUnit !== row.baseUnit &&
        (!current.onHand.isZero() ||
          (await db.recipeLine.count({
            where: { outletId, inventoryItemId: current.id },
          })) > 0)
      ) {
        conflicts.push(
          `Inventory ${code} cannot change unit while stock or recipes use it.`,
        );
      } else {
        const equal =
          current.name === row.name &&
          current.category === (row.category || null) &&
          fingerprint(current.nutrition) === fingerprint(row.nutrition) &&
          current.baseUnit === row.baseUnit &&
          current.packageLabel === (row.packageLabel || null) &&
          (current.packageQuantity === null
            ? row.packageQuantity === null || row.packageQuantity === ''
            : current.packageQuantity.equals(String(row.packageQuantity))) &&
          current.reorderLevel.equals(String(row.reorderLevel)) &&
          current.isActive === row.isActive &&
          current.type === (row.type || 'UNCATEGORIZED');
        if (equal) unchanged++;
        else {
          inventoryChanges.push({
            action: 'update',
            identity: code,
            values: row,
          });
          updates++;
        }
      }
    }
    const availableMenuCodes = new Set([...menuCodes, ...existingMenus.keys()]);
    const availableInventoryCodes = new Set([
      ...inventoryCodes,
      ...currentInventory.keys(),
    ]);
    const presetPlans: Array<{
      sourceId: string;
      targetId: string;
      name: string;
      type: 'PERCENT' | 'FIXED_AMOUNT';
      value: number;
      startsAt: Date;
      endsAt: Date;
      isActive: boolean;
      menuCodes: string[];
    }> = [];
    const existingPresets = await db.discountPreset.findMany({
      where: { outletId },
      include: { menuItems: { include: { menuItem: true } } },
    });
    const existingPresetById = new Map(
      existingPresets.map((preset) => [preset.id, preset]),
    );
    const destinationOrders = await db.order.findMany({
      where: { outletId, discountPresetId: { not: null } },
      select: { discountPresetId: true },
    });
    const usedPresetIds = new Set(
      destinationOrders.map((order) => order.discountPresetId),
    );
    for (const [index, row] of presetRows.entries()) {
      if (!presetIds.has(String(row.id))) continue;
      const sourceId = String(row.id);
      const menuCodesForPreset = row.menuCodes as string[];
      if (
        new Set(menuCodesForPreset).size !== menuCodesForPreset.length ||
        menuCodesForPreset.some((code) => !availableMenuCodes.has(code))
      ) {
        conflicts.push(
          `DiscountPresets row ${index + 2} references duplicate or missing menu codes`,
        );
        continue;
      }
      const targetId = stableId(
        sourceOutletId,
        outletId,
        'DiscountPresets',
        sourceId,
        formatVersion,
      );
      const current = existingPresetById.get(targetId);
      if (current && current.outletId !== outletId) {
        conflicts.push(
          `Discount preset ${sourceId} has an identifier collision with another outlet.`,
        );
        continue;
      }
      const startsAt = dateValue(
        row.startsAt,
        'DiscountPresets',
        index + 2,
        'startsAt',
      );
      const endsAt = dateValue(
        row.endsAt,
        'DiscountPresets',
        index + 2,
        'endsAt',
      );
      const desired = {
        name: String(row.name),
        type: row.type as 'PERCENT' | 'FIXED_AMOUNT',
        value: Number(row.value),
        startsAt,
        endsAt,
        isActive: Boolean(row.isActive),
        menuCodes: [...menuCodesForPreset].sort(),
      };
      const currentCodes =
        current?.menuItems.map(({ menuItem }) => menuItem.code).sort() ?? [];
      const equal =
        current != null &&
        current.name === desired.name &&
        current.type === desired.type &&
        current.value === desired.value &&
        current.startsAt.toISOString() === startsAt.toISOString() &&
        current.endsAt.toISOString() === endsAt.toISOString() &&
        current.isActive === desired.isActive &&
        JSON.stringify(currentCodes) === JSON.stringify(desired.menuCodes);
      if (current && !equal && usedPresetIds.has(targetId)) {
        warnings.push(
          `Discount preset ${sourceId} was not changed because destination orders already reference it.`,
        );
        unchanged++;
        continue;
      }
      if (current && !equal) {
        warnings.push(
          `Discount preset ${sourceId} differs from an existing destination preset; existing preset was left unchanged.`,
        );
        unchanged++;
        continue;
      }
      if (equal) {
        unchanged++;
        continue;
      }
      presetPlans.push({ sourceId, targetId, ...desired });
      additions++;
    }
    const recipePlans: RecipePlan[] = [];
    const recipeRows = rows.get('Recipes')!;
    const recipeSourceIds = new Set<string>();
    const mappedMenu = existingMenus;
    for (const [index, row] of recipeRows.entries()) {
      const sourceId = String(row.id ?? '');
      if (!UUID.test(sourceId) || recipeSourceIds.has(sourceId)) {
        conflicts.push(
          `Recipes row ${index + 2} has a missing, invalid, or duplicate id`,
        );
        continue;
      }
      recipeSourceIds.add(sourceId);
      try {
        this.validateRow('Recipes', row, index + 2);
      } catch (error) {
        conflicts.push(
          error instanceof Error
            ? error.message
            : `Recipes row ${index + 2} is invalid`,
        );
        continue;
      }
      const menuCode = String(row.menuCode ?? '');
      if (menuCode && !availableMenuCodes.has(menuCode))
        conflicts.push(
          `Recipe ${sourceId} references missing menu code ${menuCode}`,
        );
      const menuItemId = menuCode
        ? (mappedMenu.get(menuCode)?.id ?? null)
        : null;
      const targetId = stableId(
        sourceOutletId,
        outletId,
        'Recipes',
        sourceId,
        formatVersion,
      );
      const existing = await db.inventoryRecipe.findUnique({
        where: { id: targetId },
        include: {
          lines: { include: { inventoryItem: true } },
          components: { include: { componentRecipe: true } },
        },
      });
      if (existing && existing.outletId !== outletId)
        conflicts.push(
          `Recipe ${sourceId} has an identifier collision with another outlet.`,
        );
      if (menuItemId) {
        const menuOwner = await db.inventoryRecipe.findFirst({
          where: { outletId, menuItemId },
        });
        if (menuOwner && menuOwner.id !== targetId)
          conflicts.push(
            `Recipe for menu ${menuCode} would replace an unrelated destination recipe; no records were changed.`,
          );
      }
      const sourceComponents = rows
        .get('RecipeComponents')!
        .filter((component) => String(component.recipeId) === sourceId);
      const desiredComponents = [];
      const componentIds = new Set<string>();
      for (const [componentIndex, component] of sourceComponents.entries()) {
        try {
          this.validateRow('RecipeComponents', component, componentIndex + 2);
        } catch (error) {
          conflicts.push(
            error instanceof Error
              ? error.message
              : 'RecipeComponents row is invalid',
          );
          continue;
        }
        const componentRecipeSourceId = String(component.componentRecipeId);
        if (
          !recipeRows.some(
            (candidate) => String(candidate.id) === componentRecipeSourceId,
          )
        ) {
          conflicts.push(
            `Recipe ${sourceId} references missing subrecipe ${componentRecipeSourceId}`,
          );
          continue;
        }
        if (componentRecipeSourceId === sourceId) {
          conflicts.push(`Recipe ${sourceId} cannot contain itself`);
          continue;
        }
        if (componentIds.has(componentRecipeSourceId)) {
          conflicts.push(`Recipe ${sourceId} has duplicate subrecipes`);
          continue;
        }
        componentIds.add(componentRecipeSourceId);
        if (String(component.recipeId) !== sourceId) {
          conflicts.push(
            `RecipeComponents row ${componentIndex + 2} parent does not match its recipe`,
          );
        }
        const componentRecipeTargetId = stableId(
          sourceOutletId,
          outletId,
          'Recipes',
          componentRecipeSourceId,
          formatVersion,
        );
        const existingComponent = existing?.components.find(
          (candidate) =>
            candidate.componentRecipeId === componentRecipeTargetId,
        );
        const quantity = String(component.quantity);
        desiredComponents.push({
          sourceId: String(component.id),
          componentRecipeSourceId,
          componentRecipeTargetId,
          quantity,
          action: !existingComponent
            ? 'add'
            : existingComponent.quantity.equals(quantity)
              ? 'unchanged'
              : 'update',
          ...(existingComponent ? { existingId: existingComponent.id } : {}),
        });
      }
      const sourceLines = rows
        .get('RecipeLines')!
        .filter((line) => String(line.recipeId) === sourceId);
      const desiredLines = [];
      const lineKeys = new Set();
      for (const [lineIndex, line] of sourceLines.entries()) {
        try {
          this.validateRow('RecipeLines', line, lineIndex + 2);
        } catch (error) {
          conflicts.push(
            error instanceof Error
              ? error.message
              : `RecipeLines row is invalid`,
          );
          continue;
        }
        const inventoryCode = String(line.inventoryCode);
        if (!availableInventoryCodes.has(inventoryCode))
          conflicts.push(
            `Recipe ${sourceId} references missing inventory code ${inventoryCode}`,
          );
        const item = currentInventory.get(inventoryCode);
        const modifierId = String(line.modifierId ?? '');
        const identity = `${inventoryCode}\u0000${modifierId}`;
        if (lineKeys.has(identity)) {
          conflicts.push(
            `Recipe ${sourceId} has duplicate ingredient/modifier lines`,
          );
          continue;
        }
        lineKeys.add(identity);
        const existingLine = existing?.lines.find(
          (candidate) =>
            candidate.inventoryItem.code === inventoryCode &&
            candidate.modifierId === modifierId,
        );
        const action = !existingLine
          ? 'add'
          : existingLine.quantity.equals(String(line.quantity))
            ? 'unchanged'
            : 'update';
        desiredLines.push({
          sourceId: String(line.id),
          inventoryCode,
          inventoryItemId: item?.id ?? null,
          modifierId,
          quantity: String(line.quantity),
          action,
          ...(existingLine ? { existingId: existingLine.id } : {}),
        });
      }
      if (existing) {
        const desiredKeys = new Set(
          desiredLines.map(
            (line) => `${line.inventoryItemId}\u0000${line.modifierId}`,
          ),
        );
        if (
          existing.lines.some(
            (line) =>
              !desiredKeys.has(
                `${line.inventoryItemId}\u0000${line.modifierId}`,
              ),
          )
        )
          conflicts.push(
            `Recipe ${row.name} omits destination lines; imports never delete recipe data.`,
          );
      }
      const action = !existing
        ? 'add'
        : existing.name === row.name && existing.menuItemId === menuItemId
          ? 'unchanged'
          : 'update';
      if (action === 'add') additions++;
      if (action === 'update') updates++;
      if (action === 'unchanged') unchanged++;
      for (const line of desiredLines) {
        if (line.action === 'add') additions++;
        else if (line.action === 'update') updates++;
        else unchanged++;
      }
      if (existing) {
        const desiredComponentIds = new Set(
          desiredComponents.map(
            (component) => component.componentRecipeTargetId,
          ),
        );
        if (
          existing.components.some(
            (component) =>
              !desiredComponentIds.has(component.componentRecipeId),
          )
        ) {
          conflicts.push(
            `Recipe ${row.name} omits destination subrecipes; imports never delete recipe data.`,
          );
        }
      }
      for (const component of desiredComponents) {
        if (component.action === 'add') additions++;
        else if (component.action === 'update') updates++;
        else unchanged++;
      }
      const plan: RecipePlan = {
        sourceId,
        targetId,
        name: String(row.name),
        menuItemId,
        menuCode,
        action: action as RecipePlan['action'],
        lines: desiredLines as RecipePlan['lines'],
        components: desiredComponents as RecipePlan['components'],
      };
      recipePlans.push(plan);
    }
    const componentParents = new Set<string>();
    const componentChildrenByParent = new Map<string, Set<string>>();
    for (const [index, component] of rows.get('RecipeComponents')!.entries()) {
      const parentId = String(component.recipeId);
      const childId = String(component.componentRecipeId);
      if (!recipeSourceIds.has(parentId)) {
        conflicts.push(
          `RecipeComponents row ${index + 2} references a missing parent recipe`,
        );
      }
      if (!recipeSourceIds.has(childId)) {
        conflicts.push(
          `RecipeComponents row ${index + 2} references a missing subrecipe`,
        );
      }
      if (parentId === childId) {
        conflicts.push(
          `RecipeComponents row ${index + 2} cannot reference itself`,
        );
      }
      const children =
        componentChildrenByParent.get(parentId) ?? new Set<string>();
      if (children.has(childId)) {
        conflicts.push(`Recipe ${parentId} has duplicate subrecipes`);
      }
      children.add(childId);
      componentChildrenByParent.set(parentId, children);
      componentParents.add(parentId);
    }
    for (const [parentId, childIds] of componentChildrenByParent) {
      for (const childId of childIds) {
        if (componentParents.has(childId)) {
          conflicts.push(
            `Recipe ${parentId} uses ${childId} as a subrecipe, but that recipe also contains subrecipes; nesting is limited to one level.`,
          );
        }
      }
    }
    for (const [index, line] of rows.get('RecipeLines')!.entries()) {
      if (!recipeSourceIds.has(String(line.recipeId)))
        conflicts.push(
          `RecipeLines row ${index + 2} references a missing recipe`,
        );
      if (!availableInventoryCodes.has(String(line.inventoryCode)))
        conflicts.push(
          `RecipeLines row ${index + 2} references missing inventory code ${line.inventoryCode}`,
        );
    }
    const orderRows = rows.get('Orders')!;
    const orderIds = new Set();
    const orderPlans: OrderPlan[] = [];
    for (const [index, row] of orderRows.entries()) {
      try {
        this.validateRow('Orders', row, index + 2);
      } catch (error) {
        conflicts.push(
          error instanceof Error
            ? error.message
            : `Orders row ${index + 2} is invalid`,
        );
        continue;
      }
      const sourceId = String(row.id);
      if (orderIds.has(sourceId)) {
        conflicts.push(`Orders row ${index + 2} duplicates id ${sourceId}`);
        continue;
      }
      orderIds.add(sourceId);
      const rawLines = rows
        .get('OrderLines')!
        .filter((line) => String(line.orderId) === sourceId);
      const rawEvents = rows
        .get('OrderStatusEvents')!
        .filter((event) => String(event.orderId) === sourceId);
      const financialEvents = rows
        .get('OrderFinancialEvents')!
        .filter((event) => String(event.orderId) === sourceId);
      const linesValid = rawLines.every(
        (line) =>
          this.rowHasValidUuid('OrderLines', line, 'id') &&
          this.rowHasValidUuid('OrderLines', line, 'orderId'),
      );
      const eventsValid = rawEvents.every(
        (event) =>
          this.rowHasValidUuid('OrderStatusEvents', event, 'id') &&
          this.rowHasValidUuid('OrderStatusEvents', event, 'orderId'),
      );
      const financialEventsValid = financialEvents.every(
        (event) =>
          this.rowHasValidUuid('OrderFinancialEvents', event, 'id') &&
          this.rowHasValidUuid('OrderFinancialEvents', event, 'orderId'),
      );
      let childrenValid = linesValid && eventsValid && financialEventsValid;
      const lines = rawLines;
      const events = rawEvents;
      let linesError = false;
      let eventsError = false;
      for (const [lineIndex, line] of lines.entries()) {
        try {
          this.validateRow('OrderLines', line, lineIndex + 2);
        } catch (error) {
          linesError = true;
          conflicts.push(
            error instanceof Error
              ? error.message
              : 'OrderLines row is invalid',
          );
        }
      }
      for (const [eventIndex, event] of events.entries()) {
        try {
          this.validateRow('OrderStatusEvents', event, eventIndex + 2);
        } catch (error) {
          eventsError = true;
          conflicts.push(
            error instanceof Error
              ? error.message
              : 'OrderStatusEvents row is invalid',
          );
        }
      }
      let financialEventsError = false;
      for (const [eventIndex, event] of financialEvents.entries()) {
        try {
          this.validateRow('OrderFinancialEvents', event, eventIndex + 2);
        } catch (error) {
          financialEventsError = true;
          conflicts.push(
            error instanceof Error
              ? error.message
              : 'OrderFinancialEvents row is invalid',
          );
        }
      }
      childrenValid =
        childrenValid && !linesError && !eventsError && !financialEventsError;
      const targetId = stableId(
        sourceOutletId,
        outletId,
        'Orders',
        sourceId,
        formatVersion,
      );
      const idempotencyKey = stableKey(sourceOutletId, 'order', sourceId);
      for (const line of lines) {
        const menuCode = String(line.productCode);
        if (!availableMenuCodes.has(menuCode)) {
          conflicts.push(
            `Order ${sourceId} references missing menu code ${menuCode}`,
          );
          childrenValid = false;
        }
      }
      const content = { row, lines, events, financialEvents };
      const hash = fingerprint(content);
      const existingById = await db.order.findUnique({
        where: { id: targetId },
        include: { lines: true, statusEvents: true, financialEvents: true },
      });
      const existing =
        existingById ??
        (await db.order.findFirst({
          where: { outletId, idempotencyKey },
          include: { lines: true, statusEvents: true, financialEvents: true },
        }));
      if (existing) {
        if (
          existing.outletId === outletId &&
          existing.idempotencyKey === idempotencyKey &&
          existing.idempotencyHash === hash
        ) {
          unchanged +=
            1 +
            existing.lines.length +
            existing.statusEvents.length +
            existing.financialEvents.length;
        } else
          conflicts.push(
            `Orders row ${index + 2} collides with immutable destination history.`,
          );
      } else if (childrenValid) {
        orderPlans.push({
          sourceId,
          targetId,
          idempotencyKey,
          fingerprint: hash,
          row,
          lines,
          events,
          financialEvents,
        });
        additions += 1 + lines.length + events.length + financialEvents.length;
      }
    }
    for (const [index, row] of rows.get('OrderLines')!.entries()) {
      if (!orderIds.has(String(row.orderId)))
        conflicts.push(
          `OrderLines row ${index + 2} references a missing order`,
        );
    }
    for (const [index, row] of rows.get('OrderStatusEvents')!.entries()) {
      if (!orderIds.has(String(row.orderId)))
        conflicts.push(
          `OrderStatusEvents row ${index + 2} references a missing order`,
        );
    }
    for (const [index, row] of rows.get('OrderFinancialEvents')!.entries()) {
      if (!orderIds.has(String(row.orderId)))
        conflicts.push(
          `OrderFinancialEvents row ${index + 2} references a missing order`,
        );
    }
    const movementPlans: MovementPlan[] = [];
    const movementIds = new Set();
    for (const [index, row] of rows.get('StockMovements')!.entries()) {
      try {
        this.validateRow('StockMovements', row, index + 2);
      } catch (error) {
        conflicts.push(
          error instanceof Error
            ? error.message
            : `StockMovements row ${index + 2} is invalid`,
        );
        continue;
      }
      const sourceId = String(row.id);
      if (movementIds.has(sourceId)) {
        conflicts.push(
          `StockMovements row ${index + 2} duplicates id ${sourceId}`,
        );
        continue;
      }
      movementIds.add(sourceId);
      if (!availableInventoryCodes.has(String(row.inventoryCode))) {
        conflicts.push(
          `StockMovements row ${index + 2} references missing inventory code ${row.inventoryCode}`,
        );
        continue;
      }
      const idempotencyKey = stableKey(sourceOutletId, 'movement', sourceId);
      const targetId = stableId(
        sourceOutletId,
        outletId,
        'StockMovements',
        sourceId,
        formatVersion,
      );
      const hash = fingerprint(row);
      const existingById = await db.stockMovement.findUnique({
        where: { id: targetId },
      });
      const existing =
        existingById ??
        (await db.stockMovement.findFirst({
          where: { outletId, idempotencyKey },
        }));
      if (existing) {
        if (
          existing.outletId === outletId &&
          existing.idempotencyKey === idempotencyKey &&
          existing.inventoryItemId ===
            (currentInventory.get(String(row.inventoryCode))?.id ??
              (
                await db.inventoryItem.findFirst({
                  where: { outletId, code: String(row.inventoryCode) },
                  select: { id: true },
                })
              )?.id) &&
          existing.kind === row.kind &&
          existing.quantityDelta.equals(String(row.quantityDelta)) &&
          existing.unitCostSnapshot.equals(String(row.unitCostSnapshot)) &&
          existing.valueDelta.equals(String(row.valueDelta)) &&
          existing.requestHash ===
            (String(row.requestHash ?? '').trim() || null) &&
          existing.reason === receiptNote(row) &&
          existing.createdAt.toISOString() ===
            dateValue(
              row.createdAt,
              'StockMovements',
              index + 2,
              'createdAt',
            ).toISOString()
        )
          unchanged++;
        else
          conflicts.push(
            `StockMovements row ${index + 2} collides with immutable destination history.`,
          );
      } else {
        movementPlans.push({
          row,
          targetId,
          idempotencyKey,
          fingerprint: hash,
        });
        additions++;
      }
    }
    return {
      formatVersion,
      sourceOutletId,
      sourceOutletName,
      totalRows,
      menuChanges,
      inventoryChanges,
      presets: presetPlans,
      recipes: recipePlans,
      orders: orderPlans,
      movements: movementPlans,
      conflicts,
      warnings,
      unchanged,
      additions,
      updates,
    };
  }
  private rowHasValidUuid(sheet: string, row: Row, field: string): boolean {
    if (typeof row[field] === 'string' && UUID.test(row[field])) return true;
    return false;
  }
  private validateRow(sheet: string, row: Row, rowNumber: number): void {
    const text = (key: string, max = 500, optional = false) => {
      const value = row[key];
      if (optional && (value === null || value === undefined || value === ''))
        return '';
      if (typeof value === 'number') {
        if (!Number.isSafeInteger(value) || value < 0 || value > max)
          throw new BadRequestException(
            `${sheet} row ${rowNumber}: ${key} must be a safe non-negative integer`,
          );
        row[key] = String(value);
        return row[key] as string;
      }
      if (typeof value !== 'string' || !value.trim() || value.length > max)
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: ${key} must be non-empty text (max ${max})`,
        );
      return value;
    };
    const uuid = (key: string, optional = false) => {
      const value = row[key];
      if (optional && (value === null || value === undefined || value === ''))
        return;
      if (typeof value !== 'string' || !UUID.test(value))
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: ${key} must be a UUID`,
        );
    };
    const integer = (
      key: string,
      min = 0,
      max = 2147483647,
      optional = false,
    ) => {
      const value = row[key];
      if (optional && (value === null || value === undefined || value === ''))
        return;
      const parsed = Number(value);
      if (!Number.isSafeInteger(parsed) || parsed < min || parsed > max)
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: ${key} is out of range`,
        );
    };
    const decimal = (key: string, scale: number, min: number, max: number) => {
      const value = String(row[key] ?? '');
      if (
        !new RegExp(`^-?\\d{1,12}(?:\\.\\d{1,${scale}})?$`).test(value) ||
        !Number.isFinite(Number(value)) ||
        Number(value) < min ||
        Number(value) > max
      )
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: invalid ${key}`,
        );
    };
    if (sheet === 'Menu') {
      uuid('id');
      text('code', 80);
      text('name', 200);
      text('category', 80);
      text('description', 500);
      decimal('price', 2, 0, 9999999999.99);
      integer('accent', 0, 16777215);
      integer('targetMarginPercent', 0, 99);
      if (!['ACTIVE', 'INACTIVE'].includes(String(row.status)))
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: invalid status`,
        );
      const groups = jsonValue(
        row.modifierGroups,
        sheet,
        rowNumber,
        'modifierGroups',
      );
      if (!Array.isArray(groups))
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: modifierGroups must be an array`,
        );
      row.modifierGroups = groups;
      if (typeof row.inventoryTracked !== 'boolean')
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: inventoryTracked must be boolean`,
        );
    } else if (sheet === 'Inventory') {
      uuid('id');
      if (row.type === undefined || row.type === null || row.type === '') {
        row.type = 'UNCATEGORIZED';
      }
      if (!['FOOD', 'PACKAGING', 'UNCATEGORIZED'].includes(String(row.type)))
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: invalid inventory type`,
        );
      text('code', 80);

      text('name', 160);
      text('baseUnit', 20);
      if (!['GRAM', 'MILLILITER', 'EACH'].includes(String(row.baseUnit)))
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: invalid base unit`,
        );
      text('packageLabel', 40, true);
      const hasPackageLabel =
        row.packageLabel !== '' && row.packageLabel != null;
      const hasPackageQuantity =
        row.packageQuantity !== '' && row.packageQuantity != null;
      if (hasPackageQuantity) decimal('packageQuantity', 3, 0.001, 100000000);
      if (hasPackageLabel !== hasPackageQuantity)
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: package label and quantity must be configured together`,
        );
      decimal('onHand', 3, 0, 99999999999.999);
      decimal('reorderLevel', 3, 0, 99999999999.999);
      decimal('averageUnitCost', 2, 0, 999999999999.99);
      if (row.baseUnit === 'EACH' && !Number.isInteger(Number(row.onHand)))
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: EACH stock must be an integer`,
        );
      row.nutrition =
        row.nutrition === '' || row.nutrition === null
          ? null
          : jsonValue(row.nutrition, sheet, rowNumber, 'nutrition');
      if (
        row.category !== '' &&
        row.category !== null &&
        typeof row.category !== 'string'
      )
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: category must be text`,
        );
      if (typeof row.isActive !== 'boolean')
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: isActive must be boolean`,
        );
    } else if (sheet === 'ModifierMenuOptions') {
      text('menuCode', 80);
      text('groupId', 80);
      text('groupTitle', 120);
      integer('minSelections', 0, 20);
      integer('maxSelections', 1, 20);
      text('modifierId', 80);
      text('modifierCode', 80);
      text('modifierName', 120);
      integer('globalPriceAdjustment');
      integer('priceAdjustmentOverride', 0, 2147483647, true);
      integer('sortOrder', 0, 2147483647);
      if (typeof row.required !== 'boolean' || typeof row.isActive !== 'boolean')
        throw new BadRequestException(`${sheet} row ${rowNumber}: invalid boolean`);
    } else if (sheet === 'Recipes') {
      uuid('id');
      text('name', 160);
      text('menuCode', 80, true);
    } else if (sheet === 'RecipeLines') {
      uuid('id');
      uuid('recipeId');
      text('inventoryCode', 80);
      text('modifierId', 120, true);
      decimal('quantity', 3, 0.001, 1000000);
      text('menuCode', 80, true);
    } else if (sheet === 'RecipeComponents') {
      uuid('id');
      uuid('recipeId');
      uuid('componentRecipeId');
      decimal('quantity', 3, 0.001, 1000000);
    } else if (sheet === 'Orders') {
      uuid('id');
      text('idempotencyKey', 200);
      dateValue(row.createdAt, sheet, rowNumber, 'createdAt');
      if (
        !['PROCESSING', 'COMPLETED'].includes(String(row.fulfillmentStatus)) ||
        !['CASH', 'QRIS'].includes(String(row.paymentMethod))
      )
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: invalid enum`,
        );
      text('currency', 3);
      if (!/^[A-Z]{3}$/.test(String(row.currency)))
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: invalid currency`,
        );
      for (const key of [
        'subtotalAmount',
        'discountAmount',
        'serviceCharge',
        'taxAmount',
        ...(Object.hasOwn(row, 'roundingAdjustment')
          ? ['roundingAdjustment']
          : []),
        'totalAmount',
      ])
        integer(key);
      integer('amountReceived', 0, 2147483647, true);
      integer('changeAmount', 0, 2147483647, true);
      if (row.serverReceivedAt !== '' && row.serverReceivedAt !== null)
        dateValue(row.serverReceivedAt, sheet, rowNumber, 'serverReceivedAt');
      if (row.discountSnapshot !== '' && row.discountSnapshot !== null) {
        row.discountSnapshot = jsonValue(
          row.discountSnapshot,
          sheet,
          rowNumber,
          'discountSnapshot',
        );
        if (
          !row.discountSnapshot ||
          typeof row.discountSnapshot !== 'object' ||
          Array.isArray(row.discountSnapshot)
        )
          throw new BadRequestException(
            `${sheet} row ${rowNumber}: discountSnapshot must be an object`,
          );
      } else {
        row.discountSnapshot = null;
      }
    } else if (sheet === 'DiscountPresets') {
      uuid('id');
      text('name', 120);
      if (!['PERCENT', 'FIXED_AMOUNT'].includes(String(row.type)))
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: invalid type`,
        );
      integer(
        'value',
        row.type === 'PERCENT' ? 1 : 0,
        row.type === 'PERCENT' ? 100 : 2147483647,
      );
      dateValue(row.startsAt, sheet, rowNumber, 'startsAt');
      dateValue(row.endsAt, sheet, rowNumber, 'endsAt');
      if (
        dateValue(row.startsAt, sheet, rowNumber, 'startsAt') >=
        dateValue(row.endsAt, sheet, rowNumber, 'endsAt')
      )
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: end must follow start`,
        );
      if (typeof row.isActive !== 'boolean')
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: isActive must be boolean`,
        );
      row.menuCodes = jsonValue(row.menuCodes, sheet, rowNumber, 'menuCodes');
      if (
        !Array.isArray(row.menuCodes) ||
        row.menuCodes.some(
          (code) =>
            typeof code !== 'string' || !code.trim() || code.length > 80,
        )
      )
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: menuCodes must be an array of non-empty codes`,
        );
    } else if (sheet === 'OrderLines') {
      uuid('id');
      uuid('orderId');
      text('productCode', 200);
      uuid('menuItemId', true);
      text('name', 200);
      integer('quantity', 1, 1000000);
      integer('unitPrice');
      integer('total');
      integer('discountAmount', 0, 2147483647, true);
      if (
        row.discountAmount !== null &&
        row.discountAmount !== '' &&
        Number(row.discountAmount) > Number(row.total)
      )
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: discount exceeds line total`,
        );
      dateValue(row.createdAt, sheet, rowNumber, 'createdAt');
      if (row.hppSnapshot !== null && row.hppSnapshot !== '')
        integer('hppSnapshot');
      row.categorySnapshot = String(row.categorySnapshot ?? '');
      for (const key of ['options', 'modifierIds', 'recipeSnapshot'])
        row[key] = jsonValue(row[key], sheet, rowNumber, key);
      if (
        !Array.isArray(row.modifierIds) ||
        !Array.isArray(row.recipeSnapshot) ||
        !row.options ||
        typeof row.options !== 'object'
      )
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: invalid order JSON fields`,
        );
    } else if (sheet === 'OrderFinancialEvents') {
      uuid('id');
      uuid('orderId');
      if (!['VOID', 'REFUND'].includes(String(row.type)))
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: invalid event type`,
        );
      integer('amount', row.type === 'REFUND' ? 1 : 0);
      text('currency', 3);
      if (!/^[A-Z]{3}$/.test(String(row.currency)))
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: invalid currency`,
        );
      text('reason', 500);
      if (
        row.paymentMethod !== '' &&
        !['CASH', 'QRIS'].includes(String(row.paymentMethod))
      )
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: invalid payment method`,
        );
      text('actorUserId', 100, true);
      text('idempotencyKey', 200);
      row.allocations = jsonValue(
        row.allocations,
        sheet,
        rowNumber,
        'allocations',
      );
      if (!Array.isArray(row.allocations))
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: allocations must be an array`,
        );
      dateValue(row.occurredAt, sheet, rowNumber, 'occurredAt');
    } else if (sheet === 'OrderStatusEvents') {
      uuid('id');
      uuid('orderId');
      dateValue(row.occurredAt, sheet, rowNumber, 'occurredAt');
      if (
        row.fromStatus !== null &&
        row.fromStatus !== '' &&
        !['PROCESSING', 'COMPLETED'].includes(String(row.fromStatus))
      )
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: invalid fromStatus`,
        );
      if (!['PROCESSING', 'COMPLETED'].includes(String(row.toStatus)))
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: invalid toStatus`,
        );
    } else if (sheet === 'StockMovements') {
      uuid('id');
      text('inventoryCode', 80);
      text('idempotencyKey', 200);
      dateValue(row.createdAt, sheet, rowNumber, 'createdAt');
      if (
        !['RECEIPT', 'ADJUSTMENT', 'SALE_CONSUMPTION', 'WASTE'].includes(
          String(row.kind),
        )
      )
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: invalid movement kind`,
        );
      decimal('quantityDelta', 3, -99999999999.999, 99999999999.999);
      decimal('unitCostSnapshot', 2, 0, 999999999999.99);
      decimal('valueDelta', 2, -999999999999.99, 999999999999.99);
      text('requestHash', 200, true);
      text('reason', 300, true);
      text('sourceReceiptId', 100, true);
      text('sourceOrderLineId', 100, true);
      const quantityDelta = Number(row.quantityDelta);
      const valueDelta = Number(row.valueDelta);
      if (
        (row.kind === 'RECEIPT' && (quantityDelta <= 0 || valueDelta < 0)) ||
        (row.kind === 'SALE_CONSUMPTION' &&
          (quantityDelta >= 0 || valueDelta > 0)) ||
        (row.kind === 'WASTE' && (quantityDelta >= 0 || valueDelta > 0)) ||
        (quantityDelta !== 0 &&
          valueDelta !== 0 &&
          Math.sign(quantityDelta) !== Math.sign(valueDelta))
      )
        throw new BadRequestException(
          `${sheet} row ${rowNumber}: movement kind and quantity/value signs are inconsistent`,
        );
    }
  }
}
