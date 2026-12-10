-- Attendance integrity: at most one attendance record per (employee, shift).
--
-- Before this, only "one OPEN record per employee" was enforced, so a retried
-- request, a double click or a clock-out/clock-in sequence could create several
-- closed records against the same shift and double-count worked hours, pay and
-- SLA figures.
--
-- Safety: nothing is deleted. If duplicates already exist the migration stops
-- with a clear message so they can be reconciled by a person first (they affect
-- pay), instead of silently choosing a winner.
--
-- Resuming a shift after clocking out is done through an attendance correction,
-- which is audited, not by creating a second record.

do $guard$
declare
  v_groups integer;
begin
  select count(*) into v_groups from (
    select employee_id, shift_id
    from public.attendance_records
    where shift_id is not null
    group by employee_id, shift_id
    having count(*) > 1
  ) d;
  if v_groups > 0 then
    raise exception 'attendance_records has % employee/shift pairs with more than one record; reconcile them before applying this migration', v_groups;
  end if;
end
$guard$;

create unique index attendance_records_one_per_shift_idx
  on public.attendance_records (employee_id, shift_id)
  where shift_id is not null;

comment on index public.attendance_records_one_per_shift_idx is
  'One attendance record per employee per shift. Concurrent or retried clock-ins for the same shift fail with unique_violation; clock_in reports it as already_recorded.';

-- clock_in: report a duplicate for the same shift as a clear business error,
-- and tolerate the race where two requests pass the existence checks together
-- (the unique index is the real guard).
do $patch$
declare
  v_def text;
  v_new text;
begin
  select pg_get_functiondef('public.clock_in(uuid, uuid, uuid)'::regprocedure) into v_def;

  v_new := replace(
    v_def,
    $old$  insert into public.attendance_records (tenant_id, shift_id, site_id, employee_id, status, clock_in_at, recorded_by)
  values (v_tenant_id, p_shift_id, p_site_id, p_employee_id, 'unconfirmed', now(), auth.uid())
  returning * into v_result;$old$,
    $new$  if p_shift_id is not null and exists (select 1 from public.attendance_records where employee_id = p_employee_id and shift_id = p_shift_id) then
    raise exception 'already_recorded: attendance for this shift has already been recorded; request a correction to change it';
  end if;

  begin
    insert into public.attendance_records (tenant_id, shift_id, site_id, employee_id, status, clock_in_at, recorded_by)
    values (v_tenant_id, p_shift_id, p_site_id, p_employee_id, 'unconfirmed', now(), auth.uid())
    returning * into v_result;
  exception when unique_violation then
    raise exception 'already_recorded: attendance for this shift has already been recorded; request a correction to change it';
  end;$new$
  );

  if v_new = v_def then
    raise exception 'clock_in patch did not apply: expected insert statement not found';
  end if;

  execute v_new;
end
$patch$;
