# Online-Only POS and Atomic Stock Reservations

## Status

Design approved in conversation on 2026-10-10. This document is a review gate before implementation; it does not change app or API behavior.

## Context and problem

The mobile client can currently restore a cached session for offline access, write ordinary checkouts to a local Drift outbox, and synchronize those orders later. The API accepts an order without checking or reserving recipe stock. It deducts stock only when fulfillment changes to `COMPLETED`. Thus a cashier may accept a 20-Latte sale against 510 ml of milk, even though the recipe needs 3,000 ml. A queued order may not reach the server until later; the screenshot's `Belum tersinkron` state alone does not identify whether it is queued, rejected, or unknown to the server.

The user requires: (1) no app access without live API connectivity, including locking an already-open app when the server is lost; (2) all checkout requests go directly to the server and are never accepted into a local offline order queue; (3) stock is protected across concurrent cashiers; and (4) the checkout path should avoid unnecessary latency.

## Goals

- Require a verified live API session before entering POS; cached offline sessions must not authenticate access.
- Lock POS features when the API is unreachable, and unlock only after a successful live health/session check.
- Submit every finalized checkout directly to the API. Keep the cart if the request fails; only show an accepted receipt after server acknowledgment.
- Prevent overselling across devices through server-side, transactionally atomic stock reservations.
- Preserve recipe and order snapshots, idempotent retries, FIFO package/shelf-life rules, existing audit trails, and outlet isolation.
- Provide actionable, truthful status/errors. Measure checkout latency; do not promise a numeric speedup without measurement.

## Non-goals

- Offline checkout or eventual synchronization.
- Automatically deciding whether an ambiguous legacy local order reached the server.
- Changing old orders or existing stock balances as part of this feature.
- Automatic reservation expiry: reservations persist until fulfillment completes or an authorized Owner voids the order.
- Creating or editing real production data, deploying, or running migrations against a live database without explicit user authorization.

## User-approved behavior

- Login requires the server to be reachable; cached session restoration cannot admit the user.
- If connectivity is lost while the app is open, lock the app immediately, stop all writes/checkout, and retain no success illusion. Reconnection and a successful server/session validation are required to unlock.
- All finalized checkouts use a direct server request, without saving an unaccepted order into the local outbox and without first fetching a fresh catalog solely for sync.
- Stock is reserved at checkout acceptance. It is deducted from on-hand stock when the order is completed, and a manual authorized void releases its reservation. Reservations remain until one of those transitions occurs.
- Before retrying a historical local `Belum tersinkron` order whose server state is unknown, inspect it against the server one order at a time. Never blindly duplicate it or silently sync the legacy queue.

## Design

### 1. Online access gate

On launch, the client validates the saved access token against `/auth/session` before showing POS. Remove the cached-offline-session fallback from the login decision. Once authenticated, a bounded periodic health check uses the existing `/health` endpoint. A timeout, connection error, non-200 response, or unhealthy payload immediately sets the connection state to blocked and shows a modal/full-screen connection gate over every POS branch. Disable all actions and dispose/clear any in-flight checkout authorization state while blocked. Reconnection only unlocks after health and authenticated session validation both succeed; expired/revoked sessions return to login.

Health polling is a small payload and separate from operational API traffic. Use a single in-flight poll, cancel timers on logout/dispose, and avoid a thundering herd. A device with Wi-Fi/cellular connectivity but no route to the API counts as offline.

### 2. Direct checkout and failures

The mobile checkout path no longer creates a durable local order for a server-backed session. It sends the cart as product codes, quantities and modifier IDs, plus the same generated idempotency key on retries. The API remains authoritative for names, prices, taxes, discount rules and flattened recipe snapshots. The client clears the cart and displays an accepted receipt only after receiving the server response containing the persisted order and successful reservations.

On network timeout or lost response, keep the cart and idempotency key and show that server acceptance is unknown. Offer a status lookup/retry with the same key; never generate a new key for the same attempted checkout until its outcome is resolved. On a definitive stock conflict, show the item-specific available/required quantities where safe, allow cart editing, and preserve the cart. On other API errors, show a concise message and preserve the cart. Do not catch all errors into a generic success-like order state.

The server request calculates amounts and recipe snapshots once from its authoritative catalog. The client must not perform a redundant menu refresh immediately before checkout; a stale menu/price is resolved or rejected by the API response. Keep bounded connect/send/receive timeouts short enough to fail clearly but compatible with the deployed API; establish values by measuring representative network behavior rather than arbitrarily claiming a speedup.

### 3. Inventory reservation lifecycle

Persist reservation rows keyed to outlet, order, order line, inventory item and base-unit quantity. Add a status/lifecycle such as active, consumed, and released (exact schema names are implementation detail). A unique/idempotent key prevents duplicate reservation rows. The available quantity for a sellable inventory item is `onHand - activeReservations`; reject a reservation if that remainder is insufficient. Aggregate flattened recipe requirements across all lines/modifiers before checking so duplicate ingredients in one cart are counted together.

The API's order creation transaction must:

1. Resolve/validate the request idempotently and return an existing order if the same key and payload already exist.
2. Resolve current catalog, modifiers and flattened recipe snapshots.
3. Aggregate required stock per inventory item.
4. Serialize/conflict-protect competing reservations for every affected item and verify sufficient available stock in base units. All competing checkouts for the same item must use the same lock/update protocol; conditional update or PostgreSQL row locks inside a serializable transaction are acceptable.
5. Create the order, order lines, stock reservation rows, and status event in the same transaction. If any ingredient is short, roll back the whole order and every reservation.

