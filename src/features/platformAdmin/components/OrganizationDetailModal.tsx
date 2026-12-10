import { useCallback, useEffect, useState } from 'react';
import type { FormEvent } from 'react';
import { Modal } from '@/components/ui/Modal';
import { Button } from '@/components/ui/Button';
import { TextField } from '@/components/ui/TextField';
import { platformAdminService } from '@/features/platformAdmin/services/platformAdminService';
import type { AccountStatus, OrganizationDetail } from '@/features/platformAdmin/services/platformAdminService';
import { money } from '@/features/platformAdmin/utils/format';
import { getDbErrorMessage } from '@/lib/dbErrors';

export interface OrganizationDetailModalProps {
  organizationId: string | null;
  onClose: () => void;
  onChanged: () => void;
}

const ACTION: Record<string, { to: AccountStatus; label: string; warn: string } | undefined> = {
  active: { to: 'suspended', label: 'Suspend organisation', warn: 'Its users are told the account is paused. No data is deleted, and you can reactivate at any time.' },
  suspended: { to: 'active', label: 'Reactivate organisation', warn: 'Its users regain access.' },
  inactive: { to: 'active', label: 'Reactivate organisation', warn: 'Its users regain access.' },
  pending: { to: 'active', label: 'Activate organisation', warn: 'Its users can start using the platform.' },
};

/** Organisation record for the platform owner: profile, plan, usage counts, billing history, platform audit events. No staff, client or operational records. */
export function OrganizationDetailModal({ organizationId, onClose, onChanged }: OrganizationDetailModalProps) {
  const [detail, setDetail] = useState<OrganizationDetail | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [confirming, setConfirming] = useState(false);
  const [reason, setReason] = useState('');
  const [saving, setSaving] = useState(false);

  const load = useCallback(async () => {
    if (!organizationId) return;
    try {
      setDetail(await platformAdminService.getOrganizationDetail(organizationId));
    } catch (e) {
      setError(getDbErrorMessage(e, 'Failed to load the organisation.'));
    }
  }, [organizationId]);

  useEffect(() => {
    setDetail(null);
    setError(null);
    setConfirming(false);
    setReason('');
    void load();
  }, [load]);

  const action = detail ? ACTION[detail.profile.status] : undefined;

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!organizationId || !action) return;
    if (reason.trim().length < 5) return setError('Give a reason of at least 5 characters. It is kept in the audit trail.');
    setSaving(true);
    setError(null);
    try {
      await platformAdminService.setOrganizationStatus(organizationId, action.to, reason.trim());
      setConfirming(false);
      setReason('');
      await load();
      onChanged();
    } catch (err) {
      setError(getDbErrorMessage(err, 'Could not change the account status.'));
    } finally {
      setSaving(false);
    }
  };

  return (
    <Modal isOpen={organizationId !== null} onClose={onClose} title={detail ? detail.profile.name : 'Organisation'}>
      <div className="flex flex-col gap-5 text-sm">
        {error && <div role="alert" className="rounded-lg border border-danger-500/30 bg-danger-50 px-3.5 py-2.5 font-medium text-danger-600">{error}</div>}
        {!detail && !error && <p className="text-content-secondary">Loading…</p>}
        {detail && (
          <>
            <section aria-label="Profile">
              <p className="text-content-secondary">
                {detail.profile.status} · registered {new Date(detail.profile.registeredAt).toLocaleDateString()}
                {detail.profile.industry ? ` · ${detail.profile.industry}` : ''}
              </p>
              <p className="mt-1 text-content-secondary">
                {detail.subscription
                  ? `${detail.subscription.planName} · ${detail.subscription.status.replace('_', ' ')} · ${money(detail.subscription.monthlyAmount, detail.subscription.currency)} a month${detail.subscription.renewsAt ? ` · renews ${detail.subscription.renewsAt}` : ''}`
                  : 'No subscription set up'}
              </p>
            </section>

            <section aria-label="Usage">
              <h3 className="mb-1 font-semibold text-content-primary">Usage (counts only)</h3>
              <dl className="grid grid-cols-3 gap-2">
                {([['Users', detail.usage.users], ['Sites', detail.usage.sites], ['Clients', detail.usage.clients], ['Contracts', detail.usage.contracts], ['Employees', detail.usage.employees]] as const).map(([k, v]) => (
                  <div key={k}><dt className="text-xs text-content-tertiary">{k}</dt><dd className="font-semibold">{v}</dd></div>
                ))}
                <div><dt className="text-xs text-content-tertiary">Last activity</dt><dd className="font-semibold">{detail.usage.lastActivity ? new Date(detail.usage.lastActivity).toLocaleString() : 'None seen'}</dd></div>
              </dl>
            </section>

            <section aria-label="Billing history">
              <h3 className="mb-1 font-semibold text-content-primary">Billing history</h3>
              {detail.billing.length === 0 ? (
                <p className="text-content-secondary">No invoices yet.</p>
              ) : (
                <ul className="divide-y divide-border rounded-lg border border-border">
                  {detail.billing.map((b) => (
                    <li key={b.periodMonth} className="flex items-center justify-between gap-3 px-3 py-2">
                      <span>{new Date(`${b.periodMonth}T00:00:00`).toLocaleDateString(undefined, { month: 'long', year: 'numeric' })}</span>
                      <span className="text-right text-xs text-content-secondary">
                        due {money(b.amountDue, b.currency)} · received {money(b.netReceived, b.currency)} · balance {money(b.balance, b.currency)} · {b.status}
                      </span>
                    </li>
                  ))}
                </ul>
              )}
              {detail.transactions.length > 0 && (
                <details className="mt-2">
                  <summary className="focus-ring cursor-pointer text-xs text-content-secondary">All transactions ({detail.transactions.length})</summary>
                  <ul className="mt-1 divide-y divide-border text-xs">
                    {detail.transactions.map((t) => (
                      <li key={t.id} className="py-1.5">{t.paidOn} · {t.kind} · {t.amount.toFixed(2)}{t.reference ? ` · ${t.reference}` : ''}{t.note ? ` · ${t.note}` : ''}</li>
                    ))}
                  </ul>
                </details>
              )}
            </section>

            <section aria-label="Account activity">
              <h3 className="mb-1 font-semibold text-content-primary">Platform audit events</h3>
              {detail.audit.length === 0 ? (
                <p className="text-content-secondary">No platform actions recorded for this organisation.</p>
              ) : (
                <ul className="divide-y divide-border text-xs">
                  {detail.audit.map((a, i) => (
                    <li key={`${a.at}-${i}`} className="py-1.5">{new Date(a.at).toLocaleString()} · {a.action.replace(/_/g, ' ')}</li>
                  ))}
                </ul>
              )}
            </section>

            {action && !confirming && (
              <div><Button type="button" variant="secondary" onClick={() => { setConfirming(true); setError(null); }}>{action.label}</Button></div>
            )}
            {action && confirming && (
              <form noValidate onSubmit={(e) => void submit(e)} className="flex flex-col gap-3 rounded-lg border border-border p-3">
                <p className="font-medium text-content-primary">{action.label}: {detail.profile.name}</p>
                <p className="text-content-secondary">{action.warn}</p>
                <TextField label="Reason (recorded in the audit trail)" value={reason} onChange={(e) => setReason(e.target.value)} />
                <div className="flex gap-2">
                  <Button type="submit" isLoading={saving}>{saving ? 'Saving…' : 'Confirm'}</Button>
                  <Button type="button" variant="secondary" onClick={() => setConfirming(false)}>Cancel</Button>
                </div>
              </form>
            )}
          </>
        )}
      </div>
    </Modal>
  );
}
