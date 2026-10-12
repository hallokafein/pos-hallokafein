import { ConflictException } from '@nestjs/common';
import { roundPayableTotal } from './orders.service.js';

describe('roundPayableTotal', () => {
  it.each([
    [20_400, 20_000, -400],
    [20_500, 21_000, 500],
    [20_650, 21_000, 350],
    [20_000, 20_000, 0],
  ])('rounds %i to %i with adjustment %i', (raw, expected, adjustment) => {
    expect(roundPayableTotal(raw)).toEqual({
      total: expected,
      adjustment,
    });
  });

  it('rejects an adjustment larger than half a thousand', () => {
    expect(() => roundPayableTotal(-1)).toThrow(ConflictException);
  });
});
