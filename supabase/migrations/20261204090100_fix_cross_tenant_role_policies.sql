-- Sebetsa — close cross-tenant holes in four RLS policies.
--
-- Each policy below checked the caller's JWT role (app_metadata.role) but not
-- the row's tenant, so the role alone granted access to EVERY tenant's rows:
--
--  * employees / departments / positions: the `hr_user` carve-out in the
--    *_write_by_manager policies (FOR ALL, so also SELECT/INSERT/UPDATE/
--    DELETE) was not scoped. Any hr_user of any organisation could read,
--    rewrite, create and delete another organisation's employees, departments
--    and positions.
--  * employee_documents: the medical/disciplinary SELECT branch accepted
--    `organization_administrator` / `hr_user` from any tenant, exposing other
--    organisations' sensitive document metadata (file names, storage paths,
--    review notes).
--
-- Each branch now also requires tenant_id = current_tenant_id() (which, since
-- 20261204090000, is a never-matching sentinel for deactivated users and
-- non-active organisations). Role sets are otherwise unchanged.

drop policy employees_write_by_manager on public.employees;
create policy employees_write_by_manager on public.employees for all to authenticated
  using (
    public.can_manage_org_structure(tenant_id)
    or (tenant_id = public.current_tenant_id() and coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'hr_user')
  )
  with check (
    public.can_manage_org_structure(tenant_id)
    or (tenant_id = public.current_tenant_id() and coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'hr_user')
  );

drop policy departments_write_by_manager on public.departments;
create policy departments_write_by_manager on public.departments for all to authenticated
  using (
    public.can_manage_org_structure(tenant_id)
    or (tenant_id = public.current_tenant_id() and coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'hr_user')
  )
  with check (
    public.can_manage_org_structure(tenant_id)
    or (tenant_id = public.current_tenant_id() and coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'hr_user')
  );

drop policy positions_write_by_manager on public.positions;
create policy positions_write_by_manager on public.positions for all to authenticated
  using (
    public.can_manage_org_structure(tenant_id)
    or (tenant_id = public.current_tenant_id() and coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'hr_user')
  )
  with check (
    public.can_manage_org_structure(tenant_id)
    or (tenant_id = public.current_tenant_id() and coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'hr_user')
  );

drop policy employee_documents_select on public.employee_documents;
create policy employee_documents_select on public.employee_documents for select to authenticated
  using (
    exists (select 1 from public.employees e where e.id = employee_documents.employee_id and e.profile_id = auth.uid())
    or (
      document_type not in ('medical', 'disciplinary')
      and public.can_manage_employees(tenant_id)
    )
    or (
      document_type in ('medical', 'disciplinary')
      and (
        (
          tenant_id = public.current_tenant_id()
          and coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') in ('organization_administrator', 'hr_user')
        )
        or public.is_platform_admin()
      )
    )
  );
