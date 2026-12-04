-- Account/organisation status enforcement.
--
-- A deactivated profile, a terminated employee or a non-active organisation
-- must lose access in the DATABASE, not only in the UI (TenantGate). The JWT
-- keeps carrying app_metadata.role until it expires, so these tests keep the
-- stale "organization_administrator" claim and assert the database refuses
-- anyway — including through SECURITY DEFINER RPCs, where a NULL result from
-- a helper (`if not can_x()` with can_x() = NULL) would silently skip the
-- check.
--
-- One transaction, always rolled back. Run via supabase/rls-tests/run.sh.

begin;

create function pg_temp.act_as(p_user uuid, p_role text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_user::text, 'app_metadata', jsonb_build_object('role', p_role))::text, true);
  perform set_config('role', 'authenticated', true);
end $$;

insert into public.organizations (id, name, status) values
  ('00000000-0000-0000-0000-0000000000f1', 'Org F', 'active'),
  ('00000000-0000-0000-0000-0000000000f2', 'Org G', 'active');

insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data) values
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000f3', 'authenticated', 'authenticated', 'admin-f@example.com', '{"role":"organization_administrator"}'),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000f4', 'authenticated', 'authenticated', 'hr-f@example.com', '{"role":"hr_user"}'),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000f5', 'authenticated', 'authenticated', 'emp-f@example.com', '{"role":"employee"}'),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000f6', 'authenticated', 'authenticated', 'platform-f@example.com', '{"role":"platform_administrator"}'),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000f7', 'authenticated', 'authenticated', 'loose-f@example.com', '{"role":"employee"}'),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000f8', 'authenticated', 'authenticated', 'admin-g@example.com', '{"role":"organization_administrator"}');

insert into public.profiles (id, tenant_id, first_name, last_name, email, role, status) values
  ('00000000-0000-0000-0000-0000000000f3', '00000000-0000-0000-0000-0000000000f1', 'Admin', 'F', 'admin-f@example.com', 'organization_administrator', 'active'),
  ('00000000-0000-0000-0000-0000000000f4', '00000000-0000-0000-0000-0000000000f1', 'HR', 'F', 'hr-f@example.com', 'hr_user', 'active'),
  ('00000000-0000-0000-0000-0000000000f5', '00000000-0000-0000-0000-0000000000f1', 'Emp', 'F', 'emp-f@example.com', 'employee', 'active'),
  ('00000000-0000-0000-0000-0000000000f8', '00000000-0000-0000-0000-0000000000f2', 'Admin', 'G', 'admin-g@example.com', 'organization_administrator', 'active');
-- A tenant-less, non-platform profile (e.g. provisioned with no tenant).
insert into public.profiles (id, tenant_id, first_name, last_name, email, role, status) values
  ('00000000-0000-0000-0000-0000000000f7', null, 'Loose', 'User', 'loose-f@example.com', 'employee', 'active');

insert into public.employees (id, tenant_id, profile_id, employee_number, first_name, last_name, employment_start_date) values
  ('00000000-0000-0000-0000-0000000005f1', '00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000f5', 'F001', 'Emp', 'F', current_date),
  ('00000000-0000-0000-0000-0000000005f2', '00000000-0000-0000-0000-0000000000f1', null, 'F002', 'Other', 'F', current_date);

-- ---------------------------------------------------------------------------
-- Baseline: an active admin works.

select pg_temp.act_as('00000000-0000-0000-0000-0000000000f3', 'organization_administrator');
do $$
declare v_count int;
begin
  select count(*) into v_count from public.employees;
  if v_count <> 2 then raise exception 'FAIL: baseline active admin should see 2 employees, saw %', v_count; end if;
  if not public.can_manage_employees('00000000-0000-0000-0000-0000000000f1') then
    raise exception 'FAIL: baseline active admin should can_manage_employees';
  end if;
  raise notice 'PASS: baseline active organization admin has normal tenant access';
end $$;
reset role;
reset request.jwt.claims;

-- ---------------------------------------------------------------------------
-- Deactivated profile with a still-valid (stale) org-admin JWT.

update public.profiles set status = 'inactive' where id = '00000000-0000-0000-0000-0000000000f3';

