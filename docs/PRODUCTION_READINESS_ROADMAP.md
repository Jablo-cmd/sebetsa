# Sebetsa production-readiness roadmap

Living checklist. An item is **Done** only when its acceptance criteria were demonstrated (evidence linked in
`PRODUCTION_READINESS_REPORT.md`). Code written but not yet demonstrated is **In review**.
Baseline: 56/100 on 2026-12-10 (see the verification audit; findings F-01..F-24). Re-scored 68/100 on 2026-12-10 and 71/100 on 2026-12-11, see the report.

Status key: Done · In review · In progress · Todo · Blocked (needs owner action)

## Owner actions that code cannot do

These need dashboard access or a production decision. Everything else proceeds without them.

| # | Action | Why | Unblocks |
|---|---|---|---|
| O-1 | GitHub: protect `main` (require the CI checks, require PR) | The integration token cannot edit branch protection (HTTP 403) | F-01 |
| O-2 | Vercel: make production deploy only after checks pass (Deployment Checks on the GitHub CI job, or turn off auto-deploy of `main` and promote manually) | Changing production deploy behaviour is a production decision | F-01 |
| O-3 | Supabase dashboard: confirm backups and PITR; enable leaked-password protection | Not visible through the connector; auth setting change | F-05, F-11 |
| O-4 | Supabase: set `NOTIFICATIONS_DISPATCH_SECRET` and provider keys in the dashboard | Secrets must never pass through chat | F-12 |
| O-5 | Create a Supabase staging project (or approve a branch) | Restore drills and destructive tests need a non-production target | F-05, acceptance workflow |
| O-6 | Error-tracking account/DSN (e.g. Sentry) | Needs a credential | F-04 |
| O-7 | Legal review of POPIA documents | Not an engineering decision | F-14 |

## Phase 1 — Release discipline and CI (F-01, F-02, F-13)

- [x] Sidebar section labels and role text raised to AA contrast (`DashboardSidebar.tsx`). Status: In review (verify in CI)
- [x] Full Playwright suite re-run locally: 68/68 pass including all 19 accessibility checks (CI confirmation pending on push). Status: In review
- [x] Scope-isolation suite wired into `supabase/rls-tests/run.sh` (so the CI `rls-tests` job runs it). Status: In review (CI run pending)
- [x] Unused GitHub Pages deploy job replaced by an aggregate `Release gate` job. Status: In review
- [x] Promotion process and rollback documented (`docs/RELEASE_PROCESS.md`)
- [ ] O-1, O-2 (owner)
- Acceptance: all required jobs green; a deliberately failing check blocks promotion (needs O-1/O-2).

## Phase 2 — Authorization and security (F-03, F-09, F-10, F-11, F-18, F-19)

- [ ] Nine-role matrix (platform admin, org admin, ops manager, regional manager, site manager, supervisor, HR user, employee, client user) — DB vs UI, one source
- [ ] Per-role UI pass against scoped RLS; fix name embeds that go blank
- [x] `live_role_matrix.sql` (44 checks: platform-owner data boundary, ops manager, HR, privilege escalation via RPCs and direct profile edits, DELETE paths, append-only audit log, anon). Live rolled-back run: 44/44. Wired into the CI harness. Still open: storage objects, HR-domain tables (documents, reviews, training), notifications, realtime. Status: In review
- [x] SECURITY DEFINER review: all pin search_path, none anon-executable, all authenticated-callable ones contain an authorization check (heuristic). Status: In review
- [ ] Site scope in `submit_procurement_request` and `report_incident`
- [x] Security headers in `vercel.json` (CSP with the inline-theme-script hash, HSTS, Permissions-Policy, COOP); the ineffective `public/_headers` removed. Built app served with these headers: 0 CSP violations, e2e 68/68. Not tested against the real Supabase host. Status: In review
- [ ] MFA enforcement for privileged roles, with a recovery path

## Phase 3 — Attendance and time integrity (F-06, F-07)

- [x] Migration `20261210120000_attendance_one_record_per_shift.sql`: unique (employee, shift), `clock_in` returns `already_recorded`. Live had 0 duplicates; rolled-back dry run on live passed (first clock-in ok, second rejected, raw duplicate hits the index). NOT yet applied live: it changes behaviour for users, so it ships with the app release that maps the new message. Status: In review
- [x] `src/lib/businessDate.ts` replaces 17 UTC/local-mixed date derivations (also fixes month ranges shifting to the previous day in SAST browsers). Per-organisation timezone wiring still open: `organizations.timezone` exists but the UI uses the Africa/Johannesburg default. Status: In review
- [x] Boundary tests (23:30, midnight, 00:30 SAST, year/month edges, London and New York DST) pass under four host timezones. Status: In review
- [ ] Tests for hours, breaks, overtime, lateness, absences

