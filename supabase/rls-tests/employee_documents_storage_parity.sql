-- Storage objects must be exactly as visible as their metadata rows.
--
-- employee_documents RLS hides 'medical' and 'disciplinary' rows from
-- operations_manager (hr_user / organization_administrator only). The storage
-- bucket policy used to grant every can_manage_employees() role access to the
-- whole tenant folder, so an operations manager could list and download the
-- very files the table hid from them. The storage SELECT policy now defers to
-- the table's own RLS.
--
-- One transaction, always rolled back. Run via supabase/rls-tests/run.sh.

begin;

create function pg_temp.act_as(p_user uuid, p_role text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_user::text, 'app_metadata', jsonb_build_object('role', p_role))::text, true);
  perform set_config('role', 'authenticated', true);
end $$;

insert into public.organizations (id, name, status) values
  ('00000000-0000-0000-0000-0000000000e1', 'Org E', 'active'),
  ('00000000-0000-0000-0000-0000000000e2', 'Org H', 'active');

insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data) values
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000e3', 'authenticated', 'authenticated', 'admin-e@example.com', '{"role":"organization_administrator"}'),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000e4', 'authenticated', 'authenticated', 'hr-e@example.com', '{"role":"hr_user"}'),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000e5', 'authenticated', 'authenticated', 'ops-e@example.com', '{"role":"operations_manager"}'),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000e6', 'authenticated', 'authenticated', 'emp1-e@example.com', '{"role":"employee"}'),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000e7', 'authenticated', 'authenticated', 'emp2-e@example.com', '{"role":"employee"}'),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000e8', 'authenticated', 'authenticated', 'admin-h@example.com', '{"role":"organization_administrator"}'),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000e9', 'authenticated', 'authenticated', 'platform-e@example.com', '{"role":"platform_administrator"}');

insert into public.profiles (id, tenant_id, first_name, last_name, email, role, status) values
  ('00000000-0000-0000-0000-0000000000e3', '00000000-0000-0000-0000-0000000000e1', 'Admin', 'E', 'admin-e@example.com', 'organization_administrator', 'active'),
  ('00000000-0000-0000-0000-0000000000e4', '00000000-0000-0000-0000-0000000000e1', 'HR', 'E', 'hr-e@example.com', 'hr_user', 'active'),
  ('00000000-0000-0000-0000-0000000000e5', '00000000-0000-0000-0000-0000000000e1', 'Ops', 'E', 'ops-e@example.com', 'operations_manager', 'active'),
  ('00000000-0000-0000-0000-0000000000e6', '00000000-0000-0000-0000-0000000000e1', 'Emp', 'One', 'emp1-e@example.com', 'employee', 'active'),
  ('00000000-0000-0000-0000-0000000000e7', '00000000-0000-0000-0000-0000000000e1', 'Emp', 'Two', 'emp2-e@example.com', 'employee', 'active'),
  ('00000000-0000-0000-0000-0000000000e8', '00000000-0000-0000-0000-0000000000e2', 'Admin', 'H', 'admin-h@example.com', 'organization_administrator', 'active');

insert into public.employees (id, tenant_id, profile_id, employee_number, first_name, last_name, employment_start_date) values
  ('00000000-0000-0000-0000-0000000005e1', '00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000e6', 'E001', 'Emp', 'One', current_date),
  ('00000000-0000-0000-0000-0000000005e2', '00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000e7', 'E002', 'Emp', 'Two', current_date);

-- Employee One has a medical certificate, a disciplinary record and an
-- ordinary training record, plus an orphan object with no metadata row.
insert into public.employee_documents (id, tenant_id, employee_id, document_type, file_name, mime_type, file_size_bytes, storage_path) values
  ('00000000-0000-0000-0000-0000000006e1', '00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000005e1', 'medical', 'med.pdf', 'application/pdf', 100,
   '00000000-0000-0000-0000-0000000000e1/00000000-0000-0000-0000-0000000005e1/med.pdf'),
  ('00000000-0000-0000-0000-0000000006e2', '00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000005e1', 'disciplinary', 'warn.pdf', 'application/pdf', 100,
   '00000000-0000-0000-0000-0000000000e1/00000000-0000-0000-0000-0000000005e1/warn.pdf'),
  ('00000000-0000-0000-0000-0000000006e3', '00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000005e1', 'training_record', 'train.pdf', 'application/pdf', 100,
   '00000000-0000-0000-0000-0000000000e1/00000000-0000-0000-0000-0000000005e1/train.pdf');

