import { BadRequestException } from '@nestjs/common';
import {
  minutesOfTime,
  resolveSalesComparison,
} from './sales-comparison.js';

const now = new Date('2026-12-10T03:32:00Z'); // 10:32 WIB

describe('resolveSalesComparison', () => {
  it('defaults to today and the current local clock', () => {
    expect(resolveSalesComparison({}, now, 'Asia/Jakarta')).toEqual({
      day: '2026-12-10',
      until: '10:32',
      previousDay: '2026-12-09',
    });
  });

  it('keeps the given clock and puts the previous day on the same clock', () => {
    expect(
      resolveSalesComparison(
        { day: '2026-12-01', until: '09:05' },
        now,
        'Asia/Jakarta',
      ),
    ).toEqual({
      day: '2026-12-01',
      until: '09:05',
      previousDay: '2026-11-30',
    });
  });

  it('crosses a month boundary for the previous day', () => {
    expect(
      resolveSalesComparison({ day: '2026-03-01' }, now, 'Asia/Jakarta')
        .previousDay,
    ).toBe('2026-02-28');
  });

  it('rejects an unparseable day', () => {
    expect(() =>
      resolveSalesComparison({ day: '2026-13-45' }, now, 'Asia/Jakarta'),
    ).toThrow(BadRequestException);
  });

  it('rejects an unparseable clock', () => {
    expect(() =>
      resolveSalesComparison({ until: '24:00' }, now, 'Asia/Jakarta'),
    ).toThrow(BadRequestException);
    expect(() =>
      resolveSalesComparison({ until: '10.32' }, now, 'Asia/Jakarta'),
    ).toThrow(BadRequestException);
  });

  it('converts a clock to minutes since midnight', () => {
    expect(minutesOfTime('00:00')).toBe(0);
    expect(minutesOfTime('10:32')).toBe(632);
    expect(minutesOfTime('23:59')).toBe(1439);
  });
});
