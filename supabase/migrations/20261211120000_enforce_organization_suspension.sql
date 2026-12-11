-- Server-side enforcement of organisation suspension.
--
-- Until now a suspended organisation was only turned away by the front end; its users could
-- still read and write through the API. This migration enforces suspension in Postgres itself.
--
-- Design (mirrors the platform-owner data boundary, 20261207180000 / 20261207190000):
--   1. caller_org_suspended()  true when the caller belongs to an organisation whose status is
--      'suspended' and is not a platform administrator. Evaluated on every call, so suspending
--      or reactivating takes effect immediately, with no token refresh.
--   2. RESTRICTIVE policies on every tenant-scoped table (ANDed with the existing policies, so
--      they can only remove access, never add it).
--   3. A guard at the top of every SECURITY DEFINER plpgsql function that signed-in users can
--      call, because those bypass RLS.
--
-- Deliberately NOT done: current_tenant_id() is unchanged. Returning NULL for suspended users
-- would make 'p_tenant_id <> current_tenant_id()' checks evaluate to NULL and pass, which would
-- open a cross-tenant hole.
--
-- A suspended user can still: sign in, read their own profile row, read their own organisation
-- row (so the app can say why access is blocked), and read their own subscription summary.
-- Nothing is deleted or modified; reactivating restores access instantly. Backward compatible:
-- no organisation is suspended when this is applied, so behaviour changes only when the platform
-- owner suspends one.

create or replace function public.caller_org_suspended()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select not public.is_platform_admin()
     and exists (
       select 1
         from public.profiles p
         join public.organizations o on o.id = p.tenant_id
        where p.id = auth.uid()
          and o.status = 'suspended'
     )
$$;

comment on function public.caller_org_suspended() is
  'True when the caller belongs to a suspended organisation (platform administrators never). Used by restrictive policies and definer-function guards.';

revoke all on function public.caller_org_suspended() from public, anon;
grant execute on function public.caller_org_suspended() to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Restrictive policies on every tenant-scoped table
-- ---------------------------------------------------------------------------
do $$
declare
  t record;
begin
  for t in
    select c.table_name
      from information_schema.columns c
      join information_schema.tables tb
        on tb.table_schema = c.table_schema and tb.table_name = c.table_name
     where c.table_schema = 'public'
       and c.column_name = 'tenant_id'
       and tb.table_type = 'BASE TABLE'
       and c.table_name <> 'profiles'
  loop
    execute format('drop policy if exists org_suspended_blocked on public.%I', t.table_name);
    execute format(
      'create policy org_suspended_blocked on public.%I as restrictive for all to authenticated '
      'using (not (select public.caller_org_suspended())) '
      'with check (not (select public.caller_org_suspended()))',
      t.table_name);
  end loop;
end $$;

-- Profiles: a suspended user keeps read access to their own row only, and cannot write.
drop policy if exists org_suspended_blocked on public.profiles;
create policy org_suspended_blocked
  on public.profiles
  as restrictive
  for all
  to authenticated
  using (id = (select auth.uid()) or not (select public.caller_org_suspended()))
  with check (not (select public.caller_org_suspended()));

-- Files: suspended users cannot read or write storage objects.
drop policy if exists org_suspended_blocked on storage.objects;
create policy org_suspended_blocked
  on storage.objects
  as restrictive
  for all
  to authenticated
  using (not (select public.caller_org_suspended()))
  with check (not (select public.caller_org_suspended()));

-- ---------------------------------------------------------------------------
-- 3. Guard the SECURITY DEFINER functions (they bypass RLS)
-- ---------------------------------------------------------------------------
do $$
declare
  f record;
  def text;
  guarded text;
begin
  for f in
    select p.oid, p.proname
      from pg_proc p
      join pg_language l on l.oid = p.prolang
     where p.pronamespace = 'public'::regnamespace
       and p.prosecdef
       and p.prokind = 'f'
       and l.lanname = 'plpgsql'
       and p.prorettype <> 'trigger'::regtype
       and has_function_privilege('authenticated', p.oid, 'execute')
       -- record_presence is handled below; my_organization_subscription stays readable so a
       -- suspended administrator can still see their own plan and invoices
       and p.proname not in ('record_presence', 'my_organization_subscription')
  loop
    def := pg_get_functiondef(f.oid);
    if def like '%organization is suspended%' then
      continue;
    end if;
    guarded := regexp_replace(
      def,
      E'(\\n\\s*begin\\s*\\n)',
      E'\\1  if public.caller_org_suspended() then\n    raise exception ''organization is suspended'' using errcode = ''42501'';\n  end if;\n',
      'i');
    if guarded = def then
      raise exception 'could not guard function %', f.proname;
    end if;
    execute guarded;
  end loop;
end $$;

-- The presence heartbeat must never fail the app, but a suspended organisation must not look active.
create or replace function public.record_presence()
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  tid uuid;
begin
  if auth.uid() is null or public.is_platform_admin() or public.caller_org_suspended() then
    return;
  end if;
  tid := public.current_tenant_id();
  if tid is null then
    return;
  end if;
  insert into public.organization_presence (organization_id, last_seen_at)
  values (tid, now())
  on conflict (organization_id) do update set last_seen_at = excluded.last_seen_at;
end;
$$;

-- SQL-language definer function that returns tenant rows directly.
create or replace function public.get_leave_affected_shifts(p_leave_request_id uuid)
 returns setof shifts
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select s.*
  from public.shifts s
  join public.leave_requests lr on lr.id = p_leave_request_id
  where not public.is_platform_admin()
    and not public.caller_org_suspended()
    and s.tenant_id = lr.tenant_id
    and s.employee_id = lr.employee_id
    and s.status <> 'cancelled'
    and tstzrange(s.starts_at, s.ends_at) && tstzrange(lr.start_date::timestamptz, (lr.end_date + 1)::timestamptz)
    and (public.can_view_leave_broad(lr.tenant_id) or exists (
      select 1 from public.employees e where e.id = lr.employee_id and e.profile_id = auth.uid()
    ))
$function$;
