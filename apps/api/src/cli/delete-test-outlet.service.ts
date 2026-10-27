import { Prisma } from '../generated/prisma/client.js';
import type { PrismaClient } from '../generated/prisma/client.js';
import {
  MINIMAL_SEED_PREFIX,
  SCENARIO_SEED_PREFIX_CLEANUP,
} from './forecast-seed-cleanup.service.js';

/**
 * CLI ini menghapus satu outlet beserta seluruh datanya. Dipakai untuk membuang
 * outlet demo setelah merekam video, termasuk pada database produksi.
 *
 * Pengaman berlapis:
 * 1. `--confirm-database` harus sama dengan nama database pada DATABASE_URL.
 * 2. `--confirm-outlet-name` harus sama dengan nama outlet di database.
 * 3. Nama database tanpa suffix aman hanya diterima bila namanya tercantum pada
 *    `OUTLET_DELETE_ALLOWED_DATABASE` (dipisah koma). Jadi penghapusan di
 *    produksi tidak pernah menjadi perintah sekali jalan yang tidak disengaja.
 * 4. Semua order, bahan, dan menu pada outlet harus bertanda fixture demo;
 *    satu baris lain saja membatalkan penghapusan.
 * 5. Default DRY RUN. Penghapusan nyata hanya dengan `--apply`.
 */

export const OUTLET_DELETE_ALLOWED_DATABASE_ENV = 'OUTLET_DELETE_ALLOWED_DATABASE';

/** Prefix kode bahan/menu milik fixture seed Forecast. */
export const DEMO_CODE_PREFIXES = ['DEMO-SCN-', 'FORECAST-DEMO-'] as const;

/** Prefix idempotency key order milik fixture seed Forecast. */
export const DEMO_ORDER_KEY_PREFIXES = [
  MINIMAL_SEED_PREFIX,
  SCENARIO_SEED_PREFIX_CLEANUP,
] as const;

const UUID_PATTERN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const IDENTIFIER_PATTERN = /^[a-z][a-z0-9_]*$/;

export class OutletDeletionError extends Error {
  constructor(
    readonly code:
      | 'INVALID_ARGUMENT'
      | 'DATABASE_NOT_ALLOWED'
      | 'CONFIRMATION_MISMATCH'
      | 'OUTLET_NOT_FOUND'
      | 'NOT_A_DEMO_OUTLET'
      | 'INCOMPLETE_DELETION',
    message: string,
  ) {
    super(message);
    this.name = 'OutletDeletionError';
  }
}

export type DeleteOutletArgs =
  | { help: true }
  | {
      help: false;
      outletId: string;
      outletNameConfirmation: string;
      confirmation: string;
      apply: boolean;
    };

export function parseDeleteOutletArgs(args: string[]): DeleteOutletArgs {
  const values: Record<string, string> = {};
  let apply = false;
  const supported = new Set([
    '--outlet',
    '--confirm-outlet-name',
    '--confirm-database',
  ]);

  for (let index = 0; index < args.length; index += 1) {
    const name = args[index];
    if (name === '--help' || name === '-h') return { help: true };
    if (name === '--apply') {
      if (apply) {
        throw new OutletDeletionError(
          'INVALID_ARGUMENT',
          'Argumen --apply tidak boleh diulang.',
        );
      }
      apply = true;
      continue;
    }
    if (!supported.has(name) || !args[index + 1] || args[index + 1].startsWith('--')) {
      throw new OutletDeletionError(
        'INVALID_ARGUMENT',
        'Argumen tidak valid. Jalankan perintah dengan --help untuk petunjuk.',
      );
    }
    if (values[name]) {
      throw new OutletDeletionError(
        'INVALID_ARGUMENT',
        `Argumen ${name} tidak boleh diulang.`,
      );
    }
    values[name] = args[index + 1];
    index += 1;
  }

  for (const required of [
    '--outlet',
    '--confirm-outlet-name',
    '--confirm-database',
  ]) {
    if (!values[required]) {
      throw new OutletDeletionError(
        'INVALID_ARGUMENT',
        `Wajib mengisi --outlet, --confirm-outlet-name, dan --confirm-database. Jalankan dengan --help.`,
      );
    }
  }
  if (!UUID_PATTERN.test(values['--outlet'])) {
    throw new OutletDeletionError(
      'INVALID_ARGUMENT',
      'ID outlet harus UUID yang valid.',
    );
  }

  return {
    help: false,
    outletId: values['--outlet'],
    outletNameConfirmation: values['--confirm-outlet-name'],
    confirmation: values['--confirm-database'],
    apply,
  };
}

