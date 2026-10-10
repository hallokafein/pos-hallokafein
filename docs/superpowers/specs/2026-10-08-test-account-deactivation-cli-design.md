# Desain CLI Penonaktifan Akun Test

**Status:** Desain disetujui pengguna; menunggu review spesifikasi sebelum rencana implementasi  
**Tanggal:** 8 Oktober 2026  
**Lingkup:** CLI operator API untuk menonaktifkan satu akun berdasarkan email pada database dev/test.

## Konteks

Project menyediakan CLI interaktif `npm run outlet:create` yang menggunakan Prisma langsung, memuat `DATABASE_URL` dari `apps/api/.env.local` atau `.env`, dan menyimpan outlet serta Owner pertama secara transaksional. Model `User` memiliki `isActive`; `AuthSession` memiliki token hash dan relasi cascade ke user. User terhubung dengan order, financial events, order status events, stock movements, receipts dan paket inventori. Karena catatan itu bersifat historis/audit, hard-delete akun bukan tindakan yang aman untuk tujuan pengujian biasa.

Pengguna meminta CLI untuk “menghapus data akun” untuk akun test dan kebutuhan terkait. Keputusan yang disetujui adalah menonaktifkan satu user secara soft, mencabut sesi, serta mempertahankan seluruh transaksi dan jejak audit.

## Tujuan

- Memungkinkan operator mengidentifikasi akun test dengan email persis.
- Menolak koneksi database yang nama databasenya tidak berakhiran `_test` atau `_dev`.
- Preview/dry-run menjadi default tanpa mutasi.
- Eksekusi hanya setelah konfirmasi eksplisit dengan mengetik `NONAKTIFKAN <email>`.
- Menonaktifkan user dan menghapus sesi autentikasi dalam satu transaksi.
- Mempertahankan order, refund/void, inventory, dan seluruh audit history.
- Mencegah penonaktifan Owner aktif terakhir pada outletnya.
- Menyembunyikan kredensial database dan token dari output/log.

## Bukan tujuan

- Hard-delete User atau menghapus outlet/order/inventory.
- Mengosongkan seluruh database, membuat outlet, atau mengubah role.
- Mendukung production/live database.
- Menyediakan API HTTP atau fitur UI.
- Menghapus password hash, PIN hash, atau histori finansial secara fisik.

## Antarmuka CLI

Nama script npm: `user:deactivate:test` pada workspace API (dan root forwarding script bila konsisten dengan commands lain). Contoh:

```powershell
npm run user:deactivate:test --workspace @hallo-kafein/api
```

`--help` menjelaskan bahwa command hanya untuk DB dev/test, mengubah `isActive`, mencabut seluruh AuthSession, mempertahankan data histori, dan selalu memakai email persis.

Alur interaktif:

1. Resolve environment/DATABASE_URL menggunakan konvensi `prisma.config.ts`, dengan process env diutamakan.
2. Parse database name dari URL PostgreSQL tanpa mencetak URL/user/password/query params.
3. Fail closed jika database name tidak berakhiran `_test` atau `_dev` (case-insensitive). Database name ditampilkan agar operator tahu target.
4. Connect dan lookup user berdasarkan email yang dinormalisasi (`trim().toLowerCase()`), include outlet name/ID dan hitungan sesi serta statistik relasi yang aman untuk ditampilkan.
5. Tampilkan target user, role, outlet, `isActive`, serta jumlah sesi. Jangan tampilkan hash/credentials.
6. Default action preview saja; akhiri tanpa mutasi kecuali konfirmasi persis sesuai email.
7. Setelah konfirmasi, transaksi serializable: baca ulang user/outlet, pastikan keadaan tidak berubah berbahaya, cek bila target OWNER maka jumlah Owner aktif outlet harus lebih dari satu, set `isActive=false`, lock Owner mode lewat penghapusan AuthSession terkait. Karena AuthSession mengandung session state/Owner unlock, hapus semua session milik user. Tidak menyentuh tabel data lain.
8. Cetak ringkasan: akun dinonaktifkan, berapa sesi dicabut, outlet, dan pesan eksplisit “riwayat dipertahankan”.

Akun yang tidak ditemukan menghasilkan pesan aman dan exit code non-zero. Akun yang sudah nonaktif adalah idempotent no-op dengan sesi tersisa tetap dicabut bila operator mengonfirmasi. Jika target adalah Owner aktif terakhir, batal tanpa mutasi. CLI menolak non-interactive input untuk mencegah konfirmasi yang tidak sengaja atau disisipkan pipeline.

## Data dan transaksi

