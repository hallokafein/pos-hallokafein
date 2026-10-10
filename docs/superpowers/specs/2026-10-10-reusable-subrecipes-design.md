# Reusable Subrecipes for POS Recipes

## Goal and accepted approach
A recipe may be used as a subrecipe and may also be linked to a cashier menu item. Espresso is represented once (for example, 18 g of beans per shot), can be sold directly when linked to Espresso in the menu, and can be composed into Latte. Use the accepted one-level subrecipe approach; do not add arbitrary-depth recursion in this change.

## Data model and backend behavior
- Store recipe-to-recipe quantities in an outlet-scoped `recipe_components` relation. A component references a recipe, not an inventory stock item; prepared espresso is never stocked.
- Recipe create/update validates all direct inventory lines and component recipes within the same outlet. Component recipes must be valid ingredient-only recipes using active base inventory; recipes with modifier-specific lines or nested components are rejected. Prevent self/cyclic/nested references and restrict deletion while a recipe is referenced.
- HPP and suggested menu price are calculated from direct inventory costs plus component costs.
- On order acceptance, expand the menu recipe into base inventory lines, aggregate duplicate inventory items, and persist the flattened quantity and HPP snapshot on each order line. Fulfillment decrements only those snapshotted base items, regardless of later recipe edits. Direct Espresso and Latte orders therefore both consume their actual beans, with Latte also consuming its milk.
- Keep transactional order/stock writes and existing idempotency behavior; preserve outlet isolation and old order snapshots.

## Mobile experience and contract
- The owner inventory recipe editor can add/remove a subrecipe and set its quantity, while keeping direct ingredients available. It can also create or edit a recipe linked to a sellable menu item; a recipe without a menu remains a non-sale subrecipe.
- Recipe list API data provides eligible subrecipes, component identities/quantities, and expanded HPP so the editor, cards, and price preview agree with the server.
- Create/update payloads use `components: [{recipeId, quantity}]`; existing direct-line and menu behavior stays compatible. Validation failures are shown to the user, and deleting an in-use subrecipe is blocked.

## Acceptance and verification
- API tests cover same-outlet and active/valid component validation, one-level and cycle rejection, protected deletion, expanded HPP/pricing, and flattened order snapshot/stock deduction for direct plus composed sale.
- Mobile tests verify the recipe editor sends the component contract and reflects component quantities and HPP; API client tests verify create/update request bodies.
- Validate Prisma schema and migration, run focused API tests/build, then Flutter format/analyze and focused widget/API client tests. Inspect the final API and mobile flows together for contract compatibility.
