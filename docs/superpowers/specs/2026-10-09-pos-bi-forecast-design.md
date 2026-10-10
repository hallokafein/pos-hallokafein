# BI Menu Forecast and Ingredient Planning Design

**Status:** Draft for user review; not approved for implementation  
**Date:** 9 October 2026  
**Scope:** Existing Flutter Owner Reports → Analisis BI; isolated training worker and forecast artifacts.

## Decision summary

Add an optional forecasting section to the existing BI screen. An Owner explicitly starts a training run; three global candidate regressors—Decision Tree Regressor, Random Forest Regressor, and XGBoost Regressor—are evaluated with time-ordered historical validation. Select one model globally using the lowest aggregate validation error across eligible menu series, then use it to forecast units per menu per local outlet day for the next seven days. Convert forecast quantities to recipe ingredient requirements and subtract current loose on-hand stock to show a simple purchase estimate.

Training runs in a separate worker process/service, never synchronously in the POS API request path and never in the dashboard browser. The existing POS API and order/inventory records remain the source of truth. Forecast runs/results are additive prediction-domain data; they do not mutate orders, inventory, stock movements, recipes, or checkout totals. Forecasting is advisory and never automatically places purchases or changes stock.

## Existing context

- The project is a Flutter mobile POS with an existing Owner Reports → Analisis BI tab, date filters, sales metrics/charts, top products and CSV reporting; do not create a duplicate dashboard or new primary navigation destination.
- NestJS/PostgreSQL is the authoritative backend. Order data is outlet-scoped and includes order lines, recipes, stock and financial events. A server-received timestamp is available for newer orders; historic rows can lack it.
- Orders begin in `PROCESSING`; fulfillment to `COMPLETED` consumes recipe stock. `VOID` and `REFUND` are separate recorded events. Refund is not evidence that goods were returned and does not automatically restore stock.
- Recipe-linked menu items have ingredient quantities and inventory units. Current inventory has `onHand`, package lots, opened packages and expiration data, but this design's initial purchase estimate uses only current aggregate `onHand`; it does not claim lot/expiry/FEFO availability.
- Historical closed days, menu availability, stockouts, lost demand, special hours and holiday/event annotations are incomplete. These gaps must be visible; no inferred availability labels are fabricated.
- The existing BI roadmap explicitly deferred forecasting/ML. This design adds it as a separate later capability without changing the existing KPI contract.

## Goals

1. Train and compare the three requested models from completed POS order history.
2. Show a clear model-comparison graph and validation metrics before adopting the selected global model.
3. Produce an interpretable seven-day daily unit forecast for each eligible menu item.
4. Convert menu forecasts to ingredient usage using linked recipe lines and calculate a basic purchase estimate after subtracting current stock.
5. Keep model computation and its resource failures isolated from cashier traffic and existing BI charts.
6. Make training reproducible enough to inspect: dataset range, outlet, validation window, model/version, metrics and job timestamps.
7. Keep all reads/writes outlet-scoped, Owner-authorized and auditable.

## Non-goals

- Replacing or changing POS checkout, order totals, pricing, taxes, discounts, refunds, fulfillment or stock workflows.
- Automatic purchase orders, supplier communication, stock reservation, inventory adjustments, expiry-aware allocation or guarantee of sufficient usable stock.
- Cross-outlet training, company-wide pooled models, customer-level predictions or sensitive customer profiling.
- Deep neural networks, online learning on every transaction, automatic nightly retraining or automatic model promotion in the initial scope.
- Treating forecast as a commitment, guaranteed sale, payment forecast or causally proven business recommendation.
- Rewriting historic categories/costs or claiming historical product availability when those values were not recorded.

## User flow and dashboard

Keep existing BI navigation and metrics. Add an expandable `Prediksi & Persiapan Bahan` section for an Owner:

1. **Data readiness:** number of completed days, menu-series coverage, last available sale day, missing recipe count, last successful run, and warning for unavailable opening/stockout history.
2. **Train/evaluate action:** Owner starts a run. Show `queued`, `running`, `succeeded`, `failed`, or `cancelled`, progress stage, requested time and error-safe failure reason. Double submissions are prevented/idempotent.
3. **Comparison chart:** actual vs predicted values in a held-out historical period for each candidate model, using shared date axes; provide MAE/WAPE (and optionally RMSE) summary and sample/coverage counts. Metric definitions and caveats are accessible.
4. **Global winner:** explicitly state one winning model, model version, validation range and score; Owner may accept/promote that winner for forecast generation. Do not silently replace an already accepted model after a retrain.
5. **Seven-day forecast:** daily predicted units per menu, with recent actuals and an uncertainty/range indicator only if calibrated. If no calibrated interval exists, show point forecast only and say so.
6. **Ingredient planning:** aggregate predicted recipe consumption by inventory item and unit over the seven days; show current `onHand`, estimated usage, projected balance, and basic suggested purchase quantity `max(0, estimated usage - onHand)`.
7. **Data-quality warnings:** insufficient history, new/discontinued menu, incomplete recipes, missing order timestamps, negative/outlier values, incomplete stock snapshot, stale latest training, or score not better than a simple baseline.
8. **Export:** optionally export forecast/ingredient plan CSV with forecast date, outlet timezone, run/model ID, unit, data cutoff and caveats. This is separate from the existing backup workbook and BI actuals CSV.

