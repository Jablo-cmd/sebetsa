import { useState } from 'react';
import { Link } from 'react-router-dom';
import { PageContainer } from '@/components/ui/PageContainer';
import { PageHeader } from '@/components/ui/PageHeader';
import { ErrorAlert } from '@/components/ui/ErrorAlert';
import { ownerDashboardService, type TrendPoint } from '@/features/ownerDashboard/services/ownerDashboardService';
import { useLive } from '@/features/ownerDashboard/hooks';
import { pct } from '@/features/ownerDashboard/utils/cards';
import { addDaysToIsoDate, todayInTimeZone } from '@/lib/businessDate';

const RANGES = [
  { key: '7', label: 'Last 7 days', days: 6, grain: 'day' as const },
  { key: '30', label: 'Last 30 days', days: 29, grain: 'day' as const },
  { key: '90', label: 'Last 90 days', days: 89, grain: 'week' as const },
  { key: '365', label: 'Last 12 months', days: 364, grain: 'month' as const },
];

function Bars({ title, points, value, max, unit }: { title: string; points: TrendPoint[]; value: (p: TrendPoint) => number | null; max: number; unit: string }) {
  const values = points.map((p) => value(p));
  const hasData = values.some((v) => v !== null);
  return (
    <figure className="rounded-card border border-border bg-surface-raised p-4">
      <figcaption className="text-sm font-semibold text-content-primary">{title}</figcaption>
      {!hasData ? <p className="mt-2 text-sm text-content-secondary">No data in this period.</p> : (
        <>
          <div role="img" aria-label={`${title}: ${points.map((p, i) => `${p.bucket} ${values[i] ?? 'no data'}${unit}`).join(', ')}`} className="mt-3 flex h-28 items-end gap-0.5">
            {points.map((p, i) => {
              const v = values[i] ?? null;
              return <div key={p.bucket} title={`${p.bucket}: ${v ?? 'no data'}${v === null ? '' : unit}`} className="min-w-[2px] flex-1 rounded-t bg-brand-500" style={{ height: `${v === null ? 0 : Math.max(2, (v / max) * 100)}%` }} />;
            })}
          </div>
          <div className="mt-1 flex justify-between text-[10px] text-content-tertiary"><span>{points[0]?.bucket}</span><span>{points[points.length - 1]?.bucket}</span></div>
        </>
      )}
    </figure>
  );
}

/** Trends from real shift, attendance, task and incident records. Every bar can be read in the table below it. */
export function OwnerAnalyticsPage() {
  const [range, setRange] = useState('30');
  const r = RANGES.find((x) => x.key === range) ?? RANGES[1]!;
  const to = todayInTimeZone();
  const from = addDaysToIsoDate(to, -r.days);
  const { data, error, loading } = useLive(() => ownerDashboardService.trends(from, to, r.grain), [from, to, r.grain], 0);
  const pts = data?.series ?? [];
  const totals = pts.reduce((a, p) => ({ shifts: a.shifts + p.shifts, attended: a.attended + p.attended, late: a.late + p.late, due: a.due + p.tasks_due, done: a.done + p.tasks_completed, inc: a.inc + p.incidents_opened }), { shifts: 0, attended: 0, late: 0, due: 0, done: 0, inc: 0 });
  return (
    <PageContainer>
      <p className="mb-2 text-sm"><Link to="/dashboard" className="focus-ring rounded text-brand-600 hover:underline">← Dashboard</Link></p>
      <PageHeader title="Reports and trends" description="Attendance, task completion and incidents over time, from your own records." action={
        <label className="flex flex-col gap-1 text-xs text-content-secondary">Period
          <select value={range} onChange={(e) => setRange(e.target.value)} className="focus-ring rounded-lg border border-border-strong bg-surface-raised px-2.5 py-1.5 text-sm text-content-primary">
            {RANGES.map((x) => <option key={x.key} value={x.key}>{x.label}</option>)}
          </select>
        </label>} />
      <div className="mt-4"><ErrorAlert message={error} /></div>
      {loading && !data ? <div className="mt-4 h-48 animate-pulse rounded bg-surface-sunken" aria-busy="true" /> : data && (
        <div className="mt-4 space-y-5">
          <dl className="grid grid-cols-2 gap-3 sm:grid-cols-4">
            {[
              ['Shifts', String(totals.shifts)],
              ['Attendance rate', pct(totals.attended, totals.shifts) === null ? 'No shifts' : `${pct(totals.attended, totals.shifts)}%`],
              ['Task completion', pct(totals.done, totals.due) === null ? 'No tasks due' : `${pct(totals.done, totals.due)}%`],
              ['Incidents reported', String(totals.inc)],
            ].map(([k, v]) => <div key={k} className="rounded-card border border-border bg-surface-raised p-4"><dt className="text-xs text-content-secondary">{k}</dt><dd className="mt-1 font-display text-2xl font-semibold text-content-primary">{v}</dd></div>)}
          </dl>
          <div className="grid gap-4 md:grid-cols-3">
            <Bars title="Attendance rate" points={pts} value={(p) => pct(p.attended, p.shifts)} max={100} unit="%" />
            <Bars title="Task completion rate" points={pts} value={(p) => pct(p.tasks_completed, p.tasks_due)} max={100} unit="%" />
            <Bars title="Incidents reported" points={pts} value={(p) => p.incidents_opened} max={Math.max(1, ...pts.map((p) => p.incidents_opened))} unit="" />
          </div>
          <section aria-labelledby="by-site" className="rounded-card border border-border bg-surface-raised p-5">
            <h2 id="by-site" className="text-sm font-semibold text-content-primary">By site</h2>
            {data.by_site.length === 0 ? <p className="mt-2 text-sm text-content-secondary">No sites yet.</p> : (
              <div className="relative mt-2 overflow-x-auto"><table className="w-full min-w-[32rem] text-left text-sm">
                <caption className="sr-only">Shifts, tasks and incidents by site for the selected period</caption>
                <thead className="border-b border-border text-xs text-content-tertiary"><tr><th scope="col" className="py-2 font-medium">Site</th><th scope="col" className="font-medium">Shifts</th><th scope="col" className="font-medium">Tasks due</th><th scope="col" className="font-medium">Completed</th><th scope="col" className="font-medium">Incidents</th></tr></thead>
                <tbody className="divide-y divide-border">{data.by_site.map((s) => <tr key={s.id}><td className="py-2"><Link to={`/sites/${s.id}`} className="focus-ring rounded hover:underline">{s.name}</Link></td><td>{s.shifts}</td><td>{s.tasks_due}</td><td>{s.tasks_completed}{s.tasks_due > 0 ? ` (${pct(s.tasks_completed, s.tasks_due)}%)` : ''}</td><td>{s.incidents}</td></tr>)}</tbody>
              </table></div>
            )}
          </section>
          <details className="rounded-card border border-border bg-surface-raised p-4 text-sm">
            <summary className="focus-ring cursor-pointer rounded font-medium text-content-primary">What these reports cannot show yet</summary>
            <ul className="mt-2 list-disc space-y-1 pl-5 text-content-secondary">{data.unavailable.map((u) => <li key={u}>{u}</li>)}</ul>
          </details>
        </div>
      )}
    </PageContainer>
  );
}
