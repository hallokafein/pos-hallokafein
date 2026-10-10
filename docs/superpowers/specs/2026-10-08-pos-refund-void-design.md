# POS Void and Refund Design

**Status:** Approved design; pending written-spec review before implementation planning  
**Date:** 8 October 2026  
**Sequence:** Phase 2, after Discount Management and before BI dashboard

## Context

The POS stores immutable order/line snapshots and fulfillment states `PROCESSING` and `COMPLETED`. It currently has no void/refund event or payment settlement ledger. QRIS is a method manually recorded by the cashier, not a verified provider payment. A BI dashboard needs void/refund amounts to distinguish gross from net sales, so those events must be persisted before implementing net-revenue metrics.

## Goals

- Preserve the original order and lines; never delete an order or rewrite its sold price/quantity snapshot.
- Record full or partial refunds and voids as append-only audited events.
- Allow Owner and Barista to record/process actions; capture actor, reason, timestamp and amounts.
- Allow void only before fulfillment is `COMPLETED` and only before any refund; completed orders use full/partial refund, not void.
- Cap cumulative refund at the remaining refundable order total after discount and tax.
- Keep refund money movement manual/external; application records the action but does not claim cash was paid back or QRIS settlement/reversal succeeded.
- Do not automatically restore inventory. A separate audited inventory adjustment records stock returned in saleable condition, if any.
- Provide stable raw event data for later BI gross/net/void/refund reporting and workbook export.

## Non-goals

- Payment provider integration, settlement/reversal API, cash drawer reconciliation or confirmation of external money movement.
- Automatic stock reversal, recipe replay, waste correction or re-opening a completed order.
- Editing or deleting prior refund events; corrections are compensating events with explicit references and audit.
- Customer identity, refund-to-original-instrument verification, fraud policy or multi-outlet access.

## User flow and rules

### Void

For a `PROCESSING` order with no refund and no prior void, an Owner or Barista can void it with a required reason. Void is a terminal financial/business event and is not an order deletion. A completed order cannot be voided. A void does not claim that payment has been returned and does not alter inventory. Orders with an existing refund cannot later be voided.

### Refund

For a `COMPLETED` order, an Owner or Barista can record a full or partial refund with a required reason. Partial refund flow selects order-line quantities (bounded by remaining refundable quantity/value) and displays the calculated amount; permit whole-order amount only when allocation is unambiguous. Full refund is the remaining refundable balance, not the original gross amount if partial refunds already exist.

Refund total across all events cannot exceed the original order total after discount/tax, less previous refunds. For line selection, allocate original order discount proportionally across lines using deterministic integer rounding and allocate tax using the original line/order snapshots; retain any rounding remainder deterministically so total allocated line-refundable value equals order total. The final authoritative amount must be nonnegative and no greater than the remaining order balance. A partial refund reduces remaining refundable quantity for selected lines; over-refund and concurrent over-refund attempts are rejected transactionally.

Every refund record includes the chosen payment-method label from the original order (CASH or QRIS) as reference only, amount and currency, required reason, actor, server `occurredAt`, whether it is full/partial and line/quantity allocation when used. It includes an explicit `recordedOnly`/manual-processing status; it does not claim money movement succeeded. If later a provider or cash reconciliation confirms refund execution, model that as a distinct future event/state rather than rewriting this record.

### Permissions

Both Owner and Barista roles can record void/refund actions for their authenticated outlet. There is no separate approval flow in this phase. Preserve actor user ID and server timestamp for accountability. Require a nonblank bounded reason and show a clear confirmation before submission. Role policy can be tightened later without schema reinterpretation.

### Inventory

No stock changes occur as a side effect of void/refund. Fulfillment completion has already consumed stock; a returned/unused ingredient is a physical stock decision. Authorized staff use the existing adjustment/waste process with reason and movement timestamp; the report can show that movement independently.

## Data model and API

