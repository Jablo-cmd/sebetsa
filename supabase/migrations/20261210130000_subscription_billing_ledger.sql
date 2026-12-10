-- Subscription billing ledger.
--
-- Problem fixed: subscription_payments allowed ONE row per organisation per
-- month, written with an upsert. A second payment overwrote the first, and the
-- command centre treated "a row exists" as "fully paid", so a part-payment made
-- the arrears disappear.
--
-- Model (platform-owner data only; same boundary as subscription_payments):
--   subscription_invoices      what is owed for one organisation and month. The
--                              amount due is fixed when the invoice is created.
--   subscription_transactions  append-only history against an invoice:
--                              payment, refund, reversal, waiver, failed.
--                              Never updated or deleted; mistakes are corrected
--                              by a reversal, not an edit.
--   subscription_invoice_balances (view)
--                              net_received = payments - refunds - reversals
--                              balance      = amount_due - waived - net_received
--                              status       = unpaid | partial | paid | overpaid
--
-- subscription_payments is kept so the application release that still writes to
-- it keeps working: a trigger mirrors every write into the ledger. Existing
-- rows are copied into the ledger once. Nothing is deleted.
--
-- No payment gateway is wired in. provider / provider_event_id exist so a future
-- gateway webhook can be recorded idempotently (a repeated event is a no-op).
--
-- Access rules (explicit, see docs/BILLING_RULES.md): recording money never
-- changes access by itself. Suspension and subscription status remain a
-- deliberate platform-owner action.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.subscription_invoices (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  period_month    date not null check (extract(day from period_month) = 1),
  currency        text not null default 'ZAR',
  amount_due      numeric(12, 2) not null check (amount_due >= 0),
  created_at      timestamptz not null default now(),
  created_by      uuid,
  unique (organization_id, period_month)
);

comment on table public.subscription_invoices is
  'Financial records are retained: an organisation with billing history cannot be hard-deleted (on delete restrict). What an organisation owes the platform owner for one month. amount_due is fixed at creation (it is not recalculated when the plan price changes). Platform-owner data only.';

create table public.subscription_transactions (
  id                uuid primary key default gen_random_uuid(),
  invoice_id        uuid not null references public.subscription_invoices (id) on delete restrict,
  kind              text not null check (kind in ('payment', 'refund', 'reversal', 'waiver', 'failed')),
  amount            numeric(12, 2) not null check (amount > 0),
  paid_on           date not null default current_date,
  reference         text,
  note              text,
  reverses_id       uuid references public.subscription_transactions (id) on delete restrict,
  provider          text,
  provider_event_id text,
  legacy_payment_id uuid unique,
  recorded_by       uuid,
  created_at        timestamptz not null default now(),
  check ((kind = 'reversal') = (reverses_id is not null)),
  check ((provider is null) = (provider_event_id is null))
);

comment on table public.subscription_transactions is
  'Append-only money movements against a subscription invoice. payment adds, refund/reversal subtract, waiver reduces what is owed, failed records an attempt with no effect. Rows are never updated or deleted.';

-- A payment can be reversed at most once; a provider event is recorded at most once.
create unique index subscription_transactions_one_reversal_idx
  on public.subscription_transactions (reverses_id) where reverses_id is not null;
create unique index subscription_transactions_provider_event_idx
  on public.subscription_transactions (provider, provider_event_id) where provider_event_id is not null;
create index subscription_transactions_invoice_idx on public.subscription_transactions (invoice_id);
create index subscription_invoices_period_idx on public.subscription_invoices (period_month);

-- Immutability: even the platform owner cannot edit or delete history.
create or replace function public.subscription_ledger_immutable()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  raise exception 'immutable_ledger: % rows cannot be updated or deleted; record a reversal instead', tg_table_name
    using errcode = '42501';
end;
$$;

create trigger subscription_transactions_immutable
  before update or delete on public.subscription_transactions
  for each row execute function public.subscription_ledger_immutable();

create trigger subscription_invoices_immutable
  before update or delete on public.subscription_invoices
  for each row execute function public.subscription_ledger_immutable();

-- ---------------------------------------------------------------------------
-- RLS: platform owner can read; all writes go through the functions below.
-- ---------------------------------------------------------------------------
alter table public.subscription_invoices enable row level security;
alter table public.subscription_invoices force row level security;
alter table public.subscription_transactions enable row level security;
alter table public.subscription_transactions force row level security;

create policy subscription_invoices_platform_admin_select
  on public.subscription_invoices for select to authenticated
  using ((select public.is_platform_admin()));

create policy subscription_transactions_platform_admin_select
  on public.subscription_transactions for select to authenticated
  using ((select public.is_platform_admin()));

