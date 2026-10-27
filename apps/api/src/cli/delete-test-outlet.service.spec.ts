import {
  AUTH_SESSION_RESIDUAL_SQL,
  assertDatabaseConfirmation,
  assertDeletionDatabaseAllowed,
  assertIdentifier,
  assertOutletNameConfirmation,
  buildDeletionOrderIndex,
  countSql,
  deleteOutletHelp,
  deletionSql,
  findDemoViolations,
  isSafeDatabaseSuffix,
  OUTLET_DELETE_ALLOWED_DATABASE_ENV,
  OUTLET_TABLE_DELETE_ORDER,
  OUTLET_TABLE_DEPENDENCIES,
  OutletDeletionError,
  parseDatabaseTarget,
  parseDeleteOutletArgs,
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
    ).toMatchObject({ apply: true });
    expect(parseDeleteOutletArgs(['--help'])).toEqual({ help: true });
    expect(deleteOutletHelp()).toContain('--confirm-outlet-name');
    expect(deleteOutletHelp()).toContain(OUTLET_DELETE_ALLOWED_DATABASE_ENV);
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
    ).toEqual({ databaseName: 'hallo_kafein_demo_test', host: 'db' });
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

describe('demo fixture guard', () => {
  it('accepts an outlet whose rows all carry demo markers', () => {
    expect(
      findDemoViolations({
        orderIdempotencyKeys: [
          'forecast-scenario-v1:outlet:item:order:2026-10-01',
          'forecast-demo-v1:outlet:item:order:2026-10-02',
        ],
        inventoryItemCodes: ['DEMO-SCN-BEANS', 'FORECAST-DEMO-BEANS'],
        menuItemCodes: ['DEMO-SCN-ESPRESSO', 'FORECAST-DEMO-1-DRINK'],
      }),
    ).toEqual([]);
  });

  it('accepts an outlet that has no sales or catalog yet', () => {
    expect(
      findDemoViolations({
        orderIdempotencyKeys: [],
        inventoryItemCodes: [],
        menuItemCodes: [],
      }),
    ).toEqual([]);
  });

  it('blocks real data on any of the three markers', () => {
    const violations = findDemoViolations({
      orderIdempotencyKeys: ['kasir-1730000000-abcd'],
      inventoryItemCodes: ['SUSU-FRESH'],
      menuItemCodes: ['LATTE'],
    });
    expect(violations.map((violation) => violation.label)).toEqual([
      'order dengan idempotency key non-demo',
      'bahan dengan kode non-demo',
      'menu dengan kode non-demo',
    ]);
    expect(violations[0].examples).toEqual(['kasir-1730000000-abcd']);
  });

  it('keeps at most five examples per violation', () => {
    const violations = findDemoViolations({
      orderIdempotencyKeys: ['a', 'b', 'c', 'd', 'e', 'f', 'g'],
      inventoryItemCodes: [],
      menuItemCodes: [],
    });
    expect(violations[0].examples).toHaveLength(5);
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
    expect(countSql({ table: 'fact_sale_line', schema: 'analytics' })).toContain(
      'FROM analytics.fact_sale_line',
    );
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
