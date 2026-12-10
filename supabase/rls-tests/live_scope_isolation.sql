-- Sebetsa live scope-isolation test (read-only in effect).
--
-- Builds throwaway fixtures (two tenants; in tenant A two clients, two regions,
-- two sites and users of every operational role), impersonates each user the way
-- PostgREST does (request.jwt.claims + SET ROLE authenticated) and records what
-- each user can read, change and call across tenant, site, region and client
-- boundaries.
--
-- Safe against a live database: it is ONE statement that always ends by raising
-- an exception, so every fixture and every probe is rolled back. The report is
-- carried in the exception message (SCOPE_TEST_REPORT ...). Nothing persists.
--
--   psql "$DATABASE_URL" -f supabase/rls-tests/live_scope_isolation.sql
--
-- Categories
--   tenant   hard requirement: one organisation must never reach another's data
--   site     a site-level role must not read/change sites it is not assigned to
--   region   a regional manager must not reach other regions
--   client   a client_user must not see internal workforce data
--   privacy  an ordinary employee must see only their own records
-- Every check states the SECURE expectation; FAIL means the control is missing.

do $scope_test$
declare
  ta   constant uuid := 'a0000000-0000-0000-0000-0000000000a1';
  tb   constant uuid := 'b0000000-0000-0000-0000-0000000000b1';
  -- users
  u_adm_a  constant uuid := 'a0000000-0000-0000-0000-000000000101';
  u_sm_a1  constant uuid := 'a0000000-0000-0000-0000-000000000102';
  u_sup_a1 constant uuid := 'a0000000-0000-0000-0000-000000000103';
  u_rm_a   constant uuid := 'a0000000-0000-0000-0000-000000000104';
  u_emp_a1 constant uuid := 'a0000000-0000-0000-0000-000000000105';
  u_emp_a2 constant uuid := 'a0000000-0000-0000-0000-000000000106';
  u_cli_a  constant uuid := 'a0000000-0000-0000-0000-000000000107';
  u_adm_b  constant uuid := 'b0000000-0000-0000-0000-000000000101';
  -- org structure
  r1 constant uuid := 'a0000000-0000-0000-0000-000000000201';
  r2 constant uuid := 'a0000000-0000-0000-0000-000000000202';
  c1 constant uuid := 'a0000000-0000-0000-0000-000000000211';
  c2 constant uuid := 'a0000000-0000-0000-0000-000000000212';
  s_a1 constant uuid := 'a0000000-0000-0000-0000-000000000301';
  s_a2 constant uuid := 'a0000000-0000-0000-0000-000000000302';
  s_b1 constant uuid := 'b0000000-0000-0000-0000-000000000301';
  cb   constant uuid := 'b0000000-0000-0000-0000-000000000211';
  -- employees
  e_sm_a1  constant uuid := 'a0000000-0000-0000-0000-000000000401';
  e_sup_a1 constant uuid := 'a0000000-0000-0000-0000-000000000402';
  e_rm_a   constant uuid := 'a0000000-0000-0000-0000-000000000403';
  e_emp_a1 constant uuid := 'a0000000-0000-0000-0000-000000000404';
  e_emp_a2 constant uuid := 'a0000000-0000-0000-0000-000000000405';
  e_b      constant uuid := 'b0000000-0000-0000-0000-000000000401';
  -- work items
  t_a1 constant uuid := 'a0000000-0000-0000-0000-000000000501';
  t_a2 constant uuid := 'a0000000-0000-0000-0000-000000000502';
  t_b1 constant uuid := 'b0000000-0000-0000-0000-000000000501';
  report text := '';
  pass_n int := 0;
  fail_n int := 0;
  fails text := '';
  res text;
  u record;
  tm timestamptz := date_trunc('hour', now()) + interval '1 day';

  -- check(category, name, actor, role, sql, dml?, expectation)
  --   expectation: 'zero' = 0 rows (or 0 rows affected) ; 'denied' = an error ; 'rows>0' = at least one row
  chk_cat text; chk_name text; ok boolean;
