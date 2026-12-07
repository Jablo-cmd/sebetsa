-- Sebetsa showcase dataset.
--
-- Fictional organisation, clients, sites, people and activity so every module
-- has realistic data to demonstrate. Builds on supabase/seed.sql (the
-- "Demo Facilities Group" tenant). Dates are relative to the day it is run.
--
-- NOT a migration: apply it by hand to a demo/showcase project only.
-- Guarded: running it twice is a no-op. Contains no real people or credentials.
-- Demo logins are created in the second block; the password is substituted in
-- at run time for the token __DEMO_PASSWORD__ and is never committed.

-- ---------------------------------------------------------------------------
-- 1. Organisation data
-- ---------------------------------------------------------------------------
do $seed$
declare
  t constant uuid := '00000000-0000-4000-8000-000000000001';
  tz constant text := 'Africa/Johannesburg';
  first_names constant text[] := array['Thabo','Naledi','Sipho','Lerato','Pieter','Zanele','Johan','Nomvula','Kagiso','Anele','Willem','Palesa','Tshepo','Ayanda','Riaan','Dineo','Mpho','Karabo','Francois','Lindiwe','Bongani','Refilwe','Andile','Elmarie','Themba','Busisiwe','Gerhard','Nokuthula','Sibusiso','Mandisa'];
  last_names constant text[] := array['Mokoena','Dlamini','Naidoo','van der Merwe','Khumalo','Pillay','Botha','Nkosi','Molefe','Jacobs','Sithole','Govender','Mahlangu','Steyn','Radebe','Ndlovu','Cele','Fourie','Zulu','Mthembu','Maseko','Peters','Tau','Venter'];
