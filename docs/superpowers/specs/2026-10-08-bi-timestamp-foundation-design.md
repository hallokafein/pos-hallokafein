# BI Timestamp Foundation for POS Orders

**Status:** Approved design; pending user review before implementation planning  
**Date:** 8 October 2026

## Context

Hallo.Kafein POS accepts orders that may have been created offline and synchronized later. The API currently stores the client-supplied `createdAt` as the order timestamp, and the mobile app already uses that value for order history, local BI analysis, and CSV export. The schema does not distinguish when an order occurred on the device from when the server first received it. Consequently, future reporting cannot reliably quantify sync delay or distinguish late-arriving data from recent sales.

The requested first step is BI-ready raw data, not a new dashboard UI or pre-aggregated chart endpoint. The system should preserve detailed transaction and line records while exposing accurate timestamp context.

## Goals

- Preserve the existing order `createdAt` meaning: client/device-reported order event time.
- Record a server-controlled timestamp for first successful acceptance of an order.
- Expose both timestamps consistently through authenticated order create/list APIs and the Owner workbook export.
- Retain raw UTC instants and use the outlet timezone to interpret local calendar date and hour.
- Keep retry/idempotency behavior stable and preserve historical records without inventing timestamps.

## Non-goals

- Building or redesigning an in-app BI dashboard.
- Adding server-side hourly/daily sales aggregation endpoints or a data warehouse.
- Adding payment settlement, QRIS verification, refund/void, customer identity, or net-sales claims. Current schema and business flows do not provide these facts.
- Broad changes to timestamps for inventory, menu, recipe, or other domain events in this phase.
- Changing offline order creation or its user-visible timestamp semantics.

## Proposed data model

Add nullable `Order.serverReceivedAt` (`server_received_at` in PostgreSQL), a timestamp with timezone. On first acceptance, the API assigns the current server time exactly once. The field is server-controlled and is not accepted from the mobile request. `createdAt` remains the device-reported event time and continues to support existing POS order history and filtering.

Newly accepted orders always receive `serverReceivedAt`. Existing orders remain null after migration: the migration must not backfill from `createdAt`, `updatedAt`, or migration execution time because none of those values proves when the server first received the order. Nullable legacy values are an explicit part of the reporting contract.

Both values are serialized as ISO-8601 UTC instants (with `Z`) in API responses and exports. The outlet's configured IANA timezone, currently defaulted to `Asia/Jakarta`, is included as contextual metadata in workbook export. Consumers can derive outlet-local date/hour from the UTC instants and timezone. Do not store a derived local date/hour in this phase, since timezone rules and reporting definitions can change.

## API behavior

- Order creation sets `serverReceivedAt` from the server clock only when a new order is persisted.
- An idempotent retry returns the existing order and its original `serverReceivedAt`; it never refreshes that timestamp.
- Order list results include both timestamp fields. Date filters continue to use the existing `createdAt` semantics unless a later API version explicitly adds a server-received-time filter; this feature must not silently change existing filter behavior.
- The authenticated session's outlet continues to determine data scope. Request payloads cannot select an outlet or set `serverReceivedAt`.
- Legacy order list results serialize `serverReceivedAt` as `null`.

## Workbook export

The existing Owner-only outlet workbook export remains the raw-data delivery format. Add `serverReceivedAt` to the Orders sheet while retaining `createdAt`; emit UTC ISO strings for each. The export already includes outlet timezone metadata in the Outlet sheet and detailed order lines/status events. Update the workbook schema/version documentation as required by the existing workbook compatibility rules. Imports must not allow a workbook to change an existing order's server-received timestamp; transaction history remains immutable and imports are additive/update-only according to existing policy.

## Data flow

1. Flutter creates and stores an order with device event time `createdAt`, including while offline.
2. Flutter synchronizes the queued order through the authenticated API. The request carries `createdAt`; it does not carry a trusted server timestamp.
3. On first successful server persistence, the API assigns `serverReceivedAt`.
4. Subsequent requests with the same idempotency key return the persisted values unchanged.
5. Order list API and Owner workbook export expose both values, with outlet timezone context.
6. A future BI consumer can group by outlet-local event time and separately calculate synchronization delay from `serverReceivedAt - createdAt`, while handling null legacy values and validating unreasonable device clock skew.

## Data interpretation and limitations

`createdAt` is device-reported, not an independently verified sale time. `serverReceivedAt` establishes when the backend accepted the order, not when a payment settled. Offline sync delay is an observable difference, but clock skew can make it negative or misleading; consumers should retain both raw timestamps, flag anomalies, and avoid silently clamping source data. Report definitions should identify which timestamp is used for each chart.

The current order model only represents fulfillment states `PROCESSING` and `COMPLETED` and manual CASH/QRIS methods. This timestamp work does not create evidence of QRIS payment success or account for refunds/voids. Any BI metric derived from these rows must disclose those limitations.

## Migration and compatibility

- Add a nullable timestamp column without a default/backfill so existing records remain unknown rather than falsely precise.
- Generate and review the Prisma migration; verify it against PostgreSQL before production use.
- Preserve existing mobile payload shape and the meaning of `createdAt`. The new response field is additive and nullable, so older clients can ignore it.
- Update generated Prisma Client from the authoritative schema as part of implementation.
- Keep existing date filtering, order idempotency keys, outlet scoping, and import immutability intact.

## Testing and acceptance criteria

1. A newly accepted order has `createdAt` equal to the supplied valid device timestamp and a server-generated, non-null `serverReceivedAt`.
2. The create response and subsequent list response include both timestamps in UTC ISO-8601 form.
3. Repeating an identical create request with the same idempotency key returns the same `serverReceivedAt`; it does not create or retimestamp the order.
4. A legacy order with null `serverReceivedAt` remains null in API output and workbook export.
5. The Orders workbook sheet contains both timestamp columns; newly accepted values are exported in UTC ISO-8601 form, and the outlet timezone remains present in the export context.
6. Client payloads cannot set or override `serverReceivedAt`; outlet scoping and Owner-only export authorization are unchanged.
7. Existing order range filtering still filters by `createdAt`.
8. Prisma schema validation, API unit/controller tests, API build, workbook tests, and a PostgreSQL migration/integration check pass. If a PostgreSQL test database is unavailable, that check is explicitly reported as blocked rather than passed.

## Risks and open considerations

- The client event clock may be inaccurate; BI needs anomaly checks and clear timestamp labels.
- Adding a public response field and workbook column is additive, but downstream consumers may use fixed column positions. Keep header-based workbook schemas and document the export format change.
- The distinction between business event time, server receipt time, and eventual future settlement time should remain explicit if payments or audit events are later added.
- Outlet timezone values should be validated as IANA timezone identifiers in a separate configuration-hardening change if that invariant is not already enforced.

## Self-review

- Scope is limited to time context for raw POS order data; no dashboard UI or aggregation service is implied.
- Existing `createdAt` semantics are preserved, and the new timestamp is server-controlled and idempotent.
- Legacy values are intentionally nullable; no misleading migration backfill is proposed.
- UTC storage/serialization and outlet-local interpretation are consistent across API and export.
- Payment and refund limitations are stated so this design cannot be mistaken for a settlement or net-sales ledger.
