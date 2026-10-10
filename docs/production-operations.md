# Production operations runbook

This repository contains an implementation-ready starting point; deployment status is environment-specific. No cloud resources, signing keys, database credentials, or backup encryption identity are provisioned by this repository. Never check generated secrets into source control.

## Test account deactivation CLI (local/dev/test only)

A local operator CLI can deactivate a single test account while retaining orders and audit history. It refuses PostgreSQL database names not ending in `_test` or `_dev`, defaults to preview, and requires the exact confirmation `NONAKTIFKAN <email>`. On confirmation, it sets the user inactive and revokes all of that user's sessions in one transaction. It does not delete the user, order, refund/void, inventory, or audit data, and refuses to disable the last active Owner for an outlet.

From PowerShell or a local terminal at the repository root:

```powershell
npm run user:deactivate:test
```

Review the displayed database name and target account. Without exact confirmation, no data changes. Run this only against a disposable dev/test database; the CLI intentionally cannot target production. See [CLI design](superpowers/specs/2026-10-08-test-account-deactivation-cli-design.md) for the safety contract.

## Existing VPS deployment: Barista recipe-menu API update (2026-10-08; status rechecked 2026-10-09)

The following records the verified state for `hallokafein@139.190.100.236` and the Barista Recipe-Linked Menu Creation API change. The API source bundle (about 380 KB) was uploaded and extracted to `~/releases/barista-recipe-menu-creation/api-update`; it contains no `.env`, private key, `node_modules`, or compiled `dist`. Its SHA-256 was verified as `823a7ab5e5deb1e3ca9091461e0955d140f59ac8ed825826a913a50ab45508f9` on both local and VPS. The existing application checkout at `~/hallo-kafein` was not overwritten. It contains a production `.env` and `compose.prod.yaml`; both were left untouched.

The deployment was later run manually in the user's VPS terminal. Captured output shows the release image built successfully and the `api` container started. The immediate health request got a connection reset while the container was restarting; subsequent independent checks on 2026-10-09 returned HTTP 200 from `127.0.0.1:3000/api/v1/health`, and a Node API process was running. Docker access is still denied to the SSH account without sudo. This confirms that the API responds, but does not independently prove the running image uses the release source because container metadata and logs cannot be queried as that account. No database migration was run; the feature does not change Prisma schema. Mobile source was not uploaded in this API-only deployment, so the UI update still needs a mobile release/install.

## VPS deployment record and remaining verification

The deployment commands below are preserved for audit/rollback reference. The release source was built from the isolated directory using a Compose override; the existing `.env`, Compose service config, and `postgres_data` volume were not intentionally changed. Two sudo-password attempts failed before the successful manual run; the shell then echoed an extra prompt fragment as a command and reported `command not found`. Despite that shell noise, the later Compose output showed `db` and `api` services, a successful API image build, and the API container starting. Do not infer that `sudo -v` succeeded; activation evidence comes from the later `sudo docker compose` output.

```bash
set -eu
cd "$HOME/hallo-kafein"
RELEASE="$HOME/releases/barista-recipe-menu-creation/api-update"
cat > "$RELEASE/compose.api-release.yaml" <<EOF
services:
  api:
    build:
      context: "$RELEASE"
      dockerfile: apps/api/Dockerfile
EOF
sudo docker compose -f "$PWD/compose.prod.yaml" -f "$RELEASE/compose.api-release.yaml" config --services
sudo docker compose -f "$PWD/compose.prod.yaml" -f "$RELEASE/compose.api-release.yaml" build api
sudo docker compose -f "$PWD/compose.prod.yaml" -f "$RELEASE/compose.api-release.yaml" up -d --no-deps api
curl -fsS http://127.0.0.1:3000/api/v1/health
```

The captured terminal output shows a successful image build and container start, followed by an initial connection reset during startup. A later independent local health check returned HTTP 200. That is evidence the API is responding, but because the SSH account cannot inspect Docker without sudo, the running image digest, container logs, and deployed route behavior have not been independently verified. The root domain also failed DNS resolution during earlier inspection. Do not claim the feature has been verified on production until an authorized operator confirms the image/source and tests recipe creation/update through the live API.

