-- Defense in depth: the anon role must hold no privileges on application objects.
--
-- Supabase grants anon (and authenticated) full table privileges on every table
-- created in `public`, and Postgres grants EXECUTE on every new function to
-- PUBLIC (which includes anon). Row Level Security (forced on every table)
-- currently stops anonymous requests, but a single mistaken policy or a future
-- object created without care would expose data to anyone holding the public anon
-- key. The web app never makes an unauthenticated data request (sign-in, password
-- reset and activation go through the Auth API only), so anon needs nothing here.
--
-- `authenticated` and `service_role` keep exactly the access they have today.

revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;

-- Functions: revoke the implicit PUBLIC grant and the explicit anon grant, then
-- restore EXECUTE only for authenticated/service_role where they hold it now.
-- (Functions deliberately closed to authenticated, such as the audit and
-- notification writers, stay closed.)
do $$
declare
  f record;
begin
  for f in
    select p.oid,
           p.oid::regprocedure as sig,
           has_function_privilege('authenticated', p.oid, 'execute') as auth_ok,
           has_function_privilege('service_role', p.oid, 'execute') as svc_ok
      from pg_proc p
     where p.pronamespace = 'public'::regnamespace
       and p.prokind in ('f', 'p')
  loop
    execute format('revoke all on function %s from public, anon', f.sig);
    if f.auth_ok then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
    if f.svc_ok then
      execute format('grant execute on function %s to service_role', f.sig);
    end if;
  end loop;
end $$;

-- Objects created by later migrations must not re-grant anon or PUBLIC.
alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke all on sequences from anon;
alter default privileges in schema public revoke all on functions from anon;
-- The PUBLIC execute default is global, not per-schema, so this is unscoped.
-- authenticated/service_role keep their separate Supabase default grants.
alter default privileges revoke execute on functions from public;

-- Supabase also defines default privileges under its admin role. Hosted
-- projects may not let the migration role change them; local/test databases may
-- not have the role at all.
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'supabase_admin') then
    begin
      alter default privileges for role supabase_admin in schema public revoke all on tables from anon;
      alter default privileges for role supabase_admin in schema public revoke all on sequences from anon;
      alter default privileges for role supabase_admin in schema public revoke all on functions from anon;
    exception when insufficient_privilege then
      raise notice 'could not alter supabase_admin default privileges; revoke them as supabase_admin if required';
    end;
  end if;
end $$;
