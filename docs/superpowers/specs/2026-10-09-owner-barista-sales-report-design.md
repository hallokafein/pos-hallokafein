# Owner and Barista Sales Report Design

**Status:** Approved design; awaiting written-spec review before implementation planning  
**Date:** 9 October 2026  
**Scope:** Existing Flutter Reports → Penjualan / Analisis BI experience and its reporting data/access contracts.

## Context

The POS already has a Reports screen with a Penjualan tab and an Owner-only Analisis BI tab. The Penjualan tab displays overall, cash and manually recorded QRIS totals, a transaction count, a selectable 30-day trend, and transaction history. Owner Analisis BI currently derives revenue/refund/void/AOV summaries, daily/hourly and category sales, top products, discount performance, and HPP coverage from order data. A period selector exists. Reports currently have some interactive trend behavior, but not all requested metrics or charts are available as coordinated, period-aware visualizations.

Orders include financial disposition and refund events, and order-line snapshots can include category and HPP. Some legacy lines may lack snapshots. The application records payment method at checkout; QRIS is a cashier-recorded method, not proof of settlement. Order event times are currently rendered using device-local time; report grouping should use the outlet's configured timezone when reliably available and clearly disclose any fallback.

This design extends the current Reports experience. It does not add a duplicate dashboard destination, a warehouse, or forecasting. Owner/Barista visibility is differentiated within the existing report surfaces.

## Goals

1. Provide the requested sales and operational analysis in the existing report experience, with useful interactive charts on mobile.
2. Keep all financial analysis, profitability, and detailed financial export Owner-only.
3. Let Barista see transaction count and the total, cash, and QRIS payment amounts for the chosen period, along with operational demand patterns that do not expose per-product/category revenue.
4. Make time range, data source/sync status, calculation definitions, snapshot coverage, and payment limitations clear to users.
5. Preserve outlet isolation and avoid misleading historical analysis from current catalog/recipe data.

## Non-goals

- Cross-outlet, group, or company-wide aggregation.
- Payment processor settlement verification or claiming QRIS is confirmed paid.
- Customer analytics, a new accounting ledger, or replacing the existing full outlet workbook backup.
- Forecasting, inferred lost demand, automatic stock purchasing, or treating inventory movement as an exact physical stock count.
- A new primary navigation destination or a separate web dashboard.

## Navigation and role visibility

Keep the existing Reports navigation and period selector. Continue to show the basic Penjualan report to both Owner and Barista; retain Analisis BI and Data outlet as Owner-only unless existing product authorization rules require a more restrictive treatment.

### Owner

Owner can see all requested metrics and financial detail:

- Total Revenue: gross, recorded refunds, net, and voided amount/count as separate values.
- Total Transactions, AOV, and Sales Growth.
- Sales Trend by day/week with gross/refund/net series where data supports them.
- Sales by Category with sales value and units.
- Top Products, sortable/toggleable between units and net sales.
- Sales by Hour and Sales by Day of Week, including transactions and revenue.
- Payment Method breakdown for cash and QRIS-recorded orders, with count and amount.
- Product profitability/margin with cost snapshot coverage and limitations.
- Inventory vs Sales as a clearly qualified operational comparison.
- Detailed financial CSV/exports and the existing Owner-authorized complete outlet workbook.

### Barista

Barista can see:

- Total transaction count for the selected period.
- Overall total, cash total, and QRIS total, each with order count. Keep QRIS wording explicit: “QRIS dicatat manual — belum terverifikasi”.
- Operational performance without monetary values by product/category: units sold by category and product, busiest hours and weekdays, and transaction/unit trend.
- Existing permitted transaction history, subject to current authorization behavior; do not add financial analytics export to Barista access.

Barista does not see AOV, revenue growth, revenue by product/category/hour/day, profit/margin, inventory-vs-sales monetary comparisons, Owner BI CSV, or complete financial workbook exports. Do not rely only on hiding widgets if an API/export endpoint otherwise grants unauthorized financial details; preserve or add server-side role authorization at sensitive export/report boundaries.

