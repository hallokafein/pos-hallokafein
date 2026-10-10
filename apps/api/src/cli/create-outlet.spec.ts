import {
  isCreateOutletEntrypoint,
  OutletInputError,
  safeOutletCliError,
  validateOutletInput,
} from './create-outlet.js';

describe('outlet provisioning CLI', () => {
  it('recognizes both TypeScript and compiled JavaScript CLI entrypoints', () => {
    expect(
      isCreateOutletEntrypoint('/workspace/apps/api/src/cli/create-outlet.ts'),
    ).toBe(true);
    expect(
      isCreateOutletEntrypoint('/workspace/apps/api/dist/cli/create-outlet.js'),
    ).toBe(true);
    expect(isCreateOutletEntrypoint('/workspace/apps/api/dist/main.js')).toBe(
      false,
    );
  });

  it('trims names and normalizes the Owner email before database insertion', () => {
    expect(
      validateOutletInput({
        outletName: '  Kopi Cabang  ',
        ownerName: '  Owner Baru  ',
        email: '  OWNER@EXAMPLE.COM ',
        password: 'password-owner-123',
        ownerPin: '123789',
      }),
    ).toEqual({
      outletName: 'Kopi Cabang',
      ownerName: 'Owner Baru',
      email: 'owner@example.com',
      password: 'password-owner-123',
      ownerPin: '123789',
    });
  });

  it.each([
    ['short password', { password: 'short' }],
    ['non-numeric PIN', { ownerPin: '12AB89' }],
    ['short PIN', { ownerPin: '12345' }],
    ['invalid email', { email: 'not-an-email' }],
    ['short outlet name', { outletName: 'x' }],
  ])('rejects invalid %s before opening the database', (_label, override) => {
    const input = {
      outletName: 'Kopi Cabang',
      ownerName: 'Owner Baru',
      email: 'owner@example.com',
      password: 'password-owner-123',
      ownerPin: '123789',
      ...override,
    };
    expect(() => validateOutletInput(input)).toThrow(OutletInputError);
  });

  it('explains rejected database credentials without exposing connection details', () => {
    const message = safeOutletCliError({
      code: 'P1000',
      message: 'password=do-not-print',
    });
    expect(message).toContain('Kredensial PostgreSQL ditolak');
    expect(message).not.toContain('do-not-print');
  });

  it('tells operators to deploy migrations when the schema is missing', () => {
    expect(safeOutletCliError({ code: 'P2021' })).toContain(
      'npm run db:deploy',
    );
  });
});
