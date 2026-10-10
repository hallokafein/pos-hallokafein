# Mobile POS Server-Required Design

**Date:** 2026-10-09  
**Status:** Awaiting user review  
**Scope:** Flutter mobile POS (`apps/mobile`)

## Goal

The mobile POS requires a live, authenticated API connection for all work that changes business state. The app must not permit demo/anonymous local sessions, queue transactions for later synchronization, or represent a local write as a completed server transaction. Existing local cache may support read-only presentation.

## User-facing behavior

- Sign-in and session restoration succeed only when the API returns and validates an authenticated server session. Remove the “continue without server” / demo login path and demo role choices.
- Once signed in, the app checks API health and maintains a connection state. If the API becomes unreachable, retain the current identity and read-only content, show a clear server-connection-required state, and disable work-changing controls until a health check succeeds. Offer retry.
- A restored or new session must not be treated as ready merely because credentials/session data are cached locally. API health/auth validation must succeed.
- On reconnection, refresh authoritative server data before re-enabling mutations.

## Data and mutation rules

- Checkout creates the order through the API. The cart is cleared and a success receipt is shown only after a server success response. Failure leaves the cart intact and surfaces an actionable error.
- Reject checkout, fulfillment changes, discounts, menu edits, inventory/recipe/HPP edits, and other business mutations when not connected/authenticated. Enforce this in mutation/repository boundaries as well as the UI so stale controls cannot bypass the rule.
- Do not persist a transaction or mutation to a local outbox for later submission. Remove automatic pending-order replay and remove “pending sync” as a user-facing workflow. Preserve existing server-backed order history and local read caches where useful.
- Connection state is based on API health, not only device network availability. A device can have network access while the API is unavailable.
- Reconnection enables work only after successful server health/session validation; it does not replay local writes.

## Architecture

- Use the existing API client and connection provider patterns; introduce no third-party networking package.
- Keep local database/cache for read-only presentation and server-backed data caching. Do not delete or migrate historical local data as part of this change.
- Server-backed and web UI code must never fall back to `demoProducts`, a demo repository/database, or local role selection when the API is absent.
- Gate mutation UI based on live connection state, and independently guard controller/repository/API mutation methods. API failures remain visible; no silent success or swallowed error for business writes.
- Keep the authenticated session after transient outages. Authentication rejection/expiry follows the existing logout/session error behavior, distinct from connectivity loss.

## Tests and acceptance criteria

1. No mobile sign-in path offers or accepts a demo/offline role/session.
2. Session readiness requires server validation; server outage cannot restore a usable local-only POS session.
3. With a valid session and reachable API, checkout is sent to the server, then clears the cart only after success.
4. A failed or unavailable checkout preserves the cart, creates no local pending order, and shows an error.
5. When health fails, checkout and representative business mutations (fulfillment, inventory/menu edits) are rejected at their controller/repository boundary and their APIs are not called.
6. A successful health/session check refreshes server data and restores mutation availability without replaying locally queued writes.
7. Existing cache-backed read views remain available during a transient outage; they cannot alter server state.
8. Mobile-facing text and controls no longer advertise Offline mode, demo mode, or later synchronization. Internal transport-level error strings/test fixtures may describe network failure where technically necessary.
9. Run Dart formatting, static analysis, and relevant Flutter tests. Report any environment limitations rather than treating them as passes.

## Out of scope

- Deleting SQLite/Drift or clearing historical cache data.
- Backend/API contract changes or deployment configuration.
- Redesigning report screens beyond making their cached content read-only during an outage.
- Removing internal retryable synchronization enums/legacy records where needed to read existing databases, unless they permit new local writes or user-visible queued work.
