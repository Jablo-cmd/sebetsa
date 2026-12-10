-- Organisation Owner dashboard: server-side aggregation.
--
-- Design:
--  * Every function is SECURITY INVOKER. The caller's own RLS decides which
--    rows are visible, so an organisation administrator sees the whole
--    business, a supervisor sees only their sites, and an employee sees only
--    their own rows. No permission logic is re-implemented here.
--  * The tenant is derived from the JWT-backed current_tenant_id(); no
--    organisation id is accepted from the browser.
--  * Business dates use the organisation's timezone (default Africa/Johannesburg).
--    A "today" window is [midnight, next midnight) in that zone, and a shift
--    belongs to today if it OVERLAPS the window, so overnight shifts count.
--  * Additive only: no table, policy or grant changes other than EXECUTE on
--    the new functions.
--
-- Attendance states (per shift, never inferred from a missing record alone):
--   upcoming           shift not started, no record yet
--   awaiting_check_in  started less than 30 min ago, no clock-in yet
--   overdue_check_in   started 30+ min ago, still no clock-in, shift not over
--   on_duty / on_duty_late   clocked in, not clocked out
--   completed          clocked out (or present/late recorded manually and shift over)
--   absent             explicitly recorded absent
--   excused            explicitly excused
--   unaccounted        shift ended and nothing was recorded

create or replace function public.owner_shift_states(p_date date default null, p_now timestamptz default null)
returns table (
  shift_id uuid, site_id uuid, employee_id uuid, starts_at timestamptz, ends_at timestamptz,
  state text, late boolean
)
language plpgsql stable security invoker
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid := public.current_tenant_id();
  v_tz text;
  v_today date;
  v_start timestamptz;
  v_end timestamptz;
  v_now timestamptz := coalesce(p_now, now());
begin
  if v_tenant is null or public.is_platform_admin() then
    raise exception 'not available for this account' using errcode = '42501';
  end if;
  select coalesce(timezone, 'Africa/Johannesburg') into v_tz from public.organizations where id = v_tenant;
  v_tz := coalesce(v_tz, 'Africa/Johannesburg');
  v_today := coalesce(p_date, (v_now at time zone v_tz)::date);
  v_start := v_today::timestamp at time zone v_tz;
  v_end := (v_today + 1)::timestamp at time zone v_tz;

  return query
  select s.id, s.site_id, s.employee_id, s.starts_at, s.ends_at,
    case
      when ar.status = 'excused' then 'excused'
      when ar.status = 'absent' then 'absent'
      when ar.clock_out_at is not null then 'completed'
      when ar.clock_in_at is not null then case when ar.status = 'late' then 'on_duty_late' else 'on_duty' end
      when ar.status in ('present', 'late') then case when s.ends_at <= v_now then 'completed' else 'on_duty' end
      when s.ends_at <= v_now then 'unaccounted'
      when s.starts_at + interval '30 minutes' <= v_now then 'overdue_check_in'
      when s.starts_at <= v_now then 'awaiting_check_in'
      else 'upcoming'
    end,
    coalesce(ar.status = 'late' or coalesce(ar.late_minutes, 0) > 0, false)
  from public.shifts s
  left join lateral (
    select a.status, a.clock_in_at, a.clock_out_at, a.late_minutes
      from public.attendance_records a
     where a.shift_id = s.id
     order by a.created_at desc
     limit 1
  ) ar on true
  where s.tenant_id = v_tenant
    and s.status <> 'cancelled'
    and s.starts_at < v_end and s.ends_at > v_start;
end;
$$;

create or replace function public.owner_dashboard_summary(p_date date default null)
returns jsonb
language plpgsql stable security invoker
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid := public.current_tenant_id();
  v_tz text;
  v_today date;
  v_start timestamptz;
  v_end timestamptz;
  v_prev_start timestamptz;
  v_now timestamptz := now();
  v_soon date;
  v_workforce jsonb; v_today_ops jsonb; v_tasks jsonb; v_incidents jsonb; v_compliance jsonb;
  v_contracts jsonb; v_assets jsonb; v_leave jsonb; v_structure jsonb; v_compare jsonb;
