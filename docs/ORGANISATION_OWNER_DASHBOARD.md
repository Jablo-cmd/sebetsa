# Organisation Owner Dashboard

Status: **Implemented and covered by automated tests on branch `claude/org-owner-dashboard`. The migration `owner_dashboard_rpcs` was applied to the live database on 2026-12-10 with explicit approval and smoke-tested read-only (rolled back). The front end is NOT deployed (branch not merged), and nothing is staging-verified.**

This is the customer-facing dashboard (the contractor running their own cleaning business). It is separate from the Platform Owner dashboard (`docs/PLATFORM_OWNER_DASHBOARD.md`), which operates Sebetsa as a SaaS business.

## 1. Audit: what existed before

| Area | Before |
|---|---|
| Dashboard | `WorkspaceDashboard` showed a welcome line, the setup checklist, and `OperationalExceptionsPanel` (5 tiles from `get_operational_metrics`, month-based, all linking to a list page) |
| Aggregation | `get_operational_metrics(tenant, from, to)` (invoker). No per-day, per-site, per-shift-state figures |
| Site view | `SiteOperationsPage`: per-site count queries run from the browser, with a UTC-style day boundary (`T00:00:00` strings). Not changed in this work |
| Reports | `ReportsPage` (period metrics) |
| Deep links | **No page reads URL filters.** Incidents, tasks, procurement and assets lists load everything and have no status filter |
| Billing for the customer | **None.** `subscriptions` and the invoice tables are readable by the platform owner only |
| Tests | Role matrix, scope isolation and ledger suites; Playwright specs per module |

Reused unchanged: RLS and all scope helpers (`current_tenant_id`, `is_org_wide`, `can_manage_site`, `my_scope_site_ids`), `businessDate` helpers, `StatusBadge`/`PageHeader`/`ErrorAlert`, the list and detail pages every row links to, `get_operational_metrics` (left in place for the Reports page), the stock movement ledger and `reorder_threshold`.

## 2. Architecture

- **Server:** `supabase/migrations/20261211110000_owner_dashboard_rpcs.sql`. Additive: no table, policy or grant changes other than `EXECUTE` on the new functions. Anon has no execute.
- **Every dashboard function is `SECURITY INVOKER`.** The tenant comes from the token (`current_tenant_id()`); no organisation id is accepted from the browser; the platform owner is refused (`42501`). The caller's own row-level security decides what is counted, so one function serves every role: an organisation administrator sees the business, a supervisor only their sites, an employee only their own rows, a client user nothing. No permission logic is re-implemented (and so it cannot drift from RLS).
- **One exception:** `my_organization_subscription()` is `SECURITY DEFINER` because the customer has no read policy on billing tables. It requires the JWT role `organization_administrator`, returns only that organisation's plan and invoice balances, and exposes no platform-wide data.
- **Client:** `src/features/ownerDashboard/` (service, `useLive` refresh hook, KPI/attention/today/site/subscription components, drill-down, attendance, analytics and subscription pages). Routes `/dashboard/details/:kind`, `/dashboard/attendance`, `/dashboard/analytics` need `reports.view`; `/account/subscription` needs `organization.manage`.
- **Refresh strategy:** no client cache. Data is re-read every 60 s while the tab is visible, when the tab regains focus, and on "Refresh now". A late reply never overwrites a newer one. The page shows "Updated hh:mm".

## 3. Functions

| Function | Purpose |
|---|---|
| `owner_dashboard_summary(date?)` | All KPI counts in one call, plus comparisons and the list of metrics that cannot be shown |
| `owner_dashboard_sites(date?, search?, status?, limit, offset)` | Site-by-site breakdown, server-side search, status filter and paging (max 100) |
| `owner_attendance_attention(date?, limit, offset)` | Employees whose shift needs attention, with site and exact state |
| `owner_dashboard_drilldown(kind, date?, limit, offset)` | The records behind every card (23 whitelisted kinds), each with a link to its page |
| `owner_dashboard_trends(from, to, grain)` | Day/week/month series and per-site totals (range max 366 days) |
| `owner_shift_states(date?, now?)` | Per-shift attendance state. Internal building block; `now` exists so tests are deterministic |
| `my_organization_subscription()` | Own plan, renewal, invoices, outstanding, failed payments (organisation administrator only) |

## 4. Metric rules

