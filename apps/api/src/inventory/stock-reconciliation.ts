export type StockMovementForReconciliation = {
  kind: 'RECEIPT' | 'ADJUSTMENT' | 'SALE_CONSUMPTION' | 'WASTE';
  quantityDelta: number | { toNumber(): number };
  valueDelta: number | { toNumber(): number };
  inventoryItem: { id: string; code: string; name: string; baseUnit: string };
  orderLine?: {
    recipeSnapshotKnown: boolean;
    transactionComponents: Array<{
      inventoryItemId: string | null;
      totalQuantity: number | { toNumber(): number };
    }>;
  } | null;
};

export type StockReconciliationRow = {
  inventoryItemId: string;
  code: string;
  name: string;
  unit: string;
  theoreticalUsage: number;
  theoreticalComplete: boolean;
  unpricedActualUsage: number;
  actualSaleConsumption: number;
  variance: number | null;
  waste: number;
  adjustment: number;
  receipts: number;
  saleConsumptionValue: number;
  wasteValue: number;
  adjustmentValue: number;
  receiptValue: number;
  recordedMovementValue: number;
};

const numberOf = (value: number | { toNumber(): number }): number =>
  typeof value === 'number' ? value : value.toNumber();

export function reconcileStockMovements(
  movements: StockMovementForReconciliation[],
): StockReconciliationRow[] {
  const rows = new Map<string, StockReconciliationRow>();
  for (const movement of movements) {
    const item = movement.inventoryItem;
    const row = rows.get(item.id) ?? {
      inventoryItemId: item.id,
      code: item.code,
      name: item.name,
      unit: item.baseUnit,
      theoreticalUsage: 0,
      theoreticalComplete: true,
      unpricedActualUsage: 0,
      actualSaleConsumption: 0,
      variance: null,
      waste: 0,
      adjustment: 0,
      receipts: 0,
      saleConsumptionValue: 0,
      wasteValue: 0,
      adjustmentValue: 0,
      receiptValue: 0,
      recordedMovementValue: 0,
    };
    const quantity = numberOf(movement.quantityDelta);
    row.recordedMovementValue += Math.abs(numberOf(movement.valueDelta));

    switch (movement.kind) {
      case 'SALE_CONSUMPTION': {
        row.saleConsumptionValue += Math.abs(numberOf(movement.valueDelta));
        row.actualSaleConsumption += Math.abs(quantity);
        if (!movement.orderLine?.recipeSnapshotKnown) {
          row.theoreticalComplete = false;
          row.unpricedActualUsage += Math.abs(quantity);
        } else {
          row.theoreticalUsage += movement.orderLine.transactionComponents
            .filter((component) => component.inventoryItemId === item.id)
            .reduce(
              (sum, component) => sum + numberOf(component.totalQuantity),
              0,
            );
        }
        break;
      }
      case 'WASTE':
        row.waste += Math.abs(quantity);
        row.wasteValue += Math.abs(numberOf(movement.valueDelta));
        break;
      case 'ADJUSTMENT':
        row.adjustment += quantity;
        row.adjustmentValue += numberOf(movement.valueDelta);
        break;
      case 'RECEIPT':
        row.receipts += quantity;
        row.receiptValue += Math.abs(numberOf(movement.valueDelta));
        break;
    }
    rows.set(item.id, row);
  }

  return [...rows.values()]
    .map((row) => ({
      ...row,
      variance: row.theoreticalComplete
        ? row.actualSaleConsumption - row.theoreticalUsage
        : null,
    }))
    .sort((left, right) => left.code.localeCompare(right.code));
}
