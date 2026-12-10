-- Append-only record of notification consent changes (who opted in/out of which
-- channel, and when). Supports POPIA consent evidence: preferences hold the
-- current state; this log holds the history. Written by a trigger so it cannot
-- be skipped by a client, and never updated or deleted.

create table public.notification_consent_log (
  id          uuid primary key default gen_random_uuid(),
  profile_id  uuid not null references public.profiles (id) on delete cascade,
  channel     text not null check (channel in ('email', 'sms', 'whatsapp')),
  enabled     boolean not null,
  changed_by  uuid,
  changed_at  timestamptz not null default now()
);

create index notification_consent_log_profile_idx
  on public.notification_consent_log (profile_id, changed_at desc);

comment on table public.notification_consent_log is
  'Append-only history of channel opt-ins/opt-outs. Rows are never updated or deleted (they are removed only if the profile itself is deleted).';

create or replace function public.notification_consent_immutable()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  raise exception 'immutable_consent_log: consent history cannot be edited';
end;
$$;

-- UPDATE is blocked for everyone. Clients have no INSERT/UPDATE/DELETE privilege
-- at all; rows are only written by the trigger below and are removed only by the
-- FK cascade when the profile itself is deleted.
create trigger notification_consent_log_no_update
  before update on public.notification_consent_log
  for each row execute function public.notification_consent_immutable();

alter table public.notification_consent_log enable row level security;
alter table public.notification_consent_log force row level security;

create policy notification_consent_log_select_own on public.notification_consent_log
  for select to authenticated using (profile_id = (select auth.uid()));

revoke insert, update, delete on public.notification_consent_log from authenticated, anon;

create or replace function public.log_notification_consent()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    -- First save: record every channel that starts enabled (disabled is the default, nothing to evidence).
    if new.email_enabled then
      insert into public.notification_consent_log (profile_id, channel, enabled, changed_by) values (new.profile_id, 'email', true, auth.uid());
    end if;
    if new.sms_enabled then
      insert into public.notification_consent_log (profile_id, channel, enabled, changed_by) values (new.profile_id, 'sms', true, auth.uid());
    end if;
    if new.whatsapp_enabled then
      insert into public.notification_consent_log (profile_id, channel, enabled, changed_by) values (new.profile_id, 'whatsapp', true, auth.uid());
    end if;
  else
    if new.email_enabled is distinct from old.email_enabled then
      insert into public.notification_consent_log (profile_id, channel, enabled, changed_by) values (new.profile_id, 'email', new.email_enabled, auth.uid());
    end if;
    if new.sms_enabled is distinct from old.sms_enabled then
      insert into public.notification_consent_log (profile_id, channel, enabled, changed_by) values (new.profile_id, 'sms', new.sms_enabled, auth.uid());
    end if;
    if new.whatsapp_enabled is distinct from old.whatsapp_enabled then
      insert into public.notification_consent_log (profile_id, channel, enabled, changed_by) values (new.profile_id, 'whatsapp', new.whatsapp_enabled, auth.uid());
    end if;
  end if;
  return new;
end;
$$;

revoke all on function public.log_notification_consent() from public, anon, authenticated;

create trigger notification_preferences_log_consent
  after insert or update on public.notification_preferences
  for each row execute function public.log_notification_consent();
