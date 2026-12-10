import { useState } from 'react';
import { Link } from 'react-router-dom';
import { ownerDashboardService, type SiteStatus } from '@/features/ownerDashboard/services/ownerDashboardService';
import { useLive } from '@/features/ownerDashboard/hooks';
import { ErrorAlert } from '@/components/ui/ErrorAlert';
import { StatusBadge, type StatusTone } from '@/components/ui/StatusBadge';

const PAGE = 10;
const STATUS: Record<SiteStatus, { label: string; tone: StatusTone }> = {
  operational: { label: 'Operational', tone: 'success' },
  attention: { label: 'Attention required', tone: 'danger' },
  not_configured: { label: 'Not yet configured', tone: 'neutral' },
  inactive: { label: 'Inactive', tone: 'neutral' },
};

export function SiteBreakdown() {
  const [search, setSearch] = useState('');
  const [applied, setApplied] = useState('');
  const [status, setStatus] = useState<SiteStatus | ''>('');
  const [page, setPage] = useState(1);
  const { data, error, loading } = useLive(
    () => ownerDashboardService.sites({ search: applied, status, limit: PAGE, offset: (page - 1) * PAGE }),
    [applied, status, page],
  );
  const pages = data ? Math.max(1, Math.ceil(data.total / PAGE)) : 1;
  const field = 'focus-ring rounded-lg border border-border-strong bg-surface-raised px-2.5 py-1.5 text-sm text-content-primary';

  return (
    <section aria-labelledby="site-breakdown" className="rounded-card border border-border bg-surface-raised p-5">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h2 id="site-breakdown" className="text-sm font-semibold tracking-tight text-content-primary">Sites today</h2>
          <p className="mt-0.5 text-xs text-content-tertiary">A site is “attention required” only for a recorded reason, never because data is missing.</p>
        </div>
        <form role="search" className="flex flex-wrap items-end gap-2" onSubmit={(e) => { e.preventDefault(); setApplied(search); setPage(1); }}>
          <label className="flex flex-col gap-1 text-xs text-content-secondary">Search sites
            <input value={search} onChange={(e) => setSearch(e.target.value)} className={field} placeholder="Site name" />
          </label>
          <label className="flex flex-col gap-1 text-xs text-content-secondary">Status
            <select value={status} onChange={(e) => { setStatus(e.target.value as SiteStatus | ''); setPage(1); }} className={field}>
              <option value="">All</option><option value="attention">Attention required</option><option value="operational">Operational</option>
              <option value="not_configured">Not yet configured</option><option value="inactive">Inactive</option>
            </select>
          </label>
          <button type="submit" className="focus-ring rounded-lg border border-border-strong px-3 py-1.5 text-sm text-content-primary hover:bg-surface-sunken">Search</button>
        </form>
      </div>
      <div className="mt-3"><ErrorAlert message={error} /></div>
      {!data && !error ? (
        <div className="mt-3 h-32 animate-pulse rounded bg-surface-sunken" aria-busy={loading} />
      ) : data && data.rows.length === 0 ? (
        <p className="mt-3 text-sm text-content-secondary">{applied || status ? 'No site matches these filters.' : 'No sites yet. Add a site to start planning shifts and tasks.'}</p>
      ) : data ? (
        <>
          <div className="relative mt-3 overflow-x-auto">
            <table className="w-full min-w-[56rem] text-left text-sm">
              <caption className="sr-only">Site-by-site operations for today</caption>
              <thead className="border-b border-border text-xs text-content-tertiary">
                <tr>
                  <th scope="col" className="py-2 pr-3 font-medium">Site</th><th scope="col" className="px-2 font-medium">Status</th>
                  <th scope="col" className="px-2 font-medium">Staff</th><th scope="col" className="px-2 font-medium">Shifts</th>
                  <th scope="col" className="px-2 font-medium">Checked in</th><th scope="col" className="px-2 font-medium">Tasks open</th>
                  <th scope="col" className="px-2 font-medium">Overdue</th><th scope="col" className="px-2 font-medium">Incidents</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-border">
                {data.rows.map((r) => (
                  <tr key={r.id} className="align-top">
                    <td className="py-2.5 pr-3">
                      <Link to={`/sites/${r.id}`} className="focus-ring rounded font-medium text-content-primary hover:underline">{r.name}</Link>
                      <div className="text-xs text-content-tertiary">{[r.client_name, r.supervisors && `Supervisor: ${r.supervisors}`].filter(Boolean).join(' · ') || '—'}</div>
                      {r.reasons.length > 0 && <div className="mt-0.5 text-xs text-content-secondary">{r.reasons.join(' · ')}</div>}
                    </td>
                    <td className="px-2 py-2.5"><StatusBadge label={STATUS[r.site_status].label} tone={STATUS[r.site_status].tone} /></td>
                    <td className="px-2 py-2.5">{r.assigned}</td>
                    <td className="px-2 py-2.5">{r.shifts_today}</td>
                    <td className="px-2 py-2.5">{r.checked_in}/{r.shifts_today}</td>
                    <td className="px-2 py-2.5">{r.tasks_outstanding}</td>
                    <td className={`px-2 py-2.5 ${r.tasks_overdue > 0 ? 'font-semibold text-danger-600' : ''}`}>{r.tasks_overdue}</td>
                    <td className={`px-2 py-2.5 ${r.high_incidents > 0 ? 'font-semibold text-danger-600' : ''}`}>{r.open_incidents}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <nav className="mt-3 flex items-center justify-between text-xs text-content-secondary" aria-label="Site pages">
            <span>{data.total} site{data.total === 1 ? '' : 's'} · page {page} of {pages}</span>
            <span className="flex gap-2">
              <button type="button" disabled={page <= 1} onClick={() => setPage(page - 1)} className="focus-ring rounded border border-border-strong px-2.5 py-1 disabled:opacity-40">Previous</button>
              <button type="button" disabled={page >= pages} onClick={() => setPage(page + 1)} className="focus-ring rounded border border-border-strong px-2.5 py-1 disabled:opacity-40">Next</button>
            </span>
          </nav>
        </>
      ) : null}
    </section>
  );
}
