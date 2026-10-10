# POS Discount Management Design

**Status:** Approved design; pending written-spec review before implementation planning  
**Date:** 8 October 2026  
**Sequence:** Phase 1 of the Discount → Refund/Void → BI program

## Context and current state

Hallo.Kafein POS already computes a fixed 0% discount in Flutter and the API; tax is 11% after discount. Orders already snapshot subtotal, discount, tax, total and order-line name/price/quantity. Checkout can be used offline today. Inventory and reports are separate primary destinations, and Owner inventory functions are presented inside the Inventory experience. The product already has owner-mode authorization and outlet-scoped server data.

The requested dashboard includes promotion performance, so discount use needs an auditable, stable source before that BI phase. This phase adds managed reusable presets and server-authoritative validation, but does not build discount analytics.

## Goals

- Let an Owner manage outlet-local discount presets from a new **Diskon** tab inside the existing Inventory screen; do not add a new primary/mobile bottom-navigation destination.
- Let an Owner or Barista choose one active preset during online checkout.
- Support percentage and fixed-IDR discounts, a required validity window, no usage quota, and no stacking.
- Compute discount against subtotal before tax, cap at subtotal, and calculate tax after discount.
- Persist an immutable order-time snapshot identifying the preset and calculation inputs/results needed for future promo analysis.
- Have the server validate preset status, validity, outlet ownership, input amount and final prices. Keep retry/idempotency behavior safe.
- Preserve offline checkout for orders with no discount; a discounted order must not be submitted/accepted offline.
- Document the change in user/technical documentation and in the program roadmap.

## Non-goals

- Buy-X-get-Y, minimum-spend/category/item constraints, coupons, customer targeting, quotas, stacking, scheduled day-of-week/hour rules, or arbitrary manual discount override.
- Refund/void workflows (Phase 2).
- BI charts or discount-performance dashboard (Phase 3).
- Payment-provider integrations or settlement verification.
- Rewriting offline checkout or preventing all order entry while offline.

## User experience and authorization

### Inventory — Diskon tab

Add a tab within Inventory for discount administration. It appears only to an authenticated Owner with active Owner mode; Barista must not see management or mutate these presets. The screen lists active, scheduled, expired, and archived presets with name, type/value and validity. Owner can create/edit a preset and activate/archive it. Used presets cannot be hard-deleted. Changes to a preset affect future order validations only; already saved order snapshots never change. Historical preset edits should be limited to descriptive correction and safe lifecycle changes; changing amount/type/date after the preset has been used is prohibited, and the Owner creates a new preset instead.

Fields: `name`, `type` (PERCENT or FIXED_AMOUNT), `value` (whole percentage points 1–100 or nonnegative integer IDR), `startsAt`, `endsAt`, `isActive`, timestamps and outlet ownership. Require `startsAt < endsAt`. Store absolute times; the interface displays/accepts local outlet time and identifies the outlet timezone. A preset is selectable only when active and `startsAt <= order event time < endsAt`.

### Checkout

Owner and Barista can select at most one server-listed active preset. Display the discount name, rule, computed IDR amount, discounted subtotal, resulting tax and final total before confirmation. Recalculate when cart lines/quantity change and before submit. Clear or force reselection if cart changes invalidate a server quote. Do not send a trusted client discount amount as authoritative.

Discount application requires a server connection. If offline, the control is disabled with a clear explanation; an existing order without discount can still follow the established offline queue flow. On losing connectivity after selection, do not accept an order with a preset unless an online server validation/creation succeeds; preserve the cart and explain the failure.

### Roles

- Owner with active Owner mode: manage presets and apply an active preset.
- Barista: read eligible presets and apply one at checkout; cannot create/edit/archive.
- API derives outlet from authenticated session, not request body. Management endpoints are OwnerGuard-protected; checkout validation is authenticated for both roles.

## Calculation and API authority

Calculation contract:

1. Server resolves current eligible active outlet preset using an authoritative timestamp and applies it to the order.
2. For PERCENT, calculate `roundHalfUp(subtotal * percent / 100)` in integer IDR arithmetic. For FIXED_AMOUNT, discount equals the configured IDR amount.
3. Clamp a discount value greater than subtotal to subtotal (never negative subtotal); the preset list/editor should communicate this cap.
4. Compute tax at 11% using the existing integer rounding policy on `subtotal - discount`.
5. Total is `subtotal - discount + tax`; service charge remains zero under current checkout policy. Validate every supplied legacy snapshot against the server calculation.
6. Validate integer ranges against the existing supported IDR limit. Reject invalid preset identifiers, inactive/out-of-window presets, cross-outlet identifiers, altered discount values, or totals that do not match server calculation.

