-- Sebetsa — storage visibility must match metadata visibility.
--
-- employee_documents RLS hides 'medical' and 'disciplinary' rows from
-- operations_manager (only hr_user / organization_administrator / platform
-- admin see them). The storage SELECT policy instead granted every
-- can_manage_employees() role the whole tenant folder, so an operations
-- manager could list and download exactly the files the table hid from them —
-- the "frontend never asks for it" argument in the old policy comment is not
-- an access control.
--
-- The policy now defers to the table: a stored object is readable if it
-- belongs to the caller's own employee folder, or if the caller can see its
-- employee_documents row under that table's own RLS (so the two can never
-- drift apart). Managers therefore no longer see objects that have no
-- metadata row (orphans from an interrupted upload); the owning employee
-- still does. The INSERT policy is unchanged.

drop policy employee_documents_storage_select on storage.objects;

create policy employee_documents_storage_select on storage.objects for select to authenticated
  using (
    bucket_id = 'employee-documents'
    and (
      exists (
        select 1 from public.employees e
        where e.profile_id = auth.uid()
          and e.tenant_id::text = (storage.foldername(objects.name))[1]
          and e.id::text = (storage.foldername(objects.name))[2]
      )
      or exists (
        select 1 from public.employee_documents d
        where d.storage_path = objects.name
      )
    )
  );

comment on policy employee_documents_storage_select on storage.objects is
  'Readable if it is in the caller''s own employee folder, or the caller can see the matching employee_documents row under that table''s RLS (which restricts medical/disciplinary to hr_user/organization_administrator/platform admin). The table is the single source of truth; do not widen this policy independently.';
