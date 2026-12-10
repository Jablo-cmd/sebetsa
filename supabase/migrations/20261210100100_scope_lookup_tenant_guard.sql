-- The site-lookup helpers added by 20261210100000 are SECURITY DEFINER and must
-- stay executable by signed-in users (RLS policies call them), which also makes
-- them callable through the REST API. Without a tenant filter, a user from one
-- organisation who knew a record id could read that record's site id in another.
-- Constrain every lookup to the caller's own tenant.

create or replace function public.task_site(p_task_id uuid)
returns uuid language sql stable security definer set search_path = public
as $$ select site_id from public.tasks where id = p_task_id and tenant_id = public.current_tenant_id() $$;

create or replace function public.attendance_record_site(p_record_id uuid)
returns uuid language sql stable security definer set search_path = public
as $$ select site_id from public.attendance_records where id = p_record_id and tenant_id = public.current_tenant_id() $$;

create or replace function public.shift_site(p_shift_id uuid)
returns uuid language sql stable security definer set search_path = public
as $$ select site_id from public.shifts where id = p_shift_id and tenant_id = public.current_tenant_id() $$;

create or replace function public.incident_site(p_incident_id uuid)
returns uuid language sql stable security definer set search_path = public
as $$ select site_id from public.incidents where id = p_incident_id and tenant_id = public.current_tenant_id() $$;

create or replace function public.incident_action_site(p_action_id uuid)
returns uuid language sql stable security definer set search_path = public
as $$
  select i.site_id
    from public.incident_actions a
    join public.incidents i on i.id = a.incident_id
   where a.id = p_action_id
     and a.tenant_id = public.current_tenant_id()
     and i.tenant_id = public.current_tenant_id()
$$;
