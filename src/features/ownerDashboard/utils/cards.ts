import type { OwnerSummary } from '@/features/ownerDashboard/services/ownerDashboardService';

export type Tone = 'neutral' | 'warning' | 'danger';

export interface KpiCard {
  key: string;
  label: string;
  value: string;
  description: string;
  to: string;
  tone: Tone;
  /** Honest comparison, or null when there is no reliable history to compare with. */
  comparison: string | null;
}

/** Drill-down kinds accepted by owner_dashboard_drilldown, with page titles. */
export const DRILL_TITLES: Record<string, { title: string; description: string }> = {
  tasks_outstanding: { title: 'Outstanding tasks', description: 'Open, in-progress and escalated tasks. Cancelled tasks are not counted.' },
  tasks_overdue: { title: 'Overdue tasks', description: 'Outstanding tasks that are past their due time.' },
  tasks_awaiting_verification: { title: 'Tasks awaiting verification', description: 'Completed tasks a manager has not yet verified.' },
  tasks_due_today: { title: 'Tasks due today', description: 'Tasks due on today’s business date, excluding cancelled tasks.' },
  tasks_completed_today: { title: 'Tasks completed today', description: 'Tasks completed on today’s business date.' },
  incidents_open: { title: 'Open incidents', description: 'Every incident that is not yet closed.' },
  incidents_high: { title: 'High-priority incidents', description: 'Open incidents rated high or critical.' },
  incidents_awaiting_investigation: { title: 'Incidents awaiting investigation', description: 'Reported or acknowledged, not yet being investigated.' },
  incidents_awaiting_resolution: { title: 'Incidents awaiting resolution', description: 'Under investigation, in corrective action or pending closure.' },
  contracts_active: { title: 'Active contracts', description: 'Contracts currently in force.' },
  contracts_pending: { title: 'Pending contracts', description: 'Contracts still in draft.' },
  contracts_expiring: { title: 'Contracts expiring within 30 days', description: 'Active contracts ending soon, with their client and end date.' },
  contracts_expired: { title: 'Expired contracts', description: 'Contracts marked expired, or active contracts past their end date.' },
  compliance_expiring: { title: 'Compliance records expiring within 30 days', description: 'Site and client compliance records approaching expiry.' },
  compliance_expired: { title: 'Expired compliance records', description: 'Records that have expired and need renewal. Waived records are excluded.' },
  documents_expiring: { title: 'Employee documents expiring within 30 days', description: 'Documents approaching expiry, by employee.' },
  documents_expired: { title: 'Expired employee documents', description: 'Documents past their expiry date.' },
  leave_pending: { title: 'Pending leave requests', description: 'Requests waiting for a decision.' },
  employees_on_leave: { title: 'Employees on leave today', description: 'Approved leave covering today’s business date.' },
  employees_no_assignment: { title: 'Active employees without a current site assignment', description: 'Active employees not assigned to any site today.' },
  assets_attention: { title: 'Assets needing attention', description: 'Assets in maintenance, damaged or lost.' },
  procurement_outstanding: { title: 'Outstanding procurement', description: 'Requested, submitted, approved or ordered requests.' },
  low_stock: { title: 'Low-stock supplies', description: 'Items at or below their reorder level, from the stock movement ledger.' },
};

export const isDrillKind = (kind: string | undefined): kind is string => Boolean(kind && kind in DRILL_TITLES);

/** Whole-number percentage, or null when there is nothing to divide by (never a misleading 0%). */
export function pct(part: number, whole: number): number | null {
  return whole > 0 ? Math.round((part / whole) * 100) : null;
}

const n = (v: number) => v.toLocaleString('en-ZA');

function delta(current: number, previous: number, what: string): string | null {
  if (current === previous) return `Same as ${what}`;
  const diff = current - previous;
  return `${diff > 0 ? '+' : '−'}${Math.abs(diff)} vs ${what}`;
}

/** Share of started shifts that have an attendance outcome. Null if no shift has started. */
export function attendanceCompletion(t: OwnerSummary['today']): number | null {
  const started = t.shifts - t.upcoming - t.excused;
  if (started <= 0) return null;
  return Math.round(((t.on_duty + t.completed) / started) * 100);
}

