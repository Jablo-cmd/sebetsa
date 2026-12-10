-- Phase 2 of scope-aware authorization.
--
-- Phase 1 (20261210100000) scoped the core operational domains. This extends the
-- same model (org-wide / region / site / own / client) to assets, inventory,
-- procurement, compliance, task templates, teams, contracts, SLAs, client
-- contacts and leave. Scoped roles are regional_manager, site_manager and
-- supervisor; organization_administrator and operations_manager stay org-wide.
--
-- Deliberately NOT changed: inventory_items / compliance_requirements /
-- attendance_policies reads (catalogue and configuration every user needs),
-- HR-domain tables (hr_user is tenant-wide for people data by design), regions /
-- departments / positions (reference data), notifications, audit_log.

-- ---------------------------------------------------------------------------
-- Lookup helpers (SECURITY DEFINER, tenant-guarded: callable via REST)
-- ---------------------------------------------------------------------------

create or replace function public.asset_site(p_asset_id uuid)
returns uuid language sql stable security definer set search_path = public
as $$ select site_id from public.assets where id = p_asset_id and tenant_id = public.current_tenant_id() $$;

create or replace function public.team_site(p_team_id uuid)
returns uuid language sql stable security definer set search_path = public
as $$ select site_id from public.teams where id = p_team_id and tenant_id = public.current_tenant_id() $$;

create or replace function public.procurement_site(p_request_id uuid)
returns uuid language sql stable security definer set search_path = public
as $$ select site_id from public.procurement_requests where id = p_request_id and tenant_id = public.current_tenant_id() $$;

create or replace function public.compliance_record_site(p_record_id uuid)
returns uuid language sql stable security definer set search_path = public
as $$ select site_id from public.compliance_records where id = p_record_id and tenant_id = public.current_tenant_id() $$;

