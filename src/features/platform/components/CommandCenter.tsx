import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { ErrorAlert } from '@/components/ui/ErrorAlert';
import { StatPanel, InfoPanel, EmptyPanelMessage } from '@/features/dashboard/components/DashboardPrimitives';
import { platformService } from '@/features/platform/services/platformService';
import type { CommandCenter as CommandCenterData } from '@/features/platform/services/platformService';
import { OnlineBadge } from '@/features/platform/components/OnlineBadge';
import { usePresence } from '@/features/platform/hooks/usePresence';
import { getDbErrorMessage } from '@/lib/dbErrors';

function money(amount: number, currency: string): string {
  try {
    return new Intl.NumberFormat(undefined, { style: 'currency', currency, maximumFractionDigits: 0 }).format(amount);
  } catch {
    return `${currency} ${amount.toFixed(0)}`;
  }
}

function monthLabel(iso: string, long = false): string {
  return new Date(`${iso}T00:00:00`).toLocaleDateString(undefined, { month: long ? 'long' : 'short', year: long ? 'numeric' : undefined });
}

/**
 * The platform owner's command center. Everything here is about running the
 * platform as a business (subscribers, payments, health). An organization's
 * own operational data (staff, clients, sites, attendance...) is private to
 * that organization and is never read or shown here.
 */
