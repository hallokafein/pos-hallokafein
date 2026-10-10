# POS Business Intelligence Dashboard Design

**Status:** Approved design; pending written-spec review before implementation planning  
**Date:** 8 October 2026  
**Sequence:** Phase 3, after Discount Management and Refund/Void

## Context and existing implementation

Flutter already has an Owner `Analisis BI` tab in the Reports screen. It includes a period selector (all/today/last 7 days/last 30 days/custom), total sales, transaction count, average transaction, a daily sales chart, top items by quantity, and CSV export. The Sales tab includes CASH/QRIS recorded-method summaries and a transaction list. The mobile app also has inventory stock and stock-history reports. Orders are fetched from the authenticated outlet API and merged with pending local orders; current reports are therefore a mixture of server-synced and device-local rows. Existing timestamps are rendered in device local time, and client-reported event time is currently the order timestamp.

This design extends existing screens rather than adding a new primary dashboard destination or duplicating reporting systems. Existing metrics and navigation are retained; new metrics are labeled by data scope and completeness.

## Goals

- Provide requested Tier 1 and feasible Tier 2 metrics for an Owner in the existing mobile Reports → Analisis BI experience.
- Reuse the existing period filter and filtered raw order data; maintain Owner outlet scope.
- Add explicit timestamp provenance: device event time, server acceptance time, and outlet-local grouping.
- Consume discount snapshots from Phase 1 and void/refund events from Phase 2 before claiming promotion performance or net revenue.
- Use order-time category and cost/HPP snapshots so current catalog/recipe edits do not rewrite historical analysis.
- Keep raw transaction/order-line CSV export auditable, with clear column definitions and scope/limitations.
- Surface data quality and incompleteness rather than presenting invented certainty.

## Non-goals

- Separate web dashboard or cross-outlet/group/company analytics.
- Forecasting/ML, lost-demand inference, arbitrary drill-down SQL, customer analytics or payment-settlement verification.
- Aggregating across outlets or exposing one outlet's data to another.
- Replacing the existing Owner workbook backup/export; BI CSV remains a purpose-built report export.

## Navigation and dashboard layout

Keep existing primary navigation and Reports tabs. The `Analisis BI` view gains responsive, vertically scrollable sections:

1. Period selector and context (outlet timezone; selected event-time basis; synced/pending/failed counts).
2. Tier 1 KPI cards: Total Revenue (gross, refunds, net, void value/count), Total Transactions, AOV, Sales Growth.
3. Sales Trend over selected period (daily/weekly granularity chosen by range) and Sales by Hour in outlet-local time.
4. Top Products by quantity and net sales; Sales by Category from order-time category snapshot.
5. Payment Method breakdown, labeled “Tunai” and “QRIS dicatat manual — tidak diverifikasi”.
6. Tier 2 expandable/secondary section: Sales by Day of Week, product profitability/margin with completeness indicators, discount/promotion performance, and Inventory vs Sales with caveats.
7. Existing raw CSV export, extended with event/server times, order financial events, discount snapshot, category and cost snapshot fields when available.

Mobile layout uses one/two-column KPI cards based on width and readable charts; data tables should horizontally scroll or wrap without losing key labels. Empty, loading, offline and partial-data states must be distinct.

## Metric contract

All grouping and selected-period date boundaries use the outlet's configured IANA timezone (currently default `Asia/Jakarta`), not the phone's arbitrary timezone. Keep raw instants in UTC and include outlet timezone name in export. A dashboard should label when it falls back to device time/local cache and must not combine sources without disclosure.

### Tier 1 — wajib

