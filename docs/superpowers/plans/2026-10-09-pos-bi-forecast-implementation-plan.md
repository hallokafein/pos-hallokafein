# Implementation Plan: BI Forecast and Ingredient Planning

**Status:** Draft plan derived from [BI forecast design](../specs/2026-10-09-pos-bi-forecast-design.md); implementation has not started.  
**Scope:** Isolated training worker, prediction-only persistence/control APIs, and optional section in the existing Flutter BI dashboard.  
**Explicit exclusions:** No production build/release, no migration against VPS/production, no upload/deploy, no automatic retraining, no purchase-order creation, and no changes to checkout/order/inventory behavior.

## Safety invariants

- POS remains source of truth. Training uses a read-only identity and never writes to orders, order lines, inventory, stock movements, recipes, or payments.
- Training runs only after an Owner explicitly starts it. Worker is separate from the NestJS API process and from Flutter/browser execution.
- Existing API response shapes for POS and current BI screens are unchanged. Forecast API routes are additive and outlet-scoped.
- The dashboard forecast panel can fail independently. Training failure, timeout, queue outage or missing model output cannot block login, checkout, sync, fulfillment, stock or existing BI actuals.
- No forecast is represented as observed data. Include model, run ID, dataset cutoff, timezone, validation scores and warnings.
- Candidate model never becomes active automatically. Owner explicitly accepts a validated global winner. Failed/new-worse candidates leave the prior accepted model and forecast unchanged.
- Prediction migrations, builds and deployment require a later explicit user/operator request. The current approved work is documentation only.

## Phase 0 — Confirm operational choices before implementation

1. Review this plan and the design; resolve open decisions before code: prediction queue/worker hosting, artifact storage, prediction-result persistence, retention, maximum data history, concurrent run policy, Owner role/mode on job actions, and minimum history/accuracy thresholds.
2. Inspect the target environment and current VPS deployment separately before any integration; never assume local sources equal production schema or runtime.
3. Verify the three algorithm library choices and licensing/compatibility, then pin versions in a dedicated worker dependency lock. Keep worker dependencies out of Flutter and the POS API package.
4. Establish baseline regression command set for existing API, BI/mobile tests, and a representative export/fixture. Record baseline outputs before implementation.

**Gate:** user approves architecture, service choice and data retention. No build/deploy/migration in this phase.

## Phase 1 — Prediction domain contracts and storage design

1. Define typed contracts for `TrainingRun`, `ModelEvaluation`, `AcceptedModel`, `MenuForecastPoint`, `IngredientForecast`, and warnings. Include outlet, actor, status, UTC timestamps, outlet timezone, data cutoff, selected validation window, algorithm/version/config fingerprint and artifact reference/checksum.
2. Design prediction-only persistence. If PostgreSQL is selected, use new additive tables/namespaces only; do not alter POS transaction/inventory models or workbook schemas. If external/private artifact storage is selected, store only protected references/checksums in the DB.
3. Define state transitions (`queued → running → succeeded|failed|cancelled`) and safe retry/idempotency semantics. Define one active run per outlet and global worker concurrency limit.
4. Define API DTO limits (maximum history window/forecast horizon; horizon fixed to seven for v1), strict validation, stable errors and outlet-scoped authorization.
5. Provide repository-level schema/migration tests against disposable PostgreSQL only; do not apply any migration to VPS or production.

**Acceptance:** OpenAPI/DTO contract is bounded, state transitions documented, no POS model mutation, no secrets or model binaries in general logs/exports.

## Phase 2 — Read-only dataset extraction and label builder

1. Create a worker data adapter/query module with least-privilege read-only DB credentials or equivalent authenticated read-only API. Prefer a repeatable, bounded snapshot; ensure no long-held transaction/lock during training.
2. Fetch only required columns: outlet timezone, completed order timestamps/lines/product identities/quantities, void indicators, base recipe lines/units and inventory stock snapshot for purchase estimate. Do not fetch account secrets, sessions, customer PII, payment credentials or unnecessary user data.
3. Apply training label rules: only server-synced `COMPLETED`; exclude `VOID`; refunds do not reduce units; `PROCESSING` excluded; pending/offline local orders excluded.
4. Convert valid event timestamps to outlet-local calendar days; retain UTC/source provenance. Validate clock anomalies and count/explain excluded rows.
5. Build daily menu series, filling absent dates as zero under the explicitly selected convention. Include caveat that closed/stockout/menu-unavailable days are not historically known.
6. Reject insufficient or corrupted data with a typed “not enough reliable history” outcome. Do not fabricate forecasts.
7. Add deterministic fixture tests for outlet isolation, local day boundaries, completed/processing/void/refund handling, zero-sales days, legacy timestamps and menu identity.