- **Business day:** the organisation's timezone (default Africa/Johannesburg). Today = `[midnight, next midnight)` in that zone. A shift belongs to a day if it **overlaps** the window, so overnight shifts and a 00:00–01:00 local shift (UTC date = yesterday) are counted correctly; a shift ending exactly at midnight is not.
- **Attendance states:** `upcoming` (not started) · `awaiting_check_in` (started under 30 min ago) · `overdue_check_in` (30+ min, shift still running) · `on_duty` / `on_duty_late` (clocked in) · `completed` · `absent` (**only when someone recorded absent**) · `excused` · `unaccounted` (shift ended, nothing recorded). A missing record is never called an absence. The 30-minute grace is a constant in the function.
- **Attendance completion:** (on duty + completed) ÷ (started shifts − excused). Shown as "—" when nothing has started, never 0%.
- **Tasks:** outstanding = open, in progress, escalated (cancelled never counts). Overdue = outstanding and past due. Awaiting verification = completed, not yet verified. Completed today uses `completed_at` in the business day.
- **Incidents:** open = not closed. High priority = high or critical. Awaiting investigation = reported/acknowledged. Awaiting resolution = investigating/corrective action/pending closure. Resolved = closed in the last 7 days.
- **Contracts:** active; pending = draft; expiring = status `expiring` or active ending within 30 days; expired = status `expired` or active/expiring past its end date.
- **Compliance:** expiring = expiry within 30 days (waived/expired excluded); expired = status expired or date passed (waived excluded). Same rule for employee documents (archived/rejected excluded).
- **Low stock:** per item, balance derived from the movement ledger (receipt/transfer-in/return/adjustment minus issue/transfer-out) at or below `reorder_threshold`.
- **Site status:** `inactive` (site record inactive/offboarded) · `not_configured` (onboarding, or no assignments, contract link or shifts at all) · `attention` (a recorded reason: attendance exception today, overdue task, open high/critical incident, expired compliance record) · otherwise `operational`. Reasons are listed on the row.
- **Comparisons shown:** tasks completed vs yesterday, shifts vs yesterday, incidents reported in the last 7 days vs the 7 before. No other card claims a trend.

## 5. Permission boundaries

- Organisation administrator / operations manager: whole business, plus subscription (administrator only).
- Supervisor / site and regional manager: same screens, figures limited by RLS to their sites (verified in the database suite).
- Employee: keeps the personal workspace; the owner dashboard, drill-downs, attendance list and analytics are not routed to them and the owner functions return only their own rows.
- Client user: no owner data; portal only. Platform owner: refused by every owner function.
- The drill-down shows reference, category, site and dates only. Incident descriptions and investigation notes are never returned.

## 6. Navigation

Added **Reports & Analytics** (`reports.view`) and **Subscription & Billing** (`organization.manage`, tenant users only). The brief's WORKSPACE / OPERATIONS / BUSINESS INTELLIGENCE / ACCOUNT regrouping was **not** applied: it would rewrite the existing role-tested navigation. The existing groups already contain every destination.

## 7. Tests

- Database: `supabase/rls-tests/live_owner_dashboard.sql`, **100 checks** (counts, task/incident/contract/compliance rules, overnight and UTC-boundary shifts, attendance states against a fixed clock, site statuses, paging and injection bounds, org A vs B isolation, supervisor/employee/client/platform-owner/anon boundaries, subscription isolation). Full harness passes.
- Unit: 266 tests pass (card calculations, comparisons, attention list, navigation matrix).
- E2E: `e2e/ownerDashboard.spec.ts` (22 tests: KPIs, click-through to records, empty/error/mobile states, server-side site filter, analytics, subscription, role denial with no data requested, axe). `e2e/dashboard.spec.ts` updated: its two management-role tests now mock the new data source and keep their assertions. Full run 90/90.
- Typecheck, ESLint and build are clean.

## 8. Known limitations (nothing below is faked)

| Requested | State |
|---|---|
| Employees awaiting onboarding; missing employee documents | No data model (no onboarding status, no required-document list) |
| Contract values | Contracts record no amount |
| Inspection results | No inspection records exist |
| Tasks by employee / supervisor, grouping reports by client / employee / supervisor | Not delivered. By-site is. Drill-down rows name the assignee |
| Workforce utilisation, labour allocation, contract performance, asset utilisation, operational costs | Not delivered; no reliable source for costs or utilisation |
| Usage limits, feature list, upgrade options | No plans catalogue or limits table |
| Employee/client/site/contract profile pages and leave approval | Reused from existing pages and their existing audit; not re-tested here |
| Role-specific employee dashboard redesign | Existing personal workspace kept |
| Deep-link filters on existing list pages | Not added; drill-downs replace them |
| Existing `SiteOperationsPage` UTC-style day boundary | Noted, not changed |
| Staging | No staging project exists (owner action O-5) |

## 9. Rollout

1. Review the migration (additive, no destructive SQL).
2. Apply to staging; run the database suite; load the dashboard as an organisation administrator, a supervisor and an employee against real-shaped data.
3. The migration is already applied to production (2026-12-10, additive, no existing object changed; verified: 7 functions, anon has no execute, only `my_organization_subscription` is definer). Merging `claude/org-owner-dashboard` deploys the front end and needs separate approval.
