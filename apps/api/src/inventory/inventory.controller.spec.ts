import { jest } from '@jest/globals';
import { BadRequestException } from '@nestjs/common';
import { InventoryController } from './inventory.controller.js';
import { InventoryService } from './inventory.service.js';
import { AuthGuard } from '../auth/auth.guard.js';
import { OwnerGuard } from '../auth/owner.guard.js';
import type { AuthenticatedRequest } from '../auth/auth.guard.js';

const requestFor = (role: string, outletId = 'outlet-1', userId = 'user-1') =>
  ({ identity: { role, outletId, userId } }) as AuthenticatedRequest;

describe('InventoryController', () => {
  const inventory = {
    listDiscountPresets: jest.fn<(...args: never[]) => Promise<unknown>>(),
    createDiscountPreset: jest.fn(),
    updateDiscountPreset: jest.fn(),
    archiveDiscountPreset: jest.fn(),
    listItems: jest.fn<(...args: never[]) => Promise<unknown>>(),
    createItem: jest.fn(),
    adjustStock: jest.fn(),
    listMovements: jest.fn(),
    listSuppliers: jest.fn(),
    createSupplier: jest.fn(),
    receiveGoods: jest.fn(),
    receiveManualStock: jest.fn(),
    listRecipes: jest.fn(),
    updateItem: jest.fn(),
    deactivateItem: jest.fn(),
    replaceRecipe: jest.fn(),
    createRecipe: jest.fn(),
    updateRecipe: jest.fn(),
    deleteRecipe: jest.fn(),
    deleteItem: jest.fn(),
    listMonthlyStocktakes: jest.fn(),
    createMonthlyStocktake: jest.fn(),
    updateMonthlyStocktakeCount: jest.fn(),
    approveMonthlyStocktake: jest.fn(),
    reopenMonthlyStocktake: jest.fn(),
    getMonthlyCogsReport: jest.fn(),
  };
  const controller = new InventoryController(
    inventory as unknown as InventoryService,
  );

  beforeEach(() => jest.clearAllMocks());

  it('requires authentication while allowing both outlet roles to use inventory routes', () => {
    const guards = Reflect.getMetadata(
      '__guards__',
      InventoryController,
    ) as unknown[];
    expect(guards).toEqual([AuthGuard]);
    for (const method of [
      'createItem',
      'adjustStock',
      'createSupplier',
      'receiveGoods',
      'receiveManualStock',
      'createRecipe',
      'updateRecipe',
      'replaceRecipe',
      'updateItem',
      'archiveItem',
      'deleteItem',
      'deleteRecipe',
    ]) {
      const handler = InventoryController.prototype[
        method as keyof InventoryController
      ] as object;
      expect(Reflect.getMetadata('__guards__', handler)).toBeUndefined();
    }
  });

  it('scopes preset operations to the authenticated outlet and applies owner guard to mutations', async () => {
    inventory.listDiscountPresets.mockResolvedValue([] as never);
    await controller.listDiscountPresets(requestFor('BARISTA'));
    expect(inventory.listDiscountPresets).toHaveBeenCalledWith('outlet-1');
    const input = { name: 'Sale', type: 'PERCENT', value: 10 };
    controller.createDiscountPreset(requestFor('OWNER'), input as never);
    controller.updateDiscountPreset(
      requestFor('OWNER'),
      'preset-1',
      input as never,
    );
    controller.archiveDiscountPreset(requestFor('OWNER'), 'preset-1');
    expect(inventory.createDiscountPreset).toHaveBeenCalledWith(
      'outlet-1',
      input,
    );
    expect(inventory.updateDiscountPreset).toHaveBeenCalledWith(
      'outlet-1',
      'preset-1',
      input,
    );
    expect(inventory.archiveDiscountPreset).toHaveBeenCalledWith(
      'outlet-1',
      'preset-1',
    );
    expect(
      Reflect.getMetadata(
        '__guards__',
        InventoryController.prototype.createDiscountPreset,
      ),
    ).toHaveLength(1);
    expect(
      Reflect.getMetadata(
        '__guards__',
        InventoryController.prototype.updateDiscountPreset,
      ),
    ).toHaveLength(1);
    expect(
      Reflect.getMetadata(
        '__guards__',
        InventoryController.prototype.archiveDiscountPreset,
      ),
    ).toHaveLength(1);
  });

  it('deletes inventory entities using the authenticated outlet scope', () => {
    controller.deleteItem(requestFor('BARISTA'), 'beans');
    controller.deleteRecipe(requestFor('OWNER'), 'recipe-1');
    expect(inventory.deleteItem).toHaveBeenCalledWith('outlet-1', 'beans');
    expect(inventory.deleteRecipe).toHaveBeenCalledWith('outlet-1', 'recipe-1');
  });

  it('archives an inventory item using the authenticated outlet scope', () => {
    controller.archiveItem(requestFor('OWNER'), 'beans');
    expect(inventory.deactivateItem).toHaveBeenCalledWith('outlet-1', 'beans');
  });

  it('returns the same recipe cost data to both outlet roles', async () => {
    inventory.listRecipes.mockResolvedValue([{ code: 'latte' }] as never);
    await expect(
      controller.listRecipes(requestFor('BARISTA')),
    ).resolves.toEqual([{ code: 'latte' }]);
    expect(inventory.listRecipes).toHaveBeenCalledWith('outlet-1');

    await controller.listRecipes(requestFor('OWNER'));
    expect(inventory.listRecipes).toHaveBeenLastCalledWith('outlet-1');
  });

  it('passes trusted outlet and actor identity when either role creates an item', () => {
    const input = { name: 'Susu', baseUnit: 'MILLILITER' };
    controller.createItem(requestFor('OWNER'), input as never);
    controller.createItem(
      requestFor('BARISTA', 'outlet-1', 'barista-1'),
      input as never,
    );
    expect(inventory.createItem).toHaveBeenNthCalledWith(
      1,
      'outlet-1',
      'user-1',
      input,
    );
    expect(inventory.createItem).toHaveBeenNthCalledWith(
      2,
      'outlet-1',
      'barista-1',
      input,
    );
  });

  it('returns the same inventory cost fields to both outlet roles', async () => {
    inventory.listItems.mockResolvedValue([
      { id: 'beans', onHand: 1000, averageUnitCost: 3 },
    ] as never);
    await expect(controller.listItems(requestFor('BARISTA'))).resolves.toEqual([
      { id: 'beans', onHand: 1000, averageUnitCost: 3 },
    ]);
    expect(inventory.listItems).toHaveBeenCalledWith('outlet-1');
    await controller.listItems(requestFor('OWNER'));
    expect(inventory.listItems).toHaveBeenLastCalledWith('outlet-1');
  });

  it('passes trusted actor and outlet identity when either role records a supplier receipt', () => {
    const input = {
      idempotencyKey: 'receipt-test-0001',
      supplierId: 'supplier-1',
      lines: [{ inventoryItemId: 'item-1', quantity: 1, unitCost: 5000 }],
    };
    controller.receiveGoods(requestFor('OWNER'), input);
    controller.receiveGoods(
      requestFor('BARISTA', 'outlet-1', 'barista-1'),
      input,
    );
    expect(inventory.receiveGoods).toHaveBeenNthCalledWith(
      1,
      'outlet-1',
      'user-1',
      input,
    );
    expect(inventory.receiveGoods).toHaveBeenNthCalledWith(
      2,
      'outlet-1',
      'barista-1',
      input,
    );
  });

  it('routes a manual receipt with trusted outlet and actor identity for either role', () => {
    const input = {
      idempotencyKey: 'manual-test-0001',
      reference: 'counter purchase',
      lines: [{ inventoryItemId: 'item-1', quantity: 2, totalCost: 10000 }],
    };
    controller.receiveManualStock(requestFor('OWNER'), input);
    controller.receiveManualStock(
      requestFor('BARISTA', 'outlet-1', 'barista-1'),
      input,
    );
    expect(inventory.receiveManualStock).toHaveBeenNthCalledWith(
      1,
      'outlet-1',
      'user-1',
      input,
    );
    expect(inventory.receiveManualStock).toHaveBeenNthCalledWith(
      2,
      'outlet-1',
      'barista-1',
      input,
    );
  });

  it('passes validated movement date and item filters to the service', () => {
    controller.listMovements(
      requestFor('BARISTA'),
      'item-1',
      '2026-01-01T00:00:00.000Z',
      '2026-01-08T00:00:00.000Z',
    );
    expect(inventory.listMovements).toHaveBeenCalledWith(
      'outlet-1',
      'item-1',
      new Date('2026-01-01T00:00:00.000Z'),
      new Date('2026-01-08T00:00:00.000Z'),
    );
  });

  it('rejects invalid or reversed movement date ranges', () => {
    expect(() =>
      controller.listMovements(
        requestFor('OWNER'),
        undefined,
        'not-a-date',
        undefined,
      ),
    ).toThrow(BadRequestException);
    expect(() =>
      controller.listMovements(
        requestFor('OWNER'),
        undefined,
        '2026-01-08T00:00:00.000Z',
        '2026-01-01T00:00:00.000Z',
      ),
    ).toThrow(BadRequestException);
    expect(inventory.listMovements).not.toHaveBeenCalled();
  });

  it('scopes monthly stocktake routes to the authenticated outlet and guards approval/reopen', () => {
    const count = { physicalQuantity: 0, note: 'counted zero' };
    const reopen = { reason: 'Corrected physical count' };
    controller.listStocktakes(requestFor('BARISTA'));
    controller.createStocktake(requestFor('BARISTA'), { periodKey: '2026-09' } as never);
    controller.updateStocktakeCount(requestFor('BARISTA'), 'take-1', 'item-1', count as never);
    controller.approveStocktake(requestFor('OWNER'), 'take-1');
    controller.reopenStocktake(requestFor('OWNER'), 'take-1', reopen as never);
    controller.getStocktakeReport(requestFor('BARISTA'), '2026-09');

    expect(inventory.listMonthlyStocktakes).toHaveBeenCalledWith('outlet-1');
    expect(inventory.createMonthlyStocktake).toHaveBeenCalledWith('outlet-1', 'user-1', { periodKey: '2026-09' });
    expect(inventory.updateMonthlyStocktakeCount).toHaveBeenCalledWith('outlet-1', 'user-1', 'take-1', 'item-1', count);
    expect(inventory.approveMonthlyStocktake).toHaveBeenCalledWith('outlet-1', 'user-1', 'take-1');
    expect(inventory.reopenMonthlyStocktake).toHaveBeenCalledWith('outlet-1', 'user-1', 'take-1', reopen);
    expect(inventory.getMonthlyCogsReport).toHaveBeenCalledWith('outlet-1', '2026-09');
    expect(Reflect.getMetadata('__guards__', InventoryController.prototype.approveStocktake)).toEqual([OwnerGuard]);
    expect(Reflect.getMetadata('__guards__', InventoryController.prototype.reopenStocktake)).toEqual([OwnerGuard]);
  });

  it('returns matching movement and supplier details for both inventory roles', () => {
    controller.listMovements(requestFor('BARISTA'));
    controller.listSuppliers(requestFor('BARISTA'));
    controller.listMovements(requestFor('OWNER'));
    controller.listSuppliers(requestFor('OWNER'));
    expect(inventory.listMovements).toHaveBeenNthCalledWith(
      1,
      'outlet-1',
      undefined,
      undefined,
      undefined,
    );
    expect(inventory.listSuppliers).toHaveBeenNthCalledWith(1, 'outlet-1');
    expect(inventory.listMovements).toHaveBeenNthCalledWith(
      2,
      'outlet-1',
      undefined,
      undefined,
      undefined,
    );
    expect(inventory.listSuppliers).toHaveBeenNthCalledWith(2, 'outlet-1');
  });
});
