-- Notification enqueue test (migration 20261210140000). One always-rolled-back
-- DO block; the report rides in the exception. Nothing is sent: this only
-- checks which outbox rows the trigger creates.
do $enq$
declare
  org1 constant uuid := 'e1000000-0000-0000-0000-0000000000a1';
  u_none constant uuid := 'e1000000-0000-0000-0000-000000000101'; -- no preferences row
  u_off  constant uuid := 'e1000000-0000-0000-0000-000000000102'; -- row, all false
  u_all  constant uuid := 'e1000000-0000-0000-0000-000000000103'; -- all channels on
  u_nop  constant uuid := 'e1000000-0000-0000-0000-000000000104'; -- sms on, no phone
  u_q    constant uuid := 'e1000000-0000-0000-0000-000000000105'; -- quiet hours covering now
  u_qw   constant uuid := 'e1000000-0000-0000-0000-000000000106'; -- quiet window not covering now
  report text := '';
  pass_n int; fail_n int;
  n int; nid uuid; sched timestamptz; local_t time;
  tz constant text := 'Africa/Johannesburg';
  procedure_note text;
begin
  insert into public.organizations (id, name, status) values (org1, 'Enqueue Test', 'active');
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', v.tag || '@enq-test.invalid', 'x', now(),
         jsonb_build_object('role', 'employee'), '{}', now(), now()
    from (values (u_none,'none'),(u_off,'off'),(u_all,'all'),(u_nop,'nop'),(u_q,'q'),(u_qw,'qw')) v(id, tag);
  insert into public.profiles (id, tenant_id, first_name, last_name, email, phone, role, status)
  select v.id, org1, 'E', v.tag, v.tag || '@enq-test.invalid', v.phone, 'employee', 'active'
    from (values (u_none,'none','+27110000001'),(u_off,'off','+27110000002'),(u_all,'all','+27110000003'),
                 (u_nop,'nop',null),(u_q,'q','+27110000005'),(u_qw,'qw','+27110000006')) v(id, tag, phone);

  local_t := (now() at time zone tz)::time;
  insert into public.notification_preferences (profile_id, email_enabled, sms_enabled, whatsapp_enabled, quiet_hours_start, quiet_hours_end) values
    (u_off, false, false, false, null, null),
    (u_all, true, true, true, null, null),
    (u_nop, false, true, false, null, null),
    (u_q, true, false, false, (local_t - interval '1 hour')::time, (local_t + interval '1 hour')::time),
    (u_qw, true, false, false, (local_t + interval '2 hours')::time, (local_t + interval '3 hours')::time);

  -- 1 no preferences row -> in-app only
  nid := (public.create_notification(u_none, 't', 'T', 'B', org1)).id;
  select count(*) into n from public.notification_deliveries where notification_id = nid;
  report := report || format(E'%s  no preferences row: no deliveries (%s)\n', case when n = 0 then 'PASS' else 'FAIL' end, n);

  -- 2 all channels off -> none
  nid := (public.create_notification(u_off, 't', 'T', 'B', org1)).id;
  select count(*) into n from public.notification_deliveries where notification_id = nid;
  report := report || format(E'%s  all channels off: no deliveries (%s)\n', case when n = 0 then 'PASS' else 'FAIL' end, n);

  -- 3 all on -> three rows, destinations from profile, due now
  nid := (public.create_notification(u_all, 't', 'T', 'B', org1)).id;
  select count(*) into n from public.notification_deliveries where notification_id = nid and status = 'pending'
    and ((channel = 'email' and destination = 'all@enq-test.invalid') or (channel in ('sms','whatsapp') and destination = '+27110000003'))
    and scheduled_for <= now();
  report := report || format(E'%s  all channels on: email+sms+whatsapp rows with profile destinations, due now (%s of 3)\n', case when n = 3 then 'PASS' else 'FAIL' end, n);

  -- 4 sms enabled but no phone -> no row
  nid := (public.create_notification(u_nop, 't', 'T', 'B', org1)).id;
  select count(*) into n from public.notification_deliveries where notification_id = nid;
  report := report || format(E'%s  sms enabled without a phone number: no delivery (%s)\n', case when n = 0 then 'PASS' else 'FAIL' end, n);

  -- 5 inside quiet hours -> deferred to end of window, not dropped
  nid := (public.create_notification(u_q, 't', 'T', 'B', org1)).id;
  select scheduled_for into sched from public.notification_deliveries where notification_id = nid;
  report := report || format(E'%s  inside quiet hours: deferred, not dropped (scheduled %s, now %s)\n',
    case when sched is not null and sched > now() + interval '30 minutes' and sched <= now() + interval '2 hours' then 'PASS' else 'FAIL' end, sched, now());

  -- 6 outside quiet window -> immediate
  nid := (public.create_notification(u_qw, 't', 'T', 'B', org1)).id;
  select scheduled_for into sched from public.notification_deliveries where notification_id = nid;
  report := report || format(E'%s  outside quiet hours: immediate\n', case when sched is not null and sched <= now() then 'PASS' else 'FAIL' end);

  -- 7 idempotent: re-running the trigger function body for the same notification adds nothing
  select count(*) into n from public.notification_deliveries where notification_id = (select id from public.notifications where recipient_profile_id = u_all limit 1);
  begin
    insert into public.notification_deliveries (notification_id, recipient_profile_id, channel, destination)
    select notification_id, recipient_profile_id, channel, destination from public.notification_deliveries
     where notification_id = (select id from public.notifications where recipient_profile_id = u_all limit 1) and channel = 'email';
    report := report || E'FAIL  duplicate delivery for same notification/channel was accepted\n';
  exception when unique_violation then
    report := report || E'PASS  duplicate (notification, channel) delivery is rejected by unique index\n';
  end;

  -- 8 trigger function is not callable by clients
  report := report || format(E'%s  enqueue function not executable by anon/authenticated\n',
    case when not has_function_privilege('authenticated', 'public.enqueue_notification_deliveries()', 'execute')
              and not has_function_privilege('anon', 'public.enqueue_notification_deliveries()', 'execute') then 'PASS' else 'FAIL' end);

  -- 9 recipient sees only their own deliveries (RLS)
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u_all, 'role', 'authenticated', 'app_metadata', jsonb_build_object('role','employee'))::text, true);
  set local role authenticated;
  select count(*) into n from public.notification_deliveries;
  reset role;
  report := report || format(E'%s  recipient sees only own deliveries (%s rows, all for them)\n',
    case when n = 3 then 'PASS' else 'FAIL' end, n);

  select count(*) filter (where l like 'PASS%'), count(*) filter (where l like 'FAIL%')
    into pass_n, fail_n from unnest(string_to_array(trim(both E'\n' from report), E'\n')) as l;
  raise exception E'SCOPE_TEST_REPORT\n%\nSUMMARY: % passed, % failed\n', report, pass_n, fail_n;
end
$enq$;
