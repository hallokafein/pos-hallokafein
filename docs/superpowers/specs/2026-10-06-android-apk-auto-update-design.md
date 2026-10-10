# Rancangan Update APK Android dan Rilis API

- **Status:** rancangan untuk implementasi di masa mendatang; belum diimplementasikan atau dideploy.
- **Tanggal:** 2026-10-06
- **Produk:** Hallo.Kafein POS — aplikasi Android Flutter dan API NestJS.

## Ringkasan

Kedai memasang APK Android, lalu aplikasi memeriksa apakah ada versi baru ketika dibuka. Update bersifat opsional: aplikasi menampilkan versi dan catatan rilis, kasir boleh menundanya, dan bila setuju aplikasi mengunduh APK lalu menyerahkan pemasangan kepada Android. Android tetap meminta izin pemasangan dari sumber ini bila belum diberikan dan konfirmasi pemasangan. Tidak ada pemasangan senyap.

Fitur yang sedang dikembangkan tidak langsung tersebar ke kedai. Rilis dimulai hanya ketika pemilik membuat tag rilis GitHub. GitHub Actions menjalankan pemeriksaan dan menyiapkan artefak. Deployment API ke VPS menunggu persetujuan operator. APK baru dipublikasikan setelah API yang dirilis lulus health check. Aplikasi lama harus tetap dapat beroperasi selama kedai belum memasang APK terbaru.

Dokumen ini mendeskripsikan rancangan, bukan bukti bahwa domain, VPS, pipeline, signing key, atau produksi telah disiapkan.

## Konteks saat ini

- Aplikasi kasir utama adalah Flutter untuk Android. Application ID saat ini `id.hallo.kafein.hallo_kafein_pos` dan versi di `apps/mobile/pubspec.yaml` saat rancangan dibuat adalah `0.1.0+1`.
- Aplikasi memakai Dio untuk API. Build release memvalidasi bahwa `POS_API_BASE_URL` memakai HTTPS.
- Android manifest saat ini meminta izin internet; izin pemasangan APK dan alur updater belum ada.
- API memakai NestJS, PostgreSQL/Prisma, dan tersedia Dockerfile untuk membangun image API. Compose di root adalah setup PostgreSQL lokal, bukan konfigurasi produksi VPS.
- Belum ditemukan updater mobile, workflow CI/CD, atau deployment produksi yang dikonfigurasi. Dokumentasi operasi menyatakan domain, kredensial produksi, dan signing material belum disiapkan.
- POS mendukung order lokal/outbox dan penggunaan offline. Gangguan pada layanan pemeriksaan versi tidak boleh menghalangi fungsi kasir atau menghapus antrean lokal.

## Tujuan

1. Memberi kedai jalur pemasangan awal dan update APK tanpa Play Store.
2. Memastikan perubahan hanya tersedia setelah pemilik menandai rilis di GitHub.
3. Menghasilkan APK dan image API yang dapat ditelusuri ke tag/commit rilis.
4. Mewajibkan persetujuan manusia sebelum menyentuh API produksi di VPS.
5. Menjaga update aman, opsional, dan tidak mengganggu POS saat jaringan/update service gagal.
6. Mempunyai urutan rilis, pemeriksaan, dan pemulihan yang terdokumentasi.

## Bukan tujuan

- Distribusi melalui Google Play atau App Store.
- Instalasi APK tanpa tindakan kasir atau bypass izin Android.
- Memaksa kasir menerima update; seluruh update pada versi pertama rancangan ini opsional.
- Mengirim setiap commit atau branch development ke perangkat kedai.
- Menganggap deployment aplikasi mobile otomatis mengubah backend, atau sebaliknya.
- Menyediakan infrastruktur cloud baru di luar VPS/domain yang dipilih.

## Keputusan produk

| Topik | Keputusan |
|---|---|
| Kanal | APK Android langsung; bukan Play Store. |
| Pemicu | Pemilik membuat tag rilis di GitHub setelah fitur siap. |
| Update | Opsional, dapat ditunda, dan diperiksa saat startup bila jaringan tersedia. |
| Instalasi | Unduh setelah persetujuan, lalu buka installer Android; pengguna mengonfirmasi pemasangan. |
| Rilis backend | Termasuk dalam alur rilis, tetapi memerlukan persetujuan operator sebelum deployment produksi. |
| Hosting | VPS yang dimiliki pengguna, dengan domain sendiri dan HTTPS bersertifikat tepercaya. VPS direncanakan menggunakan Docker. |
| Urutan publikasi | Deploy API, verifikasi health, baru publikasikan APK dan metadata update. |

