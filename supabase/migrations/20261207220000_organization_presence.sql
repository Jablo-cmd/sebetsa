create table public.organization_presence (
  organization_id uuid primary key references public.organizations (id) on delete cascade,
  last_seen_at    timestamptz not null default now()
);

comment on table public.organization_presence is
  'One row per organization: when anyone in it was last using the app. Platform-owner visibility only; holds no user identities.';

alter table public.organization_presence enable row level security;
alter table public.organization_presence force row level security;

create policy organization_presence_platform_admin_select
  on public.organization_presence
  for select
  to authenticated
  using ((select public.is_platform_admin()));

-- Heartbeat: called by signed-in members of an organization. Records only that
-- the organization is active, never who or what they are doing.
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
  if auth.uid() is null or public.is_platform_admin() then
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

revoke all on function public.record_presence() from public, anon;
grant execute on function public.record_presence() to authenticated;

-- Platform owner: which subscribers are using the app right now.
create or replace function public.platform_presence()
returns table (organization_id uuid, name text, last_seen_at timestamptz, is_online boolean)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.is_platform_admin() then
    raise exception 'platform_presence is restricted to platform administrators'
      using errcode = '42501';
  end if;
  return query
  select o.id,
         o.name,
         p.last_seen_at,
         coalesce(p.last_seen_at > now() - interval '2 minutes', false)
    from public.organizations o
    left join public.organization_presence p on p.organization_id = o.id
   order by 4 desc, o.name;
end;
$$;

revoke all on function public.platform_presence() from public, anon;
grant execute on function public.platform_presence() to authenticated;
