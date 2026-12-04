-- Sebetsa — enforce profile and organisation status in the database.
--
-- Until now a deactivated/terminated profile or a non-active organisation was
-- only turned away by the UI (TenantGate). The database kept honouring the
-- user's JWT (app_metadata.role, valid for as long as the auth user exists
-- and can refresh), so the API stayed fully usable. This migration makes the
-- database the authority:
--
--  1. current_tenant_id() resolves to a never-matching sentinel (the nil UUID)
--     when the caller's profile OR organisation is not 'active'. Every
--     tenant-scoped RLS policy and can_*() helper compares against it, so they
--     all fail closed at once. A sentinel is used rather than NULL on purpose:
--     `target = NULL` yields NULL, and `if not can_x(...)` in PL/pgSQL does
--     NOT raise on NULL — a NULL here would have silently skipped the
--     authorization check in every SECURITY DEFINER RPC.
--  2. is_platform_admin() additionally requires the caller's profile (when one
--     exists) not to be deactivated/suspended.
--  3. Moving a profile out of 'active' bans the auth user and revokes their
--     sessions (so refresh tokens stop working), and reactivation lifts it.
--  4. Two RPCs compared p_tenant_id with `<>`, which evaluates to NULL — and
--     skips the guard — for a caller with no tenant. They now use
--     IS DISTINCT FROM.
--
-- Not changed: a role downgrade still takes effect only when the caller's
-- JWT is refreshed (access tokens live up to jwt_expiry, 1h by default).

-- The nil UUID is the sentinel below, so it must never be a real tenant.
alter table public.organizations
  add constraint organizations_id_not_nil check (id <> '00000000-0000-0000-0000-000000000000'::uuid);

-- Status-agnostic lookups. SECURITY DEFINER to avoid recursive RLS on profiles.
create or replace function public.own_profile_tenant_id()
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select tenant_id from public.profiles where id = auth.uid()
$$;

comment on function public.own_profile_tenant_id() is
  'The caller''s profile tenant regardless of status. Only for letting a user read their own organisation row so the UI can explain why access is blocked; never use it to authorize tenant data.';

create or replace function public.profile_is_blocked()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.profiles where id = auth.uid() and status <> 'active')
$$;

comment on function public.profile_is_blocked() is
  'True when the caller has a profile row whose status is not active. False when there is no profile row (e.g. a bootstrap platform admin).';

create or replace function public.current_tenant_id()
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select case
    when p.tenant_id is null then null
    when p.status <> 'active' or o.status is distinct from 'active'
      then '00000000-0000-0000-0000-000000000000'::uuid
    else p.tenant_id
  end
  from public.profiles p
  left join public.organizations o on o.id = p.tenant_id
  where p.id = auth.uid()
$$;

comment on function public.current_tenant_id() is
  'The caller''s tenant_id from profiles. Returns the nil UUID (matches no tenant) when the caller''s profile or organisation is not active, so every tenant check fails closed — never NULL, which would make `if not can_x()` guards pass. NULL only for a profile with no tenant (platform-level accounts).';

create or replace function public.has_active_tenant()
returns boolean
language sql
stable
as $$
  select public.current_tenant_id() is not null
     and public.current_tenant_id() <> '00000000-0000-0000-0000-000000000000'::uuid
$$;

create or replace function public.is_platform_admin()
returns boolean
language sql
stable
as $$
  select coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'platform_administrator'
     and not public.profile_is_blocked()
$$;

comment on function public.is_platform_admin() is
  'True for platform admins (app_metadata.role) whose profile, if any, is active. Fails closed until the claim is set.';

-- Members of a non-active organisation can still read their own organisation
-- row (the UI shows "organisation inactive"), but nothing else in it.
drop policy organizations_select_within_tenant_or_platform_admin on public.organizations;
create policy organizations_select_within_tenant_or_platform_admin
  on public.organizations
  for select
  to authenticated
  using (
    id = public.own_profile_tenant_id()
    or public.is_platform_admin()
  );

-- An organisation administrator needs a live tenant to assign roles in.
create or replace function public.can_assign_role(p_new_role public.user_role, p_target_current_role public.user_role)
returns boolean
language sql
stable
as $$
  select case
    when public.is_platform_admin() then true
    when coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'organization_administrator' then
      p_new_role <> 'platform_administrator' and public.has_active_tenant()
    else false
  end
