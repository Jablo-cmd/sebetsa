import { useEffect, useState } from 'react';
import type { FormEvent } from 'react';
import { Modal } from '@/components/ui/Modal';
import { Button } from '@/components/ui/Button';
import { TextField } from '@/components/ui/TextField';
import { currentPeriodMonth, platformBilling } from '@/features/platform/services/platformService';
import type { Subscription } from '@/features/platform/services/platformService';
import { getDbErrorMessage } from '@/lib/dbErrors';

export interface PaymentModalProps {
  organizationId: string | null;
  organizationName: string;
  subscription: Subscription | null;
  /** What is still owed for the month, if an invoice exists; otherwise the plan price is suggested. */
  outstanding: number | null;
  onClose: () => void;
  onSaved: () => void;
}

/** Records a payment received for the current month. Part-payments are fine: each payment is added to the history, never replaces an earlier one. */
export function PaymentModal({ organizationId, organizationName, subscription, outstanding, onClose, onSaved }: PaymentModalProps) {
  const [amount, setAmount] = useState('');
  const [reference, setReference] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const period = currentPeriodMonth();

  useEffect(() => {
    if (!organizationId) return;
    const suggested = outstanding !== null && outstanding > 0 ? outstanding : subscription?.monthlyAmount;
    setAmount(suggested !== undefined ? String(suggested) : '');
    setReference('');
    setError(null);
  }, [organizationId, subscription, outstanding]);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!organizationId) return;
    const value = Number(amount);
    if (!Number.isFinite(value) || value <= 0) return setError('Enter the amount received.');
    setSaving(true);
    setError(null);
    try {
      await platformBilling.recordPayment({
        organizationId,
        periodMonth: period,
        amount: value,
        reference: reference.trim() || null,
      });
      onSaved();
      onClose();
    } catch (err) {
      setError(getDbErrorMessage(err, 'Failed to record payment.'));
    } finally {
      setSaving(false);
    }
  };

  return (
    <Modal
      isOpen={organizationId !== null}
      onClose={onClose}
      title={`Record payment: ${organizationName}`}
      footer={
        <Button type="submit" form="payment-form" isLoading={saving}>
          {saving ? 'Saving…' : 'Record payment'}
        </Button>
      }
    >
      <form id="payment-form" noValidate onSubmit={(e) => void submit(e)} className="flex flex-col gap-4">
        {error && (
          <div role="alert" className="rounded-lg border border-danger-500/30 bg-danger-50 px-3.5 py-2.5 text-sm font-medium text-danger-600">
            {error}
          </div>
        )}
        <p className="text-sm text-content-secondary">
          Subscription for {new Date(`${period}T00:00:00`).toLocaleDateString(undefined, { month: 'long', year: 'numeric' })}.
        </p>
        <TextField label={`Amount received (${subscription?.currency ?? 'ZAR'})`} type="number" min="0" step="0.01" value={amount} onChange={(e) => setAmount(e.target.value)} />
        <TextField label="Reference" value={reference} onChange={(e) => setReference(e.target.value)} placeholder="EFT reference (optional)" />
      </form>
    </Modal>
  );
}
