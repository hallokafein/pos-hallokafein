# Server-wide Sales Report Design

**Date:** 2026-10-09  
**Status:** Design approved in conversation; awaiting user review of this written specification.  
**Scope:** Mobile sales reports and the NestJS sales-report endpoints. No schema migration, checkout change, mobile release, or production restart is included.

## Goal

Make the Sales tab’s export, trend, and sold-menu summary reflect the selected server report period. “Semua” means all synced orders retained for the active outlet, not the existing implicit last 30 days. Keep Owner financial data protected and explain report failures instead of presenting every error as server unavailability.

## Selected approach

The authenticated report API will aggregate complete history on the server, reading records in bounded cursor batches rather than returning or holding every order at once. The report response remains an aggregate payload. No database schema change is needed. Explicit date filters continue to be outlet-timezone inclusive dates and retain the existing maximum of 366 days; all-history is a separate explicit scope and cannot be combined with `from`/`to`.

Use daily buckets for periods up to 90 days, weekly buckets through 730 days, and monthly buckets for longer history. Bucket keys and labels use the outlet timezone. Every bucket includes its start date, net operational units and transaction count; only the Owner endpoint includes gross, refunds, and net revenue. “Semua” has no comparable previous period, so growth is reported as unavailable rather than comparing unlike periods. Existing Owner-only inventory/margin analysis stays behind the guarded endpoint.

The server continues to scope every query to the authenticated outlet. The Barista-safe endpoint never includes Owner financial analysis. Menu rankings are aggregated from synced non-void order lines in the selected period and reused for both roles; they expose product name and unit count, not revenue or margin. The UI renders ranked menu cards with a proportional quantity bar and an explicit empty state.

## Mobile report experience

- Place the Owner export action beside the Sales report heading. Preserve CSV’s selected-period behavior and keep the full XLSX stock-usage export available from that heading; do not expose either Owner export to Barista.
- Replace the local-device, fixed 30-day sales chart with server trend buckets for the selected period. Selecting a bucket shows its period label, transaction count, and units; Owner mode may show revenue from the Owner response. Keep the chart accessible to keyboard and screen-reader users.
- Show the server product ranking as visually distinct, responsive cards with sold units and relative share. Do not calculate official analytics from unsynced local orders.
- On report errors, distinguish offline session, network/timeout, unauthorized/forbidden, server failure, and malformed response when the client can identify them. Provide a retry action that repeats the exact current period/role request. Never mix local order values into official server totals.

## API contract and bounds

The summary and Owner-analysis endpoints accept an explicit all-history selector in addition to their existing optional `from` and `to` dates. It is invalid to combine the selector with either date, and both dates remain required together. Existing clients omitting all-history retain the current default period for compatibility.

Responses retain `period`, `summary`, and `operational`; `operational` gains the selected trend interval and aggregated buckets and provides a stable sorted top-menu list. The Owner endpoint’s trend uses the same bucket boundaries and additionally carries its financial measures. Existing Owner financial fields, authorization, and outlet scoping remain intact.

Pagination is internal: process a bounded batch (initial target 1,000 rows) and release each batch after aggregation. Remove the arbitrary 50,000-row rejection only for explicit all-history, not for bounded date-range reports or inventory-movement guards without separate evidence. Avoid an unbounded response or a full-history in-memory order list. Query ordering and cursor advancement must be deterministic, and tests must prove no row is skipped or duplicated across batch boundaries. Any operational timeout remains an explicit, retryable report error; do not silently return partial totals.

## Error handling

Map `DioException` connection and timeout types to a connectivity message; HTTP 401 to expired sign-in; HTTP 403 to missing Owner access where applicable; HTTP 5xx to a temporary server failure; and `FormatException` to invalid server report data. Preserve safe server validation messages for other client errors. A retry must invalidate the cached future without changing the selected period. The UI must not label a connectivity/session failure as proof that the server itself is down.

## Verification

- API unit tests: all-history scope resolution, multiple cursor batches, deterministic boundary handling, adaptive daily/weekly/monthly bucketing, non-void filtering, refunds, outlet isolation, Barista redaction, Owner authorization, and mutual exclusion with explicit dates.
- Flutter widget tests: selected-period server buckets, all-history request selector, adaptive trend labels, ranked cards and empty state, export placement/Owner gating, role-specific data, and retry/error states for offline, network, auth, server, and malformed responses.
- Run targeted API tests/build/lint and Flutter format/analyze/report tests. Measure aggregation runtime and memory on a representative generated dataset spanning multiple 1,000-row pages before claiming it scales; do not run performance data against production.
- Review the final diff and build a source-only API release archive excluding `.env*`, credentials, dependencies, generated output, and build artifacts. After local validation, upload it to a new directory under `~/releases/` on the configured VPS alias, verify SHA-256, and extract there only. Do not overwrite `~/hallo-kafein`, run migrations, build/restart containers, or claim production deployment. If SSH or host verification fails, stop and report the blocker.

## Alternatives considered

1. **Server-side bounded aggregation (selected):** official whole-history results without many mobile requests or a huge response; requires careful cursor correctness and server work.
2. **Mobile paging:** multiple bounded date requests, but increases round trips, risks range/request limits, and makes partial-result errors harder to communicate.
3. **Frontend-only polish:** quickest, but the trend remains local and limited to 30 days, so it does not meet the selected all-history behavior.

## Self-review

The chosen “all” scope is explicit and backward-compatible; it does not accidentally change legacy clients’ default 30-day request. Owner-only fields stay on the guarded route. Empty history, cursor boundaries, period timezone, partial failures, and the fact that local unsynced transactions are excluded are stated. There are no placeholders or schema migration requirements. VPS release staging is distinct from deployment and does not authorize a production restart.
