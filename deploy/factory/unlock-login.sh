#!/usr/bin/env bash
# Opens an account that was locked after wrong passwords, for when no admin can sign in.
# Usage (from deploy/): bash factory/unlock-login.sh <employee code or e-mail>
#                       bash factory/unlock-login.sh --all
source "$(dirname "$0")/lib.sh"
require_running_db
WHO="${1:-}"
[ -n "$WHO" ] || die "Usage: $0 <employee code or e-mail> | --all"
opened="$(db_psql -tA -v who="$WHO" <<'SQL'
WITH gone AS (
  DELETE FROM private.login_guard g
  WHERE :'who' = '--all'
     OR g.user_id IN (SELECT u.id FROM auth.users u LEFT JOIN public.user_profiles p ON p.id = u.id
                      WHERE lower(u.email) IN (lower(:'who'), lower(:'who') || '@energya.local') OR p.employee_code = :'who')
  RETURNING 1)
SELECT count(*) FROM gone;
SQL
)"
log "opened: $opened"
