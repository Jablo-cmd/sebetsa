-- Platform Owner Command Centre: server-side aggregation for the owner dashboard.
-- Additive and backward compatible: new functions only, no table or policy changes.
-- Every function is SECURITY DEFINER, pins search_path, and refuses anyone who is not
-- a platform administrator (checked from the signed JWT, never from client input).
-- Platform owner data boundary preserved: only counts and billing figures are returned;
-- no employee, client, site, task or attendance records leave a tenant.
--
-- Money definitions (see docs/PLATFORM_OWNER_DASHBOARD.md):
--   invoiced      sum(amount_due) of invoices whose period_month falls in the range
--   collected     payments received (paid_on in range) minus refunds and reversals
--   outstanding   sum of positive invoice balances right now (receivables)
--   MRR           sum(monthly_amount) of subscriptions with status active or past_due
--                 (trialing and cancelled excluded), per currency, never summed across currencies
--   ARR           MRR x 12

create or replace function public.platform_require_admin()
returns void
language plpgsql
stable
set search_path = public
as $$
begin
  if not public.is_platform_admin() then
    raise exception 'insufficient_privilege: platform administrators only' using errcode = '42501';
  end if;
end;
$$;
revoke all on function public.platform_require_admin() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Overview: KPIs with the previous period for comparison
-- ---------------------------------------------------------------------------
create or replace function public.platform_overview(p_from date, p_to date)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_days int;
  v_prev_to date;
  v_prev_from date;
  v_result jsonb;
begin
  perform public.platform_require_admin();
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 1100 then
    raise exception 'invalid_range: from must not be after to, and the range is at most 3 years' using errcode = '22023';
  end if;
  v_days := (p_to - p_from) + 1;
  v_prev_to := p_from - 1;
  v_prev_from := v_prev_to - (v_days - 1);

  with cur as (
    select
      coalesce(sum(t.amount) filter (where t.kind = 'payment'), 0) as payments,
      coalesce(sum(t.amount) filter (where t.kind in ('refund', 'reversal')), 0) as refunds,
      coalesce(sum(t.amount) filter (where t.kind = 'waiver'), 0) as waivers,
      count(*) filter (where t.kind = 'failed') as failed
    from public.subscription_transactions t
    where t.paid_on between p_from and p_to
  ),
  prev as (
    select
      coalesce(sum(t.amount) filter (where t.kind = 'payment'), 0) as payments,
      coalesce(sum(t.amount) filter (where t.kind in ('refund', 'reversal')), 0) as refunds,
      count(*) filter (where t.kind = 'failed') as failed
    from public.subscription_transactions t
    where t.paid_on between v_prev_from and v_prev_to
  )
  select jsonb_build_object(
    'range', jsonb_build_object('from', p_from, 'to', p_to, 'previous_from', v_prev_from, 'previous_to', v_prev_to),
    'organizations', jsonb_build_object(
      'total',     (select count(*) from public.organizations),
      'active',    (select count(*) from public.organizations where status = 'active'),
      'pending',   (select count(*) from public.organizations where status = 'pending'),
      'inactive',  (select count(*) from public.organizations where status = 'inactive'),
      'suspended', (select count(*) from public.organizations where status = 'suspended'),
      'registered_in_range', (select count(*) from public.organizations
                               where (created_at at time zone 'Africa/Johannesburg')::date between p_from and p_to),
      'registered_in_previous', (select count(*) from public.organizations
                                  where (created_at at time zone 'Africa/Johannesburg')::date between v_prev_from and v_prev_to)
    ),
    'subscriptions', jsonb_build_object(
      'active',    (select count(*) from public.subscriptions where status = 'active'),
      'trialing',  (select count(*) from public.subscriptions where status = 'trialing'),
      'past_due',  (select count(*) from public.subscriptions where status = 'past_due'),
      'cancelled', (select count(*) from public.subscriptions where status = 'cancelled'),
      'paying',    (select count(*) from public.subscriptions where status in ('active', 'past_due'))
    ),
    'recurring', coalesce((
      select jsonb_agg(jsonb_build_object(
               'currency', s.currency,
               'mrr', s.mrr,
               'arr', s.mrr * 12,
               'paying', s.paying,
               'average_per_organization', case when s.paying > 0 then round(s.mrr / s.paying, 2) else null end)
             order by s.currency)
        from (select currency, sum(monthly_amount) as mrr, count(*) as paying
                from public.subscriptions where status in ('active', 'past_due') group by currency) s), '[]'::jsonb),
    'receivables', coalesce((
      select jsonb_agg(jsonb_build_object('currency', b.currency, 'outstanding', b.outstanding) order by b.currency)
        from (select currency, sum(greatest(balance, 0)) as outstanding
                from public.subscription_invoice_balances group by currency) b), '[]'::jsonb),
    'period', jsonb_build_object(
      'collected_gross',    (select payments from cur),
      'refunds_reversals',  (select refunds from cur),
      'collected_net',      (select payments - refunds from cur),
      'waivers',            (select waivers from cur),
      'failed_payments',    (select failed from cur),
      'invoiced', coalesce((select sum(amount_due) from public.subscription_invoices
                             where period_month between date_trunc('month', p_from)::date and p_to), 0),
      'previous', jsonb_build_object(
        'collected_gross',   (select payments from prev),
        'refunds_reversals', (select refunds from prev),
        'collected_net',     (select payments - refunds from prev),
        'failed_payments',   (select failed from prev),
        'invoiced', coalesce((select sum(amount_due) from public.subscription_invoices
                               where period_month between date_trunc('month', v_prev_from)::date and v_prev_to), 0))
    ),
    'churn', jsonb_build_object(
      'available', false,
      'reason', 'Subscriptions do not record when they were cancelled, so churn cannot be calculated without guessing.'
    )
  ) into v_result;

  return v_result;
