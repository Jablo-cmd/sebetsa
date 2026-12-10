import { useEffect, useMemo, useState } from 'react';
import { PageContainer } from '@/components/ui/PageContainer';
import { PageHeader } from '@/components/ui/PageHeader';
import { ErrorAlert } from '@/components/ui/ErrorAlert';
import { LoadingBlock } from '@/components/ui/LoadingBlock';
import { InfoPanel, EmptyPanelMessage } from '@/features/dashboard/components/DashboardPrimitives';
import { platformAdminService } from '@/features/platformAdmin/services/platformAdminService';
import type { Overview, RevenuePoint } from '@/features/platformAdmin/services/platformAdminService';
import { RANGE_LABELS, money, rangeDates } from '@/features/platformAdmin/utils/format';
import type { RangeKey } from '@/features/platformAdmin/utils/format';
import { getDbErrorMessage } from '@/lib/dbErrors';

const RANGES: RangeKey[] = ['30d', '90d', 'ytd', '12m'];

function label(bucket: string, grain: 'day' | 'month'): string {
  const d = new Date(`${bucket}T00:00:00`);
  return grain === 'day' ? d.toLocaleDateString(undefined, { day: 'numeric', month: 'short' }) : d.toLocaleDateString(undefined, { month: 'short', year: '2-digit' });
}

/**
 * Revenue analytics. Invoiced, collected, refunded and outstanding are kept
 * apart on purpose (see docs/PLATFORM_OWNER_DASHBOARD.md); MRR is the current
 * sum of paying plans, never a sum of payments received.
 */
