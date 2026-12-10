import { useMemo } from 'react';
import { Link } from 'react-router-dom';
import { ownerDashboardService } from '@/features/ownerDashboard/services/ownerDashboardService';
import { useLive } from '@/features/ownerDashboard/hooks';
import { buildAttention, buildKpis } from '@/features/ownerDashboard/utils/cards';
import { KpiGrid } from '@/features/ownerDashboard/components/KpiGrid';
import { AttentionPanel } from '@/features/ownerDashboard/components/AttentionPanel';
import { TodayPanel } from '@/features/ownerDashboard/components/TodayPanel';
import { SiteBreakdown } from '@/features/ownerDashboard/components/SiteBreakdown';
import { SubscriptionPanel } from '@/features/ownerDashboard/components/SubscriptionPanel';
import { ErrorAlert } from '@/components/ui/ErrorAlert';

export interface OwnerDashboardProps {
  /** Organisation-wide roles also see subscription and the business-wide framing; everyone else sees their own scope. */
  orgWide: boolean;
  canSeeSubscription: boolean;
}

export function OwnerDashboard({ orgWide, canSeeSubscription }: OwnerDashboardProps) {
  const { data, error, loading, updatedAt, refresh } = useLive(() => ownerDashboardService.summary(), []);
  const cards = useMemo(() => (data ? buildKpis(data) : null), [data]);
  const attention = useMemo(() => (data ? buildAttention(data) : null), [data]);

  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <p className="text-sm text-content-secondary">
          {orgWide ? 'Your whole business at a glance.' : 'The sites you are responsible for.'}
          {updatedAt && <span className="ml-2 text-xs text-content-tertiary">Updated {updatedAt.toLocaleTimeString('en-ZA', { hour: '2-digit', minute: '2-digit' })} · refreshes every minute</span>}
        </p>
        <span className="flex gap-2">
          <Link to="/dashboard/analytics" className="focus-ring rounded-lg border border-border-strong px-3 py-1.5 text-sm text-content-primary hover:bg-surface-sunken">Reports and trends</Link>
          <button type="button" onClick={() => void refresh()} className="focus-ring rounded-lg border border-border-strong px-3 py-1.5 text-sm text-content-primary hover:bg-surface-sunken">Refresh now</button>
        </span>
      </div>
      <ErrorAlert message={error} />
      <div className="grid gap-5 lg:grid-cols-3">
        <div className="lg:col-span-2"><TodayPanel summary={data} date={data?.business_date ?? null} timezone={data?.timezone ?? null} /></div>
        <AttentionPanel items={attention} />
      </div>
      <KpiGrid cards={cards} loading={loading} />
      <SiteBreakdown />
      {data && data.unavailable.length > 0 && (
        <details className="rounded-card border border-border bg-surface-raised p-4 text-sm">
          <summary className="focus-ring cursor-pointer rounded font-medium text-content-primary">What this dashboard cannot show yet</summary>
          <ul className="mt-2 list-disc space-y-1 pl-5 text-content-secondary">
            {data.unavailable.map((u) => <li key={u.metric}>{u.reason}</li>)}
          </ul>
        </details>
      )}
      {canSeeSubscription && <SubscriptionPanel />}
    </div>
  );
}
