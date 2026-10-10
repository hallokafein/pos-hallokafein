# Implementation Plan: Owner and Barista Sales Report

**Status:** Draft plan for review; no implementation has started.  
**Design:** [Owner and Barista Sales Report Design](../specs/2026-10-09-owner-barista-sales-report-design.md).  
**Scope:** Existing Flutter Reports → Penjualan / Analisis BI experience, an outlet-scoped sales-report API, interactive role-appropriate charts, and tests.  
**Explicit exclusions:** No production deployment, no production database migration, no forecasting, no payment settlement integration, no new primary navigation destination, and no checkout/order mutation.

## Safety and data invariants

- The API derives outlet scope from `request.identity.outletId`; clients cannot request another outlet.
- Server aggregation is read-only. It does not update orders, order lines, financial events, inventory, recipes, or stock movements.
- The Barista report contract contains only the approved payment totals/counts, transaction count, and non-monetary operational aggregates. It must not serialize Owner revenue analysis, per-category/product money, AOV, growth, margin, inventory value, or Owner exports.
- Owner financial analytics require active Owner role/Owner Mode via the existing `AuthGuard` and `OwnerGuard` pattern. Role is derived only from the authenticated request.
- The transaction/payment rows already needed by POS history are not broadened as part of this feature; add a dedicated aggregate response and do not send more detail than a report view needs.
- Accepted server orders are the source of recognized totals. Pending/local/failed orders are shown separately and never mixed into server revenue.
- Void orders are excluded from valid revenue and transaction counts. Refunds are reported as recorded events, not proof of money returned. QRIS remains explicitly “dicatat manual — belum terverifikasi”.
- Historical product/category/cost comes only from order-line snapshots. Missing snapshots stay missing/legacy; do not backfill from current menu/recipe data.
- Inventory comparisons are read-only operational indicators. Recipe-theoretical use, stock movement, waste and adjustments remain distinguishable; never call this an audited physical stock count.
- Reports and chart loading do not block checkout or order sync.

## Phase 0 — Baseline, repository contracts, and known blocker

1. Confirm the approved design and this implementation scope before coding.
2. Inspect exact order list pagination, order-line financial-event refund allocations, stock-movement relation shapes, outlet timezone persistence, and existing `InventoryModule`/`OrdersModule` conventions before freezing the response DTO.
3. Capture baseline focused API test/build and mobile analyzer/widget test results for the report surfaces.
4. Diagnose the known Flutter test compilation blocker before report widget tests: `main.dart` references undefined `posConnectivityProvider` and `PosController.checkConnection`. Fix the underlying project compile inconsistency only if needed to compile the target report tests; do not suppress the errors or weaken assertions. Keep unrelated repairs out of scope if they can be resolved independently.

**Gate:** report source fields and role identity are confirmed; existing failure output is recorded rather than mistaken for regressions.

## Phase 1 — Typed, outlet-scoped reporting API

1. Add a focused read-only reporting service/controller module following current NestJS module and guard conventions; avoid putting report aggregation in checkout/order mutation methods.
2. Add a bounded query DTO for optional `from`/`to` calendar dates. Validate paired bounds, strict dates, ordering and a defensible maximum range after inspecting expected history volume. Use the authenticated outlet timezone and session outlet only.
3. Add a route such as `GET /api/v1/reports/sales` (final path should follow existing API naming). Use one report query per request and return period/timezone/data-quality metadata alongside series and summaries.
4. Define explicit response subcontracts:
   - Shared/Barista summary: accepted non-void transaction count plus overall/cash/QRIS count and amount, QRIS caveat, non-monetary top product/category quantities, hourly/weekday operational counts, and pending-sync count/status separately if sourced locally.
   - Owner-only extension: gross/refund/net/void values, AOV, equal-length period growth with zero-baseline state, revenue series/breakdowns, product/category money values, payment breakdown, margin/HPP coverage, and inventory-vs-sales details.
5. Ensure serialization is role-scoped before response creation: Barista DTO must not contain owner-only keys or currency-valued product/category/hour/day values. Exercise both direct service mapping and HTTP controller authorization.
6. Query sales by order event time in outlet-local period bounds converted to UTC. Group hour/day using the configured IANA timezone. Preserve raw UTC bounds and timezone in response metadata; report a clear warning if timezone cannot be used safely.
7. Aggregate orders, line snapshots, financial-event allocations and movements with outlet predicates on every query. Avoid fetching unbounded raw history into Flutter. Use stable query bounds/aggregation and select only report-required fields.
8. Add service tests for outlet isolation, void/refund treatment, accepted vs local pending source scope, snapshot/legacy classification, local timezone boundaries, QRIS payment grouping, AOV denominator, prior-period growth, and inventory movement kinds.
9. Add controller tests for authenticated outlet scoping, Owner Mode requirements for the Owner extension, Barista-safe response shape, date validation, and error propagation.

**Acceptance:** API results reconcile to raw deterministic fixtures; an ordinary Barista request cannot retrieve Owner-only fields through alternate query parameters or exports.

## Phase 2 — Mobile API client and report state

1. Add a typed report request/response adapter to `pos_api_client.dart` using the existing Dio auth conventions. Do not pass client-selected outlet identifiers.
2. Add provider/repository state for report data, selected period, loading, stale/offline, partial coverage and error states. Avoid fetching in `build()` on every widget rebuild; cancel/dispose stale requests and prevent an older period response replacing a newer selection.
3. Preserve existing date chips/custom range behavior and apply the same selected bounds to Penjualan/Analisis BI and all new report panels.
4. Keep synced server report data distinct from local unsynced order counts. If Barista’s currently visible payment summary includes local-only orders, label those as pending and keep the accepted totals explicitly server-scoped.
5. Add client/provider tests for request parameters, role-aware handling, loading/error/stale states, period changes and disposal/race handling.

