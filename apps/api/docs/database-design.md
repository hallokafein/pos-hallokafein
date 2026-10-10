# Backend PostgreSQL design — implemented v1

This design supports **multiple independent coffee shops/outlets in one PostgreSQL database**. Each outlet is a tenant whose users, menu, orders, inventory, and suppliers are isolated by the authenticated session. It is separate from the larger conceptual ERDs under `docs/design/pos-database-diagrams/`; it describes the schema currently implemented in Prisma and deployed through append-only migrations.

## Entity map

See [erd-implemented-v1.mmd](../../../docs/design/pos-database-diagrams/erd-implemented-v1.mmd) for the Mermaid ERD.

| Domain              | Tables                                               | Purpose                                                                                                         |
| ------------------- | ---------------------------------------------------- | --------------------------------------------------------------------------------------------------------------- |
| Outlet and identity | `outlets`, `users`, `auth_sessions`                  | Owner/Barista roles, password hashes, hashed session tokens, revocation/expiry.                                 |
| Catalog             | `menu_items`                                         | Outlet-owned menu, integer IDR price, availability, modifiers, category and tracked-stock flag.                 |
| Sales               | `orders`, `order_lines`, `order_status_events`       | Idempotent order, server-priced totals, immutable sold-item/modifier/recipe snapshots, fulfillment audit trail. |
| Recipe              | `recipe_lines`                                       | Base ingredient quantities per menu item and optional modifier. Units are fixed per inventory item.             |
| Inventory           | `inventory_items`, `stock_movements`                 | Current quantity/cost projections plus immutable receipt/adjustment/consumption ledger.                         |
| Procurement         | `suppliers`, `goods_receipts`, `goods_receipt_lines` | Supplier receipts, item quantities and unit costs, idempotent stock posting.                                    |

Outlet IDs are derived from the authenticated session, never accepted from request bodies. Composite foreign keys including `outlet_id` prevent rows such as recipe, receipt, order line, movement, or actor from referencing another outlet's record at the database layer. IDs and idempotency keys are outlet-scoped where applicable.

## Important invariants

- Historical order lines retain the item name, price, modifiers, recipe quantity and unit as JSON snapshots. Catalog or recipe changes do not rewrite past sales.
- Recipe and inventory quantities use `GRAM`, `MILLILITER`, or `EACH`; the API deliberately does not convert across dimensions.
- Stock receipts and adjustments update the item projection and append a ledger row in one serializable transaction. Receipt/adjustment idempotency keys prevent duplicate posting after retries.
- The weighted average unit cost is updated on receipts and explicit adjustments. It is a useful v1 estimate, not a full lot/landed-cost accounting system.
- Completing an order consumes the recipe quantities and writes stock movements in the same serializable transaction as the status change. Insufficient stock rejects the completion; repeating an already completed status does not consume stock a second time.
- Cash amount received/change, server-calculated order totals and outlet scope remain part of the order snapshot.
- The initial Owner bootstrap is one-time for an empty database. Subsequent outlets are provisioned locally by a trusted operator using the interactive CLI (`npm run outlet:create`), which creates the outlet, default catalog and first Owner atomically in PostgreSQL. Each Owner signs in in Barista mode by default; this mode distinction does not limit Inventory. Both authenticated outlet roles have the same inventory, recipe, cost/HPP, supplier and stock-ledger read/write access. Owner mode expires after 20 minutes without API or UI activity and can be locked manually. PIN unlock is rate limited. Menu catalog/pricing and staff management remain Owner-only. An Owner/user self-service or password-reset workflow is not included.

## Implemented API surface

All routes use the `/api/v1` prefix; protected routes require a bearer session. New Owners receive a unique 6–12 digit PIN at provisioning, stored as a salted scrypt hash. `OWNER_MODE_PIN` is a temporary server-side compatibility fallback for older Owner records without a PIN hash; on successful unlock, that Owner's PIN is migrated to their own hash. Remove the legacy variable after all existing Owners have unlocked/migrated. No outlet-provisioning HTTP endpoint or client-held provisioning secret is used.