**Acceptance:** same source snapshot yields the same normalized dataset and target labels; query is bounded and read-only.

## Phase 3 — Candidate models, chronological evaluation and global selection

1. Implement three separately testable model adapters: Decision Tree Regressor, Random Forest Regressor, XGBoost Regressor.
2. Version/pin libraries, seeds, parameters and feature schema. Define bounded CPU, memory, wall-time and row limits.
3. Build leakage-safe lag/rolling/calendar features. Every validation/test feature must use only observations available before its forecast date. Add explicit leakage regression tests.
4. Use aligned chronological rolling-origin folds for evaluation and a latest seven-day holdout not used to select/tune. Never random-shuffle dates.
5. Score each candidate with aggregate WAPE across eligible menu/day series as primary; report MAE and RMSE secondary, per-menu error, support and coverage. Define zero-denominator handling and deterministic tie-break.
6. Compare with seasonal-naive baseline. If a candidate does not meet the minimum improvement/data-quality threshold, mark “no reliable winner,” and do not create an accepted model automatically.
7. Clamp negative outputs to zero and round to nonnegative integer units using documented rule; surface extreme values for review.
8. Persist evaluation summary and private versioned artifact only for successful bounded runs. Check artifact checksum on load.

**Acceptance:** golden tests reproduce known metrics and winner, baseline/no-winner behavior is tested, no target leakage, and training time/resource usage is measured on representative fixtures/history before sizing.

## Phase 4 — Worker process and queue boundary

1. Add a separate worker entrypoint/container/process with its own dependency lock, read-only source access and prediction-storage write access only.
2. Add queue/lease/heartbeat, per-outlet deduplication, global concurrency cap, timeout, cancellation if reliable, bounded retry and dead-letter/error state.
3. Ensure crash/restart can recover expired leases safely; prevent duplicate accepted artifacts and stale job completion from replacing newer output.
4. Add structured run-ID logs, safe error summaries, metrics for queue depth/runtime/failure/timeout and alerts. Never log tokens, connection strings, full workbook or private prediction data.
5. Test worker timeout/OOM/restart, unavailable DB/queue/storage and malformed artifact while confirming no calls/locks/writes on cashier paths.

**Acceptance:** worker is operationally independent; a killed/failed worker leaves existing API and BI actual endpoints available.

## Phase 5 — Additive NestJS control/read APIs

1. Add a focused `forecast`/`BI forecast` module, isolated from Orders and Inventory service internals.
2. Provide bounded endpoints to start a run, inspect run status/evaluation, read the accepted seven-day forecast and explicitly accept a candidate. Any names should follow API conventions and be documented.
3. Require authenticated Owner/Owner Mode for training and model acceptance; use `request.identity.outletId` exclusively. Use Owner policy for reading business-sensitive forecasts unless product decision explicitly permits Barista read-only access.
4. API enqueues work and returns promptly; it must not import model packages or perform training in request handlers.
5. Add rate limits, idempotency, one active run/outlet and stable error semantics. Avoid returning internal paths, stack traces, DB details or artifact contents.
6. API accepts worker updates only through an authenticated internal boundary with run/outlet ownership validation; clients cannot set arbitrary completion results/artifact paths.
7. Add tests for auth, Owner Mode, cross-outlet isolation, concurrency, job state transitions and empty/stale/failed accepted-model behavior.

**Acceptance:** tests prove `POST start` returns without invoking training inline and POS contracts remain unchanged.

## Phase 6 — Recipe-to-ingredient projection

