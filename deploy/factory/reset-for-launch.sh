#!/usr/bin/env bash
# Prepares a self-hosted factory database for production launch:
#   - Deletes ALL users (auth.users + user_profiles) and operational data
#     (work orders and everything under them, stops, requests, attendance days,
#      messages, sent mails, delegations, device tokens, admin log) plus their
#      files in storage. Every machine goes back to running.
#   - Keeps what was set up: machines, departments, roles and permissions, failure
#     codes, employees, the store and its book, preventive plans (their dates start
#     from today), request paths, settings, factory_meta.schema_migrations.
#   - Idempotent and FK-consistent inside a single transaction.
#
# Host guard note:
#   `db`, `localhost`, and `127.0.0.1` are allowed because the company server's
#   docker-compose sets POSTGRES_HOST=db on the internal Docker network.
#   Any cloud/external host or supabase.co/supabase.com URL is refused.
#
# Refuses cloud/unknown targets and requires typing the printed target token
# (<db>@<domain>) to proceed.
#
# Usage:
#   bash factory/reset-for-launch.sh
source "$(dirname "$0")/lib.sh"
require_running_db

PG_HOST="$(env_get POSTGRES_HOST)"
PG_DB="${TARGET_DB:-$(env_get POSTGRES_DB)}"
DOMAIN="$(env_get PROXY_DOMAIN)"
PUB_URL="$(env_get SUPABASE_PUBLIC_URL)"

# Refuse cloud or unknown targets
case "${PG_HOST:-}" in
  db|localhost|127.0.0.1) ;;
  *) die "Refusing non-local POSTGRES_HOST='${PG_HOST:-}' (cloud/unknown target blocked)." ;;
esac
case "${PUB_URL:-}" in
  *supabase.co*|*supabase.com*) die "Refusing cloud SUPABASE_PUBLIC_URL='$PUB_URL'." ;;
esac
[ -n "$PG_DB" ] || die "POSTGRES_DB is empty in $ENV_FILE"

CONFIRM_TOKEN="${PG_DB}@${DOMAIN:-localhost}"
cat >&2 <<INFO
============================================================
  CMMS RESET FOR LAUNCH (DELETES USERS & OPERATIONAL DATA)
  Container : $DB_CONTAINER
  Host      : $PG_HOST
  Database  : $PG_DB
  Domain    : ${DOMAIN:-localhost}
  Public URL: ${PUB_URL:-unset}
============================================================
INFO

if [ -n "${RESET_CONFIRM:-}" ]; then
  typed="$RESET_CONFIRM"
else
  read -r -p "Type '$CONFIRM_TOKEN' to confirm reset: " typed
fi
[ "$typed" = "$CONFIRM_TOKEN" ] || die "Confirmation mismatch ('$typed' != '$CONFIRM_TOKEN'). Aborted."

docker exec -i -e PGPASSWORD="$(env_get POSTGRES_PASSWORD)" \
  -e PGOPTIONS='-c client_min_messages=warning' "$DB_CONTAINER" \
  psql -v ON_ERROR_STOP=1 -X -q -U postgres -d "$PG_DB" <<SQL
BEGIN;
-- The audit tables are append-only via triggers; replica mode lets this one job empty them.
-- It also skips cascades, so the sweep at the end removes whatever hung on the deleted rows.
SET LOCAL session_replication_role = replica;

DELETE FROM public.work_orders;
DELETE FROM public.work_order_commands;
DELETE FROM private.work_order_counters;
DELETE FROM public.pm_template_machine_state;
UPDATE public.pm_schedule SET last_order_id = NULL, last_done_at = NULL, hours_from = now(), next_due = greatest(next_due, current_date);
DELETE FROM public.downtime_logs;
DELETE FROM public.machine_process_logs;
DELETE FROM public.machine_internal_stops;
DELETE FROM public.requests;
DELETE FROM public.notifications;
DELETE FROM public.flow_log;
DELETE FROM public.flow_tasks;
DELETE FROM public.flow_runs;
DELETE FROM public.facility_requests;
DELETE FROM public.attendance_days;
DELETE FROM public.report_mails;
DELETE FROM public.department_delegations;
DELETE FROM public.support_tickets;
DELETE FROM public.device_tokens;
DELETE FROM public.admin_audit_log;
DELETE FROM private.login_guard;
DELETE FROM storage.objects WHERE bucket_id IN ('work-order-attachments', 'request-files');
DELETE FROM public.user_profiles;
DELETE FROM auth.refresh_tokens;
DELETE FROM auth.users;
UPDATE public.machines SET status = 'running', updated_at = now() WHERE status NOT IN ('running', 'offline');
ALTER SEQUENCE IF EXISTS public.admin_audit_log_id_seq RESTART WITH 1;

$ORPHAN_SWEEP_SQL

COMMIT;
SQL

log "Reset complete on $PG_DB. Master data preserved; users & operational rows cleared."
