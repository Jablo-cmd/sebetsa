import { describe, expect, it } from 'vitest';
import { ledgerActions, validateLedgerAmount } from '@/features/platform/utils/ledgerRules';
import type { InvoiceBalance, LedgerTransaction } from '@/features/platform/services/platformService';

const tx = (id: string, kind: LedgerTransaction['kind'], amount: number, reversesId: string | null = null): LedgerTransaction => ({
  id, kind, amount, paidOn: '2026-12-01', reference: null, note: null, reversesId, createdAt: '2026-12-01T00:00:00Z',
});
const bal = (netReceived: number, balance: number): InvoiceBalance => ({
  organizationId: 'o', periodMonth: '2026-12-01', currency: 'ZAR', amountDue: 500, netReceived, balance, status: 'partial',
});

describe('ledgerActions', () => {
  it('limits refunds to what was received and waivers to what is owed', () => {
    const a = ledgerActions(bal(200, 300), [tx('p1', 'payment', 200)]);
    expect(a.maxRefund).toBe(200);
    expect(a.maxWaiver).toBe(300);
  });
  it('never offers a negative waiver when overpaid', () => {
    expect(ledgerActions(bal(600, -100), []).maxWaiver).toBe(0);
  });
  it('offers nothing without an invoice', () => {
    const a = ledgerActions(undefined, []);
    expect(a).toEqual({ maxRefund: 0, maxWaiver: 0, reversiblePayments: [] });
  });
  it('hides payments that are already reversed, and never offers reversals or refunds for reversal', () => {
    const txs = [tx('p1', 'payment', 100), tx('p2', 'payment', 50), tx('r1', 'reversal', 100, 'p1'), tx('f1', 'refund', 10)];
    expect(ledgerActions(bal(40, 460), txs).reversiblePayments.map((t) => t.id)).toEqual(['p2']);
  });
});

describe('validateLedgerAmount', () => {
  it('rejects blanks, zero, negatives and junk', () => {
    for (const v of ['', ' ', '0', '-5', 'abc']) expect(validateLedgerAmount(v, 100, 'refund')).not.toBeNull();
  });
  it('rejects more than the ceiling and more than two decimals', () => {
    expect(validateLedgerAmount('100.01', 100, 'refund')).toMatch(/at most 100.00/);
    expect(validateLedgerAmount('1.234', 100, 'refund')).toMatch(/two decimal/);
  });
  it('accepts valid amounts up to the ceiling', () => {
    expect(validateLedgerAmount('100', 100, 'refund')).toBeNull();
    expect(validateLedgerAmount('12.5', 100, 'waive')).toBeNull();
  });
});
