-- Role-only RLS branches must still be tenant-scoped.
--
-- Regression for policies that checked app_metadata.role but not the row's
-- tenant: an hr_user (or, for sensitive documents, an organization
-- administrator) of one organisation could read/write another organisation's
-- employees, departments, positions and sensitive document metadata.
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
  ('00000000-0000-0000-0000-0000000000a1', 'Victim Org', 'active'),
  ('00000000-0000-0000-0000-0000000000a2', 'Attacker Org', 'active');

insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data) values
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000a3', 'authenticated', 'authenticated', 'hr-attacker@example.com', '{"role":"hr_user"}'),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000a4', 'authenticated', 'authenticated', 'admin-attacker@example.com', '{"role":"organization_administrator"}'),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000a5', 'authenticated', 'authenticated', 'hr-victim@example.com', '{"role":"hr_user"}');

insert into public.profiles (id, tenant_id, first_name, last_name, email, role, status) values
  ('00000000-0000-0000-0000-0000000000a3', '00000000-0000-0000-0000-0000000000a2', 'HR', 'Attacker', 'hr-attacker@example.com', 'hr_user', 'active'),
  ('00000000-0000-0000-0000-0000000000a4', '00000000-0000-0000-0000-0000000000a2', 'Admin', 'Attacker', 'admin-attacker@example.com', 'organization_administrator', 'active'),
  ('00000000-0000-0000-0000-0000000000a5', '00000000-0000-0000-0000-0000000000a1', 'HR', 'Victim', 'hr-victim@example.com', 'hr_user', 'active');