If authorized Docker access is available and rollback is needed, rebuild/recreate the API from the original checkout (which was not overwritten by staging):

```bash
cd "$HOME/hallo-kafein"
sudo docker compose -f "$HOME/hallo-kafein/compose.prod.yaml" build api
sudo docker compose -f "$HOME/hallo-kafein/compose.prod.yaml" up -d --no-deps api
curl -fsS http://127.0.0.1:3000/api/v1/health
```

Do not run `docker compose down -v`, remove `postgres_data`, overwrite `.env`, or run the migration profile for this feature. No schema migration is needed. Mobile source was not uploaded in this API-only deployment and still requires a mobile release/install.

## Stack and scope

- API: NestJS 12, containerized with [apps/api/Dockerfile](../apps/api/Dockerfile); exposes port `3000` and `/api/v1/health`.
- Runtime suggestion: a managed container service such as Cloud Run, in the same region as the database; its default service URL is HTTPS, and a custom domain requires domain ownership plus the platform's mapping/load-balancer setup.
- Database suggestion: managed PostgreSQL in the shop's approved region. The project currently targets PostgreSQL 18 locally; verify supported major version, Jakarta/Singapore region, restore/PITR capabilities, and pricing before creating a managed database. Cloud SQL PostgreSQL 18 availability may be Preview depending on region/instance configuration; do not use a preview database for production without explicitly accepting that risk. PostgreSQL 17 is a safer managed choice if 18 is not GA in the selected region.
- Store `DATABASE_URL` and `BOOTSTRAP_SECRET` in the runtime's secret manager, grant the API service identity only read access, and never bake them into the image, repository, Flutter build, or deployment command text. Use a separate least-privilege runtime DB user and an operator-only migration/provisioning account. Require encrypted PostgreSQL transport (`sslmode=require` or stronger according to provider); restrict ingress to application/operator networks and apply migrations with `npm run db:deploy` before rollout.
- The server terminates HTTPS at the managed ingress; keep raw API container ingress private to the platform's HTTPS proxy. Allow only required browser origins in `CORS_ORIGIN`, or leave unset when only native mobile apps call the API.
- Existing auth throttling uses in-process memory. Run one API instance unless/until rate limiting is moved to shared storage; serverless horizontal scaling otherwise weakens limits across instances. The current `/health` is a liveness endpoint, not a DB-readiness probe.

### Example Cloud Run / Cloud SQL setup checklist (operator-run)

This is a checklist, not an applied deployment script. Review pricing and IAM with the project owner before executing:

1. Create a billing-enabled cloud project and select an approved nearby region, e.g. `asia-southeast2` (Jakarta) or `asia-southeast1` (Singapore), provided **both** selected services and the required PostgreSQL GA major version are available there.
2. Create a managed PostgreSQL instance with automated backups, PITR/WAL retention, deletion protection, encrypted storage, restricted/private connectivity, maintenance window, and explicit retention. Create separate runtime and migration/operator roles; do not use the database superuser in the API.
3. Create a Cloud Run service identity. Grant only Cloud SQL Client (if using Cloud SQL connectivity) and Secret Manager Secret Accessor on the exact secrets. Do not grant project Owner/Editor to runtime.
4. Build/deploy [apps/api/Dockerfile](../apps/api/Dockerfile) through the platform; set `NODE_ENV=production`, `PORT=3000`, and map DB/bootstrap secrets using pinned secret versions. Set min/max instances and DB connection limits together; Nest currently creates a PostgreSQL pool with its library defaults, so cap concurrency/instances to avoid exhausting the DB.
5. Verify public URL responds successfully at `/api/v1/health` over HTTPS. Configure a custom domain using managed certificate provisioning only after verifying domain ownership and DNS access. Confirm HTTP redirects to HTTPS, the certificate hostname/chain, and a current TLS policy.
6. Run migrations from a trusted one-off job/operator context with the migration-only database credential. Bootstrap the initial Owner once, then rotate/disable `BOOTSTRAP_SECRET` if application policy permits; note that the current bootstrap endpoint still reads that value for empty-database bootstrap.
7. Configure production app API URL in Flutter release builds using `--dart-define=POS_API_BASE_URL=https://api.example.id`; never use localhost or a plaintext URL for production. Keep the domain configurable per environment and run a real device login/order smoke test.
8. Monitor API/database availability, saturation, failed migrations, backup status, and auth abuse. Alert on backup failure and DB storage/connection thresholds. Define RPO/RTO with the business owner before accepting transactions.

