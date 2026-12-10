-- Client portal data boundary: a client_user sees only their own client's sites,
-- contracts, SLAs and measurements, and nothing internal. Always rolled back.
do $c$
declare
  ta constant uuid := 'e6000000-0000-0000-0000-0000000000a1';
  tb constant uuid := 'e6000000-0000-0000-0000-0000000000b1';
  c1 constant uuid := 'e6000000-0000-0000-0000-0000000000c1';
  c2 constant uuid := 'e6000000-0000-0000-0000-0000000000c2';
  cb constant uuid := 'e6000000-0000-0000-0000-0000000000cb';
  s1 constant uuid := 'e6000000-0000-0000-0000-0000000000d1';
  s2 constant uuid := 'e6000000-0000-0000-0000-0000000000d2';
  sb constant uuid := 'e6000000-0000-0000-0000-0000000000db';
  ct1 constant uuid := 'e6000000-0000-0000-0000-0000000000e1';
  ct2 constant uuid := 'e6000000-0000-0000-0000-0000000000e2';
  sla1 constant uuid := 'e6000000-0000-0000-0000-0000000000f1';
  sla2 constant uuid := 'e6000000-0000-0000-0000-0000000000f2';
  u_cli constant uuid := 'e6000000-0000-0000-0000-000000000101';
  u_nolink constant uuid := 'e6000000-0000-0000-0000-000000000102';
  u_emp constant uuid := 'e6000000-0000-0000-0000-000000000103';
  e1 constant uuid := 'e6000000-0000-0000-0000-000000000201';
  report text := ''; pass_n int; fail_n int; r text;
  tbl text; n int;
