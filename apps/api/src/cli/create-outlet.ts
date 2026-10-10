import path from 'node:path';
import { emitKeypressEvents } from 'node:readline';
import { PrismaPg } from '@prisma/adapter-pg';
import { validateSync } from 'class-validator';
import { plainToInstance } from 'class-transformer';
import dotenv from 'dotenv';
import { CreateOutletDto } from '../auth/auth.dto.js';
import {
  createOutletAndOwner,
  OutletProvisioningError,
  type NewOutletOwner,
} from '../auth/outlet-provisioning.js';
import { PrismaClient } from '../generated/prisma/client.js';

const cliEntryPath = process.argv[1] ?? '';
const cliEntryName = path.basename(cliEntryPath).replace(/\.(?:js|ts)$/, '');
const apiDirectory =
  cliEntryName === 'create-outlet'
    ? path.resolve(path.dirname(cliEntryPath), '../..')
    : process.cwd();

export function isCreateOutletEntrypoint(entryPath: string): boolean {
  return (
    path.basename(entryPath).replace(/\.(?:js|ts)$/, '') === 'create-outlet'
  );
}

export class OutletInputError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'OutletInputError';
  }
}

export function safeOutletCliError(error: unknown): string {
  if (error instanceof OutletInputError) return error.message;
  if (error instanceof OutletProvisioningError) {
    return 'Email tersebut sudah terdaftar. Tidak ada outlet baru yang dibuat.';
  }

  const code = findDatabaseErrorCode(error);
  if (code === '28P01' || code === 'P1000') {
    return 'Kredensial PostgreSQL ditolak. Periksa username/password pada DATABASE_URL di apps/api/.env.local atau apps/api/.env.';
  }
  if (code === 'ECONNREFUSED' || code === '08001' || code === 'P1001') {
    return 'Tidak dapat terhubung ke PostgreSQL. Periksa host/port DATABASE_URL dan pastikan server database berjalan.';
  }
  if (code === '3D000' || code === 'P1003') {
    return 'Database pada DATABASE_URL tidak ditemukan. Periksa nama database.';
  }
  if (code === '42P01' || code === 'P2021' || code === 'P2022') {
    return 'Tabel/schema belum sesuai. Jalankan npm run db:deploy sebelum mendaftarkan outlet.';
  }

  return `Pendaftaran gagal saat mengakses database${code ? ` (kode ${code})` : ''}. Periksa DATABASE_URL dan jalankan npm run db:deploy. Pesan teknis disembunyikan agar kredensial tidak tercetak.`;
}