export function deleteOutletHelp(): string {
  return [
    'Hapus satu outlet demo beserta SELURUH datanya dari database.',
    '',
    'Default hanya menampilkan rencana (DRY RUN). Tambahkan --apply untuk menghapus',
    'di dalam satu transaksi. Backup database lebih dulu; penghapusan tidak bisa',
    'dibatalkan setelah commit.',
    '',
    'Pengaman:',
    '  - --confirm-database harus sama persis dengan nama database pada DATABASE_URL.',
    '  - --confirm-outlet-name harus sama persis dengan nama outlet di database.',
    '  - Nama database tanpa suffix _staging/_stage/_test/_dev hanya diterima bila',
    `    tercantum pada ${OUTLET_DELETE_ALLOWED_DATABASE_ENV} (dipisah koma).`,
    '  - Outlet hanya dihapus bila seluruh order, bahan, dan menunya bertanda fixture',
    '    demo (order: forecast-scenario-v1:/forecast-demo-v1:, kode: DEMO-SCN-/FORECAST-DEMO-).',
    '    Satu baris lain saja membatalkan penghapusan.',
    '',
    'Yang dihapus: outlet, pengguna dan sesinya, menu/resep/varian, bahan dan seluruh',
    'ledger stok, order beserta komponen dan event, supplier/purchase order/goods receipt,',
    'stocktake, biaya operasional, kalender libur, serta baris analytics.* outlet itu.',
    '',
    'Dijalankan dari container API:',
    '  node apps/api/dist/cli/delete-test-outlet.js --help',
    '  node apps/api/dist/cli/delete-test-outlet.js \\',
    '    --outlet <UUID> --confirm-outlet-name "<nama outlet>" \\',
    '    --confirm-database <nama_database> [--apply]',
    '',
    'Untuk database produksi, tambahkan env pada perintah (nilainya nama database):',
    `  -e ${OUTLET_DELETE_ALLOWED_DATABASE_ENV}=<nama_database>`,
  ].join('\n');
}

export type DatabaseTarget = { databaseName: string; host: string };

