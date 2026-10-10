# Server-wide Sales Report Implementation Plan

**Date:** 2026-10-09  
**Design:** [Server-wide Sales Report](../specs/2026-10-09-serverwide-sales-report-design.md)  
**Status:** Plan derived from the user-approved design; implementation begins after saving this plan.

## Intended outcome

The filtered Sales report uses trusted server aggregates for its trend and menu ranking. “Semua” requests all outlet history. Trends use daily, weekly, and monthly buckets by period length. Owner exports are beside the title; errors include an actionable retry; Barista responses remain financially redacted.

## Tasks

### 1. Define and test interval aggregation
- Add pure report bucketing helpers for local calendar dates in the outlet timezone, weekly starts, monthly starts, and thresholds (<=90 days daily, 91-730 weekly, otherwise monthly).
- Define stable result shapes for bucket keys, labels, count, units, and Owner-only financials.
- Add unit tests covering timezone boundaries, week/year boundaries, month boundaries, empty periods, and transition thresholds.

### 2. Add explicit all-history scope without changing old clients
- Extend the query DTO with `allHistory` and reject mixing it with either date; retain the paired-date/366-day validation.
- Resolve the earliest order date for the outlet plus the current local date as the inclusive all-history period; empty outlets receive a well-defined empty period.
- Implement deterministic cursor paging in 1,000-order batches. Fold each page into report accumulators and discard it before requesting the next; never emit partial results on a database error.
- Use the same date buckets for summary and Owner-analysis output. Avoid loading a previous-period baseline for all-history; mark growth incomparable. Bound batch the Owner stock movements and reject only if the existing explicit safety policy requires it; never silently truncate.
- Preserve outlet scoping and endpoint-level Owner guards.
- Add tests that simulate multiple pages and same-timestamp ID tie-breaks, void/refund accounting, menu totals, movement batching, and redaction.

### 3. Wire the mobile client to server report aggregates
- Pass explicit `allHistory=true` only for the “Semua” selection; continue sending date bounds for other filters.
- Extend parsing/type checks for trend interval/buckets and top products. Keep `operational` values safe for Barista; display Owner money only from guarded Owner payload.
- Remove the 30-day trend based on device-local orders from Sales. Render the server buckets and ranked product cards; filter changes refresh both and CSV follows the same selected period.
- Place CSV and full-workbook export controls near the sales heading while preserving Owner-only access and existing export workflows.
- Add request retry with an unchanged selected date/role key. Classify offline, transport, 401, 403, 5xx, malformed payload, and other safe validation errors.

### 4. Update focused tests
- API service tests for all-history boundaries, no-date backward compatibility, page boundaries, bucket thresholds, no duplicate/omitted rows, large histories, role redaction and validation.
- Mobile tests for all-history query, custom/date range, chart data and selection, menu cards, empty state, export placement/gating, retry and classified failures.
- Update prior tests asserting local 30-day graph text and location of the export button to the new server-driven behavior.

### 5. Verify and prepare release staging
- Run API report Jest suite, TypeScript build and targeted lint.
- Run `dart format` on edited Dart files, Flutter analysis, sales/inventory report tests and the relevant report widgets.
- Benchmark generated paginated data using a deterministic test/benchmark harness (at least 100,000 synthetic orders and associated rows) for completeness, elapsed time, and peak heap; record measurements without claiming improvement absent comparison.
- Review all changed source and tests. Build a source-only API tarball, list and audit all members against `.env*`, credentials, `node_modules`, `dist`, and generated Prisma exclusions.
- Verify configured VPS SSH target identity before network transfer; upload to a fresh release folder, compare SHA-256 remotely, and extract there only. Do not modify production checkout, run migrations, or build/restart production containers.

## Constraints

No database migration, production deployment/restart, mobile APK release, new dependency, ignored test, weak assertion, test suppression, or partial report response. If shell execution, test database, memory measurement, or VPS authentication is blocked, keep that result explicit and do not claim completion for it.
