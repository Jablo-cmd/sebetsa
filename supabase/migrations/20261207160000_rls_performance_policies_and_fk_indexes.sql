-- Sebetsa performance hardening — findings from the Supabase performance
-- advisor run against the first live project.
--
-- 1. multiple_permissive_policies (35 tables): a `<table>_select` policy and
--    a `<table>_write` FOR ALL policy both applied to SELECT, so Postgres
--    evaluated both for every row read. For each affected table, the
--    policies that overlap are replaced by exactly one policy per action
--    (select / insert / update / delete). Each new policy ORs the
--    expressions of the policies it replaces, which is precisely how
--    Postgres combines permissive policies, so who can do what is
--    unchanged. FOR ALL policies become insert/update/delete policies (an
--    ALL policy without WITH CHECK checks with its USING expression, which
--    is preserved).
-- 2. auth_rls_initplan (38 policies): auth.uid() / auth.jwt() inside a
--    policy was re-evaluated per row. Wrapping the call as
--    (select auth.uid()) makes Postgres evaluate it once per statement.
-- 3. unindexed_foreign_keys (60): add a covering index for each.

-- ---------------------------------------------------------------------------
-- 1. Consolidate overlapping permissive policies
-- ---------------------------------------------------------------------------
do $$
declare
  t record;
  act text;
  pol record;
  v_applicable text[];
  v_using text;
  v_check text;
  v_new_name text;
  v_retire text[];
  v_combined jsonb;
  v_cmds constant text[] := array['SELECT', 'INSERT', 'UPDATE', 'DELETE'];
begin
  for t in
    select distinct tablename
      from pg_policies
     where schemaname = 'public'
       and permissive = 'PERMISSIVE'
       and roles = '{authenticated}'
     order by tablename
  loop
    v_retire := array[]::text[];
    v_combined := '[]'::jsonb;

    -- An action is "overlapped" when more than one permissive policy applies.
    foreach act in array v_cmds loop
      select array_agg(policyname order by policyname)
        into v_applicable
        from pg_policies
       where schemaname = 'public' and tablename = t.tablename
         and permissive = 'PERMISSIVE' and roles = '{authenticated}'
         and (cmd = act or cmd = 'ALL');
      if coalesce(array_length(v_applicable, 1), 0) > 1 then
        v_retire := v_retire || v_applicable;
      end if;
    end loop;

    if array_length(v_retire, 1) is null then
      continue;
    end if;

    -- Every action any retired policy applies to gets one combined policy.
    foreach act in array v_cmds loop
      v_using := null;
      v_check := null;
      for pol in
        select policyname, cmd, qual, with_check
          from pg_policies
         where schemaname = 'public' and tablename = t.tablename
           and policyname = any (v_retire)
           and (cmd = act or cmd = 'ALL')
         order by policyname
      loop
        if act in ('SELECT', 'UPDATE', 'DELETE') then
          v_using := case when v_using is null then '(' || pol.qual || ')'
                          else v_using || ' or (' || pol.qual || ')' end;
        end if;
        if act in ('INSERT', 'UPDATE') then
          v_check := case when v_check is null then '(' || coalesce(pol.with_check, pol.qual) || ')'
                          else v_check || ' or (' || coalesce(pol.with_check, pol.qual) || ')' end;
        end if;
      end loop;

      if v_using is not null or v_check is not null then
        v_combined := v_combined || jsonb_build_array(
          jsonb_build_object('act', act, 'using_expr', v_using, 'check_expr', v_check));
      end if;
    end loop;

    for pol in select unnest(v_retire) as policyname loop
      execute format('drop policy if exists %I on public.%I', pol.policyname, t.tablename);
    end loop;

    for pol in
      select c ->> 'act' as act, c ->> 'using_expr' as using_expr, c ->> 'check_expr' as check_expr
        from jsonb_array_elements(v_combined) c
    loop
      v_new_name := t.tablename || '_' || lower(pol.act);
      execute format(
        'create policy %I on public.%I for %s to authenticated%s%s',
        v_new_name, t.tablename, pol.act,
        case when pol.using_expr is not null then ' using (' || pol.using_expr || ')' else '' end,
        case when pol.check_expr is not null then ' with check (' || pol.check_expr || ')' else '' end
      );
    end loop;
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Evaluate auth.uid() / auth.jwt() once per statement, not once per row
-- ---------------------------------------------------------------------------
do $$
declare
  pol record;
  v_using text;
  v_check text;
  v_pattern constant text := '(?<!SELECT )auth\.(uid|jwt)\(\)';
