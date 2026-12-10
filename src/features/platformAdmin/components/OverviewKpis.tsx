import { useEffect, useState } from 'react';
import { ErrorAlert } from '@/components/ui/ErrorAlert';
import { StatPanel } from '@/features/dashboard/components/DashboardPrimitives';
import type { Overview } from '@/features/platformAdmin/services/platformAdminService';
import { platformAdminService } from '@/features/platformAdmin/services/platformAdminService';
import { RANGE_LABELS, compare, money, rangeDates } from '@/features/platformAdmin/utils/format';
import type { RangeKey } from '@/features/platformAdmin/utils/format';
import { getDbErrorMessage } from '@/lib/dbErrors';

function trendCaption(base: string, current: number, previous: number): string {
  const c = compare(current, previous);
  return c ? `${base} · ${c.text}` : `${base} · no earlier data to compare`;
}

/** Executive KPIs from server-side aggregation. Money is shown per currency and never summed across currencies. */
export function OverviewKpis() {
  const [range, setRange] = useState<RangeKey>('30d');
  const [data, setData] = useState<Overview | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    setData(null);
    setError(null);
    const { from, to } = rangeDates(range);
    platformAdminService
      .getOverview(from, to)
      .then((d) => !cancelled && setData(d))
      .catch((e) => !cancelled && setError(getDbErrorMessage(e, 'Failed to load the platform overview.')));
    return () => {
      cancelled = true;
    };
  }, [range]);

  const loading = !data && !error;
  const o = data?.organizations;
  const s = data?.subscriptions;
  const p = data?.period;
  const rec = data?.recurring ?? [];
  const mrrLine = rec.length ? rec.map((r) => money(r.mrr, r.currency)).join(' · ') : 'R0';
  const arrLine = rec.length ? rec.map((r) => money(r.arr, r.currency)).join(' · ') : 'R0';
  const arpoLine = rec.length ? rec.map((r) => (r.averagePerOrganization === null ? '—' : money(r.averagePerOrganization, r.currency))).join(' · ') : '—';
  const outstanding = data?.receivables.length ? data.receivables.map((r) => money(r.outstanding, r.currency)).join(' · ') : 'R0';
  const currency = rec[0]?.currency ?? 'ZAR';

  return (
    <section aria-label="Platform key figures" className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="text-sm font-semibold tracking-tight text-content-primary">
          Key figures{data ? ` · ${data.range.from} to ${data.range.to}` : ''}
        </h2>
        <label className="flex items-center gap-2 text-xs text-content-secondary">
          Period
          <select
            value={range}
            onChange={(e) => setRange(e.target.value as RangeKey)}
            className="focus-ring rounded-lg border border-border bg-surface-raised px-2.5 py-1.5 text-sm text-content-primary"
          >
            {(Object.keys(RANGE_LABELS) as RangeKey[]).map((k) => (
              <option key={k} value={k}>
                {RANGE_LABELS[k]}
              </option>
            ))}
          </select>
        </label>
      </div>
      <ErrorAlert message={error} />

      <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
        <StatPanel label="Registered organisations" value={o?.total} caption={trendCaption(`${o?.registeredInRange ?? 0} registered in period`, o?.registeredInRange ?? 0, o?.registeredInPrevious ?? 0)} to="/organizations" isLoading={loading} />
        <StatPanel label="Active organisations" value={o?.active} caption={`${o?.pending ?? 0} pending · ${o?.inactive ?? 0} inactive`} to="/organizations" isLoading={loading} />
        <StatPanel label="Suspended organisations" value={o?.suspended} caption="Data kept; access paused" to="/organizations" isLoading={loading} tone={o && o.suspended > 0 ? 'warning' : 'neutral'} />
        <StatPanel label="Trial subscriptions" value={s?.trialing} caption="Not counted in recurring revenue" to="/organizations" isLoading={loading} />
        <StatPanel label="Paying subscriptions" value={s?.paying} caption={`${s?.active ?? 0} active · ${s?.pastDue ?? 0} past due`} to="/organizations" isLoading={loading} />
        <StatPanel label="Cancelled subscriptions" value={s?.cancelled} caption="Total to date" to="/organizations" isLoading={loading} />
        <StatPanel label="Monthly recurring revenue" value={data ? mrrLine : undefined} caption="Active and past-due plans, today" to="/platform/revenue" isLoading={loading} />
        <StatPanel label="Annual recurring revenue" value={data ? arrLine : undefined} caption="MRR × 12" to="/platform/revenue" isLoading={loading} />
        <StatPanel label="Collected in period (net)" value={p ? money(p.collectedNet, currency) : undefined} caption={p ? trendCaption(`${money(p.collectedGross, currency)} received`, p.collectedNet, p.previous.collectedNet) : ''} to="/platform/revenue" isLoading={loading} />
        <StatPanel label="Outstanding payments" value={data ? outstanding : undefined} caption="Unpaid invoice balances, today" to="/organizations" isLoading={loading} tone={data?.receivables.some((r) => r.outstanding > 0) ? 'warning' : 'neutral'} />
        <StatPanel label="Failed payments" value={p?.failedPayments} caption={p ? trendCaption('Recorded in period', p.failedPayments, p.previous.failedPayments) : ''} to="/organizations" isLoading={loading} tone={p && p.failedPayments > 0 ? 'danger' : 'neutral'} />
        <StatPanel label="Refunds and reversals" value={p ? money(p.refundsReversals, currency) : undefined} caption={p ? trendCaption(`${money(p.waivers, currency)} waived`, p.refundsReversals, p.previous.refundsReversals) : ''} to="/platform/revenue" isLoading={loading} />
        <StatPanel label="Average revenue per organisation" value={data ? arpoLine : undefined} caption="MRR ÷ paying subscriptions" to="/platform/revenue" isLoading={loading} />
        <StatPanel label="Customer churn" value={data ? (data.churn.available ? '—' : 'Unavailable') : undefined} caption={data?.churn.reason ?? ''} to="/platform/revenue" isLoading={loading} />
      </div>
    </section>
  );
}