## Komponen dan tanggung jawab

### Aplikasi Android

- Memeriksa metadata rilis publik melalui HTTPS, tanpa token/login POS.
- Menjalankan pemeriksaan secara non-blocking saat startup dan hanya untuk Android release; mode demo/web tidak memicu updater native.
- Membandingkan `versionCode` metadata dengan versi aplikasi terpasang. Tawarkan update hanya bila kode versi remote lebih tinggi.
- Menampilkan informasi versi/catatan rilis dan aksi seperti **Unduh** serta **Nanti**.
- Mengunduh hanya dari URL HTTPS yang disetujui; mengukur/memverifikasi SHA-256 sebelum meminta installer membuka APK.
- Menyerahkan pemasangan ke Android melalui mekanisme platform yang kompatibel dengan Android versi target. Bila izin pemasangan dari sumber aplikasi ini belum ada, jelaskan langkah Android yang harus dilakukan dan jangan mencoba melewatinya.
- Menangani pembatalan pengguna, ruang penyimpanan tidak cukup, unduhan gagal, hash tidak cocok, installer tidak tersedia, dan offline tanpa menghambat shell kasir.

Pemeriksaan update tidak boleh bergantung pada berhasilnya pemulihan sesi, login, atau menu POS. Jika startup update-check gagal, abaikan untuk sesi tersebut dan lanjutkan ke perilaku aplikasi normal. Batas ukuran/waktu unduhan dan perilaku melanjutkan/mengulang unduhan perlu diputuskan saat implementasi berdasarkan perangkat kedai dan Android minimum yang didukung.

### Hosting di VPS

Satu domain HTTPS dapat menyajikan API dan berkas update, misalnya:

- `https://<domain>/api/v1/...` — API POS.
- `https://<domain>/updates/android/latest.json` — metadata rilis aktif.
- `https://<domain>/updates/android/<versi>.apk` — APK versi immutable.

Path tersebut contoh kontrak, bukan URL yang sudah tersedia. Reverse proxy menghentikan TLS dan meneruskan request API ke container API; endpoint metadata/APK hanya menyajikan artefak yang telah dipublikasikan. Database tidak boleh diekspos langsung ke internet. Pisahkan data PostgreSQL dan artefak rilis dari filesystem/container sementara dengan volume atau mekanisme persisten yang sesuai.

Jika PostgreSQL berada di VPS yang sama, kegagalan atau kehilangan VPS menjadi satu titik kegagalan untuk API dan database. Backup terenkripsi harus disalin ke lokasi di luar VPS, dan restore drill dilakukan sebelum menerima transaksi produksi. Lokasi database saat ini belum dikonfirmasi; implementasi harus menginventarisasi apakah database sudah ada di host lain sebelum memindahkan atau mengganti konfigurasi.

### Pipeline GitHub Actions

- Trigger dari tag versi yang mengikuti pola/format yang disepakati; bukan setiap push.
- Validasi tag, versi aplikasi, dan kenaikan `versionCode`; mencegah penggunaan ulang tag atau kode versi yang sudah dirilis.
- Jalankan tes dan build Flutter/API dengan artefak yang mengacu ke commit/tag yang sama.
- Simpan APK, image API bertag versi, checksum, dan release notes sebagai artefak yang dapat dilacak.
- Gunakan GitHub Environment dengan approval protection untuk produksi. Kunci signing, akses deployment VPS, dan rahasia runtime hanya tersedia ke job yang memerlukannya, tidak dicetak ke log atau disimpan di repository.
- Job deployment memakai identitas/akun deployment dengan hak minimum. Metode koneksi ke VPS (mis. akses SSH terbatasi) ditetapkan setelah memeriksa konfigurasi jaringan dan praktik keamanan VPS.

Tidak ada kredensial atau perintah deploy yang boleh diminta di chat. Pipeline tidak dijalankan terhadap produksi selama tahap desain/implementasi lokal tanpa izin deployment terpisah.

## Kontrak metadata update

Metadata JSON berisi sekurangnya:

| Field | Tipe dan aturan |
|---|---|
| `versionName` | String versi yang ditampilkan ke kasir, sama dengan versi APK. |
| `versionCode` | Bilangan bulat positif Android; harus lebih tinggi daripada versi yang dipasang agar update ditawarkan. |
| `apkUrl` | URL HTTPS ke APK versi immutable pada host rilis yang diizinkan. |
| `sha256` | SHA-256 heksadesimal dari byte APK yang diunduh. |
| `releaseNotes` | Ringkasan perubahan yang aman ditampilkan ke pengguna; bukan instruksi executable. |
| `publishedAt` | Timestamp ISO-8601 rilis. |

Versi pertama kontrak menggunakan satu versi `latest.json`; struktur payload dapat menambah `schemaVersion` bila perlu agar perubahan format terkelola. Klien harus menolak metadata malformed, field bertipe salah, nilai versi tidak valid, URL non-HTTPS/host tidak diizinkan, hash invalid, atau artefak kosong. APK dan metadata immutable/versi harus diunggah dahulu; file `latest.json` baru diganti secara atomik setelah deployment API sehat dan semua artefak tersedia. Jangan pernah membuat metadata menunjuk ke upload yang belum lengkap.

SHA-256 mendeteksi korupsi atau perubahan byte dibanding metadata yang diterima. HTTPS melindungi transport. Android harus tetap menolak upgrade dengan package ID atau signing certificate yang berbeda dari aplikasi terpasang. Hash yang disajikan dari host yang sama bukan tanda tangan metadata independen; penandatanganan metadata end-to-end dapat dipertimbangkan sebagai hardening terpisah bila model ancaman membutuhkannya.

## Urutan rilis dan deployment

1. Pemilik meninjau perubahan, menaikkan versi/name/code sesuai kebijakan, lalu menandai tag rilis.
2. CI memvalidasi tag/version dan menjalankan analisis, unit/widget/API tests serta build kandidat APK dan image API. Tes PostgreSQL hanya memakai database test disposable; bukan database produksi.
3. Bila pemeriksaan gagal, workflow berhenti dan tidak mengubah VPS, metadata aktif, atau APK yang ditawarkan ke kedai.
4. Kandidat, checksum, dan catatan rilis dibuat tersedia untuk review. Job produksi menunggu persetujuan manual di GitHub Environment.
5. Sebelum perubahan database, operator memastikan backup terbaru berhasil dan dapat dibaca. Terapkan migrasi Prisma append-only dengan kredensial migrasi tersendiri dan least privilege; migrasi produksi memakai `db:deploy`, bukan `migrate dev`.
6. Deploy image API baru dan verifikasi health endpoint melalui domain HTTPS. Health endpoint yang ada adalah liveness, bukan bukti lengkap readiness database; smoke test login dan operasi aman/read-only harus melengkapi pemeriksaan health dasar. Jangan membuat order berbayar atau mengubah data produksi dalam smoke test tanpa prosedur uji yang disetujui.
7. Jika migrasi, deployment, atau smoke test gagal, hentikan rilis. Pertahankan metadata/APK aktif sebelumnya, catat error, dan minta operator memilih pemulihan. Jangan otomatis mengasumsikan migrasi dapat dibatalkan; rollback schema dapat berisiko kehilangan data. Restore backup hanya melalui prosedur pemulihan yang ditinjau operator.
8. Setelah API sehat dan kompatibel dengan aplikasi versi sebelumnya, publish APK immutable dan checksum. Pastikan unduhan dapat dibaca lewat HTTPS, lalu atomik-promosikan metadata `latest.json`.
9. Kasir membuka aplikasi yang sudah berisi updater, melihat update opsional, memilih unduh, memeriksa berkas, dan mengonfirmasi pemasangan di Android. Update yang gagal atau dibatalkan tidak menghapus data lokal/outbox.
10. Pertahankan artefak APK dan image API rilis sebelumnya untuk diagnosis dan pemulihan. Rollback API dilakukan secara sadar oleh operator dan hanya jika kompatibilitas schema/data terjaga; rollback metadata update tidak menurunkan versi otomatis pada perangkat yang sudah update.

Rilis backend harus mempertahankan kontrak yang digunakan versi aplikasi kedai yang belum diperbarui. Gunakan perubahan API/database bertahap yang kompatibel (expand/migrate/contract): tambah dukungan dahulu, pindahkan konsumen kemudian, hapus kontrak lama hanya setelah penggunaan versi lama dihentikan sesuai kebijakan. Jika kompatibilitas tidak dapat dipertahankan, jadwalkan migrasi/masa transisi dan komunikasikan dampaknya sebelum rilis; tidak ada mekanisme wajib-update dalam rancangan ini.

## Prasyarat operator

