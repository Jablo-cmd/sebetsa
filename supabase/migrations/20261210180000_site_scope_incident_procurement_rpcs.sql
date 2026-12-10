-- Site scope for the two self-service RPCs that accepted any site id.
-- report_incident and submit_procurement_request already reject another
-- tenant and (via triggers) cross-tenant site/contract references, but they
-- let any signed-in user attach any site in their own organisation. Now a
-- site may be attached only by org-wide roles, platform admins, or someone
-- whose own scope (assignments, region) includes that site. Omitting the
-- site is still allowed for everyone, so nobody is blocked from reporting.

create or replace function public.report_incident(
  p_tenant_id                uuid,
  p_category                 public.incident_category,
  p_severity                 public.incident_severity,
  p_occurred_at              timestamptz,
  p_description               text,
  p_site_id                  uuid default null,
  p_contract_id              uuid default null
) returns public.incidents
language plpgsql
security definer
set search_path = public
as $$
declare
  v_result public.incidents;
begin
  if p_tenant_id <> public.current_tenant_id() and not public.is_platform_admin() then
    raise exception 'insufficient_privilege: cannot report an incident for another tenant';
  end if;

  if p_site_id is not null and not public.is_platform_admin() and not public.can_manage_site(p_tenant_id, p_site_id)
     and p_site_id not in (select public.my_scope_site_ids()) then
    raise exception 'insufficient_privilege: site is outside your scope';
  end if;

  insert into public.incidents (
    tenant_id, site_id, contract_id, category, severity, occurred_at, description, reported_by, status
  ) values (
    p_tenant_id, p_site_id, p_contract_id, p_category, p_severity, p_occurred_at, p_description, auth.uid(), 'reported'
  )
  returning * into v_result;

  perform public.write_audit_log(p_tenant_id, auth.uid(), 'incident_reported', 'incidents', v_result.id, null, to_jsonb(v_result));

  if p_severity in ('high', 'critical') then
    perform public.create_notification(
      pr.id, 'incident_reported', 'New ' || p_severity || ' severity incident: ' || v_result.reference_number,
      left(p_description, 200), p_tenant_id, 'incidents', v_result.id, null
    )
    from public.profiles pr
    join auth.users u on u.id = pr.id
    where pr.tenant_id = p_tenant_id
      and coalesce(u.raw_app_meta_data ->> 'role', '') in ('organization_administrator', 'operations_manager');
  end if;

  return v_result;
end;
$$;

create or replace function public.submit_procurement_request(
  p_tenant_id       uuid,
  p_item_description text,
  p_quantity        numeric,
  p_site_id         uuid default null,
  p_estimated_cost  numeric default null
) returns public.procurement_requests
language plpgsql
security definer
set search_path = public
as $$
declare
  v_result public.procurement_requests;
begin
  if p_tenant_id <> public.current_tenant_id() and not public.is_platform_admin() then
    raise exception 'insufficient_privilege: cannot submit a procurement request for another tenant';
  end if;

  if p_site_id is not null and not public.is_platform_admin() and not public.can_manage_site(p_tenant_id, p_site_id)
     and p_site_id not in (select public.my_scope_site_ids()) then
    raise exception 'insufficient_privilege: site is outside your scope';
  end if;

  insert into public.procurement_requests (tenant_id, requested_by, site_id, item_description, quantity, estimated_cost, status)
  values (p_tenant_id, auth.uid(), p_site_id, p_item_description, p_quantity, p_estimated_cost, 'submitted')
  returning * into v_result;

  perform public.write_audit_log(p_tenant_id, auth.uid(), 'procurement_request_submitted', 'procurement_requests', v_result.id, null, to_jsonb(v_result));

  return v_result;
end;
$$;