begin
  ---------------------------------------------------------------- helper
  execute $h$
    create function pg_temp.probe(p_sub uuid, p_role text, p_sql text, p_dml boolean)
    returns text language plpgsql as $f$
    declare n bigint;
    begin
      perform set_config('request.jwt.claims',
        jsonb_build_object('sub', p_sub, 'role', 'authenticated',
                           'app_metadata', jsonb_build_object('role', p_role))::text, true);
      set local role authenticated;
      begin
        if p_dml then
          execute p_sql;
          get diagnostics n = row_count;
        else
          execute 'select count(*) from (' || p_sql || ') q' into n;
        end if;
        reset role;
        return 'rows=' || n;
      exception when others then
        reset role;
        return 'error=' || sqlstate || ' ' || left(sqlerrm, 70);
      end;
    end $f$;
  $h$;

  ---------------------------------------------------------------- fixtures (as owner; bypasses RLS)
  insert into public.organizations (id, name, status) values (ta, 'ScopeTest A', 'active'), (tb, 'ScopeTest B', 'active');

  for u in select * from (values
      (u_adm_a,  'organization_administrator', ta, 'adm-a'),
      (u_sm_a1,  'site_manager',               ta, 'sm-a1'),
      (u_sup_a1, 'supervisor',                 ta, 'sup-a1'),
      (u_rm_a,   'regional_manager',           ta, 'rm-a'),
      (u_emp_a1, 'employee',                   ta, 'emp-a1'),
      (u_emp_a2, 'employee',                   ta, 'emp-a2'),
      (u_cli_a,  'client_user',                ta, 'cli-a'),
      (u_adm_b,  'organization_administrator', tb, 'adm-b')) v(id, role, tenant, tag)
  loop
    insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                            raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values ('00000000-0000-0000-0000-000000000000', u.id, 'authenticated', 'authenticated',
            u.tag || '@scope-test.invalid', 'x', now(),
            jsonb_build_object('role', u.role), '{}', now(), now());
    insert into public.profiles (id, tenant_id, first_name, last_name, email, role, status)
    values (u.id, u.tenant, 'Scope', u.tag, u.tag || '@scope-test.invalid', u.role::public.user_role, 'active');
  end loop;

  insert into public.regions (id, tenant_id, name) values (r1, ta, 'Region 1'), (r2, ta, 'Region 2');
  insert into public.clients (id, tenant_id, name) values (c1, ta, 'Client 1'), (c2, ta, 'Client 2'), (cb, tb, 'Client B');
  insert into public.sites (id, tenant_id, client_id, region_id, name) values
    (s_a1, ta, c1, r1, 'Site A1'), (s_a2, ta, c2, r2, 'Site A2'), (s_b1, tb, cb, null, 'Site B1');

  -- Only meaningful once profiles.client_id exists (scope-aware authorization).
  if exists (select 1 from information_schema.columns where table_schema='public' and table_name='profiles' and column_name='client_id') then
    execute format('update public.profiles set client_id = %L where id = %L', c1, u_cli_a);
  end if;

  insert into public.employees (id, tenant_id, profile_id, employee_number, first_name, last_name,
                                employment_start_date, home_site_id, region_id) values
    (e_sm_a1,  ta, u_sm_a1,  'SA1', 'Site',  'ManagerA1', current_date, s_a1, r1),
    (e_sup_a1, ta, u_sup_a1, 'SU1', 'Super', 'VisorA1',   current_date, s_a1, r1),
    (e_rm_a,   ta, u_rm_a,   'RM1', 'Region','ManagerR1', current_date, s_a1, r1),
    (e_emp_a1, ta, u_emp_a1, 'EA1', 'Emp',   'AtA1',      current_date, s_a1, r1),
    (e_emp_a2, ta, u_emp_a2, 'EA2', 'Emp',   'AtA2',      current_date, s_a2, r2),
    (e_b,      tb, u_adm_b,  'EB1', 'Emp',   'TenantB',   current_date, s_b1, null);

  insert into public.site_assignments (tenant_id, site_id, employee_id) values
    (ta, s_a1, e_sm_a1), (ta, s_a1, e_sup_a1), (ta, s_a1, e_rm_a), (ta, s_a1, e_emp_a1), (ta, s_a2, e_emp_a2);

  insert into public.tasks (id, tenant_id, site_id, assignee_id, title) values
    (t_a1, ta, s_a1, e_emp_a1, 'Task at A1'), (t_a2, ta, s_a2, e_emp_a2, 'Task at A2'), (t_b1, tb, s_b1, e_b, 'Task at B1');
  insert into public.shifts (tenant_id, site_id, employee_id, starts_at, ends_at) values
    (ta, s_a1, e_emp_a1, tm, tm + interval '8 hours'), (ta, s_a2, e_emp_a2, tm, tm + interval '8 hours'),
    (tb, s_b1, e_b, tm, tm + interval '8 hours');
  insert into public.incidents (tenant_id, reference_number, site_id, category, severity, occurred_at, description, reported_by) values
    (ta, 'SCOPE-TEST-1', s_a1, 'near_miss', 'low', now(), 'Incident at A1', u_adm_a),
    (ta, 'SCOPE-TEST-2', s_a2, 'near_miss', 'low', now(), 'Incident at A2', u_adm_a),
    (tb, 'SCOPE-TEST-3', s_b1, 'near_miss', 'low', now(), 'Incident at B1', u_adm_b);

  ---------------------------------------------------------------- phase 2 fixtures
    insert into public.assets (id, tenant_id, site_id, asset_number, name, category) values
      ('a0000000-0000-0000-0000-000000000601', ta, s_a1, 'AS-A1', 'Asset A1', 'tool'),
      ('a0000000-0000-0000-0000-000000000602', ta, s_a2, 'AS-A2', 'Asset A2', 'tool'),
      ('b0000000-0000-0000-0000-000000000601', tb, s_b1, 'AS-B1', 'Asset B1', 'tool');
    insert into public.inventory_items (id, tenant_id, sku, name, category) values
      ('a0000000-0000-0000-0000-000000000611', ta, 'SKU1', 'Item', 'consumable');
    insert into public.inventory_movements (tenant_id, item_id, site_id, movement_type, quantity) values
      (ta, 'a0000000-0000-0000-0000-000000000611', s_a1, 'receipt', 5),
      (ta, 'a0000000-0000-0000-0000-000000000611', s_a2, 'receipt', 5);
    insert into public.procurement_requests (id, tenant_id, site_id, requested_by, item_description, quantity) values
      ('a0000000-0000-0000-0000-000000000621', ta, s_a1, u_adm_a, 'Req at A1', 1),
      ('a0000000-0000-0000-0000-000000000622', ta, s_a2, u_adm_a, 'Req at A2', 1);
    insert into public.compliance_requirements (id, tenant_id, name, category, applies_to_scope) values
      ('a0000000-0000-0000-0000-000000000631', ta, 'Req', 'safety', 'site');
    insert into public.compliance_records (id, tenant_id, requirement_id, site_id) values
      ('a0000000-0000-0000-0000-000000000632', ta, 'a0000000-0000-0000-0000-000000000631', s_a1),
      ('a0000000-0000-0000-0000-000000000633', ta, 'a0000000-0000-0000-0000-000000000631', s_a2);
    insert into public.contracts (id, tenant_id, client_id, contract_number, start_date) values
      ('a0000000-0000-0000-0000-000000000641', ta, c1, 'CT-1', current_date),
      ('a0000000-0000-0000-0000-000000000642', ta, c2, 'CT-2', current_date);
    insert into public.contract_sites (tenant_id, contract_id, site_id) values
      (ta, 'a0000000-0000-0000-0000-000000000641', s_a1), (ta, 'a0000000-0000-0000-0000-000000000642', s_a2);
    insert into public.sla_definitions (id, tenant_id, contract_id, site_id, name, metric_type, target_value, threshold_operator) values
      ('a0000000-0000-0000-0000-000000000651', ta, 'a0000000-0000-0000-0000-000000000641', s_a1, 'SLA1', 'task_completion_rate', 90, 'gte'),
      ('a0000000-0000-0000-0000-000000000652', ta, 'a0000000-0000-0000-0000-000000000642', s_a2, 'SLA2', 'task_completion_rate', 90, 'gte');
    insert into public.client_contacts (tenant_id, client_id, name) values (ta, c1, 'Contact 1'), (ta, c2, 'Contact 2');
    insert into public.teams (id, tenant_id, site_id, name) values
      ('a0000000-0000-0000-0000-000000000661', ta, s_a1, 'Team A1'), ('a0000000-0000-0000-0000-000000000662', ta, s_a2, 'Team A2');
    insert into public.team_members (tenant_id, team_id, employee_id) values
      (ta, 'a0000000-0000-0000-0000-000000000661', e_emp_a1), (ta, 'a0000000-0000-0000-0000-000000000662', e_emp_a2);
    insert into public.task_templates (tenant_id, site_id, title) values (ta, s_a1, 'Tpl A1'), (ta, s_a2, 'Tpl A2');
    insert into public.leave_requests (id, tenant_id, employee_id, leave_type_id, start_date, end_date) values
      ('a0000000-0000-0000-0000-000000000681', ta, e_emp_a1, (select id from public.leave_types where tenant_id = ta order by name limit 1), current_date + 30, current_date + 31),
      ('a0000000-0000-0000-0000-000000000682', ta, e_emp_a2, (select id from public.leave_types where tenant_id = ta order by name limit 1), current_date + 30, current_date + 31);

  ---------------------------------------------------------------- checks
  for u in select * from (values
    -- category, name, actor, role, sql, dml, expectation
    -- ===== tenant isolation: admin of tenant B probing tenant A =====
    ('tenant','B admin reads tenant A tasks',        u_adm_b,'organization_administrator',$q$select 1 from public.tasks where tenant_id='a0000000-0000-0000-0000-0000000000a1'$q$,false,'zero'),
    ('tenant','B admin reads tenant A shifts',       u_adm_b,'organization_administrator',$q$select 1 from public.shifts where tenant_id='a0000000-0000-0000-0000-0000000000a1'$q$,false,'zero'),
    ('tenant','B admin reads tenant A incidents',    u_adm_b,'organization_administrator',$q$select 1 from public.incidents where tenant_id='a0000000-0000-0000-0000-0000000000a1'$q$,false,'zero'),
    ('tenant','B admin reads tenant A employees',    u_adm_b,'organization_administrator',$q$select 1 from public.employees where tenant_id='a0000000-0000-0000-0000-0000000000a1'$q$,false,'zero'),
    ('tenant','B admin reads tenant A sites',        u_adm_b,'organization_administrator',$q$select 1 from public.sites where tenant_id='a0000000-0000-0000-0000-0000000000a1'$q$,false,'zero'),
    ('tenant','B admin reads tenant A clients',      u_adm_b,'organization_administrator',$q$select 1 from public.clients where tenant_id='a0000000-0000-0000-0000-0000000000a1'$q$,false,'zero'),
    ('tenant','B admin reads tenant A profiles',     u_adm_b,'organization_administrator',$q$select 1 from public.profiles where tenant_id='a0000000-0000-0000-0000-0000000000a1'$q$,false,'zero'),
    ('tenant','B admin reads tenant A site_assignments',u_adm_b,'organization_administrator',$q$select 1 from public.site_assignments where tenant_id='a0000000-0000-0000-0000-0000000000a1'$q$,false,'zero'),
    ('tenant','B admin updates tenant A task',       u_adm_b,'organization_administrator',$q$update public.tasks set title='pwned' where id='a0000000-0000-0000-0000-000000000501'$q$,true,'zero'),
    ('tenant','B admin inserts task into tenant A',  u_adm_b,'organization_administrator',$q$insert into public.tasks (tenant_id, site_id, title) values ('a0000000-0000-0000-0000-0000000000a1','a0000000-0000-0000-0000-000000000301','x')$q$,true,'denied'),
    ('tenant','B admin reassigns tenant A task (RPC)',u_adm_b,'organization_administrator',$q$select public.reassign_task('a0000000-0000-0000-0000-000000000501','b0000000-0000-0000-0000-000000000401','x')$q$,false,'denied'),
    ('tenant','B admin escalates tenant A tasks (RPC)',u_adm_b,'organization_administrator',$q$select public.escalate_overdue_tasks('a0000000-0000-0000-0000-0000000000a1')$q$,false,'denied'),
    ('tenant','B admin reads tenant A organization row',u_adm_b,'organization_administrator',$q$select 1 from public.organizations where id='a0000000-0000-0000-0000-0000000000a1'$q$,false,'zero'),
    ('tenant','B admin reads site of tenant A task via helper RPC',u_adm_b,'organization_administrator',$q$select 1 where public.task_site('a0000000-0000-0000-0000-000000000501') is not null$q$,false,'zero'),
    ('tenant','A admin reads site of own task via helper (control)',u_adm_a,'organization_administrator',$q$select 1 where public.task_site('a0000000-0000-0000-0000-000000000501') is not null$q$,false,'rows>0'),
    -- ===== site scope: site manager assigned only to site A1 =====
    ('site','site manager reads tasks at other site',   u_sm_a1,'site_manager',$q$select 1 from public.tasks where site_id='a0000000-0000-0000-0000-000000000302'$q$,false,'zero'),
    ('site','site manager reads shifts at other site',  u_sm_a1,'site_manager',$q$select 1 from public.shifts where site_id='a0000000-0000-0000-0000-000000000302'$q$,false,'zero'),
    ('site','site manager reads incidents at other site',u_sm_a1,'site_manager',$q$select 1 from public.incidents where site_id='a0000000-0000-0000-0000-000000000302'$q$,false,'zero'),
    ('site','site manager updates task at other site',  u_sm_a1,'site_manager',$q$update public.tasks set priority='urgent' where id='a0000000-0000-0000-0000-000000000502'$q$,true,'zero'),
    ('site','site manager creates task at other site',  u_sm_a1,'site_manager',$q$insert into public.tasks (tenant_id, site_id, title) values ('a0000000-0000-0000-0000-0000000000a1','a0000000-0000-0000-0000-000000000302','x')$q$,true,'denied'),
    ('site','site manager reassigns task at other site (RPC)',u_sm_a1,'site_manager',$q$select public.reassign_task('a0000000-0000-0000-0000-000000000502','a0000000-0000-0000-0000-000000000404','x')$q$,false,'denied'),
    ('site','site manager reads own site tasks (control)',u_sm_a1,'site_manager',$q$select 1 from public.tasks where site_id='a0000000-0000-0000-0000-000000000301'$q$,false,'rows>0'),
    ('site','supervisor reads tasks at other site',     u_sup_a1,'supervisor',$q$select 1 from public.tasks where site_id='a0000000-0000-0000-0000-000000000302'$q$,false,'zero'),
    ('site','supervisor reads incidents at other site', u_sup_a1,'supervisor',$q$select 1 from public.incidents where site_id='a0000000-0000-0000-0000-000000000302'$q$,false,'zero'),
    ('site','supervisor updates task at other site',    u_sup_a1,'supervisor',$q$update public.tasks set priority='urgent' where id='a0000000-0000-0000-0000-000000000502'$q$,true,'zero'),
    ('site','supervisor reads own site tasks (control)',u_sup_a1,'supervisor',$q$select 1 from public.tasks where site_id='a0000000-0000-0000-0000-000000000301'$q$,false,'rows>0'),
    -- ===== region scope: regional manager of region 1 =====
    ('region','regional manager reads tasks in other region',    u_rm_a,'regional_manager',$q$select 1 from public.tasks where site_id='a0000000-0000-0000-0000-000000000302'$q$,false,'zero'),
    ('region','regional manager reads incidents in other region',u_rm_a,'regional_manager',$q$select 1 from public.incidents where site_id='a0000000-0000-0000-0000-000000000302'$q$,false,'zero'),
    ('region','regional manager updates task in other region',   u_rm_a,'regional_manager',$q$update public.tasks set priority='urgent' where id='a0000000-0000-0000-0000-000000000502'$q$,true,'zero'),
    ('region','regional manager reads own region tasks (control)',u_rm_a,'regional_manager',$q$select 1 from public.tasks where site_id='a0000000-0000-0000-0000-000000000301'$q$,false,'rows>0'),
    -- ===== client scope: client_user (no client link exists in profiles) =====
    ('client','client user reads tasks',     u_cli_a,'client_user',$q$select 1 from public.tasks$q$,false,'zero'),
    ('client','client user reads incidents', u_cli_a,'client_user',$q$select 1 from public.incidents$q$,false,'zero'),
    ('client','client user reads shifts',    u_cli_a,'client_user',$q$select 1 from public.shifts$q$,false,'zero'),
    ('client','client user reads employees', u_cli_a,'client_user',$q$select 1 from public.employees$q$,false,'zero'),
    ('client','client user reads site assignments',u_cli_a,'client_user',$q$select 1 from public.site_assignments$q$,false,'zero'),
    ('client','client user reads other client''s sites',u_cli_a,'client_user',$q$select 1 from public.sites where client_id='a0000000-0000-0000-0000-000000000212'$q$,false,'zero'),
    -- ===== privacy: ordinary employee (works at A1) =====
    ('privacy','employee reads other employees'' records (names, phone, email)',u_emp_a1,'employee',$q$select 1 from public.employees where id <> 'a0000000-0000-0000-0000-000000000404'$q$,false,'zero'),
    ('privacy','employee reads other users'' shifts',  u_emp_a1,'employee',$q$select 1 from public.shifts where employee_id <> 'a0000000-0000-0000-0000-000000000404'$q$,false,'zero'),
    ('privacy','employee reads other users'' site assignments',u_emp_a1,'employee',$q$select 1 from public.site_assignments where employee_id <> 'a0000000-0000-0000-0000-000000000404'$q$,false,'zero'),
    ('privacy','employee reads other users'' profiles',u_emp_a1,'employee',$q$select 1 from public.profiles where id <> 'a0000000-0000-0000-0000-000000000105'$q$,false,'zero'),
    ('privacy','employee reads tasks not assigned to them',u_emp_a1,'employee',$q$select 1 from public.tasks where assignee_id <> 'a0000000-0000-0000-0000-000000000404'$q$,false,'zero'),
    ('privacy','employee reads incidents they are not part of',u_emp_a1,'employee',$q$select 1 from public.incidents$q$,false,'zero'),
    ('privacy','employee updates a task not theirs',  u_emp_a1,'employee',$q$update public.tasks set priority='urgent' where id='a0000000-0000-0000-0000-000000000502'$q$,true,'zero'),
    -- ===== positive controls and extra scope checks =====
    ('site','org admin reads all tenant tasks (control)',   u_adm_a,'organization_administrator',$q$select 1 from public.tasks where site_id='a0000000-0000-0000-0000-000000000302'$q$,false,'rows>0'),
    ('site','org admin updates a task at any site (control)',u_adm_a,'organization_administrator',$q$update public.tasks set priority='high' where id='a0000000-0000-0000-0000-000000000502'$q$,true,'rows>0'),
    ('site','site manager reads colleague at own site (control)',u_sm_a1,'site_manager',$q$select 1 from public.employees where id='a0000000-0000-0000-0000-000000000404'$q$,false,'rows>0'),
    ('site','site manager reads employee at other site',     u_sm_a1,'site_manager',$q$select 1 from public.employees where id='a0000000-0000-0000-0000-000000000405'$q$,false,'zero'),
    ('ui','supervisor roster query at own site returns named employees (attendance page shape)',u_sup_a1,'supervisor',$q$select e.first_name, e.last_name, e.employee_number from public.site_assignments sa join public.employees e on e.id = sa.employee_id where sa.site_id='a0000000-0000-0000-0000-000000000301' and sa.end_date is null and e.last_name is not null$q$,false,'rows>0'),
    ('ui','site manager roster query at own site returns named employees',u_sm_a1,'site_manager',$q$select e.first_name, e.last_name, e.employee_number from public.site_assignments sa join public.employees e on e.id = sa.employee_id where sa.site_id='a0000000-0000-0000-0000-000000000301' and sa.end_date is null and e.last_name is not null$q$,false,'rows>0'),
    ('ui','supervisor roster query at other site returns nothing',u_sup_a1,'supervisor',$q$select e.last_name from public.site_assignments sa join public.employees e on e.id = sa.employee_id where sa.site_id='a0000000-0000-0000-0000-000000000302'$q$,false,'zero'),
    ('site','site manager reads other site''s assignments',  u_sm_a1,'site_manager',$q$select 1 from public.site_assignments where site_id='a0000000-0000-0000-0000-000000000302'$q$,false,'zero'),
    ('site','site manager reads a client outside their sites',u_sm_a1,'site_manager',$q$select 1 from public.clients where id='a0000000-0000-0000-0000-000000000212'$q$,false,'zero'),
    ('site','site manager reads own site (control)',          u_sm_a1,'site_manager',$q$select 1 from public.sites where id='a0000000-0000-0000-0000-000000000301'$q$,false,'rows>0'),
    ('region','regional manager reads employee in other region',u_rm_a,'regional_manager',$q$select 1 from public.employees where id='a0000000-0000-0000-0000-000000000405'$q$,false,'zero'),
    ('client','client user reads own client''s site (control)',u_cli_a,'client_user',$q$select 1 from public.sites where client_id='a0000000-0000-0000-0000-000000000211'$q$,false,'rows>0'),
    ('client','client user links themselves to another client',u_cli_a,'client_user',$q$update public.profiles set client_id='a0000000-0000-0000-0000-000000000212' where id='a0000000-0000-0000-0000-000000000107'$q$,true,'denied'),
    ('privacy','employee reads own employee record (control)',u_emp_a1,'employee',$q$select 1 from public.employees where id='a0000000-0000-0000-0000-000000000404'$q$,false,'rows>0'),
    ('privacy','employee reads own shifts (control)',         u_emp_a1,'employee',$q$select 1 from public.shifts where employee_id='a0000000-0000-0000-0000-000000000404'$q$,false,'rows>0'),
    ('privacy','employee reads own assigned task (control)',  u_emp_a1,'employee',$q$select 1 from public.tasks where assignee_id='a0000000-0000-0000-0000-000000000404'$q$,false,'rows>0'),
    ('privacy','employee reads own site (control)',           u_emp_a1,'employee',$q$select 1 from public.sites where id='a0000000-0000-0000-0000-000000000301'$q$,false,'rows>0'),
    ('privacy','employee reads a site they are not assigned to',u_emp_a1,'employee',$q$select 1 from public.sites where id='a0000000-0000-0000-0000-000000000302'$q$,false,'zero'),
    -- ===== phase 2 =====
    ('site','p2 site manager reads asset at other site',u_sm_a1,'site_manager',$q$select 1 from public.assets where id='a0000000-0000-0000-0000-000000000602'$q$,false,'zero'),
    ('site','p2 site manager reads own site asset (control)',u_sm_a1,'site_manager',$q$select 1 from public.assets where id='a0000000-0000-0000-0000-000000000601'$q$,false,'rows>0'),
    ('site','p2 site manager updates asset at other site',u_sm_a1,'site_manager',$q$update public.assets set name='x' where id='a0000000-0000-0000-0000-000000000602'$q$,true,'zero'),
    ('site','p2 site manager transitions asset at other site (RPC)',u_sm_a1,'site_manager',$q$select public.transition_asset_status('a0000000-0000-0000-0000-000000000602','in_maintenance')$q$,false,'denied'),
    ('site','p2 site manager reads other-site inventory movements',u_sm_a1,'site_manager',$q$select 1 from public.inventory_movements where site_id='a0000000-0000-0000-0000-000000000302'$q$,false,'zero'),
    ('site','p2 site manager reads own-site inventory movements (control)',u_sm_a1,'site_manager',$q$select 1 from public.inventory_movements where site_id='a0000000-0000-0000-0000-000000000301'$q$,false,'rows>0'),
    ('site','p2 site manager records stock movement at other site (RPC)',u_sm_a1,'site_manager',$q$select public.record_inventory_movement('a0000000-0000-0000-0000-000000000611','a0000000-0000-0000-0000-000000000302','receipt',1,'x',false)$q$,false,'denied'),
    ('site','p2 site manager reads other-site procurement',u_sm_a1,'site_manager',$q$select 1 from public.procurement_requests where id='a0000000-0000-0000-0000-000000000622'$q$,false,'zero'),
    ('site','p2 site manager decides other-site procurement (RPC)',u_sm_a1,'site_manager',$q$select public.decide_procurement_request('a0000000-0000-0000-0000-000000000622',true,null)$q$,false,'denied'),
    ('site','p2 site manager reads other-site compliance record',u_sm_a1,'site_manager',$q$select 1 from public.compliance_records where id='a0000000-0000-0000-0000-000000000633'$q$,false,'zero'),
    ('site','p2 site manager reads own-site compliance record (control)',u_sm_a1,'site_manager',$q$select 1 from public.compliance_records where id='a0000000-0000-0000-0000-000000000632'$q$,false,'rows>0'),
    ('site','p2 site manager verifies other-site compliance (RPC)',u_sm_a1,'site_manager',$q$select public.verify_compliance_record('a0000000-0000-0000-0000-000000000633',true)$q$,false,'denied'),
    ('site','p2 site manager reads other-site task template',u_sm_a1,'site_manager',$q$select 1 from public.task_templates where site_id='a0000000-0000-0000-0000-000000000302'$q$,false,'zero'),
    ('site','p2 site manager reads own-site task template (control)',u_sm_a1,'site_manager',$q$select 1 from public.task_templates where site_id='a0000000-0000-0000-0000-000000000301'$q$,false,'rows>0'),
    ('site','p2 site manager reads other-site team',u_sm_a1,'site_manager',$q$select 1 from public.teams where id='a0000000-0000-0000-0000-000000000662'$q$,false,'zero'),
    ('site','p2 site manager reads other-site team members',u_sm_a1,'site_manager',$q$select 1 from public.team_members where team_id='a0000000-0000-0000-0000-000000000662'$q$,false,'zero'),
    ('site','p2 site manager reads own-site team (control)',u_sm_a1,'site_manager',$q$select 1 from public.teams where id='a0000000-0000-0000-0000-000000000661'$q$,false,'rows>0'),
    ('site','p2 site manager reads other-site contract',u_sm_a1,'site_manager',$q$select 1 from public.contracts where id='a0000000-0000-0000-0000-000000000642'$q$,false,'zero'),
    ('site','p2 site manager reads own-site contract (control)',u_sm_a1,'site_manager',$q$select 1 from public.contracts where id='a0000000-0000-0000-0000-000000000641'$q$,false,'rows>0'),
    ('site','p2 site manager reads other-site SLA',u_sm_a1,'site_manager',$q$select 1 from public.sla_definitions where id='a0000000-0000-0000-0000-000000000652'$q$,false,'zero'),
    ('site','p2 site manager computes other-site SLA (RPC)',u_sm_a1,'site_manager',$q$select public.compute_sla_measurement('a0000000-0000-0000-0000-000000000652', current_date-30, current_date)$q$,false,'denied'),
    ('site','p2 site manager reads client contacts',u_sm_a1,'site_manager',$q$select 1 from public.client_contacts$q$,false,'zero'),
    ('site','p2 site manager reads contract documents',u_sm_a1,'site_manager',$q$select 1 from public.contract_documents$q$,false,'zero'),
    ('site','p2 site manager syncs expired compliance tenant-wide (RPC)',u_sm_a1,'site_manager',$q$select public.sync_expired_compliance_records('a0000000-0000-0000-0000-0000000000a1')$q$,false,'denied'),
    ('site','p2 site manager reads leave of person at other site',u_sm_a1,'site_manager',$q$select 1 from public.leave_requests where id='a0000000-0000-0000-0000-000000000682'$q$,false,'zero'),
    ('site','p2 site manager reads leave of person at own site (control)',u_sm_a1,'site_manager',$q$select 1 from public.leave_requests where id='a0000000-0000-0000-0000-000000000681'$q$,false,'rows>0'),
    ('site','p2 supervisor reads other-site asset',u_sup_a1,'supervisor',$q$select 1 from public.assets where id='a0000000-0000-0000-0000-000000000602'$q$,false,'zero'),
    ('region','p2 regional manager reads asset in other region',u_rm_a,'regional_manager',$q$select 1 from public.assets where id='a0000000-0000-0000-0000-000000000602'$q$,false,'zero'),
    ('region','p2 regional manager reads own region asset (control)',u_rm_a,'regional_manager',$q$select 1 from public.assets where id='a0000000-0000-0000-0000-000000000601'$q$,false,'rows>0'),
    ('region','p2 regional manager reads other-region contract',u_rm_a,'regional_manager',$q$select 1 from public.contracts where id='a0000000-0000-0000-0000-000000000642'$q$,false,'zero'),
    ('region','p2 regional manager reads other-region leave',u_rm_a,'regional_manager',$q$select 1 from public.leave_requests where id='a0000000-0000-0000-0000-000000000682'$q$,false,'zero'),
    ('region','p2 regional manager approves other-region leave (RPC)',u_rm_a,'regional_manager',$q$select public.approve_leave_request('a0000000-0000-0000-0000-000000000682')$q$,false,'denied'),
    ('region','p2 regional manager reads own-region leave (control)',u_rm_a,'regional_manager',$q$select 1 from public.leave_requests where id='a0000000-0000-0000-0000-000000000681'$q$,false,'rows>0'),
    ('client','p2 client user reads assets',u_cli_a,'client_user',$q$select 1 from public.assets$q$,false,'zero'),
    ('client','p2 client user reads procurement',u_cli_a,'client_user',$q$select 1 from public.procurement_requests$q$,false,'zero'),
    ('client','p2 client user reads own client contract (control)',u_cli_a,'client_user',$q$select 1 from public.contracts where id='a0000000-0000-0000-0000-000000000641'$q$,false,'rows>0'),
    ('client','p2 client user reads other client contract',u_cli_a,'client_user',$q$select 1 from public.contracts where id='a0000000-0000-0000-0000-000000000642'$q$,false,'zero'),
    ('client','p2 client user reads own client contacts (control)',u_cli_a,'client_user',$q$select 1 from public.client_contacts where name='Contact 1'$q$,false,'rows>0'),
    ('client','p2 client user reads other client contacts',u_cli_a,'client_user',$q$select 1 from public.client_contacts where name='Contact 2'$q$,false,'zero'),
    ('client','p2 client user reads own client SLA (control)',u_cli_a,'client_user',$q$select 1 from public.sla_definitions where id='a0000000-0000-0000-0000-000000000651'$q$,false,'rows>0'),
    ('client','p2 client user reads leave',u_cli_a,'client_user',$q$select 1 from public.leave_requests$q$,false,'zero'),
    ('privacy','p2 employee reads assets',u_emp_a1,'employee',$q$select 1 from public.assets$q$,false,'zero'),
    ('privacy','p2 employee reads contracts',u_emp_a1,'employee',$q$select 1 from public.contracts$q$,false,'zero'),
    ('privacy','p2 employee reads other teams',u_emp_a1,'employee',$q$select 1 from public.teams where id='a0000000-0000-0000-0000-000000000662'$q$,false,'zero'),
    ('privacy','p2 employee reads own team (control)',u_emp_a1,'employee',$q$select 1 from public.teams where id='a0000000-0000-0000-0000-000000000661'$q$,false,'rows>0'),
    ('privacy','p2 employee reads colleague leave',u_emp_a1,'employee',$q$select 1 from public.leave_requests where id='a0000000-0000-0000-0000-000000000682'$q$,false,'zero'),
    ('privacy','p2 employee reads own leave (control)',u_emp_a1,'employee',$q$select 1 from public.leave_requests where id='a0000000-0000-0000-0000-000000000681'$q$,false,'rows>0'),
    ('privacy','p2 employee approves own leave (RPC)',u_emp_a1,'employee',$q$select public.approve_leave_request('a0000000-0000-0000-0000-000000000681')$q$,false,'denied'),
    ('tenant','p2 B admin reads tenant A assets',u_adm_b,'organization_administrator',$q$select 1 from public.assets where tenant_id='a0000000-0000-0000-0000-0000000000a1'$q$,false,'zero'),
    ('tenant','p2 B admin reads tenant A contracts',u_adm_b,'organization_administrator',$q$select 1 from public.contracts where tenant_id='a0000000-0000-0000-0000-0000000000a1'$q$,false,'zero'),
    ('tenant','p2 B admin reads tenant A leave',u_adm_b,'organization_administrator',$q$select 1 from public.leave_requests where tenant_id='a0000000-0000-0000-0000-0000000000a1'$q$,false,'zero'),
    ('tenant','p2 B admin reads site of tenant A asset via helper',u_adm_b,'organization_administrator',$q$select 1 where public.asset_site('a0000000-0000-0000-0000-000000000601') is not null$q$,false,'zero'),
    ('tenant','p2 B admin approves tenant A leave (RPC)',u_adm_b,'organization_administrator',$q$select public.approve_leave_request('a0000000-0000-0000-0000-000000000681')$q$,false,'denied'),
    ('site','p2 org admin reads all assets (control)',u_adm_a,'organization_administrator',$q$select 1 from public.assets where id='a0000000-0000-0000-0000-000000000602'$q$,false,'rows>0'),
    ('site','p2 org admin reads all contracts (control)',u_adm_a,'organization_administrator',$q$select 1 from public.contracts where id='a0000000-0000-0000-0000-000000000642'$q$,false,'rows>0'),
    ('site','p2 org admin reads all leave (control)',u_adm_a,'organization_administrator',$q$select 1 from public.leave_requests where id='a0000000-0000-0000-0000-000000000682'$q$,false,'rows>0'),
    ('site','p2 org admin reads client contacts (control)',u_adm_a,'organization_administrator',$q$select 1 from public.client_contacts$q$,false,'rows>0')
  ) v(cat, name, actor, role, q, dml, expect)
  loop
    -- Each check runs against the original fixtures: probes that succeed in
    -- changing data are undone by a savepoint-style subtransaction.
    begin
      res := pg_temp.probe(u.actor, u.role, u.q, u.dml);
      ok := case u.expect
              when 'zero'   then res = 'rows=0'
              when 'denied' then res like 'error=%'
              when 'rows>0' then res ~ '^rows=[1-9]'
            end;
      if ok then pass_n := pass_n + 1; else fail_n := fail_n + 1; end if;
      report := report || format(E'%s  [%s] %s  -> %s (expected %s)\n',
                  case when ok then 'PASS' else 'FAIL' end, u.cat, u.name, res, u.expect);
      -- Undo any change the probe made so later checks see pristine fixtures.
      if u.dml or u.q like '%reassign_task%' or u.q like '%escalate_overdue%' then
        update public.tasks set priority='normal', title = case when id = t_a1 then 'Task at A1' else title end where tenant_id in (ta, tb);
        update public.tasks set assignee_id = e_emp_a2 where id = t_a2;
        update public.tasks set assignee_id = e_emp_a1 where id = t_a1;
        delete from public.tasks where title = 'x';
      end if;
    end;
  end loop;

  raise exception E'SCOPE_TEST_REPORT\n%\nSUMMARY: % passed, % failed\n', report, pass_n, fail_n;
end
$scope_test$;
