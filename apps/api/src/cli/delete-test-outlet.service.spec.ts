import {
  AUTH_SESSION_RESIDUAL_SQL,
  assertDatabaseConfirmation,
  assertDeletionDatabaseAllowed,
  assertIdentifier,
  assertOutletNameConfirmation,
  buildDeletionOrderIndex,
  countSql,
  DEMO_INVENTORY_CODE_PREFIXES,
  DEMO_MENU_CODE_PREFIXES,
  DEMO_TABLE_RULES,
  deleteOutletHelp,
  deletionSql,
  demoRuleCoverageGaps,
  demoRuleKey,
  demoTableViolationSql,
  isSafeDatabaseSuffix,
  OUTLET_DELETE_ALLOWED_DATABASE_ENV,
  OUTLET_TABLE_DELETE_ORDER,
  OUTLET_TABLE_DEPENDENCIES,
  OutletDeletionError,
  parseDatabaseTarget,
  parseDeleteOutletArgs,
  productionApplyWarning,
  residualCountSql,
} from './delete-test-outlet.service.js';

const OUTLET_ID = '94db91c1-3478-4b8b-a32f-46ba0f3cd426';

describe('delete test outlet arguments', () => {
  it('defaults to a dry run', () => {
    expect(
      parseDeleteOutletArgs([
        '--outlet',
        OUTLET_ID,
        '--confirm-outlet-name',
        'Hallo.Kafein Demo',
        '--confirm-database',
        'hallo_kafein',
      ]),
    ).toEqual({
      help: false,
      outletId: OUTLET_ID,
      outletNameConfirmation: 'Hallo.Kafein Demo',
      confirmation: 'hallo_kafein',
      apply: false,
      confirmProduction: false,
    });
  });

  it('accepts --apply and --help', () => {
    expect(
      parseDeleteOutletArgs([
        '--apply',
        '--outlet',
        OUTLET_ID,
        '--confirm-outlet-name',
        'Demo',
        '--confirm-database',
        'hallo_test',
      ]),
    ).toMatchObject({ apply: true, confirmProduction: false });
    expect(
      parseDeleteOutletArgs([
        '--apply',
        '--confirm-production',
        '--outlet',
        OUTLET_ID,
        '--confirm-outlet-name',
        'Demo',
        '--confirm-database',
        'hallo_kafein',
      ]),
    ).toMatchObject({ apply: true, confirmProduction: true });
    expect(parseDeleteOutletArgs(['--help'])).toEqual({ help: true });
    expect(deleteOutletHelp()).toContain('--confirm-outlet-name');
    expect(deleteOutletHelp()).toContain(OUTLET_DELETE_ALLOWED_DATABASE_ENV);
    expect(deleteOutletHelp()).toContain('--confirm-production');
  });

  it('rejects incomplete, repeated, or malformed arguments', () => {
    expect(() => parseDeleteOutletArgs([])).toThrow(OutletDeletionError);
    expect(() =>
      parseDeleteOutletArgs([
        '--outlet',
        OUTLET_ID,
        '--confirm-database',
        'hallo_test',
      ]),
    ).toThrow('Wajib mengisi');
    expect(() =>
      parseDeleteOutletArgs([
        '--outlet',
        'bukan-uuid',
        '--confirm-outlet-name',
        'Demo',
        '--confirm-database',
        'hallo_test',
      ]),
    ).toThrow('UUID');
    expect(() =>
      parseDeleteOutletArgs(['--outlet', OUTLET_ID, '--apply', '--apply']),
    ).toThrow('tidak boleh diulang');
    expect(() =>
      parseDeleteOutletArgs([
        '--outlet',
        OUTLET_ID,
        '--confirm-production',
        '--confirm-production',
      ]),
    ).toThrow('tidak boleh diulang');
    expect(() =>
      parseDeleteOutletArgs(['--outlet', OUTLET_ID, '--outlet', OUTLET_ID]),
    ).toThrow('tidak boleh diulang');
  });
});