-- Is the signed-in user a member of this team?
create or replace function public.i_am_team_member(p_team_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (
    select 1
      from public.team_members tm
      join public.employees e on e.id = tm.employee_id
     where tm.team_id = p_team_id
       and tm.tenant_id = public.current_tenant_id()
       and e.profile_id = auth.uid()
  )
$$;

-- Does the contract cover a site the caller is scoped to?
create or replace function public.contract_in_my_scope(p_contract_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
  select public.jwt_role() in ('regional_manager', 'site_manager', 'supervisor')
     and exists (
       select 1 from public.contract_sites cs
        where cs.contract_id = p_contract_id
          and cs.tenant_id = public.current_tenant_id()
          and cs.site_id in (select public.my_scope_site_ids())
     )
$$;

-- Does the contract belong to the caller's own client (client_user)?
create or replace function public.contract_is_my_client(p_contract_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
  select public.my_client_id() is not null
     and exists (
       select 1 from public.contracts c
        where c.id = p_contract_id
          and c.tenant_id = public.current_tenant_id()
          and c.client_id = public.my_client_id()
     )
$$;

-- Is the SLA definition in the caller's site or contract scope?
create or replace function public.sla_definition_in_my_scope(p_sla_definition_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.sla_definitions d
     where d.id = p_sla_definition_id
       and d.tenant_id = public.current_tenant_id()
       and (
         public.can_manage_site(d.tenant_id, d.site_id)
         or public.contract_in_my_scope(d.contract_id)
         or public.contract_is_my_client(d.contract_id)
       )
  )
$$;

-- Leave: regional/site managers and supervisors only act on people in their scope.
-- Every other role keeps the behaviour of can_view_leave_broad / can_approve_leave.
create or replace function public.leave_scope_ok(p_employee_id uuid)
returns boolean language sql stable set search_path = public
as $$
  select public.jwt_role() not in ('regional_manager', 'site_manager', 'supervisor')
      or public.employee_in_my_scope(p_employee_id)
$$;

revoke all on function
  public.asset_site(uuid), public.team_site(uuid), public.procurement_site(uuid),
  public.compliance_record_site(uuid), public.i_am_team_member(uuid),
  public.contract_in_my_scope(uuid), public.contract_is_my_client(uuid),
  public.sla_definition_in_my_scope(uuid), public.leave_scope_ok(uuid)
from public, anon;
grant execute on function
  public.asset_site(uuid), public.team_site(uuid), public.procurement_site(uuid),
  public.compliance_record_site(uuid), public.i_am_team_member(uuid),
  public.contract_in_my_scope(uuid), public.contract_is_my_client(uuid),
  public.sla_definition_in_my_scope(uuid), public.leave_scope_ok(uuid)
to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Assets
-- ---------------------------------------------------------------------------

alter policy assets_select on public.assets using (
  tenant_id = public.current_tenant_id()
  and (
    public.can_manage_site(tenant_id, site_id)
    or (custodian_employee_id is not null and public.employee_in_my_scope(custodian_employee_id))
  )
);
alter policy assets_insert on public.assets with check (public.can_manage_site(tenant_id, site_id));
alter policy assets_update on public.assets
  using (public.can_manage_site(tenant_id, site_id))
  with check (public.can_manage_site(tenant_id, site_id));
alter policy assets_delete on public.assets using (public.can_manage_site(tenant_id, site_id));

alter policy asset_assignments_select on public.asset_assignments using (
  tenant_id = public.current_tenant_id()
  and (
    public.can_manage_site(tenant_id, public.asset_site(asset_id))
    or public.can_manage_site(tenant_id, assigned_to_site_id)
    or (assigned_to_employee_id is not null and public.employee_in_my_scope(assigned_to_employee_id))
  )
);

alter policy asset_maintenance_records_select on public.asset_maintenance_records using (
  tenant_id = public.current_tenant_id()
  and public.can_manage_site(tenant_id, public.asset_site(asset_id))
);

-- ---------------------------------------------------------------------------
-- Inventory movements, procurement
-- ---------------------------------------------------------------------------

alter policy inventory_movements_select on public.inventory_movements using (
  tenant_id = public.current_tenant_id() and public.can_manage_site(tenant_id, site_id)
);

alter policy procurement_requests_select on public.procurement_requests using (
  requested_by = (select auth.uid())
  or (tenant_id = public.current_tenant_id() and public.can_manage_site(tenant_id, site_id))
);

-- ---------------------------------------------------------------------------
-- Compliance, templates; tenant-level configuration (requirements, attendance
-- policy) is writable by org-wide roles only
-- ---------------------------------------------------------------------------

alter policy compliance_records_select on public.compliance_records using (
  responsible_profile_id = (select auth.uid())
  or (
    tenant_id = public.current_tenant_id()
    and (
      public.can_manage_site(tenant_id, site_id)
      or (client_id is not null and client_id = public.my_client_id())
    )
  )
);

alter policy compliance_requirements_insert on public.compliance_requirements with check (public.is_org_wide(tenant_id));
alter policy compliance_requirements_update on public.compliance_requirements
  using (public.is_org_wide(tenant_id)) with check (public.is_org_wide(tenant_id));
alter policy compliance_requirements_delete on public.compliance_requirements using (public.is_org_wide(tenant_id));

alter policy attendance_policies_insert on public.attendance_policies with check (public.is_org_wide(tenant_id));
alter policy attendance_policies_update on public.attendance_policies
  using (public.is_org_wide(tenant_id)) with check (public.is_org_wide(tenant_id));
alter policy attendance_policies_delete on public.attendance_policies using (public.is_org_wide(tenant_id));

alter policy task_templates_select on public.task_templates using (
  tenant_id = public.current_tenant_id() and public.can_manage_site(tenant_id, site_id)
);
alter policy task_templates_insert on public.task_templates with check (public.can_manage_site(tenant_id, site_id));
alter policy task_templates_update on public.task_templates
  using (public.can_manage_site(tenant_id, site_id)) with check (public.can_manage_site(tenant_id, site_id));
alter policy task_templates_delete on public.task_templates using (public.can_manage_site(tenant_id, site_id));

-- ---------------------------------------------------------------------------
-- Teams
-- ---------------------------------------------------------------------------

alter policy teams_select on public.teams using (
  tenant_id = public.current_tenant_id()
  and (public.can_manage_site(tenant_id, site_id) or public.i_am_team_member(id))
);
alter policy teams_insert on public.teams with check (public.can_manage_site(tenant_id, site_id));
alter policy teams_update on public.teams
  using (public.can_manage_site(tenant_id, site_id)) with check (public.can_manage_site(tenant_id, site_id));
alter policy teams_delete on public.teams using (public.can_manage_site(tenant_id, site_id));

alter policy team_members_select on public.team_members using (
  tenant_id = public.current_tenant_id()
  and (
    public.can_manage_site(tenant_id, public.team_site(team_id))
    or public.employee_in_my_scope(employee_id)
  )
);
alter policy team_members_insert on public.team_members
  with check (public.can_manage_site(tenant_id, public.team_site(team_id)));
alter policy team_members_update on public.team_members
  using (public.can_manage_site(tenant_id, public.team_site(team_id)))
  with check (public.can_manage_site(tenant_id, public.team_site(team_id)));
alter policy team_members_delete on public.team_members
  using (public.can_manage_site(tenant_id, public.team_site(team_id)));

-- ---------------------------------------------------------------------------
-- Contracts, SLAs, client contacts (writes stay org-wide via can_manage_org_structure)
-- ---------------------------------------------------------------------------

alter policy contracts_select on public.contracts using (
  public.can_manage_org_structure(tenant_id)
  or (
    tenant_id = public.current_tenant_id()
    and (
      public.contract_in_my_scope(id)
      or (client_id is not null and client_id = public.my_client_id())
    )
  )
);

alter policy contract_sites_select on public.contract_sites using (
  public.can_manage_org_structure(tenant_id)
  or (
    tenant_id = public.current_tenant_id()
    and (public.can_manage_site(tenant_id, site_id) or public.contract_is_my_client(contract_id))
  )
);

alter policy contract_documents_select on public.contract_documents using (
  public.can_manage_org_structure(tenant_id)
  or (tenant_id = public.current_tenant_id() and public.contract_is_my_client(contract_id))
);

alter policy sla_definitions_select on public.sla_definitions using (
  public.can_manage_org_structure(tenant_id)
  or (tenant_id = public.current_tenant_id() and public.sla_definition_in_my_scope(id))
);

alter policy sla_measurements_select on public.sla_measurements using (
  public.can_manage_org_structure(tenant_id)
  or (tenant_id = public.current_tenant_id() and public.sla_definition_in_my_scope(sla_definition_id))
);

alter policy client_contacts_select on public.client_contacts using (
  public.can_manage_org_structure(tenant_id)
  or (tenant_id = public.current_tenant_id() and client_id = public.my_client_id())
);

-- ---------------------------------------------------------------------------
-- Leave
-- ---------------------------------------------------------------------------

alter policy leave_requests_select_own_or_broad on public.leave_requests using (
  (public.can_view_leave_broad(tenant_id) and public.leave_scope_ok(employee_id))
  or exists (select 1 from public.employees e
              where e.id = leave_requests.employee_id and e.profile_id = (select auth.uid()))
);

alter policy leave_requests_insert on public.leave_requests with check (
  (public.can_approve_leave(tenant_id) and public.leave_scope_ok(employee_id))
  or exists (select 1 from public.employees e
              where e.id = leave_requests.employee_id and e.profile_id = (select auth.uid()))
);

alter policy leave_requests_update on public.leave_requests
  using (
    (public.can_approve_leave(tenant_id) and public.leave_scope_ok(employee_id))
    or (status = 'pending'::leave_status and exists (
         select 1 from public.employees e
          where e.id = leave_requests.employee_id and e.profile_id = (select auth.uid())))
  )
  with check (
    (public.can_approve_leave(tenant_id) and public.leave_scope_ok(employee_id))
    or (status = 'cancelled'::leave_status and exists (
         select 1 from public.employees e
          where e.id = leave_requests.employee_id and e.profile_id = (select auth.uid())))
  );

alter policy leave_balances_select on public.leave_balances using (
  (public.can_view_leave_broad(tenant_id) and public.leave_scope_ok(employee_id))
  or exists (select 1 from public.employees e
              where e.id = leave_balances.employee_id and e.profile_id = (select auth.uid()))
);

-- ---------------------------------------------------------------------------
-- RPC authorization (patch the gate in place; fail loudly if a body changed)
-- ---------------------------------------------------------------------------

do $$
declare
  patch record;
  def text;
  new_def text;
begin
  for patch in
    select * from (values
      ('assign_asset',                  'public.can_manage_operations(v_tenant_id)', 'public.can_manage_site(v_tenant_id, public.asset_site(p_asset_id))'),
      ('return_asset',                  'public.can_manage_operations(v_tenant_id)', 'public.can_manage_site(v_tenant_id, public.asset_site(p_asset_id))'),
      ('transition_asset_status',       'public.can_manage_operations(v_tenant_id)', 'public.can_manage_site(v_tenant_id, public.asset_site(p_asset_id))'),
      ('record_asset_maintenance',      'public.can_manage_operations(v_tenant_id)', 'public.can_manage_site(v_tenant_id, public.asset_site(p_asset_id))'),
      ('record_inventory_movement',     'public.can_manage_operations(v_tenant_id)', 'public.can_manage_site(v_tenant_id, p_site_id)'),
      ('advance_procurement_request',   'public.can_manage_operations(v_tenant_id)', 'public.can_manage_site(v_tenant_id, public.procurement_site(p_request_id))'),
      ('decide_procurement_request',    'public.can_manage_operations(v_tenant_id)', 'public.can_manage_site(v_tenant_id, public.procurement_site(p_request_id))'),
      ('upsert_compliance_record',      'public.can_manage_operations(v_tenant_id)', '(public.can_manage_site(v_tenant_id, p_site_id) and (p_id is null or public.can_manage_site(v_tenant_id, public.compliance_record_site(p_id))))'),
      ('verify_compliance_record',      'public.can_manage_operations(v_tenant_id)', 'public.can_manage_site(v_tenant_id, public.compliance_record_site(p_id))'),
      ('compute_sla_measurement',       'public.can_manage_operations(v_tenant_id)', 'public.can_manage_site(v_tenant_id, v_site_id)'),
      ('sync_expired_compliance_records','public.can_manage_operations(p_tenant_id)', 'public.is_org_wide(p_tenant_id)'),
      ('approve_leave_request',         'public.can_approve_leave(v_row.tenant_id)', '(public.can_approve_leave(v_row.tenant_id) and public.leave_scope_ok(v_row.employee_id))'),
      ('reject_leave_request',          'public.can_approve_leave(v_row.tenant_id)', '(public.can_approve_leave(v_row.tenant_id) and public.leave_scope_ok(v_row.employee_id))'),
      ('revoke_leave_request',          'public.can_approve_leave(v_row.tenant_id)', '(public.can_approve_leave(v_row.tenant_id) and public.leave_scope_ok(v_row.employee_id))'),
      ('cancel_leave_request',          'public.can_approve_leave(v_row.tenant_id)', '(public.can_approve_leave(v_row.tenant_id) and public.leave_scope_ok(v_row.employee_id))'),
      ('submit_leave_request',          'public.can_approve_leave(v_tenant_id)',     '(public.can_approve_leave(v_tenant_id) and public.leave_scope_ok(p_employee_id))')
    ) as t(fn, old_text, new_text)
  loop
    select pg_get_functiondef(p.oid) into def
      from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.proname = patch.fn;
    if def is null then
      raise exception 'phase2: function % not found', patch.fn;
    end if;
    if position(patch.old_text in def) = 0 then
      raise exception 'phase2: gate pattern not found in %', patch.fn;
    end if;
    new_def := replace(def, patch.old_text, patch.new_text);
    execute new_def;
  end loop;
end $$;
