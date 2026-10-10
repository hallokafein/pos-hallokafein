import { jest } from '@jest/globals';
import { AuthController } from './auth.controller.js';
import { AuthService } from './auth.service.js';
import { AuthGuard } from './auth.guard.js';
import { OwnerGuard } from './owner.guard.js';
import type { AuthenticatedRequest } from './auth.guard.js';

const requestFor = (role: string, outletId = 'outlet-1') =>
  ({ identity: { role, outletId, userId: 'user-1' } }) as AuthenticatedRequest;

describe('AuthController staff management', () => {
  const auth = {
    listStaff: jest.fn(),
    createStaff: jest.fn(),
    deactivateStaff: jest.fn(),
  };
  const controller = new AuthController(auth as unknown as AuthService);

  beforeEach(() => jest.clearAllMocks());

  it('attaches authentication and Owner guards to staff management routes', () => {
    for (const method of ['listStaff', 'createStaff', 'deactivateStaff']) {
      const handler = AuthController.prototype[
        method as keyof AuthController
      ] as object;
      const guards = Reflect.getMetadata('__guards__', handler) as unknown[];
      expect(guards).toEqual([AuthGuard, OwnerGuard]);
    }
  });

  it('scopes staff listing and creation to the owner session outlet', () => {
    controller.listStaff(requestFor('OWNER'));
    const input = {
      email: 'barista@example.com',
      password: 'long-enough-password',
      name: 'Barista One',
      role: 'BARISTA' as const,
    };
    controller.createStaff(requestFor('OWNER'), input);
    expect(auth.listStaff).toHaveBeenCalledWith('outlet-1');
    expect(auth.createStaff).toHaveBeenCalledWith('outlet-1', input);
  });

  it('scopes staff deactivation by the authenticated outlet', () => {
    controller.deactivateStaff(requestFor('OWNER'), 'barista-2');
    expect(auth.deactivateStaff).toHaveBeenCalledWith('outlet-1', 'barista-2');
  });
});
