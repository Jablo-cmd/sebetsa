-- Server-side organisation suspension (migration 20261211120000). Always rolled back.
do $c$
declare
  os constant uuid := 'e8000000-0000-0000-0000-0000000000a1'; -- organisation that gets suspended
  oa constant uuid := 'e8000000-0000-0000-0000-0000000000b1'; -- bystander organisation
  oi constant uuid := 'e8000000-0000-0000-0000-0000000000c1'; -- inactive organisation (not suspended)
  u_pa constant uuid := 'e8000000-0000-0000-0000-000000000101';
  u_sadm constant uuid := 'e8000000-0000-0000-0000-000000000102';
  u_semp constant uuid := 'e8000000-0000-0000-0000-000000000103';
  u_aadm constant uuid := 'e8000000-0000-0000-0000-000000000104';
  u_iadm constant uuid := 'e8000000-0000-0000-0000-000000000105';
  u_spa constant uuid := 'e8000000-0000-0000-0000-000000000106'; -- profile in the suspended org, token says platform admin
  cs constant uuid := 'e8000000-0000-0000-0000-0000000000d1';
  ca constant uuid := 'e8000000-0000-0000-0000-0000000000d2';
  ss constant uuid := 'e8000000-0000-0000-0000-0000000000e1';
  sa constant uuid := 'e8000000-0000-0000-0000-0000000000e2';
  report text := ''; pass_n int; fail_n int; r text; n int; m int; s text; missing int;