export function buildKpis(s: OwnerSummary): KpiCard[] {
  const t = s.today;
  const completion = attendanceCompletion(t);
  const notAccounted = t.absent + t.unaccounted + t.overdue_check_in;
  return [
    { key: 'employees', label: 'Total employees', value: n(s.workforce.total), description: `${n(s.workforce.terminated)} terminated, ${n(s.workforce.suspended)} suspended`, to: '/employees', tone: 'neutral', comparison: null },
    { key: 'active', label: 'Active employees', value: n(s.workforce.active), description: `${n(s.workforce.without_assignment)} without a site assignment`, to: '/dashboard/details/employees_no_assignment', tone: s.workforce.without_assignment > 0 ? 'warning' : 'neutral', comparison: null },
    { key: 'on_duty', label: 'On duty now', value: n(t.on_duty), description: `${n(t.employees_checked_in)} of ${n(t.employees_scheduled)} scheduled employees have checked in today`, to: '/attendance', tone: 'neutral', comparison: null },
    { key: 'not_accounted', label: 'Absent or not accounted for', value: n(notAccounted), description: `${n(t.absent)} recorded absent · ${n(t.unaccounted)} shift(s) ended with no record · ${n(t.overdue_check_in)} overdue check-in`, to: '/dashboard/attendance', tone: notAccounted > 0 ? 'danger' : 'neutral', comparison: null },
    { key: 'on_leave', label: 'On leave today', value: n(s.workforce.on_leave_today), description: 'Approved leave covering today', to: '/dashboard/details/employees_on_leave', tone: 'neutral', comparison: null },
    { key: 'clients', label: 'Clients', value: n(s.contracts.clients_total), description: `${n(s.contracts.clients_active)} active`, to: '/clients', tone: 'neutral', comparison: null },
    { key: 'contracts', label: 'Active contracts', value: n(s.contracts.active), description: `${n(s.contracts.expiring_30d)} expiring within 30 days · ${n(s.contracts.pending)} pending`, to: '/dashboard/details/contracts_active', tone: s.contracts.expiring_30d > 0 ? 'warning' : 'neutral', comparison: null },
    { key: 'sites', label: 'Active sites', value: n(s.structure.sites_active), description: `${n(s.structure.sites_total)} registered · ${n(t.sites_operating)} operating right now`, to: '/sites', tone: 'neutral', comparison: null },
    { key: 'shifts', label: 'Shifts today', value: n(t.shifts), description: `${n(t.on_duty)} active · ${n(t.completed)} completed · ${n(t.upcoming)} yet to start`, to: '/schedule', tone: 'neutral', comparison: delta(t.shifts, s.comparison.shifts_yesterday, 'yesterday') },
    { key: 'attendance', label: 'Attendance completion', value: completion === null ? '—' : `${completion}%`, description: completion === null ? 'No shift has started yet, so there is nothing to measure' : 'Started shifts with a clock-in or completed attendance record', to: '/attendance', tone: completion !== null && completion < 80 ? 'warning' : 'neutral', comparison: null },
    { key: 'done', label: 'Tasks completed today', value: n(s.tasks.completed_today), description: `${n(s.tasks.due_today)} due today`, to: '/dashboard/details/tasks_completed_today', tone: 'neutral', comparison: delta(s.tasks.completed_today, s.comparison.tasks_completed_yesterday, 'yesterday') },
    { key: 'outstanding', label: 'Outstanding tasks', value: n(s.tasks.outstanding), description: `${n(s.tasks.awaiting_verification)} completed and awaiting verification`, to: '/dashboard/details/tasks_outstanding', tone: 'neutral', comparison: null },
    { key: 'overdue', label: 'Overdue tasks', value: n(s.tasks.overdue), description: `${n(s.tasks.escalated)} escalated`, to: '/dashboard/details/tasks_overdue', tone: s.tasks.overdue > 0 ? 'danger' : 'neutral', comparison: null },
    { key: 'incidents', label: 'Open incidents', value: n(s.incidents.open), description: `${n(s.incidents.critical)} critical · ${n(s.incidents.high_priority)} high priority`, to: '/dashboard/details/incidents_open', tone: s.incidents.critical > 0 ? 'danger' : s.incidents.open > 0 ? 'warning' : 'neutral', comparison: delta(s.comparison.incidents_last_7_days, s.comparison.incidents_previous_7_days, 'the previous 7 days (reported)') },
    { key: 'records_expiring', label: 'Compliance records expiring', value: n(s.compliance.records_expiring_30d), description: `Next 30 days · ${n(s.compliance.records_expired)} already expired`, to: '/dashboard/details/compliance_expiring', tone: s.compliance.records_expired > 0 ? 'danger' : s.compliance.records_expiring_30d > 0 ? 'warning' : 'neutral', comparison: null },
    { key: 'documents_expiring', label: 'Employee documents expiring', value: n(s.compliance.documents_expiring_30d), description: `Next 30 days · ${n(s.compliance.documents_expired)} already expired`, to: '/dashboard/details/documents_expiring', tone: s.compliance.documents_expired > 0 ? 'danger' : s.compliance.documents_expiring_30d > 0 ? 'warning' : 'neutral', comparison: null },
  ];
}

