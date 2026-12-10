# Sebetsa production-readiness report

Evidence-based status. Nothing here is marked done unless its acceptance criteria were demonstrated; each row says how.
Companion: `PRODUCTION_READINESS_ROADMAP.md` (the checklist). Last updated 2026-12-10.

**Current verified score: not re-scored.** The 56/100 baseline stands until the owner actions in the roadmap are done and the
changes below are released. A higher score will be claimed only against evidence in this file.

## Evidence log

| Area | Claim | Evidence | Limit of the evidence |
|---|---|---|---|
| Accessibility | All 19 axe colour-contrast failures fixed | Playwright 68/68 locally; CI run on PR #3 (commit fa313fe) green incl. Release gate | Automated axe only; no manual keyboard or screen-reader pass yet |
| CI gate | One aggregate `Release gate` job requires every check | CI run on PR #3 shows the job succeeded | Not enforced: GitHub branch protection and Vercel deployment checks are owner actions, so Vercel still deploys `main` regardless |
| Scoped authorization | 63 scope checks | Rolled-back live run on 2026-12-10; now also runs in the CI database job (PR #3 green) | Does not cover storage objects, HR-domain tables, realtime |
| Role matrix | 44 checks: platform-owner boundary, ops manager, HR, privilege escalation, DELETE paths, audit log append-only, anon | Rolled-back live run 44/44 on 2026-12-10 | Added after fa313fe; CI result pending. Some denials come from triggers/helpers rather than RLS (same outcome) |
| SECURITY DEFINER review | All public definer functions pin `search_path`; none executable by `anon`; every one callable by signed-in users contains an authorization check | Read-only catalog queries on live, 2026-12-10 | The authorization-check test is a keyword heuristic over function source, not a proof of correctness per function |
| Business dates | 17 UTC/local-mixed derivations replaced; boundary tests | 11 unit tests pass under TZ=UTC, Africa/Johannesburg, America/New_York, Pacific/Auckland | Uses the Africa/Johannesburg default; per-organisation timezone is not wired to the UI yet |
| Attendance duplicates | Unique index per (employee, shift); `already_recorded` error | Live had 0 duplicate pairs; rolled-back live dry run: first clock-in ok, second rejected, raw duplicate hits the index | NOT applied to live. No concurrent-session load test yet |
| Error handling | Route-level error boundary, global error handlers, central `reportError` | 5 unit tests; typecheck/lint clean | Reporter is console-only until an error-tracking account exists (owner action O-6). Not exercised in a real browser |
| Security headers | CSP, HSTS, Permissions-Policy, COOP added to `vercel.json`; ineffective `public/_headers` removed | Built app served with these exact headers: zero CSP violations on the login page; full e2e suite run against it: 68/68 pass | Not tested against the real Supabase host (no credentials here); realtime, signed-URL downloads and PDF export untested under the policy. Takes effect only when released |
| Billing ledger | Append-only invoices + transactions replace overwrite-on-upsert payments; partial payments no longer read as paid | 15-scenario suite (`live_billing_ledger.sql`) passes in the CI harness run locally on PostgreSQL 16; rolled-back live dry run: migration applies, the 1 existing payment is backfilled (1 invoice, 1 transaction, status paid), command-centre figures identical before/after | NOT applied to live. No screens for refund, reversal or waiver yet. Tested on PG16 locally, CI uses PG17 |

## Not yet started or blocked

Notification tests, backups/restore drill, MFA enforcement, client portal, CSV import, POPIA documents,
per-role UI pass, dependency upgrades, performance review, the 20-step acceptance workflow. See the roadmap for owner
actions that gate several of these.
