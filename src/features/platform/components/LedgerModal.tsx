import { useCallback, useEffect, useState } from 'react';
import type { FormEvent } from 'react';
import { Modal } from '@/components/ui/Modal';
import { Button } from '@/components/ui/Button';
import { TextField } from '@/components/ui/TextField';
import { currentPeriodMonth, platformBilling } from '@/features/platform/services/platformService';
import type { InvoiceBalance, LedgerTransaction } from '@/features/platform/services/platformService';
import { ledgerActions, validateLedgerAmount } from '@/features/platform/utils/ledgerRules';
import { getDbErrorMessage } from '@/lib/dbErrors';

export interface LedgerModalProps {
  organizationId: string | null;
  organizationName: string;
  balance: InvoiceBalance | undefined;
  onClose: () => void;
  onChanged: () => void;
}

type Pending =
  | { type: 'refund' | 'waiver' }
  | { type: 'reversal'; payment: LedgerTransaction }
  | null;

const KIND_LABEL: Record<LedgerTransaction['kind'], string> = {
  payment: 'Payment',
  refund: 'Refund',
  reversal: 'Reversal',
  waiver: 'Waiver',
  failed: 'Failed attempt',
};

/**
 * This month's ledger for one subscriber, with refund, waiver and reversal.
 * History is append-only: nothing here edits or deletes a row. A mistake is
 * corrected by adding a reversal. The database enforces every limit shown.
 */
export function LedgerModal({ organizationId, organizationName, balance, onClose, onChanged }: LedgerModalProps) {
  const period = currentPeriodMonth();
  const currency = balance?.currency ?? 'ZAR';
  const [transactions, setTransactions] = useState<LedgerTransaction[]>([]);
  const [loading, setLoading] = useState(false);
  const [pending, setPending] = useState<Pending>(null);
  const [amount, setAmount] = useState('');
  const [note, setNote] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  const load = useCallback(async () => {
    if (!organizationId) return;
    setLoading(true);
    try {
      setTransactions(await platformBilling.listTransactions(organizationId, period));
    } catch (err) {
      setError(getDbErrorMessage(err, 'Failed to load the ledger.'));
    } finally {
      setLoading(false);
    }
  }, [organizationId, period]);

  useEffect(() => {
    setPending(null);
    setError(null);
    setTransactions([]);
    void load();
  }, [load]);

  const actions = ledgerActions(balance, transactions);

  const begin = (next: Pending) => {
    setPending(next);
    setAmount('');
    setNote('');
    setError(null);
  };

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!organizationId || !pending) return;
    if (note.trim().length < 3) return setError('Give a short reason. It is kept in the audit trail.');
    let value: number | undefined;
    if (pending.type !== 'reversal') {
      const max = pending.type === 'refund' ? actions.maxRefund : actions.maxWaiver;
      const problem = validateLedgerAmount(amount, max, pending.type === 'refund' ? 'refund' : 'waive');
      if (problem) return setError(problem);
      value = Number(amount);
    }
    setSaving(true);
    setError(null);
    try {
      await platformBilling.recordTransaction({
        organizationId,
        periodMonth: period,
        kind: pending.type,
        amount: value,
        note: note.trim(),
        reversesId: pending.type === 'reversal' ? pending.payment.id : undefined,
      });
      setPending(null);
      await load();
      onChanged();
    } catch (err) {
      setError(getDbErrorMessage(err, 'Failed to record the transaction.'));
    } finally {
      setSaving(false);
    }
  };

  const reversedIds = new Set(transactions.filter((t) => t.kind === 'reversal').map((t) => t.reversesId));

  return (
    <Modal isOpen={organizationId !== null} onClose={onClose} title={`Ledger: ${organizationName}`}>
      <div className="flex flex-col gap-4">
        <p className="text-sm text-content-secondary">
          {new Date(`${period}T00:00:00`).toLocaleDateString(undefined, { month: 'long', year: 'numeric' })}. History is permanent:
          corrections are added as new entries, never edited.
        </p>
        {balance && (
          <p className="text-sm text-content-primary">
            Due {currency} {balance.amountDue.toFixed(2)} · received {currency} {balance.netReceived.toFixed(2)} · balance {currency}{' '}
            {balance.balance.toFixed(2)}
          </p>
        )}
        {error && (
          <div role="alert" className="rounded-lg border border-danger-500/30 bg-danger-50 px-3.5 py-2.5 text-sm font-medium text-danger-600">
            {error}
          </div>
        )}

        {loading ? (
          <p className="text-sm text-content-secondary">Loading…</p>
        ) : transactions.length === 0 ? (
          <p className="text-sm text-content-secondary">No transactions recorded for this month.</p>
        ) : (
          <ul className="divide-y divide-border rounded-lg border border-border text-sm">
            {transactions.map((t) => (
              <li key={t.id} className="flex items-center justify-between gap-3 px-3 py-2">
                <div>
                  <p className="font-medium text-content-primary">
                    {KIND_LABEL[t.kind]} · {currency} {t.amount.toFixed(2)}
                    {t.kind === 'payment' && reversedIds.has(t.id) ? ' (reversed)' : ''}
                  </p>
                  <p className="text-xs text-content-secondary">
                    {t.paidOn}
                    {t.reference ? ` · ${t.reference}` : ''}
                    {t.note ? ` · ${t.note}` : ''}
                  </p>
                </div>
                {actions.reversiblePayments.some((p) => p.id === t.id) && (
                  <Button type="button" variant="secondary" onClick={() => begin({ type: 'reversal', payment: t })}>
                    Reverse
                  </Button>
                )}
              </li>
            ))}
          </ul>
        )}

        {!pending && (
          <div className="flex gap-2">
            <Button type="button" variant="secondary" disabled={actions.maxRefund <= 0} onClick={() => begin({ type: 'refund' })}>
              Refund
            </Button>
            <Button type="button" variant="secondary" disabled={actions.maxWaiver <= 0} onClick={() => begin({ type: 'waiver' })}>
              Waive balance
            </Button>
          </div>
        )}

        {pending && (
          <form noValidate onSubmit={(e) => void submit(e)} className="flex flex-col gap-3 rounded-lg border border-border p-3">
            <p className="text-sm font-medium text-content-primary">
              {pending.type === 'refund' && `Refund (up to ${currency} ${actions.maxRefund.toFixed(2)})`}
              {pending.type === 'waiver' && `Waive (up to ${currency} ${actions.maxWaiver.toFixed(2)})`}
              {pending.type === 'reversal' && `Reverse the payment of ${currency} ${pending.payment.amount.toFixed(2)} in full`}
            </p>
            {pending.type !== 'reversal' && (
              <TextField label={`Amount (${currency})`} type="number" min="0" step="0.01" value={amount} onChange={(e) => setAmount(e.target.value)} />
            )}
            <TextField label="Reason" value={note} onChange={(e) => setNote(e.target.value)} placeholder="Why is this being recorded?" />
            <div className="flex gap-2">
              <Button type="submit" isLoading={saving}>
                {saving ? 'Saving…' : 'Confirm'}
              </Button>
              <Button type="button" variant="secondary" onClick={() => setPending(null)}>
                Cancel
              </Button>
            </div>
          </form>
        )}
      </div>
    </Modal>
  );
}
