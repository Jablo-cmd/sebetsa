-- Platform owner data boundary.
--
-- The platform owner (platform_administrator) runs the SaaS business: how many
-- organizations have subscribed, and what they pay. They must NOT see the
-- operational data an organization keeps inside its own tenant (clients,
-- sites, employees, incidents, ...). That data belongs to the subscriber.
--
-- 1. subscriptions: one row per subscribing organization (plan + price).
-- 2. platform_overview(): aggregate-only figures for the platform owner.
-- 3. RESTRICTIVE policies on every tenant-scoped table that shut platform
--    admins out, on top of whatever permissive policies already exist.

-- ---------------------------------------------------------------------------
-- 1. Subscriptions (finance)
-- ---------------------------------------------------------------------------
create type public.subscription_status as enum ('trialing', 'active', 'past_due', 'cancelled');

create table public.subscriptions (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null unique references public.organizations (id) on delete cascade,
  plan_name       text not null check (char_length(plan_name) > 0),
  status          public.subscription_status not null default 'trialing',
  monthly_amount  numeric(12, 2) not null default 0 check (monthly_amount >= 0),
  currency        text not null default 'ZAR',
  started_at      date not null default current_date,
  renews_at       date,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

comment on table public.subscriptions is
  'Billing record per subscribing organization. Platform-owner data only: invisible to tenant users.';

alter table public.subscriptions enable row level security;
alter table public.subscriptions force row level security;

create policy subscriptions_platform_admin_all
  on public.subscriptions
  for all
  to authenticated
  using ((select public.is_platform_admin()))
  with check ((select public.is_platform_admin()));

-- ---------------------------------------------------------------------------
-- 2. Aggregate platform overview (counts and money only, no tenant records)
-- ---------------------------------------------------------------------------
create or replace function public.platform_overview()
returns table (
  total_subscribers  integer,
  active_subscribers integer,
  pending_subscribers integer,
  inactive_subscribers integer,
  suspended_subscribers integer,
  trialing_count     integer,
  paying_count       integer,
  past_due_count     integer,
  revenue            jsonb
)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.is_platform_admin() then
    raise exception 'platform_overview is restricted to platform administrators'
      using errcode = '42501';
  end if;

  return query
  select
    (select count(*)::int from public.organizations),
    (select count(*)::int from public.organizations where status = 'active'),
    (select count(*)::int from public.organizations where status = 'pending'),
    (select count(*)::int from public.organizations where status = 'inactive'),
    (select count(*)::int from public.organizations where status = 'suspended'),
    (select count(*)::int from public.subscriptions where status = 'trialing'),
    (select count(*)::int from public.subscriptions where status = 'active'),
    (select count(*)::int from public.subscriptions where status = 'past_due'),
    coalesce(
      (select jsonb_agg(jsonb_build_object(
                'currency', t.currency,
                'monthly_recurring', t.mrr,
                'past_due', t.past_due))
         from (
           select currency,
                  coalesce(sum(monthly_amount) filter (where status = 'active'), 0) as mrr,
                  coalesce(sum(monthly_amount) filter (where status = 'past_due'), 0) as past_due
             from public.subscriptions
            group by currency
         ) t),
      '[]'::jsonb);
end;
$$;

revoke all on function public.platform_overview() from public, anon;
grant execute on function public.platform_overview() to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Shut platform admins out of every tenant-scoped table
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
    execute format('drop policy if exists platform_admin_blocked on public.%I', t.table_name);
    execute format(
      'create policy platform_admin_blocked on public.%I as restrictive for all to authenticated '
      'using (not (select public.is_platform_admin())) '
      'with check (not (select public.is_platform_admin()))',
      t.table_name);
  end loop;
end $$;

-- Staff profiles are tenant data too; a platform admin only keeps their own row.
drop policy if exists platform_admin_blocked on public.profiles;
create policy platform_admin_blocked
  on public.profiles
  as restrictive
  for all
  to authenticated
  using (not (select public.is_platform_admin()) or id = (select auth.uid()))
  with check (not (select public.is_platform_admin()) or id = (select auth.uid()));
