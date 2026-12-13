#!/usr/bin/env node
/*
 * Ganti kata sandi login untuk satu akun.
 *
 * Dipakai di dalam container API staging supaya memakai DATABASE_URL yang sama
 * dan format hash scrypt yang sama dengan auth.service.ts.
 *
 * Contoh di VPS staging:
 *   docker cp reset-password.cjs $(docker compose ps -q api):/workspace/apps/api/reset-password.cjs
 *   docker compose exec api node /workspace/apps/api/reset-password.cjs \
 *     --email demo.forecast@hallokafein.test --confirm-database hallo_kafein
 *
 * Tanpa --apply hanya menampilkan rencana (DRY RUN). Skrip tidak pernah
 * mencetak kata sandi.
 */

'use strict';

const { createRequire } = require('node:module');
const { randomBytes, scrypt: scryptCallback, timingSafeEqual } = require('node:crypto');
const { promisify } = require('node:util');

const scrypt = promisify(scryptCallback);
const MIN_PANJANG = 8;

function loadPg() {
  const candidates = [
    () => require('pg'),
    () => createRequire('/workspace/apps/api/package.json')('pg'),
    () => createRequire('/workspace/package.json')('pg'),
  ];
  for (const attempt of candidates) {
    try {
      return attempt();
    } catch {
      /* coba kandidat berikutnya */
    }
  }
  throw new Error('Modul "pg" tidak ditemukan. Jalankan skrip dari container api.');
}

function parseArgs(argv) {
  const args = { apply: false, selfTest: false, password: '' };
  const valued = new Set(['--email', '--password', '--confirm-database']);
  for (let i = 0; i < argv.length; i += 1) {
    const token = argv[i];
    if (token === '--apply') args.apply = true;
    else if (token === '--self-test') args.selfTest = true;
    else if (token === '--help' || token === '-h') args.help = true;
    else if (valued.has(token)) {
      const value = argv[i + 1];
      if (value === undefined) throw new Error(`Opsi ${token} membutuhkan nilai.`);
      if (token === '--email') args.email = value.trim().toLowerCase();
      else if (token === '--password') args.password = value;
      else args.confirmDatabase = value;
      i += 1;
    } else {
      throw new Error(`Argumen tidak dikenal: ${token}`);
    }
  }
  return args;
}

function usage() {
  console.log(`Pemakaian:
  reset-password.cjs --email <email> --password <kata-sandi> --confirm-database <nama-db> [--apply]

  --apply                 benar-benar menulis hash kata sandi baru (tanpa ini: DRY RUN)
  --confirm-database      harus sama persis dengan nama database DATABASE_URL
  --self-test             uji fungsi hash tanpa menyentuh database`);
}

async function hashSecret(secret) {
  const salt = randomBytes(16).toString('hex');
  const digest = await scrypt(secret, salt, 64);
  return `scrypt$${salt}$${digest.toString('hex')}`;
}

async function verifySecret(secret, encoded) {
  const [algorithm, salt, digest] = String(encoded || '').split('$');
  if (algorithm !== 'scrypt' || !salt || !digest) return false;
  const expected = Buffer.from(digest, 'hex');
  const actual = await scrypt(secret, salt, expected.length);
  return expected.length === actual.length && timingSafeEqual(expected, actual);
}

async function selfTest() {
  const sandi = 'sandi-uji-2026';
  const hash = await hashSecret(sandi);
  const okRight = await verifySecret(sandi, hash);
  const okWrong = await verifySecret('sandi-uji-2027', hash);
  const okGarbage = await verifySecret(sandi, 'plain');
  console.log(`hash benar : ${okRight}`);
  console.log(`sandi salah: ${okWrong}`);
  console.log(`hash rusak : ${okGarbage}`);
  if (!okRight || okWrong || okGarbage) throw new Error('SELF TEST GAGAL');
  console.log('SELF TEST OK');
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  if (args.help) {
    usage();
    return;
  }
  if (args.selfTest) {
    await selfTest();
    return;
  }
  if (!args.email) throw new Error('Wajib mengisi --email.');
  if (!args.confirmDatabase) throw new Error('Wajib mengisi --confirm-database.');
  if (!args.password) throw new Error('Wajib mengisi --password.');
  if (args.password.length < MIN_PANJANG) {
    throw new Error(`Kata sandi minimal ${MIN_PANJANG} karakter.`);
  }

  const connectionString = process.env.DATABASE_URL;
  if (!connectionString) throw new Error('DATABASE_URL kosong. Jalankan dari container api.');
  const dbName = decodeURIComponent(new URL(connectionString).pathname.slice(1));
  if (dbName !== args.confirmDatabase) {
    throw new Error(`Database "${dbName}" tidak sama dengan --confirm-database "${args.confirmDatabase}".`);
  }

  const { Client } = loadPg();
  const client = new Client({ connectionString });
  await client.connect();
  try {
    const found = await client.query(
      `select u.id, u.email, u.role, u.is_active, o.name as outlet_name
         from users u join outlets o on o.id = u.outlet_id
        where u.email = $1`,
      [args.email],
    );
    if (found.rowCount === 0) throw new Error(`Akun "${args.email}" tidak ditemukan.`);
    const user = found.rows[0];
    if (!user.is_active) throw new Error(`Akun "${args.email}" tidak aktif.`);

    console.log(`Database   : ${dbName}`);
    console.log(`Akun       : ${user.email} (${user.role})`);
    console.log(`Outlet     : ${user.outlet_name}`);
    console.log(`Mode       : ${args.apply ? 'TULIS' : 'DRY RUN'}`);
    if (!args.apply) {
      console.log('Tidak ada yang diubah. Tambahkan --apply untuk menulis kata sandi baru.');
      return;
    }

    const hash = await hashSecret(args.password);
    await client.query('update users set password_hash = $2, updated_at = now() where id = $1', [
      user.id,
      hash,
    ]);
    const check = await client.query('select password_hash from users where id = $1', [user.id]);
    if (!(await verifySecret(args.password, check.rows[0].password_hash))) {
      throw new Error('Hash baru gagal diverifikasi setelah ditulis.');
    }
    // Sesi lama tetap ada; pemilik akun bisa keluar dari semua sesi lain.
    console.log('OK: kata sandi diperbarui dan diverifikasi.');
  } finally {
    await client.end();
  }
}

main().catch((error) => {
  console.error(`GAGAL: ${error.message}`);
  process.exit(1);
});
