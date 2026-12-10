import { describe, expect, it } from 'vitest';
import type { InvoiceBalance } from '@/features/platform/services/platformService';
import { describeBalance, isSettled } from './billingStatus';

const base: InvoiceBalance = {
  organizationId: 'o',
  periodMonth: '2026-12-01',
  currency: 'ZAR',
  amountDue: 1000,
  netReceived: 0,
  balance: 1000,
  status: 'unpaid',
};

describe('billing status', () => {
  it('treats a month with no invoice as unpaid and still collectable', () => {
    expect(describeBalance(undefined)).toBe('Unpaid');
    expect(isSettled(undefined)).toBe(false);
  });

  it('a part-payment is NOT settled and shows what is still owed', () => {
    const part = { ...base, status: 'partial' as const, netReceived: 400, balance: 600 };
    expect(isSettled(part)).toBe(false);
    expect(describeBalance(part)).toBe('Part-paid, ZAR 600.00 outstanding');
  });

  it('paid and overpaid are settled', () => {
    expect(isSettled({ ...base, status: 'paid', balance: 0, netReceived: 1000 })).toBe(true);
    const over = { ...base, status: 'overpaid' as const, balance: -200, netReceived: 1200 };
    expect(isSettled(over)).toBe(true);
    expect(describeBalance(over)).toBe('Overpaid by ZAR 200.00');
  });
});
