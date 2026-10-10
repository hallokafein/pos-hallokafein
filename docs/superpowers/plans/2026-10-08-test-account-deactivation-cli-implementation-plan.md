# Rencana Implementasi CLI Penonaktifan Akun Test

- **Status:** Menunggu persetujuan rencana sebelum coding.
- **Spesifikasi:** [Desain CLI Penonaktifan Akun Test](../specs/2026-10-08-test-account-deactivation-cli-design.md).
- **Cakupan:** CLI lokal API, helper murni untuk URL guard dan konfirmasi, transaksi Prisma, npm script, tests, docs.
- **Di luar cakupan:** hard-delete, outlet reset, production DB, deploy, migrasi, perubahan schema.

## Tahap 1 — Helper environment guard dan input safety

1. Buat helper testable untuk parse `DATABASE_URL` melalui `URL`; menerima hanya `postgres:`/`postgresql:`, host/database path non-empty, decode nama DB, dan menolak suffix selain `_test`/`_dev` case-insensitive.
2. Pastikan helper/error tidak mengembalikan URL lengkap, user/password, query params atau driver raw error.
3. Buat normalisasi email konsisten dengan lookup global unique (`trim().toLowerCase()`).
4. Buat pure confirmation checker untuk string persis `NONAKTIFKAN <normalized-email>`.
5. Tambahkan tests untuk encoded path, invalid scheme/URL, production/ambiguous names, email whitespace/case, dan confirmation mismatch.

**Kriteria selesai:** semua safety helper deterministic dan tanpa I/O/database.

## Tahap 2 — Transaksi service nonaktifkan akun

1. Tambah fungsi service yang menerima Prisma transaction client, user ID/email, dan hasil explicit confirm.
2. Dalam transaction Serializable, baca ulang user dan outlet secara outlet-aware, hitung sesi dan Owner aktif outlet.
3. Jika Owner aktif terakhir, gagalkan sebelum mutasi.
4. Delete AuthSession user dan update `User.isActive=false` secara atomik. Untuk user sudah nonaktif, jangan re-enable; tetap bersihkan sesi tersisa bila tindakan sudah dikonfirmasi.
5. Jangan memanggil delete pada user/order/order lines/events/inventory/audit.
6. Kembalikan metadata terbatas: user ID/name/email/role/outlet, previous active status, dan session count yang dicabut.

**Kriteria selesai:** unit tests membuktikan session deletion dan account disable dalam satu transaction, Owner guard, idempotency, dan rollback saat error.

## Tahap 3 — CLI interaktif dan package scripts

1. Tambah `src/cli/deactivate-test-user.ts` mengikuti file-resolution, dotenv path dan PrismaPg conventions dari `create-outlet.ts`.
2. Implement `--help`; tolak semua argumen lain dan non-TTY sebelum tindakan.
3. Load env dengan process environment prioritas seperti Prisma config; verifikasi database name sebelum instantiate/query Prisma dan hanya tampilkan database name aman.
4. Prompt email satu kali; lookup user dengan outlet dan session count tanpa memilih field rahasia. Tidak ditemukan → exit non-zero, sanitized message.
5. Tampilkan ringkasan target. Secara default dry-run; minta confirmation exact `NONAKTIFKAN <email>` untuk mutasi. Mismatch → batal tanpa perubahan.
6. Saat confirmed, panggil service transaksi, tampilkan status/nonaktif/session revoked/riwayat dipertahankan.
7. Selalu disconnect Prisma pada `finally`; sanitized errors dan exit codes.
8. Tambah `user:deactivate:test` di `apps/api/package.json`; tambahkan root script `user:deactivate:test` mengikuti pola workspace scripts.

**Kriteria selesai:** CLI help, preview, cancellation, fail-closed DB guard, dan success output dapat diuji tanpa credentials/database.

## Tahap 4 — Test CLI end-to-end via mocks

1. Refactor runner agar prompt/Prisma client dapat diinjeksi atau helper dapat diuji tanpa menjalankan file entrypoint.
2. Tambah test untuk preview tidak mengubah data, exact confirmation, missing user, inactive user, sessions cleared, last Owner guard, non-Owner behavior, transaction exception, non-TTY, malformed URL dan sanitized errors.
3. Pastikan fixtures memverifikasi hanya `user.isActive` dan `authSession.deleteMany` berubah; tidak ada operasi delete lain.
4. Jalankan suite CLI dan seluruh API build/unit suites relevan.

## Tahap 5 — Dokumentasi dan verifikasi akhir

1. Tambah petunjuk penggunaan PowerShell dan bash/local terminal ke dokumentasi operator/database runbook; gunakan database disposable bernama `_test` atau `_dev` yang memiliki data test. Tekankan preview default.
2. Jelaskan deactivation tidak menghapus user, transaksi, password/PIN hash atau audit; cabut session dan mencegah login.
3. Verifikasi Markdown links, npm script names, dan output --help.
4. Jalankan Prettier, API build, CLI Jest, Prisma validate (tidak generate/migrate kecuali schema berubah; schema tidak berubah), dan test terkait.
5. Jangan memakai `.env.local` user/prod atau menjalankan perintah yang terhubung ke VPS. Integration, bila diminta terpisah, hanya untuk disposable test DB.

## Perintah verifikasi target

```bash
cd apps/api
npx prettier --check src/cli/deactivate-test-user.ts src/cli/deactivate-test-user.spec.ts src/cli/deactivate-test-user.service.ts
npm run build
npm test -- --runTestsByPath src/cli/deactivate-test-user.spec.ts
```

Jalankan formatter/check hanya pada file yang benar-benar dibuat/diubah. Perintah CLI `--help` diverifikasi dengan test subprocess tanpa membaca/menggunakan `.env` rahasia, atau runner exported help murni jika repositori convention mendukungnya.

## Batas operasional

Implementasi tidak menjalankan CLI pada akun nyata. Tidak menjalankan `db:deploy`, migrasi, upload atau deploy. Pengguna/operator tetap menjalankan perintah pada database test yang sesuai, membaca preview, dan mengetik confirmation eksplisit sendiri.
