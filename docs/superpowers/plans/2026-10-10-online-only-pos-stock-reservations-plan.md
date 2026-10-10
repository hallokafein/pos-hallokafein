# Online-Only POS and Stock Reservations — Implementation Plan

**Date:** 2026-10-10  
**Design:** [Online-only POS and atomic stock reservations](../specs/2026-10-10-online-only-pos-stock-reservations-design.md)  
**Status:** User approved the design and explicitly requested implementation. The repository has no `.git` metadata in this workspace; do not attempt commits.

## Intended outcome

The POS admits users only while its API session is live, locks all operations after server loss, creates checkout orders directly at the server, atomically reserves available recipe stock, and converts/releases reservations exactly once when an order completes/is voided. Legacy local outbox records are preserved and never auto-submitted by the new client path.

## Tasks

### 1. Implement reservation persistence and shared accounting
- Add a Prisma `InventoryReservation`/`OrderStockReservation` entity related to outlet, order/order line, and inventory item; store base-unit decimal quantity and lifecycle (`ACTIVE`, `CONSUMED`, `RELEASED`). Enforce outlet-scoped FKs and uniqueness sufficient for idempotency; add relevant indexes and forward-only SQL migration.
- Generate Prisma client. Add a shared API helper to compute reserved quantity / available quantity using decimal arithmetic. Define behavior for active reservations of legacy orders separately; never silently ignore them.
- Guard all outbound stock adjustments/discards against `onHand - activeReservations`; allow positive receipt. Return/list `reserved` and `available` with inventory where appropriate. Do not alter stored on-hand balances during schema migration.

### 2. Make order creation reserve stock atomically
- Keep existing order idempotency lookup/hash and server-authoritative pricing/recipe resolution.
- Refactor create to a bounded-retry Serializable transaction: resolve/flatten recipe snapshots, aggregate each order requirement by inventory ID across all lines, acquire/update-lock affected inventory rows in stable ID order, compare against `onHand - activeReservations`, then create order/lines/events/reservation rows as one transaction.
- On short stock throw ConflictException with item name, required amount and currently available amount; no order/reservation rows survive. Same key+payload returns original order and existing active reservation; changed payload conflicts.
- Avoid split preflight-then-write stock decisions. Define serialization conflict behavior and keep current discount, modifier, HPP and idempotent semantics.

### 3. Convert and release reservations exactly once
- At completion, lock the order/reservation rows. For new reservations, change ACTIVE to CONSUMED and decrement physical stock / write `SALE_CONSUMPTION` in one transaction, preserving the existing FIFO opened/sealed package lifecycle and one movement per item/order line. Reject corrupted/partial reservation state. Retries of completed order are no-ops.
- For legacy orders with no reservation rows, retain current conditional stock deduction path with no bypass; mark/guard it so it cannot run twice.
- At authorized VOID of PROCESSING order, release active reservations in the same transaction as financial event. On idempotent retry, do not release twice. Completed order void remains rejected. Inspect existing controller authorization; add OwnerGuard if current policy requires it.
- Include reservation, completed, released state in service response only if client/report requires it; avoid leaking cross-outlet data.

### 4. Display available inventory correctly
- Add physical on-hand, reserved, and available quantity to inventory API response; define the existing stock card's headline as available quantity while retaining a clear physical figure/history where needed.
- Add focused tests for reserved vs physical counts and adjustment/receipt behavior. Include associated localized UI strings.

### 5. Enforce online session and direct mobile checkout
- Remove cached offline session restoration as a route into authenticated POS while retaining local cache data only for the already-approved recovery process. On launch, require `/auth/session` response; online login error is explicit.
- Add a single periodic health poll and app-level full-screen lock overlay for every POS route. Network/health failure locks; successful health plus session validation unlocks; 401/expired session returns to login. Cancel polling on logout/dispose; suppress concurrent polling. Ensure every mutation and checkout gates on live state.
- Refactor ordinary and discounted checkout to call the same direct server-create flow (do not persist unaccepted rows to Drift or the memory repository; do not fetch catalog again solely to sync). Do not clear cart or show accepted receipt before API ack. For timeout/unknown result retain cart and same idempotency key; for definitive stock/validation errors preserve cart and show a precise safe message.
- Do not auto-sync existing `PendingOrderOutbox` rows on upgrade. Add a safe documented procedure/UI to inspect their existing idempotency keys against the server one by one before any retry. Do not delete these records.

### 6. Tests first-class across layers
- API unit tests for reserve/shortage/no partial writes, aggregate identical ingredients/modifiers, idempotent replay and changed payload conflict, completion consumed exactly once, void released exactly once, legacy order fallback, outbound adjustment protection.
- PostgreSQL integration tests migrate isolated schema, reject 20 Latte against 960 ml (need 3,000 ml), accept 6 (900 ml), reject concurrent seventh across two transactions, convert/release reservation, verify duplicate retry no double movements, and verify package FIFO.
- Mobile tests reverse expectations that allowed offline checkout/local success: cached offline token stays at login; direct create only when online; failures preserve cart and don't create local order; successful ack creates accepted order and clears cart; request retry reuses idempotency key; app health loss locks all branches and reconnect validation recovers; no automatic send of prior pending outbox records.
- Widget/API mocks must model health/session/order ack; do not weaken unrelated tests.

### 7. Verify and measure
- Run Prisma format/validate/generate and inspect generated diff; never run migrate deploy against production.
- Run targeted API tests, then API build/lint; Flutter format, analyze, targeted controller/widget/checkout/queue/inventory tests.
- Run isolated PostgreSQL migration/transaction/concurrency suite if `POSTGRES_TEST_DATABASE_URL` exists. If not configured, report as blocked; mocks are not a substitute for concurrency verification.
- Measure before/after direct checkout with a fixed representative test DB/catalog and request set; capture at least 30 sequential requests for p50/p95 plus the number of app/API/DB roundtrips. Record local/staging environment; do not promise a speedup without measurement.
- Review changed files, run `git diff --check` only if Git becomes available; ensure no secrets or local production files enter deliverables. No production deployment, APK publishing or live migration without separate explicit authorization.