On completion, transactionally convert that order's active reservations to consumed, decrement `onHand`, create the existing `SALE_CONSUMPTION` movements using the order-line recipe snapshot, consume shelf-life packages with existing FIFO rules, and mark the order complete. Ensure one order cannot consume reservations twice. If an order references legacy data without reservations, retain an explicit compatibility path that checks available stock and performs the existing deduction exactly once; never treat missing reservation rows as permission to skip stock validation.

On authorized void, transactionally release active reservations and record the financial void event; do not decrement on-hand because the reserved quantities were not yet deducted. Completed orders cannot be voided under current policy. If a reservation is partially missing or corrupt, reject and roll back with an actionable conflict rather than guessing.

Inventory screens and stock reports should distinguish physical on-hand from reserved/available stock. The displayed available quantity is `onHand - activeReservations`; this makes it clear why stock is unavailable while a paid order waits in the queue. Existing receipt and adjustment operations must not cause available stock to become negative; define their guards with the same reservation accounting.

### 4. Historical local pending orders

The new direct checkout path must not enqueue more local orders. Existing queued records remain untouched during upgrade. Do not automatically sync them. Surface a recovery workflow or an explicit operator runbook that looks up each exact idempotency key on the server first. If found, adopt/refresh the server record; if absent, require operator review of the original cart and current stock before retrying with the original key. Record/communicate that an unknown timed-out request may already have committed. No automatic deletion, duplicate create, or stock adjustment.

### 5. Scope and authorization

Every reservation is scoped by `outletId`; client-supplied reservation totals or item IDs are never authoritative. Build reservations only from server-resolved recipe snapshots. Only actors currently authorized to void can release reservations; use the existing Owner/financial authorization policy if applicable and verify it during implementation. Idempotency keys are scoped to the outlet and request hash. Use parameterized ORM writes and serializable transactions with bounded retries for PostgreSQL serialization conflicts.

## Error and latency behavior

- Offline/health failure: lock immediately; show server connection required and retry affordance. No checkout or local queue write.
- Stock conflict: reject the complete transaction, preserve cart, identify shortage.
- Network timeout after request send: outcome unknown; preserve cart and idempotency key, query/retry same key.
- Serialization conflict: bounded server retry; if exhausted, return a retryable response with the same key.
- Duplicate request: return original persisted response; do not add reservations twice.
- UI reports request state (`Mengirim`, accepted, rejected, or outcome unknown) distinctly.
- Baseline and new checkout latency should be measured separately for API resolution, DB transaction, and mobile end-to-end round trip on representative local/staging infrastructure. Report p50/p95 and sample size; no speedup claim absent these measurements.

## Data migration and rollout

Add a forward-only Prisma migration for reservations and constraints/indexes, update Prisma generation and deployment instructions. Existing orders have no reservations: preserve their history and do not infer reservations retroactively. Before rollout, identify local pending orders and resolve them using the one-by-one server lookup process. Ensure the server/API version supports the reservation response before distributing a client that makes checkouts online-only; deploy compatibility before forcing an app update. Migrations must be tested against PostgreSQL locally/staging; do not run against production as part of implementation.

## Verification criteria

1. App remains at login with no network even when a cached unexpired session exists; no offline session enters POS.
2. After authenticated access, health failure locks every branch and blocks writes; successful health plus session check unlocks; expired/revoked session returns to login.
3. Online checkout makes one direct order create request and does not call `saveOrder`, create a local outbox row, or fetch catalog solely before sync.
4. With 960 ml milk, 20 Latte (3,000 ml) is rejected at checkout, no order/reservation persists, and cart remains. A quantity of six (900 ml) may reserve; another concurrent attempt for one more Latte is rejected if no other stock exists.
5. Parallel transactions for shared stock cannot reserve more than physical available quantity; tests use PostgreSQL, not only mocks.
6. Same idempotency key and payload returns same accepted order and exactly one reservation; same key with different payload conflicts.
7. Completion converts a reservation once, decrements physical stock once, and emits one sale movement; repeat completion is a no-op. Shelf-life FIFO package state remains consistent.
8. Authorized void before completion releases the reservation once without changing on-hand; retry is idempotent. Completed order void remains rejected.
9. Inventory displays physical, reserved and available quantities consistently; restock/adjustment checks do not create negative available stock.
10. Lost response followed by same-key retry does not duplicate orders/reservations. Definitive stock failures are not silently swallowed.
11. Existing pending local orders are not auto-synced or deleted by upgrade; recovery never creates an order without checking the server key first.
12. Run relevant Nest build/lint/unit tests, Prisma validate/generate, Flutter analyze/widget tests, and local PostgreSQL integration tests. Verify no production mutation/deployment occurred.
13. Measure baseline vs new checkout latency at p50/p95 with test environment details and request sample size; report results and bottlenecks without making unmeasured speed claims.

## Scope questions to resolve during spec review / before implementation

- Which existing role(s) may void an unpaid/uncompleted order? Reuse the current intended authorization rule; confirm any gaps in controller guards.
- How should inventory adjustment/restock UI handle a positive physical stock change that would still leave active reservations protected? Recommended: permit inbound receipts; reject outbound adjustments that would reduce physical stock below active reservations, and display the reserved amount.
- How will production app/API rollout be coordinated? This implementation does not deploy; the user must authorize production rollout separately.
