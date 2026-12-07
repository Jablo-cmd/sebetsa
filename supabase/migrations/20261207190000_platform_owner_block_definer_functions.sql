-- Platform owners must not reach tenant data through SECURITY DEFINER functions
-- (which bypass RLS). Prepends a guard to every plpgsql definer function that
-- signed-in users can call, except:
--   platform_overview  (aggregate subscriber/finance figures)
--   admin_create_user  (onboarding a subscriber's first administrator)
do $$
declare
  f record;
  def text;
  guarded text;
begin
  for f in
    select p.oid, p.proname
      from pg_proc p
      join pg_language l on l.oid = p.prolang
     where p.pronamespace = 'public'::regnamespace
       and p.prosecdef
       and p.prokind = 'f'
       and l.lanname = 'plpgsql'
       and has_function_privilege('authenticated', p.oid, 'execute')
       and p.proname not in ('platform_overview', 'admin_create_user')
  loop
    def := pg_get_functiondef(f.oid);
    if def like '%platform owners may not access organization data%' then
      continue;
    end if;
    guarded := regexp_replace(
      def,
      E'(\\n\\s*begin\\s*\\n)',
      E'\\1  if public.is_platform_admin() then\n    raise exception ''platform owners may not access organization data'' using errcode = ''42501'';\n  end if;\n',
      'i');
    if guarded = def then
      raise exception 'could not guard function %', f.proname;
    end if;
    execute guarded;
  end loop;
end $$;

-- SQL-language definer function: block platform owners in the query itself.
create or replace function public.get_leave_affected_shifts(p_leave_request_id uuid)
 returns setof shifts
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select s.*
  from public.shifts s
  join public.leave_requests lr on lr.id = p_leave_request_id
  where not public.is_platform_admin()
    and s.tenant_id = lr.tenant_id
    and s.employee_id = lr.employee_id
    and s.status <> 'cancelled'
    and tstzrange(s.starts_at, s.ends_at) && tstzrange(lr.start_date::timestamptz, (lr.end_date + 1)::timestamptz)
    and (public.can_view_leave_broad(lr.tenant_id) or exists (
      select 1 from public.employees e where e.id = lr.employee_id and e.profile_id = auth.uid()
    ))
$function$;
