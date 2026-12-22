#!/usr/bin/env bash
# Prepares a self-hosted factory database for production launch:
#   - Deletes ALL users (auth.users + user_profiles) and operational data
#     (work_orders + events/commands/parts/attachments/comments/pm_readings,
#      downtime_logs, machine_process_logs, delegations, support_tickets,
#      device_tokens, admin_audit_log) plus storage.objects for
#      work-order-attachments, and resets operational sequences.
#   - Keeps master/config data intact (machines, factory_departments,
#     factory_roles, failure_codes, spare_parts, machine_bom, pm_templates,
#     pm_template_items, app_settings, factory_meta.schema_migrations).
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
  psql -v ON_ERROR_STOP=1 -X -q -U postgres -d "$PG_DB" <<'SQL'
BEGIN;

ALTER TABLE public.work_order_attachments DISABLE TRIGGER trg_wo_attachments_immutable;
ALTER TABLE public.work_order_comments    DISABLE TRIGGER trg_wo_comments_immutable;
ALTER TABLE public.work_order_commands    DISABLE TRIGGER trg_wo_commands_immutable;
ALTER TABLE public.work_order_events      DISABLE TRIGGER trg_wo_events_immutable;
ALTER TABLE public.work_order_parts       DISABLE TRIGGER trg_wo_parts_immutable;
ALTER TABLE public.admin_audit_log        DISABLE TRIGGER trg_admin_audit_immutable;
-- storage.objects belongs to another role here, so its delete guard is lifted by its own setting.
SET LOCAL storage.allow_delete_query = 'true';

DELETE FROM public.pm_readings;
DELETE FROM public.pm_template_machine_state;
DELETE FROM public.work_order_attachments;
DELETE FROM public.work_order_comments;
DELETE FROM public.work_order_parts;
DELETE FROM public.work_order_events;
DELETE FROM public.work_order_commands;
DELETE FROM public.downtime_logs;
DELETE FROM public.machine_process_logs;
DELETE FROM public.work_orders;
DELETE FROM private.work_order_counters;
DELETE FROM public.department_delegations;
DELETE FROM public.support_tickets;
DELETE FROM public.device_tokens;
DELETE FROM public.admin_audit_log;
DELETE FROM storage.objects WHERE bucket_id = 'work-order-attachments';
DELETE FROM public.user_profiles;
DELETE FROM auth.users;

ALTER SEQUENCE IF EXISTS public.admin_audit_log_id_seq RESTART WITH 1;

ALTER TABLE public.work_order_attachments ENABLE TRIGGER trg_wo_attachments_immutable;
ALTER TABLE public.work_order_comments    ENABLE TRIGGER trg_wo_comments_immutable;
ALTER TABLE public.work_order_commands    ENABLE TRIGGER trg_wo_commands_immutable;
ALTER TABLE public.work_order_events      ENABLE TRIGGER trg_wo_events_immutable;
ALTER TABLE public.work_order_parts       ENABLE TRIGGER trg_wo_parts_immutable;
ALTER TABLE public.admin_audit_log        ENABLE TRIGGER trg_admin_audit_immutable;

COMMIT;
SQL

log "Reset complete on $PG_DB. Master data preserved; users & operational rows cleared."