revoke insert, update, delete on public.subscription_invoices from authenticated, anon;
revoke insert, update, delete on public.subscription_transactions from authenticated, anon;

-- ---------------------------------------------------------------------------
-- Balances
-- ---------------------------------------------------------------------------
create or replace view public.subscription_invoice_balances
with (security_invoker = on) as
select
  i.id as invoice_id,
  i.organization_id,
  i.period_month,
  i.currency,
  i.amount_due,
  coalesce(sum(t.amount) filter (where t.kind = 'payment'), 0)::numeric(12, 2)  as payments,
  coalesce(sum(t.amount) filter (where t.kind = 'refund'), 0)::numeric(12, 2)   as refunds,
  coalesce(sum(t.amount) filter (where t.kind = 'reversal'), 0)::numeric(12, 2) as reversals,
  coalesce(sum(t.amount) filter (where t.kind = 'waiver'), 0)::numeric(12, 2)   as waived,
  (coalesce(sum(t.amount) filter (where t.kind = 'payment'), 0)
   - coalesce(sum(t.amount) filter (where t.kind in ('refund', 'reversal')), 0))::numeric(12, 2) as net_received,
  (i.amount_due
   - coalesce(sum(t.amount) filter (where t.kind = 'waiver'), 0)
   - (coalesce(sum(t.amount) filter (where t.kind = 'payment'), 0)
      - coalesce(sum(t.amount) filter (where t.kind in ('refund', 'reversal')), 0)))::numeric(12, 2) as balance,
  case
    when i.amount_due
         - coalesce(sum(t.amount) filter (where t.kind = 'waiver'), 0)
         - (coalesce(sum(t.amount) filter (where t.kind = 'payment'), 0)
            - coalesce(sum(t.amount) filter (where t.kind in ('refund', 'reversal')), 0)) < 0 then 'overpaid'
    when i.amount_due
         - coalesce(sum(t.amount) filter (where t.kind = 'waiver'), 0)
         - (coalesce(sum(t.amount) filter (where t.kind = 'payment'), 0)
            - coalesce(sum(t.amount) filter (where t.kind in ('refund', 'reversal')), 0)) = 0 then 'paid'
    when coalesce(sum(t.amount) filter (where t.kind = 'payment'), 0)
         - coalesce(sum(t.amount) filter (where t.kind in ('refund', 'reversal')), 0) > 0 then 'partial'
    else 'unpaid'
  end as status
from public.subscription_invoices i
left join public.subscription_transactions t on t.invoice_id = i.id
group by i.id;

comment on view public.subscription_invoice_balances is
  'net_received = payments - refunds - reversals; balance = amount_due - waived - net_received (negative = overpaid); status derived from those. Failed attempts never count.';

grant select on public.subscription_invoice_balances to authenticated;

-- ---------------------------------------------------------------------------
-- Recording money
-- ---------------------------------------------------------------------------
create or replace function public.platform_record_transaction(
  p_organization_id   uuid,
  p_period_month      date,
  p_kind              text,
  p_amount            numeric,
  p_paid_on           date default null,
  p_reference         text default null,
  p_note              text default null,
  p_reverses_id       uuid default null,
  p_provider          text default null,
  p_provider_event_id text default null
)
returns public.subscription_transactions
language plpgsql
security definer
set search_path = public
as $$
declare
  v_invoice   public.subscription_invoices;
  v_sub       public.subscriptions;
  v_original  public.subscription_transactions;
  v_balance   public.subscription_invoice_balances;
  v_amount    numeric(12, 2) := round(p_amount, 2);
  v_tx        public.subscription_transactions;
