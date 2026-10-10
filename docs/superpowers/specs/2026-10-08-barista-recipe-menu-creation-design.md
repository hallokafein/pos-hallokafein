# Barista Recipe-Linked Menu Creation

## Goal
Allow a Barista to create a new active cashier menu item while saving an inventory recipe, without granting general menu-management or price-setting permission.

## Scope and behavior
- Owner behavior remains unchanged: creating a recipe without a selected menu creates a menu item, and Owner may set the target margin.
- Barista may also create a recipe without selecting an existing menu. The API creates and links an active menu item in the same transactional flow.
- Barista-created menus use the server's default fixed target margin of 60%; clients must not supply `targetMarginPercent` for Barista requests.
- Existing-menu recipe linking remains available to Barista.
- General menu creation/update endpoints remain Owner-only.
- HPP must be positive and is calculated from validated inventory recipe lines and server inventory unit costs, as for existing automatic menu creation.

## API and mobile changes
- On recipe create, permit `createMenu: true` for either OWNER or BARISTA; enforce the fixed 60% target margin for BARISTA server-side.
- Preserve Owner-only authorization for explicitly setting `targetMarginPercent`.
- On recipe update, a Barista may request automatic menu creation for an unlinked recipe; the API uses the fixed 60% margin and never trusts a client-supplied margin.
- In the mobile recipe editor, allow a Barista to select “Buat menu baru otomatis” and add new menu creation helper text, but keep the margin slider and price controls Owner-only.
- Send `createMenu: true` for Barista automatic creation while omitting `targetMarginPercent`; do not change existing menu endpoint permissions.

## Validation and tests
- API tests prove Barista recipe creation with `createMenu` links a newly created active menu at 60% margin, rejects Barista-supplied target margins, and does not weaken general menu endpoint authorization.
- Mobile widget tests prove Barista sees the automatic-menu choice but not pricing controls, can save with positive-cost ingredients, and sends the expected payload.
- Owner recipe creation/pricing tests remain unchanged and passing.
- Run API lint, build and tests plus Flutter analysis and full tests.
