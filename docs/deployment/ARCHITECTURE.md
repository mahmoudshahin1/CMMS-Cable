# Architecture — Self-Hosted Cable Ops CMMS (factory LAN)

## Decision

**Self-hosted Supabase on Docker, on a company server inside the factory LAN.**

Both options from the migration brief were evaluated against the real code:

| | A. Plain PostgreSQL + custom backend | **B. Self-hosted Supabase (chosen)** |
|---|---|---|
| Database | PostgreSQL | PostgreSQL 17 (`supabase/postgres` image) — same engine as the cloud |
| Mobile app (Flutter, `supabase_flutter`) | Rewrite auth, 10 RPC calls, storage, realtime, outbox sync | **No code rewrite** — change URL + key at build time |
| Web dashboard (`supabase-js`) | Rewrite every query, realtime channel, auth store | **No code rewrite** — build-time env vars |
| Authorization | Re-implement 50+ RLS policies (51× `auth.uid()`) in an API layer | **RLS and SECURITY DEFINER RPCs keep working unchanged** |
| Users / passwords | New auth system, password migration problem | **GoTrue reads the same bcrypt hashes** — users keep passwords |
| Files | New storage service + URL mapping | Same Storage API and paths (`<work_order_id>/voice-notes/...`) |
| Realtime | New WebSocket/LISTEN-NOTIFY layer | Same Realtime protocol and publication |

Option A would rewrite most of two working applications and re-implement the
security model by hand — exactly the "unnecessary rewrite / security regression"
risk the brief forbids. Option B keeps every client contract and every
database rule, while all data and services run on hardware the company owns.
No external service is required for the core workflows (verified offline, see
the execution report).

## Components (all Docker containers on one server)

```
 LAN devices (phones, PCs)
        │ HTTPS 443  (Studio admin: 8443, password protected)
        ▼
 ┌──────────────┐   static files: web dashboard (deploy/web-dist)
 │ Caddy (TLS)  │── /auth /rest /storage /realtime /functions ──┐
 └──────────────┘                                                ▼
                                                    ┌────────────────────────┐
                                                    │ API gateway (Envoy)    │ 127.0.0.1:8000
                                                    └───┬───┬───┬───┬───┬────┘
             GoTrue (auth) ◄─────────────────────────────┘   │   │   │   │
             PostgREST (REST + RPC) ◄────────────────────────┘   │   │   │
             Realtime (WebSocket, logical replication) ◄─────────┘   │   │
             Storage API (files on disk: volumes/storage) ◄──────────┘   │
             Edge runtime (admin-users function, offline) ◄──────────────┘
                        │
                        ▼
             PostgreSQL 17 (volumes/db/data)  ◄── Supavisor pooler 127.0.0.1:5432
             Studio + postgres-meta (admin UI, behind Caddy basic auth)
```

| Service | Image (pinned) | Responsibility |
|---|---|---|
| `caddy` | `caddy:2` | TLS termination (internal CA or company cert), serves the web app, routes API paths, protects Studio |
| `api-gw` | `envoyproxy/envoy:v1.39.6` | Key-based routing to the Supabase services |
| `auth` | `supabase/gotrue:v2.199.0` | Login, JWT, refresh tokens, password hashing, bans (deactivation) |
| `rest` | `postgrest/postgrest:v14.18` | Tables, views and RPCs under RLS |
| `realtime` | `supabase/realtime:v2.177.1` | Live updates for plant floor / work orders / downtime |
| `storage` + `imgproxy` | `supabase/storage-api:v1.98.7` | Voice notes and photos (private bucket, signed URLs) |
| `functions` | `supabase/edge-runtime:v1.79.2` | `admin-users` (user & role administration) |
| `db` | `supabase/postgres:17.6.1.136` | All business data, auth users, storage metadata |
| `supavisor` | `supabase/supavisor:2.10.2` | Connection pooling (localhost only) |
| `studio`, `meta` | Supabase Studio | Database admin UI (LAN, password) |

Upstream source of the stack: `supabase/supabase` `docker/` at commit recorded
in `deploy/UPSTREAM_SOURCE_SHA`. Factory changes live in
`deploy/docker-compose.factory.yml`, `deploy/volumes/proxy/caddy/Caddyfile.factory`,
`deploy/factory/*` and one patch (vendored `jose`) in
`deploy/volumes/functions/main/index.ts`.

## Network

* Only Caddy publishes ports to the LAN (80→443 redirect, 443, 8443).
* API gateway and Postgres pooler bind to `127.0.0.1` — the database is never
  reachable from the network. Backups/admin scripts use `docker exec`.
* One origin (`https://<PROXY_DOMAIN>`) for web, API and files: no CORS, one
  URL for the mobile app.
* Internal DNS: create an A record `cmms.<your-domain>` → server IP (or a
  hosts entry on each device). The name must match `PROXY_DOMAIN`.
* Remote access from outside the factory: through the company VPN only.
  Do not port-forward 443/8443 from the internet.

## Security model (unchanged business rules + additions)

* Every table has RLS; writes go through SECURITY DEFINER RPCs that check the
  caller's role (`private.current_app_role()`).
* **New:** `user_profiles.is_active`. Inactive users get no role, so every
  policy and RPC denies them immediately, even with a still-valid JWT; GoTrue
  also bans them so they cannot sign in or refresh.
* **New:** admin-only user management through the `admin-users` function
  (service-role key stays inside the server); `factory_roles` writable only by
  ADMIN; append-only `admin_audit_log`; self-lockout / last-admin protection.
* Sign-up is disabled; only admins create accounts.
* Storage bucket `work-order-attachments` is private (10 MB, audio/image MIME
  allow-list); access via signed URLs.

## Offline operation

Nothing in the core path calls the internet:
* Edge runtime router: `jose` vendored (it used to download from jsr.io at boot).
* Web fonts bundled (no Google Fonts).
* Mobile connectivity check probes the factory server, not `example.com`.
* Caddy uses its internal CA (`local_certs`), no ACME.

Legitimately external (documented limitations): Firebase Cloud Messaging push
notifications (Google) and the mobile app's Google Fonts download — see
`SUPABASE_DEPENDENCY_REPORT.md`.