begin
  if v_tenant is null or public.is_platform_admin() then
    raise exception 'not available for this account' using errcode = '42501';
  end if;
  select coalesce(timezone, 'Africa/Johannesburg') into v_tz from public.organizations where id = v_tenant;
  v_tz := coalesce(v_tz, 'Africa/Johannesburg');
  v_today := coalesce(p_date, (v_now at time zone v_tz)::date);
  v_start := v_today::timestamp at time zone v_tz;
  v_end := (v_today + 1)::timestamp at time zone v_tz;
  v_prev_start := (v_today - 1)::timestamp at time zone v_tz;
  v_soon := v_today + 30;

  select jsonb_build_object(
    'total', count(*),
    'active', count(*) filter (where employment_status = 'active'),
    'on_leave_status', count(*) filter (where employment_status = 'on_leave'),
    'suspended', count(*) filter (where employment_status = 'suspended'),
    'terminated', count(*) filter (where employment_status = 'terminated'),
    'without_login', count(*) filter (where profile_id is null and employment_status in ('active', 'on_leave')),
    'without_assignment', count(*) filter (where employment_status = 'active' and not exists (
      select 1 from public.site_assignments sa
       where sa.employee_id = e.id and (sa.start_date is null or sa.start_date <= v_today)
         and (sa.end_date is null or sa.end_date >= v_today)))
  ) into v_workforce
  from public.employees e where e.tenant_id = v_tenant;

  v_workforce := v_workforce || jsonb_build_object(
    'on_leave_today', (select count(distinct employee_id) from public.leave_requests
       where tenant_id = v_tenant and status = 'approved' and start_date <= v_today and end_date >= v_today));

  select jsonb_build_object(
    'shifts', count(*),
    'upcoming', count(*) filter (where state = 'upcoming'),
    'awaiting_check_in', count(*) filter (where state = 'awaiting_check_in'),
    'overdue_check_in', count(*) filter (where state = 'overdue_check_in'),
    'on_duty', count(*) filter (where state in ('on_duty', 'on_duty_late')),
    'completed', count(*) filter (where state = 'completed'),
    'absent', count(*) filter (where state = 'absent'),
    'excused', count(*) filter (where state = 'excused'),
    'unaccounted', count(*) filter (where state = 'unaccounted'),
    'late', count(*) filter (where late),
    'employees_scheduled', count(distinct employee_id),
    'employees_checked_in', count(distinct employee_id) filter (where state in ('on_duty', 'on_duty_late', 'completed')),
    'employees_not_checked_in', count(distinct employee_id) filter (where state in ('awaiting_check_in', 'overdue_check_in', 'unaccounted')),
    'exceptions', count(*) filter (where state in ('absent', 'unaccounted', 'overdue_check_in')),
    'sites_operating', count(distinct site_id) filter (where state in ('on_duty', 'on_duty_late'))
  ) into v_today_ops
  from public.owner_shift_states(v_today);

  select jsonb_build_object(
    'due_today', count(*) filter (where status <> 'cancelled' and due_at >= v_start and due_at < v_end),
    'completed_today', count(*) filter (where status in ('completed', 'verified') and completed_at >= v_start and completed_at < v_end),
    'outstanding', count(*) filter (where status in ('open', 'in_progress', 'escalated')),
    'overdue', count(*) filter (where status in ('open', 'in_progress', 'escalated') and due_at is not null and due_at < v_now),
    'awaiting_verification', count(*) filter (where status = 'completed'),
    'escalated', count(*) filter (where status = 'escalated')
  ) into v_tasks
  from public.tasks where tenant_id = v_tenant;

  select jsonb_build_object(
    'open', count(*) filter (where status <> 'closed'),
    'high_priority', count(*) filter (where status <> 'closed' and severity in ('high', 'critical')),
    'critical', count(*) filter (where status <> 'closed' and severity = 'critical'),
    'awaiting_investigation', count(*) filter (where status in ('reported', 'acknowledged')),
    'awaiting_resolution', count(*) filter (where status in ('investigating', 'corrective_action', 'pending_closure')),
    'resolved_last_7_days', count(*) filter (where status = 'closed' and closed_at >= v_now - interval '7 days'),
    'health_and_safety_open', count(*) filter (where status <> 'closed' and category in ('workplace_safety', 'near_miss'))
  ) into v_incidents
  from public.incidents where tenant_id = v_tenant;

  select jsonb_build_object(
    'records_expiring_30d', (select count(*) from public.compliance_records
       where tenant_id = v_tenant and status not in ('waived', 'expired') and expiry_date between v_today and v_soon),
    'records_expired', (select count(*) from public.compliance_records
       where tenant_id = v_tenant and status <> 'waived' and (status = 'expired' or expiry_date < v_today)),
    'documents_expiring_30d', (select count(*) from public.employee_documents
       where tenant_id = v_tenant and status not in ('archived', 'rejected', 'expired') and expiry_date between v_today and v_soon),
    'documents_expired', (select count(*) from public.employee_documents
       where tenant_id = v_tenant and status not in ('archived', 'rejected') and (status = 'expired' or expiry_date < v_today)),
    'non_compliant', (select count(*) from public.compliance_records where tenant_id = v_tenant and status = 'non_compliant')
  ) into v_compliance;

  select jsonb_build_object(
    'clients_total', (select count(*) from public.clients where tenant_id = v_tenant),
    'clients_active', (select count(*) from public.clients where tenant_id = v_tenant and status = 'active'),
    'active', count(*) filter (where status = 'active'),
    'pending', count(*) filter (where status = 'draft'),
    'expiring_30d', count(*) filter (where status = 'expiring' or (status = 'active' and end_date between v_today and v_soon)),
    'expired', count(*) filter (where status = 'expired' or (status in ('active', 'expiring') and end_date < v_today)),
    'suspended', count(*) filter (where status = 'suspended')
  ) into v_contracts
  from public.contracts where tenant_id = v_tenant;

  select jsonb_build_object(
    'sites_total', count(*),
    'sites_active', count(*) filter (where status = 'active'),
    'sites_inactive', count(*) filter (where status in ('inactive', 'offboarded')),
    'sites_onboarding', count(*) filter (where status = 'onboarding')
  ) into v_structure
  from public.sites where tenant_id = v_tenant;

  select jsonb_build_object(
    'total', count(*) filter (where status not in ('retired', 'disposed')),
    'assigned_to_site', count(*) filter (where status not in ('retired', 'disposed') and site_id is not null),
    'maintenance', count(*) filter (where status = 'maintenance'),
    'damaged', count(*) filter (where status = 'damaged'),
    'lost', count(*) filter (where status = 'lost'),
    'low_stock_items', (
      select count(*) from (
        select i.id from public.inventory_items i
          left join public.inventory_movements m on m.item_id = i.id
         where i.tenant_id = v_tenant and i.is_active and i.reorder_threshold is not null
         group by i.id, i.reorder_threshold
        having coalesce(sum(case when m.movement_type in ('receipt', 'transfer_in', 'return', 'adjustment') then m.quantity
                                 when m.movement_type in ('issue', 'transfer_out') then -m.quantity end), 0) <= i.reorder_threshold
      ) low),
    'procurement_pending', (select count(*) from public.procurement_requests where tenant_id = v_tenant and status in ('requested', 'submitted')),
    'procurement_approved', (select count(*) from public.procurement_requests where tenant_id = v_tenant and status = 'approved'),
    'procurement_outstanding', (select count(*) from public.procurement_requests where tenant_id = v_tenant and status in ('approved', 'ordered'))
  ) into v_assets
  from public.assets where tenant_id = v_tenant;

  select jsonb_build_object(
    'pending', count(*) filter (where status = 'pending'),
    'approved_upcoming', count(*) filter (where status = 'approved' and end_date >= v_today),
    'rejected_last_30_days', count(*) filter (where status = 'rejected' and decided_at >= v_now - interval '30 days')
  ) into v_leave
  from public.leave_requests where tenant_id = v_tenant;

  v_compare := jsonb_build_object(
    'tasks_completed_yesterday', (select count(*) from public.tasks where tenant_id = v_tenant
       and status in ('completed', 'verified') and completed_at >= v_prev_start and completed_at < v_start),
    'shifts_yesterday', (select count(*) from public.shifts where tenant_id = v_tenant and status <> 'cancelled'
       and starts_at < v_start and ends_at > v_prev_start),
    'incidents_last_7_days', (select count(*) from public.incidents where tenant_id = v_tenant and created_at >= v_now - interval '7 days'),
    'incidents_previous_7_days', (select count(*) from public.incidents where tenant_id = v_tenant
       and created_at >= v_now - interval '14 days' and created_at < v_now - interval '7 days')
  );

  return jsonb_build_object(
    'as_of', v_now, 'business_date', v_today, 'timezone', v_tz,
    'workforce', v_workforce, 'today', v_today_ops, 'tasks', v_tasks, 'incidents', v_incidents,
    'compliance', v_compliance, 'contracts', v_contracts, 'structure', v_structure,
    'assets', v_assets, 'leave', v_leave, 'comparison', v_compare,
    'unavailable', jsonb_build_array(
      jsonb_build_object('metric', 'employees_awaiting_onboarding', 'reason', 'Employees have no onboarding status; only whether a login exists is recorded (workforce.without_login).'),
      jsonb_build_object('metric', 'missing_employee_documents', 'reason', 'No per-role list of required employee documents is defined, so a document cannot be called missing.'),
      jsonb_build_object('metric', 'contract_values', 'reason', 'Contracts do not record a monetary value.'),
      jsonb_build_object('metric', 'inspection_results', 'reason', 'No inspection records exist in the data model.')
    )
  );