export function parseDatabaseTarget(connectionString: string): DatabaseTarget {
  let url: URL;
  try {
    url = new URL(connectionString);
  } catch {
    throw new OutletDeletionError(
      'DATABASE_NOT_ALLOWED',
      'DATABASE_URL tidak valid.',
    );
  }
  if (!['postgres:', 'postgresql:'].includes(url.protocol) || !url.hostname) {
    throw new OutletDeletionError(
      'DATABASE_NOT_ALLOWED',
      'Hanya PostgreSQL yang didukung.',
    );
  }
  let databaseName: string;
  try {
    databaseName = decodeURIComponent(url.pathname.replace(/^\//, ''));
  } catch {
    throw new OutletDeletionError(
      'DATABASE_NOT_ALLOWED',
      'Nama database pada DATABASE_URL tidak valid.',
    );
  }
  if (!databaseName) {
    throw new OutletDeletionError(
      'DATABASE_NOT_ALLOWED',
      'Nama database pada DATABASE_URL kosong.',
    );
  }
  return { databaseName, host: url.hostname };
}

export function isSafeDatabaseSuffix(databaseName: string): boolean {
  return /(?:_|-)(staging|stage|test|dev)$/i.test(databaseName);
}

/**
 * Database produksi tidak punya suffix aman, jadi harus didaftarkan eksplisit
 * per pemanggilan. Tanpa itu perintah menolak sebelum menyentuh database.
 */
export function assertDeletionDatabaseAllowed(
  databaseName: string,
  allowlistedDatabaseNames: string[],
): void {
  if (isSafeDatabaseSuffix(databaseName)) return;
  if (allowlistedDatabaseNames.includes(databaseName)) return;
  throw new OutletDeletionError(
    'DATABASE_NOT_ALLOWED',
    `Database "${databaseName}" bukan database staging/test/dev. ` +
      `Untuk menghapus di database ini, jalankan ulang dengan ${OUTLET_DELETE_ALLOWED_DATABASE_ENV}=${databaseName}.`,
  );
}

export function assertDatabaseConfirmation(
  confirmation: string,
  databaseName: string,
): void {
  if (confirmation !== databaseName) {
    throw new OutletDeletionError(
      'CONFIRMATION_MISMATCH',
      `--confirm-database tidak cocok dengan database aktif (${databaseName}).`,
    );
  }
}

export function assertOutletNameConfirmation(
  provided: string,
  actualName: string,
): void {
  if (provided.trim() !== actualName) {
    throw new OutletDeletionError(
      'CONFIRMATION_MISMATCH',
      `--confirm-outlet-name tidak sama dengan nama outlet di database ("${actualName}").`,
    );
  }
}

export type OutletContentSample = {
  orderIdempotencyKeys: string[];
  inventoryItemCodes: string[];
  menuItemCodes: string[];
};

export type DemoViolation = { label: string; examples: string[] };

function isDemoCode(code: string): boolean {
  return DEMO_CODE_PREFIXES.some((prefix) => code.startsWith(prefix));
}

function isDemoOrderKey(key: string): boolean {
  return DEMO_ORDER_KEY_PREFIXES.some((prefix) => key.startsWith(prefix));
}

function collectViolations(
  label: string,
  values: string[],
  isDemo: (value: string) => boolean,
): DemoViolation[] {
  const offending = values.filter((value) => !isDemo(value));
  if (offending.length === 0) return [];
  return [{ label, examples: [...new Set(offending)].slice(0, 5) }];
}

/**
 * Menolak outlet yang punya data di luar fixture demo. Ini yang mencegah
 * perintah ini dipakai untuk menghapus outlet sungguhan secara tidak sengaja.
 */
export function findDemoViolations(sample: OutletContentSample): DemoViolation[] {
  return [
    ...collectViolations(
      'order dengan idempotency key non-demo',
      sample.orderIdempotencyKeys,
      isDemoOrderKey,
    ),
    ...collectViolations(
      'bahan dengan kode non-demo',
      sample.inventoryItemCodes,
      isDemoCode,
    ),
    ...collectViolations(
      'menu dengan kode non-demo',
      sample.menuItemCodes,
      isDemoCode,
    ),
  ];
}

export type OutletTableEntry = { table: string; schema?: 'analytics' };

/**
 * Urutan hapus anak-ke-induk. Semua tabel ini memiliki kolom outlet_id kecuali
 * auth_sessions (dihapus lewat users). Tabel `outlets` dihapus terpisah setelah
 * verifikasi tidak ada sisa baris.
 */
export const OUTLET_TABLE_DELETE_ORDER: readonly OutletTableEntry[] = [
  { table: 'auth_sessions' },
  { table: 'fact_financial_event', schema: 'analytics' },
  { table: 'fact_sale_line', schema: 'analytics' },
  { table: 'fact_stock_movement', schema: 'analytics' },
  { table: 'dim_inventory_item', schema: 'analytics' },
  { table: 'etl_watermark', schema: 'analytics' },
  { table: 'transaction_item_components' },
  { table: 'inventory_reservations' },
  { table: 'stock_movements' },
  { table: 'monthly_stocktake_lines' },
  { table: 'monthly_stocktake_events' },
  { table: 'monthly_stocktakes' },
  { table: 'opened_inventory_packages' },
  { table: 'inventory_package_lots' },
  { table: 'goods_receipt_lines' },
  { table: 'goods_receipts' },
  { table: 'purchase_order_items' },
  { table: 'purchase_orders' },
  { table: 'order_financial_events' },
  { table: 'order_status_events' },
  { table: 'order_lines' },
  { table: 'orders' },
  { table: 'discount_preset_menus' },
  { table: 'discount_presets' },
  { table: 'recipe_size_variant_lines' },
  { table: 'recipe_size_variants' },
  { table: 'recipe_components' },
  { table: 'recipe_lines' },
  { table: 'inventory_recipes' },
  { table: 'recipe_version_components' },
  { table: 'recipe_versions' },
  { table: 'menu_modifier_group_options' },
  { table: 'menu_modifier_groups' },
  { table: 'modifier_options' },
  { table: 'modifier_groups' },
  { table: 'menu_availability_events' },
  { table: 'menu_price_history' },
  { table: 'menu_items' },
  { table: 'inventory_items' },
  { table: 'holiday_calendar' },
  { table: 'operating_expenses' },
  { table: 'suppliers' },
  { table: 'users' },
];

/**
 * Peta dependensi FK (anak -> induk) untuk tabel di atas. Dipakai tes untuk
 * memastikan urutan hapus tidak pernah melanggar constraint.
 * `monthly_stocktakes.previous_stocktake_id` menunjuk dirinya sendiri dan aman
 * karena seluruh baris outlet dihapus dalam satu pernyataan.
 */
export const OUTLET_TABLE_DEPENDENCIES: Readonly<Record<string, readonly string[]>> = {
  auth_sessions: ['users'],
  transaction_item_components: ['order_lines', 'inventory_items'],
  inventory_reservations: ['order_lines', 'inventory_items'],
  stock_movements: [
    'inventory_items',
    'goods_receipts',
    'order_lines',
    'users',
  ],
  monthly_stocktake_lines: ['monthly_stocktakes', 'inventory_items', 'users'],
  monthly_stocktake_events: ['monthly_stocktakes', 'users'],
  monthly_stocktakes: ['users'],
  opened_inventory_packages: [
    'inventory_items',
    'inventory_package_lots',
    'users',
  ],
  inventory_package_lots: ['inventory_items'],
  goods_receipt_lines: ['goods_receipts', 'inventory_items'],
  goods_receipts: ['suppliers', 'users'],
  purchase_order_items: ['purchase_orders', 'inventory_items'],
  purchase_orders: ['suppliers', 'users'],
  order_financial_events: ['orders', 'users'],
  order_status_events: ['orders', 'users'],
  order_lines: ['orders', 'menu_items', 'recipe_versions'],
  orders: ['discount_presets', 'users'],
  discount_presets: [],
  discount_preset_menus: ['discount_presets', 'menu_items'],
  recipe_size_variant_lines: [
    'recipe_size_variants',
    'inventory_items',
    'inventory_recipes',
  ],
  recipe_size_variants: ['inventory_recipes', 'menu_items'],
  recipe_components: ['inventory_recipes'],
  recipe_lines: ['inventory_recipes', 'menu_items', 'inventory_items'],
  inventory_recipes: ['menu_items'],
  recipe_version_components: ['recipe_versions', 'inventory_items'],
  recipe_versions: ['menu_items'],
  menu_modifier_group_options: ['menu_modifier_groups', 'modifier_options'],
  menu_modifier_groups: ['menu_items', 'modifier_groups'],
  modifier_options: ['modifier_groups', 'inventory_items'],
  modifier_groups: [],
  menu_availability_events: ['menu_items', 'users'],
  menu_price_history: ['menu_items'],
  menu_items: [],
  inventory_items: [],
  holiday_calendar: ['users'],
  operating_expenses: ['users'],
  suppliers: [],
  users: [],
};

export function assertIdentifier(identifier: string): string {
  if (!IDENTIFIER_PATTERN.test(identifier)) {
    throw new OutletDeletionError(
      'INCOMPLETE_DELETION',
      `Nama tabel/schema tidak valid: ${identifier}`,
    );
  }
  return identifier;
}

export function qualifyTable(entry: OutletTableEntry): string {
  return entry.schema
    ? `${assertIdentifier(entry.schema)}.${assertIdentifier(entry.table)}`
    : assertIdentifier(entry.table);
}

export function deletionSql(entry: OutletTableEntry): string {
  if (entry.table === 'auth_sessions' && !entry.schema) {
    return 'DELETE FROM auth_sessions WHERE user_id IN (SELECT id FROM users WHERE outlet_id = $1::uuid)';
  }
  return `DELETE FROM ${qualifyTable(entry)} WHERE outlet_id = $1::uuid`;
}

export function countSql(entry: OutletTableEntry): string {
  if (entry.table === 'auth_sessions' && !entry.schema) {
    return 'SELECT count(*)::bigint AS count FROM auth_sessions s JOIN users u ON u.id = s.user_id WHERE u.outlet_id = $1::uuid';
  }
  return `SELECT count(*)::bigint AS count FROM ${qualifyTable(entry)} WHERE outlet_id = $1::uuid`;
}

/** Semua tabel nyata yang menyimpan outlet_id; dipakai sebagai jaring verifikasi. */
export const OUTLET_TABLE_DISCOVERY_SQL = `
  SELECT c.table_schema AS schema, c.table_name AS table
  FROM information_schema.columns c
  JOIN information_schema.tables t
    ON t.table_schema = c.table_schema AND t.table_name = c.table_name
  WHERE c.column_name = 'outlet_id'
    AND t.table_type = 'BASE TABLE'
    AND c.table_schema IN ('public', 'analytics')
  ORDER BY c.table_schema, c.table_name`;

export function residualCountSql(schema: string, table: string): string {
  return `SELECT count(*)::bigint AS count FROM ${assertIdentifier(schema)}.${assertIdentifier(table)} WHERE outlet_id = $1::uuid`;
}

export const AUTH_SESSION_RESIDUAL_SQL =
  'SELECT count(*)::bigint AS count FROM auth_sessions s JOIN users u ON u.id = s.user_id WHERE u.outlet_id = $1::uuid';

export function buildDeletionOrderIndex(): Map<string, number> {
  return new Map(
    OUTLET_TABLE_DELETE_ORDER.map((entry, index) => [entry.table, index]),
  );
}

export const OUTLET_DELETION_TRANSACTION_TIMEOUT_MS = 300_000;

export type RowCounts = Map<string, number>;

type RawQueryClient = Pick<Prisma.TransactionClient, '$queryRawUnsafe'>;

async function readCount(
  client: RawQueryClient,
  sql: string,
  outletId: string,
): Promise<number> {
  const rows = await client.$queryRawUnsafe<{ count: bigint }[]>(sql, outletId);
  return Number(rows[0]?.count ?? 0);
}

export async function countOutletRows(
  client: RawQueryClient,
  outletId: string,
): Promise<RowCounts> {
  const values = await Promise.all(
    OUTLET_TABLE_DELETE_ORDER.map((entry) =>
      readCount(client, countSql(entry), outletId),
    ),
  );
  const counts: RowCounts = new Map();
  OUTLET_TABLE_DELETE_ORDER.forEach((entry, index) => {
    counts.set(
      entry.schema ? `${entry.schema}.${entry.table}` : entry.table,
      values[index],
    );
  });
  return counts;
}

/** Baris order/bahan/menu yang bukan milik fixture demo. */
export async function countNonDemoRows(
  tx: Prisma.TransactionClient,
  outletId: string,
): Promise<number> {
  const orderKeys = DEMO_ORDER_KEY_PREFIXES.map(
    (prefix) =>
      Prisma.sql`idempotency_key LIKE ${`${prefix}%`}`,
  );
  const codePrefixes = DEMO_CODE_PREFIXES.map(
    (prefix) => Prisma.sql`code LIKE ${`${prefix}%`}`,
  );
  const [orders] = await tx.$queryRaw<{ count: bigint }[]>(Prisma.sql`
    SELECT count(*)::bigint AS count FROM orders
    WHERE outlet_id = ${outletId}::uuid AND NOT (${Prisma.join(orderKeys, ' OR ')})`);
  const [items] = await tx.$queryRaw<{ count: bigint }[]>(Prisma.sql`
    SELECT count(*)::bigint AS count FROM inventory_items
    WHERE outlet_id = ${outletId}::uuid AND NOT (${Prisma.join(codePrefixes, ' OR ')})`);
  const [menus] = await tx.$queryRaw<{ count: bigint }[]>(Prisma.sql`
    SELECT count(*)::bigint AS count FROM menu_items
    WHERE outlet_id = ${outletId}::uuid AND NOT (${Prisma.join(codePrefixes, ' OR ')})`);
  return (
    Number(orders?.count ?? 0) +
    Number(items?.count ?? 0) +
    Number(menus?.count ?? 0)
  );
}

async function findResidualTables(
  tx: Prisma.TransactionClient,
  outletId: string,
): Promise<string[]> {
  const tables = await tx.$queryRawUnsafe<{ schema: string; table: string }[]>(
    OUTLET_TABLE_DISCOVERY_SQL,
  );
  const residuals: string[] = [];
  for (const entry of tables) {
    const count = await readCount(
      tx,
      residualCountSql(entry.schema, entry.table),
      outletId,
    );
    if (count > 0) residuals.push(`${entry.schema}.${entry.table}`);
  }
  if ((await readCount(tx, AUTH_SESSION_RESIDUAL_SQL, outletId)) > 0) {
    residuals.push('auth_sessions');
  }
  return residuals;
}

/**
 * Menghapus satu outlet dan seluruh datanya dalam satu transaksi.
 * Verifikasi sisa baris dijalankan sebelum baris outlet dihapus; bila ada tabel
 * yang terlewat, transaksi dibatalkan sehingga tidak ada perubahan setengah jadi.
 */
export async function applyOutletDeletion(
  prisma: PrismaClient,
  outletId: string,
): Promise<RowCounts> {
  return prisma.$transaction(
    async (tx) => {
      if ((await countNonDemoRows(tx, outletId)) > 0) {
        throw new OutletDeletionError(
          'NOT_A_DEMO_OUTLET',
          'Penghapusan dibatalkan: data non-demo muncul saat proses berjalan. Tidak ada perubahan.',
        );
      }

      const removed: RowCounts = new Map();
      for (const entry of OUTLET_TABLE_DELETE_ORDER) {
        const affected = await tx.$executeRawUnsafe(
          deletionSql(entry),
          outletId,
        );
        removed.set(
          entry.schema ? `${entry.schema}.${entry.table}` : entry.table,
          Number(affected),
        );
      }

      const residuals = await findResidualTables(tx, outletId);
      if (residuals.length > 0) {
        throw new OutletDeletionError(
          'INCOMPLETE_DELETION',
          `Penghapusan dibatalkan: masih ada baris pada ${residuals.join(', ')}. Tidak ada perubahan.`,
        );
      }

      const outletResult = await tx.outlet.deleteMany({
        where: { id: outletId },
      });
      if (outletResult.count !== 1) {
        throw new OutletDeletionError(
          'INCOMPLETE_DELETION',
          'Baris outlet tidak terhapus tepat satu. Tidak ada perubahan.',
        );
      }
      return removed;
    },
    { timeout: OUTLET_DELETION_TRANSACTION_TIMEOUT_MS, maxWait: 15_000 },
  );
}