## Secrets and access control

Required runtime variables are listed in [apps/api/.env.production.example](../apps/api/.env.production.example). It is a placeholder template only.

- Secret Manager: `DATABASE_URL`, `BOOTSTRAP_SECRET`, and any temporary `OWNER_MODE_PIN`. Inject pinned versions at runtime; do not pass literal secrets as command-line arguments, Docker build args, labels, logs, or CI output.
- `BOOTSTRAP_SECRET` must be randomly generated (at least 32 bytes of entropy), delivered out of band, and stored only in the platform secret manager. Never place it in Flutter's `--dart-define` or app binary.
- `OWNER_MODE_PIN` is a legacy migration-only fallback; omit it for new deployments and remove it after all old Owner PINs are migrated.
- Use separate principals for deployment, runtime API, DB migration, outlet provisioning, and backup restore. Require MFA for cloud/operator accounts; review IAM quarterly and after staff changes.
- Treat `.env`, `.env.local`, signing key files, database dumps, and decryption identity as highly sensitive. The checked-in `.env.production.example` contains placeholders, never actual credentials.

## Android production upload signing

The selected production target is `apps/mobile` (application ID `id.hallo.kafein.hallo_kafein_pos`). The Gradle configuration requires a private `android/key.properties` file for release tasks. A local-only debug-signing escape hatch exists for developer testing (`-PallowDebugReleaseSigning=true`); never enable it for store builds.

1. Enable Play App Signing for the Play listing; Google holds the app-signing key and you protect the upload key.
2. On a trusted release machine, create the upload keystore in a private location outside the checkout with Java `keytool`. Use an owner-managed password vault to store keystore and passwords separately, and create at least one encrypted offline backup. Do not paste private credentials into chat, issue trackers, CI logs, or repository files.
3. Copy [apps/mobile/android/key.properties.example](../apps/mobile/android/key.properties.example) to `apps/mobile/android/key.properties`, fill it with the private keystore path/password/alias, and verify it is ignored by both gitignore files. Keep the JKS outside source control and outside ordinary cloud sync unless that backup is encrypted and access-controlled.
4. Set `POS_API_BASE_URL` to the HTTPS production API and run `flutter build appbundle --release --dart-define=POS_API_BASE_URL=https://api.example.id` from `apps/mobile`. Debug builds use localhost by default; release builds assert that the configured URL uses HTTPS.
5. Before upload, inspect the AAB package ID/version and signing certificate with Android build tools, verify the upload certificate fingerprint against Play Console, and test the signed artifact on physical Android devices.
6. If the app-signing/upload key is lost or compromised, follow the Play Console upload-key reset flow. Never silently create a new key and expect it to update an existing listing.

Signing identities for Apple distribution are not configured here; iOS App Store signing needs an Apple Developer team, certificates/profiles, and release-machine setup.

## Database backups and retention

Managed PostgreSQL automated backups/PITR are the primary recovery mechanism. Set retention based on the agreed RPO/legal requirements, enable deletion protection, and keep a separate cross-project/account copy if the impact model includes project compromise or accidental project deletion. A local `pg_dump` is defense-in-depth, not a substitute for managed PITR.

For self-managed/portable encrypted snapshots, [apps/api/scripts/backup-postgres.sh](../apps/api/scripts/backup-postgres.sh) creates a custom-format dump, validates the archive listing, encrypts with age, writes SHA-256, and applies local retention. It requires `DATABASE_URL`, `BACKUP_AGE_RECIPIENT` (a public age recipient string), `pg_dump`, `pg_restore`, `age`, Python 3, and `sha256sum`. Store `BACKUP_AGE_RECIPIENT` publicly, but protect the corresponding private identity separately in an approved secrets vault/offline escrow. Send backups to a private remote object store with object versioning/retention lock using provider workload identity (avoid long-lived access keys), and monitor job exit status and backup freshness. The sample writes locally; it does **not** upload off-host automatically.