## Period and interaction model

- Retain the existing period choices (all, today, 7 days, 30 days, and custom date range). Apply one selected period consistently to every report KPI, chart, and drill-down.
- Charts respond to tap/drag/selection and expose an accessible selected datum. Show an inline tooltip or compact detail panel with the selected date/bucket and the metrics permitted to that role. Tapping category/product/hour/day may filter relevant operational detail; Owner-only financial details remain protected.
- Every visualization has an explicit unit and legend; use a distinct encoding for each series. Responsive layout must remain usable on narrow phone screens and with text scaling.
- Loading, empty, partial snapshot coverage, stale/offline, and failed-fetch states are distinct. Keep local pending/failed orders out of accepted-server totals; if shown, isolate them in an explicitly labeled pending panel.
- When data is missing, render unavailable/legacy coverage rather than substituting a current menu category, current recipe cost, or inferred value.

## Metric definitions

All date grouping and report period boundaries use the outlet's configured IANA timezone. Preserve source UTC instants. If outlet timezone is unavailable or invalid, show a clear fallback warning; do not silently treat a device timezone as outlet truth.

| Metric | Owner definition | Barista view |
|---|---|---|
| Total Revenue | Show gross on non-void orders, recorded refunds, net = gross − recorded refunds, and void value/count separately. | No revenue KPI beyond the separately permitted overall/cash/QRIS payment totals on Penjualan. |
| Total Transactions | Count distinct accepted, non-void orders in the selected event-time period. Include processing/completed non-void orders; label that fulfillment is not payment confirmation. | Same order count. |
| AOV | Net revenue divided by valid non-void accepted order count. Fully refunded orders remain in denominator; unavailable at zero denominator. | Hidden. |
| Sales Growth | Compare net revenue to the immediately preceding equal-length period using matching outlet-local boundaries. A zero/missing baseline is “not comparable,” never infinity or fabricated 100%. | Hidden. |
| Sales Trend | At least net revenue; provide gross/refund/net series where reliable. Daily for ranges up to 90 days; weekly for longer ranges. | Transaction count and/or unit trend, without currency axis or values. |
| Sales by Category | Use category snapshot recorded on each order line. Legacy missing snapshots go to an “Uncategorized / legacy” bucket with coverage. Include revenue and units. | Show units only; do not expose category revenue. |
| Top Products | Use order-line name/product identity snapshot. Provide quantity and net sales sort modes. Exclude void orders; apply refund/discount allocations only where reliably available and explain coverage. | Rank by units only; do not show monetary values. |
| Sales by Hour | Group by outlet-local event-time hour (0–23), show order count and revenue; note device event-time/clock-skew limitations. | Show order counts or units only, with busiest-hour cues. |
| Payment Method | Count and value for cash and QRIS-recorded orders. Clearly state QRIS is manually recorded and not verified; recorded refunds do not prove money movement. | Show overall/cash/QRIS totals and counts as approved; retain manual/unverified QRIS caveat. |
| Sales by Day of Week | Group by outlet-local weekday with counts/revenue and period coverage. | Show order counts or units by weekday only. |
| Product profitability/margin | Derive from per-line revenue after recorded discount/refund allocations less the order-time HPP snapshot. Show gross profit, margin formula, and HPP snapshot coverage; mark unavailable/partial where line allocations or costs are absent. Never backfill historical HPP from today's recipe. | Hidden. |
| Inventory vs Sales | Compare sold units and recipe-snapshot theoretical ingredient usage with recorded stock movements (sale consumption, waste, adjustments) over the same period. Separate movement types, units and coverage. Label as an operational comparison, not audited physical stock, exact actual consumption, or latent demand. | Hidden. |

### Financial scope and data quality