Add an immutable order financial event model/table scoped to `outletId` and order. Event types include `VOID` and `REFUND`; refunds carry amount, currency, original payment method label, reason, actor and occurrence/record time, and optional child allocation rows for line ID, refunded quantity, gross amount, discount allocation, tax allocation and net refundable amount. Void stores reason and actor/time and is unique per order. Refund amounts are cumulative with transactional safeguards and stable request idempotency to protect retries. Keep order identity/snapshots and fulfillment state unchanged; do not add a fake `CANCELLED` fulfillment enum if a separate financial disposition is sufficient.

Mutations run in a serializable database transaction: load outlet-scoped order and financial events, validate eligibility and remaining balances/quantities, insert event/allocation rows, then return canonical current refund/void summary. A concurrent duplicate key with identical payload returns the existing event; reused keys with different content conflict. List/detail order reads expose additive financial summaries and event history. Owner workbook export adds a separate refund/void event sheet and keeps original order sheets unchanged except any documented additive summary columns.

The API has authenticated outlet scope and requires reason and idempotency key. Neither outlet nor actor ID is accepted from the request body. This phase records but does not independently authorize a QRIS/cash transfer: the API response explicitly indicates the refund is recorded and must be executed/verified outside the app.

## BI contract produced by this phase

- `gross sales`: original order totals for non-voided valid orders, prior to refunds.
- `refunds`: sum of recorded full/partial refund events; clearly labeled as recorded return amount, not verified disbursement.
- `net revenue`: gross sales minus recorded refunds.
- `void count` and voided value: reported separately; voided orders excluded from valid transaction count/revenue.
- AOV: net revenue divided by valid non-voided transaction count, with refund treatment disclosed. Full refunds remain in valid transaction count unless a separately named net-positive-order count is presented; do not hide denominator behavior.
- Payment method breakdown describes the cashier-recorded method, not verified settlement or refund channel.

These definitions are consumed in Phase 3, not implemented as a dashboard in this phase.

## Error handling and audit safeguards

Reject missing/blank reason, wrong outlet, unknown order, void of completed/refunded order, refund of a voided/ineligible order, amount/quantity beyond refundable balance, invalid allocations, or inconsistent currency. A conflict response should return an actionable message and latest remaining refundable balance where safe. Preserve original immutable snapshots. Never silently roll back or delete a refund event; administrative corrections use compensating audited events if a future policy permits them.

## Testing and acceptance criteria

1. `PROCESSING` order can be voided once; repeat idempotent request returns the same event. A different second void conflicts.
2. A completed order cannot be voided; a voided order cannot be refunded.
3. A completed order accepts partial refund; subsequent refund can reach but never exceed remaining order total/line quantity.
4. Full refund after partial refund returns only remaining refundable amount.
5. Deterministic discount/tax allocation sums exactly to the order's original refundable total; boundary rounding is tested.
6. Two concurrent refunds cannot jointly exceed the balance; outlet-scoped serializable transaction and idempotency protect writes.
7. Required reason, authenticated actor, server time and manual-recorded-only semantics appear in the event and response.
8. Refund/void do not mutate order lines, original totals, fulfillment snapshots or stock. Separate stock adjustment remains available.
9. Outlet isolation is tested; client cannot set actor/outlet/time or mark payment returned.
10. API list/detail and workbook export retain event history including actor-safe identifiers, UTC time and line allocations; owner authorization remains.
11. Run Prisma validation/migrations, unit/controller tests, API build, workbook tests and PostgreSQL concurrency/integration tests where available. Explicitly report unavailable database checks.

## Risks and open considerations

- Tax/accounting rules for partial returns may differ by jurisdiction; the deterministic allocation defined here is a product data rule, not tax advice.
- QRIS/CASH refund execution is external and can fail after recording. The UI and exports must never present recorded intent as confirmed settlement.
- Barista processing refunds without Owner confirmation is the selected product policy; retain actor/reason for audit and revisit based on operational risk.
- Existing completed fulfillment may already have consumed stock. No automatic stock rollback is safe.

## Self-review

- Scope distinguishes business void/refund records from fulfillment and payment settlement.
- Append-only events preserve original sale history and support later BI.
- Eligibility, totals, retries, concurrency and outlet ownership are explicit.
- Refund and inventory decisions remain separate.
- This is Phase 2; dashboard aggregation/display remains Phase 3.
