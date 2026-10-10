# POS Discounts, Refunds, and BI — Delivery Roadmap

**Status:** Approved architecture; pending written-spec review before implementation planning  
**Date:** 8 October 2026

## Purpose

The Owner requested a broader BI analysis feature with required sales metrics and useful secondary analysis, and asked to document the dashboard approach and all related work. Accurate promotion performance and net sales require transaction facts that the current POS does not persist. This roadmap makes those dependencies explicit and stages implementation so the dashboard does not report invented historical values.

The product choice is to put **Diskon** inside the existing Inventory screen as a new tab, not add another primary mobile navigation item. The BI destination remains the existing Owner Reports → **Analisis BI** tab. Owner manages discount presets; Owner and Barista may apply a preset during online checkout. Owner and Barista may record void/refund actions; the process does not move money and does not automatically restore stock.

## Existing capabilities to retain

The Flutter app already has an Owner BI tab with a selected-period filter (all/today/last 7 days/last 30 days/custom), total sales, transaction count, average transaction, daily sales chart, top items by quantity, and CSV export. The Sales report tab provides CASH/QRIS recorded-method summaries and a transaction list. Inventory has stock and stock-history reports. Keep these features and their established navigation; expand the report in place.

Important limitations: server order `createdAt` is currently client-reported; no distinct server-received timestamp exists yet. Current discount is fixed at 0%; tax is 11%. There is no managed promotion catalog, refund/void event, payment settlement ledger, or historical menu-category/HPP snapshot for all lines. QRIS is manually recorded, not verified. Existing data must not be retroactively assigned invented discount/refund/category/cost/time facts.

## Approved sequence

### Phase 1 — Discount management

Read design: [Discount Management](2026-10-08-pos-discount-management-design.md).

- Owner-only **Diskon** tab within Inventory; no extra primary nav item.
- Owner creates/edits/activates/archives outlet-scoped presets: name, percentage or fixed IDR amount, start/end time; no quota, customer targeting, rules/stacking, or hard delete when referenced.
- Owner and Barista may select one eligible preset at checkout. Applying a discount requires live server validation; a discounted order cannot be accepted/synchronized offline. No-discount offline orders continue to work.
- Server calculates discount on pre-tax subtotal, caps it at subtotal, computes tax afterward, validates final totals, and stores immutable preset/discount calculation snapshot on the order. Idempotent retry returns original accepted snapshot.
- Add management/API, checkout UX, migration, tests and docs before measuring promotion performance.

### Phase 2 — Audited void/refund

Read design: [Refund and Void](2026-10-08-pos-refund-void-design.md).

- Never delete or rewrite original order/line snapshots. Add append-only, outlet-scoped financial events with reason, actor, server timestamp, amount, idempotency and optional line allocations.
- Void only while fulfillment is PROCESSING and before refund; COMPLETED orders use full/partial refund. Owner and Barista may record actions.
- Cumulative refund capped at remaining order value; use deterministic line discount/tax allocation. Stock does not reverse automatically; physical stock changes use a separate existing adjustment/waste event.
- Clearly represent refund as recorded/manual, not proof CASH/QRIS money moved. Add exports and tests.

### Phase 3 — Owner BI dashboard

Read design: [BI Dashboard](2026-10-08-pos-bi-dashboard-design.md).

- Extend the existing mobile Owner Reports → Analisis BI tab and existing period filters; do not start a separate web app or warehouse in this phase.
- Implement the KPI/graph contracts below only once their source fields are available. Dashboard distinguishes server-accepted totals from local pending/failed records, uses outlet-local grouping, and displays data-coverage warnings.
- Add category and cost/HPP-at-order snapshots before presenting historical category/profitability as complete. Legacy rows without snapshots remain visibly incomplete.
- Provide documented raw CSV and retain Owner workbook backup/export separately.

## BI metric contract

### Tier 1 — required

1. **Total Revenue:** gross, recorded refund, net, and voided value/count shown separately. Gross is original total for valid non-void orders; net = gross − recorded refunds. Before Phase 2, net is unavailable, not an alias for gross.
2. **Total Transactions:** distinct valid, non-void orders. Both PROCESSING and COMPLETED count as order activity; fulfillment is not proof of payment.
3. **AOV:** net revenue divided by valid non-void order count. Fully refunded orders remain in denominator; a separate net-positive-order count may be shown with its own label.
4. **Sales Growth:** net revenue change versus immediately preceding equal-duration period, using local outlet period boundaries. Zero/missing baseline is not comparable, not infinite or fabricated 100%.
5. **Sales Trend:** gross/refund/net series (net after Phase 2); daily for ranges up to 90 days and weekly for longer periods.
6. **Top Products:** rank by quantity and allow net sales view, using sale-time line snapshots; voids excluded and refunds reflected when allocation exists.
7. **Sales by Category:** use sale-time category snapshot; older missing category is `Uncategorized / legacy`, never guessed from current menu.
8. **Sales by Hour:** order event-time grouped 0–23 in outlet IANA timezone; show clock-skew/coverage caveat.
9. **Payment Method:** count/value by recorded method; QRIS visibly says manually recorded and unverified.