begin
  execute $h$
    create function pg_temp.cnt(p_sub uuid, p_role text, p_sql text) returns text language plpgsql as $f$
    declare v int;
    begin
      perform set_config('request.jwt.claims', jsonb_build_object('sub', p_sub, 'role', 'authenticated',
        'app_metadata', jsonb_build_object('role', p_role))::text, true);
      set local role authenticated;
      begin execute 'select count(*) from (' || p_sql || ') q' into v; reset role; return v::text;
      exception when others then reset role; return 'error=' || sqlstate; end;
    end $f$;
  $h$;
  insert into public.organizations (id, name, status) values (ta, 'Portal A', 'active'), (tb, 'Portal B', 'active');
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', v.t || '@cp-test.invalid', 'x', now(), '{}', '{}', now(), now()
    from (values (u_cli,'cli'),(u_nolink,'nolink'),(u_emp,'emp')) v(id,t);
  insert into public.clients (id, tenant_id, name) values (c1, ta, 'Client 1'), (c2, ta, 'Client 2'), (cb, tb, 'Client B');
  insert into public.sites (id, tenant_id, client_id, name) values (s1, ta, c1, 'S1'), (s2, ta, c2, 'S2'), (sb, tb, cb, 'SB');
  insert into public.profiles (id, tenant_id, first_name, last_name, email, role, status, client_id) values
    (u_cli, ta, 'C', 'Li', 'cli@cp-test.invalid', 'client_user', 'active', c1),
    (u_nolink, ta, 'N', 'Link', 'nolink@cp-test.invalid', 'client_user', 'active', null),
    (u_emp, ta, 'E', 'Mp', 'emp@cp-test.invalid', 'employee', 'active', null);
  insert into public.employees (id, tenant_id, profile_id, employee_number, first_name, last_name, employment_start_date, home_site_id)
    values (e1, ta, u_emp, 'E1', 'E', 'Mp', current_date, s1);
  insert into public.contracts (id, tenant_id, client_id, contract_number, start_date) values (ct1, ta, c1, 'CT1', current_date), (ct2, ta, c2, 'CT2', current_date);
  insert into public.contract_sites (tenant_id, contract_id, site_id) values (ta, ct1, s1), (ta, ct2, s2);
  insert into public.sla_definitions (id, tenant_id, contract_id, site_id, name, metric_type, target_value, threshold_operator) values
    (sla1, ta, ct1, s1, 'SLA1', 'task_completion_rate', 90, 'gte'), (sla2, ta, ct2, s2, 'SLA2', 'task_completion_rate', 90, 'gte');
  insert into public.sla_measurements (tenant_id, sla_definition_id, period_start, period_end, measured_value, target_met) values
    (ta, sla1, current_date - 30, current_date, 95, true), (ta, sla2, current_date - 30, current_date, 50, false);
  insert into public.tasks (tenant_id, site_id, assignee_id, title) values (ta, s1, e1, 'Internal task');
  insert into public.incidents (tenant_id, site_id, category, severity, occurred_at, description, reported_by, status)
    values (ta, s1, 'workplace_safety', 'low', now(), 'internal', u_emp, 'reported');

  -- what the portal needs: own client only
  report := report || format(E'%s  client sees own site only (%s, expect 1)\n', case when pg_temp.cnt(u_cli,'client_user','select 1 from public.sites')='1' then 'PASS' else 'FAIL' end, pg_temp.cnt(u_cli,'client_user','select 1 from public.sites'));
  report := report || format(E'%s  client sees own contract only (%s, expect 1)\n', case when pg_temp.cnt(u_cli,'client_user','select 1 from public.contracts')='1' then 'PASS' else 'FAIL' end, pg_temp.cnt(u_cli,'client_user','select 1 from public.contracts'));
  report := report || format(E'%s  client sees own SLA definition only (%s, expect 1)\n', case when pg_temp.cnt(u_cli,'client_user','select 1 from public.sla_definitions')='1' then 'PASS' else 'FAIL' end, pg_temp.cnt(u_cli,'client_user','select 1 from public.sla_definitions'));
  report := report || format(E'%s  client sees own measurement only (%s, expect 1)\n', case when pg_temp.cnt(u_cli,'client_user','select 1 from public.sla_measurements')='1' then 'PASS' else 'FAIL' end, pg_temp.cnt(u_cli,'client_user','select 1 from public.sla_measurements'));
  report := report || format(E'%s  client sees only own client row (%s, expect 1)\n', case when pg_temp.cnt(u_cli,'client_user','select 1 from public.clients')='1' then 'PASS' else 'FAIL' end, pg_temp.cnt(u_cli,'client_user','select 1 from public.clients'));

  -- an unlinked client user sees nothing at all
  foreach tbl in array array['sites','contracts','sla_definitions','sla_measurements','clients'] loop
    r := pg_temp.cnt(u_nolink, 'client_user', 'select 1 from public.' || tbl);
    report := report || format(E'%s  unlinked client user sees no %s (%s)\n', case when r='0' then 'PASS' else 'FAIL' end, tbl, r);
  end loop;

  -- nothing internal is visible to a client user
  foreach tbl in array array['employees','tasks','incidents','shifts','site_assignments','attendance_records','leave_requests','procurement_requests','assets','notification_deliveries','subscription_invoices','subscription_transactions','audit_log'] loop
    r := pg_temp.cnt(u_cli, 'client_user', 'select 1 from public.' || tbl);
    report := report || format(E'%s  client user sees no %s (%s)\n', case when r='0' then 'PASS' else 'FAIL' end, tbl, r);
  end loop;

  -- profiles: only their own row (no other staff)
  r := pg_temp.cnt(u_cli, 'client_user', 'select 1 from public.profiles');
  report := report || format(E'%s  client user sees only their own profile (%s, expect 1)\n', case when r='1' then 'PASS' else 'FAIL' end, r);

  -- cannot compute measurements or write
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u_cli, 'role', 'authenticated', 'app_metadata', jsonb_build_object('role','client_user'))::text, true);
  set local role authenticated;
  begin
    perform public.compute_sla_measurement(sla1, current_date - 7, current_date);
    r := 'allowed';
  exception when others then r := sqlstate; end;
  reset role;
  report := report || format(E'%s  client cannot compute SLA measurements (%s)\n', case when r <> 'allowed' then 'PASS' else 'FAIL' end, r);

  perform set_config('request.jwt.claims', jsonb_build_object('sub', u_cli, 'role', 'authenticated', 'app_metadata', jsonb_build_object('role','client_user'))::text, true);
  set local role authenticated;
  begin
    update public.sites set name = 'hacked' where id = s1;
    get diagnostics n = row_count;
    r := n::text;
  exception when others then r := 'denied'; end;
  reset role;
  report := report || format(E'%s  client cannot edit their site (%s)\n', case when r in ('0','denied') then 'PASS' else 'FAIL' end, r);

  select count(*) filter (where l like 'PASS%'), count(*) filter (where l like 'FAIL%')
    into pass_n, fail_n from unnest(string_to_array(trim(both E'\n' from report), E'\n')) as l;
  raise exception E'SCOPE_TEST_REPORT\n%\nSUMMARY: % passed, % failed\n', report, pass_n, fail_n;
end
$c$;
