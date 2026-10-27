#!/bin/sh
# Recreate a throwaway database in the local postgres:16 container and run one test file on it.
# Usage: supabase/tests/fresh.sh coaches_test.sql
# Container: docker run -d --name bandeja_pg -e POSTGRES_PASSWORD=pg postgres:16
set -e
cd "$(dirname "$0")/.."
C=bandeja_pg
docker exec "$C" rm -rf /tmp/bandeja_migrations /tmp/bandeja_tests
docker cp migrations "$C":/tmp/bandeja_migrations >/dev/null
docker cp tests "$C":/tmp/bandeja_tests >/dev/null
P="docker exec -i $C psql -X -q -U postgres -v ON_ERROR_STOP=1"
$P -c "drop database if exists bandeja_test" -c "create database bandeja_test" >/dev/null
$P -d bandeja_test -f /tmp/bandeja_tests/supabase_stubs.sql >/dev/null
for m in migrations/*.sql; do $P -d bandeja_test -f "/tmp/bandeja_migrations/$(basename "$m")" >/dev/null; done
docker exec -i "$C" psql -X -q -At -F' | ' -U postgres -d bandeja_test -f "/tmp/bandeja_tests/$1"
