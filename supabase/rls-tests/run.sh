#!/usr/bin/env bash
# Disposable PostgreSQL RLS/trigger/SECURITY DEFINER regression harness.
#
# Runs, in order:
#   1. every behavioural script in supabase/rls-tests/*.sql (each is its own
#      transaction, rolled back, and aborts with an exception on failure), then
#   2. every catalog-level test in supabase/rls-tests/tests/*.test.sql (these
#      record rows in test_util.results).
# Any failing script fails the run; all scripts are always attempted so one
# failure does not hide others.
#
# Set RLS_ONLY=<file.sql> to run a single behavioural script (catalog tests still run).
#
# Default: starts a throwaway postgres:17-alpine container (needs Docker).
# Alternative: set RLS_HARNESS_DATABASE_URL to a libpq connection string for an
# EMPTY, disposable database whose name contains "rls_test" (the harness
# creates schemas/roles in it). Example:
#   RLS_HARNESS_DATABASE_URL='postgresql://postgres@localhost:5432/sebetsa_rls_test' \
#     bash supabase/rls-tests/run.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
MIGRATIONS_DIR="$REPO_ROOT/supabase/migrations"
CONTAINER_NAME="sebetsa-rls-harness-$$"
PGPASSWORD="harness"
PGPORT="55432"

if [ -n "${RLS_HARNESS_DATABASE_URL:-}" ]; then
  MODE=url
  psql_exec() { psql "$RLS_HARNESS_DATABASE_URL" -v ON_ERROR_STOP=1 -q "$@"; }
  db_name="$(psql "$RLS_HARNESS_DATABASE_URL" -t -A -c 'select current_database()')"
  case "$db_name" in
    *rls_test*) ;;
    *) echo "Refusing to run: database '$db_name' does not look disposable (name must contain 'rls_test')." >&2; exit 2 ;;
  esac
else
  MODE=docker
  cleanup() { docker rm -f "$CONTAINER_NAME" >/dev/null 2>&1 || true; }
  trap cleanup EXIT

  docker run -d --name "$CONTAINER_NAME" \
    -e POSTGRES_PASSWORD="$PGPASSWORD" \
    -e POSTGRES_DB=sebetsa_rls_test \
    -p "$PGPORT:5432" postgres:17-alpine >/dev/null

  psql_exec() {
    PGPASSWORD="$PGPASSWORD" docker exec -i "$CONTAINER_NAME" \
      psql -v ON_ERROR_STOP=1 -q -U postgres -d sebetsa_rls_test "$@"
  }

  ready=false
  for _ in $(seq 1 60); do
    if docker exec "$CONTAINER_NAME" psql -U postgres -d sebetsa_rls_test -c 'select 1' >/dev/null 2>&1; then
      ready=true
      break
    fi
    sleep 1
  done
  if [ "$ready" != true ]; then
    docker logs "$CONTAINER_NAME" >&2 || true
    exit 1
  fi
fi

psql_exec < "$SCRIPT_DIR/00_auth_stub.sql" >/dev/null

psql_exec <<'SQL'
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role NOLOGIN; END IF;
END $$;

-- Reproduce what a hosted Supabase project grants outside of migration
-- history: every object created in `public` is executable/accessible to
-- anon, authenticated and service_role by default. A plain Postgres harness
-- without this cannot catch "revoke ... from public" mistakes, because the
-- implicit grants that make them exploitable do not exist.
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON SEQUENCES TO anon, authenticated, service_role;
GRANT USAGE ON SCHEMA public TO anon, service_role;

-- Minimal storage schema. RLS is enabled on storage.objects exactly as on a
-- hosted project, otherwise the bucket policies in the migrations would be
-- inert and untestable; `authenticated` holds the same base grants hosted
-- Supabase gives it.
CREATE SCHEMA storage;
CREATE TABLE storage.buckets (id text primary key, name text not null, public boolean not null default false);
CREATE TABLE storage.objects (
  id uuid primary key default gen_random_uuid(),
  bucket_id text not null references storage.buckets(id),
  name text not null
);
CREATE OR REPLACE FUNCTION storage.foldername(name text)
RETURNS text[] LANGUAGE sql IMMUTABLE AS $fn$
  SELECT string_to_array(name, '/');
$fn$;
ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;
GRANT USAGE ON SCHEMA storage TO anon, authenticated, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON storage.objects TO authenticated;
GRANT SELECT ON storage.buckets TO authenticated;
GRANT ALL ON storage.objects, storage.buckets TO service_role;
SQL

psql_exec < "$SCRIPT_DIR/01_test_util.sql" >/dev/null

for migration in "$MIGRATIONS_DIR"/*.sql; do
  echo "Applying $(basename "$migration")"
  psql_exec < "$migration" >/dev/null
done

FAILED_SCRIPTS=()
PASSED_SCRIPTS=0

run_script() {
  local script="$1" name out status pass_count
  name="$(basename "$script")"
  set +e
  out="$(psql_exec < "$script" 2>&1)"
  status=$?
  set -e
  if [ "$status" -ne 0 ]; then
    echo "FAIL  $name"
    printf '%s\n' "$out" | grep -v 'PASS' | tail -n 15 | sed 's/^/      /'
    FAILED_SCRIPTS+=("$name")
  else
    pass_count="$(printf '%s\n' "$out" | grep -c 'PASS' || true)"
    echo "ok    $name ($pass_count PASS notices)"
    PASSED_SCRIPTS=$((PASSED_SCRIPTS + 1))
  fi
}

for script in "$SCRIPT_DIR"/*.sql; do
  [ -n "${RLS_ONLY:-}" ] && [ "$(basename "$script")" != "$RLS_ONLY" ] && continue
  case "$(basename "$script")" in 00_*|01_*) continue ;; esac
  run_script "$script"
done
for script in "$SCRIPT_DIR"/tests/*.test.sql; do
  run_script "$script"
done

psql_exec -t -A -c "select case when passed then 'PASS' else 'FAIL' end || '  ' || name || case when detail = '' then '' else ' (' || detail || ')' end from test_util.results order by id;"
RECORDED_FAILS=$(psql_exec -t -A -c "select count(*) from test_util.results where not passed;")
RECORDED_TOTAL=$(psql_exec -t -A -c "select count(*) from test_util.results;")

if [ "${#FAILED_SCRIPTS[@]}" -eq 0 ] && [ "$RECORDED_FAILS" -eq 0 ]; then
  echo "ALL PASSED: $PASSED_SCRIPTS scripts, $RECORDED_TOTAL recorded catalog checks"
  exit 0
fi

echo "FAILED: ${#FAILED_SCRIPTS[@]} script(s) [${FAILED_SCRIPTS[*]:-}], $RECORDED_FAILS of $RECORDED_TOTAL recorded checks"
exit 1
