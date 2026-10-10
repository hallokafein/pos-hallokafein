# Recipe and Cashier Menu Category Design

**Date:** 2026-10-09  
**Status:** Approved for implementation  
**Scope:** Flutter POS recipe editor, inventory recipe API, and tests

## Goal

Let both Owner and Barista assign or edit a category while creating/editing a recipe, and have the linked menu item immediately use that same category in cashier menu filters. A recipe linked to a menu does not have a separate category: the canonical value is the existing `MenuItem.category` field.

## Behavior and data flow

- Add a free-text category input to `InventoryRecipeEditor` and its draft model.
- When linked to an existing menu, initialize from that menu's current category. When creating a new menu, initialize to the existing default category (`Menu`) or allow the user to enter one.
- Include the category in create/update recipe requests. The API validates a non-empty trimmed value and its existing 80-character menu-category bound.
- In the same database transaction as recipe create/update, persist the category to the linked menu item. For automatic menu creation, create the menu using the provided category rather than a hard-coded value.
- The category edit is available to OWNER and BARISTA. Existing pricing rules remain unchanged: Barista cannot set price or margin; Owner pricing controls remain Owner-only.
- Existing cashier catalog already reads `Product.category`; refreshing menu after a successful recipe save makes the value available to cashier category chips/filter. Existing order snapshots continue recording the category at sale time.
- Standalone recipes without a linked menu can hold the editor draft category only if they are subsequently linked/created as a menu; do not add a separate recipe-category schema.

## Validation and error handling

- Reject empty/whitespace-only categories and categories longer than 80 characters on the API DTO; trim before persistence.
- Failed API writes surface through the existing recipe-save error path and must not be shown as successful.
- Keep menu category and linked recipe editing atomic in a single service transaction.

## Acceptance criteria

1. Existing linked menu category is prefilled when its recipe is edited.
2. Both roles can enter and save a category with a linked recipe.
3. Create and update API payloads carry `category`; server persists it to `MenuItem.category`.
4. Automatically created menu uses the entered category, not a fixed `Menu` category.
5. Subsequent menu fetch/cashier model reflects the saved category and uses it for category filtering.
6. Owner price/margin authorization remains unchanged; a Barista request cannot set target margin.
7. DTO/service tests cover trimming, blank/oversized category rejection, and linked-menu persistence.
8. Focused mobile widget tests cover prefill, saving, and the expected API payload for Barista and Owner.

## Out of scope

- A separate category table, taxonomy management, or recipe-only category field.
- Changes to inventory ingredient categories.
- Changing menu category filters or historical order category snapshots.