## Phase 4 — Financial ledger (F-08)

- [x] Append-only ledger (`20261210130000_subscription_billing_ledger.sql`): invoices + transactions (payment, refund, reversal, waiver, failed), recorded-by, immutable by trigger, legacy table mirrored. App updated to record payments through the ledger. Status: In review (not applied live)
- [x] Balance/status rules documented in `docs/BILLING_RULES.md`; command centre now follows the balance. Status: In review
- [x] Provider event idempotency via (provider, provider_event_id); no gateway integrated. Status: In review
- [x] `live_billing_ledger.sql`: 15 scenarios pass on PostgreSQL 16 through the CI harness run locally (115 scope + 44 role + 15 billing). Reversal/refund/waiver screens not built. Status: In review

## Phase 5 — Notifications (F-12, F-21)

- [x] Deno behavioural tests for dispatch, retry, backoff, dead letter, auth, unconfigured channel (16 tests, run in CI). Dispatcher refactored to an injectable handler; permanent 4xx provider errors now dead-letter immediately (behaviour change). Status: In review
- [x] Enqueue path: before this, NOTHING inserted into `notification_deliveries`, so external delivery could not happen even with secrets set. Migration `20261210140000` adds an after-insert trigger honouring opt-in preferences (default off), profile destinations, quiet hours in the org timezone (deferred, not dropped), idempotent per (notification, channel). `live_notification_enqueue.sql` 9/9 on the local harness. NOT applied live. Status: In review
- [x] Notification settings: CORRECTION - the settings page already existed (my earlier note that none was verified was wrong). Added: wrong-product wording fixed, per-channel destination hints and a warning when no phone/email is on the profile (3 unit tests), consent text, append-only `notification_consent_log` written by trigger (`live_consent_log.sql`, 12 checks), email footer link to the settings page when `APP_URL` is set (Deno test). Status: In review
- [ ] Admin delivery-status view (not built)
- [ ] O-4 and a sandbox provider run

## Phase 6 — Reliability and recovery (F-04, F-05)

- [x] Route-level error boundary, recovery screen, global handlers, central `reportError`. Status: In review
- [ ] Error tracking (needs O-6), structured logging, alerts
- [ ] Backup/PITR confirmation (O-3), restore drill on staging (O-5), recorded RTO/RPO

## Phase 7 — Commercial experience (F-15, F-16, F-23)

- [ ] Guided onboarding
- [ ] Validated CSV import (employees, sites, clients) with preview and transactional apply
- [ ] Client portal MVP (sites, contracts, SLA results, incidents, reports)
- [ ] Field-worker mobile review; written online-only v1 decision

## Phase 8 — POPIA and enterprise (F-14)

- [ ] Privacy policy, DPA, retention schedule, breach procedure, data-subject request procedure, processor list (drafts, flagged for legal review)
- [ ] Employee data export and erasure procedure

## Phase 9 — Testing (F-17, F-18, F-21)

- [ ] Unit/integration tests for auth, MFA, users, tasks, compliance, tenant, notifications, platform
- [ ] Real-database role/scope tests in CI
- [ ] Reproducible local test instructions

## Phase 10 — Performance and dependencies (F-20)

- [ ] Non-breaking dependency fixes (dompurify, ws)
- [ ] Plan and test react-router and zod major upgrades separately
- [ ] N+1 and pagination review; index review

## Final — Commercial acceptance workflow

- [ ] Twenty-step workflow run on seeded staging with several tenants and roles; failures logged and fixed

## Phase 7 — Legal and product decisions (docs only)

- [x] `docs/POPIA_DRAFTS.md`: data inventory from the schema, sub-processors, 9 gaps found, privacy-notice and breach outlines. DRAFT; **needs attorney / Information Officer review**. Status: In review (legal)
- [x] `docs/ONLINE_ONLY_DECISION.md`: no offline support claimed (no service worker exists). Status: Done
- [ ] Retention/erasure, subject-access export, consent log and unsubscribe, first-login notice (engineering follow-ups in POPIA_DRAFTS §8)

