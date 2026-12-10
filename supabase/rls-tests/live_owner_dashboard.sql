-- Organisation Owner dashboard: calculation correctness, role scoping and tenant
-- isolation of the owner_dashboard_* functions. Always rolled back.
do $c$
declare
  ta constant uuid := 'e7000000-0000-0000-0000-0000000000a1';
  tb constant uuid := 'e7000000-0000-0000-0000-0000000000b1';
  c1 constant uuid := 'e7000000-0000-0000-0000-0000000000c1';
  c2 constant uuid := 'e7000000-0000-0000-0000-0000000000c2';
  cb constant uuid := 'e7000000-0000-0000-0000-0000000000cb';
  s1 constant uuid := 'e7000000-0000-0000-0000-0000000000d1';
  s2 constant uuid := 'e7000000-0000-0000-0000-0000000000d2';
  s3 constant uuid := 'e7000000-0000-0000-0000-0000000000d3';
  s4 constant uuid := 'e7000000-0000-0000-0000-0000000000d4';
  s5 constant uuid := 'e7000000-0000-0000-0000-0000000000d5';
  sb constant uuid := 'e7000000-0000-0000-0000-0000000000db';
  u_oa constant uuid := 'e7000000-0000-0000-0000-000000000101';
  u_ob constant uuid := 'e7000000-0000-0000-0000-000000000102';
  u_sup constant uuid := 'e7000000-0000-0000-0000-000000000103';
  u_emp constant uuid := 'e7000000-0000-0000-0000-000000000104';
  u_cli constant uuid := 'e7000000-0000-0000-0000-000000000105';
  u_plat constant uuid := 'e7000000-0000-0000-0000-000000000106';
  e1 constant uuid := 'e7000000-0000-0000-0000-000000000201';
  e2 constant uuid := 'e7000000-0000-0000-0000-000000000202';
  e3 constant uuid := 'e7000000-0000-0000-0000-000000000203';
  e4 constant uuid := 'e7000000-0000-0000-0000-000000000204';
  e5 constant uuid := 'e7000000-0000-0000-0000-000000000205';
  e6 constant uuid := 'e7000000-0000-0000-0000-000000000206';
  eb constant uuid := 'e7000000-0000-0000-0000-0000000002b1';
  d  constant date := '2026-03-10';
  d2 constant date := '2026-03-11';
  lt uuid; report text := ''; pass_n int; fail_n int; r text; sh uuid; cr uuid; it1 uuid; it2 uuid; inv uuid;
