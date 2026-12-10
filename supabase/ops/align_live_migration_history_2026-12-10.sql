-- ONE-OFF repair for the live project (ref anssqzhqjnejtyvaoxai). Not a migration:
-- do not place in supabase/migrations.
--
-- The live schema already contains everything in the repo's migrations, but the
-- recent ones were applied through the Supabase connector, which stamped them
-- with its own version numbers. Without this repair, `supabase db push` would
-- treat the repo's versions as unapplied and try to run them again.
--
-- Mapping (live version -> repo version / name):
--   20261207161742 platform_owner_data_boundary            -> 20261207180000
--   20261207161903 platform_owner_block_definer_functions   -> 20261207190000
--   20261207164914 platform_owner_block_leave_shifts_function -> folded into 20261207190000 (removed)
--   20261207165314 subscriptions_billable_units             -> 20261207200000
--   20261207165600 platform_command_center                  -> 20261207210000
--   20261207170425 organization_presence                    -> 20261207220000
--   20261210093806 revoke_anon_privileges                   -> 20261210090000
--   20261210093813 storage_bucket_limits                    -> 20261210090100
--   <connector ts> scope_aware_authorization                -> 20261210100000
--   <connector ts> scope_lookup_tenant_guard                -> 20261210100100
--   <connector ts> scope_aware_authorization_phase2         -> 20261210110000
--   (new row)      platform_admin_update_organizations      -> 20261207170000
--                  (the organizations_update_by_platform_admin policy already exists live)
--
-- Review, then run once, inside the transaction.

begin;

update supabase_migrations.schema_migrations set version = '20261207180000' where version = '20261207161742' and name = 'platform_owner_data_boundary';
update supabase_migrations.schema_migrations set version = '20261207190000' where version = '20261207161903' and name = 'platform_owner_block_definer_functions';
delete from supabase_migrations.schema_migrations where version = '20261207164914' and name = 'platform_owner_block_leave_shifts_function';
update supabase_migrations.schema_migrations set version = '20261207200000' where version = '20261207165314' and name = 'subscriptions_billable_units';
update supabase_migrations.schema_migrations set version = '20261207210000' where version = '20261207165600' and name = 'platform_command_center';
update supabase_migrations.schema_migrations set version = '20261207220000' where version = '20261207170425' and name = 'organization_presence';
update supabase_migrations.schema_migrations set version = '20261210090000' where version = '20261210093806' and name = 'revoke_anon_privileges';
update supabase_migrations.schema_migrations set version = '20261210090100' where version = '20261210093813' and name = 'storage_bucket_limits';
update supabase_migrations.schema_migrations set version = '20261210100000' where name = 'scope_aware_authorization';
update supabase_migrations.schema_migrations set version = '20261210100100' where name = 'scope_lookup_tenant_guard';
update supabase_migrations.schema_migrations set version = '20261210110000' where name = 'scope_aware_authorization_phase2';
insert into supabase_migrations.schema_migrations (version, name)
values ('20261207170000', 'platform_admin_update_organizations')
on conflict (version) do nothing;

-- Expect 13 rows from 20261207150000 onward, matching supabase/migrations.
select version, name from supabase_migrations.schema_migrations where version >= '20261207150000' order by version;

commit;
