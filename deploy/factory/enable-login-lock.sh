#!/usr/bin/env bash
# Makes the sign-in service lock an account after several wrong passwords.
# Run it after apply-migrations.sh. Safe to run again. People already signed in stay in;
# signing in stops for a few seconds while the service restarts.
# Usage (from deploy/): bash factory/enable-login-lock.sh
# The numbers (5 tries, 15 minutes) are changed from the Admin page > إعدادات عامة.
set -euo pipefail
source "$(dirname "$0")/lib.sh"
require_running_db

AUTH_CONTAINER="${AUTH_CONTAINER:-supabase-auth}"
ON="GOTRUE_HOOK_PASSWORD_VERIFICATION_ATTEMPT_ENABLED"
URI="GOTRUE_HOOK_PASSWORD_VERIFICATION_ATTEMPT_URI"

# The service must be able to ask before it is told to: a missing function would keep everyone out.
answer="$(db_psql -tA -c "SELECT CASE WHEN has_function_privilege('supabase_auth_admin', 'public.password_verification_attempt(jsonb)', 'EXECUTE') THEN public.password_verification_attempt('{\"user_id\":\"00000000-0000-0000-0000-000000000000\",\"valid\":true}') ->> 'decision' END" 2>/dev/null || true)"
[ "$answer" = continue ] || die "The database is not ready for this. Run factory/apply-migrations.sh first."

is_on() { docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$AUTH_CONTAINER" | grep -qx "$ON=true"; }
if is_on; then log "the login lock is already on"; exit 0; fi

label() { docker inspect -f "{{index .Config.Labels \"com.docker.compose.$1\"}}" "$AUTH_CONTAINER"; }
project="$(label project)"; workdir="$(label project.working_dir)"; service="$(label service)"
IFS=',' read -r -a files <<< "$(label project.config_files)"
[ -n "$project" ] && [ "${#files[@]}" -gt 0 ] || die "$AUTH_CONTAINER was not started with docker compose"

target=""; args=()
for f in "${files[@]}"; do
  [ -f "$f" ] || die "Missing $f"
  args+=(-f "$f")
  if [ -z "$target" ] && grep -q "$ON" "$f" && grep -q "$URI" "$f"; then target="$f"; fi
done
[ -n "$target" ] || die "The two $ON / _URI lines are not in: ${files[*]}"

up() { docker compose -p "$project" --project-directory "$workdir" "${args[@]}" up -d --no-deps "$service" >/dev/null; }
healthy() {
  for _ in $(seq 1 45); do
    [ "$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$AUTH_CONTAINER" 2>/dev/null)" = healthy ] && return 0
    sleep 2
  done
  return 1
}

backup="$target.before-login-lock"
cp "$target" "$backup"
sed -E "s/^([[:space:]]*)#[[:space:]]*($ON|$URI):/\1\2:/" "$backup" > "$target"
if up && healthy && is_on; then
  log "the login lock is on. The old file is kept at $backup"
else
  warn "the sign-in service did not come back, putting the old settings back"
  cp "$backup" "$target"; up; healthy || true
  die "The login lock is still off. See: docker logs --tail 50 $AUTH_CONTAINER"
fi