| Metric | Definition |
|---|---|
| Total Revenue | Show gross sales, recorded refunds, net revenue, and voided value separately. Gross is original order total for non-voided orders; net = gross − recorded refunds. A void is excluded from revenue and valid transaction count. If refund events are unavailable before Phase 2, net metric is not available; do not substitute gross silently. |
| Total Transactions | Count distinct valid non-voided accepted orders in selected event-time window. Include processing/completed non-void orders; disclose that fulfillment status is not payment confirmation. |
| AOV | Net revenue / count of valid non-voided orders. Fully refunded orders remain in that denominator; optionally show a separately named net-positive-order count, never change denominator implicitly. Display unavailable if denominator is zero. |
| Sales Growth | Percentage change in net revenue against immediately preceding equal-length period, using matching local calendar boundaries. If prior net is zero, show “baseline zero / not comparable”, not infinity or arbitrary 100%. |
| Sales Trend | Time series of gross, refund and net values over selected period (at least net, with details available); daily for periods up to 90 days, weekly for longer ranges. Keep bins in outlet timezone. |
| Top Products | Rank by quantity and allow sort/view by net sales; use order-line name/product code snapshots, not current menu name. Voided orders excluded; refunds shown as deductions/returned quantity when line allocations exist. |
| Sales by Category | Aggregate order-line category snapshot at sale time. For historical lines without category snapshot, show “Uncategorized / legacy”; do not join current catalog category as if historical truth. |
| Sales by Hour | Group by outlet-local event-time hour (0–23); include order count and revenue. Show data scope and note client clock skew; optionally compare received-time separately once timestamp foundation exists. |
| Payment Method | Breakdown by order's recorded method, amount and count. QRIS is clearly labeled “dicatat manual” and is not represented as verified payment. Recorded refund method is not proof of money movement. |

### Tier 2 — sangat berguna

| Metric | Definition / data prerequisite |
|---|---|
| Sales by Day of Week | Group by outlet-local event-time weekday; note selected range and incomplete weekday coverage. |
| Product profitability/margin | Revenue less HPP from per-order-line cost snapshot, with explicit gross-margin formula and inclusion of discounts/refunds. Show coverage percentage and exclude/label lines lacking cost snapshots; never estimate old cost from current recipes. |
| Refund/void | Counts and values by event type, event time, reason and actor-safe label. Recorded refund is not verified disbursement. Depends on Phase 2. |
| Discount/promotion performance | Orders using each immutable preset snapshot, discount amount, net sales after discount/refund, and comparison baseline. No causal claim that a preset caused lift without experiment design. Depends on Phase 1 and Phase 2. |
| Inventory vs Sales | Compare inventory movement/value and recipe-cost consumption to sales over a matching period. Clearly distinguish recorded sale-consumption movements from theoretical usage and physical count; disclose that stockouts, opening hours, menu availability and waste can bias demand interpretation. |

## Data foundations and dependencies

### Phase 1 — managed discounts

Consume outlet-scoped preset ID/name/type/value and order snapshot, server-calculated discount and tax. Only one preset per order; online validation; discount applies to pre-tax subtotal and tax calculated afterward. Legacy orders have no managed-preset attribution. This phase makes discount performance possible but does not create dashboard analysis yet.

### Phase 2 — refunds and voids

Consume append-only financial events. Void only before fulfillment completion, no refund; completed orders use full/partial refunds. Cumulative refunds are capped at remaining order value, reasons and actor/time are recorded, money return remains manual/external, and no stock is automatically restored. BI derives gross, refund and net from these events and excludes voided orders from valid transaction counts.

### Order snapshots and timestamps

Before enabling historical category/profitability metrics for new orders, persist category and cost/HPP snapshot at each order line based on authoritative menu/recipe at order acceptance, including modifier-selected recipe where relevant. Cost should be an integer IDR value (define rounding from Decimal ingredient cost × recipe quantity); store cost basis and snapshot version. Existing order lines without these snapshots remain incomplete; do not backfill from current catalog/recipe.

Persist `serverReceivedAt` for first API acceptance, nullable for historical rows, as in `2026-10-08-bi-timestamp-foundation-design.md`. `createdAt` remains device-reported event time. Charts use event time in outlet timezone by default; sync latency is a data-quality metric from serverReceivedAt − createdAt, not added to sales time. Flag negative/implausibly large delays instead of rewriting timestamps.

### Inventory signals

Use existing stock movements and order-line recipe snapshots. Report quantities/value with unit and kind. Inventory movement is not equivalent to sold-product revenue or actual consumption if recipes changed, a line lacks a recipe snapshot, waste occurred, or physical count differs. Cross-reference outlet-scoped events only. No unavailability/open-hours correction is available, so label this as operational comparison rather than demand forecast.

