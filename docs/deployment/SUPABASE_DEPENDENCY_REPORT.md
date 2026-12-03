# Supabase & External Dependency Report

Every place the applications depend on Supabase or another remote service,
what it is now served by, and what is left.

## 1. Supabase dependencies (all now served by the self-hosted stack)

| Area | Where | Supabase feature | Now served by |
|---|---|---|---|
| Client init | `mobile/lib/main.dart`, `core/config/supabase_config.dart` | `Supabase.initialize(url, key)` | Same SDK, URL/key via `--dart-define` (factory URL) |
| Client init | `web/src/api/supabase.ts` | `createClient` | Same, `VITE_SUPABASE_URL/ANON_KEY` at build (`factory/build-web.sh`) |
| Auth | `mobile/.../supabase_auth_repository.dart`, `web/src/stores/auth.ts` | email+password, sessions, refresh | Self-hosted GoTrue; existing bcrypt hashes imported |
| Profiles & roles | both apps | `user_profiles`, `factory_roles` under RLS | Same tables (imported) |
| Work-order workflow | `supabase_work_order_remote_data_source.dart` | 8 RPCs (`rpc_create/assign/start/add_part/complete/confirm_test_run/close_work_order`, `rpc_attach_work_order_voice_note`) | Same RPCs (schema import) |
| Downtime | `supabase_downtime_remote_data_source.dart`, web Downtime view | `rpc_create/close_downtime_log` | Same |
| Machines | `supabase_machine_remote_data_source.dart` | table reads | Same |
| Production feed (new) | `machine_process_logs`, `rpc_record_machine_process_log` | RPC | Migration `20261203000002` |
| Reporting | web views | 7 `v_*` views | Same |
| Storage | `core/storage/attachment_service.dart` | bucket `work-order-attachments`, signed URLs | Storage API, files in `deploy/volumes/storage` |
| Realtime | `supabase_realtime_sync_service.dart`, web `liveRefresh`/channels | `postgres_changes` on machines, work_orders, downtime_logs, … | Self-hosted Realtime (verified) |
| Edge Functions | `admin-users` (new) | user administration | Self-hosted edge runtime |
| Push token table | `push_notification_service.dart` | `device_tokens` | Same table |
| DB extensions | migrations | `pgcrypto`, `uuid`, publication `supabase_realtime` | Included in `supabase/postgres` image |

The SDKs (`supabase_flutter`, `@supabase/supabase-js`) remain on purpose:
they talk to the company server (`https://<PROXY_DOMAIN>`), not to supabase.com.

### Remaining references to the cloud project

| Reference | Status |
|---|---|
| `mobile/lib/core/config/supabase_config.dart` `defaultValue: https://ptlzpwfrrxfqfprkvbuf.supabase.co` | Only used when a build omits `--dart-define=SUPABASE_URL`. Factory builds MUST pass the factory URL (see deployment guide). Change the default after cut-over. |
| `.github/workflows/deploy-web.yml` (GitHub Pages build) | Cloud-era demo deployment; not used by the factory server. |
| `README.md` / `HANDOFF.md` cloud sections | Historical; the factory path is `docs/deployment/`. |

## 2. Non-Supabase external dependencies

| Dependency | Used for | Without internet | Action |
|---|---|---|---|
| Firebase Cloud Messaging (Google) | Push notifications to phones when the app is closed | No push. In-app realtime updates and local notifications while the app is running still work. | Documented limitation. Options: allow outbound to FCM only, or a future LAN push (e.g. ntfy) — separate project. |
| `google_fonts` (mobile) | Cairo / Inter fonts downloaded at first run | Falls back to the system font (Arabic still renders). | Follow-up: bundle the TTFs and set `GoogleFonts.config.allowRuntimeFetching = false`. |
| Google Fonts (web) | — | — | **Removed**: fonts bundled with the build. |
| jsr.io (edge runtime) | `jose` for JWT verification in the function router | Edge runtime failed to boot | **Removed**: vendored in `deploy/volumes/functions/main/vendor/jose`. |
| `example.com` (mobile connectivity probe) | "Am I online?" | App thought it was always offline → no sync | **Removed**: probes the factory server. |
| npm registry | Building the web app | Build needs the registry once (or a dev PC build: `build-web.sh --host`) | Build artifacts are static; runtime needs nothing. |
| Docker Hub / GHCR | Pulling images | Needed once per install/upgrade | For air-gapped servers: `docker save` on a connected PC, `docker load` on the server. |

## 3. Bugs found while migrating (fixed)

1. **Attachment uploads always denied** — storage policies resolved
   `split_part(name, …)` to `machines.name` inside a join, so no voice note or
   photo could ever be uploaded (even by admins). Fixed in
   `20261203000003_fix_attachment_storage_policies.sql`; covered by e2e tests.
   The same policies exist in the cloud project → the cloud is affected too.
2. **Restore widened privileges** — restoring as `postgres`/`supabase_admin`
   re-granted `anon`/`authenticated` privileges that migrations revoke (e.g.
   anon SELECT on `user_profiles`). Restore/import now run as a temporary role
   without default privileges; verified ACLs equal the source.
3. **Web: admins bounced to /no-access** on direct navigation (auth store race).
4. **Mobile: voice-note upload could block the outbox** forever (missing file
   / permanent 4xx retried endlessly) — fixed on branch `mobile-redesign-c`.