export function CommandCenter() {
  const [data, setData] = useState<CommandCenterData | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let mounted = true;
    platformService
      .getCommandCenter()
      .then((d) => mounted && setData(d))
      .catch((e) => mounted && setError(getDbErrorMessage(e, 'Failed to load the command center.')));
    return () => {
      mounted = false;
    };
  }, []);

  const presence = usePresence();
  const online = presence.filter((p) => p.isOnline);
  const loading = !data && !error;
  const trendMax = Math.max(1, ...(data?.trend.flatMap((t) => [t.newSubscribers, t.paidCompanies]) ?? [1]));

  return (
    <>
      <ErrorAlert message={error} />

      <div className="grid grid-cols-2 gap-3 lg:grid-cols-5">
        <StatPanel label="Subscribed companies" value={data?.subscribers.total} caption={`${data?.subscribers.newThisMonth ?? 0} new this month`} to="/organizations" isLoading={loading} />
        <StatPanel label="Active" value={data?.subscribers.active} caption={`${data?.subscribers.pending ?? 0} pending activation`} to="/organizations" isLoading={loading} />
        <StatPanel
          label="Paid this month"
          value={data ? `${data.billing.paidThisMonth}` : undefined}
          caption={data ? `of ${data.billing.billable} billable companies` : ''}
          to="/organizations"
          isLoading={loading}
        />
        <StatPanel label="Not yet paid" value={data?.billing.unpaidThisMonth} caption="This month's subscription" to="/organizations" isLoading={loading} />
        <StatPanel label="On trial" value={data?.billing.trialing} caption={`${data?.billing.pastDue ?? 0} past due`} to="/organizations" isLoading={loading} />
      </div>

      <InfoPanel title={`Using the platform right now (${online.length})`}>
        {online.length > 0 ? (
          <ul className="grid grid-cols-1 gap-2 sm:grid-cols-2 lg:grid-cols-3">
            {online.map((p) => (
              <li key={p.organizationId} className="flex items-center justify-between gap-3 rounded-xl bg-surface-sunken px-3.5 py-2.5">
                <span className="min-w-0 truncate text-sm font-medium text-content-primary">{p.name}</span>
                <OnlineBadge online />
              </li>
            ))}
          </ul>
        ) : (
          <EmptyPanelMessage message="No company is using the platform at the moment." />
        )}
      </InfoPanel>

      <div className="grid grid-cols-1 gap-4 lg:grid-cols-3">
        <div className="min-w-0 lg:col-span-2">
          <InfoPanel title={data ? `Revenue · ${monthLabel(data.month, true)}` : 'Revenue'}>
            {loading ? null : data && data.billing.revenue.length > 0 ? (
              <div className="flex flex-col gap-5">
                {data.billing.revenue.map((r) => {
                  const pct = r.expected > 0 ? Math.min(100, Math.round((r.collected / r.expected) * 100)) : 0;
                  return (
                    <div key={r.currency} className="flex flex-col gap-3">
                      <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
                        <div>
                          <span className="text-xs font-medium text-content-tertiary">Expected</span>
                          <p className="font-display text-2xl font-semibold tracking-tight text-content-primary">{money(r.expected, r.currency)}</p>
                        </div>
                        <div>
                          <span className="text-xs font-medium text-content-tertiary">Collected</span>
                          <p className="font-display text-2xl font-semibold tracking-tight text-content-primary">{money(r.collected, r.currency)}</p>
                        </div>
                        <div>
                          <span className="text-xs font-medium text-content-tertiary">Outstanding</span>
                          <p className="font-display text-2xl font-semibold tracking-tight text-content-primary">{money(r.outstanding, r.currency)}</p>
                        </div>
                      </div>
                      <div
                        role="progressbar"
                        aria-label={`Collected ${pct}% of expected ${r.currency} revenue`}
                        aria-valuenow={pct}
                        aria-valuemin={0}
                        aria-valuemax={100}
                        className="h-2 overflow-hidden rounded-full bg-surface-sunken"
                      >
                        <div className="h-full rounded-full bg-brand-600" style={{ width: `${pct}%` }} />
                      </div>
                      <span className="text-xs text-content-tertiary">{pct}% of expected {r.currency} collected</span>
                    </div>
                  );
                })}
              </div>
            ) : (
              <EmptyPanelMessage message="No subscription billing recorded yet. Set up billing on the Subscribers page." />
            )}
          </InfoPanel>
        </div>

        <InfoPanel title="Needs attention">
          {loading ? null : data && data.attention.length > 0 ? (
            <ul className="flex flex-col divide-y divide-border">
              {data.attention.map((a) => (
                <li key={`${a.organizationId}-${a.reason}`} className="flex items-center justify-between gap-3 py-2.5 first:pt-0 last:pb-0">
                  <span className="min-w-0 truncate text-sm font-medium text-content-primary">{a.name}</span>
                  <Link to="/organizations" className="focus-ring shrink-0 rounded-full bg-surface-sunken px-2.5 py-1 text-xs text-content-secondary">
                    {a.reason}
                  </Link>
                </li>
              ))}
            </ul>
          ) : (
            <EmptyPanelMessage message="Every subscriber is in good standing." />
          )}
        </InfoPanel>
      </div>

      <InfoPanel title="Last 6 months">
        {loading || !data ? null : (
          <div className="flex flex-col gap-3">
            <div className="grid grid-cols-6 items-end gap-3" style={{ height: '8rem' }}>
              {data.trend.map((t) => (
                <div key={t.month} className="flex h-full items-end justify-center gap-1.5">
                  <div
                    title={`${t.newSubscribers} new`}
                    className="w-3 rounded-t-full bg-border-strong"
                    style={{ height: `${Math.max(4, (t.newSubscribers / trendMax) * 100)}%` }}
                  />
                  <div
                    title={`${t.paidCompanies} paid`}
                    className="w-3 rounded-t-full bg-brand-600"
                    style={{ height: `${Math.max(4, (t.paidCompanies / trendMax) * 100)}%` }}
                  />
                </div>
              ))}
            </div>
            <div className="grid grid-cols-6 gap-3 text-center text-xs text-content-tertiary">
              {data.trend.map((t) => (
                <span key={t.month}>{monthLabel(t.month)}</span>
              ))}
            </div>
            <div className="flex items-center gap-4 text-xs text-content-secondary">
              <span className="flex items-center gap-1.5"><span className="h-2 w-2 rounded-full bg-border-strong" /> New subscribers</span>
              <span className="flex items-center gap-1.5"><span className="h-2 w-2 rounded-full bg-brand-600" /> Companies that paid</span>
            </div>
          </div>
        )}
      </InfoPanel>

      <p className="text-xs text-content-tertiary">
        Each organization&apos;s staff, clients, sites and operations are private to that organization. They are never
        available to the platform owner.
      </p>
    </>
  );
}