end;
$$;

-- ---------------------------------------------------------------------------
-- Revenue series: money by month (invoiced, collected, refunds, waivers)
-- ---------------------------------------------------------------------------
create or replace function public.platform_revenue_series(p_from date, p_to date, p_grain text default 'month')
returns table (bucket date, currency text, invoiced numeric, collected numeric, refunds_reversals numeric, waivers numeric)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
begin
  perform public.platform_require_admin();
  if p_grain not in ('day', 'month') then
    raise exception 'invalid_grain' using errcode = '22023';
  end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 1100 then
    raise exception 'invalid_range' using errcode = '22023';
  end if;
  if p_grain = 'day' and p_to - p_from > 92 then
    raise exception 'invalid_range: daily view is limited to 92 days' using errcode = '22023';
  end if;

  return query
  with money as (
    select date_trunc(p_grain, t.paid_on)::date as b, i.currency as cur,
           sum(t.amount) filter (where t.kind = 'payment') as collected,
           sum(t.amount) filter (where t.kind in ('refund', 'reversal')) as refunds,
           sum(t.amount) filter (where t.kind = 'waiver') as waivers
      from public.subscription_transactions t
      join public.subscription_invoices i on i.id = t.invoice_id
     where t.paid_on between p_from and p_to
     group by 1, 2
  ), inv as (
    select date_trunc('month', period_month)::date as b, currency as cur, sum(amount_due) as invoiced
      from public.subscription_invoices
     where p_grain = 'month' and period_month between date_trunc('month', p_from)::date and p_to
     group by 1, 2
  )
  select coalesce(m.b, v.b), coalesce(m.cur, v.cur),
         coalesce(v.invoiced, 0), coalesce(m.collected, 0), coalesce(m.refunds, 0), coalesce(m.waivers, 0)
    from money m
    full join inv v on v.b = m.b and v.cur = m.cur
   order by 1, 2;
end;
$$;

-- ---------------------------------------------------------------------------
-- Organisations: searchable, filterable, sortable, paginated (counts only, no tenant records)
-- ---------------------------------------------------------------------------
create or replace function public.platform_organizations(
  p_search text default null,
  p_status text default null,
  p_payment text default null,
  p_onboarding text default null,
  p_sort text default 'created_at',
  p_dir text default 'desc',
  p_limit integer default 25,
  p_offset integer default 0
) returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  m date := date_trunc('month', now() at time zone 'Africa/Johannesburg')::date;
  v_total int;
  v_rows jsonb;
