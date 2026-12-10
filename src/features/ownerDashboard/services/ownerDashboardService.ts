import { supabase } from '@/lib/supabase';

/**
 * Organisation Owner dashboard data. Every call is a SECURITY INVOKER database
 * function: the tenant comes from the signed-in user's token and the caller's
 * own row-level security decides what is counted, so an owner sees the whole
 * business, a supervisor only their sites, an employee only their own rows.
 * Nothing here accepts an organisation id from the browser.
 */

export interface OwnerSummary {
  as_of: string;
  business_date: string;
  timezone: string;
  workforce: { total: number; active: number; on_leave_status: number; suspended: number; terminated: number; without_login: number; without_assignment: number; on_leave_today: number };
  today: {
    shifts: number; upcoming: number; awaiting_check_in: number; overdue_check_in: number; on_duty: number; completed: number;
    absent: number; excused: number; unaccounted: number; late: number; employees_scheduled: number; employees_checked_in: number;
    employees_not_checked_in: number; exceptions: number; sites_operating: number;
  };
  tasks: { due_today: number; completed_today: number; outstanding: number; overdue: number; awaiting_verification: number; escalated: number };
  incidents: { open: number; high_priority: number; critical: number; awaiting_investigation: number; awaiting_resolution: number; resolved_last_7_days: number; health_and_safety_open: number };
  compliance: { records_expiring_30d: number; records_expired: number; documents_expiring_30d: number; documents_expired: number; non_compliant: number };
  contracts: { clients_total: number; clients_active: number; active: number; pending: number; expiring_30d: number; expired: number; suspended: number };
  structure: { sites_total: number; sites_active: number; sites_inactive: number; sites_onboarding: number };
  assets: {
    total: number; assigned_to_site: number; maintenance: number; damaged: number; lost: number; low_stock_items: number;
    procurement_pending: number; procurement_approved: number; procurement_outstanding: number;
  };
  leave: { pending: number; approved_upcoming: number; rejected_last_30_days: number };
  comparison: { tasks_completed_yesterday: number; shifts_yesterday: number; incidents_last_7_days: number; incidents_previous_7_days: number };
  unavailable: { metric: string; reason: string }[];
}

export type SiteStatus = 'operational' | 'attention' | 'inactive' | 'not_configured';

export interface SiteRow {
  id: string; name: string; client_id: string | null; client_name: string | null; site_status: SiteStatus; reasons: string[];
  supervisors: string | null; assigned: number; active_contracts: number; shifts_today: number; checked_in: number;
  not_checked_in: number; on_duty: number; attendance_exceptions: number; tasks_outstanding: number; tasks_overdue: number;
  tasks_done_today: number; open_incidents: number; high_incidents: number;
}

export interface Page<T> { total: number; limit: number; offset: number; rows: T[] }

export interface AttentionRow {
  shift_id: string; state: string; late: boolean; starts_at: string; ends_at: string;
  employee_id: string; employee_name: string; site_id: string; site_name: string | null;
}

export interface DrillRow { id: string; title: string; subtitle: string | null; due: string | null; severity: string | null; href: string }

export interface TrendPoint {
  bucket: string; shifts: number; attended: number; late: number; absent: number; unrecorded: number;
  tasks_due: number; tasks_completed: number; incidents_opened: number; incidents_high: number;
}
export interface Trends {
  from: string; to: string; grain: string; series: TrendPoint[];
  by_site: { id: string; name: string; shifts: number; tasks_due: number; tasks_completed: number; incidents: number }[];
  unavailable: string[];
}

export interface OwnerSubscription {
  subscription: { plan_name: string; status: string; monthly_amount: number; currency: string; started_at: string; renews_at: string | null; billable_units: number | null; unit_label: string | null } | null;
  invoices: { period_month: string; currency: string; amount_due: number; net_received: number; waived: number; balance: number; status: string }[];
  failed_payments_90d: number;
  outstanding: number;
  unavailable: string[];
}

async function call<T>(fn: Parameters<typeof supabase.rpc>[0], args?: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.rpc(fn, args as never);
  if (error) throw error;
  return data as unknown as T;
}

export const ownerDashboardService = {
  summary: async () => {
    const data = await call<OwnerSummary>('owner_dashboard_summary');
    // Never render a dashboard from a malformed reply: an error is better than invented zeros.
    if (!data || typeof data !== 'object' || !('workforce' in data) || !('today' in data)) throw new Error('The dashboard returned an unexpected response. Please refresh.');
    return data;
  },
  sites: (a: { search?: string; status?: SiteStatus | ''; limit: number; offset: number }) =>
    call<Page<SiteRow>>('owner_dashboard_sites', { p_search: a.search?.trim() || null, p_status: a.status || null, p_limit: a.limit, p_offset: a.offset }),
  attendanceAttention: (limit: number, offset: number) => call<Page<AttentionRow>>('owner_attendance_attention', { p_limit: limit, p_offset: offset }),
  drilldown: (kind: string, limit: number, offset: number) => call<Page<DrillRow> & { kind: string }>('owner_dashboard_drilldown', { p_kind: kind, p_limit: limit, p_offset: offset }),
  trends: (from: string, to: string, grain: 'day' | 'week' | 'month') => call<Trends>('owner_dashboard_trends', { p_from: from, p_to: to, p_grain: grain }),
  subscription: () => call<OwnerSubscription>('my_organization_subscription'),
};
