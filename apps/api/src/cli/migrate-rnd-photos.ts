import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { PrismaPg } from '@prisma/adapter-pg';
import { PrismaClient } from '../generated/prisma/client.js';

/// Kunci berkas foto uji. Harus sama dengan yang dipakai DevelopmentService.
export function photoKeyFor(outletId: string, trialId: string) {
  return `${outletId}/${trialId}.bin`;
}

export function sameBytes(a: Buffer, b: Buffer) {
  return a.equals(b);
}

async function main() {
  const dryRun = process.argv.includes('--dry-run');
  const limitArg = process.argv.indexOf('--limit');
  const limit = limitArg > -1 ? Number(process.argv[limitArg + 1]) : 100;
  const dir = process.env.RND_PHOTO_DIR ?? join(process.cwd(), 'rnd-photos');
  const connectionString = process.env.DATABASE_URL;
  if (!connectionString) throw new Error('DATABASE_URL belum diisi');
  const prisma = new PrismaClient({
    adapter: new PrismaPg({ connectionString }),
  });

  let moved = 0;
  let already = 0;
  const failed: string[] = [];

  try {
    const rows = await prisma.menuDevelopmentTrial.findMany({
      where: { photo: { not: null }, photoKey: null },
      select: { id: true, outletId: true, photo: true, photoMime: true },
      take: limit,
    });
    console.log(`folder: ${dir}`);
    console.log(`foto lama ditemukan: ${rows.length}${dryRun ? ' (dry-run)' : ''}`);

    for (const row of rows) {
      const key = photoKeyFor(row.outletId, row.id);
      const fullPath = join(dir, row.outletId, `${row.id}.bin`);
      const bytes = Buffer.from(row.photo as Uint8Array);
      try {
        const existing = await readFile(fullPath).catch(() => null);
        if (existing) {
          if (!sameBytes(existing, bytes)) {
            failed.push(`${row.id}: berkas sudah ada tapi isinya beda`);
            continue;
          }
          already += 1;
        } else {
          if (dryRun) {
            moved += 1;
            continue;
          }
          await mkdir(dirname(fullPath), { recursive: true });
          await writeFile(fullPath, bytes);
          const check = await readFile(fullPath);
          if (!sameBytes(check, bytes)) {
            failed.push(`${row.id}: isi berkas tidak cocok setelah ditulis`);
            continue;
          }
          moved += 1;
        }
        if (!dryRun) {
          await prisma.menuDevelopmentTrial.update({
            where: { id: row.id },
            data: {
              photoKey: key,
              photoMime: row.photoMime ?? 'image/jpeg',
              photo: null,
            },
          });
        }
      } catch (error) {
        failed.push(`${row.id}: ${(error as Error).message}`);
      }
    }

    const left = await prisma.menuDevelopmentTrial.count({
      where: { photo: { not: null } },
    });
    console.log(`dipindah: ${moved}, sudah ada dan cocok: ${already}`);
    console.log(`gagal: ${failed.length}`);
    for (const line of failed) console.log(`  - ${line}`);
    console.log(`sisa foto di database: ${left}`);
    if (failed.length > 0) process.exitCode = 1;
  } finally {
    await prisma.$disconnect();
  }
}

if (process.argv[1]?.includes('migrate-rnd-photos')) {
  void main();
}