$$;

-- Ban / unban the auth user when a profile's status changes.
create or replace function public.sync_profile_status_to_auth()
returns trigger
language plpgsql
security definer
set search_path = public, auth
as $$
begin
  if tg_op = 'INSERT' then
    if new.status <> 'active' then
      update auth.users set banned_until = now() + interval '100 years' where id = new.id;
    end if;
  elsif new.status is distinct from old.status then
    if new.status <> 'active' then
      update auth.users set banned_until = now() + interval '100 years' where id = new.id;
      delete from auth.sessions where user_id = new.id;
    else
      update auth.users set banned_until = null where id = new.id;
    end if;
  end if;
  return null;
end;
$$;

comment on function public.sync_profile_status_to_auth() is
  'Bans the auth user (and deletes sessions, cascading to refresh tokens) when a profile becomes inactive/suspended; lifts the ban on reactivation. Reactivation clears banned_until unconditionally, including a ban set outside this application.';

revoke execute on function public.sync_profile_status_to_auth() from public, anon, authenticated;

create trigger profiles_sync_status_to_auth
  after insert or update of status on public.profiles
  for each row
  execute function public.sync_profile_status_to_auth();

revoke execute on function public.own_profile_tenant_id() from public, anon;
revoke execute on function public.profile_is_blocked() from public, anon;
revoke execute on function public.has_active_tenant() from public, anon;
grant execute on function public.own_profile_tenant_id() to authenticated;
grant execute on function public.profile_is_blocked() to authenticated;
grant execute on function public.has_active_tenant() to authenticated;

-- Close the NULL-comparison bypass (see header, point 4).
create or replace function public.report_incident(
  p_tenant_id                uuid,
  p_category                 public.incident_category,
  p_severity                 public.incident_severity,
  p_occurred_at              timestamptz,
  p_description               text,
  p_site_id                  uuid default null,
  p_contract_id              uuid default null
) returns public.incidents
language plpgsql
security definer
set search_path = public
as $$
declare
  v_result public.incidents;
begin
  if p_tenant_id is distinct from public.current_tenant_id() and not public.is_platform_admin() then
    raise exception 'insufficient_privilege: cannot report an incident for another tenant';
  end if;

  insert into public.incidents (
    tenant_id, site_id, contract_id, category, severity, occurred_at, description, reported_by, status
  ) values (
    p_tenant_id, p_site_id, p_contract_id, p_category, p_severity, p_occurred_at, p_description, auth.uid(), 'reported'
  )
  returning * into v_result;

  perform public.write_audit_log(p_tenant_id, auth.uid(), 'incident_reported', 'incidents', v_result.id, null, to_jsonb(v_result));

  if p_severity in ('high', 'critical') then
    perform public.create_notification(
      pr.id, 'incident_reported', 'New ' || p_severity || ' severity incident: ' || v_result.reference_number,
      left(p_description, 200), p_tenant_id, 'incidents', v_result.id, null
    )
    from public.profiles pr
    join auth.users u on u.id = pr.id
    where pr.tenant_id = p_tenant_id
      and coalesce(u.raw_app_meta_data ->> 'role', '') in ('organization_administrator', 'operations_manager');
  end if;

  return v_result;
end;
$$;

create or replace function public.submit_procurement_request(
  p_tenant_id       uuid,
  p_item_description text,
  p_quantity        numeric,
  p_site_id         uuid default null,
  p_estimated_cost  numeric default null
) returns public.procurement_requests
language plpgsql
security definer
set search_path = public
as $$
declare
  v_result public.procurement_requests;
begin
  if p_tenant_id is distinct from public.current_tenant_id() and not public.is_platform_admin() then
    raise exception 'insufficient_privilege: cannot submit a procurement request for another tenant';
  end if;

  insert into public.procurement_requests (tenant_id, requested_by, site_id, item_description, quantity, estimated_cost, status)
  values (p_tenant_id, auth.uid(), p_site_id, p_item_description, p_quantity, p_estimated_cost, 'submitted')
  returning * into v_result;

  perform public.write_audit_log(p_tenant_id, auth.uid(), 'procurement_request_submitted', 'procurement_requests', v_result.id, null, to_jsonb(v_result));

  return v_result;
end;
$$;