begin
  if exists (select 1 from public.employees where tenant_id = t and employee_number = 'SB-0001') then
    raise notice 'Showcase data already present - skipping.';
    return;
  end if;

  update public.organizations set name = 'Demo Facilities Group', timezone = tz where id = t;

  -- Regions, clients, sites ------------------------------------------------
  insert into public.regions (tenant_id, name, code) values
    (t, 'Gauteng South', 'GP-S'), (t, 'Western Cape', 'WC'), (t, 'KwaZulu-Natal', 'KZN')
  on conflict (tenant_id, name) do nothing;

  insert into public.clients (tenant_id, region_id, name, industry, primary_contact_name, primary_contact_email, primary_contact_phone, status)
  select t, r.id, v.name, v.industry, v.contact, v.email, v.phone, 'active'
    from (values
      ('Apex Retail Holdings',   'Gauteng North', 'Retail',        'Nomsa Radebe',  'nomsa.radebe@apex.demo.sebetsa.local',  '+27115550101'),
      ('Blue Crane Logistics',   'Gauteng South', 'Logistics',     'Hennie Visser', 'hennie.visser@bluecrane.demo.sebetsa.local', '+27115550102'),
      ('Karoo Medical Centre',   'Western Cape',  'Healthcare',    'Dr Amina Isaacs','amina.isaacs@karoomed.demo.sebetsa.local', '+27215550103'),
      ('Harbour View Hotels',    'KwaZulu-Natal', 'Hospitality',   'Sandile Mkhize','sandile.mkhize@harbourview.demo.sebetsa.local', '+27315550104'),
      ('Summit Education Trust', 'Gauteng North', 'Education',     'Karen Oosthuizen','karen.o@summit.demo.sebetsa.local', '+27125550105')
    ) v(name, region, industry, contact, email, phone)
    join public.regions r on r.tenant_id = t and r.name = v.region;

  insert into public.client_contacts (tenant_id, client_id, name, role_title, email, phone, is_primary)
  select t, c.id, c.primary_contact_name, 'Facilities Manager', c.primary_contact_email, c.primary_contact_phone, true
    from public.clients c where c.tenant_id = t and c.primary_contact_name is not null;

  insert into public.sites (tenant_id, client_id, region_id, name, address, site_type, status)
  select t, c.id, r.id, v.name, v.address, v.site_type, 'active'
    from (values
      ('Sandton Retail Mall',      'Apex Retail Holdings',   'Gauteng North', 'Sandton, Johannesburg',     'Retail'),
      ('Pretoria East Plaza',      'Apex Retail Holdings',   'Gauteng North', 'Menlyn, Pretoria',          'Retail'),
      ('Midrand Distribution Hub', 'Blue Crane Logistics',   'Gauteng South', 'Midrand, Johannesburg',     'Warehouse'),
      ('Germiston Cold Storage',   'Blue Crane Logistics',   'Gauteng South', 'Germiston, Ekurhuleni',     'Warehouse'),
      ('Karoo Day Hospital',       'Karoo Medical Centre',   'Western Cape',  'Bellville, Cape Town',      'Healthcare'),
      ('Karoo Specialist Clinic',  'Karoo Medical Centre',   'Western Cape',  'Claremont, Cape Town',      'Healthcare'),
      ('Harbour View Durban',      'Harbour View Hotels',    'KwaZulu-Natal', 'Umhlanga, Durban',          'Hotel'),
      ('Harbour View Ballito',     'Harbour View Hotels',    'KwaZulu-Natal', 'Ballito, KwaDukuza',        'Hotel'),
      ('Summit Primary Campus',    'Summit Education Trust', 'Gauteng North', 'Centurion, Pretoria',       'School'),
      ('Summit High Campus',       'Summit Education Trust', 'Gauteng North', 'Centurion, Pretoria',       'School')
    ) v(name, client, region, address, site_type)
    join public.clients c on c.tenant_id = t and c.name = v.client
    join public.regions r on r.tenant_id = t and r.name = v.region;

  -- Structure: departments, positions --------------------------------------
  insert into public.departments (tenant_id, name) values
    (t, 'Cleaning Services'), (t, 'Security'), (t, 'Maintenance'), (t, 'HR & Admin')
  on conflict (tenant_id, name) do nothing;

  insert into public.positions (tenant_id, department_id, title)
  select t, d.id, v.title
    from (values
      ('Operations','Operations Manager'), ('Operations','Team Leader'),
      ('Cleaning Services','Cleaner'), ('Cleaning Services','Cleaning Supervisor'),
      ('Security','Security Officer'), ('Security','Control Room Operator'),
      ('Maintenance','Technician'), ('Maintenance','Groundskeeper'),
      ('HR & Admin','HR Officer')
    ) v(dept, title)
    join public.departments d on d.tenant_id = t and d.name = v.dept
  on conflict (tenant_id, title) do nothing;

  -- Employees: SB-0001..SB-0040 ---------------------------------------------
  -- 1 ops manager, 2-5 site supervisors, 6 HR, 7 cleaning supervisor, 8 team
  -- leader, 9-40 frontline staff spread across the ten sites.
  create temp table _sites on commit drop as
    select id, region_id, row_number() over (order by name) - 1 as idx from public.sites where tenant_id = t and name <> 'Demo Business Park';

  insert into public.employees (tenant_id, employee_number, first_name, last_name, email, phone, department_id, position_id, region_id, home_site_id, employment_type, employment_status, employment_start_date)
  select t,
         'SB-' || lpad(n::text, 4, '0'),
         first_names[1 + (n * 7) % array_length(first_names, 1)],
         last_names[1 + (n * 11) % array_length(last_names, 1)],
         'staff' || lpad(n::text, 2, '0') || '@demo.sebetsa.local',
         '+2771' || lpad((5550000 + n * 137)::text, 7, '0'),
         p.department_id, p.id, s.region_id, s.id,
         (case when n % 9 = 0 then 'contract' when n % 7 = 0 then 'part_time' else 'full_time' end)::public.employment_type,
         (case when n = 37 then 'on_leave' else 'active' end)::public.employment_status,
         current_date - (200 + n * 23)
    from generate_series(1, 40) n
    join _sites s on s.idx = (n % 10)
    join public.positions p on p.tenant_id = t and p.title = (case
         when n = 1 then 'Operations Manager'
         when n between 2 and 5 then 'Site Supervisor'
         when n = 6 then 'HR Officer'
         when n = 7 then 'Cleaning Supervisor'
         when n = 8 then 'Team Leader'
         else (array['Cleaner','Security Officer','Technician','Groundskeeper','Control Room Operator','Cleaner','Security Officer','Cleaner'])[1 + n % 8] end);

  -- site supervisors SB-0002..0005 look after sites by index
  update public.employees e
     set supervisor_id = (select id from public.employees where tenant_id = t and employee_number = 'SB-000' || (2 + (s.idx % 4)))
    from _sites s
   where e.tenant_id = t and e.home_site_id = s.id
     and e.employee_number not in ('SB-0001','SB-0002','SB-0003','SB-0004','SB-0005','DEMO-0001');
  update public.employees set supervisor_id = (select id from public.employees where tenant_id = t and employee_number = 'SB-0001')
   where tenant_id = t and employee_number in ('SB-0002','SB-0003','SB-0004','SB-0005','SB-0006','SB-0007','SB-0008');

  -- Teams and site assignments ---------------------------------------------
  insert into public.teams (tenant_id, site_id, name, lead_employee_id, status)
  select t, s.id, si.name || ' Crew',
         (select id from public.employees where tenant_id = t and employee_number = 'SB-000' || (2 + (s.idx % 4))), 'active'
    from _sites s join public.sites si on si.id = s.id;

  insert into public.team_members (team_id, employee_id, tenant_id)
  select tm.id, e.id, t
    from public.employees e
    join public.teams tm on tm.tenant_id = t and tm.site_id = e.home_site_id
   where e.tenant_id = t and e.employee_number ~ '^SB-' and e.employee_number > 'SB-0008'
  on conflict do nothing;

  insert into public.site_assignments (tenant_id, site_id, employee_id, role_on_site, start_date)
  select t, e.home_site_id, e.id, p.title, current_date - 120
    from public.employees e join public.positions p on p.id = e.position_id
   where e.tenant_id = t and e.employee_number ~ '^SB-' and e.home_site_id is not null;

  insert into public.site_staffing_requirements (tenant_id, site_id, label, required_count)
  select t, s.id, v.label, v.n
    from _sites s cross join (values ('Day shift operations', 3), ('Night security', 1)) v(label, n)
  on conflict do nothing;

  -- Shifts and attendance ---------------------------------------------------
  insert into public.shift_definitions (tenant_id, name, start_time, end_time, is_overnight, break_minutes) values
    (t, 'Day', '06:00', '14:00', false, 30), (t, 'Afternoon', '14:00', '22:00', false, 30), (t, 'Night', '22:00', '06:00', true, 45)
  on conflict (tenant_id, name) do nothing;

  create temp table _defs on commit drop as
    select id, start_time, end_time, is_overnight, break_minutes, row_number() over (order by start_time) - 1 as idx
      from public.shift_definitions where tenant_id = t and name in ('Day','Afternoon','Night');

  insert into public.shifts (tenant_id, site_id, employee_id, supervisor_id, starts_at, ends_at, status, shift_definition_id)
  select t, e.home_site_id, e.id, e.supervisor_id,
         ((current_date + d) + df.start_time) at time zone tz,
         ((current_date + d + case when df.is_overnight then 1 else 0 end) + df.end_time) at time zone tz,
         (case when d < 0 then (case when (n + d) % 23 = 0 then 'cancelled' else 'completed' end)
               when d = 0 then 'confirmed' else 'scheduled' end)::public.shift_status,
         df.id
    from generate_series(9, 40) n
    join public.employees e on e.tenant_id = t and e.employee_number = 'SB-' || lpad(n::text, 4, '0')
    join _defs df on df.idx = (n % 3)
    cross join generate_series(-10, 7) d
   where (d + n) % 7 not in (5, 6);

  insert into public.attendance_records (tenant_id, shift_id, site_id, employee_id, status, clock_in_at, clock_out_at, late_minutes, early_departure_minutes, worked_minutes, overtime_minutes)
  select t, sh.id, sh.site_id, sh.employee_id, x.status,
         case when x.status in ('present','late') then sh.starts_at + make_interval(mins => x.late) end,
         case when x.status in ('present','late') and sh.ends_at < now() then sh.ends_at + make_interval(mins => x.ot) end,
         case when x.status in ('present','late') then x.late else 0 end,
         0,
         case when x.status in ('present','late') and sh.ends_at < now()
              then (extract(epoch from (sh.ends_at - sh.starts_at))/60)::int - x.late - df.break_minutes + x.ot else null end,
         case when x.status in ('present','late') and sh.ends_at < now() then x.ot else 0 end
    from public.shifts sh
    join _defs df on df.id = sh.shift_definition_id
    cross join lateral (
      select (case when sh.starts_at > now() then 'unconfirmed'
                   when abs(hashtext(sh.id::text)) % 20 = 0 then 'absent'
                   when abs(hashtext(sh.id::text)) % 25 = 1 then 'excused'
                   when abs(hashtext(sh.id::text)) % 5 = 0 then 'late'
                   else 'present' end)::public.attendance_status as status,
             (case when abs(hashtext(sh.id::text)) % 5 = 0 then 8 + abs(hashtext(sh.id::text)) % 20 else 0 end) as late,
             (case when abs(hashtext(sh.id::text)) % 6 = 0 then 15 + abs(hashtext(sh.id::text)) % 45 else 0 end) as ot
    ) x
   where sh.tenant_id = t and sh.status <> 'cancelled' and sh.starts_at < now() + interval '8 hours';

  -- Tasks -------------------------------------------------------------------
  insert into public.task_templates (tenant_id, site_id, title, description, priority, expected_duration_minutes, requires_evidence, recurrence_frequency, status)
  select t, s.id, v.title, v.descr, v.prio::public.task_priority, v.mins, true, v.freq, 'active'
    from _sites s cross join (values
      ('Daily washroom inspection', 'Inspect and restock all washrooms; record condition.', 'normal', 45, 'daily'),
      ('Weekly fire equipment check', 'Check extinguishers, signage and exits.', 'high', 60, 'weekly')
    ) v(title, descr, prio, mins, freq);

  insert into public.tasks (tenant_id, site_id, assignee_id, supervisor_id, title, description, priority, status, due_at, completed_at, completed_by, requires_evidence)
  select t, s.id, a.id, a.supervisor_id,
         (array['Deep clean entrance and lobby','Replace faulty lighting in car park','Security patrol - perimeter','Restock consumables store','Service HVAC filters','Inspect emergency exits','Window cleaning - level 2','Waste room sanitation'])[1 + (s.idx + k) % 8],
         'Showcase task generated for demonstration.',
         (array['normal','high','low','urgent','normal','high'])[k]::public.task_priority,
         (array['completed','verified','in_progress','open','open','escalated'])[k]::public.task_status,
         now() + make_interval(days => (k - 3), hours => (s.idx % 5)::int),
         case when k in (1, 2) then now() - make_interval(days => k, hours => 2) end,
         null,
         k in (2, 4)
    from _sites s
    cross join generate_series(1, 6) k
    cross join lateral (
      select e.id, e.supervisor_id from public.employees e
       where e.tenant_id = t and e.home_site_id = s.id and e.employee_number > 'SB-0008'
       order by e.employee_number offset (k % 2) limit 1) a;

  insert into public.task_checklist_items (tenant_id, task_id, label, sort_order, is_completed, completed_at)
  select t, tk.id, v.label, v.ord, (tk.status in ('completed','verified') or (tk.status = 'in_progress' and v.ord = 1)), case when tk.status in ('completed','verified') then now() - interval '1 day' end
    from public.tasks tk cross join (values (1, 'Arrive and sign in'), (2, 'Complete the work'), (3, 'Photograph and log outcome')) v(ord, label)
   where tk.tenant_id = t and tk.priority in ('high','urgent');

  -- Leave -------------------------------------------------------------------
  insert into public.leave_balances (tenant_id, employee_id, leave_type_id, period_year, opening_balance, accrued, used, pending, adjustment, carried_over)
  select t, e.id, lt.id, extract(year from current_date)::int, 0,
         lt.default_annual_days, (e.id::text <> '') :: int * (abs(hashtext(e.id::text)) % 8), 0, 0, 0
    from public.employees e
    join public.leave_types lt on lt.tenant_id = t and lt.name in ('Annual', 'Sick')
   where e.tenant_id = t and e.employee_number ~ '^SB-'
  on conflict do nothing;

  insert into public.leave_requests (tenant_id, employee_id, leave_type_id, start_date, end_date, reason, status, decided_at, decision_notes)
  select t, e.id, lt.id, current_date + v.s, current_date + v.e, v.reason, v.status::public.leave_status,
         case when v.status <> 'pending' then now() - interval '2 days' end,
         case when v.status = 'rejected' then 'Insufficient cover for the period.' when v.status = 'approved' then 'Approved.' end
    from (values
      ('SB-0010', 'Annual', 12, 16, 'Family holiday',        'approved'),
      ('SB-0011', 'Annual', 20, 24, 'Wedding in Durban',      'pending'),
      ('SB-0013', 'Sick',  -45, -44, 'Flu',                  'approved'),
      ('SB-0014', 'Annual', 30, 35, 'Travel',                'pending'),
      ('SB-0015', 'Annual', 14, 15, 'Personal',              'rejected'),
      ('SB-0017', 'Annual', 25, 27, 'Moving house',          'approved'),
      ('SB-0019', 'Sick',  -60, -58, 'Medical procedure',    'approved'),
      ('SB-0021', 'Annual', 40, 44, 'Festive break',         'pending'),
      ('SB-0023', 'Annual', 18, 19, 'Graduation',            'approved'),
      ('SB-0025', 'Annual', 33, 36, 'Family visit',          'pending')
    ) v(emp, ltype, s, e, reason, status)
    join public.employees e on e.tenant_id = t and e.employee_number = v.emp
    join public.leave_types lt on lt.tenant_id = t and lt.name = v.ltype;

  -- Incidents ---------------------------------------------------------------
  insert into public.incidents (tenant_id, reference_number, site_id, category, severity, status, occurred_at, description, investigation_notes, corrective_action_summary, closed_at)
  select t, 'INC-' || to_char(current_date, 'YYYY') || '-' || lpad(v.n::text, 3, '0'), s.id,
         v.cat::public.incident_category, v.sev::public.incident_severity, v.status::public.incident_status,
         now() - make_interval(days => v.ago, hours => v.n),
         v.descr,
         case when v.status in ('investigating','corrective_action','pending_closure','closed') then 'Statements collected; CCTV reviewed.' end,
         case when v.status in ('corrective_action','pending_closure','closed') then 'Signage updated and staff briefed.' end,
         case when v.status = 'closed' then now() - make_interval(days => greatest(v.ago - 2, 0)) end
    from (values
      (1,  'workplace_safety',  'medium',   'closed',            20, 0, 'Wet floor slip reported near food court; no injury.'),
      (2,  'near_miss',         'low',      'closed',            18, 1, 'Falling signage nearly struck a cleaner.'),
      (3,  'security',          'high',     'corrective_action',  9, 2, 'Unauthorised access attempt at loading bay after hours.'),
      (4,  'property_damage',   'medium',   'investigating',      6, 3, 'Delivery vehicle damaged boom gate.'),
      (5,  'client_incident',   'low',      'acknowledged',       4, 4, 'Client complaint about missed afternoon clean.'),
      (6,  'workplace_safety',  'critical', 'investigating',      3, 5, 'Chemical spill in storeroom; area evacuated.'),
      (7,  'operational_other', 'low',      'reported',           1, 6, 'Late relief caused short-staffed shift.'),
      (8,  'security',          'medium',   'pending_closure',   12, 7, 'Suspicious vehicle loitering at perimeter.'),
      (9,  'near_miss',         'medium',   'closed',            25, 8, 'Trip hazard from loose cabling in server room.'),
      (10, 'property_damage',   'high',     'corrective_action',  8, 9, 'Water leak damaged stock in cold storage.'),
      (11, 'workplace_safety',  'low',      'reported',           0, 1, 'Minor cut during equipment cleaning; first aid applied.'),
      (12, 'client_incident',   'medium',   'acknowledged',       2, 2, 'Hotel guest reported unattended luggage.')
    ) v(n, cat, sev, status, ago, sidx, descr)
    join _sites s on s.idx = v.sidx;

  insert into public.incident_actions (tenant_id, incident_id, description, due_date, status, completed_at)
  select t, i.id, v.descr, current_date + v.due, v.status::public.incident_action_status, case when v.status in ('completed','verified') then now() - interval '1 day' end
    from public.incidents i
    join (values
      ('INC-' || to_char(current_date, 'YYYY') || '-003', 'Install motion lighting at loading bay', 5,  'in_progress'),
      ('INC-' || to_char(current_date, 'YYYY') || '-003', 'Brief security team on access procedure',  -2, 'completed'),
      ('INC-' || to_char(current_date, 'YYYY') || '-010', 'Repair roof drainage above cold room',      7,  'open'),
      ('INC-' || to_char(current_date, 'YYYY') || '-008', 'Review perimeter patrol frequency',         -4, 'verified')
    ) v(ref, descr, due, status) on v.ref = i.reference_number
   where i.tenant_id = t;

  -- Compliance --------------------------------------------------------------
  insert into public.compliance_requirements (tenant_id, name, category, description, applies_to_scope, recurrence_interval_days, is_active)
  values
    (t, 'Fire safety certificate',   'Safety',     'Annual fire safety inspection and certificate.', 'site', 365, true),
    (t, 'PSIRA registration',        'Regulatory', 'Security officer registration up to date.',      'site', 365, true),
    (t, 'First aid coverage',        'Safety',     'Certified first aider on every shift.',          'site', 180, true),
    (t, 'COIDA letter of good standing', 'Regulatory', 'Workmen''s compensation compliance.',        'site', 365, true),
    (t, 'Chemical handling register', 'Safety',    'Safety data sheets and storage audit.',          'site',  90, true),
    (t, 'B-BBEE certificate',        'Regulatory', 'Current B-BBEE verification certificate.',       'site', 365, true)
  on conflict (tenant_id, name) do nothing;

  insert into public.compliance_records (tenant_id, requirement_id, site_id, status, due_date, completed_date, expiry_date, notes)
  select t, r.id, s.id,
         (case m when 0 then 'compliant' when 1 then 'compliant' when 2 then 'in_progress' when 3 then 'expired' when 4 then 'pending' else 'non_compliant' end)::public.compliance_status,
         current_date + (m * 9 - 18),
         case when m in (0, 1) then current_date - (m * 15 + 10) end,
         case when m in (0, 1) then current_date + (180 + m * 60) when m = 3 then current_date - 12 end,
         'Showcase compliance record.'
    from public.compliance_requirements r
    join _sites s on s.idx < 5
    cross join lateral (select abs(hashtext(r.id::text || s.id::text)) % 6) x(m)
   where r.tenant_id = t;

  -- Assets, inventory, procurement ------------------------------------------
  insert into public.assets (tenant_id, asset_number, name, category, serial_number, site_id, status, condition, acquisition_date, acquisition_cost)
  select t, 'AST-' || lpad(n::text, 4, '0'),
         (array['Industrial vacuum cleaner','Floor scrubber','Two-way radio','Handheld metal detector','Pressure washer','Cleaning trolley','Body camera','Ride-on sweeper','Torch (rechargeable)','Ladder (3m)','Laptop - control room','First aid kit (site)','Generator 5kVA','Floor polisher'])[n],
         (array['Equipment','Equipment','Communications','Security','Equipment','Equipment','Security','Equipment','Security','Equipment','IT','Safety','Equipment','Equipment'])[n],
         'SN-' || (100000 + n * 7919),
         s.id,
         (array['assigned','assigned','assigned','available','maintenance','assigned','assigned','available','assigned','available','assigned','available','damaged','assigned'])[n]::public.asset_status,
         (array['Good','Good','Good','New','Needs service','Fair','Good','Good','Good','Fair','Good','New','Damaged','Good'])[n],
         current_date - (60 + n * 41), (800 + n * 950)::numeric
    from generate_series(1, 14) n join _sites s on s.idx = (n % 10);

  insert into public.asset_assignments (tenant_id, asset_id, assigned_to_employee_id, assigned_at, condition_at_assignment, reason)
  select t, a.id, e.id, now() - interval '30 days', a.condition, 'Allocated for daily duties'
    from public.assets a
    join lateral (select id from public.employees where tenant_id = t and home_site_id = a.site_id and employee_number > 'SB-0008' order by employee_number limit 1) e on true
   where a.tenant_id = t and a.status = 'assigned';
  update public.assets a set custodian_employee_id = aa.assigned_to_employee_id
    from public.asset_assignments aa where aa.asset_id = a.id and aa.returned_at is null and a.tenant_id = t;

  insert into public.inventory_items (tenant_id, sku, name, category, unit, reorder_threshold, is_active) values
    (t, 'CLN-001', 'Multi-surface cleaner 5L',  'Chemicals',   'litre', 20, true),
    (t, 'CLN-002', 'Toilet paper (case of 48)', 'Consumables', 'case',  10, true),
    (t, 'CLN-003', 'Bin liners (roll of 100)',  'Consumables', 'roll',  30, true),
    (t, 'SAF-001', 'Nitrile gloves (box)',      'PPE',         'box',   15, true),
    (t, 'SAF-002', 'High-visibility vest',      'PPE',         'each',  12, true),
    (t, 'MNT-001', 'LED tube 18W',              'Maintenance', 'each',  25, true),
    (t, 'CLN-004', 'Mop heads',                 'Equipment',   'each',  20, true),
    (t, 'SAF-003', 'Hand sanitiser 500ml',      'Consumables', 'each',  40, true)
  on conflict (tenant_id, sku) do nothing;

  insert into public.inventory_movements (tenant_id, item_id, site_id, movement_type, quantity, reference)
  select t, i.id, s.id, 'receipt', (30 + abs(hashtext(i.id::text || s.id::text)) % 90), 'PO-' || (1000 + s.idx)
    from public.inventory_items i join _sites s on s.idx < 4 where i.tenant_id = t;
  insert into public.inventory_movements (tenant_id, item_id, site_id, movement_type, quantity, reference)
  select t, i.id, s.id, 'issue', (5 + abs(hashtext(s.id::text || i.id::text)) % 35), 'Weekly issue'
    from public.inventory_items i join _sites s on s.idx < 4 where i.tenant_id = t;

  insert into public.procurement_requests (tenant_id, site_id, item_description, quantity, estimated_cost, status, approved_at, rejected_reason)
  select t, s.id, v.descr, v.qty, v.cost, v.status::public.procurement_status,
         case when v.status in ('approved','ordered','received','completed') then now() - interval '3 days' end,
         case when v.status = 'rejected' then 'Over budget - resubmit with quotes.' end
    from (values
      (0, 'Replacement floor scrubber batteries', 4,  6800, 'submitted'),
      (1, 'Uniform set - 10 staff',              10,  9500, 'approved'),
      (2, 'Two-way radios',                       6, 14400, 'ordered'),
      (3, 'Fire extinguisher refills',           12,  4200, 'received'),
      (4, 'Window cleaning equipment',            3,  3100, 'rejected'),
      (5, 'PPE restock - gloves and vests',      80,  7600, 'requested'),
      (6, 'Trolley replacement wheels',          20,  2400, 'completed'),
      (7, 'CCTV camera - loading bay',            2, 11800, 'submitted')
    ) v(sidx, descr, qty, cost, status) join _sites s on s.idx = v.sidx;

  -- Contracts and SLAs ------------------------------------------------------
  insert into public.contracts (tenant_id, client_id, contract_number, start_date, end_date, status, sla_notes)
  select t, c.id, 'SB-C-' || to_char(current_date, 'YYYY') || '-' || lpad(row_number() over (order by c.name)::text, 3, '0'),
         current_date - 300, current_date + (case row_number() over (order by c.name) when 2 then 25 else 330 end),
         (case row_number() over (order by c.name) when 2 then 'expiring' else 'active' end)::public.contract_status,
         'Standard facilities management SLA.'
    from public.clients c where c.tenant_id = t and c.name <> 'Demo Property Group';

  insert into public.sla_definitions (tenant_id, contract_id, name, metric_type, target_value, threshold_operator, measurement_period, is_active)
  select t, ct.id, v.name, v.metric::public.sla_metric_type, v.target, v.op, 'monthly', true
    from public.contracts ct cross join (values
      ('Staffing fulfilment',          'staffing_fulfillment',        95.0, 'gte'),
      ('Task completion rate',         'task_completion_rate',        90.0, 'gte'),
      ('Incident response (hours)',    'incident_response_hours',      4.0, 'lte')
    ) v(name, metric, target, op)
   where ct.tenant_id = t;

  insert into public.sla_measurements (tenant_id, sla_definition_id, period_start, period_end, measured_value, target_met)
  select t, d.id, (date_trunc('month', current_date) - make_interval(months => m))::date,
         (date_trunc('month', current_date) - make_interval(months => m - 1) - interval '1 day')::date,
         v.val, (case when d.threshold_operator = 'gte' then v.val >= d.target_value else v.val <= d.target_value end)
    from public.sla_definitions d
    cross join generate_series(1, 3) m
    cross join lateral (select round((case when d.threshold_operator = 'gte' then d.target_value - 6 + (abs(hashtext(d.id::text || m::text)) % 100) / 12.0
                                           else d.target_value - 1.5 + (abs(hashtext(d.id::text || m::text)) % 100) / 30.0 end)::numeric, 1) as val) v
   where d.tenant_id = t;

  -- Workforce development ---------------------------------------------------
  insert into public.skills (tenant_id, name, category) values
    (t, 'Floor care machinery', 'Cleaning'), (t, 'Chemical safety', 'Safety'), (t, 'First aid (Level 1)', 'Safety'),
    (t, 'Access control', 'Security'), (t, 'CCTV monitoring', 'Security'), (t, 'Basic electrical', 'Maintenance'),
    (t, 'Team leadership', 'Management'), (t, 'Client communication', 'Management')
  on conflict (tenant_id, name) do nothing;

  insert into public.employee_skills (tenant_id, employee_id, skill_id, proficiency_level)
  select t, e.id, sk.id, (array['beginner','intermediate','advanced','expert'])[1 + abs(hashtext(e.id::text || sk.id::text)) % 4]::public.proficiency_level
    from public.employees e join public.skills sk on sk.tenant_id = t
   where e.tenant_id = t and e.employee_number ~ '^SB-' and abs(hashtext(e.id::text || sk.id::text)) % 3 = 0
  on conflict do nothing;

  insert into public.employee_qualifications (tenant_id, employee_id, credential_type, name, issuing_organization, issue_date, expiry_date, status)
  select t, e.id, 'certification', v.name, v.issuer, current_date - 400, current_date + v.exp, v.status::public.credential_status
    from public.employees e
    join (values
      ('SB-0012', 'First Aid Level 1',          'St John',          200, 'verified'),
      ('SB-0014', 'PSIRA Grade C',              'PSIRA',            320, 'verified'),
      ('SB-0016', 'PSIRA Grade B',              'PSIRA',             25, 'verified'),
      ('SB-0018', 'Working at Heights',         'SA Safety Council', -10, 'expired'),
      ('SB-0020', 'First Aid Level 2',          'St John',          150, 'pending_verification'),
      ('SB-0022', 'Wireman''s Licence',         'Dept of Labour',   500, 'verified')
    ) v(emp, name, issuer, exp, status) on v.emp = e.employee_number
   where e.tenant_id = t;

  insert into public.training_programs (tenant_id, name, description, category, is_active) values
    (t, 'Health and safety induction', 'Mandatory for all new starters.',          'Safety',     true),
    (t, 'Floor care and machinery',    'Safe operation of scrubbers and polishers.', 'Cleaning', true),
    (t, 'Conflict de-escalation',      'Handling difficult situations with clients.', 'Security',true),
    (t, 'Supervisor essentials',       'Rostering, reporting and coaching.',         'Management',true),
    (t, 'Fire marshal training',       'Evacuation procedures and equipment.',       'Safety',    true)
  on conflict (tenant_id, name) do nothing;

  insert into public.training_enrollments (tenant_id, training_program_id, employee_id, status, completed_at, result)
  select t, tp.id, e.id,
         (array['completed','completed','in_progress','scheduled','completed','failed'])[1 + abs(hashtext(e.id::text || tp.id::text)) % 6]::public.training_enrollment_status,
         case when abs(hashtext(e.id::text || tp.id::text)) % 6 in (0, 1, 4) then now() - interval '20 days' end,
         case when abs(hashtext(e.id::text || tp.id::text)) % 6 in (0, 1, 4) then 'Passed' end
    from public.training_programs tp
    join public.employees e on e.tenant_id = t and e.employee_number ~ '^SB-' and abs(hashtext(e.id::text || tp.id::text)) % 4 = 0
   where tp.tenant_id = t;

  insert into public.performance_reviews (tenant_id, employee_id, review_period_start, review_period_end, status, overall_rating, manager_comments)
  select t, e.id, current_date - 180, current_date - 1,
         (array['finalized','finalized','manager_review','draft','employee_review','acknowledgement'])[1 + (n % 6)]::public.performance_review_status,
         case when n % 6 in (0, 1) then 3.0 + (n % 3) * 0.7 end,
         case when n % 6 <> 3 then 'Reliable and consistent; keeps strong client relationships.' end
    from generate_series(9, 20) n
    join public.employees e on e.tenant_id = t and e.employee_number = 'SB-' || lpad(n::text, 4, '0');

  raise notice 'Showcase organisation data loaded.';