## Phase 8 — Per-role UI verification

- [x] Name-embed concern checked: both embeds (`attendanceService.getSiteRoster`, `teamService.getTeamMembers`) read `employees`, which scoped roles can see for their own site/team via `employee_in_my_scope`. Added 3 checks to the scope suite (118/118 locally): supervisor and site manager roster joins return named employees at their own site; nothing at another site. Team members outside a manager's scope render a blank name (graceful `''` fallback, by design). Status: In review
- [ ] Browser-level pass per role against a seeded staging project (needs staging, O-5): not possible against the live tenant without real users

## Phase 9 — MFA enforcement

- [x] Live read-only check (counts only): 3 active privileged accounts (1 platform admin, 1 org admin, 1 HR user); **0 have a verified MFA factor.** Turning enforcement on will push all three to enrolment on next load.
- [x] Client route gate `mfaEnrollmentRequired` behind build flag `VITE_ENFORCE_MFA=true`, **off by default** (no behaviour change on deploy). The enrolment page stays reachable so nobody is locked out; 5 unit tests. Status: In review
- [x] Enrolment page bugs fixed (2026-12-11): QR code invisible (data-URI prefixed twice), retry blocked by an abandoned unverified factor, QR now drawn in the browser; the owner confirmed the QR code shows. Enrolment of the platform owner started; **0 verified factors yet**. Status: In review
- [ ] Owner action: enrol the three accounts, then set `VITE_ENFORCE_MFA=true` in Vercel (production sign-in behaviour change; deliberately not done by me)
- [ ] Server-side enforcement (aal2 required in RLS for these roles). The UI gate is bypassable via direct API calls. Needs a reviewed migration and a break-glass recovery path first; not done

## Release log

- 2026-12-10: migrations `attendance_one_record_per_shift`, `subscription_billing_ledger` and `notification_delivery_enqueue` applied to live after read-only pre-checks (0 duplicate attendance pairs; no ledger objects; 0 users opted in). Post-check: 1 invoice, 1 transaction, status paid / balance 0, legacy payment retained, unique attendance index present. CI green on b7e584c (all 7 checks incl. Release gate); fast-forwarded to `main` at the user's instruction, triggering a Vercel production deploy.
- Not deployed: the refactored `notifications-dispatch` Edge Function (the live one is the earlier version; no secrets set, nothing sends).

- 2026-12-10 (later): dispatcher v2 deployed (boots; 401/405 verified; no secrets). Dependencies upgraded one at a time, each with typecheck (tsc -b), lint, 197 unit tests, build and 68/68 browser tests, then CI green on main: vite 8 / vitest 5 / plugin-react 6, react-router 7, zod 4 + resolvers 7, supabase-js 2.120. `npm audit`: 24 -> 0. NOTE: my earlier ad-hoc `npx tsc --noEmit` did not check the app (project references); the real check is `npm run typecheck`. Not verified: supabase-js 2.120 and zod 4 against the real backend (auth/realtime/forms) - e2e uses a dummy Supabase URL.
- Migration `notification_consent_log` applied to live. The `APP_URL` secret/redeploy of the dispatcher for the email footer is pending (owner sets APP_URL).

### Release log: employee CSV import
- Added `/employees/import` (permission `employee.manage`): template download, client-side parse and preview, per-row validation (ISO dates, duplicate employee numbers in file, department/position matched by name and never created), caps of 500 rows / 1 MB, sequential create via the existing service so RLS and validation apply, per-row result list.
- `toCsv` now neutralises spreadsheet formulas in string cells (CSV injection in report exports).
- Evidence: unit tests (employeeImport, csvImport, csv), typecheck, eslint, build clean. Not yet verified: a real import against a staging backend (no staging project); duplicate-against-database detection relies on the server rejecting the row.

### Release log: dispatcher v3
- `notifications-dispatch` redeployed (v3, verify_jwt off, own secret check) so live matches the repo (email settings footer via `APP_URL`). Verified live: POST without secret 401, GET 405, wrong secret 401. Still inert: no dispatch secret, provider keys or `APP_URL` are set, so nothing can be sent.
- Next design item: admin delivery-status view. `notification_deliveries` has no organisation column and only an own-row select policy, so it needs an org-scoped, destination-redacting RPC (reviewed migration + RLS tests) rather than a broad grant.

