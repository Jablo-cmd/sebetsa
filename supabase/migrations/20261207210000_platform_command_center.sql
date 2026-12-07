-- Platform command center: payments + a single aggregate function that returns
-- only platform-business figures (subscribers, payments, health). No tenant
-- records are read other than the organizations/subscriptions rows themselves.
create table public.subscription_payments (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  period_month    date not null check (extract(day from period_month) = 1),
  amount          numeric(12, 2) not null check (amount > 0),
  currency        text not null default 'ZAR',
  paid_at         date not null default current_date,
  reference       text,
  created_at      timestamptz not null default now(),
  unique (organization_id, period_month)
);

comment on table public.subscription_payments is
  'Subscription payments received by the platform owner, one per organization per month. Platform-owner data only.';

alter table public.subscription_payments enable row level security;
alter table public.subscription_payments force row level security;

create policy subscription_payments_platform_admin_all
  on public.subscription_payments
  for all
  to authenticated
  using ((select public.is_platform_admin()))
  with check ((select public.is_platform_admin()));

create index subscription_payments_period_idx on public.subscription_payments (period_month);

drop function if exists public.platform_overview();

create or replace function public.platform_command_center()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  m date := date_trunc('month', now() at time zone 'Africa/Johannesburg')::date;
  result jsonb;
begin
  if not public.is_platform_admin() then
    raise exception 'platform_command_center is restricted to platform administrators'
      using errcode = '42501';
  end if;

  select jsonb_build_object(
    'month', m,
    'subscribers', jsonb_build_object(
      'total',     (select count(*) from public.organizations),
      'active',    (select count(*) from public.organizations where status = 'active'),
      'pending',   (select count(*) from public.organizations where status = 'pending'),
      'inactive',  (select count(*) from public.organizations where status = 'inactive'),
      'suspended', (select count(*) from public.organizations where status = 'suspended'),
      'new_this_month', (select count(*) from public.organizations
                          where (created_at at time zone 'Africa/Johannesburg')::date >= m),
      'without_subscription', (select count(*) from public.organizations o
                                where not exists (select 1 from public.subscriptions s where s.organization_id = o.id))
    ),
    'billing', jsonb_build_object(
      'trialing',  (select count(*) from public.subscriptions where status = 'trialing'),
      'paying',    (select count(*) from public.subscriptions where status = 'active'),
      'past_due',  (select count(*) from public.subscriptions where status = 'past_due'),
      'cancelled', (select count(*) from public.subscriptions where status = 'cancelled'),
      'billable',  (select count(*) from public.subscriptions where status in ('active', 'past_due')),
      'paid_this_month', (select count(distinct organization_id) from public.subscription_payments where period_month = m),
      'unpaid_this_month', (select count(*) from public.subscriptions s
                             where s.status in ('active', 'past_due')
                               and not exists (select 1 from public.subscription_payments p
                                                where p.organization_id = s.organization_id and p.period_month = m)),
      'revenue', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'currency', t.currency,
                 'expected', t.expected,
                 'collected', t.collected,
                 'outstanding', t.outstanding))
          from (
            select s.currency,
                   coalesce(sum(s.monthly_amount) filter (where s.status in ('active', 'past_due')), 0) as expected,
                   coalesce(sum(p.amount), 0) as collected,
                   coalesce(sum(s.monthly_amount) filter (where s.status in ('active', 'past_due') and p.id is null), 0) as outstanding
              from public.subscriptions s
              left join public.subscription_payments p
                on p.organization_id = s.organization_id and p.period_month = m
             group by s.currency
          ) t), '[]'::jsonb)
    ),
    'attention', coalesce((
      select jsonb_agg(jsonb_build_object('organization_id', x.id, 'name', x.name, 'reason', x.reason) order by x.name)
        from (
          select o.id, o.name, 'Suspended' as reason
            from public.organizations o where o.status = 'suspended'
          union all
          select o.id, o.name, 'Subscription past due'
            from public.subscriptions s join public.organizations o on o.id = s.organization_id
           where s.status = 'past_due'
          union all
          select o.id, o.name, 'Not paid for this month'
            from public.subscriptions s join public.organizations o on o.id = s.organization_id
           where s.status = 'active'
             and not exists (select 1 from public.subscription_payments p
                              where p.organization_id = s.organization_id and p.period_month = m)
          union all
          select o.id, o.name, 'Trial ends ' || to_char(s.renews_at, 'DD Mon')
            from public.subscriptions s join public.organizations o on o.id = s.organization_id
           where s.status = 'trialing' and s.renews_at is not null and s.renews_at <= current_date + 7
          union all
          select o.id, o.name, 'No subscription set up'
            from public.organizations o
           where o.status in ('active', 'pending')
             and not exists (select 1 from public.subscriptions s where s.organization_id = o.id)
        ) x), '[]'::jsonb),
    'trend', (
      select jsonb_agg(jsonb_build_object(
               'month', g.month,
               'new_subscribers', (select count(*) from public.organizations o
                                    where date_trunc('month', o.created_at at time zone 'Africa/Johannesburg')::date = g.month),
               'paid_companies', (select count(distinct p.organization_id) from public.subscription_payments p
                                   where p.period_month = g.month)) order by g.month)
        from (select (m - (n || ' months')::interval)::date as month from generate_series(5, 0, -1) n) g)
  ) into result;

  return result;
end;
$$;

revoke all on function public.platform_command_center() from public, anon;
grant execute on function public.platform_command_center() to authenticated;
