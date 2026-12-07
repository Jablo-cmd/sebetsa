import { useEffect, useState } from 'react';
import { ErrorAlert } from '@/components/ui/ErrorAlert';
import { StatPanel, InfoPanel, EmptyPanelMessage } from '@/features/dashboard/components/DashboardPrimitives';
import { platformService } from '@/features/platform/services/platformService';
import type { PlatformOverviewData } from '@/features/platform/services/platformService';
import { getDbErrorMessage } from '@/lib/dbErrors';

function formatMoney(amount: number, currency: string): string {
  try {
    return new Intl.NumberFormat(undefined, { style: 'currency', currency, maximumFractionDigits: 0 }).format(amount);
  } catch {
    return `${currency} ${amount.toFixed(0)}`;
  }
}

/**
 * The platform owner's home: how many organizations subscribe and what they
 * pay. Deliberately contains no organization-internal data.
 */
export function PlatformOverview() {
  const [data, setData] = useState<PlatformOverviewData | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let mounted = true;
    platformService
      .getOverview()
      .then((d) => mounted && setData(d))
      .catch((e) => mounted && setError(getDbErrorMessage(e, 'Failed to load platform overview.')));
    return () => {
      mounted = false;
    };
  }, []);

  const loading = !data && !error;

  return (
    <>
      <ErrorAlert message={error} />
      <div className="grid grid-cols-2 gap-3 lg:grid-cols-5">
        <StatPanel label="Subscribers" value={data?.totalSubscribers} caption="Organizations onboarded" to="/organizations" isLoading={loading} />
        <StatPanel label="Active" value={data?.activeSubscribers} caption="Currently live" to="/organizations" isLoading={loading} />
        <StatPanel label="Pending" value={data?.pendingSubscribers} caption="Awaiting activation" to="/organizations" isLoading={loading} />
        <StatPanel label="Paying" value={data?.payingCount} caption={`${data?.trialingCount ?? 0} on trial`} to="/organizations" isLoading={loading} />
        <StatPanel label="Past due" value={data?.pastDueCount} caption="Overdue subscriptions" to="/organizations" isLoading={loading} />
      </div>

      <InfoPanel title="Finances">
        {loading ? null : data && data.revenue.length > 0 ? (
          <div className="grid gap-4 sm:grid-cols-2">
            {data.revenue.map((r) => (
              <div key={r.currency} className="flex flex-col gap-1">
                <span className="text-xs font-medium text-content-tertiary">Monthly recurring revenue ({r.currency})</span>
                <span className="font-display text-3xl font-semibold tracking-tight text-content-primary">
                  {formatMoney(r.monthlyRecurring, r.currency)}
                </span>
                <span className="text-xs text-content-tertiary">{formatMoney(r.pastDue, r.currency)} past due</span>
              </div>
            ))}
          </div>
        ) : (
          <EmptyPanelMessage message="No subscription billing recorded yet." />
        )}
      </InfoPanel>
    </>
  );
}