end;
$seed$;

-- ---------------------------------------------------------------------------
-- 2. Demo logins (one per role). Run as the database owner.
-- ---------------------------------------------------------------------------
do $users$
declare
  t constant uuid := '00000000-0000-4000-8000-000000000001';
  v record;
  v_id uuid;
begin
  -- impersonate a platform admin so admin_create_user accepts any role/tenant
  perform set_config('request.jwt.claims',
    '{"sub":"00000000-0000-4000-8000-0000000000aa","role":"authenticated","app_metadata":{"role":"platform_administrator"}}', true);

  for v in
    select * from (values
      ('admin@demo.sebetsa.local',        'Nomsa',   'Admin',      'organization_administrator', 'SB-0001'),
      ('operations@demo.sebetsa.local',   'Thabo',   'Operations', 'operations_manager',         'SB-0001'),
      ('regional@demo.sebetsa.local',     'Pieter',  'Regional',   'regional_manager',           'SB-0002'),
      ('sitemanager@demo.sebetsa.local',  'Lerato',  'Site',       'site_manager',               'SB-0003'),
      ('supervisor@demo.sebetsa.local',   'Sipho',   'Supervisor', 'supervisor',                 'SB-0004'),
      ('hr@demo.sebetsa.local',           'Zanele',  'People',     'hr_user',                    'SB-0006'),
      ('employee@demo.sebetsa.local',     'Kagiso',  'Field',      'employee',                   'SB-0012')
    ) x(email, fn, ln, role, emp)
  loop
    if exists (select 1 from auth.users where email = v.email) then continue; end if;

    perform set_config('request.jwt.claims',
      '{"sub":"00000000-0000-4000-8000-0000000000aa","role":"authenticated","app_metadata":{"role":"platform_administrator"}}', true);

    select user_id into v_id
      from public.admin_create_user(v.email, v.fn, v.ln, null, v.role::public.user_role, t);

    -- no acting user for the follow-up writes (audit actor stays null)
    perform set_config('request.jwt.claims', '{"role":"service_role"}', true);

    update auth.users set encrypted_password = extensions.crypt('__DEMO_PASSWORD__', extensions.gen_salt('bf')) where id = v_id;

    update public.employees set profile_id = v_id
     where tenant_id = t and employee_number = v.emp and profile_id is null;
  end loop;

  -- a few in-app notifications for the admin and the field employee
  insert into public.notifications (tenant_id, recipient_profile_id, type, title, body, link_path)
  select t, p.id, n.type, n.title, n.body, n.link
    from public.profiles p
    cross join (values
      ('incident',  'Critical incident reported',   'Chemical spill in storeroom - area evacuated.', '/incidents'),
      ('leave',     'Leave requests awaiting you',  '4 leave requests are pending approval.',          '/leave'),
      ('compliance','Compliance expiring soon',     '2 compliance records expire within 30 days.',     '/compliance')
    ) n(type, title, body, link)
   where p.tenant_id = t and p.email in ('admin@demo.sebetsa.local', 'operations@demo.sebetsa.local', 'hr@demo.sebetsa.local');

  insert into public.notifications (tenant_id, recipient_profile_id, type, title, body, link_path)
  select t, p.id, 'task', 'New task assigned', 'You have a new task due today.', '/tasks'
    from public.profiles p where p.email = 'employee@demo.sebetsa.local';