| Method                 | Route                                               | Access                            | Function                                                                                                         |
| ---------------------- | --------------------------------------------------- | --------------------------------- | ---------------------------------------------------------------------------------------------------------------- |
| `POST`                 | `/auth/bootstrap`                                   | Bootstrap secret, once            | Create the initial outlet, Owner and default catalog in an empty database.                                       |
| `POST`                 | `/auth/login`                                       | Public, rate limited              | Login once; starts in Barista view even for an Owner account.                                                    |
| `POST`                 | `/auth/owner-mode/unlock`                           | Authenticated, rate limited       | Verify Owner PIN and unlock Owner API access for 20 minutes of inactivity.                                       |
| `POST`                 | `/auth/owner-mode/activity`                         | Owner mode                        | Renew the 20-minute idle window after user activity.                                                             |
| `POST`                 | `/auth/owner-mode/lock`                             | Authenticated                     | Lock Owner mode and return to restricted Barista access.                                                         |
| `GET`                  | `/auth/session`                                     | Authenticated                     | Restore session identity.                                                                                        |
| `POST`                 | `/auth/logout`                                      | Authenticated                     | Revoke session.                                                                                                  |
| `GET`                  | `/auth/staff`                                       | Owner                             | List staff accounts in the current outlet.                                                                       |
| `POST`                 | `/auth/staff`                                       | Owner                             | Create Barista in the current outlet.                                                                            |
| `PATCH`                | `/auth/staff/:id`                                   | Owner                             | Deactivate Barista and revoke their sessions.                                                                    |
| `GET`, `POST`, `PATCH` | `/menu...`                                          | Read: authenticated; write: Owner | Menu catalog, price/modifier and availability.                                                                   |
| `GET`, `POST`, `PATCH` | `/orders...`                                        | Authenticated                     | Create idempotent server-priced order, list/cursor page, update fulfillment.                                     |
| `GET`, `POST`, `PATCH` | `/inventory/items...`                               | Authenticated (Owner and Barista) | Read/create/update stock items; both roles can set reorder levels and other inventory fields.                    |
| `POST`                 | `/inventory/items/:id/adjustments`                  | Authenticated (Owner and Barista) | Idempotent stock adjustment with reason.                                                                         |
| `GET`                  | `/inventory/movements`                              | Authenticated (Owner and Barista) | Read the same stock ledger and cost details.                                                                     |
| `GET`, `POST`          | `/suppliers`                                        | Authenticated (Owner and Barista) | Read full supplier details and create suppliers.                                                                 |
| `POST`                 | `/inventory/receipts`, `/inventory/receipts/manual` | Authenticated (Owner and Barista) | Record and post supplier/manual receipt atomically.                                                              |
| `GET`, `POST`, `PATCH` | `/inventory/recipes...`                             | Authenticated (Owner and Barista) | Read, create and update recipes with shared ingredient cost/HPP data.                                            |
| `PUT`                  | `/menu/:code/recipe`                                | Authenticated (Owner and Barista) | Replace a menu-linked inventory recipe. This Inventory route is distinct from Owner-only menu and price editing. |

Barista staff management is currently API-only; the Flutter Owner screen for staff management still needs implementation.

## Operator CLI: register an outlet and its first Owner

Run provisioning only from a trusted machine that can access the PostgreSQL database. The CLI uses the API's `DATABASE_URL` and writes directly through Prisma; **the API server does not need to be running**. Configure that connection in `apps/api/.env.local` (recommended) or `apps/api/.env`, then apply migrations before creating outlets:

```powershell
npm run db:deploy
npm run outlet:create --workspace @hallo-kafein/api
```

Or from `apps/api` run `npm run outlet:create`. The CLI first verifies that PostgreSQL accepts a connection and that the schema exists, before asking for credentials. If it reports rejected database credentials, check the PostgreSQL username/password in `.env.local`/`.env`; if it reports a missing schema, run `npm run db:deploy`. It then prompts for the outlet name, Owner name/email, password and Owner PIN. Password and PIN are typed without echo and each is confirmed; input must be entered in an interactive terminal. Password length is 12–128 characters, PIN is 6–12 digits, email must be valid and unused, and names must be 2–120 characters. The transaction creates the outlet, default catalog and Owner together. A duplicate email or any failure rolls back the new outlet/catalog; success prints outlet name/ID and Owner name/email/ID, never credentials. Deliver the Owner credentials through a secure channel. The new Owner logs in through the existing app and their session determines their outlet.

For production, use a dedicated least-privilege database account, protect the operator workstation and `.env.local`, and keep database credentials out of source control and command-line arguments. Never put database credentials, Owner passwords/PINs or a provisioning secret in Flutter/Android. This local CLI replaces the previously considered remote outlet provisioning endpoint; the only unauthenticated setup route is the one-time bootstrap for an empty database.

