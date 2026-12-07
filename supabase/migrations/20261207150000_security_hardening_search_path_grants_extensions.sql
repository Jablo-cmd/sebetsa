-- Sebetsa security hardening — findings from the Supabase security advisor
-- run against the first live project.
--
-- 1. function_search_path_mutable: every public function now pins
--    search_path, so a caller cannot shadow objects via their own search_path.
-- 2. anon_security_definer_function_executable: SECURITY DEFINER functions
--    were callable by `anon` through /rest/v1/rpc/. Nothing in the product
--    calls any RPC unauthenticated, so EXECUTE is revoked from PUBLIC and
--    anon on all of them. Trigger functions are never meant to be RPCs, so
--    they are also revoked from `authenticated`. Every other function keeps
--    its current `authenticated` access (re-granted explicitly, so nothing
--    that previously relied on the implicit PUBLIC grant — RLS helper
--    functions, RPCs — loses access).
-- 3. extension_in_public: btree_gist moves to the `extensions` schema. The
--    shifts exclusion constraint resolves operators by OID, so it is unaffected.
-- 4. admin_create_user calls pgcrypto (gen_random_bytes, crypt, gen_salt).
--    On Supabase, pgcrypto lives in `extensions`, which was not on the
--    function's search_path, so the function failed there with
--    "function gen_random_bytes(integer) does not exist". `extensions` is
--    added to its search_path. (Harmless on plain Postgres, where the
--    schema may not exist.)

create schema if not exists extensions;

alter extension btree_gist set schema extensions;

do $$
declare
  fn record;
  v_authenticated_could_execute boolean;
begin
  for fn in
    select p.oid,
           p.oid::regprocedure as signature,
           p.prosecdef,
           (p.prorettype = 'trigger'::regtype) as is_trigger,
           (p.proconfig is null) as search_path_unset
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.prokind in ('f', 'p')
       and not exists (
         select 1 from pg_depend d
          where d.objid = p.oid and d.deptype = 'e'
       )
  loop
    if fn.search_path_unset then
      execute format('alter function %s set search_path = public', fn.signature);
    end if;

    if fn.prosecdef then
      v_authenticated_could_execute := has_function_privilege('authenticated', fn.oid, 'execute');

      execute format('revoke execute on function %s from public, anon', fn.signature);

      if fn.is_trigger then
        execute format('revoke execute on function %s from authenticated', fn.signature);
      elsif v_authenticated_could_execute then
        execute format('grant execute on function %s to authenticated', fn.signature);
      end if;
    end if;
  end loop;
end;
$$;

alter function public.admin_create_user(text, text, text, text, public.user_role, uuid)
  set search_path = public, auth, extensions;
