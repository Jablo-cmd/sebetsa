-- Platform administrators can edit any organisation (organizations had
-- select + insert policies only, so updates silently affected 0 rows).
create policy organizations_update_by_platform_admin
  on public.organizations
  for update
  to authenticated
  using ((select public.is_platform_admin()))
  with check ((select public.is_platform_admin()));
