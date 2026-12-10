import type { InvoiceBalance } from '@/features/platform/services/platformService';

/** True when nothing more is owed for the month (fully paid or overpaid). */
export function isSettled(balance: InvoiceBalance | undefined): boolean {
  return balance !== undefined && (balance.status === 'paid' || balance.status === 'overpaid');
}

const money = (currency: string, amount: number) => `${currency} ${Math.abs(amount).toFixed(2)}`;

/** Plain-language billing state for the subscribers table. No invoice yet means nothing has been recorded. */
export function describeBalance(balance: InvoiceBalance | undefined): string {
  if (!balance) return 'Unpaid';
  switch (balance.status) {
    case 'paid':
      return 'Paid';
    case 'overpaid':
      return `Overpaid by ${money(balance.currency, balance.balance)}`;
    case 'partial':
      return `Part-paid, ${money(balance.currency, balance.balance)} outstanding`;
    default:
      return 'Unpaid';
  }
}