Mobile UX must preserve existing BI sections, use a separate scrollable section, and show empty/loading/error/stale states without blocking checkout or hiding existing reports.

## Data and label contract

### Training target

- Grain: one `(outlet, menu item code, outlet-local calendar date)` row, target = count of units on `COMPLETED` orders whose event date is that date.
- Orders still in `PROCESSING` are excluded because fulfillment is not confirmed. `VOID` orders are excluded. Refund financial events do not decrement units because they do not establish physical product return; quantity refund allocations are retained as a caveat/possible later policy, not silently interpreted as returned goods.
- Days with no completed sales are set to zero as an initial convention. Because closed days and stockouts are not reliably recorded, label this assumption prominently and treat low-sales predictions cautiously.
- Use server-accepted/synced order rows only. Device-local pending/failed orders are excluded. Use device event `createdAt` converted to outlet IANA timezone for historical daily grouping when valid; rows with implausible clock skew or unavailable required timestamps are excluded or placed in a visibly counted data-quality bucket. `serverReceivedAt` is provenance/sync-latency context, not a substitute for sale-event time.
- Menu code/item identity and line snapshots are used; deleted/renamed menu items are not retroactively relabeled from current catalog. Preserve stable series identity and report legacy/missing mappings.
- The first training run requires a configurable minimum history (recommended initial default: 56 distinct calendar days with at least 28 observed completed-sale days for an evaluated menu; confirm in implementation). If too little history exists, show `insufficient data`, not fabricated model output. Minimum can be a worker config rather than schema.

### Features

Start with deterministic, non-leaky date features and lag/rolling features from prior completed sales: day of week, day-of-year/seasonal markers where supported, lag 1/7/14/28, rolling 7/28-day averages, and explicitly known calendar covariates only. Every feature for validation/test dates must be computed from data available before that date. Do not use current inventory, future stock movements, target-day outcomes, or post-cutoff data as model inputs in the baseline comparison.

No external weather/holiday service in initial scope. If public holiday features are later added, document source, timezone and historical availability separately.

## Model comparison and selection

- Candidate algorithms are precisely **Decision Tree Regressor**, **Random Forest Regressor**, and **XGBoost Regressor**. Do not substitute a classifier or refer to these as unspecified “Decision Tree/Random Forest”.
- Candidate implementations and versions are pinned by the isolated worker's dependency lockfile. Training config (depth, estimators, regularization, seed, feature set) is versioned and recorded.
- Use a chronological holdout/backtest, never random row splitting. Minimum protocol: reserve the latest 7 days as final holdout and use one or more rolling-origin folds on earlier days for model selection/tuning. Do not train on holdout labels. Keep all menu series' time split aligned to prevent future leakage.
- Compute metrics per menu and an aggregate global score over eligible menus. Primary selection metric: WAPE over all eligible menu/day targets, with defined zero-denominator behavior; report MAE and RMSE as secondary metrics. Also compare against a simple seasonal-naive baseline (e.g. same weekday last week). If no candidate beats the baseline by a configured minimum threshold, mark `no reliable winner`; do not promote one merely because it ranks first.
- Pick one global algorithm by aggregate score for this version, as requested. Model is trained across eligible menu series with menu identity encoded categorically or by stable series features; unsupported/low-history series get no model forecast and are labelled individually.
- Clamp negative count predictions to zero and round to the nearest integer with a documented rule. Report this post-processing. Extremely large/unreasonable forecasts are flagged, not silently accepted as procurement quantities.
- Model performance charts show actual/predicted values only for held-out dates and clearly distinguish validation from seven-day future forecast. Do not call validation fit “accuracy” without naming metric and period.
- A retraining run creates a candidate model artifact. Dashboard shows evaluation first; only explicit Owner acceptance marks it active. Previous active model remains available if a new run fails or scores worse. Rollback to prior accepted artifact is possible without touching POS data.