begin
  if not public.is_platform_admin() then
    raise exception 'insufficient_privilege: only the platform administrator can record billing transactions'
      using errcode = '42501';
  end if;
  if p_kind not in ('payment', 'refund', 'reversal', 'waiver', 'failed') then
    raise exception 'invalid_state: unknown transaction kind %', p_kind;
  end if;
  if p_period_month is null or extract(day from p_period_month) <> 1 then
    raise exception 'invalid_state: period_month must be the first day of a month';
  end if;
  if p_kind <> 'reversal' and (v_amount is null or v_amount <= 0) then
    raise exception 'invalid_state: amount must be greater than zero';
  end if;
  if (p_provider is null) <> (p_provider_event_id is null) then
    raise exception 'invalid_state: provider and provider_event_id must be given together';
  end if;

  -- Idempotency: a repeated provider event returns the original transaction unchanged.
  if p_provider_event_id is not null then
    select * into v_tx from public.subscription_transactions
     where provider = p_provider and provider_event_id = p_provider_event_id;
    if found then
      return v_tx;
    end if;
  end if;

  if not exists (select 1 from public.organizations where id = p_organization_id) then
    raise exception 'not_found: no organization %', p_organization_id;
  end if;

  -- Find or create the invoice for the period; lock it so concurrent recordings serialise.
  select * into v_invoice from public.subscription_invoices
   where organization_id = p_organization_id and period_month = p_period_month
   for update;
  if not found then
    if p_kind not in ('payment', 'waiver', 'failed') then
      raise exception 'not_found: no invoice for this organization and month';
    end if;
    select * into v_sub from public.subscriptions where organization_id = p_organization_id;
    if not found then
      raise exception 'invalid_state: set up the organization''s subscription before recording payments';
    end if;
    insert into public.subscription_invoices (organization_id, period_month, currency, amount_due, created_by)
    values (p_organization_id, p_period_month, v_sub.currency, v_sub.monthly_amount, auth.uid())
    on conflict (organization_id, period_month) do nothing;
    select * into v_invoice from public.subscription_invoices
     where organization_id = p_organization_id and period_month = p_period_month
     for update;
  end if;

  select * into v_balance from public.subscription_invoice_balances where invoice_id = v_invoice.id;

  if p_kind = 'refund' then
    if v_amount > v_balance.net_received then
      raise exception 'invalid_state: cannot refund more than has been received (%)', v_balance.net_received;
    end if;
  elsif p_kind = 'waiver' then
    if v_amount > greatest(v_balance.balance, 0) then
      raise exception 'invalid_state: cannot waive more than the outstanding balance (%)', greatest(v_balance.balance, 0);
    end if;
  elsif p_kind = 'reversal' then
    select * into v_original from public.subscription_transactions where id = p_reverses_id;
    if not found or v_original.invoice_id <> v_invoice.id or v_original.kind <> 'payment' then
      raise exception 'invalid_state: a reversal must refer to a payment on this invoice';
    end if;
    if exists (select 1 from public.subscription_transactions where reverses_id = p_reverses_id) then
      raise exception 'invalid_state: this payment has already been reversed';
    end if;
    v_amount := v_original.amount;
  end if;

  insert into public.subscription_transactions
    (invoice_id, kind, amount, paid_on, reference, note, reverses_id, provider, provider_event_id, recorded_by)
  values
    (v_invoice.id, p_kind, v_amount, coalesce(p_paid_on, (now() at time zone 'Africa/Johannesburg')::date),
     p_reference, p_note, case when p_kind = 'reversal' then p_reverses_id end,
     p_provider, p_provider_event_id, auth.uid())
  returning * into v_tx;

  perform public.write_audit_log(null, auth.uid(), 'billing_' || p_kind, 'subscription_transactions', v_tx.id, null,
    jsonb_build_object('organization_id', p_organization_id, 'period_month', p_period_month, 'amount', v_tx.amount));

  return v_tx;
end;
$$;

revoke all on function public.platform_record_transaction(uuid, date, text, numeric, date, text, text, uuid, text, text) from public, anon;
grant execute on function public.platform_record_transaction(uuid, date, text, numeric, date, text, text, uuid, text, text) to authenticated;

-- ---------------------------------------------------------------------------
-- Existing data: copy each legacy payment into the ledger once.
-- ---------------------------------------------------------------------------
insert into public.subscription_invoices (organization_id, period_month, currency, amount_due)
select p.organization_id, p.period_month, p.currency,
       coalesce((select s.monthly_amount from public.subscriptions s where s.organization_id = p.organization_id), p.amount)
  from public.subscription_payments p
on conflict (organization_id, period_month) do nothing;

insert into public.subscription_transactions (invoice_id, kind, amount, paid_on, reference, note, legacy_payment_id)
select i.id, 'payment', p.amount, p.paid_at, p.reference, 'Migrated from subscription_payments', p.id
  from public.subscription_payments p
  join public.subscription_invoices i on i.organization_id = p.organization_id and i.period_month = p.period_month
 where not exists (select 1 from public.subscription_transactions t where t.legacy_payment_id = p.id);

-- ---------------------------------------------------------------------------
-- Compatibility: writes to the legacy table are mirrored into the ledger so a
-- not-yet-updated application still produces correct balances. A legacy
-- "overwrite" becomes a delta transaction; history is preserved, never erased.
-- ---------------------------------------------------------------------------
create or replace function public.subscription_payments_mirror_to_ledger()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_invoice_id uuid;
  v_net        numeric(12, 2);
  v_delta      numeric(12, 2);