export function RevenueAnalyticsPage() {
  const [range, setRange] = useState<RangeKey>('12m');
  const [grain, setGrain] = useState<'day' | 'month'>('month');
  const [points, setPoints] = useState<RevenuePoint[] | null>(null);
  const [overview, setOverview] = useState<Overview | null>(null);
  const [error, setError] = useState<string | null>(null);

  const effectiveGrain = range === '30d' ? grain : 'month';

  useEffect(() => {
    let cancelled = false;
    setPoints(null);
    setOverview(null);
    setError(null);
    const { from, to } = rangeDates(range);
    Promise.all([platformAdminService.getRevenueSeries(from, to, effectiveGrain), platformAdminService.getOverview(from, to)])
      .then(([series, ov]) => {
        if (cancelled) return;
        setPoints(series);
        setOverview(ov);
      })
      .catch((e) => !cancelled && setError(getDbErrorMessage(e, 'Failed to load revenue analytics.')));
    return () => {
      cancelled = true;
    };
  }, [range, effectiveGrain]);

  const currencies = useMemo(() => Array.from(new Set((points ?? []).map((p) => p.currency))).sort(), [points]);

  return (
    <PageContainer>
      <PageHeader
        title="Analytics & Revenue"
        description="Invoiced, collected, refunded and outstanding are separate figures. Recurring revenue comes from current plans, not from payments received."
        action={
          <div className="flex items-center gap-2">
            <label className="flex items-center gap-2 text-xs text-content-secondary">
              Period
              <select value={range} onChange={(e) => setRange(e.target.value as RangeKey)} className="focus-ring rounded-lg border border-border bg-surface-raised px-2.5 py-1.5 text-sm text-content-primary">
                {RANGES.map((k) => (
                  <option key={k} value={k}>{RANGE_LABELS[k]}</option>
                ))}
              </select>
            </label>
            {range === '30d' && (
              <label className="flex items-center gap-2 text-xs text-content-secondary">
                Group by
                <select value={grain} onChange={(e) => setGrain(e.target.value as 'day' | 'month')} className="focus-ring rounded-lg border border-border bg-surface-raised px-2.5 py-1.5 text-sm text-content-primary">
                  <option value="month">Month</option>
                  <option value="day">Day</option>
                </select>
              </label>
            )}
          </div>
        }
      />
      <ErrorAlert message={error} />
      {!points && !error ? (
        <LoadingBlock label="Loading revenue…" />
      ) : (
        <div className="mt-6 flex flex-col gap-6">
          {overview && (
            <div className="grid grid-cols-1 gap-4 md:grid-cols-3">
              {overview.recurring.length === 0 ? (
                <InfoPanel title="Recurring revenue"><EmptyPanelMessage message="No paying subscriptions yet." /></InfoPanel>
              ) : (
                overview.recurring.map((r) => (
                  <InfoPanel key={r.currency} title={`Recurring revenue (${r.currency})`}>
                    <dl className="grid grid-cols-3 gap-2 text-sm">
                      <div><dt className="text-xs text-content-tertiary">MRR</dt><dd className="font-display text-xl font-semibold">{money(r.mrr, r.currency)}</dd></div>
                      <div><dt className="text-xs text-content-tertiary">ARR</dt><dd className="font-display text-xl font-semibold">{money(r.arr, r.currency)}</dd></div>
                      <div><dt className="text-xs text-content-tertiary">Paying</dt><dd className="font-display text-xl font-semibold">{r.paying}</dd></div>
                    </dl>
                  </InfoPanel>
                ))
              )}
              <InfoPanel title="Churn and growth">
                <p className="text-sm text-content-secondary">
                  {overview.churn.available ? '' : `Churn unavailable. ${overview.churn.reason ?? ''}`}
                </p>
                <p className="mt-2 text-sm text-content-secondary">
                  {overview.organizations.registeredInRange} organisations registered in this period ({overview.organizations.registeredInPrevious} in the previous one).
                </p>
              </InfoPanel>
            </div>
          )}

          {currencies.length === 0 ? (
            <InfoPanel title="Revenue by period"><EmptyPanelMessage message="No invoices or payments recorded in this period." /></InfoPanel>
          ) : (
            currencies.map((cur) => {
              const rows = (points ?? []).filter((p) => p.currency === cur);
              const max = Math.max(1, ...rows.flatMap((r) => [r.invoiced, r.collected]));
              return (
                <InfoPanel key={cur} title={`Invoiced and collected (${cur})`}>
                  <div role="img" aria-label={`Bar chart of invoiced and collected ${cur} by ${effectiveGrain}`} className="flex h-40 items-end gap-2 overflow-x-auto pb-1">
                    {rows.map((r) => (
                      <div key={r.bucket} className="flex h-full min-w-[2.5rem] flex-1 flex-col justify-end gap-1">
                        <div className="flex h-full items-end justify-center gap-1">
                          <div title={`Invoiced ${money(r.invoiced, cur)}`} className="w-3 rounded-t bg-border-strong" style={{ height: `${Math.max(2, (r.invoiced / max) * 100)}%` }} />
                          <div title={`Collected ${money(r.collected, cur)}`} className="w-3 rounded-t bg-brand-600" style={{ height: `${Math.max(2, (r.collected / max) * 100)}%` }} />
                        </div>
                        <span className="text-center text-[0.65rem] text-content-tertiary">{label(r.bucket, effectiveGrain)}</span>
                      </div>
                    ))}
                  </div>
                  <div className="mt-2 flex items-center gap-4 text-xs text-content-secondary">
                    <span className="flex items-center gap-1.5"><span className="h-2 w-2 rounded-full bg-border-strong" /> Invoiced</span>
                    <span className="flex items-center gap-1.5"><span className="h-2 w-2 rounded-full bg-brand-600" /> Collected (payments received)</span>
                  </div>
                  <div className="mt-4 overflow-x-auto">
                    <table className="w-full text-left text-sm">
                      <caption className="sr-only">Revenue by {effectiveGrain} in {cur}</caption>
                      <thead className="text-xs text-content-tertiary">
                        <tr><th scope="col" className="py-1 pr-3 font-medium">{effectiveGrain === 'day' ? 'Day' : 'Month'}</th><th scope="col" className="py-1 pr-3 text-right font-medium">Invoiced</th><th scope="col" className="py-1 pr-3 text-right font-medium">Collected</th><th scope="col" className="py-1 pr-3 text-right font-medium">Refunds and reversals</th><th scope="col" className="py-1 text-right font-medium">Waived</th></tr>
                      </thead>
                      <tbody>
                        {rows.map((r) => (
                          <tr key={r.bucket} className="border-t border-border">
                            <th scope="row" className="py-1.5 pr-3 font-normal">{label(r.bucket, effectiveGrain)}</th>
                            <td className="py-1.5 pr-3 text-right">{money(r.invoiced, cur)}</td>
                            <td className="py-1.5 pr-3 text-right">{money(r.collected, cur)}</td>
                            <td className="py-1.5 pr-3 text-right">{money(r.refundsReversals, cur)}</td>
                            <td className="py-1.5 text-right">{money(r.waivers, cur)}</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </InfoPanel>
              );
            })
          )}

          {overview && overview.receivables.length > 0 && (
            <InfoPanel title="Outstanding receivables (today)">
              <ul className="text-sm">
                {overview.receivables.map((r) => (
                  <li key={r.currency}>{money(r.outstanding, r.currency)} still owed on invoices ({r.currency})</li>
                ))}
              </ul>
            </InfoPanel>
          )}
        </div>
      )}
    </PageContainer>
  );
}
