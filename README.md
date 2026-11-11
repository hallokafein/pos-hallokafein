# Hallo.Kafein POS — application setup

Foundation for the mobile POS project. The previous standalone concept remains at [docs/design/pos-design-system-sample.html](docs/design/pos-design-system-sample.html); the domain and workflow database diagrams are in [docs/design/pos-database-diagrams/README.md](docs/design/pos-database-diagrams/README.md).

## Stack

| Area | Technology |
|---|---|
| Mobile client | Flutter stable + Dart, Material 3 |
| State and dependency management | Riverpod |
| Routing | go_router |
| API networking | Dio |
| Local database (read cache, legacy-order recovery) | Drift + SQLite |
| Backend | NestJS 12 + TypeScript, REST API |
| Validation | class-validator + class-transformer |
| Relational database | PostgreSQL 18 |
| ORM and migrations | Prisma ORM 7 + PostgreSQL driver adapter |
| Analytics warehouse | PostgreSQL schema `analytics` (fact/dim tables) filled by an incremental ETL in the API |
| Forecasting service | Python 3 + scikit-learn Random Forest (`apps/ml-forecast`, HTTP on port 8001) |
| Local database runtime | Docker Compose (PostgreSQL only) |

Panduan jenis testing, cakupan skenario, contoh kode, alasan pemilihan, dan perintah menjalankan test tersedia di [docs/testing.md](docs/testing.md).

**Chosen Prisma version:** Prisma 7 is pinned intentionally. Prisma 8 is currently a release candidate and its query API / feature set is still evolving. Revisit the upgrade after Prisma 8 is generally available and the missing POS-critical features have been evaluated.

The application folders are deliberately separate: `apps/mobile` is the Flutter app, `apps/api` is the NestJS API, and `apps/ml-forecast` is the Python forecasting service.

Analytics runs in two layers. The API copies orders, financial events and stock movements into the PostgreSQL `analytics` schema with a per-outlet watermark and a 48-hour lookback, then serves `/api/v1/analytics/*` from those fact tables. `/analytics/restock-suggestions` is rule-based only (lead time, cover time, reorder level) and never writes stock or purchase orders. `/analytics/forecast` and `/analytics/sales-forecast` call the Python service through `ML_FORECAST_URL` (default `http://127.0.0.1:8001`) with a 15-second timeout; if the service is unreachable the API answers 503 instead of inventing numbers. Set `ANALYTICS_ETL_SCHEDULE_ENABLED=true` to run the ETL every 30 minutes (a PostgreSQL advisory lock keeps only one API instance running it); otherwise run `npm run analytics:etl --workspace @hallo-kafein/api` manually. PostgreSQL is the server source of truth (including the derived `analytics` schema); SQLite on the client stores outlet-scoped cache/server copies and legacy recovery data. Server-backed checkout is sent directly to the API; if offline, no new accepted/pending order is created locally. Legacy unsent orders are retained for explicit recovery and never blindly replayed. Mobile order IDs are idempotency keys, and the API persists immutable order snapshots with outlet-scoped reads and fulfillment updates. Bootstrap the first Owner using `BOOTSTRAP_SECRET`; after setup, trusted operators register additional outlets and their first Owner locally with `npm run outlet:create --workspace @hallo-kafein/api`, which writes directly to PostgreSQL. Owners sign in through the existing app, and each session is scoped to one outlet. Provisioning is CLI-only: no outlet-provisioning secret or route is included in the Android client. The implemented backend tables, routes, invariants, operational setup, and v1 limitations are documented in [apps/api/docs/database-design.md](apps/api/docs/database-design.md).

## Versions in this workspace

- Flutter 3.47.5 / Dart 3.13.4 are installed. Flutter dependencies are resolved and app code is analyzed/tested.
- Node.js 24.14.1 / npm 11.12.1 are installed. API dependency tree resolves and API build/lint/tests pass. `npm install` may show an engine warning from transitive Nest CLI tooling requiring Node 24.15+; the installed runtime works for current checks.
- Docker 29.8.1 with Compose v5.5.1 is installed, but the Docker Desktop daemon was not running during the last check. Start Docker Desktop before `docker compose up -d postgres`.
- Flutter Doctor finds Android SDK 36.1.0 and the SDK command-line tools installed; its only warning is that some Android licenses are not accepted (`flutter doctor --android-licenses`). A debug Android APK build succeeded with this toolchain.
- Flutter dependencies are installed and Drift database code is generated. NestJS dependencies and Prisma Client are installed/generated; API build, lint and all automated tests pass.

## Local setup

### 1. Requirements

Install:
- Flutter stable (the current stable release; target Android/iOS for cashier tablets/phones).
- Node.js 24.14.1 and npm (API checks pass; a transitive Nest CLI dependency can still emit an engine warning for versions below 24.15).
- Docker Desktop with Docker Compose, or a local PostgreSQL 18 server.
- Android Studio/SDK command-line tools and accept the Android licenses for Android builds. macOS with Xcode is needed for iOS builds.

Run `flutter doctor -v` and `node --version` before setup.

### 2. Flutter dependencies

```bash
cd apps/mobile
flutter pub get
dart run build_runner build
flutter analyze
flutter test
```

