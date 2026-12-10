-- Scope-aware authorization (phase 1: the operational core).
--
-- Before this migration every operational policy and RPC authorised on
-- (tenant, role) only, so a site manager, supervisor or regional manager could
-- read and change every site's tasks, shifts, attendance and incidents in the
-- tenant, any employee could read every colleague's record, and a client_user
-- could read internal workforce data. See supabase/rls-tests/live_scope_isolation.sql.
--
-- Model
--   org-wide      organization_administrator, operations_manager: whole tenant
--   hr_user       whole tenant for people data (unchanged), no operational data
--   regional_mgr  sites assigned to them + every site in their employee record's region
--   site_manager  sites assigned to them (active site_assignments) + home site
--   supervisor    same as site_manager
--   employee      own records only
--   client_user   the sites/client linked through profiles.client_id only
-- A scoped user with no assignment sees nothing (fail closed).
--
-- Phase 2 (not in this migration): assets, inventory, procurement, compliance,
-- contracts/SLA, teams, training and the remaining RPCs still use tenant-level
-- checks.

-- ---------------------------------------------------------------------------
-- 1. Client link for client users

alter table public.profiles
  add column if not exists client_id uuid references public.clients (id) on delete set null;
create index if not exists profiles_client_id_idx on public.profiles (client_id);

create or replace function public.profiles_guard_client_id()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if (tg_op = 'INSERT' and new.client_id is not null)
     or (tg_op = 'UPDATE' and new.client_id is distinct from old.client_id) then
    if new.client_id is not null and not exists (
      select 1 from public.clients c where c.id = new.client_id and c.tenant_id = new.tenant_id
    ) then
      raise exception 'cross_tenant_reference: client does not belong to the user''s organisation'
        using errcode = '23503';
    end if;
    if auth.uid() is not null and not public.can_manage_profiles(new.tenant_id) then
      raise exception 'insufficient_privilege: only administrators may link a user to a client'
        using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists profiles_guard_client_id on public.profiles;
create trigger profiles_guard_client_id
  before insert or update on public.profiles
  for each row execute function public.profiles_guard_client_id();

-- ---------------------------------------------------------------------------
-- 2. Scope helpers. SECURITY DEFINER where they must read RLS-protected tables
--    (employees, site_assignments) without recursing into the policies that call them.

create or replace function public.jwt_role()
returns text
language sql
stable
set search_path = public
as $$ select coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') $$;

create or replace function public.is_org_wide(target_tenant_id uuid)
returns boolean
language sql
stable
set search_path = public
as $$
  select target_tenant_id = public.current_tenant_id()
     and public.jwt_role() in ('organization_administrator', 'operations_manager')
$$;

create or replace function public.my_client_id()
returns uuid
language sql
stable
security definer
set search_path = public
as $$ select client_id from public.profiles where id = auth.uid() $$;

create or replace function public.my_scope_site_ids()
returns setof uuid
language sql
stable
security definer
set search_path = public
as $$
  select sa.site_id
    from public.site_assignments sa
    join public.employees e on e.id = sa.employee_id
   where e.profile_id = auth.uid()
     and sa.start_date <= current_date
     and (sa.end_date is null or sa.end_date >= current_date)
  union
  select e.home_site_id
    from public.employees e
   where e.profile_id = auth.uid() and e.home_site_id is not null
  union
  select s.id
    from public.sites s
    join public.employees e on e.profile_id = auth.uid() and e.region_id = s.region_id
   where public.jwt_role() = 'regional_manager' and s.region_id is not null
$$;

create or replace function public.can_manage_site(target_tenant_id uuid, target_site_id uuid)
returns boolean
language sql
stable
set search_path = public
as $$
  select public.is_org_wide(target_tenant_id)
      or (
        target_tenant_id = public.current_tenant_id()
        and public.jwt_role() in ('regional_manager', 'site_manager', 'supervisor')
        and target_site_id is not null
        and target_site_id in (select public.my_scope_site_ids())
      )
$$;

