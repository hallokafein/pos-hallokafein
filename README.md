# Hallo.Kafein POS

Sistem kasir (POS) Hallo.Kafein: API NestJS, basis data PostgreSQL, layanan prakiraan permintaan berbasis Python, dan aplikasi kasir Flutter. Repo ini berisi seluruh komponen yang dibutuhkan untuk menjalankan sistem dari backend sampai front end di satu komputer.

| Komponen | Teknologi | Port bawaan |
|---|---|---|
| `apps/api` | NestJS 12 + TypeScript, Prisma ORM 7 | `3000` |
| Basis data | PostgreSQL 18 (Docker Compose) | `5433` di host, `5432` di dalam container |
| `apps/ml-forecast` | Python 3, scikit-learn 1.8 | `8001` |
| `apps/mobile` | Flutter stable, Dart, Riverpod, Drift | — |

Semua rute API berada di bawah prefiks `/api/v1`, misalnya `GET http://localhost:3000/api/v1/health`.

## Prasyarat

| Kebutuhan | Versi / catatan |
|---|---|
| Node.js + npm | `^20.19.0`, `^22.12.0`, atau `>=24`. Root `package.json` menolak versi lain. |
| Docker Desktop (Compose) | Untuk PostgreSQL lokal. Alternatif: server PostgreSQL 18 yang sudah ada. |
| Flutter SDK | Stable, Dart `>=3.3.0 <4.0.0`. Jalankan `flutter doctor -v`. |
| Visual Studio 2022+ | Workload **Desktop development with C++**, untuk target Windows. |
| Android SDK + lisensi | Untuk build Android: `flutter doctor --android-licenses`. |
| Python 3.11+ | Hanya bila layanan prakiraan dipakai. |

Periksa lebih dulu:

```bash
node --version
npm --version
docker --version
flutter --version
python --version    # Windows: bila perintah ini membuka Microsoft Store, pakai py -3 --version
```

## 1. Backend: API dan basis data

Jalankan seluruh perintah npm dari **akar repo** (folder yang berisi `package.json` root), karena API terdaftar sebagai npm workspace.

### 1.1 Pasang dependensi

```bash
npm install
```

Peringatan engine dari `@nestjs/cli` (meminta Node 24.15+) boleh diabaikan selama versi Node Anda memenuhi `engines` di atas.

### 1.2 Siapkan berkas environment

```bash
cp apps/api/.env.example apps/api/.env
```

Sesuaikan isinya:

| Variabel | Keterangan |
|---|---|
| `DATABASE_URL` | Bawaan sudah cocok dengan PostgreSQL Compose: `postgresql://pos:pos_local_only@localhost:5433/hallo_kafein?schema=public`. Ganti bila memakai server sendiri. |
| `PORT` | Port API, bawaan `3000`. |
| `BOOTSTRAP_SECRET` | Rahasia sekali pakai (minimal 32 karakter) untuk membuat Owner pertama dari layar masuk aplikasi. Ganti nilainya, jangan dipakai di build Android. |
| `CORS_ORIGIN` | Daftar origin browser yang diizinkan, dipisah koma, misalnya `http://localhost:8080`. Kosong berarti akses lintas origin ditolak. Diperlukan bila aplikasi dibuka di web. |
| `ANALYTICS_ETL_SCHEDULE_ENABLED` | `true` untuk menjalankan ETL analytics tiap 30 menit. Bawaan `false`. |
| `ML_FORECAST_URL` | Alamat layanan prakiraan. Bawaan di kode: `http://127.0.0.1:8001`. Tambahkan barisnya bila port berbeda. |

`apps/api/.env` tidak masuk git; jangan commit nilai aslinya.

### 1.3 Nyalakan PostgreSQL

```bash
docker compose up -d postgres
docker compose ps          # status harus healthy
```

Bila memakai PostgreSQL sendiri, lewati langkah ini dan arahkan `DATABASE_URL` ke server tersebut. Kredensial Compose hanya untuk pengembangan lokal.

### 1.4 Terapkan skema dan migrasi

```bash
npm run db:generate        # membuat Prisma Client
npm run db:deploy          # menerapkan semua migrasi
```

`npm run db:migrate` hanya untuk pengembangan saat mengubah skema; di lingkungan bersama dan produksi selalu pakai `db:deploy`. Tidak ada langkah seed katalog: data menu dan bahan diisi dari aplikasi (mode Owner) atau lewat API.

### 1.5 Jalankan API

```bash
npm run dev:api            # mode watch
```

Uji dari terminal lain:

```bash
curl http://localhost:3000/api/v1/health
```

Balasan `200` menandakan API dan koneksi basis data siap. Perintah backend lain yang tersedia: `npm run build:api`, `npm run lint:api`, `npm run test:api`, `npm run db:studio`.

