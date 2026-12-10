-- Sebetsa subscription billing ledger test.
--
-- Runs against a database where 20261210130000_subscription_billing_ledger.sql
-- has been applied (CI harness: after all migrations). Same safety model as the
-- other live_*.sql suites: ONE statement that always ends by raising, so every
-- fixture and write is rolled back; the report is carried in the exception.
--
-- Scenarios: no payment, partial, multiple partials, full, overpayment, refund,
-- reversal, waiver, duplicate provider event, failed payment, immutability,
-- authorisation, legacy-table mirroring, fixed invoice amount, suspended tenant,
-- command-centre figures.
--
-- Money is recorded through the real RPC as a real platform administrator
-- (role `authenticated` + JWT claim). Balances are read back as the owner.

do $billing$
declare
  org1 constant uuid := 'e0000000-0000-0000-0000-0000000000a1';
  org2 constant uuid := 'e0000000-0000-0000-0000-0000000000a2';
  u_plat constant uuid := 'e0000000-0000-0000-0000-000000000101';
  u_oa   constant uuid := 'e0000000-0000-0000-0000-000000000102';
  u_emp  constant uuid := 'e0000000-0000-0000-0000-000000000103';
  m1 constant date := date '2031-01-01'; m2 constant date := date '2031-02-01';
  m3 constant date := date '2031-03-01'; m4 constant date := date '2031-04-01';
  m5 constant date := date '2031-05-01'; m6 constant date := date '2031-06-01';
  m7 constant date := date '2031-07-01'; m8 constant date := date '2031-08-01';
  m9 constant date := date '2031-09-01';
  this_month date := date_trunc('month', now() at time zone 'Africa/Johannesburg')::date;
  report text := '';
  pass_n int := 0;
  fail_n int := 0;
  res text; r2 text; tx_id uuid; tx_id2 uuid; cc jsonb; n bigint;
  b record;

