import { ownerDashboardService } from '@/features/ownerDashboard/services/ownerDashboardService';
import { useLive } from '@/features/ownerDashboard/hooks';
import { StatusBadge, type StatusTone } from '@/components/ui/StatusBadge';

const TONE: Record<string, StatusTone> = { active: 'success', trialing: 'info', past_due: 'danger', cancelled: 'neutral' };
const money = (n: number, c: string) => new Intl.NumberFormat('en-ZA', { style: 'currency', currency: c }).format(n);

/** The organisation's own plan and invoices. Only organisation administrators can load it; the server enforces that. */
export function SubscriptionPanel() {
  const { data, error, loading } = useLive(() => ownerDashboardService.subscription(), [], 0);
  return (
    <section aria-labelledby="sub-panel" className="rounded-card border border-border bg-surface-raised p-5">
      <h2 id="sub-panel" className="text-sm font-semibold tracking-tight text-content-primary">Subscription and billing</h2>
      {loading && !data ? <div className="mt-3 h-20 animate-pulse rounded bg-surface-sunken" aria-hidden="true" />
        : error ? <p role="alert" className="mt-3 text-sm text-danger-600">Subscription details could not be loaded.</p>
        : !data?.subscription ? <p className="mt-3 text-sm text-content-secondary">No subscription is recorded for this organisation yet. Contact Auris Nexus to set one up.</p>
        : (
          <div className="mt-3 space-y-3 text-sm">
            <div className="flex flex-wrap items-center gap-x-6 gap-y-1">
              <span className="font-medium text-content-primary">{data.subscription.plan_name}</span>
              <StatusBadge label={data.subscription.status.replace('_', ' ')} tone={TONE[data.subscription.status] ?? 'neutral'} />
              <span className="text-content-secondary">{money(Number(data.subscription.monthly_amount), data.subscription.currency)} / month</span>
              <span className="text-content-secondary">{data.subscription.renews_at ? `Renews ${data.subscription.renews_at}` : 'No renewal date recorded'}</span>
            </div>
            <div className="flex flex-wrap gap-x-6 gap-y-1 text-content-secondary">
              <span>Outstanding: <strong className="text-content-primary">{money(Number(data.outstanding), data.subscription.currency)}</strong></span>
              <span>Failed payments (90 days): <strong className={data.failed_payments_90d > 0 ? 'text-danger-600' : 'text-content-primary'}>{data.failed_payments_90d}</strong></span>
            </div>
            {data.invoices.length > 0 && (
              <div className="overflow-x-auto">
                <table className="w-full min-w-[28rem] text-left text-xs">
                  <caption className="sr-only">Recent invoices</caption>
                  <thead className="text-content-tertiary"><tr><th scope="col" className="py-1 font-medium">Month</th><th scope="col" className="font-medium">Invoiced</th><th scope="col" className="font-medium">Received</th><th scope="col" className="font-medium">Balance</th><th scope="col" className="font-medium">Status</th></tr></thead>
                  <tbody className="divide-y divide-border">
                    {data.invoices.slice(0, 6).map((i) => (
                      <tr key={i.period_month}><td className="py-1.5">{i.period_month.slice(0, 7)}</td><td>{money(Number(i.amount_due), i.currency)}</td><td>{money(Number(i.net_received), i.currency)}</td><td>{money(Number(i.balance), i.currency)}</td><td>{i.status}</td></tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
            <ul className="list-disc space-y-0.5 pl-5 text-xs text-content-tertiary">
              {data.unavailable.map((u) => <li key={u}>{u}</li>)}
            </ul>
          </div>
        )}
    </section>
  );
}
