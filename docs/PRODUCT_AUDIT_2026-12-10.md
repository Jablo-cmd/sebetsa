# Sebetsa product and engineering audit — 2026-12-10

Scope: repository at `main` (71b1009) and the live Supabase project. Evidence-based; each finding says how it was verified. Nothing here was changed except where stated.

## 1. Verdict

The foundation is strong and unusually disciplined for this stage: strict typing, clean lint, a real database security model verified against the live project, a CI gate that blocks deploy. What stands between this and "100%" is **not features** — it is (a) verifying the app against the new site-scoped database rules, (b) operability (monitoring, backups, a working notification pipeline), and (c) a few release-hygiene contradictions.

## 2. What was measured

| Check | Result |
|---|---|
| TypeScript (`tsc -b --noEmit`) | Clean |
| ESLint (incl. jsx-a11y) | Clean |
| Unit tests | 172 passing, 24 files |
| Production build | OK, 4 s. Main chunk 333 kB (98 kB gzip); screens are lazy-loaded |
| Source size | ~31.6k lines TS/TSX, 24 feature modules |
| Live DB scope-isolation test | 63/63 (rolled back, nothing persisted) |
| Live RLS | Forced on all tables, anon has 0 table/function privileges |
| `npm audit --omit=dev` | 7 advisories (see P2-3) |

## 3. Findings by priority

### P0 — verify before real users depend on it

**P0-1. The UI has not been tested against the new scoped database rules.**
Phases 1–2 deliberately narrowed what site managers, supervisors, regional managers, employees and client users can read. The database is proven correct; the screens are not. Likely visible effects: blank names in places that embed another person's record (`attendanceService.ts:187`, `teamService.ts:92`), empty lists for employees where tenant-wide lists existed, supervisors lacking the bulk task jobs. Existing e2e tests mock the API (they seed a session and fake rows), so they cannot catch this.
*Action:* one manual pass per role (org admin, ops manager, regional, site manager, supervisor, HR, employee, client) on staging; then add a handful of Playwright tests that run against a real seeded database, not mocks. Consider a read-only "colleague directory" view (name only) so rosters and attendance screens still show names.

**P0-2. The scope-isolation test is not in CI.**
`supabase/rls-tests/live_scope_isolation.sql` is the only suite that exercises site/region/client roles, and CI's RLS job (`run.sh`) does not run it. The older RLS tests never reference scoped roles. A future migration could silently re-open cross-site access.
*Action:* run it in the CI RLS job against the disposable database (it is already self-contained and always rolls back). Also confirm older tests that act as managers still pass; they may assume tenant-wide access. Docker was unavailable in this session so the repo suite has not been run since the scope changes.

**P0-3. Notifications do not work yet.**
The Edge Function is deployed but its secret is unset (so it returns 401) and no schedule calls it. Until a dispatch secret, a provider key, and a schedule exist, no email/SMS/WhatsApp leaves the system; outbox rows just queue. Product claims about alerts (escalations, leave decisions, incidents) are not true today.

### P1 — needed for a production launch

**P1-1. No error tracking or alerting.** No Sentry-class tool, no React error boundary (`ErrorBoundary` appears nowhere), only one `console.error`. A render crash shows a blank page and nobody is told. *Action:* add an error boundary plus error reporting; add Supabase log alerts for auth and 5xx spikes.

**P1-2. Backups and recovery are unverified.** Point-in-time recovery and backup retention have not been checked (dashboard only). *Action:* confirm PITR is on, then do and document one restore drill.

**P1-3. Leaked-password protection is off** (dashboard toggle, Auth → Password security). Also confirm MFA is mandatory for admin roles; the MFA module exists but enforcement policy was not audited.

**P1-4. Hosting is inconsistent.** CI deploys to **GitHub Pages**, but the repo also carries `vercel.json` (with headers and SPA rewrites) and `public/_headers` (Netlify/Cloudflare format). Neither Vercel nor Pages honours the other's file. Net effect: depending on where it actually runs, the security headers you think you have may not be applied. *Action:* pick one host and delete the others' config.