Example (operator shell with secret values supplied from a secret manager):

```bash
export DATABASE_URL="postgresql://..."   # retrieve securely; never echo or save in command history
export BACKUP_AGE_RECIPIENT="age1..."   # public recipient is not a secret
export BACKUP_DIR="/secure-backup-staging"
export BACKUP_RETENTION_DAYS=30
apps/api/scripts/backup-postgres.sh
```

Set a scheduler to invoke this command, capture/alert on non-zero exit, and copy completed `.age` plus `.sha256` to protected off-host storage. Use a random backup recipient and keep the private decryption identity separate from the API and backup store. Test key recovery as part of the restore drill.

## Restore drill — disposable database only

[apps/api/scripts/restore-test-postgres.sh](../apps/api/scripts/restore-test-postgres.sh) decrypts a selected archive and restores it transactionally to a database whose parsed name ends in `_test` or `_restore_test`; it never uses `--clean`. It verifies a non-empty table catalog and that the expected `outlets` table can be queried. It requires an already-created, empty disposable database, `RESTORE_TEST_DATABASE_URL`, `BACKUP_FILE`, `BACKUP_ENCRYPTION_IDENTITY_FILE`, `age`, `pg_restore`, `psql`, Python 3, and a PostgreSQL service reachable by the operator. Do **not** grant this tool production credentials. Never point the restore URL at production; it must have a distinct database name and least-privilege target credentials.

```bash
export BACKUP_FILE="/secure-backup-staging/hallo-kafein-YYYYMMDDTHHMMSSZ.dump.age"
export BACKUP_ENCRYPTION_IDENTITY_FILE="/secure-key-escrow/hallo-kafein-backup-identity.txt"
export RESTORE_TEST_DATABASE_URL="postgresql://restore_operator:...@restore-host:5432/hallo_kafein_restore_test?sslmode=require"
apps/api/scripts/restore-test-postgres.sh
```

A successful exit is the minimum restore proof. Record backup timestamp/checksum, restored table count, row counts for critical tables (`outlets`, `users`, `orders`, `inventory_items`, `stock_movements`), schema/migration version, test operator, elapsed restore time, and issues. Run a real application read-only smoke test against the restored database where possible. Drop the disposable database after sign-off using the provider/operator's normal database management tools. Schedule quarterly restore drills and after major schema/provider changes.

## Android/store and HTTPS acceptance gate

- [ ] API health endpoint returns 200 through HTTPS and certificate verification succeeds.
- [ ] Mobile app built with `POS_API_BASE_URL=https://...`; no production HTTP or localhost URL in release artifact.
- [ ] Release uses a private upload key with Play App Signing enabled; debug signing is rejected for Play upload.
- [ ] Production bootstrap credential and DB connection are platform-managed secrets with least privilege.
- [ ] Database version is GA/supported in the selected region, migrations applied, deletion protection enabled, backup/PITR retention set.
- [ ] Encrypted backup job runs and verifies; output copied off-host; alerting enabled.
- [ ] Isolated restore drill succeeds from encrypted copy and business RPO/RTO are documented.
- [ ] API and database monitoring, incident contacts, key/secret rotation, and rollback owners are documented.

## References

- [Cloud Run documentation](https://docs.cloud.google.com/run/docs) — container hosting, domain mapping, managed TLS.
- [Cloud Run secrets](https://docs.cloud.google.com/run/docs/configuring/services/secrets) — bind Secret Manager versions to runtime services.
- [Cloud Run → Cloud SQL](https://docs.cloud.google.com/sql/docs/postgres/connect-run) — same-region connection and Cloud SQL IAM/service identity setup.
- [Cloud SQL backup overview](https://docs.cloud.google.com/sql/docs/postgres/backup-recovery/backups) — scheduled/on-demand encrypted backups and retention.
- [Cloud SQL PostgreSQL release notes](https://docs.cloud.google.com/sql/docs/postgres/release-notes) — check current PostgreSQL 18 GA/preview status.
- [Flutter Android release](https://docs.flutter.dev/deployment/android) — upload-key signing setup and AAB release.
- [Android app signing](https://developer.android.com/studio/publish/app-signing) — upload key vs Play app-signing key.
