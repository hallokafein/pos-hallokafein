import { reconcileStockMovements } from './stock-reconciliation.js';

describe('reconcileStockMovements', () => {
  const item = {
    id: 'beans',
    code: 'BEAN',
    name: 'Coffee beans',
    baseUnit: 'GRAM',
  };

  it('compares transaction snapshot quantities against actual sale movements exactly once', () => {
    const rows = reconcileStockMovements([
      {
        kind: 'SALE_CONSUMPTION',
        quantityDelta: -36,
        valueDelta: -4.32,
        inventoryItem: item,
        orderLine: {
          recipeSnapshotKnown: true,
          transactionComponents: [
            { inventoryItemId: 'beans', totalQuantity: 36 },
            { inventoryItemId: 'milk', totalQuantity: 300 },
          ],
        },
      },
    ]);
    expect(rows).toEqual([
      expect.objectContaining({
        inventoryItemId: 'beans',
        theoreticalUsage: 36,
        theoreticalComplete: true,
        unpricedActualUsage: 0,
        actualSaleConsumption: 36,
        variance: 0,
        waste: 0,
        adjustment: 0,
        receipts: 0,
        saleConsumptionValue: 4.32,
        wasteValue: 0,
        adjustmentValue: 0,
        receiptValue: 0,
        recordedMovementValue: 4.32,
      }),
    ]);
  });

  it('keeps waste, adjustments, and receipts independent from theoretical usage and sale variance', () => {
    const rows = reconcileStockMovements([
      {
        kind: 'SALE_CONSUMPTION',
        quantityDelta: -32,
        valueDelta: -3.2,
        inventoryItem: item,
        orderLine: {
          recipeSnapshotKnown: true,
          transactionComponents: [
            { inventoryItemId: 'beans', totalQuantity: 36 },
          ],
        },
      },
      {
        kind: 'WASTE',
        quantityDelta: -5,
        valueDelta: -0.5,
        inventoryItem: item,
      },
      {
        kind: 'ADJUSTMENT',
        quantityDelta: 2,
        valueDelta: 0.2,
        inventoryItem: item,
      },
      {
        kind: 'RECEIPT',
        quantityDelta: 100,
        valueDelta: 10,
        inventoryItem: item,
      },
    ]);
    expect(rows[0]).toMatchObject({
      theoreticalUsage: 36,
      actualSaleConsumption: 32,
      variance: -4,
      waste: 5,
      adjustment: 2,
      receipts: 100,
      saleConsumptionValue: 3.2,
      wasteValue: 0.5,
      adjustmentValue: 0.2,
      receiptValue: 10,
      recordedMovementValue: 13.9,
    });
  });

  it('does not fabricate a variance when legacy recipe composition is unknown', () => {
    const rows = reconcileStockMovements([
      {
        kind: 'SALE_CONSUMPTION',
        quantityDelta: -18,
        valueDelta: -2,
        inventoryItem: item,
        orderLine: { recipeSnapshotKnown: false, transactionComponents: [] },
      },
    ]);
    expect(rows[0]).toMatchObject({
      theoreticalUsage: 0,
      theoreticalComplete: false,
      unpricedActualUsage: 18,
      actualSaleConsumption: 18,
      variance: null,
    });
  });
});