begin
  for pol in
    select schemaname, tablename, policyname, qual, with_check
      from pg_policies
     where schemaname = 'public'
       and (qual ~ v_pattern or with_check ~ v_pattern)
  loop
    v_using := regexp_replace(pol.qual, v_pattern, '(select auth.\1())', 'g');
    v_check := regexp_replace(pol.with_check, v_pattern, '(select auth.\1())', 'g');
    execute format(
      'alter policy %I on %I.%I%s%s',
      pol.policyname, pol.schemaname, pol.tablename,
      case when v_using is not null then ' using (' || v_using || ')' else '' end,
      case when v_check is not null then ' with check (' || v_check || ')' else '' end
    );
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Covering indexes for foreign keys
-- ---------------------------------------------------------------------------
create index if not exists asset_assignments_assigned_by_idx on public.asset_assignments (assigned_by);
create index if not exists asset_assignments_assigned_to_employee_id_idx on public.asset_assignments (assigned_to_employee_id);
create index if not exists asset_assignments_assigned_to_site_id_idx on public.asset_assignments (assigned_to_site_id);
create index if not exists asset_assignments_assigned_to_team_id_idx on public.asset_assignments (assigned_to_team_id);
create index if not exists asset_assignments_tenant_id_idx on public.asset_assignments (tenant_id);
create index if not exists asset_maintenance_records_performed_by_idx on public.asset_maintenance_records (performed_by);
create index if not exists asset_maintenance_records_tenant_id_idx on public.asset_maintenance_records (tenant_id);
create index if not exists attendance_corrections_requested_by_idx on public.attendance_corrections (requested_by);
create index if not exists attendance_corrections_reviewed_by_idx on public.attendance_corrections (reviewed_by);
create index if not exists attendance_records_recorded_by_idx on public.attendance_records (recorded_by);
create index if not exists compliance_records_client_id_idx on public.compliance_records (client_id);
create index if not exists compliance_records_contract_id_idx on public.compliance_records (contract_id);
create index if not exists compliance_records_site_id_idx on public.compliance_records (site_id);
create index if not exists compliance_records_verified_by_idx on public.compliance_records (verified_by);
create index if not exists compliance_requirements_created_by_idx on public.compliance_requirements (created_by);
create index if not exists contract_documents_uploaded_by_idx on public.contract_documents (uploaded_by);
create index if not exists contracts_responsible_manager_id_idx on public.contracts (responsible_manager_id);
create index if not exists development_actions_owner_profile_id_idx on public.development_actions (owner_profile_id);
create index if not exists development_actions_review_id_idx on public.development_actions (review_id);
create index if not exists employee_documents_supersedes_document_id_idx on public.employee_documents (supersedes_document_id);
create index if not exists employee_documents_uploaded_by_idx on public.employee_documents (uploaded_by);
create index if not exists employee_documents_verified_by_idx on public.employee_documents (verified_by);
create index if not exists employee_qualifications_evidence_document_id_idx on public.employee_qualifications (evidence_document_id);
create index if not exists employee_qualifications_verified_by_idx on public.employee_qualifications (verified_by);
create index if not exists employee_skills_evidence_document_id_idx on public.employee_skills (evidence_document_id);
create index if not exists employee_skills_skill_id_idx on public.employee_skills (skill_id);
create index if not exists employee_skills_verified_by_idx on public.employee_skills (verified_by);
create index if not exists employees_position_id_idx on public.employees (position_id);
create index if not exists employees_region_id_idx on public.employees (region_id);
create index if not exists incident_actions_verified_by_idx on public.incident_actions (verified_by);
create index if not exists incident_affected_employees_tenant_id_idx on public.incident_affected_employees (tenant_id);
create index if not exists incidents_closed_by_idx on public.incidents (closed_by);
create index if not exists incidents_contract_id_idx on public.incidents (contract_id);
create index if not exists incidents_reported_by_idx on public.incidents (reported_by);
create index if not exists inventory_movements_performed_by_idx on public.inventory_movements (performed_by);
create index if not exists inventory_movements_site_id_idx on public.inventory_movements (site_id);
create index if not exists leave_balance_transactions_created_by_idx on public.leave_balance_transactions (created_by);
create index if not exists leave_balance_transactions_leave_type_id_idx on public.leave_balance_transactions (leave_type_id);
create index if not exists leave_balances_leave_type_id_idx on public.leave_balances (leave_type_id);
create index if not exists leave_requests_cancelled_by_idx on public.leave_requests (cancelled_by);
create index if not exists leave_requests_decided_by_idx on public.leave_requests (decided_by);
create index if not exists performance_reviews_reviewer_profile_id_idx on public.performance_reviews (reviewer_profile_id);
create index if not exists procurement_requests_approved_by_idx on public.procurement_requests (approved_by);
create index if not exists procurement_requests_site_id_idx on public.procurement_requests (site_id);
create index if not exists shift_substitutions_original_employee_id_idx on public.shift_substitutions (original_employee_id);
create index if not exists shift_substitutions_substitute_employee_id_idx on public.shift_substitutions (substitute_employee_id);
create index if not exists shifts_supervisor_id_idx on public.shifts (supervisor_id);
create index if not exists sla_definitions_site_id_idx on public.sla_definitions (site_id);
create index if not exists sla_measurements_computed_by_idx on public.sla_measurements (computed_by);
create index if not exists task_checklist_items_completed_by_idx on public.task_checklist_items (completed_by);
create index if not exists task_comments_author_id_idx on public.task_comments (author_id);
create index if not exists task_evidence_submitted_by_idx on public.task_evidence (submitted_by);
create index if not exists task_templates_default_assignee_id_idx on public.task_templates (default_assignee_id);
create index if not exists task_templates_default_team_id_idx on public.task_templates (default_team_id);
create index if not exists tasks_completed_by_idx on public.tasks (completed_by);
create index if not exists tasks_created_by_idx on public.tasks (created_by);
create index if not exists tasks_supervisor_id_idx on public.tasks (supervisor_id);
create index if not exists teams_lead_employee_id_idx on public.teams (lead_employee_id);
create index if not exists training_enrollments_resulting_qualification_id_idx on public.training_enrollments (resulting_qualification_id);
create index if not exists training_requirements_required_for_site_id_idx on public.training_requirements (required_for_site_id);
