import { useState } from 'react';
import { Link } from 'react-router-dom';
import { PageContainer } from '@/components/ui/PageContainer';
import { PageHeader } from '@/components/ui/PageHeader';
import { ErrorAlert } from '@/components/ui/ErrorAlert';
import { StatusBadge, type StatusTone } from '@/components/ui/StatusBadge';
import { ownerDashboardService } from '@/features/ownerDashboard/services/ownerDashboardService';
import { useLive } from '@/features/ownerDashboard/hooks';
import { STATE_LABELS } from '@/features/ownerDashboard/utils/cards';

const PAGE = 25;
const TONE: Record<string, StatusTone> = { absent: 'danger', unaccounted: 'danger', overdue_check_in: 'warning', awaiting_check_in: 'info' };
const time = (iso: string) => new Date(iso).toLocaleTimeString('en-ZA', { timeZone: 'Africa/Johannesburg', hour: '2-digit', minute: '2-digit' });

/** Employees whose attendance needs attention today: their shift, site and exact state. */
export function AttendanceAttentionPage() {
  const [page, setPage] = useState(1);
  const { data, error, loading } = useLive(() => ownerDashboardService.attendanceAttention(PAGE, (page - 1) * PAGE), [page]);
  const pages = data ? Math.max(1, Math.ceil(data.total / PAGE)) : 1;
  return (
    <PageContainer>
      <p className="mb-2 text-sm"><Link to="/dashboard" className="focus-ring rounded text-brand-600 hover:underline">← Dashboard</Link></p>
      <PageHeader title="Attendance needing attention" description="An employee is only listed as absent if someone recorded it. A shift that ended with no record is shown as exactly that. Times are South African time." />
      <div className="mt-4"><ErrorAlert message={error} /></div>
      {loading && !data ? <div className="mt-4 h-40 animate-pulse rounded bg-surface-sunken" aria-busy="true" />
        : data && data.rows.length === 0 ? <p className="mt-4 rounded-card border border-border bg-surface-raised p-6 text-sm text-content-secondary">Everyone scheduled today is accounted for.</p>
        : data ? (
          <>
            <div className="relative mt-4 overflow-x-auto rounded-card border border-border bg-surface-raised">
              <table className="w-full min-w-[40rem] text-left text-sm">
                <caption className="sr-only">Employees whose attendance needs attention today</caption>
                <thead className="border-b border-border text-xs text-content-tertiary"><tr><th scope="col" className="px-4 py-2 font-medium">Employee</th><th scope="col" className="px-2 font-medium">Site</th><th scope="col" className="px-2 font-medium">Shift</th><th scope="col" className="px-2 font-medium">State</th></tr></thead>
                <tbody className="divide-y divide-border">
                  {data.rows.map((r) => (
                    <tr key={r.shift_id}>
                      <td className="px-4 py-2.5"><Link to={`/employees/${r.employee_id}`} className="focus-ring rounded font-medium hover:underline">{r.employee_name || 'Employee'}</Link></td>
                      <td className="px-2"><Link to={`/sites/${r.site_id}`} className="focus-ring rounded hover:underline">{r.site_name ?? '—'}</Link></td>
                      <td className="px-2">{time(r.starts_at)}–{time(r.ends_at)}</td>
                      <td className="px-2"><StatusBadge label={STATE_LABELS[r.state] ?? r.state} tone={TONE[r.state] ?? 'neutral'} /></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <nav className="mt-3 flex items-center justify-between text-xs text-content-secondary" aria-label="Pages">
              <span>{data.total} shift{data.total === 1 ? '' : 's'} · page {page} of {pages}</span>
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
