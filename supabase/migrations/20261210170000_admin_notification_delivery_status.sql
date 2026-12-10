-- Admin view of notification delivery status.
-- notification_deliveries only lets a user read their own rows and has no
-- organisation column, so org admins get a narrow, org-scoped function
-- instead of a broader policy. It never returns the destination (phone or
-- email) and reduces the provider error to its code (text before ':'),
-- because provider messages can echo the destination number.

create or replace function public.admin_notification_delivery_status(
  p_status text default null,
  p_limit integer default 100
) returns table (
  id uuid,
  created_at timestamptz,
  channel text,
  status text,
  attempts integer,
  error_code text,
  scheduled_for timestamptz,
  sent_at timestamptz,
  notification_type text,
  notification_title text,
  recipient_name text
)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tenant uuid := public.current_tenant_id();
begin
  if v_tenant is null or not public.is_org_wide(v_tenant) then
    raise exception 'insufficient_privilege' using errcode = '42501';
  end if;
  if p_limit < 1 or p_limit > 500 then
    raise exception 'invalid_limit' using errcode = '22023';
  end if;
  if p_status is not null and p_status not in ('pending', 'claimed', 'processing', 'sent', 'failed', 'dead_letter') then
    raise exception 'invalid_status' using errcode = '22023';
  end if;

  return query
    select d.id, d.created_at, d.channel, d.status, d.attempts,
           nullif(split_part(coalesce(d.error, ''), ':', 1), ''),
           d.scheduled_for, d.sent_at, n.type, n.title,
           trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, ''))
      from public.notification_deliveries d
      join public.notifications n on n.id = d.notification_id
      join public.profiles p on p.id = d.recipient_profile_id
     where n.tenant_id = v_tenant
       and (p_status is null or d.status = p_status)
     order by d.created_at desc
     limit p_limit;
end
$$;

revoke all on function public.admin_notification_delivery_status(text, integer) from public, anon;
grant execute on function public.admin_notification_delivery_status(text, integer) to authenticated;

comment on function public.admin_notification_delivery_status(text, integer) is
  'Org-admin delivery outbox view: own tenant only, no destinations, error reduced to its code.';