## Operator CLI: deactivate a disposable test user

Use the test-user CLI only with a disposable local/dev database whose PostgreSQL database name ends with `_test` or `_dev`. The command refuses other names before looking up user data. It does not hard-delete an account, outlet, order, refund/void, inventory, or audit record.

From the repository root in PowerShell or a local terminal:

```powershell
npm run user:deactivate:test
```

The CLI loads `DATABASE_URL` from process environment or `apps/api/.env.local` / `apps/api/.env`. It prints the database name and a target preview (name, email, role, outlet, active status and session count). Preview is the default. To proceed, type the exact confirmation `NONAKTIFKAN <normalized-email>`; otherwise it exits without mutation. On confirmation, it atomically sets `users.is_active = false` and revokes that user's sessions. All business/audit history is preserved. It refuses to deactivate the last active Owner of an outlet. There is no force or hard-delete option. Never use this against a production database.

## Migration workflow

Never edit a migration that might already have been applied. The existing POS/catalog and inventory migrations stay intact; per-Owner PIN hashes are added by the append-only `20261004100000_owner_pin_hash` migration.

```powershell
npm run db:generate
npm run db:deploy
npm run build:api
npm run test:api
```

For schema verification/integration, use a dedicated disposable PostgreSQL test database and `POSTGRES_TEST_DATABASE_URL` as described in the repository README. Integration tests create/drop random schemas; **never point them to a production database**.

## Backups and restore

Use managed PostgreSQL automated backups / point-in-time recovery where available. For a self-managed local or VPS database, schedule encrypted `pg_dump` backups, store a copy outside the database host, monitor failures, and periodically test restore into a separate disposable database. Do not include `.env`, database URLs or credentials in backups shared with developers. Restore verification is an operations task and must not be tested against the production database.

## Payment recording, void, and refund policy

Current checkout accepts `CASH` or `QRIS` as the cashier-recorded tender label. QRIS is **not** verified against a provider, acquiring bank, or settlement report; the app must not present this field or its report totals as proof that funds settled. Cashiers should verify the transfer in the merchant/acquirer app outside this POS before handing over an order. Integration and automated reconciliation are future work.

Recommended next-stage model: keep fulfillment (`PROCESSING` / `COMPLETED`) separate from payment state (`UNPAID`, `RECORDED_UNVERIFIED`, `PAID_VERIFIED`, `PARTIALLY_REFUNDED`, `REFUNDED`) and append immutable payment/refund/void events with actor, timestamp, reason, amount, tender, and external reference. Never delete or rewrite the original sale. Void an unpaid order before preparation with a required reason; after preparation begins, require Owner approval and record an inventory adjustment only for stock actually returned. For paid orders, create a full/partial refund record tied to the original tender; for QRIS, record the operator-confirmed refund and acquirer reference, and do not mark it successful until verified externally. Use idempotency and concurrency checks to prevent duplicate refunds, and report net sales as paid sales less successful refunds (voids excluded). This is a recommendation, not implemented functionality.

Pricing currently applies a hardcoded provisional 11% rate to subtotal after discount and no service charge. Keep 11% as the requested temporary app policy, but do not assume this is legally the right tax for every cafe: Indonesian restaurant food/drink may fall under local PBJT rather than central PPN, and PBJT rates are set by the applicable local regulation. Confirm the outlet's location, business classification, current local ordinance, and tax treatment with the local Bapenda/accountant before issuing compliant tax receipts; make the tax name/rate configurable by outlet before production accounting use. See [DJP: PPN vs pajak restoran](https://www.pajak.go.id/id/artikel/yuk-kenali-perbedaan-ppn-dan-pajak-restoran) and [UU 1/2022 (HKPD), including PBJT](https://peraturan.go.id/files/uu1-2022bt.pdf).

## Explicit v1 limitations

This schema is an implementable POS/inventory foundation, not a complete accounting/ERP model. It does not yet implement cash-drawer reconciliation, multi-tender/payment gateway settlement, payment verification, refunds/voids, purchase orders, expiring lots/FEFO, inventory reservations, full audit of every menu edit, versioned recipe history, formula-tested accounting policies, forecasting/ML, or in-app staff administration. Production secret management, secure HTTPS deployment, hosting and backup configuration remain operations tasks.