### Tier 2 — highly useful

- **Sales by Day of Week:** outlet-local weekday with selected-range coverage.
- **Product profitability/margin:** sales less order-time HPP/cost snapshot, with margin formula and data-coverage percentage. Do not estimate historical costs from today's recipe.
- **Refund/void:** count/value over financial-event time and reason, clearly recorded-only for refund money movement.
- **Discount/promotion performance:** usage and order-level discount snapshots, net sales/refund and comparison; do not claim causal lift without an experiment.
- **Inventory vs Sales:** reconcile sales and recorded stock movements/theoretical recipe consumption with warnings for stockout, opening-hours, waste and physical-count limitations.

## Common data rules

- Store absolute times in UTC. Keep device-reported `createdAt` as order event time; separately add server-controlled `serverReceivedAt` on first acceptance, nullable for legacy orders. See [BI Timestamp Foundation](2026-10-08-bi-timestamp-foundation-design.md). Idempotent retries keep the original server time.
- Use configured outlet timezone for date/hour/day grouping and local period boundaries. Include timezone in exports. Raw UTC timestamps and outlet-local derived labels should both be available.
- Capture category and per-line cost/HPP from authoritative menu/recipe/modifier at order acceptance before enabling complete category/profitability metrics. Preserve snapshot version and deterministic currency rounding.
- Scope all reads/writes to the authenticated outlet. No cross-outlet/group dashboard in this plan.
- Local pending/failed orders are operational data, not accepted server revenue. Present separately unless a clearly labeled local provisional view is desired.
- No model should claim paid/settled QRIS, automatic cash return, refunds without a record, or net revenue before the refund events exist.

## Dashboard approach and delivery order

1. Phase 1 API/schema and online calculation are the authority; Inventory tab and checkout call these contracts.
2. Phase 2 immutable financial events complete gross/net source data.
3. Phase 3 add per-order line category/HPP snapshots and server-received time if not already delivered, then calculate/visualize metrics in the existing BI view with filtered raw data.
4. Start with bounded/paginated outlet-scoped order/event data. Measure actual data size and profile on representative history. Add a read-only, outlet-scoped server reporting endpoint only if pagination/device aggregation is insufficient; do not prematurely build a warehouse.
5. Reconcile every dashboard aggregate against raw transaction/event export. Keep metrics definitions and data-coverage context visible in-app and documented for users.

## Cross-phase verification

- Unit/UI tests for role gates and mobile navigation, including Inventory → Diskon and no extra bottom-navigation destination.
- API validation tests for preset time/value/outlet authority, subtotal cap, tax order, price tampering, idempotency and concurrent operations.
- Refund/void lifecycle and concurrency tests against PostgreSQL where available; assert no mutation of original order or inventory.
- Dashboard golden fixtures for UTC-to-outlet-local hour/day, periods crossing DST/month/year, equal-length growth and zero baseline, refunds/voids, discount snapshots, category/HPP coverage, payment labels and local unsynced state.
- CSV/XLSX tests for stable headers, values, UTC plus local context, immutability and spreadsheet formula escaping.
- Flutter analyze/widget tests, API test/build, Prisma validate/generate/migration, and PostgreSQL integration. Explicitly report unavailable database-backed checks.
- Visual review of mobile layouts across narrow phone and tablet widths; chart/table content remains readable and accessible.

## Decisions and limitations

- Use existing Flutter app; no separate web dashboard in this program.
- Put discount management inside Inventory as a tab, with Owner-only management.
- Owner and Barista may use presets in checkout; discounts are online-only.
- Presets are percentage or fixed amount, date-windowed, one per order, no quota or stacking.
- Owner and Barista can record void/refund; refund/void recording is manual and not payment-provider execution.
- Refund is full or partial and capped; no automatic stock restoration.
- Start BI from available data and expose missing-history/availability/stockout limitations rather than trying to infer unavailable facts.
- Current financial/provider, multi-outlet-group, availability/opening-hours and customer-specific promotion behavior remains out of scope.

## Self-review

- Phases are ordered by data dependency: managed discount snapshot → refund/void events → accurate BI.
- Each phase has a linked detailed design and explicit gates; the umbrella is not a claim that features are implemented.
- All requested KPI names have definitions; unavailable sources and historical gaps are explicit.
- Mobile navigation choice avoids a new crowded primary destination and places discount management in the requested Inventory surface.
- Migration compatibility, outlet isolation, offline policy, idempotency, export, tests and limitations are covered.
