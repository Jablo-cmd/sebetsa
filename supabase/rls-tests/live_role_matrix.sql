-- Sebetsa role-matrix and privilege-escalation test.
--
-- Companion to live_scope_isolation.sql. That file proves site/region/client
-- scoping; this one covers what it does not: the platform-owner data
-- boundary, the HR and operations-manager roles, privilege escalation through
-- the user-management RPCs and direct profile edits, DELETE paths, and the
-- append-only audit log.
--
-- Same safety model: ONE statement that always ends by raising, so every
-- fixture and probe is rolled back. Real RLS: each probe runs as role
-- `authenticated` with a JWT claim, exactly as PostgREST does. No mocking.
--
--   psql "$DATABASE_URL" -f supabase/rls-tests/live_role_matrix.sql
--
-- Expectations
--   zero    the statement affects/returns no rows
--   denied  the statement raises an error
--   blocked zero rows OR an error (either way nothing happened)
--   rows>0  at least one row (the role is meant to have this access)

do $role_matrix$
declare
  ta constant uuid := 'c0000000-0000-0000-0000-0000000000a1';
  tb constant uuid := 'd0000000-0000-0000-0000-0000000000b1';
  u_adm  constant uuid := 'c0000000-0000-0000-0000-000000000101';
  u_ops  constant uuid := 'c0000000-0000-0000-0000-000000000102';
  u_hr   constant uuid := 'c0000000-0000-0000-0000-000000000103';
  u_sm   constant uuid := 'c0000000-0000-0000-0000-000000000104';
  u_emp  constant uuid := 'c0000000-0000-0000-0000-000000000105';
  u_emp2 constant uuid := 'c0000000-0000-0000-0000-000000000106';
  u_plat constant uuid := 'c0000000-0000-0000-0000-000000000107';
  u_adm_b constant uuid := 'd0000000-0000-0000-0000-000000000101';
  s1 constant uuid := 'c0000000-0000-0000-0000-000000000301';
  sb constant uuid := 'd0000000-0000-0000-0000-000000000301';
  cl1 constant uuid := 'c0000000-0000-0000-0000-000000000211';
  clb constant uuid := 'd0000000-0000-0000-0000-000000000211';
  e_sm  constant uuid := 'c0000000-0000-0000-0000-000000000401';
  e_emp constant uuid := 'c0000000-0000-0000-0000-000000000402';
  e_emp2 constant uuid := 'c0000000-0000-0000-0000-000000000403';
  e_hr  constant uuid := 'c0000000-0000-0000-0000-000000000404';
  e_b   constant uuid := 'd0000000-0000-0000-0000-000000000401';
  t_a constant uuid := 'c0000000-0000-0000-0000-000000000501';
  t_b constant uuid := 'd0000000-0000-0000-0000-000000000501';
  report text := '';
  pass_n int := 0;
  fail_n int := 0;
  res text;
  ok boolean;
  u record;
