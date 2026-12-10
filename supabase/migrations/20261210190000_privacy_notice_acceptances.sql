-- Evidence that a user was shown and acknowledged a specific version of the
-- privacy notice. Append-only: rows are never updated or deleted (removed only
-- if the profile itself is deleted). Written only through accept_privacy_notice,
-- which always records the caller, so a client cannot record it for someone else.
-- The notice text itself is a legal document and is NOT stored or written here.

create table public.privacy_notice_acceptances (
  id             uuid primary key default gen_random_uuid(),
  profile_id     uuid not null references public.profiles (id) on delete cascade,
  notice_version text not null check (char_length(notice_version) between 1 and 40),
  accepted_at    timestamptz not null default now(),
  unique (profile_id, notice_version)
);

comment on table public.privacy_notice_acceptances is
  'Append-only record of which notice version each user acknowledged and when.';

create or replace function public.privacy_notice_acceptance_immutable()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  raise exception 'immutable_acceptance: privacy notice acceptances cannot be edited';
end;
$$;

create trigger privacy_notice_acceptances_no_update
  before update on public.privacy_notice_acceptances
  for each row execute function public.privacy_notice_acceptance_immutable();

alter table public.privacy_notice_acceptances enable row level security;
alter table public.privacy_notice_acceptances force row level security;

create policy privacy_notice_acceptances_select_own on public.privacy_notice_acceptances
  for select to authenticated using (profile_id = (select auth.uid()));

revoke insert, update, delete on public.privacy_notice_acceptances from authenticated, anon;

create or replace function public.accept_privacy_notice(p_version text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'insufficient_privilege: sign in first' using errcode = '42501';
  end if;
  if p_version is null or char_length(trim(p_version)) = 0 or char_length(p_version) > 40 then
    raise exception 'invalid_version' using errcode = '22023';
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid()) then
    raise exception 'insufficient_privilege: no profile' using errcode = '42501';
  end if;
  insert into public.privacy_notice_acceptances (profile_id, notice_version)
  values (auth.uid(), trim(p_version))
  on conflict (profile_id, notice_version) do nothing;
end;
$$;

revoke all on function public.accept_privacy_notice(text) from public, anon;
grant execute on function public.accept_privacy_notice(text) to authenticated;