Sebelum tahap deployment produksi, pemilik/operator perlu:

1. Membeli domain dan memiliki kendali DNS; arahkan nama host ke IP publik VPS.
2. Menyiapkan reverse proxy dan TLS dengan sertifikat valid, pembaruan sertifikat otomatis/terpantau, redirect HTTP→HTTPS, dan firewall yang hanya membuka port yang dibutuhkan. Verifikasi koneksi dari jaringan seluler yang digunakan kedai.
3. Memasang dan mengamankan Docker pada VPS serta memeriksa OS, resource CPU/RAM/disk, batas file, dan metode pemulihan host.
4. Memutuskan lokasi database PostgreSQL, membuat backup terenkripsi off-host, menetapkan retensi dan RPO/RTO bersama pemilik usaha, lalu melaksanakan restore drill pada database disposable.
5. Menyiapkan keystore signing upload Android di lokasi aman, password manager, dan backup terenkripsi. Kunci yang sama harus dipakai untuk setiap APK upgrade. Jangan membuat debug-signed release untuk kedai.
6. Mengaktifkan proteksi GitHub Environment approval dan secrets yang dibutuhkan untuk signing/deployment. Gunakan akun/identitas deployment terpisah dari runtime API dan database; batasi hak akses, rotasi, serta audit.
7. Mengonfirmasi repository benar-benar tersedia di GitHub, akses runner ke VPS, dan apakah deploy melalui jaringan publik atau runner self-hosted lebih sesuai.
8. Menentukan Android minimum dan daftar perangkat nyata untuk uji installer/izin. Tentukan batas ukuran unduhan dan kebijakan penyimpanan versi APK.

Domain, kredensial VPS/GitHub, DNS, signing key, dan rahasia produksi tidak termasuk file rancangan dan tidak boleh di-commit atau dibagikan di chat. Membuat dokumen ini tidak menyiapkan atau mengubah sumber daya tersebut.

## Keamanan dan privasi

- Semua koneksi API, metadata, dan APK memakai HTTPS dengan validasi sertifikat normal; jangan menambahkan certificate bypass atau fallback HTTP.
- Jangan masukkan secret API, `DATABASE_URL`, bootstrap secret, keystore, password, private deployment key, atau dump database ke APK, Git, argumen build yang tercatat, artifact publik, maupun log.
- Public release endpoint tidak berisi kredensial. Upload/deployment dibatasi kepada pipeline/operator tepercaya.
- Pertahankan application ID `id.hallo.kafein.hallo_kafein_pos` dan signing identity produksi. Kode instalasi Android yang memverifikasi atau membuka APK harus memakai API platform dan izin yang tepat untuk versi Android target; jangan menulis APK ke lokasi publik yang dapat dimodifikasi aplikasi lain.
- Jangan menimpa APK rilis terdahulu. Gunakan nama/path immutable, checksum, versi, dan provenance build.
- Logging updater cukup mencatat versi, status check/unduh/installer, dan kelas kegagalan; jangan mencatat token, rahasia, data order, atau informasi pelanggan.
- Pertimbangkan tanda tangan metadata terpisah sebagai penguatan masa depan, terutama bila host rilis dianggap berisiko dikompromikan. Ini bukan syarat v1; verifikasi signature APK oleh Android tetap wajib.

## Kriteria penerimaan

### Pipeline dan hosting

- [ ] Push biasa tidak membangun/mempublikasikan update produksi; tag rilis adalah trigger yang terdokumentasi.
- [ ] Kegagalan tes atau validasi versi tidak mengubah deployment, artefak aktif, atau metadata `latest.json`.
- [ ] Job deployment produksi menunggu persetujuan operator dan menggunakan secrets non-repository.
- [ ] API hanya dipublikasikan dengan konfigurasi HTTPS yang benar; login dan smoke test non-destruktif lulus setelah deploy.
- [ ] Kegagalan backup, migrasi, health check, atau ketersediaan artefak menghentikan promosi metadata APK.
- [ ] Metadata dipromosikan atomik setelah APK immutable dapat diunduh, hash cocok, dan API sehat.
- [ ] Database tidak terbuka ke internet; backup terenkripsi off-host dan restore drill tervalidasi.

### Aplikasi Android

