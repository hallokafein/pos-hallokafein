import path from 'node:path';
import { createInterface } from 'node:readline/promises';
import { stdin, stdout } from 'node:process';
import { PrismaPg } from '@prisma/adapter-pg';
import dotenv from 'dotenv';
import { PrismaClient } from '../generated/prisma/client.js';
import {
  deactivateTestUser,
  findTestUserForDeactivation,
  isDeactivationConfirmed,
  normalizeUserEmail,
  parseTestDatabaseTarget,
  TestUserDeactivationError,
} from './deactivate-test-user.service.js';

const apiDirectory = path.resolve(
  path.dirname(process.argv[1] ?? process.cwd()),
  '../..',
);

export function testUserDeactivationHelp(): string {
  return [
    'Nonaktifkan satu akun pada database dev/test.',
    'Penggunaan: npm run user:deactivate:test --workspace @hallo-kafein/api',
    'Default hanya menampilkan preview. Ketik NONAKTIFKAN <email> untuk menonaktifkan akun dan mencabut sesi.',
    'Hanya database PostgreSQL dengan nama berakhiran _test atau _dev yang diizinkan.',
    'User, order, inventory, dan audit history tidak dihapus.',
  ].join('\n');
}

export function safeDeactivationCliError(error: unknown): string {
  if (error instanceof TestUserDeactivationError) {
    switch (error.code) {
      case 'DATABASE_NOT_TEST':
        return 'Database ditolak. CLI hanya berjalan pada PostgreSQL database yang namanya berakhiran _test atau _dev.';
      case 'USER_NOT_FOUND':
        return 'Akun tidak ditemukan. Tidak ada perubahan yang dilakukan.';
      case 'LAST_ACTIVE_OWNER':
        return 'Akun ini adalah Owner aktif terakhir di outlet tersebut. Tidak ada perubahan yang dilakukan.';
      case 'USER_CHANGED':
        return 'Status akun berubah saat proses berjalan. Tidak ada perubahan yang diselesaikan; periksa ulang lalu coba lagi.';
    }
  }
  const code = findErrorCode(error);
  if (code === '28P01' || code === 'P1000') {
    return 'Kredensial PostgreSQL ditolak. Periksa konfigurasi lokal DATABASE_URL.';
  }
  if (code === 'ECONNREFUSED' || code === '08001' || code === 'P1001') {
    return 'Tidak dapat terhubung ke database dev/test. Periksa host dan pastikan server database berjalan.';
  }
  if (code === '3D000' || code === 'P1003') {
    return 'Database dev/test tidak ditemukan. Periksa nama database pada konfigurasi lokal.';
  }
  if (code === '42P01' || code === 'P2021' || code === 'P2022') {
    return 'Schema database belum tersedia. Siapkan database test dan jalankan migrasi pada database tersebut.';
  }
  return `Operasi gagal${code ? ` (kode ${code})` : ''}. Pesan teknis disembunyikan agar kredensial tidak tercetak.`;
}

export async function deactivateOnlyAfterExactConfirmation<T>(
  confirmation: string,
  normalizedEmail: string,
  deactivate: (email: string) => Promise<T>,
): Promise<{ confirmed: false } | { confirmed: true; result: T }> {
  if (!isDeactivationConfirmed(confirmation, normalizedEmail)) {
    return { confirmed: false };
  }
  return { confirmed: true, result: await deactivate(normalizedEmail) };
}

function findErrorCode(error: unknown): string | undefined {
  const visited = new Set<object>();
  let current = error;
  while (current && typeof current === 'object' && !visited.has(current)) {
    visited.add(current);
    const wrapped = current as {
      code?: unknown;
      cause?: unknown;
      originalError?: unknown;
    };
    if (typeof wrapped.code === 'string') return wrapped.code;
    current = wrapped.cause ?? wrapped.originalError;
  }
  return undefined;
}

async function run(): Promise<void> {
  const args = process.argv.slice(2);
  if (args.includes('--help') || args.includes('-h')) {
    console.log(testUserDeactivationHelp());
    return;
  }
  if (args.length > 0) {
    throw new Error('CLI tidak menerima argumen lain selain --help.');
  }
  if (!stdin.isTTY || !stdout.isTTY) {
    throw new Error(
      'CLI memerlukan terminal interaktif; tidak ada perubahan yang dilakukan.',
    );
  }

  dotenv.config({ path: path.join(apiDirectory, '.env.local'), quiet: true });
  dotenv.config({ path: path.join(apiDirectory, '.env'), quiet: true });
  const connectionString = process.env.DATABASE_URL;
  if (!connectionString) {
    throw new Error(
      'DATABASE_URL belum diatur pada konfigurasi lokal apps/api.',
    );
  }
  const target = parseTestDatabaseTarget(connectionString);
  console.log(`Database target: ${target.databaseName} @ ${target.host}`);
  console.log(
    'Mode preview: database tidak diubah kecuali konfirmasi eksplisit diberikan.',
  );

  const prisma = new PrismaClient({
    adapter: new PrismaPg({ connectionString }),
  });
  try {
    await prisma.$connect();
    const input = createInterface({ input: stdin, output: stdout });
    let normalizedEmail: string;
    try {
      normalizedEmail = normalizeUserEmail(
        await input.question('Email akun test: '),
      );
    } finally {
      input.close();
    }
    if (!normalizedEmail) {
      console.log('Email kosong; tidak ada perubahan yang dilakukan.');
      return;
    }

    const user = await findTestUserForDeactivation(prisma, normalizedEmail);
    if (!user) throw new TestUserDeactivationError('USER_NOT_FOUND');

    console.log('\nPreview akun:');
    console.log(`  Nama   : ${user.name}`);
    console.log(`  Email  : ${user.email}`);
    console.log(`  Role   : ${user.role}`);
    console.log(`  Outlet : ${user.outlet.name} (${user.outletId})`);
    console.log(`  Status : ${user.isActive ? 'aktif' : 'sudah nonaktif'}`);
    console.log(
      `  Sesi   : ${user._count.sessions} (akan dicabut saat konfirmasi)`,
    );
    console.log(
      '  Data order, refund/void, inventory, dan audit tetap dipertahankan.',
    );

    const confirmationInput = createInterface({ input: stdin, output: stdout });
    let confirmation: string;
    try {
      confirmation = await confirmationInput.question(
        `\nUntuk menonaktifkan akun ini, ketik NONAKTIFKAN ${normalizedEmail}: `,
      );
    } finally {
      confirmationInput.close();
    }
    const outcome = await deactivateOnlyAfterExactConfirmation(
      confirmation,
      normalizedEmail,
      (email) => deactivateTestUser(prisma, email),
    );
    if (!outcome.confirmed) {
      console.log(
        'Konfirmasi tidak cocok; tidak ada perubahan yang dilakukan.',
      );
      return;
    }
    const result = outcome.result;
    console.log('\nAkun berhasil dinonaktifkan.');
    console.log(`  Email          : ${result.email}`);
    console.log(`  Outlet         : ${result.outletName} (${result.outletId})`);
    console.log(`  Sesi dicabut   : ${result.revokedSessions}`);
    console.log('  Riwayat bisnis : dipertahankan');
  } finally {
    await prisma.$disconnect();
  }
}

if (path.basename(process.argv[1] ?? '') === 'deactivate-test-user.ts') {
  run().catch((error: unknown) => {
    console.error(safeDeactivationCliError(error));
    process.exitCode = 1;
  });
}