function findDatabaseErrorCode(error: unknown): string | undefined {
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

export function validateOutletInput(input: NewOutletOwner): NewOutletOwner {
  const normalized = {
    ...input,
    outletName: input.outletName.trim(),
    ownerName: input.ownerName.trim(),
    email: input.email.trim().toLowerCase(),
  };
  const errors = validateSync(plainToInstance(CreateOutletDto, normalized));
  if (errors.length > 0) {
    const messages = errors.flatMap((error) =>
      Object.values(error.constraints ?? {}),
    );
    throw new OutletInputError(messages.join('; '));
  }
  return normalized;
}

async function promptValue(label: string, hidden = false): Promise<string> {
  const input = process.stdin;
  if (!input.isTTY || !process.stdout.isTTY) {
    throw new Error(
      'CLI harus dijalankan dari terminal interaktif agar password dan PIN tidak terlihat.',
    );
  }

  emitKeypressEvents(input);
  const terminal = input as typeof input & {
    setRawMode?: (enabled: boolean) => void;
    isRaw?: boolean;
  };
  if (typeof terminal.setRawMode !== 'function') {
    throw new Error(
      'Terminal ini tidak mendukung input tersembunyi; jalankan CLI di PowerShell atau terminal lokal.',
    );
  }
  const wasRaw = terminal.isRaw ?? false;
  let value = '';
  process.stdout.write(`${label}: `);
  terminal.setRawMode(true);
  input.resume();

  return new Promise((resolve, reject) => {
    const finish = (error?: Error) => {
      input.off('keypress', onKeypress);
      terminal.setRawMode?.(wasRaw);
      input.pause();
      process.stdout.write('\n');
      if (error) reject(error);
      else resolve(value);
    };
    const onKeypress = (
      character: string,
      key: { name?: string; ctrl?: boolean },
    ) => {
      if (key.ctrl && key.name === 'c') {
        finish(new Error('Pendaftaran dibatalkan.'));
      } else if (key.name === 'return' || key.name === 'enter') {
        finish();
      } else if (key.name === 'backspace' || key.name === 'delete') {
        value = value.slice(0, -1);
        if (!hidden) {
          process.stdout.write(
            String.fromCharCode(8) + ' ' + String.fromCharCode(8),
          );
        }
      } else if (!key.ctrl && character) {
        value += character;
        if (!hidden) process.stdout.write(character);
      }
    };
    input.on('keypress', onKeypress);
  });
}

async function collectInput(): Promise<NewOutletOwner> {
  const outletName = await promptValue('Nama outlet');
  const ownerName = await promptValue('Nama Owner pertama');
  const email = await promptValue('Email Owner');
  const password = await promptValue(
    'Password Owner (12–128 karakter, input disembunyikan)',
    true,
  );
  const passwordConfirmation = await promptValue('Ulangi password Owner', true);
  if (password !== passwordConfirmation) {
    throw new OutletInputError('Konfirmasi password tidak cocok.');
  }
  const ownerPin = await promptValue(
    'PIN Owner (6–12 digit, input disembunyikan)',
    true,
  );
  const pinConfirmation = await promptValue('Ulangi PIN Owner', true);
  if (ownerPin !== pinConfirmation) {
    throw new OutletInputError('Konfirmasi PIN tidak cocok.');
  }
  const input = validateOutletInput({
    outletName,
    ownerName,
    email,
    password,
    ownerPin,
  });
  const confirmation = await promptValue(
    'Ketik BUAT untuk menyimpan pendaftaran',
  );
  if (confirmation !== 'BUAT') {
    throw new OutletInputError(
      'Pendaftaran dibatalkan; tidak ada data yang dibuat.',
    );
  }
  return input;
}

async function run(): Promise<void> {
  if (
    process.argv
      .slice(2)
      .some((argument) => argument === '--help' || argument === '-h')
  ) {
    console.log('Buat outlet dan Owner pertama: npm run outlet:create');
    console.log(
      'Koneksi PostgreSQL dibaca dari DATABASE_URL pada apps/api/.env.local atau apps/api/.env.',
    );
    return;
  }
  if (process.argv.length > 2) {
    throw new Error(
      'Perintah ini hanya menerima input interaktif. Jalankan dengan --help untuk petunjuk.',
    );
  }

  dotenv.config({ path: path.join(apiDirectory, '.env.local'), quiet: true });
  dotenv.config({ path: path.join(apiDirectory, '.env'), quiet: true });

  const connectionString = process.env.DATABASE_URL;
  if (!connectionString) {
    throw new Error(
      'DATABASE_URL belum diatur di apps/api/.env.local atau apps/api/.env.',
    );
  }

  const prisma = new PrismaClient({
    adapter: new PrismaPg({ connectionString }),
  });
  try {
    await prisma.$connect();
    // Fail before asking operators to enter any credentials when the DB or schema is unavailable.
    await prisma.outlet.count();
    const input = await collectInput();
    const owner = await createOutletAndOwner(prisma, input);
    console.log('\nPendaftaran berhasil.');
    console.log(`Outlet ID : ${owner.outletId}`);
    console.log(`Outlet    : ${input.outletName}`);
    console.log(`Owner ID  : ${owner.id}`);
    console.log(`Owner     : ${owner.name} (${owner.email})`);
    console.log(
      'Password dan PIN tidak ditampilkan; sampaikan kepada Owner melalui kanal aman.',
    );
  } catch (error) {
    const message = safeOutletCliError(error);
    console.error(message);
    throw new Error(message);
  } finally {
    await prisma.$disconnect();
  }
}

if (isCreateOutletEntrypoint(cliEntryPath)) {
  run().catch((error: unknown) => {
    console.error(
      error instanceof Error
        ? error.message
        : 'Pendaftaran gagal. Pesan teknis disembunyikan agar kredensial tidak tercetak.',
    );
    process.exitCode = 1;
  });
}