select pg_temp.act_as('00000000-0000-0000-0000-0000000000f3', 'organization_administrator');
do $$
declare v_count int; v_result boolean;
begin
  select count(*) into v_count from public.employees;
  if v_count <> 0 then raise exception 'SECURITY_FAILURE: deactivated admin still reads % employee rows', v_count; end if;

  select count(*) into v_count from public.profiles where id <> '00000000-0000-0000-0000-0000000000f3';
  if v_count <> 0 then raise exception 'SECURITY_FAILURE: deactivated admin still reads % other profiles', v_count; end if;

  v_result := public.can_manage_employees('00000000-0000-0000-0000-0000000000f1');
  if v_result is distinct from false then
    raise exception 'SECURITY_FAILURE: can_manage_employees for a deactivated admin returned % (must be false, never NULL)', v_result;
  end if;
  raise notice 'PASS: deactivated admin loses tenant table access and helper checks return false (not NULL)';

  select count(*) into v_count from public.profiles where id = '00000000-0000-0000-0000-0000000000f3';
  if v_count <> 1 then raise exception 'FAIL: deactivated user must still read their own profile (UI needs it to explain)'; end if;
  select count(*) into v_count from public.organizations where id = '00000000-0000-0000-0000-0000000000f1';
  if v_count <> 1 then raise exception 'FAIL: deactivated user must still read their own organization row'; end if;
  raise notice 'PASS: deactivated user can still read their own profile and organization (UI explanation path)';
end $$;

do $$
begin
  begin
    perform public.terminate_employee('00000000-0000-0000-0000-0000000005f2', current_date);
    raise exception 'SECURITY_FAILURE: deactivated admin ran terminate_employee';
  exception when others then
    if sqlerrm like 'SECURITY_FAILURE%' then raise; end if;
    raise notice 'PASS: deactivated admin blocked from terminate_employee (%)', sqlerrm;
  end;

  begin
    perform * from public.admin_create_user('new-f@example.com', 'New', 'User', null, 'employee', null);
    raise exception 'SECURITY_FAILURE: deactivated admin created a user';
  exception when others then
    if sqlerrm like 'SECURITY_FAILURE%' then raise; end if;
    raise notice 'PASS: deactivated admin blocked from admin_create_user (%)', sqlerrm;
  end;

  begin
    perform public.admin_update_user_role('00000000-0000-0000-0000-0000000000f5', 'hr_user');
    raise exception 'SECURITY_FAILURE: deactivated admin changed a role';
  exception when others then
    if sqlerrm like 'SECURITY_FAILURE%' then raise; end if;
    raise notice 'PASS: deactivated admin blocked from admin_update_user_role (%)', sqlerrm;
  end;

  begin
    perform public.report_incident('00000000-0000-0000-0000-0000000000f1', 'near_miss', 'low', now(), 'should fail', null, null);
    raise exception 'SECURITY_FAILURE: deactivated admin reported an incident';
  exception when others then
    if sqlerrm like 'SECURITY_FAILURE%' then raise; end if;
    raise notice 'PASS: deactivated admin blocked from report_incident (%)', sqlerrm;
  end;

  begin
    perform public.submit_procurement_request('00000000-0000-0000-0000-0000000000f2', 'cross-tenant', 1, null, null);
    raise exception 'SECURITY_FAILURE: deactivated admin submitted a procurement request into another tenant';
  exception when others then
    if sqlerrm like 'SECURITY_FAILURE%' then raise; end if;
    raise notice 'PASS: deactivated admin blocked from submit_procurement_request cross-tenant (%)', sqlerrm;
  end;
end $$;
reset role;
reset request.jwt.claims;

-- Tenant-less profile: the guard `p_tenant_id <> current_tenant_id()` used to
-- evaluate to NULL and let a cross-tenant write through.
select pg_temp.act_as('00000000-0000-0000-0000-0000000000f7', 'employee');
do $$
begin
  begin
    perform public.submit_procurement_request('00000000-0000-0000-0000-0000000000f2', 'cross-tenant', 1, null, null);
    raise exception 'SECURITY_FAILURE: tenant-less profile submitted a procurement request into a tenant';
  exception when others then
    if sqlerrm like 'SECURITY_FAILURE%' then raise; end if;
    raise notice 'PASS: tenant-less profile blocked from submit_procurement_request (%)', sqlerrm;
  end;
  begin
    perform public.report_incident('00000000-0000-0000-0000-0000000000f2', 'near_miss', 'low', now(), 'should fail', null, null);
    raise exception 'SECURITY_FAILURE: tenant-less profile reported an incident into a tenant';
  exception when others then
    if sqlerrm like 'SECURITY_FAILURE%' then raise; end if;
    raise notice 'PASS: tenant-less profile blocked from report_incident (%)', sqlerrm;
  end;
end $$;
reset role;
reset request.jwt.claims;

-- ---------------------------------------------------------------------------
-- Auth-level enforcement: deactivating bans the auth user and revokes sessions.

insert into auth.sessions (user_id) values ('00000000-0000-0000-0000-0000000000f4'), ('00000000-0000-0000-0000-0000000000f4');