begin
  execute $h$
    create function pg_temp.j(p_sub uuid, p_role text, p_expr text, p_path text[]) returns text language plpgsql as $f$
    declare v jsonb;
    begin
      perform set_config('request.jwt.claims', jsonb_build_object('sub', p_sub, 'role', 'authenticated',
        'app_metadata', jsonb_build_object('role', p_role))::text, true);
      set local role authenticated;
      begin execute 'select (' || p_expr || ')::jsonb' into v; reset role; return v #>> p_path;
      exception when others then reset role; return 'error=' || sqlstate; end;
    end $f$;
  $h$;
  execute $h$
    create function pg_temp.chk(p_name text, p_got text, p_want text) returns text language sql as $f$
      select format(E'%s  %s (got %s, expect %s)\n', case when p_got is not distinct from p_want then 'PASS' else 'FAIL' end, p_name, p_got, p_want) $f$;
  $h$;

  insert into public.organizations (id, name, status, timezone) values (ta, 'Owner A', 'active', 'Africa/Johannesburg'), (tb, 'Owner B', 'active', 'Africa/Johannesburg');
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', v.t || '@od-test.invalid', 'x', now(), '{}', '{}', now(), now()
    from (values (u_oa,'oa'),(u_ob,'ob'),(u_sup,'sup'),(u_emp,'emp'),(u_cli,'cli'),(u_plat,'plat')) v(id,t);
  insert into public.clients (id, tenant_id, name) values (c1, ta, 'Client 1'), (c2, ta, 'Client 2'), (cb, tb, 'Client B');
  insert into public.sites (id, tenant_id, client_id, name, status) values
    (s1, ta, c1, 'Alpha', 'active'), (s2, ta, c2, 'Bravo', 'active'), (s3, ta, c1, 'Charlie', 'inactive'),
    (s4, ta, c1, 'Delta', 'onboarding'), (s5, ta, c2, 'Echo', 'active'), (sb, tb, cb, 'Other', 'active');
  insert into public.profiles (id, tenant_id, first_name, last_name, email, role, status, client_id) values
    (u_oa, ta, 'O', 'A', 'oa@od-test.invalid', 'organization_administrator', 'active', null),
    (u_ob, tb, 'O', 'B', 'ob@od-test.invalid', 'organization_administrator', 'active', null),
    (u_sup, ta, 'S', 'Up', 'sup@od-test.invalid', 'supervisor', 'active', null),
    (u_emp, ta, 'E', 'Mp', 'emp@od-test.invalid', 'employee', 'active', null),
    (u_cli, ta, 'C', 'Li', 'cli@od-test.invalid', 'client_user', 'active', c1);
  insert into public.employees (id, tenant_id, profile_id, employee_number, first_name, last_name, employment_start_date, employment_status, home_site_id) values
    (e1, ta, u_sup, 'E1', 'Ann', 'One', '2025-01-01', 'active', s1),
    (e2, ta, u_emp, 'E2', 'Ben', 'Two', '2025-01-01', 'active', s2),
    (e3, ta, null, 'E3', 'Cy', 'Three', '2025-01-01', 'active', null),
    (e4, ta, null, 'E4', 'Di', 'Four', '2025-01-01', 'terminated', null),
    (e5, ta, null, 'E5', 'Ed', 'Five', '2025-01-01', 'on_leave', null),
    (e6, ta, null, 'E6', 'Flo', 'Six', '2025-01-01', 'active', null),
    (eb, tb, null, 'EB', 'Zed', 'Other', '2025-01-01', 'active', null);
  insert into public.site_assignments (tenant_id, site_id, employee_id, role_on_site, start_date) values
    (ta, s1, e1, 'Site Supervisor', '2025-01-01'), (ta, s2, e2, 'Cleaner', '2025-01-01'), (ta, s1, e6, 'Cleaner', '2025-01-01');

  -- shifts for D (Johannesburg = UTC+2). Window is 2026-03-09 22:00Z to 2026-03-10 22:00Z.
  insert into public.shifts (id, tenant_id, site_id, employee_id, starts_at, ends_at, status) values
    ('e7000000-0000-0000-0000-000000000a01', ta, s1, e1, '2026-03-10 04:00Z', '2026-03-10 12:00Z', 'scheduled'),   -- completed
    ('e7000000-0000-0000-0000-000000000a02', ta, s1, e6, '2026-03-10 06:00Z', '2026-03-10 14:00Z', 'scheduled'),   -- unaccounted
    ('e7000000-0000-0000-0000-000000000a03', ta, s2, e2, '2026-03-09 20:00Z', '2026-03-10 04:00Z', 'scheduled'),   -- overnight into D, completed
    ('e7000000-0000-0000-0000-000000000a04', ta, s1, e3, '2026-03-10 05:00Z', '2026-03-10 13:00Z', 'scheduled'),   -- absent
    ('e7000000-0000-0000-0000-000000000a05', ta, s2, e5, '2026-03-10 20:00Z', '2026-03-11 04:00Z', 'scheduled'),   -- overnight out of D, unaccounted
    ('e7000000-0000-0000-0000-000000000a06', ta, s2, e4, '2026-03-09 22:00Z', '2026-03-09 23:00Z', 'scheduled'),   -- 00:00-01:00 local D (UTC date is D-1)
    ('e7000000-0000-0000-0000-000000000a07', ta, s2, e4, '2026-03-09 18:00Z', '2026-03-09 22:00Z', 'scheduled'),   -- ends exactly at window start: excluded
    ('e7000000-0000-0000-0000-000000000a08', ta, s1, e4, '2026-03-10 05:00Z', '2026-03-10 13:00Z', 'cancelled'),   -- cancelled: excluded
    ('e7000000-0000-0000-0000-000000000a09', ta, s1, e1, '2026-03-13 05:00Z', '2026-03-13 13:00Z', 'scheduled'),   -- another day
    ('e7000000-0000-0000-0000-000000000b01', tb, sb, eb, '2026-03-10 05:00Z', '2026-03-10 13:00Z', 'scheduled');   -- other tenant
  insert into public.attendance_records (tenant_id, shift_id, site_id, employee_id, status, clock_in_at, clock_out_at, recorded_by) values
    (ta, 'e7000000-0000-0000-0000-000000000a01', s1, e1, 'present', '2026-03-10 04:02Z', '2026-03-10 12:01Z', u_oa),
    (ta, 'e7000000-0000-0000-0000-000000000a03', s2, e2, 'present', '2026-03-09 20:01Z', '2026-03-10 04:00Z', u_oa),
    (ta, 'e7000000-0000-0000-0000-000000000a04', s1, e3, 'absent', null, null, u_oa);

  -- shifts for D2 to test time-dependent states against a fixed "now"
  insert into public.shifts (id, tenant_id, site_id, employee_id, starts_at, ends_at, status) values
    ('e7000000-0000-0000-0000-000000000c01', ta, s1, e1, '2026-03-11 06:00Z', '2026-03-11 14:00Z', 'scheduled'), -- awaiting (08:00 local)
    ('e7000000-0000-0000-0000-000000000c02', ta, s1, e6, '2026-03-11 05:00Z', '2026-03-11 13:00Z', 'scheduled'), -- overdue (07:00 local)
    ('e7000000-0000-0000-0000-000000000c03', ta, s2, e2, '2026-03-11 10:00Z', '2026-03-11 16:00Z', 'scheduled'), -- upcoming (12:00 local)
    ('e7000000-0000-0000-0000-000000000c04', ta, s2, e3, '2026-03-11 02:00Z', '2026-03-11 06:00Z', 'scheduled'), -- ended 08:00 local, nothing recorded
    ('e7000000-0000-0000-0000-000000000c05', ta, s2, e5, '2026-03-11 04:00Z', '2026-03-11 12:00Z', 'scheduled'), -- clocked in
    ('e7000000-0000-0000-0000-000000000c06', ta, s1, e4, '2026-03-11 04:00Z', '2026-03-11 12:00Z', 'scheduled'); -- clocked in late
  insert into public.attendance_records (tenant_id, shift_id, site_id, employee_id, status, clock_in_at, recorded_by) values
    (ta, 'e7000000-0000-0000-0000-000000000c05', s2, e5, 'present', '2026-03-11 04:05Z', u_oa),
    (ta, 'e7000000-0000-0000-0000-000000000c06', s1, e4, 'late', '2026-03-11 04:50Z', u_oa);

  -- tasks
  insert into public.tasks (tenant_id, site_id, assignee_id, title, status, due_at, completed_at) values
    (ta, s1, e1, 'done today', 'completed', '2026-03-10 10:00Z', '2026-03-10 09:00Z'),
    (ta, s1, e1, 'open overdue', 'open', '2026-03-10 10:00Z', null),
    (ta, s1, e1, 'cancelled', 'cancelled', '2026-03-10 10:00Z', null),
    (ta, s2, e2, 'future', 'in_progress', '2099-01-01', null),
    (ta, s2, e2, 'done yesterday', 'completed', '2099-01-02', '2026-03-09 09:00Z'),
    (tb, sb, eb, 'other tenant', 'open', '2026-03-10 10:00Z', null);
  insert into public.incidents (tenant_id, reference_number, site_id, category, severity, status, occurred_at, description, reported_by, closed_at, closed_by) values
    (ta, 'OD-1', s1, 'workplace_safety', 'critical', 'reported', now(), 'x', u_oa, null, null),
    (ta, 'OD-2', s2, 'security', 'medium', 'investigating', now(), 'x', u_oa, null, null),
    (ta, 'OD-3', s2, 'security', 'low', 'closed', now(), 'x', u_oa, now() - interval '2 days', u_oa),
    (tb, 'OD-4', sb, 'security', 'critical', 'reported', now(), 'x', u_ob, null, null);
  insert into public.compliance_requirements (tenant_id, name, category, applies_to_scope) values (ta, 'Req', 'safety', 'site') returning id into cr;
  insert into public.compliance_records (tenant_id, requirement_id, site_id, status, expiry_date) values
    (ta, cr, s2, 'compliant', d + 10), (ta, cr, s5, 'compliant', d - 5), (ta, cr, s5, 'waived', d - 5);
  insert into public.employee_documents (tenant_id, employee_id, document_type, file_name, mime_type, file_size_bytes, storage_path, status, expiry_date, uploaded_by) values
    (ta, e1, 'certificate', 'a.pdf', 'application/pdf', 100, 'od/a', 'verified', d + 5, u_oa),
    (ta, e1, 'certificate', 'b.pdf', 'application/pdf', 100, 'od/b', 'verified', d - 1, u_oa);
  insert into public.contracts (tenant_id, client_id, contract_number, start_date, end_date, status) values
    (ta, c1, 'K1', '2025-01-01', d + 10, 'active'), (ta, c1, 'K2', '2025-01-01', d + 100, 'active'),
    (ta, c2, 'K3', '2025-01-01', null, 'draft'), (ta, c2, 'K4', '2024-01-01', d - 50, 'expired'),
    (ta, c2, 'K5', '2025-01-01', d - 3, 'active');
  insert into public.assets (tenant_id, asset_number, name, category, site_id, status) values
    (ta, 'A1', 'a1', 'c', s1, 'available'), (ta, 'A2', 'a2', 'c', null, 'maintenance'), (ta, 'A3', 'a3', 'c', s2, 'damaged'),
    (ta, 'A4', 'a4', 'c', s2, 'lost'), (ta, 'A5', 'a5', 'c', null, 'retired');
  insert into public.procurement_requests (tenant_id, requested_by, item_description, quantity, status) values
    (ta, u_oa, 'p1', 1, 'requested'), (ta, u_oa, 'p2', 1, 'approved'), (ta, u_oa, 'p3', 1, 'ordered');
  insert into public.inventory_items (tenant_id, sku, name, category, unit, reorder_threshold) values (ta, 'I1', 'low', 'c', 'ea', 10) returning id into it1;
  insert into public.inventory_items (tenant_id, sku, name, category, unit, reorder_threshold) values (ta, 'I2', 'fine', 'c', 'ea', 2) returning id into it2;
  insert into public.inventory_movements (tenant_id, item_id, site_id, movement_type, quantity, performed_by) values
    (ta, it1, s1, 'receipt', 5, u_oa), (ta, it2, s1, 'receipt', 50, u_oa);
  select id into lt from public.leave_types where tenant_id = ta limit 1;
  insert into public.leave_requests (tenant_id, employee_id, leave_type_id, start_date, end_date, status, decided_at) values
    (ta, e1, lt, d - 1, d + 1, 'approved', now()), (ta, e2, lt, d, d, 'pending', null), (ta, e3, lt, d + 20, d + 22, 'approved', now()),
    (ta, e6, lt, d, d, 'rejected', now());
  -- a trigger forces new requests to pending, so settle statuses afterwards
  update public.leave_requests set status = 'approved', decided_at = now() where tenant_id = ta and employee_id in (e1, e3);
  update public.leave_requests set status = 'rejected', decided_at = now() where tenant_id = ta and employee_id = e6;
  insert into public.subscriptions (organization_id, plan_name, status, monthly_amount, currency, started_at, renews_at) values
    (ta, 'Pro A', 'active', 1500, 'ZAR', '2026-01-01', '2026-04-01'), (tb, 'Pro B', 'active', 900, 'ZAR', '2026-01-01', '2026-04-01');
  insert into public.subscription_invoices (id, organization_id, period_month, currency, amount_due) values (gen_random_uuid(), ta, '2026-03-01', 'ZAR', 1500) returning id into inv;
  insert into public.subscription_invoices (organization_id, period_month, currency, amount_due) values (tb, '2026-03-01', 'ZAR', 900);

  -- ---- summary for D as the organisation administrator ----
  report := report
   || pg_temp.chk('employees total', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{workforce,total}'), '6')
   || pg_temp.chk('employees active', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{workforce,active}'), '4')
   || pg_temp.chk('employees terminated', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{workforce,terminated}'), '1')
   || pg_temp.chk('employees on leave today (approved leave covering D)', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{workforce,on_leave_today}'), '1')
   || pg_temp.chk('active employees without a current assignment', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{workforce,without_assignment}'), '1')
   || pg_temp.chk('shifts today include overnight and local-midnight shifts, exclude cancelled and boundary', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{today,shifts}'), '6')
   || pg_temp.chk('completed shifts', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{today,completed}'), '2')
   || pg_temp.chk('absent only when explicitly recorded', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{today,absent}'), '1')
   || pg_temp.chk('unaccounted = ended with nothing recorded', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{today,unaccounted}'), '3')
   || pg_temp.chk('tasks due today excludes cancelled', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{tasks,due_today}'), '2')
   || pg_temp.chk('tasks completed on the business day', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{tasks,completed_today}'), '1')
   || pg_temp.chk('outstanding excludes cancelled and completed', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{tasks,outstanding}'), '2')
   || pg_temp.chk('overdue = outstanding and past due', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{tasks,overdue}'), '1')
   || pg_temp.chk('tasks awaiting verification', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{tasks,awaiting_verification}'), '2')
   || pg_temp.chk('tasks completed the day before', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{comparison,tasks_completed_yesterday}'), '1')
   || pg_temp.chk('open incidents (own tenant only)', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_summary()','{incidents,open}'), '2')
   || pg_temp.chk('high-priority incidents', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_summary()','{incidents,high_priority}'), '1')
   || pg_temp.chk('incidents awaiting investigation', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_summary()','{incidents,awaiting_investigation}'), '1')
   || pg_temp.chk('incidents awaiting resolution', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_summary()','{incidents,awaiting_resolution}'), '1')
   || pg_temp.chk('recently resolved incidents', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_summary()','{incidents,resolved_last_7_days}'), '1')
   || pg_temp.chk('compliance records expiring in 30 days', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{compliance,records_expiring_30d}'), '1')
   || pg_temp.chk('compliance records expired (waived ignored)', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{compliance,records_expired}'), '1')
   || pg_temp.chk('employee documents expiring', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{compliance,documents_expiring_30d}'), '1')
   || pg_temp.chk('employee documents expired', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{compliance,documents_expired}'), '1')
   || pg_temp.chk('active contracts', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{contracts,active}'), '3')
   || pg_temp.chk('pending (draft) contracts', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{contracts,pending}'), '1')
   || pg_temp.chk('contracts expiring in 30 days', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{contracts,expiring_30d}'), '1')
   || pg_temp.chk('expired contracts include active-but-past-end', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{contracts,expired}'), '2')
   || pg_temp.chk('clients total', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_summary()','{contracts,clients_total}'), '2')
   || pg_temp.chk('sites total', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_summary()','{structure,sites_total}'), '5')
   || pg_temp.chk('sites active', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_summary()','{structure,sites_active}'), '3')
   || pg_temp.chk('assets total excludes retired', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_summary()','{assets,total}'), '4')
   || pg_temp.chk('assets assigned to a site', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_summary()','{assets,assigned_to_site}'), '3')
   || pg_temp.chk('assets in maintenance', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_summary()','{assets,maintenance}'), '1')
   || pg_temp.chk('low-stock items derived from the movement ledger', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_summary()','{assets,low_stock_items}'), '1')
   || pg_temp.chk('procurement pending', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_summary()','{assets,procurement_pending}'), '1')
   || pg_temp.chk('procurement outstanding (approved + ordered)', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_summary()','{assets,procurement_outstanding}'), '2')
   || pg_temp.chk('pending leave requests', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_summary()','{leave,pending}'), '1')
   || pg_temp.chk('approved leave not yet ended', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{leave,approved_upcoming}'), '2')
   || pg_temp.chk('contract value is declared unavailable, not invented', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_summary()','{unavailable,2,metric}'), 'contract_values');

  -- ---- time-dependent attendance states against a fixed clock (08:10 local on D2) ----
  report := report
   || pg_temp.chk('before start: upcoming, not absent', pg_temp.j(u_oa,'organization_administrator',format('(select to_jsonb(state) from public.owner_shift_states(%L, %L) where shift_id = %L)',d2,'2026-03-11 06:10Z','e7000000-0000-0000-0000-000000000c03'),'{}'), 'upcoming')
   || pg_temp.chk('just started, no record: awaiting check-in, not absent', pg_temp.j(u_oa,'organization_administrator',format('(select to_jsonb(state) from public.owner_shift_states(%L, %L) where shift_id = %L)',d2,'2026-03-11 06:10Z','e7000000-0000-0000-0000-000000000c01'),'{}'), 'awaiting_check_in')
   || pg_temp.chk('started 70 min ago, no record: overdue check-in', pg_temp.j(u_oa,'organization_administrator',format('(select to_jsonb(state) from public.owner_shift_states(%L, %L) where shift_id = %L)',d2,'2026-03-11 06:10Z','e7000000-0000-0000-0000-000000000c02'),'{}'), 'overdue_check_in')
   || pg_temp.chk('ended with nothing recorded: unaccounted', pg_temp.j(u_oa,'organization_administrator',format('(select to_jsonb(state) from public.owner_shift_states(%L, %L) where shift_id = %L)',d2,'2026-03-11 06:10Z','e7000000-0000-0000-0000-000000000c04'),'{}'), 'unaccounted')
   || pg_temp.chk('clocked in: on duty', pg_temp.j(u_oa,'organization_administrator',format('(select to_jsonb(state) from public.owner_shift_states(%L, %L) where shift_id = %L)',d2,'2026-03-11 06:10Z','e7000000-0000-0000-0000-000000000c05'),'{}'), 'on_duty')
   || pg_temp.chk('clocked in late: on duty late', pg_temp.j(u_oa,'organization_administrator',format('(select to_jsonb(state) from public.owner_shift_states(%L, %L) where shift_id = %L)',d2,'2026-03-11 06:10Z','e7000000-0000-0000-0000-000000000c06'),'{}'), 'on_duty_late');

  -- ---- site list ----
  report := report
   || pg_temp.chk('site list total', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_sites(%L)',d),'{total}'), '5')
   || pg_temp.chk('site with exceptions needs attention', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_sites(%L, %L)',d,'Alpha'),'{rows,0,site_status}'), 'attention')
   || pg_temp.chk('inactive site is inactive', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_sites(%L, %L)',d,'Charlie'),'{rows,0,site_status}'), 'inactive')
   || pg_temp.chk('onboarding site is not configured', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_sites(%L, %L)',d,'Delta'),'{rows,0,site_status}'), 'not_configured')
   || pg_temp.chk('active site with nothing configured is not configured, not "operational"', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_sites(%L, %L)',d,'Echo'),'{rows,0,site_status}'), 'not_configured')
   || pg_temp.chk('status filter', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_sites(%L, null, %L)',d,'not_configured'),'{total}'), '2')
   || pg_temp.chk('supervisor name comes from site assignments', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_sites(%L, %L)',d,'Alpha'),'{rows,0,supervisors}'), 'Ann One')
   || pg_temp.chk('paging bound', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_sites(%L, null, null, 500)',d),'{total}'), 'error=22023')
   || pg_temp.chk('unknown status filter rejected', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_sites(%L, null, %L)',d,'x; drop table sites'),'{total}'), 'error=22023')
   || pg_temp.chk('"%" is not a wildcard in search', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_sites(%L, %L)',d,'%'),'{total}'), '5');

  -- ---- attendance attention drill-down ----
  report := report
   || pg_temp.chk('attention list holds the unaccounted/absent shifts', pg_temp.j(u_oa,'organization_administrator',format('public.owner_attendance_attention(%L)',d),'{total}'), '4')
   || pg_temp.chk('attention rows carry the employee name', pg_temp.j(u_oa,'organization_administrator',format('public.owner_attendance_attention(%L)',d),'{rows,0,employee_name}') is not null::text, 'true');

  -- ---- trends ----
  report := report
   || pg_temp.chk('trend day buckets cover the range', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_trends(%L, %L)',d,d + 2),'{series}')::jsonb::text is not null::text, 'true')
   || pg_temp.chk('trend shifts on D', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_trends(%L, %L)',d,d),'{series,0,shifts}'), '5')
   || pg_temp.chk('range over a year rejected', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_trends(%L, %L)',d,d + 400),'{series}'), 'error=22023')
   || pg_temp.chk('reversed range rejected', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_trends(%L, %L)',d,d - 1),'{series}'), 'error=22023');

  -- ---- tenant isolation ----
  report := report
   || pg_temp.chk('org B sees only its own employees', pg_temp.j(u_ob,'organization_administrator','public.owner_dashboard_summary()','{workforce,total}'), '1')
   || pg_temp.chk('org B sees only its own incidents', pg_temp.j(u_ob,'organization_administrator','public.owner_dashboard_summary()','{incidents,open}'), '1')
   || pg_temp.chk('org B sees none of A''s contracts', pg_temp.j(u_ob,'organization_administrator','public.owner_dashboard_summary()','{contracts,active}'), '0')
   || pg_temp.chk('org B sees only its own site', pg_temp.j(u_ob,'organization_administrator','public.owner_dashboard_sites()','{total}'), '1')
   || pg_temp.chk('org B sees none of A''s shifts', pg_temp.j(u_ob,'organization_administrator',format('public.owner_dashboard_summary(%L)',d),'{today,shifts}'), '1')
   || pg_temp.chk('org B subscription is its own', pg_temp.j(u_ob,'organization_administrator','public.my_organization_subscription()','{subscription,plan_name}'), 'Pro B')
   || pg_temp.chk('org A subscription is its own', pg_temp.j(u_oa,'organization_administrator','public.my_organization_subscription()','{subscription,plan_name}'), 'Pro A')
   || pg_temp.chk('org A sees only its own invoices', pg_temp.j(u_oa,'organization_administrator','public.my_organization_subscription()','{invoices,0,amount_due}'), '1500.00');

  -- ---- role boundaries ----
  report := report
   || pg_temp.chk('supervisor sees only sites in scope', pg_temp.j(u_sup,'supervisor','public.owner_dashboard_sites()','{total}'), '1')
   || pg_temp.chk('supervisor does not see other sites'' incidents', pg_temp.j(u_sup,'supervisor','public.owner_dashboard_summary()','{incidents,open}'), '1')
   || pg_temp.chk('supervisor cannot read the subscription', pg_temp.j(u_sup,'supervisor','public.my_organization_subscription()','{subscription}'), 'error=42501')
   || pg_temp.chk('employee cannot read the subscription', pg_temp.j(u_emp,'employee','public.my_organization_subscription()','{subscription}'), 'error=42501')
   || pg_temp.chk('client user cannot read the subscription', pg_temp.j(u_cli,'client_user','public.my_organization_subscription()','{subscription}'), 'error=42501')
   || pg_temp.chk('employee sees no other employees', pg_temp.j(u_emp,'employee','public.owner_dashboard_summary()','{workforce,total}'), '1')
   || pg_temp.chk('employee sees no invoices or contracts', pg_temp.j(u_emp,'employee','public.owner_dashboard_summary()','{contracts,active}'), '0')
   || pg_temp.chk('client user sees no employees', pg_temp.j(u_cli,'client_user','public.owner_dashboard_summary()','{workforce,total}'), '0')
   || pg_temp.chk('platform owner is refused', pg_temp.j(u_plat,'platform_administrator','public.owner_dashboard_summary()','{workforce}'), 'error=42501')
   || pg_temp.chk('platform owner cannot read a tenant subscription through this function', pg_temp.j(u_plat,'platform_administrator','public.my_organization_subscription()','{subscription}'), 'error=42501');

  -- ---- drill-downs behind the cards ----
  report := report
   || pg_temp.chk('drilldown: overdue tasks lists the overdue task', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_drilldown(%L, %L)','tasks_overdue',d),'{total}'), '1')
   || pg_temp.chk('drilldown: overdue task row names the task', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_drilldown(%L, %L)','tasks_overdue',d),'{rows,0,title}'), 'open overdue')
   || pg_temp.chk('drilldown: overdue task row names employee and site', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_drilldown(%L, %L)','tasks_overdue',d),'{rows,0,subtitle}'), 'Ann One · Alpha')
   || pg_temp.chk('drilldown: outstanding excludes cancelled', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_drilldown(%L, %L)','tasks_outstanding',d),'{total}'), '2')
   || pg_temp.chk('drilldown: expiring contracts', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_drilldown(%L, %L)','contracts_expiring',d),'{total}'), '1')
   || pg_temp.chk('drilldown: expiring contract links to its page', left(pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_drilldown(%L, %L)','contracts_expiring',d),'{rows,0,href}'), 11), '/contracts/')
   || pg_temp.chk('drilldown: expired contracts', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_drilldown(%L, %L)','contracts_expired',d),'{total}'), '2')
   || pg_temp.chk('drilldown: open incidents (own tenant only)', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_drilldown(''incidents_open'')','{total}'), '2')
   || pg_temp.chk('drilldown: pending leave', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_drilldown(''leave_pending'')','{total}'), '1')
   || pg_temp.chk('drilldown: expiring documents', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_drilldown(%L, %L)','documents_expiring',d),'{total}'), '1')
   || pg_temp.chk('drilldown: low stock', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_drilldown(''low_stock'')','{total}'), '1')
   || pg_temp.chk('drilldown: assets needing attention', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_drilldown(''assets_attention'')','{total}'), '3')
   || pg_temp.chk('drilldown: employees without assignment', pg_temp.j(u_oa,'organization_administrator',format('public.owner_dashboard_drilldown(%L, %L)','employees_no_assignment',d),'{total}'), '1')
   || pg_temp.chk('drilldown: unknown kind rejected', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_drilldown(''x; drop table tasks'')','{total}'), 'error=22023')
   || pg_temp.chk('drilldown: oversized page rejected', pg_temp.j(u_oa,'organization_administrator','public.owner_dashboard_drilldown(''tasks_overdue'', null, 1000)','{total}'), 'error=22023')
   || pg_temp.chk('drilldown: org B sees none of A''s records', pg_temp.j(u_ob,'organization_administrator',format('public.owner_dashboard_drilldown(%L, %L)','tasks_overdue',d),'{rows,0,title}'), 'other tenant')
   || pg_temp.chk('drilldown: supervisor limited to their scope', pg_temp.j(u_sup,'supervisor','public.owner_dashboard_drilldown(''incidents_open'')','{total}'), '1')
   || pg_temp.chk('drilldown: employee sees no contracts', pg_temp.j(u_emp,'employee',format('public.owner_dashboard_drilldown(%L, %L)','contracts_active',d),'{total}'), '0')
   || pg_temp.chk('drilldown: platform owner refused', pg_temp.j(u_plat,'platform_administrator','public.owner_dashboard_drilldown(''tasks_overdue'')','{total}'), 'error=42501');

  -- anon cannot execute
  set local role anon;
  begin perform public.owner_dashboard_summary(); r := 'allowed'; exception when others then r := sqlstate; end;
  reset role;
  report := report || pg_temp.chk('anon cannot execute the summary', r, '42501');

  select count(*) filter (where l like 'PASS%'), count(*) filter (where l like 'FAIL%')
    into pass_n, fail_n from unnest(string_to_array(trim(both E'\n' from report), E'\n')) as l;
  raise exception E'SCOPE_TEST_REPORT\n%\nSUMMARY: % passed, % failed\n', report, pass_n, fail_n;
end
$c$;