begin
  execute $h$
    create function pg_temp.act(p_sub uuid, p_role text, p_sql text)
    returns text language plpgsql as $f$
    begin
      perform set_config('request.jwt.claims',
        jsonb_build_object('sub', p_sub, 'role', 'authenticated',
                           'app_metadata', jsonb_build_object('role', p_role))::text, true);
      set local role authenticated;
      begin
        execute p_sql;
        reset role;
        return 'ok';
      exception when others then
        reset role;
        return 'error=' || sqlstate || ' ' || left(sqlerrm, 90);
      end;
    end $f$;
  $h$;

  ---------------------------------------------------------------- fixtures
  insert into public.organizations (id, name, status) values (org1, 'Ledger Test 1', 'active'), (org2, 'Ledger Test 2', 'suspended');
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', v.tag || '@ledger-test.invalid', 'x', now(),
         jsonb_build_object('role', v.role), '{}', now(), now()
    from (values (u_plat, 'platform_administrator', 'plat'), (u_oa, 'organization_administrator', 'oa'), (u_emp, 'employee', 'emp')) v(id, role, tag);
  insert into public.profiles (id, tenant_id, first_name, last_name, email, role, status) values
    (u_plat, null, 'L', 'plat', 'plat@ledger-test.invalid', 'platform_administrator', 'active'),
    (u_oa, org1, 'L', 'oa', 'oa@ledger-test.invalid', 'organization_administrator', 'active'),
    (u_emp, org1, 'L', 'emp', 'emp@ledger-test.invalid', 'employee', 'active');
  insert into public.subscriptions (organization_id, plan_name, status, monthly_amount, currency) values
    (org1, 'Standard', 'active', 1000, 'ZAR'), (org2, 'Standard', 'past_due', 1000, 'ZAR');

  ---------------------------------------------------------------- scenarios
  -- helper to evaluate and log: check(name, ok, detail)
  -- 1. no payment (a failed attempt creates the invoice, money unchanged)
  res := pg_temp.act(u_plat, 'platform_administrator', format($q$select public.platform_record_transaction(%L, %L, 'failed', 1000, null, 'card declined')$q$, org1, m1));
  select * into b from public.subscription_invoice_balances where organization_id = org1 and period_month = m1;
  report := report || format(E'%s  no payment / failed attempt: status=%s balance=%s net=%s (%s)\n',
    case when res = 'ok' and b.status = 'unpaid' and b.balance = 1000 and b.net_received = 0 then 'PASS' else 'FAIL' end, b.status, b.balance, b.net_received, res);

  -- 2. partial payment
  res := pg_temp.act(u_plat, 'platform_administrator', format($q$select public.platform_record_transaction(%L, %L, 'payment', 400, null, 'EFT-1')$q$, org1, m2));
  select * into b from public.subscription_invoice_balances where organization_id = org1 and period_month = m2;
  report := report || format(E'%s  partial payment 400 of 1000: status=%s balance=%s (%s)\n',
    case when res = 'ok' and b.status = 'partial' and b.balance = 600 then 'PASS' else 'FAIL' end, b.status, b.balance, res);

  -- 3. second partial does NOT overwrite the first; settles the invoice
  res := pg_temp.act(u_plat, 'platform_administrator', format($q$select public.platform_record_transaction(%L, %L, 'payment', 600, null, 'EFT-2')$q$, org1, m2));
  select * into b from public.subscription_invoice_balances where organization_id = org1 and period_month = m2;
  select count(*) into n from public.subscription_transactions where invoice_id = b.invoice_id and kind = 'payment';
  report := report || format(E'%s  multiple partial payments kept: transactions=%s payments=%s status=%s balance=%s (%s)\n',
    case when res = 'ok' and n = 2 and b.payments = 1000 and b.status = 'paid' and b.balance = 0 then 'PASS' else 'FAIL' end, n, b.payments, b.status, b.balance, res);

  -- 4. full payment
  res := pg_temp.act(u_plat, 'platform_administrator', format($q$select public.platform_record_transaction(%L, %L, 'payment', 1000)$q$, org1, m3));
  select * into b from public.subscription_invoice_balances where organization_id = org1 and period_month = m3;
  report := report || format(E'%s  full payment: status=%s balance=%s (%s)\n',
    case when res = 'ok' and b.status = 'paid' and b.balance = 0 then 'PASS' else 'FAIL' end, b.status, b.balance, res);

  -- 5. overpayment
  res := pg_temp.act(u_plat, 'platform_administrator', format($q$select public.platform_record_transaction(%L, %L, 'payment', 1200)$q$, org1, m4));
  select * into b from public.subscription_invoice_balances where organization_id = org1 and period_month = m4;
  report := report || format(E'%s  overpayment 1200 of 1000: status=%s balance=%s (%s)\n',
    case when res = 'ok' and b.status = 'overpaid' and b.balance = -200 then 'PASS' else 'FAIL' end, b.status, b.balance, res);

  -- 6. refund of the overpayment; refund above what was received is rejected
  res := pg_temp.act(u_plat, 'platform_administrator', format($q$select public.platform_record_transaction(%L, %L, 'refund', 200, null, 'refund overpayment')$q$, org1, m4));
  select * into b from public.subscription_invoice_balances where organization_id = org1 and period_month = m4;
  r2 := pg_temp.act(u_plat, 'platform_administrator', format($q$select public.platform_record_transaction(%L, %L, 'refund', 5000)$q$, org1, m4));
  report := report || format(E'%s  refund: status=%s balance=%s; over-refund -> %s\n',
    case when res = 'ok' and b.status = 'paid' and b.balance = 0 and r2 like 'error=%' then 'PASS' else 'FAIL' end, b.status, b.balance, r2);

  -- 7. reversal of a payment; cannot reverse twice; cannot reverse a non-payment
  res := pg_temp.act(u_plat, 'platform_administrator', format($q$select public.platform_record_transaction(%L, %L, 'payment', 1000, null, 'to be reversed')$q$, org1, m5));
  select id into tx_id from public.subscription_transactions where reference = 'to be reversed';
  res := pg_temp.act(u_plat, 'platform_administrator', format($q$select public.platform_record_transaction(%L, %L, 'reversal', null, null, 'bank bounced', null, %L)$q$, org1, m5, tx_id));
  select * into b from public.subscription_invoice_balances where organization_id = org1 and period_month = m5;
  r2 := pg_temp.act(u_plat, 'platform_administrator', format($q$select public.platform_record_transaction(%L, %L, 'reversal', null, null, 'again', null, %L)$q$, org1, m5, tx_id));
  select id into tx_id2 from public.subscription_transactions where kind = 'reversal' and reverses_id = tx_id;
  res := res || ' / ' || pg_temp.act(u_plat, 'platform_administrator', format($q$select public.platform_record_transaction(%L, %L, 'reversal', null, null, 'rev of rev', null, %L)$q$, org1, m5, tx_id2));
  report := report || format(E'%s  reversal: status=%s net=%s reversals=%s; second reversal -> %s; reversing a reversal -> %s\n',
    case when b.status = 'unpaid' and b.net_received = 0 and b.reversals = 1000 and r2 like 'error=%' and res like '%/ error=%' then 'PASS' else 'FAIL' end,
    b.status, b.net_received, b.reversals, left(r2, 40), right(res, 40));

  -- 8. duplicate provider event is a no-op
  res := pg_temp.act(u_plat, 'platform_administrator', format($q$select public.platform_record_transaction(%L, %L, 'payment', 500, null, 'gw-1', null, null, 'testgw', 'evt_1')$q$, org1, m6));
  r2 := pg_temp.act(u_plat, 'platform_administrator', format($q$select public.platform_record_transaction(%L, %L, 'payment', 500, null, 'gw-1', null, null, 'testgw', 'evt_1')$q$, org1, m6));
  select count(*) into n from public.subscription_transactions where provider = 'testgw' and provider_event_id = 'evt_1';
  select * into b from public.subscription_invoice_balances where organization_id = org1 and period_month = m6;
  report := report || format(E'%s  duplicate provider event recorded once: transactions=%s net=%s (%s,%s)\n',
    case when res = 'ok' and r2 = 'ok' and n = 1 and b.net_received = 500 then 'PASS' else 'FAIL' end, n, b.net_received, res, r2);

  -- 9. waiver cannot exceed what is outstanding
  res := pg_temp.act(u_plat, 'platform_administrator', format($q$select public.platform_record_transaction(%L, %L, 'payment', 300)$q$, org1, m7));
  res := res || '/' || pg_temp.act(u_plat, 'platform_administrator', format($q$select public.platform_record_transaction(%L, %L, 'waiver', 700, null, 'goodwill')$q$, org1, m7));
  r2 := pg_temp.act(u_plat, 'platform_administrator', format($q$select public.platform_record_transaction(%L, %L, 'waiver', 1)$q$, org1, m7));
  select * into b from public.subscription_invoice_balances where organization_id = org1 and period_month = m7;
  report := report || format(E'%s  waiver: status=%s balance=%s; waiver beyond balance -> %s\n',
    case when res = 'ok/ok' and b.status = 'paid' and b.balance = 0 and r2 like 'error=%' then 'PASS' else 'FAIL' end, b.status, b.balance, left(r2, 40));

  -- 10. history is immutable, even for the platform administrator
  select id into tx_id from public.subscription_transactions limit 1;
  res := pg_temp.act(u_plat, 'platform_administrator', format($q$update public.subscription_transactions set amount = 1 where id = %L$q$, tx_id));
  r2 := pg_temp.act(u_plat, 'platform_administrator', format($q$delete from public.subscription_transactions where id = %L$q$, tx_id));
  begin
    update public.subscription_transactions set amount = amount where id = tx_id;  -- owner, bypasses privileges but not the trigger
    n := -1;
  exception when others then n := 1; end;
  report := report || format(E'%s  immutable history: update -> %s; delete -> %s; owner update blocked=%s\n',
    case when res like 'error=%' and r2 like 'error=%' and n = 1 then 'PASS' else 'FAIL' end, left(res, 45), left(r2, 45), n = 1);

  -- 11. authorisation: only the platform administrator can record or read
  res := pg_temp.act(u_oa, 'organization_administrator', format($q$select public.platform_record_transaction(%L, %L, 'payment', 10)$q$, org1, m8));
  r2 := pg_temp.act(u_emp, 'employee', format($q$select public.platform_record_transaction(%L, %L, 'payment', 10)$q$, org1, m8));
  res := res || '|' || r2 || '|' || pg_temp.act(u_oa, 'organization_administrator', format($q$insert into public.subscription_transactions (invoice_id, kind, amount) select id, 'payment', 5 from public.subscription_invoices limit 1$q$));
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u_oa, 'role', 'authenticated', 'app_metadata', jsonb_build_object('role', 'organization_administrator'))::text, true);
  set local role authenticated;
  select count(*) into n from public.subscription_invoices;
  select count(*) + n into n from public.subscription_transactions;
  reset role;
  report := report || format(E'%s  authorisation: org admin / employee / direct insert denied, org admin sees %s ledger rows\n',
    case when res ~ '^error=.*\|error=.*\|error=' and n = 0 then 'PASS' else 'FAIL' end, n);

  -- 12. legacy table mirroring: insert then overwrite keeps history and ends at the new amount
  insert into public.subscription_payments (organization_id, period_month, amount, currency, paid_at, reference)
  values (org1, m9, 1000, 'ZAR', current_date, 'legacy');
  select * into b from public.subscription_invoice_balances where organization_id = org1 and period_month = m9;
  r2 := b.status;
  update public.subscription_payments set amount = 400 where organization_id = org1 and period_month = m9;
  select * into b from public.subscription_invoice_balances where organization_id = org1 and period_month = m9;
  select count(*) into n from public.subscription_transactions where invoice_id = b.invoice_id;
  report := report || format(E'%s  legacy write mirrored: after insert=%s; after overwrite to 400 status=%s net=%s, ledger rows=%s (history kept)\n',
    case when r2 = 'paid' and b.status = 'partial' and b.net_received = 400 and n = 2 then 'PASS' else 'FAIL' end, r2, b.status, b.net_received, n);

  -- 13. the amount due is fixed when the invoice is created
  update public.subscriptions set monthly_amount = 2000 where organization_id = org1;
  select * into b from public.subscription_invoice_balances where organization_id = org1 and period_month = m3;
  report := report || format(E'%s  invoice amount fixed after a price change: amount_due=%s\n',
    case when b.amount_due = 1000 then 'PASS' else 'FAIL' end, b.amount_due);
  update public.subscriptions set monthly_amount = 1000 where organization_id = org1;

  -- 14. suspended tenant: recording money does not change access or status
  res := pg_temp.act(u_plat, 'platform_administrator', format($q$select public.platform_record_transaction(%L, %L, 'payment', 1000)$q$, org2, m1));
  report := report || format(E'%s  suspended tenant: payment recorded (%s), organization stays %s, subscription stays %s\n',
    case when res = 'ok' and (select status::text from public.organizations where id = org2) = 'suspended'
              and (select status::text from public.subscriptions where organization_id = org2) = 'past_due' then 'PASS' else 'FAIL' end,
    res, (select status::text from public.organizations where id = org2), (select status::text from public.subscriptions where organization_id = org2));

  -- 15. command centre follows the balance (part-payment is not "paid")
  res := pg_temp.act(u_plat, 'platform_administrator', format($q$select public.platform_record_transaction(%L, %L, 'payment', 250)$q$, org1, this_month));
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u_plat, 'role', 'authenticated', 'app_metadata', jsonb_build_object('role', 'platform_administrator'))::text, true);
  set local role authenticated;
  select public.platform_command_center() into cc;
  reset role;
  report := report || format(E'%s  command centre: partially_paid_this_month=%s, outstanding includes the 750 balance (%s)\n',
    case when (cc->'billing'->>'partially_paid_this_month')::int >= 1
              and exists (select 1 from jsonb_array_elements(cc->'billing'->'revenue') e where e->>'currency' = 'ZAR' and (e->>'outstanding')::numeric >= 750)
              and exists (select 1 from jsonb_array_elements(cc->'attention') a where a->>'name' = 'Ledger Test 1' and a->>'reason' like 'Part-paid%')
         then 'PASS' else 'FAIL' end,
    cc->'billing'->>'partially_paid_this_month', res);

  select count(*) filter (where report_line like 'PASS%'), count(*) filter (where report_line like 'FAIL%')
    into pass_n, fail_n from unnest(string_to_array(trim(both E'\n' from report), E'\n')) as report_line;

  raise exception E'SCOPE_TEST_REPORT\n%\nSUMMARY: % passed, % failed\n', report, pass_n, fail_n;
end
$billing$;