begin
  insert into public.subscription_invoices (organization_id, period_month, currency, amount_due)
  values (new.organization_id, new.period_month, new.currency,
          coalesce((select s.monthly_amount from public.subscriptions s where s.organization_id = new.organization_id), new.amount))
  on conflict (organization_id, period_month) do nothing;
  select id into v_invoice_id from public.subscription_invoices
   where organization_id = new.organization_id and period_month = new.period_month;

  if tg_op = 'INSERT' then
    insert into public.subscription_transactions (invoice_id, kind, amount, paid_on, reference, note, legacy_payment_id, recorded_by)
    values (v_invoice_id, 'payment', new.amount, new.paid_at, new.reference, 'Recorded through the legacy payment form', new.id, auth.uid())
    on conflict (legacy_payment_id) do nothing;
  else
    select net_received into v_net from public.subscription_invoice_balances where invoice_id = v_invoice_id;
    v_delta := new.amount - coalesce(v_net, 0);
    if v_delta > 0 then
      insert into public.subscription_transactions (invoice_id, kind, amount, paid_on, reference, note, recorded_by)
      values (v_invoice_id, 'payment', v_delta, new.paid_at, new.reference, 'Legacy form overwrote the amount; difference recorded', auth.uid());
    elsif v_delta < 0 then
      insert into public.subscription_transactions (invoice_id, kind, amount, paid_on, reference, note, recorded_by)
      values (v_invoice_id, 'refund', -v_delta, new.paid_at, new.reference, 'Legacy form overwrote the amount; difference recorded', auth.uid());
    end if;
  end if;
  return new;
end;
$$;

create trigger subscription_payments_mirror_to_ledger
  after insert or update of amount on public.subscription_payments
  for each row execute function public.subscription_payments_mirror_to_ledger();

comment on table public.subscription_payments is
  'LEGACY. Superseded by subscription_invoices + subscription_transactions; writes are mirrored into the ledger by trigger. Read balances from subscription_invoice_balances, not from here.';

-- ---------------------------------------------------------------------------
-- Command centre: paid / unpaid / outstanding now follow the balance.
-- ---------------------------------------------------------------------------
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
      'paid_this_month', (select count(*) from public.subscription_invoice_balances b
                           where b.period_month = m and b.status in ('paid', 'overpaid')),
      'partially_paid_this_month', (select count(*) from public.subscription_invoice_balances b
                                     where b.period_month = m and b.status = 'partial'),
      'unpaid_this_month', (select count(*) from public.subscriptions s
                             where s.status in ('active', 'past_due')
                               and not exists (select 1 from public.subscription_invoice_balances b
                                                where b.organization_id = s.organization_id and b.period_month = m
                                                  and b.status in ('paid', 'overpaid', 'partial'))),
      'revenue', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'currency', t.currency,
                 'expected', t.expected,
                 'collected', t.collected,
                 'outstanding', t.outstanding))
          from (
            select c.currency,
                   coalesce((select sum(s.monthly_amount) from public.subscriptions s
                              where s.currency = c.currency and s.status in ('active', 'past_due')), 0) as expected,
                   coalesce((select sum(b.net_received) from public.subscription_invoice_balances b
                              where b.currency = c.currency and b.period_month = m), 0) as collected,
                   coalesce((select sum(greatest(b.balance, 0)) from public.subscription_invoice_balances b
                              join public.subscriptions s on s.organization_id = b.organization_id
                              where b.currency = c.currency and b.period_month = m
                                and s.status in ('active', 'past_due')), 0)
                   + coalesce((select sum(s.monthly_amount) from public.subscriptions s
                                where s.currency = c.currency and s.status in ('active', 'past_due')
                                  and not exists (select 1 from public.subscription_invoice_balances b
                                                   where b.organization_id = s.organization_id and b.period_month = m)), 0) as outstanding
              from (select distinct currency from public.subscriptions) c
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
             and not exists (select 1 from public.subscription_invoice_balances b
                              where b.organization_id = s.organization_id and b.period_month = m
                                and b.status in ('paid', 'overpaid', 'partial'))
          union all
          select o.id, o.name, 'Part-paid this month: ' || b.balance || ' ' || b.currency || ' outstanding'
            from public.subscription_invoice_balances b join public.organizations o on o.id = b.organization_id
           where b.period_month = m and b.status = 'partial'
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
               'paid_companies', (select count(*) from public.subscription_invoice_balances b
                                   where b.period_month = g.month and b.status in ('paid', 'overpaid'))) order by g.month)
        from (select (m - (n || ' months')::interval)::date as month from generate_series(5, 0, -1) n) g)
  ) into result;

  return result;
end;
$$;

revoke all on function public.platform_command_center() from public, anon;
grant execute on function public.platform_command_center() to authenticated;