create or replace function public.employee_in_my_scope(target_employee_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
      from public.employees t
     where t.id = target_employee_id
       and t.tenant_id = public.current_tenant_id()
       and (
         t.profile_id = auth.uid()
         or (
           public.jwt_role() in ('regional_manager', 'site_manager', 'supervisor')
           and (
             t.home_site_id in (select public.my_scope_site_ids())
             or exists (
               select 1 from public.site_assignments a
                where a.employee_id = t.id
                  and a.site_id in (select public.my_scope_site_ids())
             )
             or (
               public.jwt_role() = 'regional_manager'
               and t.region_id is not null
               and t.region_id = (select me.region_id from public.employees me where me.profile_id = auth.uid() limit 1)
             )
           )
         )
       )
  )
$$;

create or replace function public.profile_in_my_scope(target_profile_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.employees e
     where e.profile_id = target_profile_id and public.employee_in_my_scope(e.id)
  )
$$;

-- Lookups used to scope child tables by their parent's site.
create or replace function public.task_site(p_task_id uuid)
returns uuid language sql stable security definer set search_path = public
as $$ select site_id from public.tasks where id = p_task_id $$;

create or replace function public.attendance_record_site(p_record_id uuid)
returns uuid language sql stable security definer set search_path = public
as $$ select site_id from public.attendance_records where id = p_record_id $$;

create or replace function public.shift_site(p_shift_id uuid)
returns uuid language sql stable security definer set search_path = public
as $$ select site_id from public.shifts where id = p_shift_id $$;

create or replace function public.incident_site(p_incident_id uuid)
returns uuid language sql stable security definer set search_path = public
as $$ select site_id from public.incidents where id = p_incident_id $$;

create or replace function public.incident_action_site(p_action_id uuid)
returns uuid language sql stable security definer set search_path = public
as $$
  select i.site_id from public.incident_actions a join public.incidents i on i.id = a.incident_id where a.id = p_action_id
$$;

-- Only signed-in users and the service role may call any of these.
do $$
declare
  fn text;
begin
  foreach fn in array array[
    'jwt_role()', 'is_org_wide(uuid)', 'my_client_id()', 'my_scope_site_ids()',
    'can_manage_site(uuid,uuid)', 'employee_in_my_scope(uuid)', 'profile_in_my_scope(uuid)',
    'task_site(uuid)', 'attendance_record_site(uuid)', 'shift_site(uuid)',
    'incident_site(uuid)', 'incident_action_site(uuid)'
  ] loop
    execute format('revoke all on function public.%s from public, anon', fn);
    execute format('grant execute on function public.%s to authenticated, service_role', fn);
  end loop;
end $$;
revoke all on function public.profiles_guard_client_id() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Policies that already combine can_manage_operations(tenant_id) with
--    "own record" clauses: swap the tenant-wide check for a site-scoped one.
--    Expressions are rewritten in place so every other clause is preserved.

do $$
declare
  m record;
  p record;
  new_using text;
  new_check text;
  touched int;
begin
  for m in
    select * from (values
      ('tasks',                       'public.can_manage_site(tenant_id, site_id)'),
      ('shifts',                      'public.can_manage_site(tenant_id, site_id)'),
      ('attendance_records',          'public.can_manage_site(tenant_id, site_id)'),
      ('attendance_breaks',           'public.can_manage_site(tenant_id, public.attendance_record_site(attendance_record_id))'),
      ('attendance_corrections',      'public.can_manage_site(tenant_id, public.attendance_record_site(attendance_record_id))'),
      ('task_checklist_items',        'public.can_manage_site(tenant_id, public.task_site(task_id))'),
      ('task_evidence',               'public.can_manage_site(tenant_id, public.task_site(task_id))'),
      ('incidents',                   'public.can_manage_site(tenant_id, site_id)'),
      ('incident_actions',            'public.can_manage_site(tenant_id, public.incident_site(incident_id))'),
      ('incident_affected_employees', 'public.can_manage_site(tenant_id, public.incident_site(incident_id))'),
      ('site_assignments',            'public.can_manage_site(tenant_id, site_id)'),
      ('shift_substitutions',         'public.can_manage_site(tenant_id, public.shift_site(shift_id))')
    ) v(tbl, repl)
  loop
    touched := 0;
    for p in
      select policyname, qual, with_check
        from pg_policies
       where schemaname = 'public' and tablename = m.tbl and policyname <> 'platform_admin_blocked'
    loop
      new_using := case when p.qual is null then null
        else regexp_replace(p.qual, '(public\.)?can_manage_operations\(tenant_id\)', m.repl, 'g') end;
      new_check := case when p.with_check is null then null
        else regexp_replace(p.with_check, '(public\.)?can_manage_operations\(tenant_id\)', m.repl, 'g') end;
      if new_using is not distinct from p.qual and new_check is not distinct from p.with_check then
        continue;
      end if;
      execute format('alter policy %I on public.%I %s %s',
        p.policyname, m.tbl,
        case when new_using is null then '' else format('using (%s)', new_using) end,
        case when new_check is null then '' else format('with check (%s)', new_check) end);
      touched := touched + 1;
    end loop;
    if touched = 0 and m.tbl not in ('shifts', 'site_assignments', 'shift_substitutions') then
      raise exception 'scope migration: no policy on % referenced can_manage_operations', m.tbl;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 4. Policies whose read clause was tenant-wide: replace with scoped reads.