## Data access and performance

Initially compute view models from paginated server orders/events for the authenticated outlet and the already fetched inventory movements, with explicit date range bounds and stable cursors. Avoid fetching all history on every screen render. If representative history or profiling shows API pagination/device aggregation is insufficient, add an outlet-scoped read-only report endpoint with allowlisted metrics and bounded date ranges; do not introduce a warehouse prematurely. Any server aggregation must use parameterized, outlet-scoped queries, documented definitions and tests against raw-source reconciliation.

The UI should not block checkout. Reports need clear loading, stale/offline and partial-data indicators. Avoid treating local pending or failed transactions as accepted server revenue; optionally show them in a separate “belum tersinkron” count/value panel. Server-synced and local-only totals must not be blended without a visible label.

## Export and documentation

Extend the existing CSV with stable header-based columns: outlet ID/name/timezone context; order ID; event and server-received UTC timestamps; local event date/hour/weekday; line ID/product code/name/category snapshot; quantity/unit price/line gross; allocated discount; tax allocation if available; net line value; payment method recorded; fulfillment and sync status; void/refund event identifiers/types/values/reason/time; discount preset snapshot; HPP/cost and margin when available. Keep formula-injection escaping. Null/unavailable historical values stay blank and are described in a metadata/readme sheet or export UI.

Update the BI roadmap/spec and user-facing data definitions when implementation changes the contract. Document KPI formula, included/excluded states, timezone, legacy-data coverage, offline/sync handling, QRIS caveat, no-refund limitations before Phase 2, and manual refund caveat after it.

## Error and empty states

- API unavailable: retain cached/synced records only with an explicit stale/offline label; do not call local pending values revenue.
- Missing refund events before Phase 2: show net/refund metrics unavailable, not gross mislabeled net.
- Missing category/HPP snapshot: use legacy/uncategorized bucket and coverage warning.
- Empty period: show zero count/revenue and no growth comparison where prior period is zero/missing.
- Invalid timezone configuration: surface safe fallback and warning; never silently use a different timezone as outlet truth.
- Inconsistent order/event totals: surface data quality warning and allow raw export/reconciliation; do not silently clamp.

## Acceptance criteria and tests

1. Existing analysis cards/chart/top-products/filter and CSV continue to work; regression tests cover current labels and behavior.
2. Each Tier 1 metric matches deterministic fixtures, including periods that cross month/year boundaries and outlet timezone offsets.
3. Sales Growth uses equal-length comparable local periods and handles zero baseline explicitly.
4. Refund/void treatment and AOV denominator follow definitions; refunded amount cannot exceed order value.
5. Sales by Hour and Day of Week use outlet timezone, including UTC-day boundary fixtures.
6. Category and profitability use order-time snapshots; legacy missing values remain visibly incomplete and never use current catalog/recipe as a false historical truth.
7. Discount performance uses preset/order snapshots, not mutable preset rows.
8. Payment breakdown clearly distinguishes recorded QRIS from verified payment (which is not available).
9. Pending/failed/offline orders are excluded from accepted server revenue or clearly isolated; outlet isolation is maintained.
10. CSV contains documented stable headers, values match displayed period/filters, UTC raw timestamps and local derived fields coexist, and spreadsheet formula-injection escaping remains tested.
11. Representative-data tests/profile show reports obey page/date bounds; if moving aggregation server-side, reconcile API results with raw fixture totals and test query scope/performance.
12. Run Flutter analyzer/widget tests, API tests/build, schema/migration tests and PostgreSQL integration where available; state any blocked checks.

## Self-review

- Existing BI capability is explicitly identified and reused rather than duplicated.
- All requested Tier 1/2 metrics have definitions, dependencies and limitations.
- Refund and promotion analysis depend on prior persisted events/snapshots; no unsupported metrics are presented as live.
- Offline, local/server data provenance, outlet timezone and client clock skew are addressed.
- The design covers mobile presentation and BI data contract while avoiding a premature web dashboard/warehouse.
