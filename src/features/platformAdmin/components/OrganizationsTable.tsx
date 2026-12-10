import type { ReactNode } from 'react';
import type { OrganizationRow, OrgSort } from '@/features/platformAdmin/services/platformAdminService';
import { money } from '@/features/platformAdmin/utils/format';

const ACCOUNT_TONE: Record<string, string> = {
  active: 'text-success-600',
  pending: 'text-warning-600',
  inactive: 'text-content-tertiary',
  suspended: 'text-danger-600',
};
const PAYMENT_LABEL: Record<string, string> = {
  paid: 'Paid', overpaid: 'Overpaid', partial: 'Part-paid', unpaid: 'Unpaid', no_invoice: 'No invoice this month',
};
const ONBOARDING_LABEL: Record<string, string> = { not_started: 'Not started', in_progress: 'In progress', complete: 'Complete' };

export interface OrganizationsTableProps {
  rows: OrganizationRow[];
  sort: OrgSort;
  dir: 'asc' | 'desc';
  onSort: (sort: OrgSort) => void;
  renderActions: (row: OrganizationRow) => ReactNode;
}

function SortHeader({ label, field, sort, dir, onSort }: { label: string; field: OrgSort; sort: OrgSort; dir: 'asc' | 'desc'; onSort: (s: OrgSort) => void }) {
  const active = sort === field;
  return (
    <th scope="col" aria-sort={active ? (dir === 'asc' ? 'ascending' : 'descending') : 'none'} className="px-3 py-3 font-medium">
      <button type="button" onClick={() => onSort(field)} className="focus-ring rounded text-left hover:text-content-primary">
        {label}{active ? (dir === 'asc' ? ' ▲' : ' ▼') : ''}
      </button>
    </th>
  );
}

/** Server-sorted table: this component only displays rows it is given. */
export function OrganizationsTable({ rows, sort, dir, onSort, renderActions }: OrganizationsTableProps) {
  return (
    <div className="relative overflow-x-auto rounded-card border border-border bg-surface-raised">
      <table className="w-full min-w-[60rem] text-left text-sm">
        <caption className="sr-only">Registered organisations</caption>
        <thead className="border-b border-border text-xs text-content-tertiary">
          <tr>
            <SortHeader label="Organisation" field="name" sort={sort} dir={dir} onSort={onSort} />
            <SortHeader label="Registered" field="created_at" sort={sort} dir={dir} onSort={onSort} />
            <th scope="col" className="px-3 py-3 font-medium">Plan</th>
            <SortHeader label="Users" field="users" sort={sort} dir={dir} onSort={onSort} />
            <SortHeader label="Sites" field="sites" sort={sort} dir={dir} onSort={onSort} />
            <SortHeader label="Last activity" field="last_activity" sort={sort} dir={dir} onSort={onSort} />
            <th scope="col" className="px-3 py-3 font-medium">Payment</th>
            <th scope="col" className="px-3 py-3 font-medium">Onboarding</th>
            <th scope="col" className="px-3 py-3 font-medium">Account</th>
            <th scope="col" className="px-3 py-3 text-right font-medium"><span className="sr-only">Actions</span></th>
          </tr>
        </thead>
        <tbody>
          {rows.map((r) => (
            <tr key={r.id} className="border-t border-border align-top">
              <th scope="row" className="px-3 py-3 font-medium text-content-primary">{r.name}</th>
              <td className="px-3 py-3 text-content-secondary">{new Date(r.registeredAt).toLocaleDateString()}</td>
              <td className="px-3 py-3 text-content-secondary">
                {r.planName ? `${r.planName} · ${r.subscriptionStatus?.replace('_', ' ')}${r.monthlyAmount !== null && r.currency ? ` · ${money(r.monthlyAmount, r.currency)}` : ''}` : 'Not set'}
              </td>
              <td className="px-3 py-3 text-content-secondary">{r.users}</td>
              <td className="px-3 py-3 text-content-secondary">{r.sites}</td>
              <td className="px-3 py-3 text-content-secondary">{r.lastActivity ? new Date(r.lastActivity).toLocaleString() : 'None seen'}</td>
              <td className="px-3 py-3 text-content-secondary">{PAYMENT_LABEL[r.paymentStatus]}</td>
              <td className="px-3 py-3 text-content-secondary">{ONBOARDING_LABEL[r.onboardingStatus]} ({r.onboardingDone}/{r.onboardingTotal})</td>
              <td className={`px-3 py-3 font-medium capitalize ${ACCOUNT_TONE[r.accountStatus]}`}>{r.accountStatus}</td>
              <td className="px-3 py-3"><div className="flex justify-end gap-2">{renderActions(r)}</div></td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