### 1.6 Outlet dan Owner

- **Owner pertama**: dibuat dari layar masuk aplikasi memakai `BOOTSTRAP_SECRET` yang ada di `apps/api/.env`.
- **Outlet berikutnya beserta Owner pertamanya**: dijalankan di komputer operator yang punya akses langsung ke basis data.

```bash
npm run outlet:create --workspace @hallo-kafein/api
```

Setiap sesi terikat pada satu outlet. Rincian argumen CLI ada di [apps/api/docs/database-design.md](apps/api/docs/database-design.md#operator-cli-register-an-outlet-and-its-first-owner).

## 2. Layanan prakiraan permintaan (`apps/ml-forecast`)

Layanan ini dipakai endpoint `/api/v1/analytics/forecast` dan `/api/v1/analytics/sales-forecast`. Tanpa layanan ini API membalas `503`, bukan angka karangan, sehingga bagian prakiraan di aplikasi tidak berfungsi. Bagian lain (kasir, inventory, laporan) tetap jalan.

```bash
cd apps/ml-forecast
python -m venv .venv             # Windows: py -3 -m venv .venv
source .venv/Scripts/activate    # Windows Git Bash
# source .venv/bin/activate      # macOS/Linux
pip install -r requirements.txt
python forecast_rf.py serve      # mendengarkan 127.0.0.1:8001
```

Ubah alamat dengan `ML_FORECAST_HOST` dan `ML_FORECAST_PORT`. Uji cepat:

```bash
python -m unittest test_forecast_rf.py
curl -X POST http://127.0.0.1:8001/evaluate -H "Content-Type: application/json" \
  -d '{"days":[1,2,3,4,5,6,7,8,9,10,11,12,13,14],"quantities":[5,6,5,7,6,8,7,9,8,9,10,9,11,10]}'
```

Model dilatih saat permintaan pertama; data historis diambil API dari basis data, bukan dari layanan ini.

## 3. Front end: aplikasi Flutter

```bash
cd apps/mobile
flutter pub get
dart run build_runner build --delete-conflicting-outputs
```

`build_runner` menghasilkan kode Drift; jalankan ulang setiap kali tabel lokal berubah. Folder `windows/`, `android/`, `ios/`, dan `web/` sudah ada di repo — jangan menjalankan `flutter create` di sini karena akan menimpa runner.

### 3.1 Menjalankan

`POS_API_BASE_URL` hanya berisi **origin**, tanpa `/api/v1`, karena klien menambahkannya sendiri. Bawaannya `http://localhost:3000`.

```bash
# Windows desktop
flutter run -d windows --dart-define=POS_API_BASE_URL=http://localhost:3000

# Android (lihat ID perangkat lewat `flutter devices`; emulator memakai 10.0.2.2,
# perangkat fisik memakai IP LAN komputer)
flutter run -d <device-id> --flavor staging --dart-define=POS_API_BASE_URL=http://10.0.2.2:3000

# Web (data hanya di memori, hilang saat halaman dimuat ulang)
flutter run -d chrome --dart-define=POS_API_BASE_URL=http://localhost:3000
```

Catatan:

- Perangkat fisik tidak bisa memakai `localhost`; gunakan alamat IP komputer di jaringan yang sama dan pastikan port `3000` terbuka.
- Build **release** mensyaratkan `POS_API_BASE_URL` berawalan `https://`; build debug menerima `http://`.
- Build Android wajib menyertakan flavor: `--flavor production` (paket `id.hallo.kafein.hallo_kafein_pos`) atau `--flavor staging` (paket `.staging`, bisa terpasang berdampingan).
- Bila dibuka sebagai web, isi `CORS_ORIGIN` di `apps/api/.env` dengan origin aplikasi, misalnya `http://localhost:8080`.
- Yang disimpan lokal hanya cache Drift per outlet dan data pemulihan order lama. Checkout akun server tetap memerlukan API aktif.

### 3.2 Masuk pertama kali

1. API dan PostgreSQL menyala, aplikasi terbuka dengan `POS_API_BASE_URL` yang benar.
2. Dari layar masuk, buat Owner pertama memakai `BOOTSTRAP_SECRET`.
3. Setelah Owner ada, outlet berikutnya didaftarkan lewat CLI pada bagian 1.6, lalu Owner tersebut masuk dengan akunnya.
4. Mode demo bersifat lokal, tanpa API, dan tidak menyinkronkan data.

### 3.3 Menjalankan klien Windows ke server staging

Server staging ada di `https://staging.example.com`, dengan API pada origin yang sama. Isi `POS_API_BASE_URL` hanya origin, karena klien menambahkan `/api/v1` sendiri.

```bash
cd apps/mobile
flutter config --enable-windows-desktop
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run -d windows --dart-define=POS_API_BASE_URL=https://staging.example.com
```

Hanya membangun, tanpa menjalankan:

```bash
flutter build windows --debug --dart-define=POS_API_BASE_URL=https://staging.example.com
```

Prasyarat dan catatan:

- `flutter doctor` harus menampilkan **Visual Studio - develop Windows apps** bertanda centang; bila build berhenti pada `atlstr.h`, tambahkan komponen **C++ ATL**.
- Folder `windows/` sudah ada di repo; jangan jalankan `flutter create` di `apps/mobile`.
- Masuk memakai akun outlet staging. Token disimpan di secure storage Windows, dan cache Drift dipisah per outlet sehingga berganti server tidak memakai data outlet lain.
- Build release menolak base URL non-HTTPS; staging sudah HTTPS sehingga aman untuk build debug maupun release.
- API staging harus sudah memuat migrasi terakhir. Bila `GET /api/v1/inventory/brew-bases` membalas 404, kontainer masih memakai kode lama dan bagian **Base seduh** pada editor resep tidak bisa dipakai.
- Untuk kembali ke API lokal, ganti nilainya menjadi `http://localhost:3000`.

## 4. Urutan menjalankan harian

Empat terminal, dengan urutan:

```bash
# 1. basis data
docker compose up -d postgres

# 2. API
npm run dev:api

# 3. layanan prakiraan (opsional, wajib untuk fitur prakiraan)
cd apps/ml-forecast && source .venv/Scripts/activate && python forecast_rf.py serve

# 4. aplikasi kasir
cd apps/mobile && flutter run -d windows --dart-define=POS_API_BASE_URL=http://localhost:3000
```

## 5. Menjalankan pengujian

```bash
npm run test:api                 # unit test API
npm run lint:api
npm run build:api

cd apps/mobile
flutter analyze
flutter test
flutter build web --debug
```

Uji integrasi PostgreSQL membuat skema sementara bernama unik, menerapkan seluruh migrasi, lalu menghapusnya. Arahkan ke basis data sekali pakai, bukan produksi:

```bash
POSTGRES_TEST_DATABASE_URL="postgresql://pos:pos_local_only@localhost:5433/hallo_kafein?schema=public" \
  npm run test:integration:postgres
```

URL di atas memakai basis data lokal dari Compose; suite membuat skemanya sendiri lalu menghapusnya, jadi data di skema `public` tidak tersentuh.

Rincian cakupan dan contoh perintah ada di [docs/testing.md](docs/testing.md). `flutter test --platform chrome` tidak didukung karena widget test memakai `drift/native`; jalankan `flutter test` pada VM/native.

## 6. Masalah yang sering muncul

| Gejala | Sebab dan penanganan |
|---|---|
| `Prisma Client not found` saat menjalankan API | `npm run db:generate` belum dijalankan atau gagal. |
| API gagal start: `Can't reach database server` | Container PostgreSQL belum sehat, atau `DATABASE_URL` menunjuk port/host lain. Cek `docker compose ps` dan `docker compose logs postgres`. |
| `permission denied for schema public` atau migrasi gagal | Peran basis data tidak berhak membuat tabel. Pakai peran pemilik basis data untuk `db:deploy`. |
| Aplikasi menampilkan error koneksi | `POS_API_BASE_URL` salah (harus origin saja), API mati, atau `localhost` dipakai dari perangkat fisik. |
| Permintaan dari browser diblokir CORS | Tambahkan origin aplikasi ke `CORS_ORIGIN` di `apps/api/.env`, lalu restart API. |
| Build Windows berhenti dengan `atlstr.h` tidak ditemukan | Tambahkan komponen **C++ ATL** lewat Visual Studio Installer. |
| Build Android gagal: flavor tidak disebut | Tambahkan `--flavor production` atau `--flavor staging`. |
| Prakiraan membalas `503` | Layanan `apps/ml-forecast` belum berjalan atau `ML_FORECAST_URL` tidak sesuai. |
| `Connection refused` di port 3000/5433/8001 | Ada proses lain memakai port tersebut. Hentikan proses lama atau ganti `PORT`/`ML_FORECAST_PORT`. |

## 7. Dokumen terkait

- [docs/testing.md](docs/testing.md) — strategi dan perintah pengujian.
- [apps/api/docs/database-design.md](apps/api/docs/database-design.md) — tabel, rute, invarian, dan CLI operator.
- [DEPLOY.md](DEPLOY.md) dan [docs/deploy-prod-runbook.md](docs/deploy-prod-runbook.md) — deploy ke VPS.
- [apps/mobile/README.md](apps/mobile/README.md) — catatan aplikasi kasir dan flavor Android.
- [ARCHITECTURE-UML.md](ARCHITECTURE-UML.md) — arsitektur dan diagram.
