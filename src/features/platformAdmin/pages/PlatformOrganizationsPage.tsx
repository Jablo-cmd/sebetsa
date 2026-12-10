import { useCallback, useEffect, useState } from 'react';
import { Button } from '@/components/ui/Button';
import { ErrorAlert } from '@/components/ui/ErrorAlert';
import { LoadingBlock } from '@/components/ui/LoadingBlock';
import { PageContainer } from '@/components/ui/PageContainer';
import { PageHeader } from '@/components/ui/PageHeader';
import { CreateOrganizationModal } from '@/features/tenant/components/CreateOrganizationModal';
import { BillingModal } from '@/features/platform/components/BillingModal';
import { PaymentModal } from '@/features/platform/components/PaymentModal';
import { LedgerModal } from '@/features/platform/components/LedgerModal';
import { currentPeriodMonth, platformBilling } from '@/features/platform/services/platformService';
import type { InvoiceBalance, Subscription } from '@/features/platform/services/platformService';
import { isSettled } from '@/features/platform/utils/billingStatus';
import { OrganizationDetailModal } from '@/features/platformAdmin/components/OrganizationDetailModal';
import { OrganizationsTable } from '@/features/platformAdmin/components/OrganizationsTable';
import { platformAdminService } from '@/features/platformAdmin/services/platformAdminService';
import type {
  AccountStatus,
  OnboardingStatus,
  OrganizationPage,
  OrgSort,
  PaymentStatus,
} from '@/features/platformAdmin/services/platformAdminService';
import { getDbErrorMessage } from '@/lib/dbErrors';

const PAGE_SIZE = 25;
const smallBtn = 'focus-ring rounded-full border border-border-strong bg-surface-raised px-3 py-1 text-xs font-medium text-content-secondary shadow-sm hover:text-content-primary';

export interface PlatformOrganizationsPageProps {
  /** Onboarding view: same data, focused on setup progress. */
  mode?: 'organizations' | 'onboarding';
}

interface Ref { id: string; name: string }

