-- Admin notification delivery status (migration 20261210170000). Always rolled back.
do $c$
declare
  orgA constant uuid := 'e3000000-0000-0000-0000-0000000000a1';
  orgB constant uuid := 'e3000000-0000-0000-0000-0000000000b1';
  admA constant uuid := 'e3000000-0000-0000-0000-000000000101';
  empA constant uuid := 'e3000000-0000-0000-0000-000000000102';
  hrA  constant uuid := 'e3000000-0000-0000-0000-000000000103';
  admB constant uuid := 'e3000000-0000-0000-0000-000000000201';
  nA uuid; nB uuid;
  report text := ''; pass_n int; fail_n int; n int; r text; leaked boolean;
begin
  execute $h$
    create function pg_temp.act(p_sub uuid, p_role text, p_sql text) returns text language plpgsql as $f$
    begin
      perform set_config('request.jwt.claims', jsonb_build_object('sub', p_sub, 'role', 'authenticated',
        'app_metadata', jsonb_build_object('role', p_role))::text, true);
      set local role authenticated;
      begin execute p_sql; reset role; return 'ok';
      exception when others then reset role; return 'error=' || sqlstate || ' ' || left(sqlerrm, 60); end;
    end $f$;
  $h$;
  insert into public.organizations (id, name, status) values (orgA, 'Org A', 'active'), (orgB, 'Org B', 'active');
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', v.t || '@ds-test.invalid', 'x', now(), '{}', '{}', now(), now()
    from (values (admA,'admA'),(empA,'empA'),(hrA,'hrA'),(admB,'admB')) v(id,t);
  insert into public.profiles (id, tenant_id, first_name, last_name, email, role, status) values
    (admA, orgA, 'Ada', 'Admin', 'adma@ds-test.invalid', 'organization_administrator', 'active'),
    (empA, orgA, 'Eve', 'Employee', 'empa@ds-test.invalid', 'employee', 'active'),
    (hrA,  orgA, 'Hal', 'Hr', 'hra@ds-test.invalid', 'hr_user', 'active'),
    (admB, orgB, 'Bob', 'Admin', 'admb@ds-test.invalid', 'organization_administrator', 'active');

  insert into public.notifications (tenant_id, recipient_profile_id, type, title, body) values (orgA, empA, 'task_assigned', 'A task', 'body') returning id into nA;
  insert into public.notifications (tenant_id, recipient_profile_id, type, title, body) values (orgB, admB, 'task_assigned', 'B task', 'body') returning id into nB;
  delete from public.notification_deliveries;
  insert into public.notification_deliveries (notification_id, recipient_profile_id, channel, destination, status, attempts, error) values
    (nA, empA, 'sms', '+27821234567', 'dead_letter', 1, 'twilio_400: invalid To number +27821234567'),
    (nA, empA, 'email', 'empa@ds-test.invalid', 'sent', 1, null),
    (nB, admB, 'email', 'admb@ds-test.invalid', 'pending', 0, null);

  -- 1 org admin sees only own org's rows
  perform set_config('request.jwt.claims', jsonb_build_object('sub', admA, 'role', 'authenticated', 'app_metadata', jsonb_build_object('role','organization_administrator'))::text, true);
  set local role authenticated;
  select count(*) into n from public.admin_notification_delivery_status();
  reset role;
  report := report || format(E'%s  org admin sees own org deliveries only (%s rows, expect 2)\n', case when n=2 then 'PASS' else 'FAIL' end, n);

  -- 2 the other org's admin sees only theirs
  perform set_config('request.jwt.claims', jsonb_build_object('sub', admB, 'role', 'authenticated', 'app_metadata', jsonb_build_object('role','organization_administrator'))::text, true);
  set local role authenticated;
  select count(*) into n from public.admin_notification_delivery_status();
  reset role;
  report := report || format(E'%s  other org admin sees only their own (%s row, expect 1)\n', case when n=1 then 'PASS' else 'FAIL' end, n);

  -- 3 status filter
  perform set_config('request.jwt.claims', jsonb_build_object('sub', admA, 'role', 'authenticated', 'app_metadata', jsonb_build_object('role','organization_administrator'))::text, true);
  set local role authenticated;
  select count(*) into n from public.admin_notification_delivery_status('dead_letter');
  reset role;
  report := report || format(E'%s  status filter works (%s dead_letter, expect 1)\n', case when n=1 then 'PASS' else 'FAIL' end, n);

  -- 4 destinations and provider text never leak
  perform set_config('request.jwt.claims', jsonb_build_object('sub', admA, 'role', 'authenticated', 'app_metadata', jsonb_build_object('role','organization_administrator'))::text, true);
  set local role authenticated;
  select bool_or(t::text like '%27821234567%' or t::text like '%ds-test.invalid%' or t::text like '%invalid To%'),
         bool_or(error_code = 'twilio_400')
    into leaked, r from public.admin_notification_delivery_status() t;
  reset role;
  report := report || format(E'%s  no phone/email/provider text in output; error reduced to code (leaked=%s)\n', case when leaked is false and r = 'true' then 'PASS' else 'FAIL' end, leaked);

  -- 5 non-org-wide roles are refused
  r := pg_temp.act(empA, 'employee', 'select * from public.admin_notification_delivery_status()');
  report := report || format(E'%s  employee refused (%s)\n', case when r like 'error=42501%' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.act(hrA, 'hr_user', 'select * from public.admin_notification_delivery_status()');
  report := report || format(E'%s  hr_user refused (%s)\n', case when r like 'error=42501%' then 'PASS' else 'FAIL' end, r);

  -- 6 anon cannot execute
  report := report || format(E'%s  anon has no execute privilege\n', case when not has_function_privilege('anon','public.admin_notification_delivery_status(text,integer)','execute') then 'PASS' else 'FAIL' end);

  -- 7 input validation
  r := pg_temp.act(admA, 'organization_administrator', $q$select * from public.admin_notification_delivery_status('bogus')$q$);
  report := report || format(E'%s  bad status rejected (%s)\n', case when r like 'error=22023%' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.act(admA, 'organization_administrator', $q$select * from public.admin_notification_delivery_status(null, 100000)$q$);
  report := report || format(E'%s  oversized limit rejected (%s)\n', case when r like 'error=22023%' then 'PASS' else 'FAIL' end, r);

  select count(*) filter (where l like 'PASS%'), count(*) filter (where l like 'FAIL%')
    into pass_n, fail_n from unnest(string_to_array(trim(both E'\n' from report), E'\n')) as l;
  raise exception E'SCOPE_TEST_REPORT\n%\nSUMMARY: % passed, % failed\n', report, pass_n, fail_n;
end
$c$;
