-- Site scope on report_incident / submit_procurement_request (migration 20261210180000). Always rolled back.
do $c$
declare
  ta constant uuid := 'e4000000-0000-0000-0000-0000000000a1';
  c1 constant uuid := 'e4000000-0000-0000-0000-0000000000c1';
  s1 constant uuid := 'e4000000-0000-0000-0000-0000000000d1';
  s2 constant uuid := 'e4000000-0000-0000-0000-0000000000d2';
  u_adm constant uuid := 'e4000000-0000-0000-0000-000000000101';
  u_emp1 constant uuid := 'e4000000-0000-0000-0000-000000000102';
  u_emp2 constant uuid := 'e4000000-0000-0000-0000-000000000103';
  e1 constant uuid := 'e4000000-0000-0000-0000-000000000202';
  e2 constant uuid := 'e4000000-0000-0000-0000-000000000203';
  report text := ''; pass_n int; fail_n int; r text;
begin
  execute $h$
    create function pg_temp.act(p_sub uuid, p_role text, p_sql text) returns text language plpgsql as $f$
    begin
      perform set_config('request.jwt.claims', jsonb_build_object('sub', p_sub, 'role', 'authenticated',
        'app_metadata', jsonb_build_object('role', p_role))::text, true);
      set local role authenticated;
      begin execute p_sql; reset role; return 'ok';
      exception when others then reset role; return 'error=' || sqlstate || ' ' || left(sqlerrm, 70); end;
    end $f$;
  $h$;
  insert into public.organizations (id, name, status) values (ta, 'Scope Org', 'active');
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', v.t || '@ss-test.invalid', 'x', now(), '{}', '{}', now(), now()
    from (values (u_adm,'adm'),(u_emp1,'emp1'),(u_emp2,'emp2')) v(id,t);
  insert into public.profiles (id, tenant_id, first_name, last_name, email, role, status) values
    (u_adm, ta, 'A', 'Adm', 'adm@ss-test.invalid', 'organization_administrator', 'active'),
    (u_emp1, ta, 'E', 'One', 'emp1@ss-test.invalid', 'employee', 'active'),
    (u_emp2, ta, 'E', 'Two', 'emp2@ss-test.invalid', 'employee', 'active');
  insert into public.clients (id, tenant_id, name) values (c1, ta, 'C1');
  insert into public.sites (id, tenant_id, client_id, name) values (s1, ta, c1, 'S1'), (s2, ta, c1, 'S2');
  insert into public.employees (id, tenant_id, profile_id, employee_number, first_name, last_name, employment_start_date, home_site_id) values
    (e1, ta, u_emp1, 'E1', 'E', 'One', current_date, s1), (e2, ta, u_emp2, 'E2', 'E', 'Two', current_date, s2);
  insert into public.site_assignments (tenant_id, site_id, employee_id) values (ta, s1, e1), (ta, s2, e2);

  r := pg_temp.act(u_emp1, 'employee', format($q$select * from public.report_incident(%L, 'workplace_safety', 'low', now(), 'x', %L)$q$, ta, s1));
  report := report || format(E'%s  employee reports incident at own site (%s)\n', case when r='ok' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.act(u_emp1, 'employee', format($q$select * from public.report_incident(%L, 'workplace_safety', 'low', now(), 'x', %L)$q$, ta, s2));
  report := report || format(E'%s  employee cannot attach another site (%s)\n', case when r like 'error=%outside your scope%' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.act(u_emp1, 'employee', format($q$select * from public.report_incident(%L, 'workplace_safety', 'low', now(), 'x')$q$, ta));
  report := report || format(E'%s  employee can still report with no site (%s)\n', case when r='ok' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.act(u_adm, 'organization_administrator', format($q$select * from public.report_incident(%L, 'workplace_safety', 'low', now(), 'x', %L)$q$, ta, s2));
  report := report || format(E'%s  org admin can attach any site in the org (%s)\n', case when r='ok' then 'PASS' else 'FAIL' end, r);

  r := pg_temp.act(u_emp1, 'employee', format($q$select * from public.submit_procurement_request(%L, 'mops', 2, %L)$q$, ta, s1));
  report := report || format(E'%s  employee requests procurement for own site (%s)\n', case when r='ok' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.act(u_emp1, 'employee', format($q$select * from public.submit_procurement_request(%L, 'mops', 2, %L)$q$, ta, s2));
  report := report || format(E'%s  employee cannot request for another site (%s)\n', case when r like 'error=%outside your scope%' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.act(u_emp1, 'employee', format($q$select * from public.submit_procurement_request(%L, 'mops', 2)$q$, ta));
  report := report || format(E'%s  employee can still request with no site (%s)\n', case when r='ok' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.act(u_adm, 'organization_administrator', format($q$select * from public.submit_procurement_request(%L, 'mops', 2, %L)$q$, ta, s2));
  report := report || format(E'%s  org admin can request for any site (%s)\n', case when r='ok' then 'PASS' else 'FAIL' end, r);

  select count(*) filter (where l like 'PASS%'), count(*) filter (where l like 'FAIL%')
    into pass_n, fail_n from unnest(string_to_array(trim(both E'\n' from report), E'\n')) as l;
  raise exception E'SCOPE_TEST_REPORT\n%\nSUMMARY: % passed, % failed\n', report, pass_n, fail_n;
end
$c$;
