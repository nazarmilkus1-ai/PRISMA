#!/usr/bin/env bash
# Applies all migrations to a throwaway database and runs db/tests/*.sql. Needs a local Postgres (PGHOST/PGPORT/PGUSER).
set -euo pipefail
cd "$(dirname "$0")/.."
DB=orvex_test_$$
export PGOPTIONS='--client-min-messages=warning'
psql -v ON_ERROR_STOP=1 -q -d postgres -c "drop database if exists $DB" -c "create database $DB"
trap 'psql -q -d postgres -c "drop database if exists $DB" >/dev/null' EXIT
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f db/bootstrap/supabase_stub.sql
for f in db/migrations/*.sql; do echo "migrate $f"; psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$f"; done
for f in db/tests/*.sql; do echo "test $f"; psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$f"; done
echo "ORVEX db tests passed"