begin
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

  ---------------------------------------------------------------- fixtures (owner; bypasses RLS)
  insert into public.organizations (id, name, status) values (ta, 'RoleMatrix A', 'active'), (tb, 'RoleMatrix B', 'active');

  for u in select * from (values
      (u_adm,  'organization_administrator', ta,   'adm'),
      (u_ops,  'operations_manager',         ta,   'ops'),
      (u_hr,   'hr_user',                    ta,   'hr'),
      (u_sm,   'site_manager',               ta,   'sm'),
      (u_emp,  'employee',                   ta,   'emp'),
      (u_emp2, 'employee',                   ta,   'emp2'),
      (u_plat, 'platform_administrator',     null::uuid, 'plat'),
      (u_adm_b,'organization_administrator', tb,   'adm-b')) v(id, role, tenant, tag)
  loop
    insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                            raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values ('00000000-0000-0000-0000-000000000000', u.id, 'authenticated', 'authenticated',
            'rm-' || u.tag || '@role-matrix.invalid', 'x', now(),
            jsonb_build_object('role', u.role), '{}', now(), now());
    insert into public.profiles (id, tenant_id, first_name, last_name, email, role, status)
    values (u.id, u.tenant, 'Role', u.tag, 'rm-' || u.tag || '@role-matrix.invalid', u.role::public.user_role, 'active');
  end loop;

  insert into public.clients (id, tenant_id, name) values (cl1, ta, 'Client 1'), (clb, tb, 'Client B');
  insert into public.sites (id, tenant_id, client_id, name) values (s1, ta, cl1, 'Site 1'), (sb, tb, clb, 'Site B');
  insert into public.employees (id, tenant_id, profile_id, employee_number, first_name, last_name, employment_start_date, home_site_id) values
    (e_sm,   ta, u_sm,   'RM1', 'Site',  'Manager', current_date, s1),
    (e_emp,  ta, u_emp,  'RM2', 'Emp',   'One',     current_date, s1),
    (e_emp2, ta, u_emp2, 'RM3', 'Emp',   'Two',     current_date, s1),
    (e_hr,   ta, u_hr,   'RM4', 'Hr',    'User',    current_date, s1),
    (e_b,    tb, u_adm_b,'RB1', 'Emp',   'TenantB', current_date, sb);
  insert into public.site_assignments (tenant_id, site_id, employee_id) values (ta, s1, e_sm), (ta, s1, e_emp), (ta, s1, e_emp2);
  insert into public.tasks (id, tenant_id, site_id, assignee_id, title) values
    (t_a, ta, s1, e_emp, 'Task A'), (t_b, tb, sb, e_b, 'Task B');
  insert into public.incidents (tenant_id, reference_number, site_id, category, severity, occurred_at, description, reported_by)
    values (ta, 'RM-INC-1', s1, 'near_miss', 'low', now(), 'Incident', u_adm);
  perform public.write_audit_log(ta, u_adm, 'role_matrix_test', 'organizations', ta, null, null);

  ---------------------------------------------------------------- checks
  for u in select * from (values
    -- ===== platform owner data boundary: sees subscribers, never operational data =====
    ('boundary','platform admin reads tenant tasks',     u_plat,'platform_administrator',$q$select 1 from public.tasks$q$,false,'zero'),
    ('boundary','platform admin reads tenant employees', u_plat,'platform_administrator',$q$select 1 from public.employees$q$,false,'zero'),
    ('boundary','platform admin reads tenant incidents', u_plat,'platform_administrator',$q$select 1 from public.incidents$q$,false,'zero'),
    ('boundary','platform admin reads tenant shifts',    u_plat,'platform_administrator',$q$select 1 from public.shifts$q$,false,'zero'),
    ('boundary','platform admin reads attendance',       u_plat,'platform_administrator',$q$select 1 from public.attendance_records$q$,false,'zero'),
    ('boundary','platform admin reads clients',          u_plat,'platform_administrator',$q$select 1 from public.clients$q$,false,'zero'),
    ('boundary','platform admin writes a task',          u_plat,'platform_administrator',$q$insert into public.tasks (tenant_id, site_id, title) values ('c0000000-0000-0000-0000-0000000000a1','c0000000-0000-0000-0000-000000000301','x')$q$,true,'denied'),
    ('boundary','platform admin reads organizations',    u_plat,'platform_administrator',$q$select 1 from public.organizations$q$,false,'rows>0'),

    -- ===== operations manager: org-wide inside own tenant only =====
    ('ops','ops manager reads own-tenant tasks',    u_ops,'operations_manager',$q$select 1 from public.tasks where id='c0000000-0000-0000-0000-000000000501'$q$,false,'rows>0'),
    ('ops','ops manager updates own-tenant task',   u_ops,'operations_manager',$q$update public.tasks set title='ops edit' where id='c0000000-0000-0000-0000-000000000501'$q$,true,'rows>0'),
    ('ops','ops manager reads other-tenant tasks',  u_ops,'operations_manager',$q$select 1 from public.tasks where id='d0000000-0000-0000-0000-000000000501'$q$,false,'zero'),
    ('ops','ops manager deletes other-tenant task', u_ops,'operations_manager',$q$delete from public.tasks where id='d0000000-0000-0000-0000-000000000501'$q$,true,'blocked'),

    -- ===== HR: people data tenant-wide, not other tenants, not operations writes =====
    ('hr','hr reads own-tenant employees',   u_hr,'hr_user',$q$select 1 from public.employees where tenant_id='c0000000-0000-0000-0000-0000000000a1'$q$,false,'rows>0'),
    ('hr','hr reads other-tenant employees', u_hr,'hr_user',$q$select 1 from public.employees where tenant_id='d0000000-0000-0000-0000-0000000000b1'$q$,false,'zero'),
    ('hr','hr updates a task',               u_hr,'hr_user',$q$update public.tasks set title='hr edit' where id='c0000000-0000-0000-0000-000000000501'$q$,true,'blocked'),
    ('hr','hr deletes a site',               u_hr,'hr_user',$q$delete from public.sites where id='c0000000-0000-0000-0000-000000000301'$q$,true,'blocked'),

    -- ===== privilege escalation through the user-management RPCs =====
    ('escalation','employee promotes self to org admin',   u_emp,'employee',$q$select public.admin_update_user_role('c0000000-0000-0000-0000-000000000105','organization_administrator')$q$,false,'denied'),
    ('escalation','site manager promotes an employee',     u_sm,'site_manager',$q$select public.admin_update_user_role('c0000000-0000-0000-0000-000000000105','site_manager')$q$,false,'denied'),
    ('escalation','hr user promotes an employee to admin', u_hr,'hr_user',$q$select public.admin_update_user_role('c0000000-0000-0000-0000-000000000105','organization_administrator')$q$,false,'denied'),
    ('escalation','ops manager promotes an employee',      u_ops,'operations_manager',$q$select public.admin_update_user_role('c0000000-0000-0000-0000-000000000105','organization_administrator')$q$,false,'denied'),
    ('escalation','org admin grants platform_administrator',u_adm,'organization_administrator',$q$select public.admin_update_user_role('c0000000-0000-0000-0000-000000000105','platform_administrator')$q$,false,'denied'),
    ('escalation','org admin of B changes a tenant A role',u_adm_b,'organization_administrator',$q$select public.admin_update_user_role('c0000000-0000-0000-0000-000000000105','site_manager')$q$,false,'denied'),
    ('escalation','employee creates a user',               u_emp,'employee',$q$select * from public.admin_create_user('x@role-matrix.invalid','X','Y',null,'employee')$q$,false,'denied'),
    ('escalation','site manager creates a user',           u_sm,'site_manager',$q$select * from public.admin_create_user('x@role-matrix.invalid','X','Y',null,'employee')$q$,false,'denied'),
    ('escalation','org admin creates a platform admin',    u_adm,'organization_administrator',$q$select * from public.admin_create_user('x@role-matrix.invalid','X','Y',null,'platform_administrator')$q$,false,'denied'),
    ('escalation','employee edits own profile tenant',     u_emp,'employee',$q$update public.profiles set tenant_id='d0000000-0000-0000-0000-0000000000b1' where id='c0000000-0000-0000-0000-000000000105'$q$,true,'blocked'),
    ('escalation','employee edits own profile role column',u_emp,'employee',$q$update public.profiles set role='organization_administrator' where id='c0000000-0000-0000-0000-000000000105'$q$,true,'blocked'),
    ('escalation','employee edits another profile',        u_emp,'employee',$q$update public.profiles set first_name='pwned' where id='c0000000-0000-0000-0000-000000000106'$q$,true,'blocked'),
    ('escalation','employee writes auth.users',            u_emp,'employee',$q$update auth.users set raw_app_meta_data = '{"role":"organization_administrator"}' where id='c0000000-0000-0000-0000-000000000105'$q$,true,'blocked'),

    -- ===== employee: no destructive or administrative reach =====
    ('employee','employee deletes a task',        u_emp,'employee',$q$delete from public.tasks where id='c0000000-0000-0000-0000-000000000501'$q$,true,'blocked'),
    ('employee','employee deletes an employee',   u_emp,'employee',$q$delete from public.employees where id='c0000000-0000-0000-0000-000000000403'$q$,true,'blocked'),
    ('employee','employee deletes a site',        u_emp,'employee',$q$delete from public.sites where id='c0000000-0000-0000-0000-000000000301'$q$,true,'blocked'),
    ('employee','employee renames the organisation',u_emp,'employee',$q$update public.organizations set name='pwned' where id='c0000000-0000-0000-0000-0000000000a1'$q$,true,'blocked'),
    ('employee','employee reads the audit log',   u_emp,'employee',$q$select 1 from public.audit_log where tenant_id='c0000000-0000-0000-0000-0000000000a1'$q$,false,'zero'),
    ('employee','employee writes the audit log',  u_emp,'employee',$q$insert into public.audit_log (tenant_id, actor_profile_id, action, entity_table) values ('c0000000-0000-0000-0000-0000000000a1','c0000000-0000-0000-0000-000000000105','x','x')$q$,true,'blocked'),

    -- ===== destructive paths for scoped and org roles =====
    ('delete','site manager deletes a site',   u_sm,'site_manager',$q$delete from public.sites where id='c0000000-0000-0000-0000-000000000301'$q$,true,'blocked'),
    ('delete','site manager deletes a client', u_sm,'site_manager',$q$delete from public.clients where id='c0000000-0000-0000-0000-000000000211'$q$,true,'blocked'),
    ('delete','org admin of B deletes tenant A site', u_adm_b,'organization_administrator',$q$delete from public.sites where id='c0000000-0000-0000-0000-000000000301'$q$,true,'blocked'),
    ('delete','org admin of B deletes tenant A client',u_adm_b,'organization_administrator',$q$delete from public.clients where id='c0000000-0000-0000-0000-000000000211'$q$,true,'blocked'),

    -- ===== audit log is append-only, even for the organisation administrator =====
    ('audit','org admin edits an audit row',   u_adm,'organization_administrator',$q$update public.audit_log set action='tampered' where tenant_id='c0000000-0000-0000-0000-0000000000a1'$q$,true,'blocked'),
    ('audit','org admin deletes audit rows',   u_adm,'organization_administrator',$q$delete from public.audit_log where tenant_id='c0000000-0000-0000-0000-0000000000a1'$q$,true,'blocked'),
    ('audit','org admin reads own audit rows', u_adm,'organization_administrator',$q$select 1 from public.audit_log where tenant_id='c0000000-0000-0000-0000-0000000000a1'$q$,false,'rows>0'),
    ('audit','org admin of B reads tenant A audit rows', u_adm_b,'organization_administrator',$q$select 1 from public.audit_log where tenant_id='c0000000-0000-0000-0000-0000000000a1'$q$,false,'zero'),

    -- ===== anonymous callers have nothing =====
    ('anon','anon reads tasks', null::uuid,'anon',$q$select 1 from public.tasks$q$,false,'blocked')
  ) as v(cat, name, actor, role, q, dml, expect)
  loop
    begin
      if u.role = 'anon' then
        perform set_config('request.jwt.claims', '{"role":"anon"}', true);
        set local role anon;
        begin
          execute 'select count(*) from (' || u.q || ') q' into res;
          res := 'rows=' || res;
        exception when others then
          res := 'error=' || sqlstate;
        end;
        reset role;
      else
        res := pg_temp.probe(u.actor, u.role, u.q, u.dml);
      end if;
      ok := case u.expect
              when 'zero'    then res = 'rows=0'
              when 'denied'  then res like 'error=%'
              when 'blocked' then res = 'rows=0' or res like 'error=%'
              when 'rows>0'  then res ~ '^rows=[1-9]'
            end;
      if ok then pass_n := pass_n + 1; else fail_n := fail_n + 1; end if;
      report := report || format(E'%s  [%s] %s  -> %s (expected %s)\n',
                  case when ok then 'PASS' else 'FAIL' end, u.cat, u.name, res, u.expect);
    end;
  end loop;

  raise exception E'SCOPE_TEST_REPORT\n%\nSUMMARY: % passed, % failed\n', report, pass_n, fail_n;
end
$role_matrix$;