insert into public.departments (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000000004a1', '00000000-0000-0000-0000-0000000000a1', 'Victim Dept');
insert into public.positions (id, tenant_id, title) values
  ('00000000-0000-0000-0000-0000000003a1', '00000000-0000-0000-0000-0000000000a1', 'Victim Position');
insert into public.employees (id, tenant_id, employee_number, first_name, last_name, employment_start_date) values
  ('00000000-0000-0000-0000-0000000005a1', '00000000-0000-0000-0000-0000000000a1', 'V001', 'Victim', 'Employee', current_date);
insert into public.employee_documents (id, tenant_id, employee_id, document_type, file_name, mime_type, file_size_bytes, storage_path) values
  ('00000000-0000-0000-0000-0000000006a1', '00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000005a1', 'medical', 'med.pdf', 'application/pdf', 100,
   '00000000-0000-0000-0000-0000000000a1/00000000-0000-0000-0000-0000000005a1/med.pdf');

-- Attacker-tenant hr_user.
select pg_temp.act_as('00000000-0000-0000-0000-0000000000a3', 'hr_user');
do $$
declare v_count int;
begin
  select count(*) into v_count from public.employees where tenant_id = '00000000-0000-0000-0000-0000000000a1';
  if v_count <> 0 then raise exception 'SECURITY_FAILURE: hr_user reads % employees of another tenant', v_count; end if;
  select count(*) into v_count from public.departments where tenant_id = '00000000-0000-0000-0000-0000000000a1';
  if v_count <> 0 then raise exception 'SECURITY_FAILURE: hr_user reads another tenant''s departments'; end if;
  select count(*) into v_count from public.positions where tenant_id = '00000000-0000-0000-0000-0000000000a1';
  if v_count <> 0 then raise exception 'SECURITY_FAILURE: hr_user reads another tenant''s positions'; end if;
  select count(*) into v_count from public.employee_documents;
  if v_count <> 0 then raise exception 'SECURITY_FAILURE: hr_user reads % document rows of another tenant', v_count; end if;
  raise notice 'PASS: hr_user of another tenant reads no employees, departments, positions or documents';

  update public.employees set last_name = 'PWNED' where id = '00000000-0000-0000-0000-0000000005a1';
  get diagnostics v_count = row_count;
  if v_count <> 0 then raise exception 'SECURITY_FAILURE: hr_user updated another tenant''s employee'; end if;
  update public.departments set name = 'PWNED' where id = '00000000-0000-0000-0000-0000000004a1';
  get diagnostics v_count = row_count;
  if v_count <> 0 then raise exception 'SECURITY_FAILURE: hr_user updated another tenant''s department'; end if;
  update public.positions set title = 'PWNED' where id = '00000000-0000-0000-0000-0000000003a1';
  get diagnostics v_count = row_count;
  if v_count <> 0 then raise exception 'SECURITY_FAILURE: hr_user updated another tenant''s position'; end if;
  delete from public.employees where id = '00000000-0000-0000-0000-0000000005a1';
  get diagnostics v_count = row_count;
  if v_count <> 0 then raise exception 'SECURITY_FAILURE: hr_user deleted another tenant''s employee'; end if;
  raise notice 'PASS: hr_user of another tenant cannot update or delete employees, departments or positions';
end $$;

do $$
begin
  begin
    insert into public.departments (tenant_id, name) values ('00000000-0000-0000-0000-0000000000a1', 'injected');
    raise exception 'SECURITY_FAILURE: hr_user inserted a department into another tenant';
  exception when others then
    if sqlerrm like 'SECURITY_FAILURE%' then raise; end if;
    raise notice 'PASS: hr_user cannot insert a department into another tenant (%)', sqlerrm;
  end;
  begin
    insert into public.employees (tenant_id, employee_number, first_name, last_name, employment_start_date)
    values ('00000000-0000-0000-0000-0000000000a1', 'X999', 'Injected', 'Employee', current_date);
    raise exception 'SECURITY_FAILURE: hr_user inserted an employee into another tenant';
  exception when others then
    if sqlerrm like 'SECURITY_FAILURE%' then raise; end if;
    raise notice 'PASS: hr_user cannot insert an employee into another tenant (%)', sqlerrm;
  end;
end $$;
reset role; reset request.jwt.claims;

-- Attacker-tenant organization administrator and sensitive documents.
select pg_temp.act_as('00000000-0000-0000-0000-0000000000a4', 'organization_administrator');
do $$
declare v_count int;
begin
  select count(*) into v_count from public.employee_documents;
  if v_count <> 0 then raise exception 'SECURITY_FAILURE: org admin reads % sensitive document rows of another tenant', v_count; end if;
  raise notice 'PASS: organization_administrator of another tenant reads no sensitive document rows';
end $$;
reset role; reset request.jwt.claims;

-- Positive control: the victim tenant's own hr_user keeps full access.
select pg_temp.act_as('00000000-0000-0000-0000-0000000000a5', 'hr_user');
do $$
declare v_count int;
begin
  select count(*) into v_count from public.employees where tenant_id = '00000000-0000-0000-0000-0000000000a1';
  if v_count <> 1 then raise exception 'FAIL: own-tenant hr_user should read 1 employee, saw %', v_count; end if;
  select count(*) into v_count from public.employee_documents;
  if v_count <> 1 then raise exception 'FAIL: own-tenant hr_user should read the medical document row, saw %', v_count; end if;

  update public.employees set last_name = 'Renamed' where id = '00000000-0000-0000-0000-0000000005a1';
  get diagnostics v_count = row_count;
  if v_count <> 1 then raise exception 'FAIL: own-tenant hr_user could not update an employee'; end if;
  insert into public.departments (tenant_id, name) values ('00000000-0000-0000-0000-0000000000a1', 'New Dept');
  insert into public.positions (tenant_id, title) values ('00000000-0000-0000-0000-0000000000a1', 'New Position');
  insert into public.employees (tenant_id, employee_number, first_name, last_name, employment_start_date)
  values ('00000000-0000-0000-0000-0000000000a1', 'V002', 'New', 'Hire', current_date);
  raise notice 'PASS: hr_user keeps full access inside their own tenant';
end $$;
reset role; reset request.jwt.claims;

rollback;
