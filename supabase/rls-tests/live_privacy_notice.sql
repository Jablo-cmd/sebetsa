-- Privacy notice acceptances (migration 20261210190000). Always rolled back.
do $c$
declare
  org1 constant uuid := 'e5000000-0000-0000-0000-0000000000a1';
  u1 constant uuid := 'e5000000-0000-0000-0000-000000000101';
  u2 constant uuid := 'e5000000-0000-0000-0000-000000000102';
  report text := ''; pass_n int; fail_n int; n int; r text;
begin
  execute $h$
    create function pg_temp.act(p_sub uuid, p_sql text) returns text language plpgsql as $f$
    begin
      perform set_config('request.jwt.claims', jsonb_build_object('sub', p_sub, 'role', 'authenticated',
        'app_metadata', jsonb_build_object('role', 'employee'))::text, true);
      set local role authenticated;
      begin execute p_sql; reset role; return 'ok';
      exception when others then reset role; return 'error=' || sqlstate || ' ' || left(sqlerrm, 70); end;
    end $f$;
  $h$;
  insert into public.organizations (id, name, status) values (org1, 'Privacy Test', 'active');
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', v.t || '@pn-test.invalid', 'x', now(), '{}', '{}', now(), now()
    from (values (u1,'u1'),(u2,'u2')) v(id,t);
  insert into public.profiles (id, tenant_id, first_name, last_name, email, role, status)
  select v.id, org1, 'P', v.t, v.t || '@pn-test.invalid', 'employee', 'active' from (values (u1,'u1'),(u2,'u2')) v(id,t);

  r := pg_temp.act(u1, $q$select public.accept_privacy_notice('2026-12-draft')$q$);
  select count(*) into n from public.privacy_notice_acceptances where profile_id = u1 and notice_version = '2026-12-draft';
  report := report || format(E'%s  user records acceptance for themselves (%s, %s row)\n', case when r='ok' and n=1 then 'PASS' else 'FAIL' end, r, n);

  r := pg_temp.act(u1, $q$select public.accept_privacy_notice('2026-12-draft')$q$);
  select count(*) into n from public.privacy_notice_acceptances where profile_id = u1;
  report := report || format(E'%s  repeating is idempotent (%s rows)\n', case when r='ok' and n=1 then 'PASS' else 'FAIL' end, n);

  r := pg_temp.act(u1, $q$select public.accept_privacy_notice('v2')$q$);
  select count(*) into n from public.privacy_notice_acceptances where profile_id = u1;
  report := report || format(E'%s  a new version adds a new row (%s rows)\n', case when n=2 then 'PASS' else 'FAIL' end, n);

  r := pg_temp.act(u1, format($q$insert into public.privacy_notice_acceptances (profile_id, notice_version) values (%L, 'x')$q$, u2));
  report := report || format(E'%s  client cannot insert directly (%s)\n', case when r like 'error=42501%' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.act(u1, $q$update public.privacy_notice_acceptances set notice_version = 'z'$q$);
  report := report || format(E'%s  client cannot update (%s)\n', case when r like 'error=42501%' then 'PASS' else 'FAIL' end, r);
  r := pg_temp.act(u1, $q$delete from public.privacy_notice_acceptances$q$);
  report := report || format(E'%s  client cannot delete (%s)\n', case when r like 'error=42501%' then 'PASS' else 'FAIL' end, r);

  begin
    update public.privacy_notice_acceptances set notice_version = 'z';
    report := report || E'FAIL  owner update allowed\n';
  exception when others then
    report := report || format(E'PASS  owner update blocked by trigger (%s)\n', left(sqlerrm, 40));
  end;

  perform set_config('request.jwt.claims', jsonb_build_object('sub', u2, 'role', 'authenticated', 'app_metadata', jsonb_build_object('role','employee'))::text, true);
  set local role authenticated;
  select count(*) into n from public.privacy_notice_acceptances;
  reset role;
  report := report || format(E'%s  another user sees none of u1''s acceptances (%s)\n', case when n=0 then 'PASS' else 'FAIL' end, n);

  r := pg_temp.act(u1, $q$select public.accept_privacy_notice('')$q$);
  report := report || format(E'%s  blank version rejected (%s)\n', case when r like 'error=22023%' then 'PASS' else 'FAIL' end, r);

  report := report || format(E'%s  anon cannot execute accept_privacy_notice\n', case when not has_function_privilege('anon','public.accept_privacy_notice(text)','execute') then 'PASS' else 'FAIL' end);

  delete from public.profiles where id = u1;
  select count(*) into n from public.privacy_notice_acceptances where profile_id = u1;
  report := report || format(E'%s  profile deletion cascades acceptances (%s left)\n', case when n=0 then 'PASS' else 'FAIL' end, n);

  select count(*) filter (where l like 'PASS%'), count(*) filter (where l like 'FAIL%')
    into pass_n, fail_n from unnest(string_to_array(trim(both E'\n' from report), E'\n')) as l;
  raise exception E'SCOPE_TEST_REPORT\n%\nSUMMARY: % passed, % failed\n', report, pass_n, fail_n;
end
$c$;