describe('database target guards', () => {
  it('parses the database name without exposing credentials', () => {
    expect(
      parseDatabaseTarget(
        'postgresql://demo:secret@db:5432/hallo_kafein_demo_test?schema=public',
      ),
    ).toEqual({
      databaseName: 'hallo_kafein_demo_test',
      host: 'db',
      schema: 'public',
    });
  });

  it('reads the schema from the URL and defaults to public', () => {
    expect(
      parseDatabaseTarget(
        'postgresql://demo:secret@db:5432/hallo_kafein_demo_test?schema=pos_it_123',
      ).schema,
    ).toBe('pos_it_123');
    expect(
      parseDatabaseTarget(
        'postgresql://demo:secret@db:5432/hallo_kafein_demo_test',
      ).schema,
    ).toBe('public');
    expect(() =>
      parseDatabaseTarget(
        'postgresql://demo:secret@db:5432/hallo_kafein_demo_test?schema=pos%3Bdrop',
      ),
    ).toThrow(OutletDeletionError);
  });

  it('rejects non-postgres and empty database names', () => {
    expect(() => parseDatabaseTarget('mysql://db/hallo')).toThrow(
      OutletDeletionError,
    );
    expect(() => parseDatabaseTarget('postgresql://db:5432')).toThrow(
      OutletDeletionError,
    );
  });

  it('accepts safe suffixes without an allowlist', () => {
    for (const name of [
      'hallo_kafein_staging',
      'hallo_kafein_stage',
      'hallo_kafein_test',
      'hallo-dev',
    ]) {
      expect(isSafeDatabaseSuffix(name)).toBe(true);
      expect(() => assertDeletionDatabaseAllowed(name, [])).not.toThrow();
    }
  });

  it('refuses a production database until it is allowlisted explicitly', () => {
    expect(() => assertDeletionDatabaseAllowed('hallo_kafein', [])).toThrow(
      'OUTLET_DELETE_ALLOWED_DATABASE=hallo_kafein',
    );
    expect(() =>
      assertDeletionDatabaseAllowed('hallo_kafein', ['hallo_kafein_staging']),
    ).toThrow(OutletDeletionError);
    expect(() =>
      assertDeletionDatabaseAllowed('hallo_kafein', ['hallo_kafein']),
    ).not.toThrow();
  });

  it('requires the database and outlet name to match exactly', () => {
    expect(() => assertDatabaseConfirmation('hallo', 'hallo')).not.toThrow();
    expect(() => assertDatabaseConfirmation('hallo', 'hallo_kafein')).toThrow(
      'tidak cocok',
    );
    expect(() =>
      assertOutletNameConfirmation(' Hallo.Kafein Demo ', 'Hallo.Kafein Demo'),
    ).not.toThrow();
    expect(() =>
      assertOutletNameConfirmation('Hallo Kafein', 'Hallo.Kafein Demo'),
    ).toThrow('tidak sama');
  });
});

describe('production apply warning', () => {
  const target = {
    databaseName: 'hallo_kafein',
    host: 'db',
    schema: 'public',
  };

  it('names the database, outlet, and the flag that unblocks the deletion', () => {
    const warning = productionApplyWarning(target, 'Hallo.Kafein Demo');
    expect(warning).toContain('PERINGATAN');
    expect(warning).toContain('"hallo_kafein"');
    expect(warning).toContain('"Hallo.Kafein Demo"');
    expect(warning).toContain('produksi');
    expect(warning).toContain('pg_dump');
    expect(warning).toContain('--confirm-production');
  });
});