export function PlatformOrganizationsPage({ mode = 'organizations' }: PlatformOrganizationsPageProps) {
  const onboardingMode = mode === 'onboarding';
  const [search, setSearch] = useState('');
  const [applied, setApplied] = useState('');
  const [status, setStatus] = useState<AccountStatus | ''>('');
  const [payment, setPayment] = useState<PaymentStatus | ''>('');
  const [onboarding, setOnboarding] = useState<OnboardingStatus | ''>(onboardingMode ? 'in_progress' : '');
  const [sort, setSort] = useState<OrgSort>('created_at');
  const [dir, setDir] = useState<'asc' | 'desc'>('desc');
  const [page, setPage] = useState(1);
  const [data, setData] = useState<OrganizationPage | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [subscriptions, setSubscriptions] = useState<Subscription[]>([]);
  const [balances, setBalances] = useState<Map<string, InvoiceBalance>>(new Map());
  const [createOpen, setCreateOpen] = useState(false);
  const [detailFor, setDetailFor] = useState<string | null>(null);
  const [billingFor, setBillingFor] = useState<Ref | null>(null);
  const [paymentFor, setPaymentFor] = useState<Ref | null>(null);
  const [ledgerFor, setLedgerFor] = useState<Ref | null>(null);


  const load = useCallback(() => {
    setError(null);
    platformAdminService
      .listOrganizations({ search: applied, status: status || undefined, payment: payment || undefined, onboarding: onboarding || undefined, sort, dir }, page, PAGE_SIZE)
      .then(setData)
      .catch((e) => setError(getDbErrorMessage(e, 'Failed to load organisations.')));
    platformBilling.listSubscriptions().then(setSubscriptions).catch(() => setSubscriptions([]));
    platformBilling
      .listInvoiceBalancesForMonth(currentPeriodMonth())
      .then((rows) => setBalances(new Map(rows.map((x) => [x.organizationId, x]))))
      .catch(() => setBalances(new Map()));
  }, [applied, status, payment, onboarding, sort, dir, page]);

  useEffect(() => {
    load();
  }, [load]);

  const changeSort = (field: OrgSort) => {
    if (field === sort) setDir(dir === 'asc' ? 'desc' : 'asc');
    else {
      setSort(field);
      setDir(field === 'name' ? 'asc' : 'desc');
    }
    setPage(1);
  };

  const totalPages = data ? Math.max(1, Math.ceil(data.total / PAGE_SIZE)) : 1;
  const selectClass = 'focus-ring rounded-lg border border-border bg-surface-raised px-2.5 py-1.5 text-sm text-content-primary';

  return (
    <PageContainer>
      <PageHeader
        title={onboardingMode ? 'Onboarding' : 'Organisations'}
        description={
          onboardingMode
            ? 'How far each customer has got with setting up. Setup is derived from real records (clients, sites, contracts, employees); inactivity is not a reason to suspend.'
            : 'Every organisation on the platform. You see counts and billing, never their staff, client or operational records.'
        }
        action={!onboardingMode ? <Button type="button" onClick={() => setCreateOpen(true)}>Create organisation</Button> : undefined}
      />

      <form
        role="search"
        className="mt-5 flex flex-wrap items-end gap-3"
        onSubmit={(e) => { e.preventDefault(); setApplied(search); setPage(1); }}
      >
        <label className="flex flex-col gap-1 text-xs text-content-secondary">
          Search by name
          <input value={search} onChange={(e) => setSearch(e.target.value)} className={selectClass} placeholder="Organisation name" />
        </label>
        <label className="flex flex-col gap-1 text-xs text-content-secondary">
          Account
          <select value={status} onChange={(e) => { setStatus(e.target.value as AccountStatus | ''); setPage(1); }} className={selectClass}>
            <option value="">All</option><option value="active">Active</option><option value="pending">Pending</option><option value="inactive">Inactive</option><option value="suspended">Suspended</option>
          </select>
        </label>
        <label className="flex flex-col gap-1 text-xs text-content-secondary">
          Payment this month
          <select value={payment} onChange={(e) => { setPayment(e.target.value as PaymentStatus | ''); setPage(1); }} className={selectClass}>
            <option value="">All</option><option value="paid">Paid</option><option value="partial">Part-paid</option><option value="unpaid">Unpaid</option><option value="overpaid">Overpaid</option><option value="no_invoice">No invoice</option>
          </select>
        </label>
        <label className="flex flex-col gap-1 text-xs text-content-secondary">
          Onboarding
          <select value={onboarding} onChange={(e) => { setOnboarding(e.target.value as OnboardingStatus | ''); setPage(1); }} className={selectClass}>
            <option value="">All</option><option value="not_started">Not started</option><option value="in_progress">In progress</option><option value="complete">Complete</option>
          </select>
        </label>
        <Button type="submit" variant="secondary">Search</Button>
      </form>

      <div className="mt-5">
        <ErrorAlert message={error} />
        {!data && !error ? (
          <LoadingBlock label="Loading organisations…" />
        ) : data && data.rows.length === 0 ? (
          <p className="rounded-card border border-border bg-surface-raised px-4 py-10 text-center text-sm text-content-tertiary">
            {data.total === 0 && !applied && !status && !payment && !onboarding ? 'No organisations have registered yet.' : 'No organisations match these filters.'}
          </p>
        ) : data ? (
          <>
            <OrganizationsTable
              rows={data.rows}
              sort={sort}
              dir={dir}
              onSort={changeSort}
              renderActions={(r) => (
                <>
                  <button type="button" className={smallBtn} onClick={() => setDetailFor(r.id)}>Details</button>
                  {!onboardingMode && (
                    <>
                      <button type="button" className={smallBtn} onClick={() => setLedgerFor({ id: r.id, name: r.name })}>Ledger</button>
                      {!isSettled(balances.get(r.id)) && <button type="button" className={smallBtn} onClick={() => setPaymentFor({ id: r.id, name: r.name })}>Record payment</button>}
                      <button type="button" className={smallBtn} onClick={() => setBillingFor({ id: r.id, name: r.name })}>Edit billing</button>
                    </>
                  )}
                </>
              )}
            />
            <nav aria-label="Pagination" className="mt-3 flex items-center justify-between text-sm text-content-secondary">
              <span>{data.total} organisation{data.total === 1 ? '' : 's'} · page {page} of {totalPages}</span>
              <span className="flex gap-2">
                <Button type="button" variant="secondary" disabled={page <= 1} onClick={() => setPage(page - 1)}>Previous</Button>
                <Button type="button" variant="secondary" disabled={page >= totalPages} onClick={() => setPage(page + 1)}>Next</Button>
              </span>
            </nav>
          </>
        ) : null}
      </div>

      <OrganizationDetailModal organizationId={detailFor} onClose={() => setDetailFor(null)} onChanged={load} />
      <BillingModal
        organizationId={billingFor?.id ?? null}
        organizationName={billingFor?.name ?? ''}
        existing={subscriptions.find((x) => x.organizationId === billingFor?.id) ?? null}
        onClose={() => setBillingFor(null)}
        onSaved={load}
      />
      <PaymentModal
        organizationId={paymentFor?.id ?? null}
        organizationName={paymentFor?.name ?? ''}
        subscription={subscriptions.find((x) => x.organizationId === paymentFor?.id) ?? null}
        outstanding={paymentFor ? (balances.get(paymentFor.id)?.balance ?? null) : null}
        onClose={() => setPaymentFor(null)}
        onSaved={load}
      />
      <LedgerModal
        organizationId={ledgerFor?.id ?? null}
        organizationName={ledgerFor?.name ?? ''}
        balance={ledgerFor ? balances.get(ledgerFor.id) : undefined}
        onClose={() => setLedgerFor(null)}
        onChanged={load}
      />
      <CreateOrganizationModal isOpen={createOpen} onClose={() => setCreateOpen(false)} onCreated={() => { setCreateOpen(false); load(); }} />
    </PageContainer>
  );
}
