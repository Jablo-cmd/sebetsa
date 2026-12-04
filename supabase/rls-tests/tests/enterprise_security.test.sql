-- Sebetsa enterprise security regression tests.
-- These are catalog-level invariants and require no customer/demo data.

do $$
declare
  missing_rls integer;
  missing_force integer;
begin
  select count(*) into missing_rls
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public'
    and c.relkind = 'r'
    and not c.relrowsecurity;

  select count(*) into missing_force
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public'
    and c.relkind = 'r'
    and not c.relforcerowsecurity;

  call test_util.record(
    'all public tables enable RLS',
    missing_rls = 0,
    format('%s public tables without RLS', missing_rls)
  );

  call test_util.record(
    'all public tables force RLS',
    missing_force = 0,
    format('%s public tables without FORCE RLS', missing_force)
  );
end $$;

do $$
declare
  has_policy boolean;
begin
  select exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'notification_deliveries'
  ) into has_policy;

  call test_util.record(
    'notification delivery table has RLS policy',
    has_policy,
    'notification_deliveries must remain tenant/user protected'
  );
end $$;

do $$
declare
  anon_exec boolean;
  authenticated_exec boolean;
begin
  select has_function_privilege('anon', 'public.claim_notification_deliveries(integer,text,integer)', 'EXECUTE')
    into anon_exec;
  select has_function_privilege('authenticated', 'public.claim_notification_deliveries(integer,text,integer)', 'EXECUTE')
    into authenticated_exec;

  call test_util.record(
    'notification claim RPC is not executable by anon',
    not anon_exec
  );
  call test_util.record(
    'notification claim RPC is not executable by authenticated',
    not authenticated_exec
  );
end $$;

do $$
declare
  storage_bucket boolean;
begin
  select to_regclass('storage.buckets') is not null into storage_bucket;
  call test_util.record(
    'employee document storage contract exists',
    storage_bucket,
    'storage bucket stub must exist before employee document migrations'
  );
end $$;

-- No application function may be executable by anon. Supabase grants EXECUTE
-- on new public functions to anon/authenticated by default (the harness
-- reproduces this), and `revoke ... from public` does not remove it. Trigger
-- functions are exempt (they cannot be called directly) as are functions that
-- belong to extensions.
do $$
declare
  offenders text;
begin
  select string_agg(p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')', ', ' order by p.proname)
    into offenders
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.prokind in ('f', 'p')
    and p.prorettype <> 'trigger'::regtype
    and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
    and has_function_privilege('anon', p.oid, 'EXECUTE');

  call test_util.record(
    'no application function is executable by anon',
    offenders is null,
    coalesce(offenders, '')
  );
end $$;

-- Service-role-only writers must stay unreachable from the API roles.
do $$
declare
  offenders text;
begin
  select string_agg(p.proname, ', ' order by p.proname) into offenders
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname in ('write_audit_log', 'create_notification', 'seed_default_leave_types', 'claim_notification_deliveries')
    and (has_function_privilege('anon', p.oid, 'EXECUTE') or has_function_privilege('authenticated', p.oid, 'EXECUTE'));

  call test_util.record(
    'service-role-only functions are not executable by anon/authenticated',
    offenders is null,
    coalesce(offenders, '')
  );
end $$;

-- Every SECURITY DEFINER function must pin its search_path.
do $$
declare
  offenders text;
begin
  select string_agg(p.proname, ', ' order by p.proname) into offenders
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.prosecdef
    and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%');

  call test_util.record(
    'every SECURITY DEFINER function pins search_path',
    offenders is null,
    coalesce(offenders, '')
  );
end $$;

-- The employee-documents storage policy must defer to the metadata table's
-- RLS (medical/disciplinary visibility), not re-implement a wider rule.
do $$
declare
  qual_text text;
begin
  select qual into qual_text
  from pg_policies
  where schemaname = 'storage' and tablename = 'objects' and policyname = 'employee_documents_storage_select';

  call test_util.record(
    'employee-documents storage SELECT policy defers to employee_documents RLS',
    qual_text like '%employee_documents%',
    'policy must reference public.employee_documents'
  );
end $$;

-- A deactivated profile must be able to stop being authorized: the status
-- sync trigger must exist.
do $$
declare
  has_trigger boolean;
begin
  select exists (
    select 1 from pg_trigger t
    join pg_class c on c.oid = t.tgrelid
    where c.relname = 'profiles' and t.tgname = 'profiles_sync_status_to_auth' and not t.tgisinternal
  ) into has_trigger;

  call test_util.record(
    'profile status changes are synced to auth (ban + session revoke)',
    has_trigger,
    'trigger profiles_sync_status_to_auth missing'
  );
end $$;