begin
  execute $h$
    create function pg_temp.as_role(p_sub uuid, p_role text) returns void language plpgsql as $f$
    begin
      perform set_config('request.jwt.claims', jsonb_build_object('sub', p_sub, 'role', 'authenticated',
        'app_metadata', jsonb_build_object('role', p_role))::text, true);
    end $f$;
  $h$;
  execute $h$
    create function pg_temp.try(p_sub uuid, p_role text, p_sql text) returns text language plpgsql as $f$
    begin
      perform pg_temp.as_role(p_sub, p_role);
      set local role authenticated;
      begin execute p_sql; reset role; return 'ok';
      exception when others then reset role; return 'error=' || sqlstate || ' ' || left(sqlerrm, 70); end;
    end $f$;
  $h$;
  execute $h$
    create function pg_temp.cnt(p_sub uuid, p_role text, p_sql text) returns int language plpgsql as $f$
    declare v int;
    begin
      perform pg_temp.as_role(p_sub, p_role);
      set local role authenticated;
      begin execute p_sql into v; reset role; return v;
      exception when others then reset role; return -1; end;
    end $f$;
  $h$;

  insert into public.organizations (id, name, status) values (os, 'Suspend Me', 'active'), (oa, 'Bystander', 'active'), (oi, 'Inactive Org', 'inactive');
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', v.t || '@susp-test.invalid', 'x', now(), '{}', '{}', now(), now()
    from (values (u_pa,'pa'),(u_sadm,'sadm'),(u_semp,'semp'),(u_aadm,'aadm'),(u_iadm,'iadm'),(u_spa,'spa')) v(id,t);
  insert into public.profiles (id, tenant_id, first_name, last_name, email, role, status) values
    (u_pa, null, 'Plat', 'Owner', 'pa@susp-test.invalid', 'platform_administrator', 'active'),
    (u_sadm, os, 'Sus', 'Admin', 'sadm@susp-test.invalid', 'organization_administrator', 'active'),
    (u_semp, os, 'Sus', 'Emp', 'semp@susp-test.invalid', 'employee', 'active'),
    (u_aadm, oa, 'Act', 'Admin', 'aadm@susp-test.invalid', 'organization_administrator', 'active'),
    (u_iadm, oi, 'Ina', 'Admin', 'iadm@susp-test.invalid', 'organization_administrator', 'active'),
    (u_spa, os, 'Odd', 'Case', 'spa@susp-test.invalid', 'organization_administrator', 'active');
  insert into public.clients (id, tenant_id, name) values (cs, os, 'Client S'), (ca, oa, 'Client A');
  insert into public.sites (id, tenant_id, client_id, name) values (ss, os, cs, 'Site S'), (sa, oa, ca, 'Site A');
  insert into public.employees (tenant_id, profile_id, employee_number, first_name, last_name, employment_start_date)
    values (os, u_semp, 'S1', 'Sus', 'Emp', current_date);

  -- ===== baseline: while active, everything works =====
  n := pg_temp.cnt(u_sadm, 'organization_administrator', 'select count(*) from public.sites');
  report := report || format(E'%s  active organisation: administrator sees own site (%s)\n', case when n = 1 then 'PASS' else 'FAIL' end, n);
  r := pg_temp.try(u_sadm, 'organization_administrator', format($q$select * from public.report_incident(%L, 'workplace_safety', 'low', now(), 'before suspension', %L)$q$, os, ss));
  report := report || format(E'%s  active organisation: administrator can report an incident (%s)\n', case when r = 'ok' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.try(u_sadm, 'organization_administrator', format($q$insert into public.sites (tenant_id, client_id, name) values (%L, %L, 'Second site')$q$, os, cs));
  report := report || format(E'%s  active organisation: administrator can create a site (%s)\n', case when r = 'ok' then 'PASS' else 'FAIL' end, r);

  -- ===== the unprivileged cannot suspend =====
  r := pg_temp.try(u_sadm, 'organization_administrator', format($q$select public.platform_set_organization_status(%L,'suspended','suspending myself')$q$, os));
  report := report || format(E'%s  an organisation cannot suspend itself or others (%s)\n', case when r like 'error=42501%' then 'PASS' else 'FAIL' end, r);

  -- ===== suspend through the real platform function =====
  perform pg_temp.as_role(u_pa, 'platform_administrator');
  set local role authenticated;
  perform public.platform_set_organization_status(os, 'suspended', 'test suspension for non-payment');
  reset role;
  select status::text into s from public.organizations where id = os;
  report := report || format(E'%s  suspension recorded (%s)\n', case when s = 'suspended' then 'PASS' else 'FAIL' end, s);

  -- ===== reads are shut =====
  foreach r in array array['sites','clients','employees','incidents','tasks','shifts','audit_log'] loop
    n := pg_temp.cnt(u_sadm, 'organization_administrator', format('select count(*) from public.%I', r));
    report := report || format(E'%s  suspended administrator reads no rows from %s (%s)\n', case when n = 0 then 'PASS' else 'FAIL' end, r, n);
  end loop;
  n := pg_temp.cnt(u_semp, 'employee', 'select count(*) from public.employees');
  report := report || format(E'%s  suspended employee reads no employee rows (%s)\n', case when n = 0 then 'PASS' else 'FAIL' end, n);
  n := pg_temp.cnt(u_sadm, 'organization_administrator', 'select count(*) from public.notifications');
  report := report || format(E'%s  suspended administrator reads no notifications (%s)\n', case when n <= 0 then 'PASS' else 'FAIL' end, n);

  -- ===== writes are shut =====
  r := pg_temp.try(u_sadm, 'organization_administrator', format($q$insert into public.sites (tenant_id, client_id, name) values (%L, %L, 'Sneaky')$q$, os, cs));
  report := report || format(E'%s  suspended administrator cannot create a site (%s)\n', case when r like 'error=%' then 'PASS' else 'FAIL' end, r);
  perform pg_temp.try(u_sadm, 'organization_administrator', format($q$update public.sites set name = 'Hacked' where id = %L$q$, ss));
  select name into s from public.sites where id = ss;
  report := report || format(E'%s  suspended administrator cannot update a site (name now %s)\n', case when s = 'Site S' then 'PASS' else 'FAIL' end, s);
  perform pg_temp.try(u_sadm, 'organization_administrator', format($q$delete from public.sites where id = %L$q$, ss));
  select count(*) into n from public.sites where id = ss;
  report := report || format(E'%s  suspended administrator cannot delete a site (%s remain)\n', case when n = 1 then 'PASS' else 'FAIL' end, n);

  -- ===== definer functions refuse =====
  r := pg_temp.try(u_sadm, 'organization_administrator', format($q$select * from public.report_incident(%L, 'workplace_safety', 'low', now(), 'during suspension', %L)$q$, os, ss));
  report := report || format(E'%s  suspended: report_incident refused (%s)\n', case when r like 'error=42501%organization is suspended%' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.try(u_sadm, 'organization_administrator', format($q$select * from public.submit_procurement_request(%L, 'paper', 2, %L)$q$, os, ss));
  report := report || format(E'%s  suspended: submit_procurement_request refused (%s)\n', case when r like 'error=42501%organization is suspended%' then 'PASS' else 'FAIL' end, r);
  select count(*) into n from public.incidents where tenant_id = os and description = 'during suspension';
  report := report || format(E'%s  no incident was written during suspension (%s)\n', case when n = 0 then 'PASS' else 'FAIL' end, n);
  -- a suspended user cannot aim a definer function at another tenant either
  r := pg_temp.try(u_sadm, 'organization_administrator', format($q$select * from public.report_incident(%L, 'workplace_safety', 'low', now(), 'cross tenant', %L)$q$, oa, sa));
  select count(*) into n from public.incidents where tenant_id = oa;
  report := report || format(E'%s  suspended user cannot write into another tenant through a definer function (%s, %s rows)\n', case when r like 'error=%' and n = 0 then 'PASS' else 'FAIL' end, r, n);

  -- structural: no unguarded definer function is callable
  select count(*) into missing
    from pg_proc p join pg_language l on l.oid = p.prolang
   where p.pronamespace = 'public'::regnamespace and p.prosecdef and p.prokind = 'f' and l.lanname = 'plpgsql'
     and p.prorettype <> 'trigger'::regtype and has_function_privilege('authenticated', p.oid, 'execute')
     and p.proname not in ('record_presence', 'my_organization_subscription', 'caller_org_suspended')
     and pg_get_functiondef(p.oid) not like '%organization is suspended%';
  report := report || format(E'%s  every callable definer function carries the suspension guard (%s unguarded)\n', case when missing = 0 then 'PASS' else 'FAIL' end, missing);
  select count(*) into missing
    from information_schema.columns c join information_schema.tables tb on tb.table_schema = c.table_schema and tb.table_name = c.table_name
   where c.table_schema = 'public' and c.column_name = 'tenant_id' and tb.table_type = 'BASE TABLE'
     and not exists (select 1 from pg_policies pp where pp.schemaname = 'public' and pp.tablename = c.table_name and pp.policyname = 'org_suspended_blocked');
  report := report || format(E'%s  every tenant table has the restrictive suspension policy (%s missing)\n', case when missing = 0 then 'PASS' else 'FAIL' end, missing);
  select count(*) into n from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'org_suspended_blocked';
  report := report || format(E'%s  storage objects carry the suspension policy\n', case when n = 1 then 'PASS' else 'FAIL' end);

  -- ===== what a suspended user can still do =====
  n := pg_temp.cnt(u_sadm, 'organization_administrator', format($q$select count(*) from public.organizations where id = %L and status = 'suspended'$q$, os));
  report := report || format(E'%s  suspended user can still read their own organisation and see why (%s)\n', case when n = 1 then 'PASS' else 'FAIL' end, n);
  n := pg_temp.cnt(u_sadm, 'organization_administrator', format($q$select count(*) from public.profiles where id = %L$q$, u_sadm));
  report := report || format(E'%s  suspended user can still read their own profile (%s)\n', case when n = 1 then 'PASS' else 'FAIL' end, n);
  n := pg_temp.cnt(u_sadm, 'organization_administrator', 'select count(*) from public.profiles');
  report := report || format(E'%s  suspended user sees no colleagues (%s rows)\n', case when n = 1 then 'PASS' else 'FAIL' end, n);
  perform pg_temp.try(u_sadm, 'organization_administrator', format($q$update public.profiles set phone = '0821234567' where id = %L$q$, u_sadm));
  select coalesce(phone, '') into s from public.profiles where id = u_sadm;
  report := report || format(E'%s  suspended user cannot edit their profile\n', case when s <> '0821234567' then 'PASS' else 'FAIL' end);
  r := pg_temp.try(u_sadm, 'organization_administrator', 'select public.my_organization_subscription()');
  report := report || format(E'%s  suspended administrator can still read their own plan (%s)\n', case when r = 'ok' then 'PASS' else 'FAIL' end, r);
  delete from public.organization_presence where organization_id = os;
  r := pg_temp.try(u_sadm, 'organization_administrator', 'select public.record_presence()');
  select count(*) into n from public.organization_presence where organization_id = os;
  report := report || format(E'%s  heartbeat does not error and does not mark a suspended organisation active (%s, %s rows)\n', case when r = 'ok' and n = 0 then 'PASS' else 'FAIL' end, r, n);

  -- ===== other organisations are unaffected, and isolated as before =====
  n := pg_temp.cnt(u_aadm, 'organization_administrator', 'select count(*) from public.sites');
  report := report || format(E'%s  bystander organisation still sees only its own site (%s)\n', case when n = 1 then 'PASS' else 'FAIL' end, n);
  r := pg_temp.try(u_aadm, 'organization_administrator', format($q$select * from public.report_incident(%L, 'workplace_safety', 'low', now(), 'bystander ok', %L)$q$, oa, sa));
  report := report || format(E'%s  bystander organisation can still call definer functions (%s)\n', case when r = 'ok' then 'PASS' else 'FAIL' end, r);
  n := pg_temp.cnt(u_iadm, 'organization_administrator', 'select count(*) from public.profiles');
  report := report || format(E'%s  an inactive organisation is not treated as suspended (sees %s own profile row)\n', case when n >= 1 then 'PASS' else 'FAIL' end, n);

  -- ===== platform owner =====
  r := pg_temp.try(u_pa, 'platform_administrator', 'select public.platform_overview(current_date-29, current_date)');
  report := report || format(E'%s  platform owner still works while an organisation is suspended (%s)\n', case when r = 'ok' then 'PASS' else 'FAIL' end, r);
  n := pg_temp.cnt(u_pa, 'platform_administrator', 'select count(*) from public.sites');
  report := report || format(E'%s  platform owner still has no access to tenant data (%s)\n', case when n = 0 then 'PASS' else 'FAIL' end, n);
  -- a platform token is never treated as suspended, even if its profile row sits in a suspended organisation
  perform pg_temp.as_role(u_spa, 'platform_administrator');
  set local role authenticated;
  report := report || format(E'%s  platform administrators are never treated as suspended\n', case when public.caller_org_suspended() = false then 'PASS' else 'FAIL' end);
  reset role;
  report := report || format(E'%s  anon cannot execute the suspension helper\n', case when not has_function_privilege('anon', 'public.caller_org_suspended()', 'execute') then 'PASS' else 'FAIL' end);

  -- ===== reactivation restores access immediately =====
  perform pg_temp.as_role(u_pa, 'platform_administrator');
  set local role authenticated;
  perform public.platform_set_organization_status(os, 'active', 'paid up, reactivating');
  reset role;
  n := pg_temp.cnt(u_sadm, 'organization_administrator', 'select count(*) from public.sites');
  report := report || format(E'%s  reactivated: administrator sees the sites again with no new sign-in (%s)\n', case when n = 2 then 'PASS' else 'FAIL' end, n);
  r := pg_temp.try(u_sadm, 'organization_administrator', format($q$select * from public.report_incident(%L, 'workplace_safety', 'low', now(), 'after reactivation', %L)$q$, os, ss));
  report := report || format(E'%s  reactivated: definer functions work again (%s)\n', case when r = 'ok' then 'PASS' else 'FAIL' end, r);
  select count(*) into n from public.sites where id = ss and name = 'Site S';
  report := report || format(E'%s  nothing was lost or changed by the suspension\n', case when n = 1 then 'PASS' else 'FAIL' end);
  select count(*) into n from public.audit_log where entity_id = os and action in ('organization_suspended', 'organization_reactivated');
  report := report || format(E'%s  both transitions are audited (%s rows)\n', case when n = 2 then 'PASS' else 'FAIL' end, n);

  select count(*) filter (where l like 'PASS%'), count(*) filter (where l like 'FAIL%')
    into pass_n, fail_n from unnest(string_to_array(trim(both E'\n' from report), E'\n')) as l;
  raise exception E'SCOPE_TEST_REPORT\n%\nSUMMARY: % passed, % failed\n', report, pass_n, fail_n;
end
$c$;
