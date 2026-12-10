import { describe, expect, it } from 'vitest';
import { pct, attendanceCompletion, buildAttention, buildKpis, isDrillKind } from './cards';
import type { OwnerSummary } from '@/features/ownerDashboard/services/ownerDashboardService';

const base: OwnerSummary = {
  as_of: '2026-03-10T08:00:00Z', business_date: '2026-03-10', timezone: 'Africa/Johannesburg',
  workforce: { total: 10, active: 8, on_leave_status: 1, suspended: 0, terminated: 1, without_login: 0, without_assignment: 0, on_leave_today: 1 },
  today: { shifts: 6, upcoming: 1, awaiting_check_in: 0, overdue_check_in: 0, on_duty: 2, completed: 2, absent: 0, excused: 1, unaccounted: 0, late: 0, employees_scheduled: 6, employees_checked_in: 4, employees_not_checked_in: 0, exceptions: 0, sites_operating: 2 },
  tasks: { due_today: 4, completed_today: 3, outstanding: 5, overdue: 0, awaiting_verification: 0, escalated: 0 },
  incidents: { open: 0, high_priority: 0, critical: 0, awaiting_investigation: 0, awaiting_resolution: 0, resolved_last_7_days: 0, health_and_safety_open: 0 },
  compliance: { records_expiring_30d: 0, records_expired: 0, documents_expiring_30d: 0, documents_expired: 0, non_compliant: 0 },
  contracts: { clients_total: 3, clients_active: 3, active: 4, pending: 0, expiring_30d: 0, expired: 0, suspended: 0 },
  structure: { sites_total: 5, sites_active: 4, sites_inactive: 1, sites_onboarding: 0 },
  assets: { total: 0, assigned_to_site: 0, maintenance: 0, damaged: 0, lost: 0, low_stock_items: 0, procurement_pending: 0, procurement_approved: 0, procurement_outstanding: 0 },
  leave: { pending: 0, approved_upcoming: 0, rejected_last_30_days: 0 },
  comparison: { tasks_completed_yesterday: 2, shifts_yesterday: 6, incidents_last_7_days: 1, incidents_previous_7_days: 1 },
  unavailable: [],
};

describe('attendanceCompletion', () => {
  it('measures only shifts that have started and are not excused', () => {
    expect(attendanceCompletion(base.today)).toBe(Math.round((4 / 4) * 100));
  });
  it('is null (not 0%) when nothing has started', () => {
    expect(attendanceCompletion({ ...base.today, shifts: 3, upcoming: 3, on_duty: 0, completed: 0, excused: 0 })).toBeNull();
  });
  it('drops below 100 when started shifts have no outcome', () => {
    expect(attendanceCompletion({ ...base.today, unaccounted: 2, shifts: 8 })).toBe(Math.round((4 / 6) * 100));
  });
});

describe('buildKpis', () => {
  it('produces a clickable destination for every card', () => {
    const cards = buildKpis(base);
    expect(cards.length).toBeGreaterThanOrEqual(15);
    for (const c of cards) expect(c.to).toMatch(/^\//);
  });
  it('never invents a comparison where there is no history', () => {
    const c = buildKpis(base).find((k) => k.key === 'employees');
    expect(c?.comparison).toBeNull();
  });
  it('compares tasks with yesterday', () => {
    expect(buildKpis(base).find((k) => k.key === 'done')?.comparison).toBe('+1 vs yesterday');
  });
  it('treats an unaccounted shift as a danger, not as an absence', () => {
    const c = buildKpis({ ...base, today: { ...base.today, unaccounted: 2 } }).find((k) => k.key === 'not_accounted');
    expect(c?.tone).toBe('danger');
    expect(c?.description).toContain('2 shift(s) ended with no record');
    expect(c?.description).toContain('0 recorded absent');
  });
  it('flags critical incidents', () => {
    expect(buildKpis({ ...base, incidents: { ...base.incidents, open: 2, critical: 1 } }).find((k) => k.key === 'incidents')?.tone).toBe('danger');
  });
});

describe('buildAttention', () => {
  it('is empty when nothing needs attention', () => {
    expect(buildAttention(base)).toEqual([]);
  });
  it('lists only non-zero items, most serious first', () => {
    const items = buildAttention({ ...base, tasks: { ...base.tasks, overdue: 7 }, incidents: { ...base.incidents, critical: 1 } });
    expect(items.map((i) => i.key)).toEqual(['critical', 'overdue']);
  });
});

describe('pct', () => {
  it('is null rather than 0% when nothing is due', () => { expect(pct(0, 0)).toBeNull(); });
  it('rounds', () => { expect(pct(1, 3)).toBe(33); });
});

describe('isDrillKind', () => {
  it('only accepts known kinds', () => {
    expect(isDrillKind('tasks_overdue')).toBe(true);
    expect(isDrillKind('x; drop table tasks')).toBe(false);
    expect(isDrillKind(undefined)).toBe(false);
  });
});
