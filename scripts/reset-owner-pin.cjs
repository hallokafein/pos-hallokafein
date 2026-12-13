#!/usr/bin/env node
/*
 * Ganti PIN Owner Mode untuk satu akun Owner.
 *
 * Dipakai di dalam container API staging supaya memakai DATABASE_URL yang sama
 * dan format hash scrypt yang sama dengan auth.service.ts.
 *
 * Contoh di VPS staging:
 *   sudo docker cp reset-owner-pin.cjs $(sudo docker compose ps -q api):/workspace/apps/api/reset-owner-pin.cjs
 *   sudo docker compose exec api node /workspace/apps/api/reset-owner-pin.cjs \
 *     --email demo.forecast@hallokafein.test --confirm-database <DB_NAME>
 *
 * Tanpa --apply hanya menampilkan rencana (DRY RUN). PIN ditanyakan dengan input
 * tersembunyi bila --pin tidak diisi. Skrip tidak pernah mencetak PIN.
 */

'use strict';

const { createRequire } = require('node:module');
const { randomBytes, scrypt: scryptCallback, timingSafeEqual } = require('node:crypto');
const { promisify } = require('node:util');
const readline = require('node:readline');

const scrypt = promisify(scryptCallback);
const PIN_PATTERN = /^\d{6,12}$/;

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
  const args = { apply: false, selfTest: false, pin: '' };
  const valued = new Set(['--email', '--pin', '--confirm-database']);
  for (let i = 0; i < argv.length; i += 1) {
    const token = argv[i];
    if (token === '--apply') args.apply = true;
    else if (token === '--self-test') args.selfTest = true;
    else if (token === '--help' || token === '-h') args.help = true;
    else if (valued.has(token)) {
      const value = argv[i + 1];
      if (value === undefined) throw new Error(`Opsi ${token} membutuhkan nilai.`);
      if (token === '--email') args.email = value.trim().toLowerCase();
      else if (token === '--pin') args.pin = value;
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
  reset-owner-pin.cjs --email <email-owner> --confirm-database <nama-db> [--pin <6-12 digit>] [--apply]

  --apply                 benar-benar menulis hash PIN baru (tanpa ini: DRY RUN)
  --pin                   bila kosong, PIN ditanyakan dengan input tersembunyi
  --confirm-database      harus sama persis dengan nama database DATABASE_URL
  --self-test             uji fungsi hash tanpa menyentuh database

Contoh:
  node /workspace/apps/api/reset-owner-pin.cjs \\
    --email demo.forecast@hallokafein.test --confirm-database hallo_kafein_staging --apply`);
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

function askHidden(question) {
  return new Promise((resolve, reject) => {
    if (!process.stdin.isTTY) {
      reject(new Error('Terminal tidak interaktif. Isi --pin atau jalankan tanpa -T.'));
      return;
    }
    const rl = readline.createInterface({ input: process.stdin, output: process.stdout, terminal: true });
    let answered = false;
    rl._writeToOutput = (text) => {
      if (!answered) rl.output.write(text.includes(question) ? question : '');
    };
    rl.question(question, (answer) => {
      answered = true;
      rl.close();
      process.stdout.write('\n');
      resolve(answer);
    });
  });
}

async function selfTest() {
  const pin = '824613';
  const hash = await hashSecret(pin);
  const okRight = await verifySecret(pin, hash);
  const okWrong = await verifySecret('824614', hash);
  const okGarbage = await verifySecret(pin, 'plain');
  console.log(`hash benar : ${okRight}`);
  console.log(`pin salah  : ${okWrong}`);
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

  let pin = args.pin;
  if (!pin) pin = await askHidden('PIN baru (6–12 digit, input disembunyikan): ');
  if (!PIN_PATTERN.test(pin)) throw new Error('PIN harus 6–12 digit angka.');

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
      `select u.id, u.email, u.role, u.is_active, o.name as outlet_name,
              (u.owner_pin_hash is not null) as has_pin
         from users u join outlets o on o.id = u.outlet_id
        where u.email = $1`,
      [args.email],
    );
    if (found.rowCount === 0) throw new Error(`Akun "${args.email}" tidak ditemukan.`);
    const user = found.rows[0];
    if (user.role !== 'OWNER') throw new Error(`Akun "${args.email}" bukan OWNER (role: ${user.role}).`);
    if (!user.is_active) throw new Error(`Akun "${args.email}" tidak aktif.`);

    console.log(`Database : ${dbName}`);
    console.log(`Akun     : ${user.email}`);
    console.log(`Outlet   : ${user.outlet_name}`);
    console.log(`PIN lama : ${user.has_pin ? 'ada (hash tersimpan)' : 'belum ada (fallback OWNER_MODE_PIN)'}`);
    console.log(`Mode     : ${args.apply ? 'TULIS' : 'DRY RUN'}`);
    if (!args.apply) {
      console.log('Tidak ada yang diubah. Tambahkan --apply untuk menulis PIN baru.');
      return;
    }

    const hash = await hashSecret(pin);
    await client.query('update users set owner_pin_hash = $2 where id = $1', [user.id, hash]);
    const check = await client.query('select owner_pin_hash from users where id = $1', [user.id]);
    if (!(await verifySecret(pin, check.rows[0].owner_pin_hash))) {
      throw new Error('Hash baru gagal diverifikasi setelah ditulis.');
    }
    console.log('OK: PIN Owner Mode diperbarui dan diverifikasi. Buka Owner Mode dengan PIN baru.');
  } finally {
    await client.end();
  }
}

main().catch((error) => {
  console.error(`GAGAL: ${error.message}`);
  process.exit(1);
});
