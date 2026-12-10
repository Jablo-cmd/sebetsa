-- Enqueue external deliveries (email / SMS / WhatsApp) from in-app notifications.
--
-- Until now nothing inserted into notification_deliveries, so the dispatcher
-- had nothing to send even when configured. This trigger closes that gap while
-- keeping every channel strictly opt-in (notification_preferences defaults are
-- all false) and honouring quiet hours in the organisation's timezone.
-- It only creates outbox rows; nothing is sent until the dispatcher is invoked
-- with provider secrets configured by the owner.

-- One delivery per notification and channel: makes enqueueing idempotent.
create unique index if not exists notification_deliveries_notification_channel_idx
  on public.notification_deliveries (notification_id, channel);

create or replace function public.enqueue_notification_deliveries()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_pref  public.notification_preferences;
  v_email text;
  v_phone text;
  v_tz    text;
  v_local time;
  v_when  timestamptz := now();
  v_in_quiet boolean := false;
begin
  select * into v_pref from public.notification_preferences where profile_id = new.recipient_profile_id;
  if not found then
    return new; -- no preferences row = no opt-in = in-app only
  end if;
  if not (v_pref.email_enabled or v_pref.sms_enabled or v_pref.whatsapp_enabled) then
    return new;
  end if;

  select p.email, nullif(trim(p.phone), '') into v_email, v_phone
  from public.profiles p where p.id = new.recipient_profile_id;

  select coalesce(o.timezone, 'Africa/Johannesburg') into v_tz
  from public.organizations o where o.id = new.tenant_id;
  v_tz := coalesce(v_tz, 'Africa/Johannesburg');

  -- Quiet hours: defer (never drop) until the window ends. Window may wrap midnight.
  if v_pref.quiet_hours_start is not null and v_pref.quiet_hours_end is not null
     and v_pref.quiet_hours_start <> v_pref.quiet_hours_end then
    v_local := (now() at time zone v_tz)::time;
    if v_pref.quiet_hours_start < v_pref.quiet_hours_end then
      v_in_quiet := v_local >= v_pref.quiet_hours_start and v_local < v_pref.quiet_hours_end;
    else
      v_in_quiet := v_local >= v_pref.quiet_hours_start or v_local < v_pref.quiet_hours_end;
    end if;
    if v_in_quiet then
      v_when := ((((now() at time zone v_tz)::date)
                  + case when v_pref.quiet_hours_start < v_pref.quiet_hours_end or v_local < v_pref.quiet_hours_end
                         then 0 else 1 end)
                 + v_pref.quiet_hours_end) at time zone v_tz;
    end if;
  end if;

  if v_pref.email_enabled and v_email is not null and v_email <> '' then
    insert into public.notification_deliveries (notification_id, recipient_profile_id, channel, destination, scheduled_for)
    values (new.id, new.recipient_profile_id, 'email', v_email, v_when)
    on conflict (notification_id, channel) do nothing;
  end if;
  if v_pref.sms_enabled and v_phone is not null then
    insert into public.notification_deliveries (notification_id, recipient_profile_id, channel, destination, scheduled_for)
    values (new.id, new.recipient_profile_id, 'sms', v_phone, v_when)
    on conflict (notification_id, channel) do nothing;
  end if;
  if v_pref.whatsapp_enabled and v_phone is not null then
    insert into public.notification_deliveries (notification_id, recipient_profile_id, channel, destination, scheduled_for)
    values (new.id, new.recipient_profile_id, 'whatsapp', v_phone, v_when)
    on conflict (notification_id, channel) do nothing;
  end if;

  return new;
end;
$$;

revoke all on function public.enqueue_notification_deliveries() from public, anon, authenticated;

drop trigger if exists notifications_enqueue_deliveries on public.notifications;
create trigger notifications_enqueue_deliveries
  after insert on public.notifications
  for each row execute function public.enqueue_notification_deliveries();

comment on function public.enqueue_notification_deliveries() is
  'Creates opt-in outbox rows for a new in-app notification. Honours notification_preferences and quiet hours (org timezone). Never sends.';
