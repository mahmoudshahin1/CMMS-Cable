# Migration Execution Report — Supabase Cloud → company-hosted

Branch: `infra/self-hosted` (based on `main`). Date: 2026-12-03.
Environment used: developer PC (Windows 11, Docker Desktop 29.9, behind a
TLS-inspecting FortiGate firewall). The company server was **not** accessible
from this session; nothing was deployed there.

## Implemented

| Area | Result |
|---|---|
| Architecture | Self-hosted Supabase on Docker (rationale in `ARCHITECTURE.md`) |
| Deployment package | `deploy/` — pinned upstream stack + `docker-compose.factory.yml` + Caddy (`Caddyfile.factory`) |
| Network hardening | Only Caddy on the LAN; DB pooler and API gateway on 127.0.0.1; Studio behind basic auth on :8443 |
| Offline | Edge runtime `jose` vendored; web fonts bundled; mobile connectivity probe → own server; Caddy internal CA |
| Admin user management | Migration `20261203000001`, Edge Function `admin-users`, web page `/admin/users` (create, edit, activate/deactivate, reset password, roles + web access) with audit log and lockout guards |
| Web landing dashboard | `/dashboard` is the first page; Plant Floor second |
| Production feed | Migration `20261203000002` (`machine_process_logs`, `rpc_record_machine_process_log`) |
| Storage bug fix | Migration `20261203000003` — every attachment upload was denied before |
| Mobile | LAN connectivity probe, optional bundled factory CA, Android network security config |
| Scripts | `deploy/factory/`: setup-env, apply-migrations, create-admin, build-web, export-cloud, import-cloud, migrate-storage, backup, restore, verify, export-ca |
| Down migrations | for the 3 new migrations (down + up verified in a rolled-back transaction) |

## Files changed (main ones)

* `deploy/**` (new), `docs/deployment/*.md` (new)
* `supabase/migrations/20261203000001..3_*.sql`, `supabase/migrations_down/…`
* `supabase/functions/admin-users/index.ts`
* `web/src/views/DashboardView.vue`, `AdminUsersView.vue`, `api/adminUsers.ts`,
  `router/index.ts`, `stores/auth.ts`, `stores/locale.ts`, `components/AppShell.vue`, `main.ts`, `index.html`, `style.css`
* `mobile/lib/core/sync/network/network_lookup_io.dart`, `lib/core/config/factory_trust.dart`, `lib/main.dart`, `android/.../network_security_config.xml`, `pubspec.yaml`

## Tests executed (actual results)

| Test | Result |
|---|---|
| `docker compose config` + port binding audit | only Caddy on 0.0.0.0 |
| All 12 containers healthy | yes |
| Repo migrations 1–17 on a fresh self-hosted DB (+ seed) | applied without error |
| `factory/tests/e2e_admin_rbac.py` (auth, admin function, lockout, deactivation, RLS, roles, production RPC idempotency, breakdown RPC + machine status trigger, voice upload/download/link/signed URL, private bucket, MIME allow-list, unauthorized upload) | **34/34** |
| Realtime `postgres_changes` | event received |
| Web build (`vue-tsc` + vite), i18n check | pass (501 keys) |
| Web in browser against self-hosted API: login, dashboard data, `/admin/users` direct load, create user from UI | pass (after fixing the auth race) |
| Bundled fonts: requests to Google Fonts | 0 |
| Backup (`backup.sh`) incl. TOC + checksums | pass |
| Restore drill into an empty DB + e2e | counts identical, ACLs identical, 34/34 |
| Cloud-path drill: export (read-only) → fresh stack import → verify | 19/19 tables identical, 34/34 |
| **Offline drill**: stack on an `internal` Docker network (no egress), e2e + realtime + HTTPS via Caddy | 34/34, realtime OK, HTTPS OK, no ACME attempts |
| Restart: full `down/up` + DB container restart | data persisted; first auth request after DB restart failed once (stale pooled connection), recovered within 5 s; e2e 34/34 |
| Mobile `flutter analyze` / `flutter test` | no errors/warnings / 144 passed (incl. new LAN probe tests) |
| Down migrations | executed then re-applied in a transaction |

## Not done / needs the owner

1. **Cloud export/import of real data** — requires the production database
   connection string and the cloud service-role key (owner action; procedure in
   `DATABASE_MIGRATION_REPORT.md`).
2. **Company server deployment** — server, DNS name and NAS path were not
   provided. Steps: `DOCKER_DEPLOYMENT_GUIDE.md`.
3. **Off-server backups** — set `BACKUP_REMOTE_DIR` to a NAS mount.
4. **Push notifications** stay on Firebase (internet). In-app realtime works
   on the LAN.
5. **Mobile fonts** still download from Google on first run (system-font
   fallback offline).
6. **Permission matrix per role** is still defined in SQL policies and the
   mobile `AppPermission` enum; the admin UI manages users, roles and web
   access (editable matrix = next phase).
7. The storage-policy bug also exists in the cloud project; apply
   `20261203000003` there only with owner approval (not done).
8. Mobile release build with `--dart-define` and the factory CA must be done on
   a machine with the Flutter Android toolchain.

## Rollback

The cloud project was not modified and remains fully usable. Rolling back
means pointing the apps back to the cloud URL (previous builds). Keep it until
the self-hosted server has run in production and the owner approves
decommissioning.
