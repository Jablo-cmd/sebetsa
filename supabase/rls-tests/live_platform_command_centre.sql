-- Platform Owner Command Centre functions (migration 20261211100000). Always rolled back.
do $c$
declare
  oa constant uuid := 'e7000000-0000-0000-0000-0000000000a1';
  ob constant uuid := 'e7000000-0000-0000-0000-0000000000b1';
  oc constant uuid := 'e7000000-0000-0000-0000-0000000000c1';
  u_pa constant uuid := 'e7000000-0000-0000-0000-000000000101';
  u_oa constant uuid := 'e7000000-0000-0000-0000-000000000102';
  u_sup constant uuid := 'e7000000-0000-0000-0000-000000000103';
  u_emp constant uuid := 'e7000000-0000-0000-0000-000000000104';
  cl constant uuid := 'e7000000-0000-0000-0000-0000000000d1';
  report text := ''; pass_n int; fail_n int; r text; j jsonb; n int;
  v_before int; v_after int; m date := date_trunc('month', now() at time zone 'Africa/Johannesburg')::date;
  base_orgs int; base_active int; base_mrr numeric; base_out numeric;
begin
  execute $h$
    create function pg_temp.as_role(p_sub uuid, p_role text) returns void language plpgsql as $f$
    begin
      perform set_config('request.jwt.claims', jsonb_build_object('sub', p_sub, 'role', 'authenticated',
        'app_metadata', jsonb_build_object('role', p_role))::text, true);
    end $f$;
  $h$;
  execute $h$
    create function pg_temp.try(p_sub uuid, p_role text, p_sql text) returns text language plpgsql as $f$
    begin
      perform pg_temp.as_role(p_sub, p_role);
      set local role authenticated;
      begin execute p_sql; reset role; return 'ok';
      exception when others then reset role; return 'error=' || sqlstate || ' ' || left(sqlerrm, 70); end;
    end $f$;
  $h$;

  select count(*), count(*) filter (where status = 'active') into base_orgs, base_active from public.organizations;
  insert into public.organizations (id, name, status) values (oa, 'Alpha Cleaning', 'active'), (ob, 'Bravo Facilities', 'active'), (oc, 'Charlie Pending', 'pending');
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', v.t || '@pcc-test.invalid', 'x', now(), '{}', '{}', now(), now()
    from (values (u_pa,'pa'),(u_oa,'oa'),(u_sup,'sup'),(u_emp,'emp')) v(id,t);
  insert into public.profiles (id, tenant_id, first_name, last_name, email, role, status) values
    (u_pa, null, 'Plat', 'Owner', 'pa@pcc-test.invalid', 'platform_administrator', 'active'),
    (u_oa, oa, 'Org', 'Admin', 'oa@pcc-test.invalid', 'organization_administrator', 'active'),
    (u_sup, oa, 'Site', 'Sup', 'sup@pcc-test.invalid', 'supervisor', 'active'),
    (u_emp, ob, 'Emp', 'Loyee', 'emp@pcc-test.invalid', 'employee', 'active');
  insert into public.clients (id, tenant_id, name) values (cl, oa, 'Client');
  insert into public.sites (tenant_id, client_id, name) values (oa, cl, 'Site 1'), (oa, cl, 'Site 2');

  -- baseline of whatever the harness already contains, measured before adding billing fixtures

  insert into public.subscriptions (organization_id, plan_name, status, monthly_amount, currency, started_at) values
    (oa, 'Standard', 'active', 1000, 'ZAR', current_date - 90),
    (ob, 'Standard', 'past_due', 500, 'ZAR', current_date - 90),
    (oc, 'Trial', 'trialing', 800, 'ZAR', current_date);
  -- ledger: Alpha pays in full, Bravo pays 200 then 100 is refunded; a failed attempt; a payment that is reversed
  perform pg_temp.as_role(u_pa, 'platform_administrator');
  set local role authenticated;
  perform public.platform_record_transaction(oa, m, 'payment', 1000, current_date, 'EFT-A', null);
  perform public.platform_record_transaction(ob, m, 'payment', 200, current_date, 'EFT-B1', null);
  perform public.platform_record_transaction(ob, m, 'refund', 100, current_date, null, 'goodwill');
  perform public.platform_record_transaction(ob, m, 'failed', 300, current_date, 'card declined', null);
  perform public.platform_record_transaction(ob, m, 'waiver', 50, current_date, null, 'concession');
  reset role;

  -- ===== authorization =====
  foreach r in array array['select public.platform_overview(current_date-29, current_date)',
                           'select public.platform_organizations()',
                           $q$select public.platform_organization_detail('e7000000-0000-0000-0000-0000000000a1')$q$,
                           $q$select public.platform_set_organization_status('e7000000-0000-0000-0000-0000000000a1','suspended','testing reason')$q$,
                           'select * from public.platform_revenue_series(current_date-29, current_date)'] loop
    n := 0;
  end loop;
  r := pg_temp.try(u_oa, 'organization_administrator', 'select public.platform_overview(current_date-29, current_date)');
  report := report || format(E'%s  organization administrator refused: overview (%s)\n', case when r like 'error=42501%' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.try(u_sup, 'supervisor', 'select public.platform_organizations()');
  report := report || format(E'%s  supervisor refused: organization list (%s)\n', case when r like 'error=42501%' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.try(u_emp, 'employee', format($q$select public.platform_organization_detail(%L)$q$, oa));
  report := report || format(E'%s  employee refused: organization detail (%s)\n', case when r like 'error=42501%' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.try(u_oa, 'organization_administrator', format($q$select public.platform_set_organization_status(%L,'suspended','trying to suspend a rival')$q$, ob));
  report := report || format(E'%s  organization administrator cannot suspend any organization (%s)\n', case when r like 'error=42501%' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.try(u_oa, 'organization_administrator', 'select * from public.platform_revenue_series(current_date-29, current_date)');
  report := report || format(E'%s  organization administrator refused: revenue series (%s)\n', case when r like 'error=42501%' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.try(u_oa, 'organization_administrator', 'select public.platform_require_admin()');
  report := report || format(E'%s  helper is not callable by clients (%s)\n', case when r like 'error=42501%' then 'PASS' else 'FAIL' end, r);
  report := report || format(E'%s  anon has no execute on any command-centre function\n',
    case when not has_function_privilege('anon','public.platform_overview(date,date)','execute')
          and not has_function_privilege('anon','public.platform_organizations(text,text,text,text,text,text,integer,integer)','execute')
          and not has_function_privilege('anon','public.platform_set_organization_status(uuid,text,text)','execute') then 'PASS' else 'FAIL' end);
  -- the role claim comes from the signed token, never from a profile row: a profile marked platform_administrator with an employee token is refused
  r := pg_temp.try(u_pa, 'employee', 'select public.platform_overview(current_date-29, current_date)');
  report := report || format(E'%s  profile role is not trusted over the token role (%s)\n', case when r like 'error=42501%' then 'PASS' else 'FAIL' end, r);

  -- ===== data integrity =====
  perform pg_temp.as_role(u_pa, 'platform_administrator');
  set local role authenticated;
  j := public.platform_overview(current_date - 29, current_date);
  reset role;
  report := report || format(E'%s  organization total counts the three new organizations (%s, base %s)\n',
    case when (j->'organizations'->>'total')::int = base_orgs + 3 then 'PASS' else 'FAIL' end, j->'organizations'->>'total', base_orgs);
  report := report || format(E'%s  pending and active counted separately (active %s, pending %s)\n',
    case when (j->'organizations'->>'active')::int = base_active + 2 and (j->'organizations'->>'pending')::int >= 1 then 'PASS' else 'FAIL' end, j->'organizations'->>'active', j->'organizations'->>'pending');
  report := report || format(E'%s  subscription counts: 1 active, 1 past due, 1 trialing (%s/%s/%s)\n',
    case when (j->'subscriptions'->>'active')::int = 1 and (j->'subscriptions'->>'past_due')::int = 1 and (j->'subscriptions'->>'trialing')::int = 1 then 'PASS' else 'FAIL' end,
    j->'subscriptions'->>'active', j->'subscriptions'->>'past_due', j->'subscriptions'->>'trialing');
  select (e->>'mrr')::numeric into base_mrr from jsonb_array_elements(j->'recurring') e where e->>'currency' = 'ZAR';
  report := report || format(E'%s  MRR counts active + past_due only, never trialing (%s, expect 1500)\n', case when base_mrr = 1500 then 'PASS' else 'FAIL' end, base_mrr);
  select (e->>'arr')::numeric into base_mrr from jsonb_array_elements(j->'recurring') e where e->>'currency' = 'ZAR';
  report := report || format(E'%s  ARR is MRR x 12 (%s, expect 18000)\n', case when base_mrr = 18000 then 'PASS' else 'FAIL' end, base_mrr);
  select (e->>'average_per_organization')::numeric into base_mrr from jsonb_array_elements(j->'recurring') e where e->>'currency' = 'ZAR';
  report := report || format(E'%s  average revenue per paying organization (%s, expect 750)\n', case when base_mrr = 750 then 'PASS' else 'FAIL' end, base_mrr);
  report := report || format(E'%s  gross collected is payments only (%s, expect 1200)\n', case when (j->'period'->>'collected_gross')::numeric = 1200 then 'PASS' else 'FAIL' end, j->'period'->>'collected_gross');
  report := report || format(E'%s  refunds reduce net collected (net %s, expect 1100)\n', case when (j->'period'->>'collected_net')::numeric = 1100 then 'PASS' else 'FAIL' end, j->'period'->>'collected_net');
  report := report || format(E'%s  failed payments counted, not collected (%s)\n', case when (j->'period'->>'failed_payments')::int = 1 then 'PASS' else 'FAIL' end, j->'period'->>'failed_payments');
  report := report || format(E'%s  waivers reported separately from collected (%s)\n', case when (j->'period'->>'waivers')::numeric = 50 then 'PASS' else 'FAIL' end, j->'period'->>'waivers');
  select (e->>'outstanding')::numeric into base_out from jsonb_array_elements(j->'receivables') e where e->>'currency' = 'ZAR';
  report := report || format(E'%s  outstanding receivables: Bravo owes 500-50(waived)-100(net received)=350 (%s)\n', case when base_out = 350 then 'PASS' else 'FAIL' end, base_out);
  report := report || format(E'%s  churn is honestly reported as unavailable\n', case when (j->'churn'->>'available')::boolean is false then 'PASS' else 'FAIL' end);
  report := report || format(E'%s  invoiced is separate from collected (invoiced %s)\n', case when (j->'period'->>'invoiced')::numeric = 1500 then 'PASS' else 'FAIL' end, j->'period'->>'invoiced');
  report := report || format(E'%s  previous period figures are present and zero\n', case when (j->'period'->'previous'->>'collected_gross')::numeric = 0 then 'PASS' else 'FAIL' end);

  -- revenue series
  perform pg_temp.as_role(u_pa, 'platform_administrator');
  set local role authenticated;
  select count(*), coalesce(sum(collected),0), coalesce(sum(invoiced),0) into n, base_mrr, base_out from public.platform_revenue_series(m, current_date, 'month');
  reset role;
  report := report || format(E'%s  revenue series by month sums to the ledger (rows %s, collected %s, invoiced %s)\n',
    case when n >= 1 and base_mrr = 1200 and base_out = 1500 then 'PASS' else 'FAIL' end, n, base_mrr, base_out);
  r := pg_temp.try(u_pa, 'platform_administrator', 'select * from public.platform_revenue_series(current_date-400, current_date, ''day'')');
  report := report || format(E'%s  daily series limited to 92 days (%s)\n', case when r like 'error=22023%' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.try(u_pa, 'platform_administrator', 'select public.platform_overview(current_date, current_date - 1)');
  report := report || format(E'%s  reversed date range rejected (%s)\n', case when r like 'error=22023%' then 'PASS' else 'FAIL' end, r);

  -- ===== organization list =====
  perform pg_temp.as_role(u_pa, 'platform_administrator');
  set local role authenticated;
  j := public.platform_organizations('Alpha');
  reset role;
  report := report || format(E'%s  search finds exactly Alpha (%s row)\n', case when (j->>'total')::int = 1 and j->'rows'->0->>'name' = 'Alpha Cleaning' then 'PASS' else 'FAIL' end, j->>'total');
  report := report || format(E'%s  Alpha shows 2 users, 2 sites, paid, in progress onboarding\n',
    case when (j->'rows'->0->>'users')::int = 2 and (j->'rows'->0->>'sites')::int = 2 and j->'rows'->0->>'payment_status' = 'paid' and j->'rows'->0->>'onboarding_status' = 'in_progress' then 'PASS' else 'FAIL' end);
  perform pg_temp.as_role(u_pa, 'platform_administrator');
  set local role authenticated;
  j := public.platform_organizations(null, 'pending');
  reset role;
  report := report || format(E'%s  status filter returns only pending (%s)\n', case when (select bool_and(e->>'account_status' = 'pending') from jsonb_array_elements(j->'rows') e) then 'PASS' else 'FAIL' end, j->>'total');
  perform pg_temp.as_role(u_pa, 'platform_administrator');
  set local role authenticated;
  j := public.platform_organizations(null, null, 'partial');
  reset role;
  report := report || format(E'%s  payment filter: Bravo is part-paid (%s)\n', case when (j->>'total')::int >= 1 and (select bool_and(e->>'payment_status' = 'partial') from jsonb_array_elements(j->'rows') e) then 'PASS' else 'FAIL' end, j->>'total');
  perform pg_temp.as_role(u_pa, 'platform_administrator');
  set local role authenticated;
  j := public.platform_organizations(null, null, null, 'not_started', 'name', 'asc', 2, 0);
  reset role;
  report := report || format(E'%s  paging limits rows and reports the full total (rows %s, total %s)\n',
    case when jsonb_array_length(j->'rows') <= 2 and (j->>'total')::int >= jsonb_array_length(j->'rows') then 'PASS' else 'FAIL' end, jsonb_array_length(j->'rows'), j->>'total');
  r := pg_temp.try(u_pa, 'platform_administrator', 'select public.platform_organizations(null,null,null,null,''name; drop table x'')');
  report := report || format(E'%s  unknown sort column rejected (%s)\n', case when r like 'error=22023%' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.try(u_pa, 'platform_administrator', 'select public.platform_organizations(null,null,null,null,''name'',''asc'',1000,0)');
  report := report || format(E'%s  oversized page rejected (%s)\n', case when r like 'error=22023%' then 'PASS' else 'FAIL' end, r);
  perform pg_temp.as_role(u_pa, 'platform_administrator');
  set local role authenticated;
  j := public.platform_organizations('%');
  reset role;
  report := report || format(E'%s  percent sign in search is not a wildcard (%s rows)\n', case when (j->>'total')::int = base_orgs + 3 then 'PASS' else 'FAIL' end, j->>'total');

  -- the list exposes counts only, never tenant records
  report := report || format(E'%s  list rows contain no employee, client or site names\n',
    case when (select not bool_or(e::text ilike '%Client%' or e::text ilike '%Site 1%') from jsonb_array_elements(j->'rows') e) then 'PASS' else 'FAIL' end);

  -- ===== detail =====
  perform pg_temp.as_role(u_pa, 'platform_administrator');
  set local role authenticated;
  j := public.platform_organization_detail(ob);
  reset role;
  report := report || format(E'%s  detail shows Bravo ledger: 4 transactions (payment, refund, failed, waiver) (%s)\n', case when jsonb_array_length(j->'transactions') = 4 then 'PASS' else 'FAIL' end, jsonb_array_length(j->'transactions'));
  report := report || format(E'%s  detail excludes other organizations'' transactions\n',
    case when (select bool_and(e->>'reference' is distinct from 'EFT-A') from jsonb_array_elements(j->'transactions') e) then 'PASS' else 'FAIL' end);
  report := report || format(E'%s  detail billing balance for Bravo is 350\n', case when (j->'billing'->0->>'balance')::numeric = 350 then 'PASS' else 'FAIL' end);
  r := pg_temp.try(u_pa, 'platform_administrator', $q$select public.platform_organization_detail('00000000-0000-0000-0000-00000000dead')$q$);
  report := report || format(E'%s  unknown organization is not found (%s)\n', case when r like 'error=P0002%' then 'PASS' else 'FAIL' end, r);

  -- ===== administrative action: suspend / reactivate =====
  select count(*) into v_before from public.audit_log where entity_id = oa and action like 'organization_%';
  r := pg_temp.try(u_pa, 'platform_administrator', format($q$select public.platform_set_organization_status(%L,'suspended','   ')$q$, oa));
  report := report || format(E'%s  suspension without a reason is refused (%s)\n', case when r like 'error=22023%' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.try(u_pa, 'platform_administrator', format($q$select public.platform_set_organization_status(%L,'suspended','Non-payment after 3 reminders')$q$, oa));
  select count(*) into v_after from public.audit_log where entity_id = oa and action = 'organization_suspended' and (after->>'reason') = 'Non-payment after 3 reminders' and actor_profile_id = u_pa;
  report := report || format(E'%s  suspension succeeds and is audited with actor and reason (%s, %s audit row)\n', case when r='ok' and v_after = 1 then 'PASS' else 'FAIL' end, r, v_after);
  select count(*) into n from public.profiles where tenant_id = oa;
  report := report || format(E'%s  suspension deletes no data (users %s, sites %s)\n', case when n = 2 and (select count(*) from public.sites where tenant_id = oa) = 2 then 'PASS' else 'FAIL' end, n, (select count(*) from public.sites where tenant_id = oa));
  r := pg_temp.try(u_pa, 'platform_administrator', format($q$select public.platform_set_organization_status(%L,'active','Payment received')$q$, oa));
  select count(*) into v_after from public.audit_log where entity_id = oa and action = 'organization_reactivated' and actor_profile_id = u_pa;
  report := report || format(E'%s  reactivation succeeds and is audited (%s, %s audit row)\n', case when r='ok' and v_after = 1 then 'PASS' else 'FAIL' end, r, v_after);
  r := pg_temp.try(u_pa, 'platform_administrator', format($q$select public.platform_set_organization_status(%L,'suspended','pending org should not be suspendable')$q$, oc));
  report := report || format(E'%s  a pending organization cannot be suspended (%s)\n', case when r like 'error=22023%' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.try(u_pa, 'platform_administrator', format($q$select public.platform_set_organization_status(%L,'deleted','whatever reason')$q$, oa));
  report := report || format(E'%s  there is no way to delete through this action (%s)\n', case when r like 'error=22023%' then 'PASS' else 'FAIL' end, r);
  select count(*) into v_before from public.audit_log where entity_id = ob;
  r := pg_temp.try(u_pa, 'platform_administrator', format($q$select public.platform_set_organization_status(%L,'active','same status again')$q$, ob));
  select count(*) into v_after from public.audit_log where entity_id = ob;
  report := report || format(E'%s  repeating the current status is a no-op with no audit noise (%s)\n', case when r='ok' and v_after = v_before then 'PASS' else 'FAIL' end, r);

  -- ledger preserved
  select count(*) into n from public.subscription_transactions;
  report := report || format(E'%s  ledger rows untouched by organization actions (%s)\n', case when n = 5 then 'PASS' else 'FAIL' end, n);

  select count(*) filter (where l like 'PASS%'), count(*) filter (where l like 'FAIL%')
    into pass_n, fail_n from unnest(string_to_array(trim(both E'\n' from report), E'\n')) as l;
  raise exception E'SCOPE_TEST_REPORT\n%\nSUMMARY: % passed, % failed\n', report, pass_n, fail_n;
end
$c$;