end;
$$;

-- Employees who need attention today (drill-down for the "not accounted for" card).
create or replace function public.owner_attendance_attention(p_date date default null, p_limit int default 50, p_offset int default 0)
returns jsonb
language plpgsql stable security invoker
set search_path = public, pg_temp
as $$
declare v_rows jsonb; v_total bigint;
begin
  if p_limit < 1 or p_limit > 100 or p_offset < 0 then raise exception 'invalid paging' using errcode = '22023'; end if;
  select count(*) into v_total from public.owner_shift_states(p_date) where state in ('absent', 'unaccounted', 'overdue_check_in', 'awaiting_check_in');
  select coalesce(jsonb_agg(r order by (r->>'starts_at')), '[]'::jsonb) into v_rows from (
    select jsonb_build_object(
      'shift_id', x.shift_id, 'state', x.state, 'late', x.late, 'starts_at', x.starts_at, 'ends_at', x.ends_at,
      'employee_id', x.employee_id, 'employee_name', trim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')),
      'site_id', x.site_id, 'site_name', st.name) r
    from public.owner_shift_states(p_date) x
    left join public.employees e on e.id = x.employee_id
    left join public.sites st on st.id = x.site_id
    where x.state in ('absent', 'unaccounted', 'overdue_check_in', 'awaiting_check_in')
    order by x.starts_at
    limit p_limit offset p_offset) q;
  return jsonb_build_object('total', v_total, 'limit', p_limit, 'offset', p_offset, 'rows', v_rows);