begin
  perform public.platform_require_admin();
  if p_limit < 1 or p_limit > 100 or p_offset < 0 then
    raise exception 'invalid_paging' using errcode = '22023';
  end if;
  if p_sort not in ('name', 'created_at', 'users', 'sites', 'last_activity') or p_dir not in ('asc', 'desc') then
    raise exception 'invalid_sort' using errcode = '22023';
  end if;
  if p_status is not null and p_status not in ('pending', 'active', 'inactive', 'suspended') then
    raise exception 'invalid_status' using errcode = '22023';
  end if;
  if p_payment is not null and p_payment not in ('paid', 'overpaid', 'partial', 'unpaid', 'no_invoice') then
    raise exception 'invalid_payment_filter' using errcode = '22023';
  end if;
  if p_onboarding is not null and p_onboarding not in ('not_started', 'in_progress', 'complete') then
    raise exception 'invalid_onboarding_filter' using errcode = '22023';
  end if;


  with base as (
    select o.id, o.name, o.status::text as account_status, o.created_at,
           s.plan_name, s.status::text as subscription_status, s.monthly_amount, s.currency, s.renews_at,
           (select count(*) from public.profiles p where p.tenant_id = o.id) as users,
           (select count(*) from public.sites x where x.tenant_id = o.id) as sites,
           (select count(*) from public.clients x where x.tenant_id = o.id) as clients,
           (select count(*) from public.employees x where x.tenant_id = o.id) as employees,
           (select count(*) from public.contracts x where x.tenant_id = o.id) as contracts,
           (select pr.last_seen_at from public.organization_presence pr where pr.organization_id = o.id) as last_activity,
           coalesce((select b.status from public.subscription_invoice_balances b
                      where b.organization_id = o.id and b.period_month = m), 'no_invoice') as payment_status
      from public.organizations o
      left join public.subscriptions s on s.organization_id = o.id
  ), shaped as (
    select b.*,
           (case when b.clients > 0 then 1 else 0 end + case when b.sites > 0 then 1 else 0 end
            + case when b.contracts > 0 then 1 else 0 end + case when b.employees > 0 then 1 else 0 end) as onboarding_done,
           case
             when b.clients > 0 and b.sites > 0 and b.contracts > 0 and b.employees > 0 then 'complete'
             when b.clients = 0 and b.sites = 0 and b.contracts = 0 and b.employees = 0 then 'not_started'
             else 'in_progress'
           end as onboarding_status
      from base b
  ), filtered as (
    select * from shaped f
     where (p_search is null or f.name ilike '%' || replace(replace(trim(p_search), '%', ''), '_', '') || '%')
       and (p_status is null or f.account_status = p_status)
       and (p_payment is null or f.payment_status = p_payment)
       and (p_onboarding is null or f.onboarding_status = p_onboarding)
  ), counted as (select count(*) as n from filtered),
  paged as (
    select * from filtered
     order by
       case when p_sort = 'name' and p_dir = 'asc' then name end asc,
       case when p_sort = 'name' and p_dir = 'desc' then name end desc,
       case when p_sort = 'created_at' and p_dir = 'asc' then created_at end asc,
       case when p_sort = 'created_at' and p_dir = 'desc' then created_at end desc,
       case when p_sort = 'users' and p_dir = 'asc' then users end asc,
       case when p_sort = 'users' and p_dir = 'desc' then users end desc,
       case when p_sort = 'sites' and p_dir = 'asc' then sites end asc,
       case when p_sort = 'sites' and p_dir = 'desc' then sites end desc,
       case when p_sort = 'last_activity' and p_dir = 'asc' then last_activity end asc nulls last,
       case when p_sort = 'last_activity' and p_dir = 'desc' then last_activity end desc nulls last,
       id
     limit p_limit offset p_offset
  )
  select (select n from counted),
         coalesce((select jsonb_agg(jsonb_build_object(
           'id', id, 'name', name, 'account_status', account_status, 'registered_at', created_at,
           'plan_name', plan_name, 'subscription_status', subscription_status,
           'monthly_amount', monthly_amount, 'currency', currency, 'renews_at', renews_at,
           'users', users, 'sites', sites, 'last_activity', last_activity,
           'payment_status', payment_status, 'onboarding_status', onboarding_status,
           'onboarding_done', onboarding_done, 'onboarding_total', 4)) from paged), '[]'::jsonb)
    into v_total, v_rows;

  return jsonb_build_object('total', v_total, 'limit', p_limit, 'offset', p_offset, 'rows', v_rows);
end;
$$;