**P1-5. `public/_headers` would break the app if it ever took effect.** Its Content-Security-Policy says `connect-src 'none'`, which blocks every Supabase request. It is harmless only because no current host reads it. When the host is chosen, ship a CSP that allows the Supabase project origin (and `wss:` if realtime is used) and test it. Also missing from `vercel.json`: HSTS, CSP, Permissions-Policy.

**P1-6. Migration history was out of step with the repo** (version numbers only). Repaired in this session; adopt one workflow (repo migrations applied via the CLI) so it cannot drift again. The connector stamps its own versions; avoid mixing.

### P2 — quality and maintainability

**P2-1. Test depth is uneven.** 7 modules have no unit tests: users (1.2k lines), auth (1.0k), compliance, workforceDevelopment, tasks, tenant, documents, notifications, MFA, dashboard, platform. Auth and MFA being untested is the highest-risk gap. e2e specs exist for most domains but run on mocked data.

**P2-2. Authorization is enforced in two places.** UI permission checks (`rbac`, `RequirePermission`) and database rules must agree. They now diverge for scoped roles: the UI still says a site manager may "manage operations" tenant-wide, while the database only allows their sites. Generate UI permissions from one shared definition or at least test the matrix both sides.

**P2-3. Dependency advisories (production).** `react-router-dom` (high; fix is a v7 major upgrade), `zod` (high, memory exhaustion on oversized collections; fix is v4, breaking), `dompurify` (via jspdf, fixable), `ws` (fixable), supabase-js (low). None are exploitable in an obvious way here, but plan upgrades; at minimum run `npm audit fix` for the non-breaking ones and pin Dependabot.

**P2-4. Bundle:** the 333 kB main chunk is acceptable; the remaining cost is many tiny hook chunks (one file per hook). Not a user problem, but over-splitting adds request overhead on slow mobile networks. Low priority.

**P2-5. Documentation is stale.** `docs/DOMAIN_STATUS.md` was last reconciled 2026-10-06 and calls every domain "CLOSED"; it does not mention scope-aware authorization, the Edge Function status, or this audit. "Repository identity purification — IN PROGRESS" is undefined. *Action:* reconcile it and keep one status document.

**P2-6. `auth-users.sql` at the repo root** looks like operational/seed SQL outside `supabase/`. Confirm it contains no credentials and move it or delete it.

### Product-level observations (as an analyst)

- **Breadth is ahead of depth.** 13 "closed" domains is broad coverage, but the audit found nothing showing real-user usage, onboarding, or data import. Pre-launch priorities for adoption: guided setup (org → sites → people → shifts), CSV import for employees/sites, and an empty-state strategy.
- **Mobile/field reality.** Attendance and tasks are the daily-use loop for field staff. The offline/GPS layer is a product decision still open; without it, clock-in at poor-signal sites fails. Decide whether v1 is online-only and say so.
- **Multi-tenant commercial model.** Billing units exist (subscriptions) but no payment flow was seen. If you sell this, the path from sign-up to paid tenant needs an owner.
- **Compliance posture.** Strong audit logging and RLS. Missing for enterprise sales: documented data-retention/deletion (POPIA/GDPR requests), a privacy policy and DPA, and a status page.

## 4. Recommended order of work

1. Staging click-through per role + fix fallout (P0-1), then real-DB Playwright tests.
2. Put the scope test in CI; run the Docker RLS suite (P0-2).
3. Set the dispatch secret, provider keys and a schedule (P0-3).
4. Error boundary + error tracking; backups/PITR drill; password protection (P1-1..3).
5. Choose one host; fix headers and CSP (P1-4, P1-5).
6. Tests for auth/MFA/users; dependency upgrades; doc reconciliation (P2).

## 5. What is already good (keep)

Strict TypeScript with zero errors; a CI gate (typecheck, lint, unit, Deno, RLS, e2e) that must pass before deploy; forced RLS everywhere; definer functions with pinned search paths and in-body authorization; private storage buckets with size and type limits; platform-admin isolation from tenant data; an outbox design for notifications with leases, retry and dead-lettering; lazy-loaded routes and a stale-chunk recovery handler.
