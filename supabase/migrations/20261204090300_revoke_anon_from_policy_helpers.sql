-- Sebetsa — close the last anon-executable application functions.
--
-- Supabase grants EXECUTE on every new public-schema function to anon,
-- authenticated and service_role, and `revoke ... from public` does not undo
-- that. Earlier migrations revoked anon function by function; these eleven
-- policy/authorization helpers were never covered. They are read-only
-- predicates and every RLS policy is `to authenticated`, so anon never needs
-- them. Grants are stated explicitly rather than left to implicit defaults.
--
-- supabase/rls-tests/tests/enterprise_security.test.sql now fails the build if
-- any application function (other than trigger functions) is executable by
-- anon again.

revoke execute on function public.can_approve_leave(uuid) from public, anon;
revoke execute on function public.can_assign_role(public.user_role, public.user_role) from public, anon;
revoke execute on function public.can_manage_employees(uuid) from public, anon;
revoke execute on function public.can_manage_leave(uuid) from public, anon;
revoke execute on function public.can_manage_operations(uuid) from public, anon;
revoke execute on function public.can_manage_org_structure(uuid) from public, anon;
revoke execute on function public.can_manage_profiles(uuid) from public, anon;
revoke execute on function public.can_view_leave_broad(uuid) from public, anon;
revoke execute on function public.current_tenant_id() from public, anon;
revoke execute on function public.is_platform_admin() from public, anon;
revoke execute on function public.leave_request_duration_days(date, date, boolean) from public, anon;

grant execute on function public.can_approve_leave(uuid) to authenticated, service_role;
grant execute on function public.can_assign_role(public.user_role, public.user_role) to authenticated, service_role;
grant execute on function public.can_manage_employees(uuid) to authenticated, service_role;
grant execute on function public.can_manage_leave(uuid) to authenticated, service_role;
grant execute on function public.can_manage_operations(uuid) to authenticated, service_role;
grant execute on function public.can_manage_org_structure(uuid) to authenticated, service_role;
grant execute on function public.can_manage_profiles(uuid) to authenticated, service_role;
grant execute on function public.can_view_leave_broad(uuid) to authenticated, service_role;
grant execute on function public.current_tenant_id() to authenticated, service_role;
grant execute on function public.is_platform_admin() to authenticated, service_role;
grant execute on function public.leave_request_duration_days(date, date, boolean) to authenticated, service_role;
