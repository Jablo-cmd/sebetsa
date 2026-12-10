import type { InvoiceBalance, LedgerTransaction } from '@/features/platform/services/platformService';

export interface LedgerActions {
  /** Most that can be refunded (what has actually been received, net). */
  maxRefund: number;
  /** Most that can be waived (the outstanding balance, never negative). */
  maxWaiver: number;
  /** Payments that can still be reversed (not already reversed). */
  reversiblePayments: LedgerTransaction[];
}

const cents = (n: number) => Math.round(n * 100) / 100;

/**
 * What the ledger will currently accept. This mirrors the checks inside
 * platform_record_transaction (the database is the real boundary); it only
 * lets the screen hide actions that would be refused.
 */
export function ledgerActions(balance: InvoiceBalance | undefined, transactions: LedgerTransaction[]): LedgerActions {
  const reversed = new Set(transactions.filter((t) => t.kind === 'reversal').map((t) => t.reversesId));
  return {
    maxRefund: balance ? Math.max(0, cents(balance.netReceived)) : 0,
    maxWaiver: balance ? Math.max(0, cents(balance.balance)) : 0,
    reversiblePayments: transactions.filter((t) => t.kind === 'payment' && !reversed.has(t.id)),
  };
}

/** Validates an amount typed into a refund or waiver form against its ceiling. Returns an error message, or null when fine. */
export function validateLedgerAmount(raw: string, max: number, label: string): string | null {
  const value = Number(raw);
  if (raw.trim() === '' || !Number.isFinite(value) || value <= 0) return 'Enter an amount greater than zero.';
  if (cents(value) !== value && Math.abs(value * 100 - Math.round(value * 100)) > 1e-6) return 'Use at most two decimal places.';
  if (cents(value) > max) return `You can ${label} at most ${max.toFixed(2)}.`;
  return null;
}