- Accepted server-synced orders are the source of truth for recognized report revenue. Local pending/failed entries may be counted in a separate status panel but are not blended into accepted totals.
- Void orders are excluded from revenue and valid transaction count. Recorded refunds reduce net revenue; refund events do not prove that cash was actually returned. If a historical period lacks reliable refund events, net revenue is unavailable or explicitly incomplete, not silently equal to gross.
- Category and HPP analysis use immutable order-time snapshots. Missing historical snapshots remain visibly incomplete.
- QRIS is a recorded method, not settlement reconciliation.
- If inventory movements, recipe snapshots, or product-to-inventory mappings do not cover the selected period, show coverage and caveats; never imply theoretical recipe usage equals physical consumption.

## Data flow and architecture

1. Reuse existing authenticated outlet order/report data and existing period state. Do not use a client-supplied outlet ID for authorization or aggregation.
2. Keep Owner and Barista presentation models role-specific. The Penjualan aggregate exposed to Barista must be limited to its allowed total/cash/QRIS amounts, order counts, and operational unit counts. Owner-only financial metrics and exports must be protected at the API boundary as well as in UI composition.
3. Initially reuse bounded/paginated server order and event data already available, and inventory movements fetched for inventory reports. Do not refetch unbounded history on every widget rebuild. If measurement shows this cannot support report history or acceptable device performance, add a bounded, outlet-scoped read-only reporting endpoint with explicit allowlisted fields and matching tests; do not add a warehouse prematurely.
4. Avoid blocking checkout. BI fetching, chart calculation, and export remain isolated from the checkout submission path.
5. Preserve existing CSV escaping and export behavior for Owner. Any extended export uses stable named columns and documents timezone, period, source, snapshot coverage, refund/void treatment, QRIS status, and unavailable historical fields.

## Error and empty states

- No orders in the selected period: show zero transaction count and an empty chart, with AOV/growth unavailable where mathematically undefined.
- Pending local orders: show their count/status separately, not as accepted revenue.
- API unavailable: show a clear stale/offline state and the scope of any cached information; do not claim current server totals.
- Missing refund, category, cost, timezone, or inventory data: identify the affected sections and coverage; do not silently substitute a misleading value.
- QRIS: keep the unverified/manual status adjacent to any amount/count.
- Failed export/report fetch: show an actionable error and do not present a partial artifact as successful.

## Testing and acceptance criteria

1. Existing Reports navigation, filters, transaction list, report CSV, and trend behavior remain covered by regression tests.
2. Deterministic fixtures verify gross/refund/net/void counts, valid transactions, AOV denominator, growth comparison and zero-baseline behavior.
3. Date grouping tests cover outlet timezone boundaries, weekdays, hours, equal-length prior periods, and ranges crossing month/year boundaries.
4. Category and profitability use order-time snapshots only; legacy missing category/HPP and missing refund allocations display correct coverage/unavailable states.
5. Payment summaries reconcile overall/cash/QRIS counts and totals, with QRIS labels retained.
6. Role tests verify Owner sees requested financial analytics and exports while Barista sees only transaction count and total/cash/QRIS totals plus non-monetary operational insights. Sensitive report/export API access is checked server-side, not only by widget visibility.
7. Interactive chart tests verify selecting/tapping a datum updates its detail readout, keyboard/semantics access, and responsive phone layout.
8. Inventory-vs-sales tests distinguish recorded movement kinds from theoretical recipe usage and show partial/missing mapping coverage.
9. Pending/failed/offline orders never silently inflate accepted revenue, and outlet isolation remains intact.
10. Run focused Flutter widget/analyzer tests and relevant API authorization/report tests/build. If a broader suite is blocked by unrelated project failures, record those failures without weakening tests.
11. Profile representative histories before claiming performance; add server-side aggregation only if bounded client aggregation is demonstrably insufficient.

## Self-review

- All eleven requested metrics are named and defined, including explicit Barista visibility.
- Barista's requested cash/QRIS/overall payment totals are allowed while category/product monetary detail, AOV/growth, profitability and Owner exports remain restricted.
- Existing BI and report tabs are extended rather than duplicated.
- Refund, void, QRIS, timezone, pending-sync, legacy snapshot and inventory caveats are explicit.
- Historical analysis uses immutable order-time data; no false backfill or forecast is proposed.
- Sensitive report/export access is addressed at the backend boundary, not just in UI presentation.
