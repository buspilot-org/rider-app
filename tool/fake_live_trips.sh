#!/usr/bin/env bash
# Fake live trips and ETAs in the LOCAL Supabase database (development only).
#
#   tool/fake_live_trips.sh          # arrival times only (seed default)
#   tool/fake_live_trips.sh --map    # route A visible on the map as well
#   tool/fake_live_trips.sh --clean  # remove the fake trips
#
# DB_URL defaults to the local stack of buspilot-org/server.
set -euo pipefail

DB_URL="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:55322/postgres}"
case "$DB_URL" in
  *@127.0.0.1:*|*@localhost:*) ;;
  *) echo "Refusing to write fake data to a non-local database: $DB_URL" >&2; exit 1 ;;
esac

here="$(cd "$(dirname "$0")" && pwd)"
case "${1:-}" in
  --clean) psql "$DB_URL" -v clean=on -v map=off -f "$here/fake_live_trips.sql" ;;
  --map) psql "$DB_URL" -v clean=off -v map=on -f "$here/fake_live_trips.sql" ;;
  "") psql "$DB_URL" -v clean=off -v map=off -f "$here/fake_live_trips.sql" ;;
  *) echo "usage: $0 [--map|--clean]" >&2; exit 2 ;;
esac
