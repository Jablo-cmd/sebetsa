# Sebetsa production-readiness roadmap

Living checklist. An item is **Done** only when its acceptance criteria were demonstrated (evidence linked in
`PRODUCTION_READINESS_REPORT.md`). Code written but not yet demonstrated is **In review**.
Baseline: 56/100 on 2026-12-10 (see the verification audit; findings F-01..F-24).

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
- [ ] Re-run the full Playwright suite; fix every remaining axe violation; no suppressions
- [x] Scope-isolation suite wired into `supabase/rls-tests/run.sh` (so the CI `rls-tests` job runs it). Status: In review (CI run pending)
- [ ] Remove the unused GitHub Pages deploy job from `ci.yml` (production is Vercel)
- [ ] Document the promotion process and rollback (`docs/RELEASE_PROCESS.md`)
- [ ] O-1, O-2 (owner)
- Acceptance: all required jobs green; a deliberately failing check blocks promotion (needs O-1/O-2).

## Phase 2 — Authorization and security (F-03, F-09, F-10, F-11, F-18, F-19)

- [ ] Nine-role matrix (platform admin, org admin, ops manager, regional manager, site manager, supervisor, HR user, employee, client user) — DB vs UI, one source
- [ ] Per-role UI pass against scoped RLS; fix name embeds that go blank
- [ ] Extend the scope test: UPDATE/DELETE, HR tables, storage, notifications, audit_log, hr_user, operations_manager, platform admin
- [ ] SECURITY DEFINER review (search_path, authorization, tenant guard)
- [ ] Site scope in `submit_procurement_request` and `report_incident`
- [ ] Security headers in `vercel.json` (CSP tested against the real app)
- [ ] MFA enforcement for privileged roles, with a recovery path

## Phase 3 — Attendance and time integrity (F-06, F-07)

- [ ] Unique constraint per (employee, shift) and a reconciliation report for existing duplicates (no deletes)
- [ ] Organisation timezone setting; one date utility replacing six UTC-date call sites
- [ ] Boundary tests: 23:30, 00:00, 00:30 SAST, week/month edges, DST for non-SA zones
- [ ] Tests for hours, breaks, overtime, lateness, absences

## Phase 4 — Financial ledger (F-08)

- [ ] Transaction-based payments model (payments, reversals, refunds, references, recorded-by, immutable)
- [ ] Outstanding = due − valid payments + adjustments; status transitions; overpayment handling
- [ ] Provider-event idempotency design (no live gateway)
- [ ] Tests for none/partial/full/multiple/over/refund/reversal/duplicate event/failed/suspended

## Phase 5 — Notifications (F-12, F-21)

- [ ] Deno behavioural tests for dispatch, retry, dead letter, auth
- [ ] Preferences/consent/unsubscribe
- [ ] Admin delivery-status view
- [ ] O-4 and a sandbox provider run

## Phase 6 — Reliability and recovery (F-04, F-05)

- [ ] Error boundary and error pages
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