1. Use the selected forecast quantities and linked base recipe lines. Preserve inventory item IDs/codes/base units and recipe data version/as-of context.
2. Exclude unsupported modifier-specific ingredient additions; mark affected menu estimates incomplete. Do not infer historical modifier demand from aggregate base-menu sales.
3. Aggregate usage by menu/day and ingredient/day/week; ensure unit consistency and reject incompatible units instead of summing them.
4. Read current inventory `onHand` at an explicit snapshot time. Calculate basic purchase estimate `max(0, 7-day forecast usage - onHand)` for each item and unit.
5. Clearly label this as a simple estimate, not actual available-to-promise or PO quantity. Do not subtract/assume future receipts; do not adjust onHand or write stock movements.
6. Warn on missing recipe, archived/changed recipe, zero/inactive menu, stock lot/package expiry, opened-package shelf life, missing stock and possible stockouts.
7. Test exact computations, rounding, units, missing recipes, multiple menus sharing ingredient, and absence of inventory writes.

**Acceptance:** all displayed ingredient totals reconcile to forecast × recipe fixture; no stock-mutating repository is called.

## Phase 7 — Flutter BI experience

1. Add an Owner-only expandable forecast/planning section to existing Reports → Analisis BI; do not add a new bottom-navigation destination.
2. Add start/retrain action, state/progress polling, evaluation chart for all three algorithms, primary/secondary metrics, per-menu coverage and baseline/no-winner state.
3. Require explicit Owner acceptance of a successful candidate before it drives the seven-day forecast. Keep prior accepted forecast visible while another run is queued/running/failed.
4. Show daily menu unit forecasts and separate actual vs prediction visuals; provide data cutoff, timezone, model name/version and validation range.
5. Show ingredient forecast, current-stock snapshot, simple purchase estimate and caveats for missing recipes/modifiers/expiry/stockout data.
6. Add distinct loading, offline/stale, unavailable, insufficient-data and worker-failed states. Existing KPI/charts/CSV continue rendering and remain usable while the forecast API is unavailable.
7. Ensure small-screen accessible layouts, labels/legends, screen-reader semantics and reasonable chart/table behavior.
8. Add widget/provider/client tests for all states, Owner visibility, candidate acceptance, polling stop/dispose, API failure isolation and preservation of existing BI behavior.

**Acceptance:** forecast failure is isolated in UI; existing BI regression/widget suite remains unchanged in meaning and passes.

## Phase 8 — Local verification and performance validation (only after separate authorization)

When implementation is authorized, run checks narrowly in a local/dev/test environment:

- Unit tests for label generation, feature leakage, each model, chronological splits, metric aggregation, model selection and ingredient calculations.
- API tests for Owner Mode/tenant scoping/queue idempotency and no inline training.
- Worker integration tests with synthetic data/read-only DB role and failure injection.
- Flutter analyze/widget tests for current BI and forecast states.
- Disposable PostgreSQL migration/integration tests only; never production DB for tests.
- Profile training runtime, peak memory, DB query duration/rows, queue response latency and worker concurrency using representative synthetic/anonymized history. Report measurements; make no performance claim without results.
- Verify baseline API/order/fulfillment/inventory test suites still pass. A clean build is necessary but not sufficient; interact with tested dashboard and worker flow in local dev/test to demonstrate the user path.

No build, dependency installation, migration, deployment or VPS command is included in the current documentation task.

## Phase 9 — Staged release and rollback (operator approval required)

1. Review data-retention/security/service costs, restore strategy and backups for prediction artifacts/metadata.
2. Deploy prediction storage/worker and additive API contracts first behind a disabled feature flag; ensure worker queue and read-only DB identity are verified.
3. Run internal-only backtest and load/resource tests; do not allow candidate to affect stock/checkout.
4. Enable forecast read UI for one pilot outlet/Owner. Keep existing POS release/artifact rollback available.
5. Monitor worker/resource/API behavior and forecast data quality. Disable feature flag or stop worker without stopping POS if failures occur.
6. Expand only after owner/operator review; do not automatically create purchase orders or inventory events.

Production migration and release steps must be a separate reviewed plan with explicit operator approval. The current user request forbids building at this stage.

## Dependencies and open decisions before coding

- Worker/queue deployment approach and existing operational support.
- Prediction artifact storage and retention/privacy policy.
- Whether result metadata is stored in new PostgreSQL prediction tables or a separate persistence system.
- Minimum history, minimum model improvement, maximum training rows/time/memory and fallback baseline.
- Whether Owners may export prediction data; export data minimization and formula-injection handling.
- Feature flag/pilot rollout mechanics.
- Whether business-day/calendar closure and stockout annotations will be added later to improve demand interpretation.
