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

do $$
declare
  anon_tables integer;
  anon_functions integer;
begin
  select count(*) into anon_tables
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public'
    and c.relkind in ('r', 'v', 'm', 'p')
    and (has_table_privilege('anon', c.oid, 'SELECT')
      or has_table_privilege('anon', c.oid, 'INSERT')
      or has_table_privilege('anon', c.oid, 'UPDATE')
      or has_table_privilege('anon', c.oid, 'DELETE'));

  select count(*) into anon_functions
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.prokind = 'f'
    and has_function_privilege('anon', p.oid, 'EXECUTE');

  call test_util.record(
    'anon holds no privileges on public tables',
    anon_tables = 0,
    format('%s public relations grant anon access', anon_tables)
  );
  call test_util.record(
    'anon cannot execute public functions',
    anon_functions = 0,
    format('%s public functions executable by anon', anon_functions)
  );
end $$;

do $$
declare
  unrestricted integer;
begin
  select count(*) into unrestricted
  from storage.buckets
  where id in ('employee-documents', 'compliance-evidence', 'contract-documents')
    and (file_size_limit is null or allowed_mime_types is null);

  call test_util.record(
    'document storage buckets enforce size and type limits',
    unrestricted = 0,
    format('%s document buckets without limits', unrestricted)
  );
end $$;
