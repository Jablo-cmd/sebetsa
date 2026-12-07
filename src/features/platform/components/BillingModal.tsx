import { useEffect, useState } from 'react';
import type { FormEvent } from 'react';
import { Modal } from '@/components/ui/Modal';
import { Button } from '@/components/ui/Button';
import { TextField } from '@/components/ui/TextField';
import { platformBilling } from '@/features/platform/services/platformService';
import type { Subscription, SubscriptionStatus } from '@/features/platform/services/platformService';
import { getDbErrorMessage } from '@/lib/dbErrors';

export interface BillingModalProps {
  organizationId: string | null;
  organizationName: string;
  existing: Subscription | null;
  onClose: () => void;
  onSaved: () => void;
}

/** Platform-owner billing record for one subscriber: plan, price, status. */
export function BillingModal({ organizationId, organizationName, existing, onClose, onSaved }: BillingModalProps) {
  const [planName, setPlanName] = useState('');
  const [amount, setAmount] = useState('0');
  const [currency, setCurrency] = useState('ZAR');
  const [status, setStatus] = useState<SubscriptionStatus>('trialing');
  const [renewsAt, setRenewsAt] = useState('');
  const [units, setUnits] = useState('0');
  const [unitLabel, setUnitLabel] = useState('units');
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    if (!organizationId) return;
    setPlanName(existing?.planName ?? '');
    setAmount(String(existing?.monthlyAmount ?? 0));
    setCurrency(existing?.currency ?? 'ZAR');
    setStatus(existing?.status ?? 'trialing');
    setRenewsAt(existing?.renewsAt ?? '');
    setUnits(String(existing?.billableUnits ?? 0));
    setUnitLabel(existing?.unitLabel ?? 'units');
    setError(null);
  }, [organizationId, existing]);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!organizationId) return;
    const monthlyAmount = Number(amount);
    if (!planName.trim()) return setError('Plan name is required.');
    if (!Number.isFinite(monthlyAmount) || monthlyAmount < 0) return setError('Enter a valid monthly amount.');
    const billableUnits = Math.trunc(Number(units));
    if (!Number.isFinite(billableUnits) || billableUnits < 0) return setError('Enter a valid quantity.');
    setSaving(true);
    setError(null);
    try {
      await platformBilling.saveSubscription({
        organizationId,
        planName: planName.trim(),
        status,
        monthlyAmount,
        currency: currency.trim().toUpperCase() || 'ZAR',
        renewsAt: renewsAt || null,
        billableUnits,
        unitLabel: unitLabel.trim() || 'units',
      });
      onSaved();
      onClose();
    } catch (err) {
      setError(getDbErrorMessage(err, 'Failed to save billing.'));
    } finally {
      setSaving(false);
    }
  };

  return (
    <Modal
      isOpen={organizationId !== null}
      onClose={onClose}
      title={`Billing: ${organizationName}`}
      footer={
        <Button type="submit" form="billing-form" isLoading={saving}>
          {saving ? 'Saving…' : 'Save billing'}
        </Button>
      }
    >
      <form id="billing-form" noValidate onSubmit={(e) => void submit(e)} className="flex flex-col gap-4">
        {error && (
          <div role="alert" className="rounded-lg border border-danger-500/30 bg-danger-50 px-3.5 py-2.5 text-sm font-medium text-danger-600">
            {error}
          </div>
        )}
        <TextField label="Plan" required value={planName} onChange={(e) => setPlanName(e.target.value)} placeholder="Professional" />
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <TextField label="Monthly amount" type="number" min="0" step="0.01" value={amount} onChange={(e) => setAmount(e.target.value)} />
          <TextField label="Currency" value={currency} onChange={(e) => setCurrency(e.target.value)} maxLength={3} />
        </div>
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <TextField label="Quantity billed on" type="number" min="0" step="1" value={units} onChange={(e) => setUnits(e.target.value)} hint="Optional. What the plan is priced on, e.g. seats." />
          <TextField label="Unit" value={unitLabel} onChange={(e) => setUnitLabel(e.target.value)} placeholder="seats" />
        </div>
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <div>
            <label htmlFor="billing-status" className="mb-1.5 block text-sm font-medium text-content-primary">
              Status
            </label>
            <select
              id="billing-status"
              value={status}
              onChange={(e) => setStatus(e.target.value as SubscriptionStatus)}
              className="focus-ring h-11 w-full rounded-xl border border-border-strong bg-surface-raised px-4 text-sm text-content-primary shadow-sm"
            >
              <option value="trialing">Trialing</option>
              <option value="active">Active (paying)</option>
              <option value="past_due">Past due</option>
              <option value="cancelled">Cancelled</option>
            </select>
          </div>
          <TextField label="Renews on" type="date" value={renewsAt} onChange={(e) => setRenewsAt(e.target.value)} />
        </div>
      </form>
    </Modal>
  );
}