No separate price quote cache is required for Phase 1. The order create endpoint resolves the preset and computes all amounts within the existing authoritative server path. The preset snapshot in order data includes preset stable ID, name, type, configured value, applied discount amount, and relevant validity/calculation timestamp. For old orders, absent discount snapshot is represented explicitly as legacy/no managed preset; do not infer a preset from `discountAmount`.

**Offline clarification:** The user confirmed discounted orders cannot be offline. `createdAt` remains the order's existing device event time, but acceptance occurs only online; validity checks must reject unreasonable future event times. The API captures server receipt time per the separate BI timestamp foundation spec. For the initial discount phase, validate active-window status at server acceptance time to prevent a client clock from extending a promotion; record order event and server acceptance times so later audit can explain differences. A later extension can define signed offline authorization if the product explicitly requires it.

## Persistence and compatibility

Add an outlet-scoped discount preset model and a database representation for immutable per-order discount snapshot (use existing integer `discountAmount` for the computed amount and an additive JSON snapshot or normalized FK-plus-snapshot fields following project Prisma conventions). The design expects the original preset record to remain archived rather than deleted. Referential design must preserve order snapshot even if preset is later archived; reports cannot rely on a live mutable preset row to reconstruct historical terms.

Older clients may continue creating orders without a preset using the existing zero-discount behavior. API permits this; it ignores client attempts to invent a managed preset or alter the computed discount. Schema migration is additive. Workbook export adds preset identity/type/value snapshot to Orders (one row per order) and retains existing amount columns; imports must preserve existing order history as immutable. Update export format/version metadata according to current workbook compatibility policy.

## Error handling

- Management validation errors explain invalid type/value, duplicate/blank name policy, invalid/ambiguous local time, and end-before-start.
- Checkout validation errors are actionable: promotion unavailable/expired, network required, cart changed, or calculation mismatch. Do not silently drop a selected discount and charge a different amount.
- If server rejects create, retain cart and selected intent for retry only if still eligible; refetch/revalidate preset before retry. Idempotent retry with the same order key must return the original accepted price/snapshot and not recalculate against a changed preset.
- All management writes and order creation are outlet-scoped. Never expose another outlet's presets.

## Data flow

1. Owner creates a preset in Inventory → Diskon; API validates and stores it for the authenticated outlet.
2. Checkout fetches currently active presets from the same outlet.
3. Cashier chooses one; UI previews amounts for usability but treats the server result as authoritative.
4. Online order creation sends the selected preset ID and normal cart/order data; it does not set a trusted discount amount.
5. API validates preset eligibility, calculates discount/tax/total, stores the order plus immutable snapshot and idempotency record, and returns canonical order amounts.
6. Order list and workbook export preserve the same snapshot for future BI.

## Testing and acceptance criteria

- Owner can list/create/edit/archive presets; Barista cannot mutate them and cannot access the management tab.
- Both roles can list/select an eligible preset at checkout; inactive, expired, not-yet-started, cross-outlet or unknown presets are rejected.
- Percentage and fixed-amount calculations match integer IDR round-half-up, subtotal cap, 11% tax-after-discount and final total boundaries.
- Discounted checkout is rejected while offline; no-discount offline checkout remains unchanged.
- Manipulated client amount/tax/total is rejected; client cannot create a preset snapshot by supplying arbitrary data.
- Idempotent retry returns exactly the originally persisted discount and snapshot even if preset is later edited/archived.
- New order snapshot includes all fields needed for promo performance; old orders remain identifiable as legacy/no-managed-preset.
- Outlet isolation, owner authorization, workbook export/import immutability, and existing cash/QRIS behavior remain intact.
- Run Prisma validation/generation, migration tests where PostgreSQL is available, API tests/build, Flutter analyze, checkout/inventory widget tests, and workbook tests. Report unavailable PostgreSQL verification explicitly.

## Risks and decisions

- Preset schedule editing and DST/nonexistent local times are easy to misinterpret: use a validated IANA timezone, store UTC instants, require an explicit chosen local offset in ambiguous DST windows, and display timezone in editor.
- An order accepted just before expiry but committed just after needs a single server-derived acceptance time. Capture it once and use that same value for eligibility and persisted timestamp.
- Tax interpretation for discounts is defined here as tax after discount; accounting/regulatory review is outside this product design.
- This feature is not payment settlement, coupon redemption or customer-specific promotion management.

## Self-review

- Inventory tab placement honors the user preference and avoids crowding the primary mobile navigation.
- Owner administration, shared cashier use and server-side enforcement are separated.
- Online-only discounted checkout is explicit and does not break no-discount offline checkout.
- Order-time snapshot prevents mutable preset records from rewriting BI history.
- The discount work is a bounded first phase; refunds and dashboards are covered by separate designs.
