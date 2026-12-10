# Release process and rollback

Production: Vercel project `sebetsa` (Auris Nexus team), serving the Vite build. Database and auth: Supabase project
`anssqzhqjnejtyvaoxai`. There is no GitHub Pages deployment.

## The gate

`.github/workflows/ci.yml` ends with one aggregate job, **Release gate**. It succeeds only when typecheck, lint, unit
tests, build, Edge Function checks, the database RLS and scope-isolation suites and the Playwright suite all succeeded.
That single check is the one to require everywhere.

## Required configuration (owner actions, not enforceable from the repository)

1. **GitHub branch protection on `main`:** require a pull request, require the status check `Release gate`, require the
   branch to be up to date, block force pushes.
2. **Vercel:** production must not build from an unchecked commit. Either:
   - enable *Deployment Checks* for the production environment with the GitHub check `Release gate`; or
   - turn off automatic production deployment of `main` (Settings → Git) and promote a preview deployment manually only
     after the gate is green.
3. Verify by opening a pull request whose test fails on purpose: it must not be mergeable, and no production
   deployment must start. Record the result in `PRODUCTION_READINESS_REPORT.md`.

Until both are in place, the gate is advisory: Vercel deploys any commit pushed to `main`.

## Promotion

1. Work on a branch; Vercel builds a preview for each push.
2. Open a pull request into `main`. CI runs.
3. Review the preview deployment against the checklist below.
4. Merge only when `Release gate` is green.
5. Database changes: migrations are applied **before** the application that needs them, are backwards compatible with the
   currently deployed application, and are rehearsed first as a rolled-back dry run (see `supabase/rls-tests`). Use one
   migration workflow only (Supabase CLI or the connector) so history stays aligned.

Preview checklist: sign in as an organisation administrator, a site manager and an employee; open Dashboard, Attendance,
Tasks, Leave; confirm no blank names and no console errors.

## Rollback

- **Application:** Vercel → Deployments → pick the last known-good production deployment → *Promote to Production* (or
  *Instant Rollback*). No rebuild; takes seconds.
- **Database:** migrations are forward-only. To undo one, write a new corrective migration; never edit applied history.
  For data damage use point-in-time recovery (see `docs/RECOVERY.md` once the restore drill has been performed).
- Rolling back the application does not roll back the database. Keep migrations backwards compatible for one release so a
  rollback is safe.
