import { describe, expect, it } from 'vitest';
import { compare, isoDate, rangeDates } from '@/features/platformAdmin/utils/format';

describe('compare', () => {
  it('never invents a percentage when the previous period was zero', () => {
    expect(compare(100, 0)).toBeNull();
  });
  it('reports no change for zero against zero and equal values', () => {
    expect(compare(0, 0)?.direction).toBe('flat');
    expect(compare(50, 50)?.direction).toBe('flat');
  });
  it('reports direction and size', () => {
    expect(compare(150, 100)).toEqual({ text: '+50.0% vs previous period', direction: 'up' });
    expect(compare(50, 100)).toEqual({ text: '-50.0% vs previous period', direction: 'down' });
  });
});

describe('rangeDates', () => {
  const today = new Date(2026, 11, 10);
  it('uses local calendar dates, inclusive of today', () => {
    expect(rangeDates('7d', today)).toEqual({ from: '2026-12-04', to: '2026-12-10' });
    expect(rangeDates('30d', today)).toEqual({ from: '2026-11-11', to: '2026-12-10' });
  });
  it('year to date starts on 1 January', () => {
    expect(rangeDates('ytd', today).from).toBe('2026-01-01');
  });
  it('twelve months is a full year ending today', () => {
    expect(rangeDates('12m', today)).toEqual({ from: '2025-12-11', to: '2026-12-10' });
  });
  it('formats dates without timezone drift', () => {
    expect(isoDate(new Date(2026, 0, 5))).toBe('2026-01-05');
  });
});