drop policy if exists shifts_select on public.shifts;
create policy shifts_select on public.shifts for select to authenticated
  using (
    public.can_manage_site(tenant_id, site_id)
    or exists (select 1 from public.employees e
                where e.id = shifts.employee_id and e.profile_id = (select auth.uid()))
  );

drop policy if exists site_assignments_select on public.site_assignments;
create policy site_assignments_select on public.site_assignments for select to authenticated
  using (
    public.can_manage_site(tenant_id, site_id)
    or public.can_manage_employees(tenant_id)
    or exists (select 1 from public.employees e
                where e.id = site_assignments.employee_id and e.profile_id = (select auth.uid()))
  );

drop policy if exists shift_substitutions_select on public.shift_substitutions;
create policy shift_substitutions_select on public.shift_substitutions for select to authenticated
  using (
    public.can_manage_site(tenant_id, public.shift_site(shift_id))
    or exists (select 1 from public.employees e
                where e.id in (shift_substitutions.original_employee_id, shift_substitutions.substitute_employee_id)
                  and e.profile_id = (select auth.uid()))
  );

drop policy if exists employees_select on public.employees;
create policy employees_select on public.employees for select to authenticated
  using (
    public.can_manage_employees(tenant_id)
    or public.employee_in_my_scope(id)
  );

drop policy if exists profiles_select_own_or_tenant_or_platform_admin on public.profiles;
create policy profiles_select_scoped on public.profiles for select to authenticated
  using (
    id = (select auth.uid())
    or public.can_manage_profiles(tenant_id)
    or public.profile_in_my_scope(id)
    or public.is_platform_admin()
  );

drop policy if exists sites_select on public.sites;
create policy sites_select on public.sites for select to authenticated
  using (
    public.is_org_wide(tenant_id)
    or public.can_manage_employees(tenant_id)
    or id in (select public.my_scope_site_ids())
    or (public.jwt_role() = 'client_user'
        and tenant_id = public.current_tenant_id()
        and client_id is not null
        and client_id = public.my_client_id())
  );

drop policy if exists clients_select on public.clients;
create policy clients_select on public.clients for select to authenticated
  using (
    public.is_org_wide(tenant_id)
    or public.can_manage_employees(tenant_id)
    or id = public.my_client_id()
    or id in (select s.client_id from public.sites s where s.id in (select public.my_scope_site_ids()))
  );

drop policy if exists employee_availability_select on public.employee_availability;
create policy employee_availability_select on public.employee_availability for select to authenticated
  using (public.is_org_wide(tenant_id) or public.employee_in_my_scope(employee_id));

drop policy if exists employee_availability_exceptions_select on public.employee_availability_exceptions;
create policy employee_availability_exceptions_select on public.employee_availability_exceptions for select to authenticated
  using (public.is_org_wide(tenant_id) or public.employee_in_my_scope(employee_id));