- [ ] Build pertama yang membawa updater dapat dipasang manual pada device uji; versi setelahnya dikenali sebagai upgrade dengan application ID dan signing certificate yang sama.
- [ ] Update hanya ditawarkan bila `versionCode` remote lebih tinggi; metadata rusak, APK non-HTTPS/tidak dipercaya, unduhan kosong, dan SHA-256 yang salah ditolak.
- [ ] Kasir dapat memilih **Nanti**; tidak muncul blocker atau update wajib.
- [ ] Offline, timeout, server error, atau kegagalan check tidak menghambat login/POS, tidak menghapus Drift database, dan tidak kehilangan order/outbox pending.
- [ ] Saat setuju, Android menampilkan izin/konfirmasi sistem yang diperlukan; batal atau menolak izin kembali ke aplikasi tanpa korupsi data.
- [ ] Aplikasi baru tetap memulihkan sesi dan transaksi/outbox lokal setelah instalasi dan restart pada perangkat nyata.
- [ ] Tidak ada aplikasi yang memasang APK secara senyap atau menonaktifkan pemeriksaan keamanan Android.

### Validasi rilis

- [ ] Analyzer, tests, lint/build API, tes Flutter yang relevan, dan build APK release berhasil di CI sebelum approval.
- [ ] Uji instalasi/update dilakukan pada perangkat Android nyata pada versi Android minimum yang diputuskan serta setidaknya satu versi Android yang masih umum di kedai.
- [ ] Uji alur VPS dari jaringan luar mencakup DNS/TLS, metadata, APK, health, login, dan alur order yang tidak menghasilkan transaksi uji tak disengaja.
- [ ] Skenario rollback, backup/restore, serta kegagalan deployment diuji di environment non-production sebelum rilis operasional.

## Rencana pengujian implementasi

- **Unit/widget:** parsing dan validasi metadata; perbandingan version code; tampil/sembunyi dialog; defer; error handling; pemilihan Android/non-Android; perilaku ketika update service offline.
- **Unduhan/integrasi Android:** HTTPS, timeout/unduhan parsial, batas ukuran, checksum salah, file temporer dibersihkan, izin installer belum ada/sudah ada, installer membatalkan, dan signature/package mismatch ditolak oleh OS.
- **POS regression:** startup tanpa jaringan, login, transaksi offline, restart, outbox/retry, dan pemulihan local Drift setelah update package.
- **API/pipeline:** lint, build, unit/e2e; validasi PostgreSQL hanya menggunakan URL test disposable. Workflow diuji tanpa secret production lebih dulu, lalu deployment staging/VPS uji setelah environment tersedia.
- **Operasional:** TLS dari jaringan eksternal, backup dan restore non-production, rilis sukses, migrasi gagal, health check gagal, upload gagal, serta promosi metadata atomik.

Jangan menyebut fitur production-ready hanya berdasarkan build/test lokal. Instalasi/update dengan signature produksi, perilaku pada perangkat fisik, domain/TLS VPS, dan restore database harus dibuktikan terpisah.

## Hal yang dikonfirmasi saat perencanaan implementasi

- OS, spesifikasi, IP publik/firewall, domain/DNS, dan akses administrasi VPS.
- Apakah PostgreSQL sudah memuat data operasional; lokasi dan ukuran database; strategi cutover dan backup sebelum pemindahan.
- Pemilik repository GitHub, branch/tag policy, GitHub Actions quota, environment approval, dan akses runner ke VPS.
- Android minimum yang ditargetkan, daftar perangkat kedai, pengalaman izin “install unknown apps”, ukuran APK, dan kebijakan retensi rilis.
- Cara memperoleh/menyimpan signing key yang telah dipakai untuk APK awal yang sudah dibagikan. Bila APK awal tidak memakai signing key produksi yang dapat dipertahankan, Android tidak dapat memasangnya sebagai upgrade; perlu rencana migrasi pemasangan sebelum onboarding kedai.
- Kesiapan versi API untuk kompatibilitas dengan aplikasi yang belum update serta waktu maintenance yang dapat diterima usaha.

## Referensi repository

- [Panduan operasi produksi](../../production-operations.md)
- [Dokumentasi arsitektur](../../Architecture.md)
- [Dockerfile API](../../../apps/api/Dockerfile)
- [Android manifest](../../../apps/mobile/android/app/src/main/AndroidManifest.xml)
- [Versi dan dependencies Flutter](../../../apps/mobile/pubspec.yaml)
- [Klien API POS dan validasi HTTPS release](../../../apps/mobile/lib/features/pos/pos_api_client.dart)
- [Entrypoint aplikasi Flutter](../../../apps/mobile/lib/main.dart)
- [README setup proyek](../../../README.md)