- Lookup awal memvalidasi bahwa email cocok tepat satu user (email saat ini global unique). Jika tidak, tidak ada mutasi.
- Sebelum transaksi tulis, konfirmasi eksplisit harus cocok persis dengan normalized email; teks lain membatalkan.
- Di transaksi Serializable, ambil user lagi berdasarkan email, cek outlet/role/isActive, hitung active Owners pada outlet tersebut, hapus session records milik user, lalu update `isActive=false`. Semua perubahan atomik. Jika jumlah Owner aktif adalah 1 dan target OWNER aktif, throw conflict sebelum menulis. Dengan serialization retry hanya untuk kode Prisma yang memang retryable dan batas retry kecil; pilihan konservatif adalah tanpa retry dan minta operator mengulang jika terjadi konflik.
- Menonaktifkan BARISTA atau OWNER yang bukan terakhir mempertahankan semua foreign-key user/audit. User row tidak dihapus. Password dan PIN hash tetap berada pada row nonaktif karena penghapusan tidak diperlukan untuk revoke access.
- Lakukan idempotency sederhana: user nonaktif tidak diaktifkan ulang; sesi yang tersisa dapat dibersihkan pada confirmed run dan summary menyatakan status.

## Keamanan

- Environment guard dilakukan sebelum lookup/menampilkan PII dan sebelum mutasi.
- Parse URL dengan `URL`, percent-decode path database, validasi scheme `postgres:`/`postgresql:`, host dan nama database. Jangan regex terhadap seluruh URL dan jangan pernah log URL.
- Tidak ada argumen untuk mem-bypass guard, `--force`, `--prod`, atau `--hard-delete`.
- Input terminal wajib TTY; confirmation input terlihat (tidak ada password/PIN yang diminta).
- Error mapper hanya memperlihatkan kode aman/kategori koneksi; tidak mencetak pesan driver yang mungkin menyertakan connection string.
- DB client selalu `$disconnect()` di `finally`.

## Pengujian

- Unit tests: URL parser menerima PostgreSQL URLs dengan encoded database path dan menolak invalid URL/non-Postgres/empty db/production database names.
- CLI tests: help, noninteractive fail, user not found, preview no write, wrong confirmation no write, correct confirmation updates `isActive` and deletes sessions only, idempotent inactive user, Owner-last protection, other-Owner allowed, transaction rollback on error, sanitized errors.
- Transaction/service tests menggunakan mock Prisma transaction; tidak menggunakan `DATABASE_URL` lokal/production.
- Uji integration opsional hanya pada dedicated disposable database `*_test` yang memang aman. Jangan menyentuh database VPS.

## Acceptance criteria

1. Tanpa konfirmasi, CLI tidak melakukan perubahan database.
2. `DATABASE_URL` yang DB name-nya bukan suffix `_test`/`_dev` ditolak sebelum PII query.
3. Konfirmasi hanya cocok dengan string `NONAKTIFKAN <email normalized>` persis.
4. Eksekusi menetapkan `isActive=false` dan mencabut seluruh sesi dalam satu transaction.
5. User, order, financial event, audit, inventori dan outlet tidak dihapus/diubah.
6. Owner aktif terakhir tidak dapat dinonaktifkan; kegagalan tidak meninggalkan sesi terhapus sebagian.
7. Operator mendapat ringkasan hasil tanpa hash, password, PIN, token, atau DATABASE_URL.
8. Prisma build/typecheck/unit tests terkait CLI lolos; tidak ada DB production integration/deploy dilakukan.

## Alternatif yang dipertimbangkan

1. **Soft deactivate akun + revoke session (dipilih):** sesuai model `isActive`, menjaga integritas dan audit; mudah dibalik melalui jalur operator/DB terkontrol jika diperlukan.
2. **Hard-delete jika tidak ada relasi:** kecil cakupannya tetapi tetap berisiko salah deteksi relasi masa depan dan menghilangkan identity history; tidak diperlukan untuk test account cleanup.
3. **Reset whole test outlet/database:** berguna untuk fixture ephemeral, tetapi jauh lebih luas dari kebutuhan satu akun dan bisa menghapus data test tim lain.

## Self-review

- Kata “hapus akun” dijelaskan sebagai soft-disable karena hard-delete bertentangan dengan audit/foreign-key history.
- Preview menjadi default dan database name guard melindungi dari kesalahan menggunakan production URL.
- Guard Owner terakhir mencegah outlet kehilangan operator utama.
- Sesi dicabut atomik dengan isActive false; tidak ada residual login.
- Data order dan audit dijaga agar immutable; tidak ada force/hard-delete option.
- Tidak diperlukan perubahan schema/migration.
- Semua test bisa dijalankan dengan mock; database integration tetap opsional dan disposable saja.
