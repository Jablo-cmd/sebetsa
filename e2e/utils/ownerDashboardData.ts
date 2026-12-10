/** A realistic owner_dashboard_summary() payload shared by the dashboard specs. */
export const SUMMARY = {
  as_of: '2026-03-10T08:00:00Z', business_date: '2026-03-10', timezone: 'Africa/Johannesburg',
  workforce: { total: 42, active: 38, on_leave_status: 1, suspended: 0, terminated: 3, without_login: 2, without_assignment: 3, on_leave_today: 2 },
  today: { shifts: 20, upcoming: 4, awaiting_check_in: 1, overdue_check_in: 2, on_duty: 9, completed: 3, absent: 1, excused: 0, unaccounted: 0, late: 2, employees_scheduled: 20, employees_checked_in: 12, employees_not_checked_in: 3, exceptions: 3, sites_operating: 5 },
  tasks: { due_today: 30, completed_today: 18, outstanding: 25, overdue: 7, awaiting_verification: 4, escalated: 1 },
  incidents: { open: 5, high_priority: 2, critical: 1, awaiting_investigation: 2, awaiting_resolution: 3, resolved_last_7_days: 4, health_and_safety_open: 1 },
  compliance: { records_expiring_30d: 6, records_expired: 1, documents_expiring_30d: 9, documents_expired: 2, non_compliant: 0 },
  contracts: { clients_total: 8, clients_active: 8, active: 11, pending: 1, expiring_30d: 2, expired: 0, suspended: 0 },
  structure: { sites_total: 14, sites_active: 12, sites_inactive: 1, sites_onboarding: 1 },
  assets: { total: 60, assigned_to_site: 50, maintenance: 3, damaged: 1, lost: 0, low_stock_items: 4, procurement_pending: 2, procurement_approved: 1, procurement_outstanding: 3 },
  leave: { pending: 5, approved_upcoming: 7, rejected_last_30_days: 1 },
  comparison: { tasks_completed_yesterday: 15, shifts_yesterday: 22, incidents_last_7_days: 3, incidents_previous_7_days: 1 },
  unavailable: [{ metric: 'contract_values', reason: 'Contracts do not record a monetary value.' }],
};
