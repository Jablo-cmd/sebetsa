import { describe, expect, it } from 'vitest';
import { describeTarget, slaStatus } from '@/features/clientPortal/utils/slaStatus';

describe('slaStatus', () => {
  it('treats no measurement as no data, never as a pass', () => {
    expect(slaStatus({ targetValue: 90, thresholdOperator: 'gte' }, null)).toBe('no_data');
  });
  it('handles gte targets including the boundary', () => {
    const d = { targetValue: 90, thresholdOperator: 'gte' as const };
    expect(slaStatus(d, 90)).toBe('meeting');
    expect(slaStatus(d, 89.99)).toBe('missed');
  });
  it('handles lte targets including the boundary', () => {
    const d = { targetValue: 5, thresholdOperator: 'lte' as const };
    expect(slaStatus(d, 5)).toBe('meeting');
    expect(slaStatus(d, 5.01)).toBe('missed');
    expect(slaStatus(d, 0)).toBe('meeting');
  });
  it('describes the target in words', () => {
    expect(describeTarget({ targetValue: 90, thresholdOperator: 'gte' })).toBe('at least 90');
  });
});