end;
$$;

-- Site-by-site operations with an explicit, reasoned status.
create or replace function public.owner_dashboard_sites(
  p_date date default null, p_search text default null, p_status text default null,
  p_limit int default 25, p_offset int default 0)
returns jsonb
language plpgsql stable security invoker
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid := public.current_tenant_id();
  v_tz text; v_today date; v_start timestamptz; v_end timestamptz; v_now timestamptz := now();
  v_search text := nullif(replace(replace(trim(coalesce(p_search, '')), '%', ''), '_', ''), '');
  v_total bigint; v_rows jsonb;
begin
  if v_tenant is null or public.is_platform_admin() then
    raise exception 'not available for this account' using errcode = '42501';
  end if;
  if p_status is not null and p_status not in ('operational', 'attention', 'inactive', 'not_configured') then
    raise exception 'invalid status filter' using errcode = '22023';
  end if;
  if p_limit < 1 or p_limit > 100 or p_offset < 0 then raise exception 'invalid paging' using errcode = '22023'; end if;
  select coalesce(timezone, 'Africa/Johannesburg') into v_tz from public.organizations where id = v_tenant;
  v_tz := coalesce(v_tz, 'Africa/Johannesburg');
  v_today := coalesce(p_date, (v_now at time zone v_tz)::date);
  v_start := v_today::timestamp at time zone v_tz;
  v_end := (v_today + 1)::timestamp at time zone v_tz;

  with sh as (
    select site_id,
      count(*) shifts,
      count(*) filter (where state in ('on_duty', 'on_duty_late', 'completed')) checked_in,
      count(*) filter (where state in ('awaiting_check_in', 'overdue_check_in', 'unaccounted')) not_checked_in,
      count(*) filter (where state in ('absent', 'unaccounted', 'overdue_check_in')) exceptions,
      count(*) filter (where state in ('on_duty', 'on_duty_late')) on_duty
    from public.owner_shift_states(v_today) group by site_id),
  tk as (
    select site_id,
      count(*) filter (where status in ('open', 'in_progress', 'escalated')) outstanding,
      count(*) filter (where status in ('open', 'in_progress', 'escalated') and due_at < v_now) overdue,
      count(*) filter (where status in ('completed', 'verified') and completed_at >= v_start and completed_at < v_end) done_today
    from public.tasks where tenant_id = v_tenant and site_id is not null group by site_id),
  inc as (
    select site_id, count(*) open_incidents, count(*) filter (where severity in ('high', 'critical')) high_incidents
    from public.incidents where tenant_id = v_tenant and status <> 'closed' and site_id is not null group by site_id),
  asg as (
    select site_id, count(distinct employee_id) assigned from public.site_assignments
     where tenant_id = v_tenant and (start_date is null or start_date <= v_today) and (end_date is null or end_date >= v_today) group by site_id),
  sup as (
    select sa.site_id, string_agg(distinct trim(e.first_name || ' ' || e.last_name), ', ') supervisors
      from public.site_assignments sa join public.employees e on e.id = sa.employee_id
     where sa.tenant_id = v_tenant and sa.role_on_site ilike '%supervisor%'
       and (sa.end_date is null or sa.end_date >= v_today) group by sa.site_id),
  con as (
    select cs.site_id, count(*) filter (where c.status = 'active') active_contracts, count(*) any_contract
      from public.contract_sites cs join public.contracts c on c.id = cs.contract_id
     where cs.tenant_id = v_tenant group by cs.site_id),
  comp as (
    select site_id, count(*) expired from public.compliance_records
     where tenant_id = v_tenant and site_id is not null and status <> 'waived' and (status = 'expired' or expiry_date < v_today) group by site_id),
  ever as (select site_id, count(*) n from public.shifts where tenant_id = v_tenant group by site_id),
  base as (
    select s.id, s.name, s.client_id, c.name client_name, s.status site_record_status,
      coalesce(asg.assigned, 0) assigned, sup.supervisors, coalesce(con.active_contracts, 0) active_contracts,
      coalesce(sh.shifts, 0) shifts, coalesce(sh.checked_in, 0) checked_in, coalesce(sh.not_checked_in, 0) not_checked_in,
      coalesce(sh.exceptions, 0) attendance_exceptions, coalesce(sh.on_duty, 0) on_duty,
      coalesce(tk.outstanding, 0) tasks_outstanding, coalesce(tk.overdue, 0) tasks_overdue, coalesce(tk.done_today, 0) tasks_done_today,
      coalesce(inc.open_incidents, 0) open_incidents, coalesce(inc.high_incidents, 0) high_incidents,
      coalesce(comp.expired, 0) compliance_expired,
      case
        when s.status in ('inactive', 'offboarded') then 'inactive'
        when s.status = 'onboarding' or (coalesce(asg.assigned, 0) = 0 and coalesce(con.any_contract, 0) = 0 and coalesce(ever.n, 0) = 0) then 'not_configured'
        when coalesce(sh.exceptions, 0) > 0 or coalesce(tk.overdue, 0) > 0 or coalesce(inc.high_incidents, 0) > 0 or coalesce(comp.expired, 0) > 0 then 'attention'
        else 'operational'
      end site_status
    from public.sites s
    left join public.clients c on c.id = s.client_id
    left join sh on sh.site_id = s.id left join tk on tk.site_id = s.id left join inc on inc.site_id = s.id
    left join asg on asg.site_id = s.id left join sup on sup.site_id = s.id left join con on con.site_id = s.id
    left join comp on comp.site_id = s.id left join ever on ever.site_id = s.id
    where s.tenant_id = v_tenant and (v_search is null or s.name ilike '%' || v_search || '%')),
  filt as (select * from base where p_status is null or site_status = p_status)
  select (select count(*) from filt),
    coalesce((select jsonb_agg(jsonb_build_object(
      'id', id, 'name', name, 'client_id', client_id, 'client_name', client_name, 'site_status', site_status,
      'reasons', to_jsonb(array_remove(array[
        case when attendance_exceptions > 0 then attendance_exceptions || ' attendance exception(s) today' end,
        case when tasks_overdue > 0 then tasks_overdue || ' overdue task(s)' end,
        case when high_incidents > 0 then high_incidents || ' open high-severity incident(s)' end,
        case when compliance_expired > 0 then compliance_expired || ' expired compliance record(s)' end,
        case when site_status = 'not_configured' then 'No assignments, contract link or shifts recorded' end
      ], null)),
      'supervisors', supervisors, 'assigned', assigned, 'active_contracts', active_contracts, 'shifts_today', shifts,
      'checked_in', checked_in, 'not_checked_in', not_checked_in, 'on_duty', on_duty,
      'attendance_exceptions', attendance_exceptions, 'tasks_outstanding', tasks_outstanding, 'tasks_overdue', tasks_overdue,
      'tasks_done_today', tasks_done_today, 'open_incidents', open_incidents, 'high_incidents', high_incidents)
      order by case site_status when 'attention' then 0 when 'operational' then 1 when 'not_configured' then 2 else 3 end, name)
      from (select * from filt order by case site_status when 'attention' then 0 when 'operational' then 1 when 'not_configured' then 2 else 3 end, name
            limit p_limit offset p_offset) pg), '[]'::jsonb)
  into v_total, v_rows;

  return jsonb_build_object('total', v_total, 'limit', p_limit, 'offset', p_offset, 'rows', v_rows,
    'unavailable', jsonb_build_array('Inspection results: no inspection records exist in the data model.'));