### Release log: admin notification delivery status
- Migration `20261210170000_admin_notification_delivery_status.sql` (applied live): `admin_notification_delivery_status(status, limit)`, SECURITY DEFINER, org-wide roles only (organization_administrator, operations_manager) and own tenant only; no destinations returned; provider error reduced to its code. anon has no execute.
- Page `/notifications/delivery` (permission `organization.manage`) with status filter.
- Evidence: new RLS suite `live_delivery_status.sql` 9/9 (cross-org isolation, status filter, no phone/email/provider text leaked, employee and HR refused, anon revoked, input validation); full local harness green; typecheck, eslint, unit tests, build clean.
- Not verified: page rendered against live data (no deliveries exist yet; nothing is dispatching).

### Release log: site scope on incident and procurement RPCs
- Migration `20261210180000_site_scope_incident_procurement_rpcs.sql` (applied live): `report_incident` and `submit_procurement_request` now refuse a site outside the caller's scope (org-wide roles and platform admin exempt; omitting the site is still allowed). Grants unchanged (anon none, authenticated execute), verified live.
- Evidence: new suite `live_site_scope_rpcs.sql` 8/8; legacy compliance and procurement suites still pass; full harness green.
- Behaviour change to note: an employee covering a site they are not assigned to must omit the site or be assigned first. HR users are also not exempt.

### Release log: auth, users and tenant unit tests
- Added 15 tests: auth error mapping, `toAuthenticatedUser` (role and tenant read from `app_metadata` only, never `user_metadata`; unknown roles rejected), login/forgot/reset schemas, role-assignment permissions, create-user and organisation schemas.
- Fixed leftover wrong-product wording (principal/teacher/school owner) in `userPermissions.ts` comments.
- Still without tests: tasks, compliance and platform services (they are thin Supabase wrappers; meaningful coverage needs a real backend, so they belong in the staging acceptance run rather than mocks).