## Ingredient calculation

For each forecast menu and day:

`forecast ingredient usage = predicted menu units × linked recipe-line quantity per unit`

Aggregate by inventory item across predicted menus for each day and seven-day total. Preserve inventory base units (GRAM, MILLILITER, EACH); incompatible or missing recipe mapping is a warning and is not combined. Modifier-specific recipe quantities cannot be predicted without modifier-specific demand labels initially; use only base recipe lines and clearly exclude modifier-linked recipe additions until modifier forecast data is supported.

Basic purchase estimate:

`estimated purchase quantity = max(0, 7-day forecast ingredient usage - current inventoryItem.onHand)`

This uses an as-of-read stock snapshot and does not reserve stock. It excludes scheduled receipts, supplier lead time/MOQ, waste, safety stock, expiry/FEFO lot usability, opened-package shelf-life constraints and stock changes after the snapshot. UI must call it `estimasi belanja sederhana`, include snapshot time and say it is not a purchase order. Never write this value into on-hand or create a stock movement.

## Architecture and contracts

### Components

1. **Flutter BI UI:** starts training, polls job status, views model comparison/forecast/ingredient plan and accepts a candidate model. Never computes training in widget/UI isolates in the initial design.
2. **NestJS API (existing POS):** authenticated, outlet-scoped control-plane routes for training job creation/status, current forecast read, and optional promotion/acceptance. API validates Owner Mode, authorizes outlet, applies request-size/rate limits, persists small job/result metadata, and enqueues work. It never runs ML training inline and never blocks checkout paths.
3. **Prediction worker (separate process/service):** obtains a narrowly scoped job, loads bounded outlet data through a read-only query interface/service credential, validates dataset bounds, trains/evaluates candidates, writes versioned model artifact and outputs, reports status. It has no write access to POS orders, inventory, recipes or payments.
4. **Prediction storage:** isolated namespace/tables or artifact storage for job metadata, model evaluation, accepted model pointer and 7-day forecasts. POS transactional tables remain unchanged. Store only what is needed; enforce outlet isolation and retention. Do not store access tokens/secrets in artifacts.
5. **Boundary rule:** checkout services do not import prediction libraries, worker packages or prediction database models. Existing API response contracts for orders/stock are unchanged.

### Control-plane API (conceptual; names may change during detailed implementation)

- `POST /api/v1/bi/forecast-training-runs`: Owner starts a run for own outlet; accepts bounded `historyDays`/optional options only, never arbitrary SQL/model code.
- `GET /api/v1/bi/forecast-training-runs/:id`: Owner reads progress/result status for an outlet-scoped job.
- `GET /api/v1/bi/forecasts?days=7`: reads current accepted forecast and ingredient plan, with `asOf`, model/run ID and warnings.
- `POST /api/v1/bi/forecast-training-runs/:id/accept`: Owner explicitly accepts a validated candidate model; previous model remains active until this succeeds.
- Avoid a generic “delete training” endpoint in first release. Limit concurrent queued/running jobs per outlet and use idempotency/request key. Cancellation may be added if worker cancellation is reliable.

All routes require authenticated Owner role/Owner Mode and use outletId exclusively from server session. Worker identity is distinct from user credentials and can read only minimum required tables/columns. Job, model and result queries are always scoped to session outlet. Client cannot choose another outlet or supply a result/model artifact path.

## Failure containment, security and operations

- Training is explicitly launched by Owner initially; no scheduled retraining in v1.
- Worker has CPU/memory/time limits, bounded data range/row count, one job concurrency per outlet and global cap. DB reads use read-only role and bounded/paginated queries; a long snapshot must not hold locks on live checkout tables.
- Jobs use leases/heartbeats and retries only for safe transient read/write phases; model training has deterministic run seed and can be retried as a new attempt. Repeated failure is visible and leaves prior accepted model intact.
- API returns promptly after enqueue; training failure/status is never converted to empty forecast or `200` that implies success.
- Worker/network/model artifact failure only disables forecast panels and leaves existing BI/checkout routes functional. Separate health/readiness, logs with run IDs (no customer secrets), alerting and disk/artifact retention are required before production use.
- Rate-limit Owner training initiation and audit actor, outlet, run time, model versions, dataset cutoffs and acceptance.
- Do not expose customer-identifying data to the worker; only order/event time, menu/product IDs/codes, quantities, fulfillment/void status, outlet timezone, recipe lines, inventory item unit/onHand needed for the task.
- Training artifacts/results are business-sensitive. Encrypt at rest in deployment storage, apply access control/retention and exclude them from public exports/source archives.
- Dashboard never treats ML output as facts; label projected values and caveats.