end;
$$;

-- Trends for the analytics section.
create or replace function public.owner_dashboard_trends(p_from date, p_to date, p_grain text default 'day')
returns jsonb
language plpgsql stable security invoker
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid := public.current_tenant_id();
  v_tz text; v_from timestamptz; v_to timestamptz; v_series jsonb; v_sites jsonb;
begin
  if v_tenant is null or public.is_platform_admin() then
    raise exception 'not available for this account' using errcode = '42501';
  end if;
  if p_grain not in ('day', 'week', 'month') then raise exception 'invalid grain' using errcode = '22023'; end if;
  if p_to < p_from or p_to - p_from > 366 then raise exception 'invalid date range' using errcode = '22023'; end if;
  select coalesce(timezone, 'Africa/Johannesburg') into v_tz from public.organizations where id = v_tenant;
  v_tz := coalesce(v_tz, 'Africa/Johannesburg');
  v_from := p_from::timestamp at time zone v_tz;
  v_to := (p_to + 1)::timestamp at time zone v_tz;

  with b as (
    select generate_series(date_trunc(p_grain, p_from::timestamp), date_trunc(p_grain, p_to::timestamp), ('1 ' || p_grain)::interval)::date d),
  att as (
    select date_trunc(p_grain, (s.starts_at at time zone v_tz))::date d,
      count(*) shifts,
      count(*) filter (where ar.status in ('present', 'late') or ar.clock_in_at is not null) attended,
      count(*) filter (where ar.status = 'late' or coalesce(ar.late_minutes, 0) > 0) late,
      count(*) filter (where ar.status = 'absent') absent,
      count(*) filter (where ar.id is null and s.ends_at <= now()) unrecorded
    from public.shifts s
    left join lateral (select a.id, a.status, a.clock_in_at, a.late_minutes from public.attendance_records a where a.shift_id = s.id order by a.created_at desc limit 1) ar on true
    where s.tenant_id = v_tenant and s.status <> 'cancelled' and s.starts_at >= v_from and s.starts_at < v_to group by 1),
  tk as (
    select date_trunc(p_grain, (due_at at time zone v_tz))::date d,
      count(*) filter (where status <> 'cancelled') due,
      count(*) filter (where status in ('completed', 'verified')) completed
    from public.tasks where tenant_id = v_tenant and due_at >= v_from and due_at < v_to group by 1),
  inc as (
    select date_trunc(p_grain, (created_at at time zone v_tz))::date d,
      count(*) opened, count(*) filter (where severity in ('high', 'critical')) high
    from public.incidents where tenant_id = v_tenant and created_at >= v_from and created_at < v_to group by 1)
  select coalesce(jsonb_agg(jsonb_build_object(
    'bucket', b.d, 'shifts', coalesce(att.shifts, 0), 'attended', coalesce(att.attended, 0), 'late', coalesce(att.late, 0),
    'absent', coalesce(att.absent, 0), 'unrecorded', coalesce(att.unrecorded, 0),
    'tasks_due', coalesce(tk.due, 0), 'tasks_completed', coalesce(tk.completed, 0),
    'incidents_opened', coalesce(inc.opened, 0), 'incidents_high', coalesce(inc.high, 0)) order by b.d), '[]'::jsonb)
  into v_series
  from b left join att on att.d = b.d left join tk on tk.d = b.d left join inc on inc.d = b.d;

  select coalesce(jsonb_agg(row_to_json(q) order by q.name), '[]'::jsonb) into v_sites from (
    select s.id, s.name,
      (select count(*) from public.shifts sh where sh.site_id = s.id and sh.status <> 'cancelled' and sh.starts_at >= v_from and sh.starts_at < v_to) shifts,
      (select count(*) from public.tasks t where t.site_id = s.id and t.status <> 'cancelled' and t.due_at >= v_from and t.due_at < v_to) tasks_due,
      (select count(*) from public.tasks t where t.site_id = s.id and t.status in ('completed', 'verified') and t.due_at >= v_from and t.due_at < v_to) tasks_completed,
      (select count(*) from public.incidents i where i.site_id = s.id and i.created_at >= v_from and i.created_at < v_to) incidents
    from public.sites s where s.tenant_id = v_tenant order by s.name limit 200) q;

  return jsonb_build_object('from', p_from, 'to', p_to, 'grain', p_grain, 'series', v_series, 'by_site', v_sites,
    'unavailable', jsonb_build_array(
      'Operational costs: no cost records exist except asset acquisition cost and procurement estimates.',
      'Grouping by employee or supervisor is not provided in this version.'));