describe('demo fixture rules', () => {
  const ruleFor = (table: string, schema?: 'analytics') => {
    const rule = DEMO_TABLE_RULES.find(
      (candidate) => candidate.table === table && candidate.schema === schema,
    );
    expect(rule).toBeDefined();
    return rule!;
  };

  it('covers every table in the deletion plan exactly once', () => {
    expect(demoRuleCoverageGaps()).toEqual([]);
    const keys = DEMO_TABLE_RULES.map(demoRuleKey);
    expect(new Set(keys).size).toBe(OUTLET_TABLE_DELETE_ORDER.length);
  });

  it('traces every fixture table to the demo markers', () => {
    expect(demoTableViolationSql(ruleFor('orders'))).toContain(
      "idempotency_key LIKE 'forecast-scenario-v1:%'",
    );
    expect(demoTableViolationSql(ruleFor('orders'))).toContain(
      "idempotency_key LIKE 'forecast-demo-v1:%'",
    );
    expect(demoTableViolationSql(ruleFor('orders'))).toContain('AND NOT (');
    expect(demoTableViolationSql(ruleFor('menu_items'))).toContain(
      "code LIKE 'DEMO-%'",
    );
    expect(demoTableViolationSql(ruleFor('inventory_items'))).toContain(
      "code LIKE 'DEMO-SCN-%'",
    );
    expect(demoTableViolationSql(ruleFor('inventory_items'))).toContain(
      "code LIKE 'FORECAST-DEMO-%'",
    );
    expect(demoTableViolationSql(ruleFor('order_lines'))).toContain(
      'order_id IN (SELECT id FROM orders',
    );
    expect(demoTableViolationSql(ruleFor('stock_movements'))).toContain(
      "idempotency_key LIKE 'forecast-scenario-v1:%'",
    );
    expect(
      demoTableViolationSql(ruleFor('fact_stock_movement', 'analytics')),
    ).toContain('movement_id IN (SELECT id FROM stock_movements');
    expect(demoTableViolationSql(ruleFor('inventory_recipes'))).toContain(
      'menu_item_id IN (SELECT id FROM menu_items',
    );
    expect(demoTableViolationSql(ruleFor('recipe_lines'))).toContain(
      'recipe_id IN (SELECT id FROM inventory_recipes',
    );
    expect(
      demoTableViolationSql(ruleFor('fact_sale_line', 'analytics')),
    ).toContain(
      'FROM analytics.fact_sale_line WHERE outlet_id = $1::uuid AND NOT (order_id IN (SELECT id FROM orders',
    );
    expect(
      demoTableViolationSql(ruleFor('dim_inventory_item', 'analytics')),
    ).toContain('inventory_item_id IN (SELECT id FROM inventory_items');
  });

  it('accepts the codes the scenario and legacy seeds actually write', () => {
    const matches = (prefixes: readonly string[], code: string) =>
      prefixes.some((prefix) => code.startsWith(prefix));

    for (const code of ['DEMO-ESP', 'DEMO-LAT', 'DEMO-EKS']) {
      expect(matches(DEMO_MENU_CODE_PREFIXES, code)).toBe(true);
    }
    for (const code of ['DEMO-SCN-BEANS', 'DEMO-SCN-CUP']) {
      expect(matches(DEMO_INVENTORY_CODE_PREFIXES, code)).toBe(true);
    }
    for (const code of ['FORECAST-DEMO-1-DRINK', 'FORECAST-DEMO-BEANS']) {
      expect(matches(DEMO_MENU_CODE_PREFIXES, code)).toBe(true);
      expect(matches(DEMO_INVENTORY_CODE_PREFIXES, code)).toBe(true);
    }
    for (const code of ['LATTE', 'SUSU-FRESH']) {
      expect(matches(DEMO_MENU_CODE_PREFIXES, code)).toBe(false);
      expect(matches(DEMO_INVENTORY_CODE_PREFIXES, code)).toBe(false);
    }
  });

  it('requires tables the seed never writes to be empty', () => {
    for (const table of [
      'suppliers',
      'purchase_orders',
      'purchase_order_items',
      'goods_receipts',
      'goods_receipt_lines',
      'monthly_stocktakes',
      'monthly_stocktake_lines',
      'monthly_stocktake_events',
      'operating_expenses',
      'holiday_calendar',
      'discount_presets',
      'discount_preset_menus',
      'modifier_groups',
      'modifier_options',
      'menu_modifier_groups',
      'menu_modifier_group_options',
      'recipe_size_variants',
      'recipe_size_variant_lines',
      'recipe_versions',
      'recipe_version_components',
      'recipe_components',
      'inventory_package_lots',
      'opened_inventory_packages',
      'menu_availability_events',
      'menu_price_history',
    ]) {
      expect(ruleFor(table).kind).toBe('never-seeded');
      expect(demoTableViolationSql(ruleFor(table))).toBe(
        `SELECT count(*)::bigint AS count FROM ${table} WHERE outlet_id = $1::uuid`,
      );
    }
  });

  it('skips only derived rows that cannot carry a fixture marker', () => {
    expect(ruleFor('users').kind).toBe('derived');
    expect(ruleFor('auth_sessions').kind).toBe('derived');
    expect(ruleFor('etl_watermark', 'analytics').kind).toBe('derived');
    expect(demoTableViolationSql(ruleFor('users'))).toBeNull();
    expect(
      demoTableViolationSql(ruleFor('etl_watermark', 'analytics')),
    ).toBeNull();
  });
});