### Release log: ledger screens (refund, waiver, reversal)
- New "Ledger" action on the subscribers table opens this month's ledger for an organisation: transaction history plus Refund, Waive balance and Reverse (per payment). A reason is required and goes to the audit trail. Nothing edits or deletes a row; corrections are new entries.
- Screen limits (refund up to net received, waiver up to the outstanding balance, one reversal per payment) mirror `platform_record_transaction`; the database remains the enforcing boundary (covered by `live_billing_ledger.sql`, 15 checks).
- Evidence: 10 new unit tests for the rules and amount validation; typecheck, eslint, unit suite and build clean.
- Not verified: the screen against the live ledger in a browser (no staging; the platform account is the owner's). Only the current month is shown; earlier months are not yet browsable.

### Release log: privacy notice acknowledgement
- Migration `20261210190000_privacy_notice_acceptances.sql` (applied live): append-only `privacy_notice_acceptances`, written only by `accept_privacy_notice(version)` for the caller; anon has no execute; forced RLS.
- `/privacy-notice` page and a gate in `ProtectedRoute`, controlled by build flag `VITE_REQUIRE_PRIVACY_ACK` (OFF). The gate fails open on any lookup error. The page text is a placeholder: counsel's notice must replace it, and `PRIVACY_NOTICE_VERSION` bumped, before the flag is turned on.
- Evidence: `live_privacy_notice.sql` 11/11, full harness green, 4 unit tests for the gate rule, typecheck/eslint/build clean. Not browser-verified.

### Release log: client portal MVP (read-only)
- New permission `portal.view`, granted to `client_user` only. `/portal` shows the client's own sites, contracts and service levels (latest measurement vs target; no measurement is shown as "no data", never as a pass). Client users landing on `/dashboard` are redirected there. Other roles get the standard permission denial.
- No migration: the existing scope-aware RLS already limits a client user to their own client's records. This was proved first with a new suite, `live_client_portal.sql` (26 checks): own client only for sites, contracts, SLA definitions, measurements and client row; an unlinked client user sees nothing; no access to employees, tasks, incidents, shifts, assignments, attendance, leave, procurement, assets, notification deliveries, billing tables or the audit log; only their own profile; cannot compute SLA measurements or edit their site.
- Evidence: 26/26 database checks, full harness green, 4 unit tests for SLA status, nav test updated, typecheck/eslint/build clean.
- Not verified: the page against live data in a browser (no client account exists on live and no staging). Not built: contract documents, incident visibility, service requests, invitations/onboarding for client users.

### Release log: performance review (2026-12-10)
- Supabase performance advisor on live: no unindexed foreign keys, no RLS `auth.*` re-evaluation warnings, no duplicate or multiple-permissive-policy warnings. The only finding class is 145 "unused index" notices (INFO).
- Decision: no indexes dropped. The live database holds almost no data and the app has had almost no traffic, so "never used" says nothing yet; these are the foreign-key and tenant indexes that policies and joins need once real volume arrives. Re-run the advisor after a month of production use before removing anything.
- Front end: routes are lazy-loaded; the entry bundle is 193 kB raw (about 64 kB gzipped) and the largest route chunk is 17 kB. No change needed.
- Not done: query-plan review under realistic data volumes and an N+1 audit of list pages. Both need a seeded staging project to be meaningful.

### Release log: first-time setup checklist
- Organisation administrators see a "Getting started (n of 5)" card on the dashboard: add a client, a site, a contract, employees (add or CSV import), and invite a manager. Each step is done when at least one record exists (head-only counts, subject to RLS), so progress can never drift from the data. The card disappears when all five are done, and stays hidden if the counts cannot be read.
- Evidence: 4 unit tests for step order, done-state and completion; typecheck, eslint, unit suite (251) and build clean.
- Not verified: rendered against a real new organisation in a browser (no staging). This is a checklist, not a guided wizard; there is still no automated provisioning of a new customer organisation.


## Platform Owner Command Centre

- [x] Phase 1: overview KPIs, revenue analytics, organisation list/detail, suspend/reactivate (audited), onboarding view. Applied live, merged and deployed 2026-12-11 (PR #5). Automated tests passed; not staging-verified. See `docs/PLATFORM_OWNER_DASHBOARD.md`. Status: In review (not browser-verified on real data)
- [x] Server-side enforcement of organisation suspension: migration `20261211120000_enforce_organization_suspension.sql` applied live and merged (PR #6). 41 checks, live dry run, rolled-back live end-to-end. Status: In review (never exercised on a real organisation)
- [ ] Plans table, cancellation date (churn), support ticket system, health monitoring, security centre, settings/flags: need data models or infrastructure first
- [ ] Suspension also for `inactive`/`pending`, session revocation on suspend, and a suspension rule for service-role jobs (dispatcher). Needs a reviewed design

## Organisation Owner Dashboard

- [x] Seven `owner_*` read functions and `my_organization_subscription`, SECURITY INVOKER except the subscription view; drill-down pages, attendance attention, analytics, subscription page, KPI cards linked to records. Applied live 2026-12-10 (`owner_dashboard_rpcs`), merged and deployed 2026-12-11 (PR #4). 100 database checks, 22 e2e. Status: In review (no staging; not browser-checked on real data)
- [ ] Not delivered, need data or decisions: onboarding status, required-document list, contract values, inspections, plan limits, tasks by employee/supervisor, report grouping by client/employee/supervisor, sidebar regrouping, deep-link filters on legacy list pages, `SiteOperationsPage` UTC boundary fix. See `docs/ORGANISATION_OWNER_DASHBOARD.md`

### Release log: owner dashboard, command centre, suspension, MFA fixes (2026-12-10 to 2026-12-11)
- PR #4 (owner dashboard), PR #5 (command centre, merged with main; navigation conflicts resolved, "Subscribers" replaced by "Organisations"), PR #6 (suspension enforcement), PR #7, #8, #9 (MFA QR and retry fixes). Each merged only after CI was green, each migration applied to live only after a rolled-back dry run, and each apply was explicitly approved by the user.
- Live migrations added: `owner_dashboard_rpcs`, `platform_owner_command_centre`, `enforce_organization_suspension`.
- Live end-to-end suspension test used a throwaway organisation inside a rolled-back transaction (no residue). A persistent test organisation was then created at the owner's request and removed afterwards: it and its one login were deleted after counting exactly one profile, one client, one site and nothing else; verified 0 leftovers. One stale unverified MFA factor (the platform owner's abandoned set-up) was also removed after the owner approved.
- Observation to confirm with the owner: the organisation count briefly read 3 when only 2 were expected; not created by this work and left untouched.
- Open owner actions unchanged: O-1 to O-7, MFA enrolment of the three privileged accounts then `VITE_ENFORCE_MFA=true`. Note the project uses the default email sender, which may not deliver to non-team addresses (password-reset mail for a test login may not arrive).
