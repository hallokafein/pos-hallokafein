import {
  SCENARIO_INGREDIENTS,
  SCENARIO_MENUS,
} from './forecast-scenario.service.js';

export type SeedKind = 'minimal' | 'scenario';

export const MINIMAL_SEED_PREFIX = 'forecast-demo-v1:';
export const SCENARIO_SEED_PREFIX_CLEANUP = 'forecast-scenario-v1:';

export type CleanupArgs =
  | { help: true }
  | {
      help: false;
      seed: SeedKind | 'all';
      confirmation: string;
      outletId?: string;
      apply: boolean;
    };

export function parseCleanupArgs(args: string[]): CleanupArgs {
  const values: Record<string, string> = {};
  let apply = false;
  const supported = new Set(['--seed', '--confirm-database', '--outlet']);
  for (let i = 0; i < args.length; i += 1) {
    const name = args[i];
    if (name === '--help' || name === '-h') return { help: true };
    if (name === '--apply') {
      if (apply) throw new Error('Argumen --apply tidak boleh diulang.');
      apply = true;
      continue;
    }
    if (!supported.has(name) || !args[i + 1] || args[i + 1].startsWith('--')) {
      throw new Error(
        'Argumen tidak valid. Jalankan perintah dengan --help untuk petunjuk.',
      );
    }
    if (values[name]) throw new Error(`Argumen ${name} tidak boleh diulang.`);
    values[name] = args[i + 1];
    i += 1;
  }
  if (!values['--confirm-database']) {
    throw new Error(
      'Wajib mengisi --confirm-database. Jalankan dengan --help.',
    );
  }
  const seed = (values['--seed'] ?? 'all') as SeedKind | 'all';
  if (!['minimal', 'scenario', 'all'].includes(seed)) {
    throw new Error('Nilai --seed harus minimal, scenario, atau all.');
  }
  const outletId = values['--outlet'];
  if (
    outletId &&
    !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(
      outletId,
    )
  ) {
    throw new Error('ID outlet harus UUID yang valid.');
  }
  return {
    help: false,
    seed,
    confirmation: values['--confirm-database'],
    outletId,
    apply,
  };
}

export type SeedSelection = {
  kinds: SeedKind[];
  /** Idempotency key prefixes owned by the seed fixtures. */
  prefixes: string[];
  /** Exact item codes for the scenario fixture. */
  scenarioItemCodes: string[];
  /** Exact menu codes for the scenario fixture. */
  scenarioMenuCodes: string[];
  /** Minimal fixture codes share this prefix (items and their -DRINK menus). */
  minimalCodePrefix: string;
};

export function selectSeedFixtures(seed: SeedKind | 'all'): SeedSelection {
  const kinds: SeedKind[] = seed === 'all' ? ['minimal', 'scenario'] : [seed];
  const prefixes: string[] = [];
  if (kinds.includes('minimal')) prefixes.push(MINIMAL_SEED_PREFIX);
  if (kinds.includes('scenario')) prefixes.push(SCENARIO_SEED_PREFIX_CLEANUP);
  return {
    kinds,
    prefixes,
    scenarioItemCodes: kinds.includes('scenario')
      ? SCENARIO_INGREDIENTS.map((item) => item.code)
      : [],
    scenarioMenuCodes: kinds.includes('scenario')
      ? SCENARIO_MENUS.map((menu) => menu.code)
      : [],
    minimalCodePrefix: 'FORECAST-DEMO-',
  };
}

export function cleanupHelp(): string {
  return [
    'Hapus fixture seed Forecast (minimal dan/atau skenario) dari database staging.',
    '',
    'Default hanya menghitung baris yang akan dihapus (DRY RUN). Tambahkan --apply',
    'untuk benar-benar menghapus, di dalam satu transaksi. Backup database lebih dulu.',
    '',
    'Yang dihapus hanya baris milik fixture:',
    '  minimal  : order/line/komponen/gerakan stok berprefix forecast-demo-v1,',
    '             bahan FORECAST-DEMO-* dan menu *-DRINK, termasuk baris analytics.',
    '  scenario : order/line/komponen/gerakan stok berprefix forecast-scenario-v1,',
    '             bahan DEMO-SCN-* dan menu demo DEMO-*, termasuk baris analytics.',
    '',
    'Penghapusan dibatalkan bila ditemukan data lain yang memakai fixture: penjualan',
    'nyata atas menu demo, gerakan stok non-fixture, resep lain yang memakai bahan demo,',
    'purchase order/goods receipt/stocktake/package lot/reservasi/modifier yang menunjuk',
    'ke bahan demo. Selesaikan data tersebut secara manual lalu jalankan ulang.',
    '',
    'Hanya PostgreSQL dengan suffix _staging/_stage/_test/_dev yang diizinkan; nama tanpa',
    'suffix perlu DEPLOYMENT_ENVIRONMENT=staging dan FORECAST_SEED_ALLOWED_DATABASES',
    '(host opsional lewat FORECAST_SEED_ALLOWED_DATABASE_HOSTS).',
    '',
    'Dari /workspace/apps/api di container API staging:',
    '  node dist/cli/forecast-seed-cleanup.js --confirm-database <nama_database> [--seed minimal|scenario|all] [--outlet <UUID>] [--apply]',
    '',
    'Contoh:',
    '  node dist/cli/forecast-seed-cleanup.js --confirm-database hallo_kafein_staging',
    '  node dist/cli/forecast-seed-cleanup.js --confirm-database hallo_kafein_staging --apply',
  ].join('\n');
}