end;
$users$;

-- ---------------------------------------------------------------------------
-- 3. Showcase tuning (idempotent; safe to re-run)
-- ---------------------------------------------------------------------------
do $tune$
declare
  t constant uuid := '00000000-0000-4000-8000-000000000001';
  tz constant text := 'Africa/Johannesburg';
begin
  -- Leave: the lifecycle trigger forces new requests to pending, so apply the
  -- decisions afterwards.
  update public.leave_requests lr
     set status = 'approved', decided_at = now() - interval '2 days', decision_notes = 'Approved.'
    from public.employees e
   where e.id = lr.employee_id and lr.tenant_id = t and lr.status = 'pending'
     and e.employee_number in ('SB-0010','SB-0013','SB-0017','SB-0019','SB-0023');
  update public.leave_requests lr
     set status = 'rejected', decided_at = now() - interval '1 day', decision_notes = 'Insufficient cover for the period.'
    from public.employees e
   where e.id = lr.employee_id and lr.tenant_id = t and lr.status = 'pending' and e.employee_number = 'SB-0015';

  -- Training: put some completions inside the current reporting month.
  update public.training_enrollments
     set completed_at = now() - make_interval(days => abs(hashtext(id::text)) % 6)
   where tenant_id = t and status = 'completed' and completed_at < date_trunc('month', now());

  -- Tasks: a realistic completion mix with a few overdue items. The task state
  -- machine only allows open -> in_progress -> completed, so step through it.
  update public.tasks
     set status = 'completed', completed_at = least(now(), due_at)
   where tenant_id = t and description = 'Showcase task generated for demonstration.'
     and status = 'in_progress' and abs(hashtext(id::text)) % 2 = 0;
  update public.tasks
     set status = 'in_progress'
   where tenant_id = t and description = 'Showcase task generated for demonstration.'
     and status = 'open' and abs(hashtext(id::text)) % 5 < 4;
  update public.tasks
     set status = 'completed', completed_at = least(now(), due_at)
   where tenant_id = t and description = 'Showcase task generated for demonstration.'
     and status = 'in_progress' and abs(hashtext(id::text)) % 5 < 4;
  update public.tasks
     set due_at = now() - interval '1 day' - make_interval(hours => abs(hashtext(id::text)) % 8)
   where tenant_id = t and description = 'Showcase task generated for demonstration.'
     and status in ('open', 'in_progress');

  -- Fold the original local-demo records into the showcase story.
  update public.sites set name = 'Waterfall Business Park' where id = '00000000-0000-4000-8000-000000000030' and name = 'Demo Business Park';
  update public.clients set name = 'Waterfall Property Group' where id = '00000000-0000-4000-8000-000000000020' and name = 'Demo Property Group';
  update public.teams set name = 'Waterfall Day Operations' where id = '00000000-0000-4000-8000-000000000070' and name = 'Demo Day Operations';
  update public.employees
     set first_name = 'Elmarie', last_name = 'Botha', email = 'elmarie.botha@demo.sebetsa.local'
   where id = '00000000-0000-4000-8000-000000000060' and first_name = 'Demo';

  -- Live work for the demo field-employee login (employee@demo.sebetsa.local -> SB-0012).
  insert into public.tasks (tenant_id, site_id, assignee_id, supervisor_id, title, description, priority, status, due_at, requires_evidence)
  select t, e.home_site_id, e.id, e.supervisor_id, v.title, 'Assigned for the showcase walkthrough.', v.prio::public.task_priority, v.status::public.task_status, now() + v.due, false
    from public.employees e
    cross join (values
      ('Morning lobby clean and sign-off',   'high',   'open',        interval '4 hours'),
      ('Restock washrooms - level 1 and 2',  'normal', 'in_progress', interval '8 hours'),
      ('Check emergency exit signage',       'normal', 'open',        interval '1 day')
    ) v(title, prio, status, due)
   where e.tenant_id = t and e.employee_number = 'SB-0012'
     and not exists (select 1 from public.tasks x where x.assignee_id = e.id and x.description = 'Assigned for the showcase walkthrough.');

  insert into public.leave_requests (tenant_id, employee_id, leave_type_id, start_date, end_date, reason)
  select t, e.id, lt.id, current_date + 21, current_date + 23, 'Family event'
    from public.employees e join public.leave_types lt on lt.tenant_id = t and lt.name = 'Annual'
   where e.tenant_id = t and e.employee_number = 'SB-0012'
     and not exists (select 1 from public.leave_requests x where x.employee_id = e.id);

  -- Give that site a working week so the schedule is not empty on first view.
  insert into public.shifts (tenant_id, site_id, employee_id, starts_at, ends_at, status, shift_definition_id)
  select t, '00000000-0000-4000-8000-000000000030', '00000000-0000-4000-8000-000000000060',
         ((current_date + d) + df.start_time) at time zone tz,
         ((current_date + d) + df.end_time) at time zone tz,
         (case when d < 0 then 'completed' when d = 0 then 'confirmed' else 'scheduled' end)::public.shift_status,
         df.id
    from generate_series(-3, 7) d
    join public.shift_definitions df on df.tenant_id = t and df.name = 'Day'
   where extract(isodow from current_date + d) < 6
     and not exists (select 1 from public.shifts s
                      where s.employee_id = '00000000-0000-4000-8000-000000000060'
                        and s.starts_at = ((current_date + d) + df.start_time) at time zone tz);
end;
$tune$;