-- ---------------------------------------------------------------------------
-- Organisation detail: profile, subscription, ledger history, usage counts, platform audit events
-- ---------------------------------------------------------------------------
create or replace function public.platform_organization_detail(p_organization_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_org public.organizations;
  v_result jsonb;
begin
  perform public.platform_require_admin();
  select * into v_org from public.organizations where id = p_organization_id;
  if not found then
    raise exception 'not_found: no organization %', p_organization_id using errcode = 'P0002';
  end if;

  select jsonb_build_object(
    'profile', jsonb_build_object('id', v_org.id, 'name', v_org.name, 'status', v_org.status, 'industry', v_org.industry,
                                  'registered_at', v_org.created_at),
    'subscription', (select to_jsonb(s) - 'id' from public.subscriptions s where s.organization_id = v_org.id),
    'usage', jsonb_build_object(
      'users', (select count(*) from public.profiles where tenant_id = v_org.id),
      'sites', (select count(*) from public.sites where tenant_id = v_org.id),
      'clients', (select count(*) from public.clients where tenant_id = v_org.id),
      'contracts', (select count(*) from public.contracts where tenant_id = v_org.id),
      'employees', (select count(*) from public.employees where tenant_id = v_org.id),
      'last_activity', (select last_seen_at from public.organization_presence where organization_id = v_org.id)),
    'billing', coalesce((
      select jsonb_agg(jsonb_build_object(
               'period_month', b.period_month, 'currency', b.currency, 'amount_due', b.amount_due,
               'payments', b.payments, 'refunds', b.refunds, 'reversals', b.reversals, 'waived', b.waived,
               'net_received', b.net_received, 'balance', b.balance, 'status', b.status)
             order by b.period_month desc)
        from public.subscription_invoice_balances b where b.organization_id = v_org.id), '[]'::jsonb),
    'transactions', coalesce((
      select jsonb_agg(x.j order by x.created_at desc)
        from (select t.created_at,
                     jsonb_build_object(
                       'id', t.id, 'period_month', i.period_month, 'kind', t.kind, 'amount', t.amount, 'paid_on', t.paid_on,
                       'reference', t.reference, 'note', t.note, 'reverses_id', t.reverses_id, 'recorded_at', t.created_at) as j
                from public.subscription_transactions t
                join public.subscription_invoices i on i.id = t.invoice_id
               where i.organization_id = v_org.id
               order by t.created_at desc
               limit 500) x), '[]'::jsonb),
    'audit', coalesce((
      select jsonb_agg(jsonb_build_object('at', a.created_at, 'action', a.action, 'actor', a.actor_profile_id, 'entity', a.entity_table)
                       order by a.created_at desc)
        from (select * from public.audit_log
               where entity_id = v_org.id and entity_table in ('organizations', 'subscriptions')
               order by created_at desc limit 50) a), '[]'::jsonb)
  ) into v_result;

  return v_result;
end;
$$;

-- ---------------------------------------------------------------------------
-- Suspend / reactivate / change account status. Never deletes data; reason required; audited.
-- ---------------------------------------------------------------------------
create or replace function public.platform_set_organization_status(
  p_organization_id uuid,
  p_status text,
  p_reason text
) returns public.organizations
language plpgsql
security definer
set search_path = public
as $$
declare
  v_org public.organizations;
  v_old public.organization_status;
begin
  perform public.platform_require_admin();
  if p_status not in ('pending', 'active', 'inactive', 'suspended') then
    raise exception 'invalid_status: %', p_status using errcode = '22023';
  end if;
  if p_reason is null or char_length(trim(p_reason)) < 5 then
    raise exception 'reason_required: give a reason of at least 5 characters' using errcode = '22023';
  end if;

  select * into v_org from public.organizations where id = p_organization_id for update;
  if not found then
    raise exception 'not_found: no organization %', p_organization_id using errcode = 'P0002';
  end if;
  v_old := v_org.status;
  if v_old::text = p_status then
    return v_org;
  end if;
  if v_old = 'pending' and p_status = 'suspended' then
    raise exception 'invalid_transition: a pending organization cannot be suspended; activate or leave it' using errcode = '22023';
  end if;

  update public.organizations set status = p_status::public.organization_status where id = p_organization_id returning * into v_org;

  perform public.write_audit_log(
    null, auth.uid(),
    case p_status when 'suspended' then 'organization_suspended'
                  when 'active' then 'organization_reactivated'
                  else 'organization_status_changed' end,
    'organizations', p_organization_id,
    jsonb_build_object('status', v_old),
    jsonb_build_object('status', v_org.status, 'reason', trim(p_reason)));

  return v_org;
end;
$$;

do $$
declare f text;
begin
  foreach f in array array[
    'platform_overview(date, date)',
    'platform_revenue_series(date, date, text)',
    'platform_organizations(text, text, text, text, text, text, integer, integer)',
    'platform_organization_detail(uuid)',
    'platform_set_organization_status(uuid, text, text)'
  ] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