do $$
declare v_banned timestamptz; v_sessions int;
begin
  select banned_until into v_banned from auth.users where id = '00000000-0000-0000-0000-0000000000f3';
  if v_banned is null or v_banned <= now() then
    raise exception 'FAIL: deactivated profile''s auth user is not banned (banned_until=%)', v_banned;
  end if;
  raise notice 'PASS: deactivating a profile bans its auth user';

  update public.profiles set status = 'suspended' where id = '00000000-0000-0000-0000-0000000000f4';
  select count(*) into v_sessions from auth.sessions where user_id = '00000000-0000-0000-0000-0000000000f4';
  select banned_until into v_banned from auth.users where id = '00000000-0000-0000-0000-0000000000f4';
  if v_sessions <> 0 then raise exception 'FAIL: % session(s) survive suspension', v_sessions; end if;
  if v_banned is null or v_banned <= now() then raise exception 'FAIL: suspended profile not banned'; end if;
  raise notice 'PASS: suspending a profile revokes all of its sessions';

  update public.profiles set status = 'active' where id = '00000000-0000-0000-0000-0000000000f4';
  select banned_until into v_banned from auth.users where id = '00000000-0000-0000-0000-0000000000f4';
  if v_banned is not null then raise exception 'FAIL: reactivated profile still banned (banned_until=%)', v_banned; end if;
  raise notice 'PASS: reactivating a profile lifts the ban';
end $$;

-- terminate_employee is the real-world trigger for deactivation.
select pg_temp.act_as('00000000-0000-0000-0000-0000000000f4', 'hr_user');
select public.terminate_employee('00000000-0000-0000-0000-0000000005f1', current_date);
reset role;
reset request.jwt.claims;
do $$
declare v_banned timestamptz; v_status text;
begin
  select status::text into v_status from public.profiles where id = '00000000-0000-0000-0000-0000000000f5';
  select banned_until into v_banned from auth.users where id = '00000000-0000-0000-0000-0000000000f5';
  if v_status <> 'inactive' or v_banned is null then
    raise exception 'FAIL: terminate_employee should deactivate + ban the linked login (status=%, banned_until=%)', v_status, v_banned;
  end if;
  raise notice 'PASS: terminate_employee deactivates and bans the linked login';
end $$;

-- ---------------------------------------------------------------------------
-- Non-active organisation: members lose tenant access but can read their org.

update public.organizations set status = 'suspended' where id = '00000000-0000-0000-0000-0000000000f2';

select pg_temp.act_as('00000000-0000-0000-0000-0000000000f8', 'organization_administrator');
do $$
declare v_count int; v_status text;
begin
  select count(*) into v_count from public.profiles where tenant_id = '00000000-0000-0000-0000-0000000000f2' and id <> '00000000-0000-0000-0000-0000000000f8';
  if public.can_manage_employees('00000000-0000-0000-0000-0000000000f2') is distinct from false then
    raise exception 'SECURITY_FAILURE: admin of a suspended organization still passes can_manage_employees';
  end if;
  select status::text into v_status from public.organizations where id = '00000000-0000-0000-0000-0000000000f2';
  if v_status is distinct from 'suspended' then
    raise exception 'FAIL: member must still read their suspended organization row (UI explanation), got %', v_status;
  end if;
  raise notice 'PASS: suspended organization blocks tenant access but stays readable for the notice';
end $$;
reset role;
reset request.jwt.claims;

-- ---------------------------------------------------------------------------
-- Platform administrators: explicit deactivation disables the claim; a
-- platform admin with no profile row (bootstrap account) keeps working.

select pg_temp.act_as('00000000-0000-0000-0000-0000000000f6', 'platform_administrator');
do $$
begin
  if not public.is_platform_admin() then raise exception 'FAIL: profile-less platform admin must remain a platform admin'; end if;
  raise notice 'PASS: platform admin without a profile row (bootstrap) still works';
end $$;
reset role;
reset request.jwt.claims;

insert into public.profiles (id, tenant_id, first_name, last_name, email, role, status) values
  ('00000000-0000-0000-0000-0000000000f6', null, 'Plat', 'Form', 'platform-f@example.com', 'platform_administrator', 'inactive');
select pg_temp.act_as('00000000-0000-0000-0000-0000000000f6', 'platform_administrator');
do $$
declare v_count int;
begin
  if public.is_platform_admin() then raise exception 'SECURITY_FAILURE: deactivated platform admin still passes is_platform_admin()'; end if;
  select count(*) into v_count from public.employees;
  if v_count <> 0 then raise exception 'SECURITY_FAILURE: deactivated platform admin reads % employees', v_count; end if;
  raise notice 'PASS: deactivated platform admin loses platform-wide access';
end $$;
reset role;
reset request.jwt.claims;

rollback;