**Acceptance:** period selection produces one consistent report window; API errors never appear as valid zero totals.

## Phase 3 — Role-specific report surfaces and interactive charts

1. Extend existing Reports screens rather than adding navigation. Preserve Penjualan and Owner-only Analisis BI/Data outlet behavior.
2. Barista Penjualan shows transaction count and overall/cash/QRIS amount/count cards, with QRIS caveat; include operational product/category units, peak hour and weekday, plus transaction/unit trend. No per-product/category financial values, AOV, growth, margin, Owner CSV or full financial export.
3. Owner Analisis BI adds/reconciles all 11 requested metrics: Total Revenue, Total Transactions, AOV, Sales Growth, Sales by Category, Sales Trend, Top Products, Sales by Hour, Payment Method, Sales by Day of Week, Product profitability/margin, and Inventory vs Sales (all twelve requested items are included; revenue breakdowns remain gross/refund/net/void).
4. Implement chart series appropriate to each metric: selectable gross/refund/net time series; category split; top products with units/net-sales toggle; hour and weekday patterns; cash/QRIS mix; product margin with coverage; and matched-period sold units/theoretical ingredient use/stock-movement comparison.
5. Reuse the existing interactive date trend pattern where appropriate. Add touch/drag selection, a selected bucket readout/tooltip, visible legends/units, and semantics/keyboard accessibility. Every chart uses the active role-safe series only.
6. Use responsive chart cards suitable for narrow screens and text scaling. Prefer a focused chart widget/helper file if needed to avoid further enlarging the already large `queue_history_screen.dart`.
7. Add explicit empty, partial/legacy snapshot, no-prior-baseline, stale/offline and API-failure presentations. Do not fabricate missing historical values.
8. Add widget tests for Owner vs Barista visibility, payment-total labels/reconciliation, QRIS caveat, all requested Owner panels, selected period, chart tap/drag readout, empty/partial states and narrow phone layout.

**Acceptance:** all Owner sections respond to period and chart selection; Barista sees only the approved summary and non-monetary operational charts; regressions preserve current navigation and report behavior.

## Phase 4 — Owner export boundaries and definitions

1. Keep complete outlet workbook and full financial report export protected by `AuthGuard` + `OwnerGuard`; test controller rejection in locked/non-Owner mode as well as success in active Owner Mode.
2. Keep any Owner BI CSV aligned with the same selected period and metric/snapshot semantics. If new columns are added, keep stable named headers and existing spreadsheet-formula-injection escaping.
3. Do not add financial CSV or workbook actions to Barista UI. Ensure Barista APIs cannot request Owner export content through the new report endpoint.
4. Add small in-app definitions/caveats for gross/net/refund/void, growth baseline, HPP coverage, timezone, pending data and manually recorded QRIS.

**Acceptance:** Owner can export only when authorized; Barista report surfaces and API outputs contain no Owner export payload.

## Phase 5 — Correctness, authorization, and representative performance verification

Run after implementation, on local/test data only:

1. API focused service/controller tests, full API build, and relevant existing orders/data-transfer regression suites.
2. Flutter formatter/analyzer, focused Reports widget tests, and relevant BI/report test files. First resolve the pre-existing `main.dart` compile errors through their cause; never bypass target tests.
3. Reconcile API aggregates against fixture-level raw rows for gross/refund/net/void, payment sums, AOV, equal-period growth, category/product amounts, hourly/weekday totals, margin coverage and inventory comparisons.
4. Verify Owner Mode authorization, Barista response allowlist/absence of fields, cross-outlet isolation, malformed date rejection and QRIS caveat.
5. Profile representative bounded order/movement history: API query duration and rows scanned, response bytes, mobile rendering/chart latency and memory. Record actual measurements; do not claim speedup/performance without results.
6. Confirm report errors/worker-independent reads cannot affect create order, sync, fulfillment or inventory mutation behavior.
7. Re-run checks after any final edit and report unrelated blocked checks distinctly.

Suggested focused commands (adjust to the final files/tests):

```bash
cd apps/api
npm test -- --runTestsByPath src/reports/sales-report.service.spec.ts src/reports/sales-report.controller.spec.ts
npm run build

cd ../mobile
 dart format --output=none --set-exit-if-changed lib/features/pos test
 flutter analyze lib/features/pos test
 flutter test test/widget_test.dart test/inventory_report_tabs_test.dart
```

Run the narrowest relevant checks during iteration; do not run production DB migrations or deploy as part of implementation verification.

## Phase 6 — Final review and handoff

1. Check the final API response allowlist against the role matrix, and the Owner metric calculations against the approved design.
2. Confirm no production deployment, migration, external service, or unrelated files were modified.
3. List changed files, exact passed commands, blockers/limitations, and performance measurements (if performed).
4. Pause for explicit user/operator authorization before any production rollout or migration.

## Decisions fixed by the approved design

- Extend existing reports; no duplicate dashboard/navigation.
- Barista gets total/cash/QRIS totals and count, transaction count, and non-monetary operational product/category/hour/day/trend views.
- Owner gets the full financial metric set, margin and inventory-vs-sales view, and authorized detailed exports.
- QRIS is recorded/manual, refunds are recorded-not-settled, void is excluded, snapshots are historical source of truth, and pending sync is separate.
- Outlet timezone and outlet identity come from server configuration/session, not the client.

## Remaining implementation-time choices

- Final API route/module/file names based on current NestJS conventions.
- Maximum accepted date span/default period based on product history and query-size testing.
- Whether margin/inventory comparisons need server aggregation in a second bounded query or can share an efficient aggregate query; decide by correctness and measurement.
- Chart widget extraction boundary if the report screen becomes unwieldy.
