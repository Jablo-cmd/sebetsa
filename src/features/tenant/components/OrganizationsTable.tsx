import { cn } from '@/lib/cn';
import { OnlineBadge } from '@/features/platform/components/OnlineBadge';
import type { InvoiceBalance, PresenceEntry, Subscription } from '@/features/platform/services/platformService';
import { describeBalance, isSettled } from '@/features/platform/utils/billingStatus';
import type { Organization } from '@/types/organization.types';

export interface OrganizationsTableProps {
  organizations: Organization[];
  subscriptions?: Subscription[];
  onEditBilling?: (organization: Organization) => void;
  onRecordPayment?: (organization: Organization) => void;
  onOpenLedger?: (organization: Organization) => void;
  /** This month's money state per organisation (from the billing ledger). */
  balances?: Map<string, InvoiceBalance>;
  presence?: PresenceEntry[];
}

const STATUS_CLASSES: Record<Organization['status'], string> = {
  active: 'text-success-500',
  pending: 'text-warning-600 dark:text-warning-500',
  inactive: 'text-content-tertiary',
  suspended: 'text-danger-600',
};

export function OrganizationsTable({
  organizations,
  subscriptions = [],
  onEditBilling,
  onRecordPayment,
  onOpenLedger,
  balances = new Map<string, InvoiceBalance>(),
  presence,
}: OrganizationsTableProps) {
  if (organizations.length === 0) {
    return (
      <p className="rounded-card border border-border bg-surface-raised px-4 py-10 text-center text-sm text-content-tertiary">
        No subscribers yet.
      </p>
    );
  }

  return (
    <div className="overflow-hidden rounded-card border border-border">
      <table className="w-full text-left text-sm">
        <thead>
          <tr className="border-b border-border bg-surface-raised text-xs uppercase tracking-wide text-content-tertiary">
            <th scope="col" className="px-4 py-3 font-medium">
              Subscriber
            </th>
            <th scope="col" className="px-4 py-3 font-medium">
              Industry
            </th>
            <th scope="col" className="px-4 py-3 font-medium">
              Status
            </th>
            {presence && (
              <th scope="col" className="px-4 py-3 font-medium">
                Activity
              </th>
            )}
            <th scope="col" className="px-4 py-3 font-medium">
              Subscribed
            </th>
            {onEditBilling && (
              <th scope="col" className="px-4 py-3 font-medium">
                Plan
              </th>
            )}
            {onEditBilling && (
              <th scope="col" className="px-4 py-3 font-medium">
                This month
              </th>
            )}
            {onEditBilling && (
              <th scope="col" className="px-4 py-3 text-right font-medium">
                Billing
              </th>
            )}
          </tr>
        </thead>
        <tbody>
          {organizations.map((organization) => {
            return (
              <tr key={organization.id} className="border-b border-border last:border-0">
                <td className="px-4 py-3 font-medium text-content-primary">{organization.name}</td>
                <td className="px-4 py-3 text-content-secondary">{organization.industry ?? '—'}</td>
                <td className={cn('px-4 py-3 capitalize', STATUS_CLASSES[organization.status])}>
                  {organization.status}
                </td>
                {presence && (
                  <td className="px-4 py-3">
                    {(() => {
                      const p = presence.find((x) => x.organizationId === organization.id);
                      return <OnlineBadge online={p?.isOnline ?? false} lastSeenAt={p?.lastSeenAt} />;
                    })()}
                  </td>
                )}
                <td className="px-4 py-3 text-content-secondary">
                  {new Date(organization.createdAt).toLocaleDateString()}
                </td>
                {onEditBilling && (
                  <td className="px-4 py-3 text-content-secondary">
                    {(() => {
                      const sub = subscriptions.find((x) => x.organizationId === organization.id);
                      return sub ? `${sub.planName} · ${sub.billableUnits} ${sub.unitLabel} · ${sub.currency} ${sub.monthlyAmount.toFixed(2)} · ${sub.status.replace('_', ' ')}` : 'Not set';
                    })()}
                  </td>
                )}
                {onEditBilling && (
                  <td className="px-4 py-3 text-content-secondary">
                    {describeBalance(balances.get(organization.id))}
                  </td>
                )}
                {onEditBilling && (
                  <td className="flex justify-end gap-2 px-4 py-3 text-right">
                    {onRecordPayment && !isSettled(balances.get(organization.id)) && (
                      <button
                        type="button"
                        onClick={() => onRecordPayment(organization)}
                        className="focus-ring rounded-full bg-brand-600 px-3.5 py-1.5 text-xs font-medium text-white shadow-sm hover:bg-brand-500"
                      >
                        Record payment
                      </button>
                    )}
                    {onOpenLedger && (
                      <button
                        type="button"
                        onClick={() => onOpenLedger(organization)}
                        className="focus-ring rounded-full border border-border-strong bg-surface-raised px-3.5 py-1.5 text-xs font-medium text-content-secondary shadow-sm hover:text-content-primary"
                      >
                        Ledger
                      </button>
                    )}
                    <button
                      type="button"
                      onClick={() => onEditBilling(organization)}
                      className="focus-ring rounded-full border border-border-strong bg-surface-raised px-3.5 py-1.5 text-xs font-medium text-content-secondary shadow-sm hover:text-content-primary"
                    >
                      Edit billing
                    </button>
                  </td>
                )}
              </tr>
            );
          })}
        </tbody>
      </table>
    </div>
  );
}
