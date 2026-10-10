import {
  isDeactivationConfirmed,
  normalizeUserEmail,
  parseTestDatabaseTarget,
  TestUserDeactivationError,
} from './deactivate-test-user.service.js';
import {
  safeDeactivationCliError,
  testUserDeactivationHelp,
} from './deactivate-test-user.js';

describe('test account deactivation CLI contract', () => {
  it('documents dry-run, environment guard, and preserved history in help', () => {
    const help = testUserDeactivationHelp();
    expect(help).toContain('Default hanya menampilkan preview');
    expect(help).toContain('berakhiran _test atau _dev');
    expect(help).toContain('history tidak dihapus');
  });

  it('requires the exact phrase for a normalized email', () => {
    const email = normalizeUserEmail(' QA@Example.Test ');
    expect(isDeactivationConfirmed(`NONAKTIFKAN ${email}`, email)).toBe(true);
    expect(
      isDeactivationConfirmed(`NONAKTIFKAN ${email.toUpperCase()}`, email),
    ).toBe(false);
    expect(isDeactivationConfirmed(`NONAKTIFKAN ${email} `, email)).toBe(false);
  });

  it('blocks production database target before a Prisma client can be constructed', () => {
    expect(() =>
      parseTestDatabaseTarget('postgresql://user:secret@localhost:5432/live'),
    ).toThrow(TestUserDeactivationError);
  });

  it('maps operational errors to safe messages without including raw URL/password', () => {
    const message = safeDeactivationCliError({
      code: 'P1000',
      message: 'postgresql://tester:super-secret@localhost/live',
    });
    expect(message).toContain('Kredensial PostgreSQL ditolak');
    expect(message).not.toContain('super-secret');
    expect(message).not.toContain('postgresql://');
  });

  it('explains missing account and last Owner failures', () => {
    expect(
      safeDeactivationCliError(new TestUserDeactivationError('USER_NOT_FOUND')),
    ).toContain('Akun tidak ditemukan');
    expect(
      safeDeactivationCliError(
        new TestUserDeactivationError('LAST_ACTIVE_OWNER'),
      ),
    ).toContain('Owner aktif terakhir');
  });
});