describe('deletion plan', () => {
  it('lists every table exactly once', () => {
    const tables = OUTLET_TABLE_DELETE_ORDER.map((entry) => entry.table);
    expect(new Set(tables).size).toBe(tables.length);
    expect(tables).toHaveLength(43);
  });

  it('deletes children before parents for every declared foreign key', () => {
    const orderIndex = buildDeletionOrderIndex();
    for (const [child, parents] of Object.entries(OUTLET_TABLE_DEPENDENCIES)) {
      const childIndex = orderIndex.get(child);
      expect(childIndex).toBeDefined();
      for (const parent of parents) {
        const parentIndex = orderIndex.get(parent);
        expect(parentIndex).toBeDefined();
        expect(`${child}(${childIndex}) < ${parent}(${parentIndex})`).toBe(
          childIndex! < parentIndex!
            ? `${child}(${childIndex}) < ${parent}(${parentIndex})`
            : `URUTAN SALAH: ${child} harus dihapus sebelum ${parent}`,
        );
      }
    }
  });

  it('covers every planned public table in the dependency map', () => {
    const planned = OUTLET_TABLE_DELETE_ORDER.filter(
      (entry) => !entry.schema,
    ).map((entry) => entry.table);
    const documented = Object.keys(OUTLET_TABLE_DEPENDENCIES);
    expect([...planned].sort()).toEqual([...documented].sort());
  });

  it('deletes analytics rows and warehouse watermarks before the outlet', () => {
    const tables = OUTLET_TABLE_DELETE_ORDER.map((entry) =>
      entry.schema ? `${entry.schema}.${entry.table}` : entry.table,
    );
    for (const table of [
      'analytics.fact_sale_line',
      'analytics.fact_stock_movement',
      'analytics.fact_financial_event',
      'analytics.dim_inventory_item',
      'analytics.etl_watermark',
    ]) {
      expect(tables).toContain(table);
    }
    expect(tables.at(-1)).toBe('users');
  });
});

describe('SQL builders', () => {
  it('scopes every delete to the outlet id parameter', () => {
    for (const entry of OUTLET_TABLE_DELETE_ORDER) {
      const sql = deletionSql(entry);
      expect(sql).toContain('$1::uuid');
      expect(sql).toContain('DELETE FROM');
      expect(sql.startsWith('DELETE FROM ')).toBe(true);
    }
    expect(deletionSql({ table: 'auth_sessions' })).toContain(
      'SELECT id FROM users WHERE outlet_id = $1::uuid',
    );
    expect(deletionSql({ table: 'menu_items', schema: 'analytics' })).toContain(
      'DELETE FROM analytics.menu_items',
    );
  });

  it('builds counting queries for each scope', () => {
    expect(countSql({ table: 'orders' })).toContain('FROM orders');
    expect(countSql({ table: 'auth_sessions' })).toContain('JOIN users u');
    expect(
      countSql({ table: 'fact_sale_line', schema: 'analytics' }),
    ).toContain('FROM analytics.fact_sale_line');
    expect(AUTH_SESSION_RESIDUAL_SQL).toContain('JOIN users u');
  });

  it('refuses identifiers that could escape the intended table', () => {
    expect(() => assertIdentifier('orders; DROP TABLE users')).toThrow(
      OutletDeletionError,
    );
    expect(() => assertIdentifier('Orders')).toThrow(OutletDeletionError);
    expect(() => residualCountSql('public', 'orders"--')).toThrow(
      OutletDeletionError,
    );
    expect(residualCountSql('public', 'orders')).toContain(
      'FROM public.orders WHERE outlet_id = $1::uuid',
    );
  });
});
