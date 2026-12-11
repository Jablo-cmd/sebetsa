# Platform Owner Dashboard and Command Centre

Status: **Phase 1 implemented, covered by automated tests, applied to the live database and deployed to production (PR #5, 2026-12-11). Not staging-verified; the screens have not been checked in a browser against real data by me.**
Server-side suspension enforcement shipped separately (PR #6); see the last section.

## 1. What this is

The `platform_administrator` role (Auris Nexus staff) gets a command centre for running Sebetsa as a business: customers, revenue, onboarding and account control. It is a separate set of screens and server functions. It is never the default for any other role.

## 2. Architecture

- **Server:** five `SECURITY DEFINER` functions in `supabase/migrations/20261211100000_platform_owner_command_centre.sql`. Each pins `search_path` and first calls `platform_require_admin()`, which raises `42501` unless the JWT `app_metadata.role` is `platform_administrator`. Anon has no execute. The helper itself is not callable by clients.
- **Client:** `src/features/platformAdmin/` (service, format utilities, KPI strip, revenue page, organisations page and table, organisation detail modal). The client never filters for security; it only displays what the server returns.
- **Reused, not duplicated:** `platform_command_center()` (needs-attention list, 6-month trend), `BillingModal`, `PaymentModal`, `LedgerModal`, `CreateOrganizationModal`, `usePresence`, the billing ledger tables and `audit_log`.
- **Routes** (all behind `platform.view`): `/platform` (command centre, KPIs), `/platform/revenue`, `/organizations`, `/platform/onboarding`.
- **Removed:** the old "Subscribers" page, replaced by the Organisations page.

## 3. Functions

| Function | Purpose |
|---|---|
| `platform_overview(from, to)` | Organisation and subscription counts, MRR/ARR, receivables, period cash figures with previous-period comparison, churn availability |
| `platform_revenue_series(from, to, grain)` | Invoiced / collected / refunds+reversals / waivers per day or month per currency (day limited to 92 days) |
| `platform_organizations(...)` | Server-side search, filter, whitelisted sort and pagination (max 100 per page) |
| `platform_organization_detail(id)` | Profile, subscription, usage counts, invoice balances, transactions, platform audit events |
| `platform_set_organization_status(id, status, reason)` | Suspend, reactivate or activate. Reason (5+ chars) is mandatory, audited with actor, before and after. No-op changes write nothing. Never deletes data |

## 4. Metric definitions

Business timezone is Africa/Johannesburg. Amounts are shown per currency and are never summed across currencies.

- **MRR:** sum of `subscriptions.monthly_amount` for subscriptions that are `active` or `past_due`. Trialing and cancelled are excluded. MRR is never derived from payments.
- **ARR:** MRR x 12.
- **Average revenue per organisation:** MRR divided by paying organisations.
- **Invoiced:** `amount_due` on invoices for the period.
- **Collected (gross):** `payment` transactions by `paid_on`. **Refunds/reversals** are tracked separately. **Collected (net)** = gross minus refunds and reversals.
- **Waivers:** `waiver` transactions, kept separate from collection.
- **Failed payments:** count of `failed` transactions.
- **Outstanding receivables:** sum of positive invoice balances, where balance = amount due - waived - net received.
- **Previous period:** the same length immediately before the selected range. A percentage change is not shown when the previous value is zero.
- **Churn: unavailable.** Subscriptions do not record a cancellation date, so churn cannot be calculated honestly. The UI says so. It needs a `cancelled_at` column (see gaps).

## 5. Permission model and security controls

- Only the JWT role `platform_administrator` passes `platform_require_admin()`. A role in the `profiles` table is **not** trusted over the token (tested).
- Verified refused: organisation administrator, supervisor, employee, anon. Navigation items and routes are hidden from all eight other roles, and the direct URL redirects to `/dashboard` with no platform RPC issued (e2e).
- Functions return counts and billing figures only. No employee, client, site or task records are returned. The platform owner remains blocked from tenant operational data by the existing restrictive RLS; nothing was loosened.
- Search input has `%` and `_` stripped; sort and filter values are whitelisted; page size and date range are bounded.
- The billing ledger stays append-only; the status function does not touch it (tested).
- No new tables, no policy changes, no grants beyond `execute` on the five functions.

## 6. Admin actions

Suspend / reactivate / activate: confirm step with mandatory reason, server permission check, audit row (`organization_suspended`, `organization_reactivated`, `organization_status_changed`) with actor, reason, before and after. Pending organisations cannot be suspended. Financial actions reuse the existing ledger RPC `platform_record_transaction`.

## 7. Tests

- Database: `supabase/rls-tests/live_platform_command_centre.sql`, 46 checks (authorisation, metric arithmetic, filters, injection, audit, ledger integrity). Full harness: all suites pass locally.
- Unit: 258 tests pass (includes format helpers and navigation matrix for nine roles).
- E2E: `e2e/platformOwner.spec.ts` (16 tests): owner access, empty state, pagination, phone layout, axe check, three roles x three routes denied, unauthenticated redirect. Full Playwright run: 84 passed. The phone test found and fixed a real horizontal-overflow bug.
- Typecheck, ESLint and production build are clean.

## 8. Known limitations and gaps (nothing below is faked in the UI)

| Requested area | State |
|---|---|
| Churn and its trend | Needs a cancellation date on subscriptions |
| Plans and pricing | `plan_name` is free text; no plans table |
| Subscription change history | Not recorded; only audit rows for status |
| Platform health, error rate, latency, background jobs | No monitoring data source exists |
| Backups and verified restore | No status feed; restore has not been performed |
| Support tickets, billing disputes, feature requests | No ticket system exists; a UI without persistence was deliberately not built |
| Security centre: failed logins, suspicious activity | Auth audit log is empty / not exposed; MFA factor data needs a reviewed definer function |
| Feature flags, announcements, maintenance mode, settings, notification templates | No data model |
| Admin access management, time-limited audited support access | No mechanism |
| Suspension enforcement | Enforced in the database by migration `20261211120000_enforce_organization_suspension.sql` (see below). Only status `suspended` blocks; `inactive` and `pending` are not blocked by the database |

## 9. Rollout

1. Review the migration. It is additive and contains no destructive SQL.
2. Apply to a staging project (none exists yet: owner action O-5), run `supabase/rls-tests/run.sh` equivalents, verify with a platform account.
3. With explicit approval, apply to production, then merge. No production change has been made.


## Server-side suspension enforcement

A suspended organisation is blocked in Postgres itself, not only in the app.

- `caller_org_suspended()` is true when the caller belongs to a suspended organisation. Platform administrators are never treated as suspended. It is evaluated on every request, so suspending or reactivating takes effect immediately with no token refresh.
- A RESTRICTIVE policy `org_suspended_blocked` sits on every table that has a `tenant_id` and on `storage.objects`. Restrictive policies are ANDed with the existing ones, so they can only remove access. `profiles` keeps the user's own row readable, read only.
- Every SECURITY DEFINER plpgsql function that signed-in users can call starts with a guard that raises `42501 organization is suspended`, because those functions bypass RLS. `get_leave_affected_shifts` (SQL language) carries the condition in its query. `record_presence` returns quietly so the app heartbeat never errors and a suspended organisation never looks active. `my_organization_subscription` stays readable so a suspended administrator can still see their plan.
- `current_tenant_id()` is deliberately unchanged. Returning NULL for suspended users would make `p_tenant_id <> current_tenant_id()` checks evaluate to NULL and pass, which would open a cross-tenant hole.
- A suspended user can still sign in, read their own profile and their own organisation row (so the app can explain why access is blocked). Nothing is deleted or altered; reactivating restores access at once.

Tested by `supabase/rls-tests/live_org_suspension.sql` (41 checks): reads, writes, updates and deletes are shut, definer functions refuse, cross-tenant writes through a definer function fail, bystander and inactive organisations are unaffected, the platform owner is unaffected and still sees no tenant data, reactivation restores access immediately, and structural checks prove every tenant table has the policy and every callable definer function has the guard.

Not covered by this change (documented gaps):

- Edge Functions that run with the service role (for example the notification dispatcher) bypass RLS by design, so notifications queued for a suspended organisation can still be dispatched.
- Existing sessions are not terminated; they simply stop returning data and the app shows its blocked screen.
- Only `suspended` is enforced. `inactive` and `pending` organisations are still turned away by the app only.
- SQL helper functions that return only the caller's own scope ids (for example `my_scope_site_ids`) are not guarded, because they expose no tenant rows and the tables they feed are already closed.