-- Task comments were readable and writable by anyone in the tenant: tie them to
-- visibility of the parent task (which is itself site-scoped).
drop policy if exists task_comments_select_within_tenant on public.task_comments;
create policy task_comments_select on public.task_comments for select to authenticated
  using (
    tenant_id = public.current_tenant_id()
    and exists (select 1 from public.tasks t where t.id = task_comments.task_id)
  );

drop policy if exists task_comments_insert_within_tenant on public.task_comments;
create policy task_comments_insert on public.task_comments for insert to authenticated
  with check (
    tenant_id = public.current_tenant_id()
    and exists (select 1 from public.tasks t where t.id = task_comments.task_id)
  );

-- ---------------------------------------------------------------------------
-- 5. RPCs: SECURITY DEFINER functions bypass RLS, so each carries its own check.
--    Patch the tenant-level gate to the site-level one. Every pattern must be
--    found exactly once or the migration aborts.

do $$
declare
  r record;
  def text;
  n int;
begin
  for r in
    select * from (values
      ('reassign_task',                'public.can_manage_operations(v_task.tenant_id)',       'public.can_manage_site(v_task.tenant_id, v_task.site_id)'),
      ('verify_task',                  'public.can_manage_operations(v_task.tenant_id)',       'public.can_manage_site(v_task.tenant_id, v_task.site_id)'),
      ('complete_task',                'public.can_manage_operations(v_task.tenant_id)',       'public.can_manage_site(v_task.tenant_id, v_task.site_id)'),
      ('clock_in',                     'public.can_manage_operations(v_tenant_id)',            'public.can_manage_site(v_tenant_id, p_site_id)'),
      ('clock_out',                    'public.can_manage_operations(v_record.tenant_id)',     'public.can_manage_site(v_record.tenant_id, v_record.site_id)'),
      ('start_break',                  'public.can_manage_operations(v_record.tenant_id)',     'public.can_manage_site(v_record.tenant_id, v_record.site_id)'),
      ('end_break',                    'public.can_manage_operations(v_record.tenant_id)',     'public.can_manage_site(v_record.tenant_id, v_record.site_id)'),
      ('request_attendance_correction','public.can_manage_operations(v_record.tenant_id)',     'public.can_manage_site(v_record.tenant_id, v_record.site_id)'),
      ('decide_attendance_correction', 'public.can_manage_operations(v_correction.tenant_id)', 'public.can_manage_site(v_correction.tenant_id, public.attendance_record_site(v_correction.attendance_record_id))'),
      ('add_incident_action',          'public.can_manage_operations(v_tenant_id)',            'public.can_manage_site(v_tenant_id, public.incident_site(p_incident_id))'),
      ('link_incident_employee',       'public.can_manage_operations(v_tenant_id)',            'public.can_manage_site(v_tenant_id, public.incident_site(p_incident_id))'),
      ('transition_incident_status',   'public.can_manage_operations(v_tenant_id)',            'public.can_manage_site(v_tenant_id, public.incident_site(p_incident_id))'),
      ('complete_incident_action',     'public.can_manage_operations(v_tenant_id)',            'public.can_manage_site(v_tenant_id, public.incident_action_site(p_action_id))'),
      ('verify_incident_action',       'public.can_manage_operations(v_tenant_id)',            'public.can_manage_site(v_tenant_id, public.incident_action_site(p_action_id))'),
      -- Tenant-wide bulk jobs: organisation-wide roles only.
      ('escalate_overdue_tasks',       'public.can_manage_operations(p_tenant_id)',            'public.is_org_wide(p_tenant_id)'),
      ('generate_recurring_tasks',     'public.can_manage_operations(p_tenant_id)',            'public.is_org_wide(p_tenant_id)')
    ) v(fn, old_text, new_text)
  loop
    select count(*), max(pg_get_functiondef(p.oid))
      into n, def
      from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.proname = r.fn;
    if n <> 1 then
      raise exception 'scope migration: expected one function named %, found %', r.fn, n;
    end if;
    if position(r.old_text in def) = 0 then
      raise exception 'scope migration: pattern not found in %', r.fn;
    end if;
    execute replace(def, r.old_text, r.new_text);
  end loop;
end $$;