Drift/SQLite stores local cache and legacy order-recovery data. Server-backed checkout requires API connectivity; do not store card data or raw payment credentials in the local database.

### 3. Backend dependencies and local database

```bash
npm install
cp apps/api/.env.example apps/api/.env
# Install Docker Desktop first, or point DATABASE_URL at your local PostgreSQL server.
docker compose up -d postgres
npm run db:generate
npm run db:deploy
npm run dev:api
```

The development-only database credentials in Compose are not suitable for staging or production. Configure unique secrets and least-privilege users outside local development. Production deploys should use `npm run db:deploy`, not `migrate dev`.

#### Integration tests (PostgreSQL + legacy-order recovery)

The API's PostgreSQL integration suite creates a uniquely named temporary schema, applies the complete Prisma migration history, verifies persisted server-priced orders/idempotent retries, and drops the schema afterward. Use a dedicated test database account with permission to create/drop schemas; do not point this at production:

Bash/macOS/Linux:

```bash
POSTGRES_TEST_DATABASE_URL="postgresql://pos_test:local_test_only@localhost:5433/hallo_kafein_test?schema=public" npm run test:integration:postgres
```

PowerShell:

```powershell
$env:POSTGRES_TEST_DATABASE_URL = "postgresql://pos_test:local_test_only@localhost:5433/hallo_kafein_test?schema=public"
npm run test:integration:postgres
```

The forecasting service has its own test file (`apps/ml-forecast/test_forecast_rf.py`, run with `pytest` or `python -m unittest`). The dedicated PostgreSQL command requires `POSTGRES_TEST_DATABASE_URL` and fails fast if it is missing; the PostgreSQL suite is skipped when running the broader `npm run test:api` command without that variable. The legacy-order recovery integration test uses a temporary on-disk SQLite database and a fake API transport to simulate restart, ensuring an unsent legacy order is retained and not blindly submitted, while server orders are reconciled:

```bash
cd apps/mobile
flutter test test/offline_recovery_integration_test.dart
```

The test PostgreSQL URL must refer to a disposable test database and a role allowed to create schemas. Never use a production URL: test teardown removes its generated schema.

The tracked schema migrations initialize the POS, forecasting inputs, immutable recipe snapshots/versions, reason-tagged stock ledger and source-tagged non-overlapping menu availability intervals. Stock reconciliation reports theoretical usage against actual sale movements, with unknown legacy snapshots left explicitly unpriced; seed/test data is not included.

## Implementation status, deployment and open scope

- Implemented NestJS authentication/bootstrap/session restoration/logout, outlet-scoped POS order API, persistent PostgreSQL Prisma models/migration, idempotent order snapshots, validation, pagination, and fulfillment PATCH.
- Implemented Flutter secure token session handling, outlet-keyed Drift databases, direct server-backed checkout, cache of server orders, legacy recovery protection, fulfillment update queue, and BI/CSV backed by outlet orders. Demo mode remains separate and local.
- Prisma Client generation, API lint/build/unit tests, and PostgreSQL CLI provisioning/isolation integration tests pass. `flutter build windows --debug` requires Visual Studio C++ ATL (`atlstr.h` missing in the current machine); install the ATL component to build Windows. (Mobile tests are platform independent.)
- Prisma schema/migrations and `.env.example` are ready. The owner-PIN migration and local PostgreSQL provisioning CLI are verified against a disposable test database. Configure your own `DATABASE_URL` and initial `BOOTSTRAP_SECRET`, apply migrations with `npm run db:deploy`, then use `npm run outlet:create --workspace @hallo-kafein/api` for each additional outlet; the ignored local `.env` is not production configuration.
- Production is deployed: the API runs on a VPS from Docker Compose images and is reachable over HTTPS at `https://api.example.com` (`GET /api/v1/health` answers `200`), and release APKs are built from `apps/mobile` and installed manually on devices. The last deployed commit (`3521240`) and the deploy runbook are recorded in [docs/progress-2026-10-27.md](docs/progress-2026-10-27.md) and [docs/deploy-prod-runbook.md](docs/deploy-prod-runbook.md); [DEPLOY.md](DEPLOY.md) documents the first deploy procedure and is now pinned to the same release (`3521240`). CI/CD is still manual (builds and deploys are run from a workstation, not a pipeline), and production database security and secrets remain an operator responsibility. Payment-provider integration is out of scope: there is no acquirer integration and no settlement reconciliation. Outlet/first-Owner provisioning is available as a trusted local CLI; staff management remains API-only. The shared Flutter Inventory UI lets both authenticated outlet roles manage materials, stock receipts/adjustments, recipes, packages, and costs/HPP; suppliers are not managed in the Flutter UI yet — the API only exposes `GET`/`POST /api/v1/suppliers` and a stock receipt may reference one, so supplier records are currently API/seed-level. Recipe saves can link or create a menu item; price recommendation uses HPP and a default 60% target margin, while menu price/margin editing remains Owner-only. Order prices are calculated from the server catalog; QRIS is recorded manually, not provider-verified. See [operator CLI instructions](apps/api/docs/database-design.md#operator-cli-register-an-outlet-and-its-first-owner).
