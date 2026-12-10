# Sebetsa production-readiness report

Evidence-based status. Nothing here is marked done unless its acceptance criteria were demonstrated; each row says how.
Companion: `PRODUCTION_READINESS_ROADMAP.md` (the checklist). Last updated 2026-12-10.

**Current verified score: 68/100** (2026-12-10, up from the 56/100 baseline). Same seven categories as the baseline audit.
Verdict unchanged: **ready for a controlled pilot, not for open commercial launch.** Every point below rests on evidence in this file or the roadmap release logs.

| Category | Baseline | Now | Why it moved | What still holds it back |
|---|---:|---:|---|---|
| Product proposition | 7/10 | 7/10 | No change | Client portal is read-only and unverified in a browser |
| Functional completeness | 10/15 | 12/15 | CSV import, ledger refund/waiver/reversal screens, notification settings and admin delivery view, privacy notice | No onboarding wizard or client portal; earlier-month ledger not browsable |
| Architecture and maintainability | 7/10 | 8/10 | All major dependencies upgraded, 0 `npm audit` vulnerabilities, real `tsc -b` gate | Service layer untested against a real backend |
| Security and tenant isolation | 15/20 | 17/20 | Scope-aware RLS (118 checks), 44-check role matrix, site scope on incident/procurement RPCs, CSP/HSTS live, CSV formula neutralising, MFA code ready | 0 of 3 privileged accounts have MFA, so enforcement is off; leaked-password protection off; no server-side aal2; storage, HR tables and realtime not in the role tests |
| Testing and QA | 8/15 | 11/15 | 243 unit tests, about 230 database checks in CI, 17 Deno tests, 68 e2e, all gated by one Release gate | No staging, no manual per-role pass, no 20-step acceptance run, services not covered |
| Reliability and operations | 5/15 | 6/15 | Attendance duplicate guard live, notification outbox with retry/dead-letter, error boundary | Backups/PITR unverified, no restore drill, no error tracking, production still deploys without waiting for CI |
| Commercial readiness | 4/15 | 7/15 | Append-only billing ledger live with screens, consent log, versioned privacy acknowledgement (gate off), CSV import, documented online-only decision | POPIA documents unreviewed by counsel, no erasure/export tooling, no payment gateway, notifications have never actually sent |
| **Total** | **56** | **68** | | |

Not counted because it is not demonstrated: real message delivery, a restore, behaviour of the upgraded libraries against a real backend, anything that needs the owner actions O-1 to O-7.
Likely next movements: staging plus restore drill and acceptance run (+8 to +10), MFA enrolled and enforced with branch protection and gated deploys (+4), counsel-reviewed POPIA documents with erasure/export (+3), client portal (+3).

## Evidence log

| Area | Claim | Evidence | Limit of the evidence |
|---|---|---|---|
| Accessibility | All 19 axe colour-contrast failures fixed | Playwright 68/68 locally; CI run on PR #3 (commit fa313fe) green incl. Release gate | Automated axe only; no manual keyboard or screen-reader pass yet |
| CI gate | One aggregate `Release gate` job requires every check | CI run on PR #3 shows the job succeeded | Not enforced: GitHub branch protection and Vercel deployment checks are owner actions, so Vercel still deploys `main` regardless |
| Scoped authorization | 63 scope checks | Rolled-back live run on 2026-12-10; now also runs in the CI database job (PR #3 green) | Does not cover storage objects, HR-domain tables, realtime |
| Role matrix | 44 checks: platform-owner boundary, ops manager, HR, privilege escalation, DELETE paths, audit log append-only, anon | Rolled-back live run 44/44 on 2026-12-10 | Added after fa313fe; CI result pending. Some denials come from triggers/helpers rather than RLS (same outcome) |
| SECURITY DEFINER review | All public definer functions pin `search_path`; none executable by `anon`; every one callable by signed-in users contains an authorization check | Read-only catalog queries on live, 2026-12-10 | The authorization-check test is a keyword heuristic over function source, not a proof of correctness per function |
| Business dates | 17 UTC/local-mixed derivations replaced; boundary tests | 11 unit tests pass under TZ=UTC, Africa/Johannesburg, America/New_York, Pacific/Auckland | Uses the Africa/Johannesburg default; per-organisation timezone is not wired to the UI yet |
| Attendance duplicates | Unique index per (employee, shift); `already_recorded` error | Live had 0 duplicate pairs; rolled-back live dry run: first clock-in ok, second rejected, raw duplicate hits the index | Applied to live (verified: unique index present). No concurrent-session load test yet |
| Error handling | Route-level error boundary, global error handlers, central `reportError` | 5 unit tests; typecheck/lint clean | Reporter is console-only until an error-tracking account exists (owner action O-6). Not exercised in a real browser |
| Security headers | CSP, HSTS, Permissions-Policy, COOP added to `vercel.json`; ineffective `public/_headers` removed | Built app served with these exact headers: zero CSP violations on the login page; full e2e suite run against it: 68/68 pass | Not tested against the real Supabase host (no credentials here); realtime, signed-URL downloads and PDF export untested under the policy. Takes effect only when released |
| Billing ledger | Append-only invoices + transactions replace overwrite-on-upsert payments; partial payments no longer read as paid | 15-scenario suite (`live_billing_ledger.sql`) passes in the CI harness run locally on PostgreSQL 16; rolled-back live dry run: migration applies, the 1 existing payment is backfilled (1 invoice, 1 transaction, status paid), command-centre figures identical before/after | Applied to live (1 invoice, 1 transaction, balance 0 verified afterwards). Refund, waiver and reversal screens now exist but are not browser-verified. Tested on PG16 locally, CI uses PG17 |

## Not yet started or blocked

Backups/restore drill, MFA enforcement, client portal, per-role UI pass, performance review, the 20-step acceptance workflow, retention/erasure/export tooling. See the roadmap for owner
actions that gate several of these.