end;
$$;

-- Drill-down behind every dashboard card: the actual records, paginated, each
-- with a link to its page. SECURITY INVOKER, so a supervisor's drill-down lists
-- only what their own RLS lets them read.
create or replace function public.owner_dashboard_drilldown(p_kind text, p_date date default null, p_limit int default 25, p_offset int default 0)
returns jsonb
language plpgsql stable security invoker
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid := public.current_tenant_id();
  v_tz text; v_today date; v_start timestamptz; v_end timestamptz; v_now timestamptz := now(); v_soon date;
  v_total bigint; v_rows jsonb;
begin
  if v_tenant is null or public.is_platform_admin() then
    raise exception 'not available for this account' using errcode = '42501';
  end if;
  if p_kind not in ('tasks_outstanding','tasks_overdue','tasks_awaiting_verification','tasks_due_today','tasks_completed_today',
      'incidents_open','incidents_high','incidents_awaiting_investigation','incidents_awaiting_resolution',
      'contracts_active','contracts_pending','contracts_expiring','contracts_expired',
      'compliance_expiring','compliance_expired','documents_expiring','documents_expired',
      'leave_pending','employees_no_assignment','employees_on_leave','assets_attention','procurement_outstanding','low_stock') then
    raise exception 'unknown drill-down' using errcode = '22023';
  end if;
  if p_limit < 1 or p_limit > 100 or p_offset < 0 then raise exception 'invalid paging' using errcode = '22023'; end if;
  select coalesce(timezone, 'Africa/Johannesburg') into v_tz from public.organizations where id = v_tenant;
  v_tz := coalesce(v_tz, 'Africa/Johannesburg');
  v_today := coalesce(p_date, (v_now at time zone v_tz)::date);
  v_start := v_today::timestamp at time zone v_tz;
  v_end := (v_today + 1)::timestamp at time zone v_tz;
  v_soon := v_today + 30;

  with u(id, title, subtitle, due, severity, href) as (
  select t.id, t.title,
         concat_ws(' · ', nullif(trim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')), ''), st.name),
         t.due_at, case t.priority when 'urgent' then 'critical' when 'high' then 'high' else null end, '/tasks/management'
    from public.tasks t
    left join public.employees e on e.id = t.assignee_id
    left join public.sites st on st.id = t.site_id
   where t.tenant_id = v_tenant and (
        (p_kind = 'tasks_outstanding' and t.status in ('open', 'in_progress', 'escalated'))
     or (p_kind = 'tasks_overdue' and t.status in ('open', 'in_progress', 'escalated') and t.due_at < v_now)
     or (p_kind = 'tasks_awaiting_verification' and t.status = 'completed')
     or (p_kind = 'tasks_due_today' and t.status <> 'cancelled' and t.due_at >= v_start and t.due_at < v_end)
     or (p_kind = 'tasks_completed_today' and t.status in ('completed', 'verified') and t.completed_at >= v_start and t.completed_at < v_end))
  union all
  select i.id, i.reference_number || ' · ' || replace(i.category::text, '_', ' '), st.name, i.occurred_at, i.severity::text, '/incidents'
    from public.incidents i left join public.sites st on st.id = i.site_id
   where i.tenant_id = v_tenant and (
        (p_kind = 'incidents_open' and i.status <> 'closed')
     or (p_kind = 'incidents_high' and i.status <> 'closed' and i.severity in ('high', 'critical'))
     or (p_kind = 'incidents_awaiting_investigation' and i.status in ('reported', 'acknowledged'))
     or (p_kind = 'incidents_awaiting_resolution' and i.status in ('investigating', 'corrective_action', 'pending_closure')))
  union all
  select c.id, c.contract_number, concat_ws(' · ', cl.name, 'ends ' || coalesce(c.end_date::text, 'no end date'), c.status::text),
         c.end_date::timestamptz, null, '/contracts/' || c.id
    from public.contracts c left join public.clients cl on cl.id = c.client_id
   where c.tenant_id = v_tenant and (
        (p_kind = 'contracts_active' and c.status = 'active')
     or (p_kind = 'contracts_pending' and c.status = 'draft')
     or (p_kind = 'contracts_expiring' and (c.status = 'expiring' or (c.status = 'active' and c.end_date between v_today and v_soon)))
     or (p_kind = 'contracts_expired' and (c.status = 'expired' or (c.status in ('active', 'expiring') and c.end_date < v_today))))
  union all
  select r.id, coalesce(q.name, 'Compliance record'), concat_ws(' · ', st.name, cl.name, r.status::text), r.expiry_date::timestamptz,
         case when r.status = 'expired' or r.expiry_date < v_today then 'high' else 'medium' end, '/compliance'
    from public.compliance_records r
    left join public.compliance_requirements q on q.id = r.requirement_id
    left join public.sites st on st.id = r.site_id left join public.clients cl on cl.id = r.client_id
   where r.tenant_id = v_tenant and (
        (p_kind = 'compliance_expiring' and r.status not in ('waived', 'expired') and r.expiry_date between v_today and v_soon)
     or (p_kind = 'compliance_expired' and r.status <> 'waived' and (r.status = 'expired' or r.expiry_date < v_today)))
  union all
  select d.id, replace(d.document_type::text, '_', ' ') || ' · ' || d.file_name,
         trim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')), d.expiry_date::timestamptz,
         case when d.status = 'expired' or d.expiry_date < v_today then 'high' else 'medium' end, '/documents/manage'
    from public.employee_documents d left join public.employees e on e.id = d.employee_id
   where d.tenant_id = v_tenant and (
        (p_kind = 'documents_expiring' and d.status not in ('archived', 'rejected', 'expired') and d.expiry_date between v_today and v_soon)
     or (p_kind = 'documents_expired' and d.status not in ('archived', 'rejected') and (d.status = 'expired' or d.expiry_date < v_today)))
  union all
  select l.id, trim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')),
         l.start_date || ' to ' || l.end_date || ' · ' || l.status::text, l.start_date::timestamptz, null, '/leave/management'
    from public.leave_requests l join public.employees e on e.id = l.employee_id
   where l.tenant_id = v_tenant and (
        (p_kind = 'leave_pending' and l.status = 'pending')
     or (p_kind = 'employees_on_leave' and l.status = 'approved' and l.start_date <= v_today and l.end_date >= v_today))
  union all
  select e.id, trim(e.first_name || ' ' || e.last_name), e.employee_number, e.created_at, null, '/employees/' || e.id
    from public.employees e
   where e.tenant_id = v_tenant and p_kind = 'employees_no_assignment' and e.employment_status = 'active'
     and not exists (select 1 from public.site_assignments sa where sa.employee_id = e.id
                      and (sa.start_date is null or sa.start_date <= v_today) and (sa.end_date is null or sa.end_date >= v_today))
  union all
  select a.id, a.asset_number || ' · ' || a.name, concat_ws(' · ', a.status::text, st.name), a.updated_at,
         case when a.status in ('lost', 'damaged') then 'high' else 'medium' end, '/assets'
    from public.assets a left join public.sites st on st.id = a.site_id
   where a.tenant_id = v_tenant and p_kind = 'assets_attention' and a.status in ('maintenance', 'damaged', 'lost')
  union all
  select pr.id, pr.item_description, concat_ws(' · ', pr.status::text, 'qty ' || pr.quantity), pr.created_at, null, '/procurement'
    from public.procurement_requests pr
   where pr.tenant_id = v_tenant and p_kind = 'procurement_outstanding' and pr.status in ('requested', 'submitted', 'approved', 'ordered')
  union all
  select i.id, i.name, 'on hand ' || bal.qty || ' of reorder level ' || i.reorder_threshold, null, 'medium', '/inventory'
    from public.inventory_items i
    cross join lateral (select coalesce(sum(case when m.movement_type in ('receipt', 'transfer_in', 'return', 'adjustment') then m.quantity
                                                 when m.movement_type in ('issue', 'transfer_out') then -m.quantity end), 0) qty
                          from public.inventory_movements m where m.item_id = i.id) bal
   where i.tenant_id = v_tenant and p_kind = 'low_stock' and i.is_active and i.reorder_threshold is not null and bal.qty <= i.reorder_threshold
  ),
  pg as (select * from u order by due nulls last, title limit p_limit offset p_offset)
  select (select count(*) from u),
         coalesce((select jsonb_agg(jsonb_build_object('id', id, 'title', title, 'subtitle', subtitle, 'due', due, 'severity', severity, 'href', href) order by due nulls last, title) from pg), '[]'::jsonb)
    into v_total, v_rows;
  return jsonb_build_object('kind', p_kind, 'total', v_total, 'limit', p_limit, 'offset', p_offset, 'rows', v_rows);
end;
$$;

-- The organisation's own subscription. Organisation administrators only.
create or replace function public.my_organization_subscription()
returns jsonb
language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid := public.current_tenant_id();
  v_sub jsonb; v_inv jsonb; v_failed bigint;
begin
  if v_tenant is null or public.jwt_role() <> 'organization_administrator' then
    raise exception 'not permitted' using errcode = '42501';
  end if;
  select to_jsonb(x) into v_sub from (
    select plan_name, status, monthly_amount, currency, started_at, renews_at, billable_units, unit_label
      from public.subscriptions where organization_id = v_tenant) x;
  select coalesce(jsonb_agg(to_jsonb(y) order by y.period_month desc), '[]'::jsonb) into v_inv from (
    select period_month, currency, amount_due, net_received, waived, balance, status
      from public.subscription_invoice_balances where organization_id = v_tenant
     order by period_month desc limit 12) y;
  select count(*) into v_failed from public.subscription_transactions t
    join public.subscription_invoices i on i.id = t.invoice_id
   where i.organization_id = v_tenant and t.kind = 'failed' and t.created_at >= now() - interval '90 days';
  return jsonb_build_object('subscription', v_sub, 'invoices', v_inv, 'failed_payments_90d', v_failed,
    'outstanding', (select coalesce(sum(balance), 0) from public.subscription_invoice_balances where organization_id = v_tenant and balance > 0),
    'unavailable', jsonb_build_array(
      'Plan feature list and usage limits are not recorded in the data model.',
      'Upgrade options: no plans catalogue exists; changes are made by Auris Nexus.'));
end;
$$;

revoke execute on function public.owner_shift_states(date, timestamptz) from public, anon;
revoke execute on function public.owner_dashboard_summary(date) from public, anon;
revoke execute on function public.owner_attendance_attention(date, int, int) from public, anon;
revoke execute on function public.owner_dashboard_sites(date, text, text, int, int) from public, anon;
revoke execute on function public.owner_dashboard_trends(date, date, text) from public, anon;
revoke execute on function public.owner_dashboard_drilldown(text, date, int, int) from public, anon;
revoke execute on function public.my_organization_subscription() from public, anon;
grant execute on function public.owner_shift_states(date, timestamptz) to authenticated;
grant execute on function public.owner_dashboard_summary(date) to authenticated;
grant execute on function public.owner_attendance_attention(date, int, int) to authenticated;
grant execute on function public.owner_dashboard_sites(date, text, text, int, int) to authenticated;
grant execute on function public.owner_dashboard_trends(date, date, text) to authenticated;
grant execute on function public.owner_dashboard_drilldown(text, date, int, int) to authenticated;
grant execute on function public.my_organization_subscription() to authenticated;
