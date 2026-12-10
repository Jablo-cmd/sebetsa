-- Notification consent log test (migration 20261210160000). Always rolled back.
do $c$
declare
  org1 constant uuid := 'e2000000-0000-0000-0000-0000000000a1';
  u1 constant uuid := 'e2000000-0000-0000-0000-000000000101';
  u2 constant uuid := 'e2000000-0000-0000-0000-000000000102';
  report text := ''; pass_n int; fail_n int; n int; r text;
begin
  execute $h$
    create function pg_temp.act(p_sub uuid, p_sql text) returns text language plpgsql as $f$
    begin
      perform set_config('request.jwt.claims', jsonb_build_object('sub', p_sub, 'role', 'authenticated',
        'app_metadata', jsonb_build_object('role', 'employee'))::text, true);
      set local role authenticated;
      begin execute p_sql; reset role; return 'ok';
      exception when others then reset role; return 'error=' || sqlstate || ' ' || left(sqlerrm, 80); end;
    end $f$;
  $h$;
  insert into public.organizations (id, name, status) values (org1, 'Consent Test', 'active');
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', v.t || '@consent-test.invalid', 'x', now(), '{"role":"employee"}', '{}', now(), now()
    from (values (u1,'u1'),(u2,'u2')) v(id,t);
  insert into public.profiles (id, tenant_id, first_name, last_name, email, role, status)
  select v.id, org1, 'C', v.t, v.t || '@consent-test.invalid', 'employee', 'active' from (values (u1,'u1'),(u2,'u2')) v(id,t);

  -- 1 opting in through the app path logs the change with the actor
  r := pg_temp.act(u1, format($q$insert into public.notification_preferences (profile_id, email_enabled, sms_enabled) values (%L, true, false)$q$, u1));
  select count(*) into n from public.notification_consent_log where profile_id = u1 and channel = 'email' and enabled and changed_by = u1;
  report := report || format(E'%s  first opt-in (email) is logged with the actor (%s, %s row)\n', case when r='ok' and n=1 then 'PASS' else 'FAIL' end, r, n);

  -- 2 disabled channels on first save are not logged
  select count(*) into n from public.notification_consent_log where profile_id = u1 and channel = 'sms';
  report := report || format(E'%s  channels left off are not logged (%s)\n', case when n=0 then 'PASS' else 'FAIL' end, n);

  -- 3 changing a channel logs only the change
  r := pg_temp.act(u1, format($q$update public.notification_preferences set email_enabled = false, whatsapp_enabled = true where profile_id = %L$q$, u1));
  select count(*) into n from public.notification_consent_log where profile_id = u1;
  report := report || format(E'%s  opt-out of email + opt-in to whatsapp add 2 rows (total %s)\n', case when r='ok' and n=3 then 'PASS' else 'FAIL' end, n);

  -- 4 changing only quiet hours logs nothing
  r := pg_temp.act(u1, format($q$update public.notification_preferences set quiet_hours_start = '22:00', quiet_hours_end = '06:00' where profile_id = %L$q$, u1));
  select count(*) into n from public.notification_consent_log where profile_id = u1;
  report := report || format(E'%s  quiet-hours edit does not log consent (total %s)\n', case when n=3 then 'PASS' else 'FAIL' end, n);

  -- 5 a client cannot write, edit or delete the log
  r := pg_temp.act(u1, format($q$insert into public.notification_consent_log (profile_id, channel, enabled) values (%L, 'sms', true)$q$, u1));
  report := report || format(E'%s  client cannot insert into the log (%s)\n', case when r like 'error=42501%' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.act(u1, $q$update public.notification_consent_log set enabled = false$q$);
  report := report || format(E'%s  client cannot update the log (%s)\n', case when r like 'error=42501%' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.act(u1, $q$delete from public.notification_consent_log$q$);
  report := report || format(E'%s  client cannot delete from the log (%s)\n', case when r like 'error=42501%' then 'PASS' else 'FAIL' end, r);

  -- 6 even the table owner cannot edit history
  begin
    update public.notification_consent_log set enabled = not enabled where profile_id = u1;
    report := report || E'FAIL  owner update of the log was allowed\n';
  exception when others then
    report := report || format(E'PASS  owner update is blocked by trigger (%s)\n', left(sqlerrm, 40));
  end;

  -- 7 users see only their own history
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u2, 'role', 'authenticated', 'app_metadata', jsonb_build_object('role','employee'))::text, true);
  set local role authenticated;
  select count(*) into n from public.notification_consent_log;
  reset role;
  report := report || format(E'%s  another user sees none of u1''s history (%s rows)\n', case when n=0 then 'PASS' else 'FAIL' end, n);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u1, 'role', 'authenticated', 'app_metadata', jsonb_build_object('role','employee'))::text, true);
  set local role authenticated;
  select count(*) into n from public.notification_consent_log;
  reset role;
  report := report || format(E'%s  u1 sees own history (%s rows)\n', case when n=3 then 'PASS' else 'FAIL' end, n);

  -- 8 trigger function is not callable by clients
  report := report || format(E'%s  log function not executable by anon/authenticated\n',
    case when not has_function_privilege('authenticated','public.log_notification_consent()','execute')
              and not has_function_privilege('anon','public.log_notification_consent()','execute') then 'PASS' else 'FAIL' end);

  -- 9 deleting a profile still works (cascade removes its history)
  delete from public.notification_preferences where profile_id = u1;
  begin
    delete from public.profiles where id = u1;
    select count(*) into n from public.notification_consent_log where profile_id = u1;
    report := report || format(E'%s  profile deletion cascades its consent history (%s left)\n', case when n=0 then 'PASS' else 'FAIL' end, n);
  exception when others then
    report := report || format(E'FAIL  profile deletion blocked: %s\n', left(sqlerrm, 80));
  end;

  select count(*) filter (where l like 'PASS%'), count(*) filter (where l like 'FAIL%')
    into pass_n, fail_n from unnest(string_to_array(trim(both E'\n' from report), E'\n')) as l;
  raise exception E'SCOPE_TEST_REPORT\n%\nSUMMARY: % passed, % failed\n', report, pass_n, fail_n;
end
$c$;