insert into storage.objects (bucket_id, name) values
  ('employee-documents', '00000000-0000-0000-0000-0000000000e1/00000000-0000-0000-0000-0000000005e1/med.pdf'),
  ('employee-documents', '00000000-0000-0000-0000-0000000000e1/00000000-0000-0000-0000-0000000005e1/warn.pdf'),
  ('employee-documents', '00000000-0000-0000-0000-0000000000e1/00000000-0000-0000-0000-0000000005e1/train.pdf'),
  ('employee-documents', '00000000-0000-0000-0000-0000000000e1/00000000-0000-0000-0000-0000000005e1/orphan.pdf');

-- Helper: which of the four objects can the current session see?
create function pg_temp.visible() returns text language sql as $$
  select coalesce(string_agg(split_part(name, '/', 3), ',' order by name), '(none)') from storage.objects
$$;

-- hr_user: sensitive + ordinary, but not the metadata-less orphan.
select pg_temp.act_as('00000000-0000-0000-0000-0000000000e4', 'hr_user');
do $$
declare v text; begin
  v := pg_temp.visible();
  if v <> 'med.pdf,train.pdf,warn.pdf' then raise exception 'FAIL: hr_user sees [%], expected med,train,warn', v; end if;
  raise notice 'PASS: hr_user reads sensitive and ordinary files that have metadata rows';
end $$;
reset role; reset request.jwt.claims;

select pg_temp.act_as('00000000-0000-0000-0000-0000000000e3', 'organization_administrator');
do $$
declare v text; begin
  v := pg_temp.visible();
  if v <> 'med.pdf,train.pdf,warn.pdf' then raise exception 'FAIL: org admin sees [%], expected med,train,warn', v; end if;
  raise notice 'PASS: organization_administrator reads sensitive and ordinary files';
end $$;
reset role; reset request.jwt.claims;

-- operations_manager: ordinary only. This is the regression.
select pg_temp.act_as('00000000-0000-0000-0000-0000000000e5', 'operations_manager');
do $$
declare v text; begin
  v := pg_temp.visible();
  if v like '%med.pdf%' or v like '%warn.pdf%' then
    raise exception 'SECURITY_FAILURE: operations_manager can read sensitive document files via storage (sees [%])', v;
  end if;
  if v <> 'train.pdf' then raise exception 'FAIL: operations_manager should see only train.pdf, saw [%]', v; end if;
  raise notice 'PASS: operations_manager cannot read medical/disciplinary files through storage';
end $$;
reset role; reset request.jwt.claims;

-- The owning employee: all of their own files, including the orphan.
select pg_temp.act_as('00000000-0000-0000-0000-0000000000e6', 'employee');
do $$
declare v text; begin
  v := pg_temp.visible();
  if v <> 'med.pdf,orphan.pdf,train.pdf,warn.pdf' then raise exception 'FAIL: owner sees [%], expected all four', v; end if;
  raise notice 'PASS: an employee reads all of their own files';
end $$;
reset role; reset request.jwt.claims;

-- Another employee, and another tenant's admin: nothing.
select pg_temp.act_as('00000000-0000-0000-0000-0000000000e7', 'employee');
do $$
declare v text; begin
  v := pg_temp.visible();
  if v <> '(none)' then raise exception 'SECURITY_FAILURE: another employee reads [%]', v; end if;
  raise notice 'PASS: an employee cannot read a colleague''s files';
end $$;
reset role; reset request.jwt.claims;

select pg_temp.act_as('00000000-0000-0000-0000-0000000000e8', 'organization_administrator');
do $$
declare v text; begin
  v := pg_temp.visible();
  if v <> '(none)' then raise exception 'SECURITY_FAILURE: another tenant''s admin reads [%]', v; end if;
  raise notice 'PASS: another tenant''s administrator reads nothing';
end $$;
reset role; reset request.jwt.claims;

-- Platform administrators keep full read access to files with metadata.
select pg_temp.act_as('00000000-0000-0000-0000-0000000000e9', 'platform_administrator');
do $$
declare v text; begin
  v := pg_temp.visible();
  if v <> 'med.pdf,train.pdf,warn.pdf' then raise exception 'FAIL: platform admin sees [%], expected med,train,warn', v; end if;
  raise notice 'PASS: platform administrator reads files that have metadata rows';
end $$;
reset role; reset request.jwt.claims;

-- A deactivated hr_user (stale JWT) loses storage access too.
update public.profiles set status = 'inactive' where id = '00000000-0000-0000-0000-0000000000e4';
select pg_temp.act_as('00000000-0000-0000-0000-0000000000e4', 'hr_user');
do $$
declare v text; begin
  v := pg_temp.visible();
  if v <> '(none)' then raise exception 'SECURITY_FAILURE: deactivated hr_user still reads [%]', v; end if;
  raise notice 'PASS: a deactivated hr_user reads no storage objects';
end $$;
reset role; reset request.jwt.claims;

rollback;