## Schema/migration policy

- Do not add/alter fields on `Order`, `OrderLine`, `InventoryItem`, `StockMovement`, or other POS transaction/inventory records for the forecast feature.
- If using PostgreSQL for job metadata, add new prediction-only tables through an additive migration (e.g. training runs, evaluation/model versions, forecasts). The migration can be omitted in a first offline prototype; confirm storage approach during detailed implementation.
- Prediction tables include outlet foreign key/scope, status/createdAt/updatedAt, data cutoff, metric JSON, artifact reference/checksum, selected model/version, forecast date/menu series, and warnings; define retention/deletion policy before production.
- Model artifacts should be stored outside the POS schema in private worker/model storage if the deployment has secure object storage; only artifact reference, checksum and metadata may go in a DB table. Do not put binary model blobs in order tables or workbook export.
- Run database migrations manually as a separate operator-approved deployment action; this design does not authorize or run production migrations.

## Data and operational limits

- Forecast describes observed fulfilled demand, not uncensored customer demand. Stockouts, closed hours, menu unavailability and promotions can suppress/surge sales; initial model cannot infer lost demand without complete availability features.
- Daily zero convention can label closed/out-of-stock dates as zero. Show this limitation and provide an explicit future path to capture outlet business hours, menu availability and stockout intervals; do not auto-annotate historical dates.
- One global model is chosen by aggregate score as requested; high-volume menus may dominate WAPE. Show per-menu error and series coverage; consider per-menu winner only in a future explicitly approved version.
- Current `onHand` can include expired/unusable stock or stock allocated elsewhere; initial purchase estimate is a simple subtraction and not warehouse/ERP procurement logic.
- Recipes change over time and historic recipe version may be incomplete. Current recipe is only a planning approximation for future forecast; note recipe timestamp/version in output.
- At least seven calendar days are needed to calculate same-weekday naive forecast; substantially more history is recommended. Do not expose a forecast if validation is not meaningful.
- No performance/accuracy guarantee is made before representative-data backtest. Validate separately by outlet and across menu series.

## Acceptance criteria

1. Existing BI actual-sales KPIs, charts, period filter, CSV export and menu navigation remain unchanged and pass regression tests.
2. Owner can start one run for own outlet; Barista/other outlet cannot enqueue, inspect, accept, or read it.
3. Job creation returns promptly; instrumented tests prove the request path does not invoke model training inline.
4. Each candidate uses chronological splits with no lookahead; fixtures test cutoff boundaries and dataset isolation.
5. Backtest comparison chart and metrics reconcile to deterministic fixtures; baseline/no-winner and insufficient-history states are correct.
6. Global winner selection uses documented aggregate metric and deterministic tie-break; Owner acceptance is explicit; failed/worse run leaves prior accepted forecast available.
7. Seven future local dates are consecutive in configured outlet timezone, with correct UTC boundaries and DST-safe calendar math where applicable.
8. Unit forecasts are nonnegative integers after documented rounding; unreasonable/incomplete outputs are warning or unavailable, never silently purchase-ready.
9. Recipe conversions preserve units, flag missing base recipes, and exclude unsupported modifier additions explicitly.
10. Purchase estimates equal `max(0, forecast usage - stock snapshot)` per item/unit and include stock snapshot time; they never update InventoryItem or create StockMovement rows.
11. Orders/inventory core records and existing API contracts have no field/mutation changes; prediction storage is additive and prediction-only if needed.
12. Simulated worker timeout, OOM, unavailable queue/storage, malformed artifact, and DB timeout fail only forecast features; existing BI route and POS order/fulfillment tests remain green.
13. Tests cover outlet isolation, Owner Mode, worker read-only permissions, request bounds, data minimization, job idempotency/concurrency, retry/lease semantics, artifact checksum, retention and safe error output.
14. Representative history is profiled for runtime and DB query load before production sizing; report metrics from actual measurement, no claims of accuracy/speed without evidence.
15. Local API/worker integration can be run in isolated dev/test configuration; no production build/deploy/migration is implied by this design.

## Out of scope / release gates

- Production task queues, object storage, worker deployment provider, retention period and alert thresholds are open operational choices and must be confirmed during detailed implementation design. No third-party service is selected here.
- User explicitly requested no build at the current stage. Any later implementation must ask before running build/deploy/migrations, and production operations remain separately authorized.
- Before public release: review data-protection/retention, load test with realistic sales history, test failure isolation, verify backup/restore of prediction metadata/artifacts, and deploy worker/API/mobile in separately reversible stages.
