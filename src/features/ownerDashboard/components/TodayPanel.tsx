import { Link } from 'react-router-dom';
import type { OwnerSummary } from '@/features/ownerDashboard/services/ownerDashboardService';

function Row({ label, value, to, hint }: { label: string; value: number; to?: string; hint?: string }) {
  const body = (
    <>
      <span className="text-content-secondary">{label}{hint && <span className="ml-1 text-xs text-content-tertiary">({hint})</span>}</span>
      <span className="font-semibold text-content-primary">{value}</span>
    </>
  );
  return to
    ? <Link to={to} className="focus-ring flex items-center justify-between rounded py-1.5 text-sm hover:bg-surface-sunken">{body}</Link>
    : <div className="flex items-center justify-between py-1.5 text-sm">{body}</div>;
}

/**
 * Today's operations. Attendance states are precise: a shift that has not
 * started is "yet to start", and a missing record is only "no record" once the
 * shift has ended — it is never reported as an absence.
 */
export function TodayPanel({ summary, date, timezone }: { summary: OwnerSummary | null; date: string | null; timezone: string | null }) {
  const t = summary?.today;
  return (
    <section aria-labelledby="today-ops" className="rounded-card border border-border bg-surface-raised p-5">
      <h2 id="today-ops" className="text-sm font-semibold tracking-tight text-content-primary">Today’s operations</h2>
      {date && <p className="mt-0.5 text-xs text-content-tertiary">Business date {date} ({timezone})</p>}
      {!t || !summary ? (
        <div className="mt-3 h-40 animate-pulse rounded bg-surface-sunken" aria-hidden="true" />
      ) : t.shifts === 0 ? (
        <p className="mt-3 text-sm text-content-secondary">No shifts are scheduled for today.</p>
      ) : (
        <div className="mt-3 grid gap-x-8 sm:grid-cols-2">
          <div className="divide-y divide-border">
            <Row label="Scheduled shifts" value={t.shifts} to="/schedule" />
            <Row label="Yet to start" value={t.upcoming} />
            <Row label="Active now" value={t.on_duty} to="/attendance" />
            <Row label="Completed" value={t.completed} to="/attendance" />
            <Row label="Late arrivals" value={t.late} to="/attendance" />
          </div>
          <div className="divide-y divide-border">
            <Row label="Employees checked in" value={t.employees_checked_in} />
            <Row label="Awaiting check-in" value={t.awaiting_check_in} hint="started under 30 min ago" />
            <Row label="Overdue check-in" value={t.overdue_check_in} to="/dashboard/attendance" hint="30+ min, shift still running" />
            <Row label="Recorded absent" value={t.absent} to="/dashboard/attendance" />
            <Row label="Ended, nothing recorded" value={t.unaccounted} to="/dashboard/attendance" />
          </div>
          <div className="mt-2 divide-y divide-border sm:col-span-2 sm:grid sm:grid-cols-2 sm:gap-x-8 sm:divide-y-0">
            <Row label="Tasks completed today" value={summary.tasks.completed_today} to="/dashboard/details/tasks_completed_today" />
            <Row label="Tasks outstanding" value={summary.tasks.outstanding} to="/dashboard/details/tasks_outstanding" />
            <Row label="Sites operating now" value={t.sites_operating} />
            <Row label="Excused" value={t.excused} />
          </div>
        </div>
      )}
    </section>
  );
}
