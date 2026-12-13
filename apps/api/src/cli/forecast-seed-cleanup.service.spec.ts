import {
  cleanupHelp,
  MINIMAL_SEED_PREFIX,
  SCENARIO_SEED_PREFIX_CLEANUP,
  parseCleanupArgs,
  selectSeedFixtures,
} from './forecast-seed-cleanup.service.js';
import {
  SCENARIO_INGREDIENTS,
  SCENARIO_MENUS,
} from './forecast-scenario.service.js';

describe('forecast seed cleanup arguments', () => {
  it('defaults to a dry run for all seeds', () => {
    expect(parseCleanupArgs(['--confirm-database', 'hallo_staging'])).toEqual({
      help: false,
      seed: 'all',
      confirmation: 'hallo_staging',
      apply: false,
    });
  });

  it('accepts --apply, --seed, and --outlet', () => {
    const outlet = '94db91c1-3478-4b8b-a32f-46ba0f3cd426';
    expect(
      parseCleanupArgs([
        '--confirm-database',
        'hallo_staging',
        '--seed',
        'scenario',
        '--outlet',
        outlet,
        '--apply',
      ]),
    ).toEqual({
      help: false,
      seed: 'scenario',
      confirmation: 'hallo_staging',
      outletId: outlet,
      apply: true,
    });
  });

  it('supports --help without a database', () => {
    expect(parseCleanupArgs(['--help'])).toEqual({ help: true });
    expect(cleanupHelp()).toContain('--apply');
    expect(cleanupHelp()).toContain('forecast-seed-cleanup.js');
  });

  it('rejects malformed arguments before touching the database', () => {
    expect(() => parseCleanupArgs([])).toThrow('Wajib');
    expect(() =>
      parseCleanupArgs([
        '--confirm-database',
        'hallo_staging',
        '--seed',
        'lain',
      ]),
    ).toThrow('--seed');
    expect(() =>
      parseCleanupArgs([
        '--confirm-database',
        'hallo_staging',
        '--outlet',
        'bukan-uuid',
      ]),
    ).toThrow('UUID');
    expect(() =>
      parseCleanupArgs([
        '--confirm-database',
        'hallo_staging',
        '--apply',
        '--apply',
      ]),
    ).toThrow('tidak boleh diulang');
    expect(() => parseCleanupArgs(['--confirm-database'])).toThrow(
      'Argumen tidak valid',
    );
  });
});

describe('forecast seed cleanup selection', () => {
  it('selects both fixtures with their exact codes', () => {
    const selection = selectSeedFixtures('all');
    expect(selection.kinds).toEqual(['minimal', 'scenario']);
    expect(selection.prefixes).toEqual([
      MINIMAL_SEED_PREFIX,
      SCENARIO_SEED_PREFIX_CLEANUP,
    ]);
    expect(selection.scenarioItemCodes).toEqual(
      SCENARIO_INGREDIENTS.map((item) => item.code),
    );
    expect(selection.scenarioMenuCodes).toEqual(
      SCENARIO_MENUS.map((menu) => menu.code),
    );
  });

  it('limits deletion scope when one seed is selected', () => {
    const minimal = selectSeedFixtures('minimal');
    expect(minimal.prefixes).toEqual([MINIMAL_SEED_PREFIX]);
    expect(minimal.scenarioItemCodes).toEqual([]);
    expect(minimal.scenarioMenuCodes).toEqual([]);

    const scenario = selectSeedFixtures('scenario');
    expect(scenario.prefixes).toEqual([SCENARIO_SEED_PREFIX_CLEANUP]);
    expect(scenario.scenarioItemCodes).toHaveLength(
      SCENARIO_INGREDIENTS.length,
    );
    expect(scenario.scenarioMenuCodes).toHaveLength(SCENARIO_MENUS.length);
  });
});