export interface AttentionItem { key: string; label: string; count: number; to: string; severity: 'danger' | 'warning' }

/** What needs the owner's attention now: only non-zero items, most serious first. */
export function buildAttention(s: OwnerSummary): AttentionItem[] {
  const items: AttentionItem[] = [
    { key: 'critical', label: 'Critical incidents open', count: s.incidents.critical, to: '/dashboard/details/incidents_high', severity: 'danger' },
    { key: 'not_accounted', label: 'Shifts with no attendance outcome', count: s.today.absent + s.today.unaccounted + s.today.overdue_check_in, to: '/dashboard/attendance', severity: 'danger' },
    { key: 'compliance_expired', label: 'Expired compliance records', count: s.compliance.records_expired, to: '/dashboard/details/compliance_expired', severity: 'danger' },
    { key: 'documents_expired', label: 'Expired employee documents', count: s.compliance.documents_expired, to: '/dashboard/details/documents_expired', severity: 'danger' },
    { key: 'contracts_expired', label: 'Contracts past their end date', count: s.contracts.expired, to: '/dashboard/details/contracts_expired', severity: 'danger' },
    { key: 'overdue', label: 'Overdue tasks', count: s.tasks.overdue, to: '/dashboard/details/tasks_overdue', severity: 'warning' },
    { key: 'contracts_expiring', label: 'Contracts expiring within 30 days', count: s.contracts.expiring_30d, to: '/dashboard/details/contracts_expiring', severity: 'warning' },
    { key: 'leave', label: 'Leave requests awaiting a decision', count: s.leave.pending, to: '/dashboard/details/leave_pending', severity: 'warning' },
    { key: 'awaiting_investigation', label: 'Incidents awaiting investigation', count: s.incidents.awaiting_investigation, to: '/dashboard/details/incidents_awaiting_investigation', severity: 'warning' },
    { key: 'verification', label: 'Tasks awaiting verification', count: s.tasks.awaiting_verification, to: '/dashboard/details/tasks_awaiting_verification', severity: 'warning' },
    { key: 'assets', label: 'Assets in maintenance, damaged or lost', count: s.assets.maintenance + s.assets.damaged + s.assets.lost, to: '/dashboard/details/assets_attention', severity: 'warning' },
    { key: 'low_stock', label: 'Supplies at or below reorder level', count: s.assets.low_stock_items, to: '/dashboard/details/low_stock', severity: 'warning' },
    { key: 'procurement', label: 'Procurement requests outstanding', count: s.assets.procurement_outstanding, to: '/dashboard/details/procurement_outstanding', severity: 'warning' },
    { key: 'unassigned', label: 'Active employees without a site', count: s.workforce.without_assignment, to: '/dashboard/details/employees_no_assignment', severity: 'warning' },
  ];
  return items.filter((i) => i.count > 0).sort((a, b) => (a.severity === b.severity ? b.count - a.count : a.severity === 'danger' ? -1 : 1));
}

export const STATE_LABELS: Record<string, string> = {
  absent: 'Recorded absent',
  unaccounted: 'Shift ended, nothing recorded',
  overdue_check_in: 'Overdue check-in',
  awaiting_check_in: 'Awaiting check-in',
};
