import { useState } from 'react';
import { Link, Navigate, useParams } from 'react-router-dom';
import { PageContainer } from '@/components/ui/PageContainer';
import { PageHeader } from '@/components/ui/PageHeader';
import { ErrorAlert } from '@/components/ui/ErrorAlert';
import { StatusBadge, type StatusTone } from '@/components/ui/StatusBadge';
import { ownerDashboardService } from '@/features/ownerDashboard/services/ownerDashboardService';
import { useLive } from '@/features/ownerDashboard/hooks';
import { DRILL_TITLES, isDrillKind } from '@/features/ownerDashboard/utils/cards';

const PAGE = 25;
const SEV: Record<string, StatusTone> = { critical: 'danger', high: 'danger', medium: 'warning', low: 'neutral' };

/** The records behind a dashboard card, each linking to its own page. Scope is enforced by the database for the signed-in role. */
export function DrilldownPage() {
  const { kind } = useParams();
  const [page, setPage] = useState(1);
  const valid = isDrillKind(kind);
  const { data, error, loading } = useLive(() => (valid ? ownerDashboardService.drilldown(kind, PAGE, (page - 1) * PAGE) : Promise.resolve(null)), [kind, page]);
  if (!valid) return <Navigate to="/dashboard" replace />;
  const meta = DRILL_TITLES[kind]!;
  const pages = data ? Math.max(1, Math.ceil(data.total / PAGE)) : 1;
  return (
    <PageContainer>
      <p className="mb-2 text-sm"><Link to="/dashboard" className="focus-ring rounded text-brand-600 hover:underline">← Dashboard</Link></p>
      <PageHeader title={meta.title} description={meta.description} />
      <div className="mt-4"><ErrorAlert message={error} /></div>
      {loading && !data ? <div className="mt-4 h-40 animate-pulse rounded bg-surface-sunken" aria-busy="true" />
        : data && data.rows.length === 0 ? <p className="mt-4 rounded-card border border-border bg-surface-raised p-6 text-sm text-content-secondary">Nothing to show. There are no records in this category right now.</p>
        : data ? (
          <>
            <ul className="mt-4 divide-y divide-border rounded-card border border-border bg-surface-raised">
              {data.rows.map((r) => (
                <li key={`${r.id}`}>
                  <Link to={r.href} className="focus-ring flex flex-wrap items-center justify-between gap-2 px-4 py-3 text-sm hover:bg-surface-sunken">
                    <span>
                      <span className="block font-medium text-content-primary">{r.title}</span>
                      {r.subtitle && <span className="block text-xs text-content-secondary">{r.subtitle}</span>}
                    </span>
                    <span className="flex items-center gap-3 text-xs text-content-tertiary">
                      {r.due && <time dateTime={r.due}>{new Date(r.due).toLocaleDateString('en-ZA', { timeZone: 'Africa/Johannesburg', day: 'numeric', month: 'short', year: 'numeric' })}</time>}
                      {r.severity && <StatusBadge label={r.severity} tone={SEV[r.severity] ?? 'neutral'} />}
                    </span>
                  </Link>
                </li>
              ))}
            </ul>
            <nav className="mt-3 flex items-center justify-between text-xs text-content-secondary" aria-label="Pages">
              <span>{data.total} record{data.total === 1 ? '' : 's'} · page {page} of {pages}</span>
              <span className="flex gap-2">
                <button type="button" disabled={page <= 1} onClick={() => setPage(page - 1)} className="focus-ring rounded border border-border-strong px-2.5 py-1 disabled:opacity-40">Previous</button>
                <button type="button" disabled={page >= pages} onClick={() => setPage(page + 1)} className="focus-ring rounded border border-border-strong px-2.5 py-1 disabled:opacity-40">Next</button>
              </span>
            </nav>
          </>
        ) : null}
    </PageContainer>
  );
}
