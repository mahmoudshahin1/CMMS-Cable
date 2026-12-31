# Energya Cables CMMS — Production Deployment & Operations Runbook

> **Scope notice**: This document describes the repository configuration, repeatable scripts, and remaining on-site infrastructure steps for deploying CMMS-Cable onto the plant server. Infrastructure steps (DNS, TLS certificates, VPN, firewall rules, and on-site server execution) must be completed by the plant infrastructure team.

---

## 1. Architecture & Network Requirements

| Component | Default Port / Bind | Exposure |
|---|---|---|
| Caddy HTTPS Reverse Proxy (`deploy/docker-compose.caddy.yml`) | `80`, `443` (or LAN `8443`) | Plant LAN / VPN only |
| Kong API Gateway (`supabase-kong`) | `127.0.0.1:8000` (proxied by Caddy) | Internal / behind Caddy |
| Web Frontend (`web/dist` served by Caddy/Nginx) | Proxied via Caddy `/` | Plant LAN / VPN |
| PostgreSQL (`supabase-db`) | Docker internal network only | **NEVER publicly exposed** (`5432` not published to `0.0.0.0`) |
| Edge Functions (`supabase-edge-functions`) | Docker internal network (`admin-users`, etc.) | Behind Kong |
| Log Aggregation (`deploy/docker-compose.logs.yml`) | Internal | Admin / ops host only |

### Firewall & VPN Rules
- **PostgreSQL (`5432`)**: Never bind `0.0.0.0:5432` in production. Keep `db` reachable only on the Docker bridge network.
- **External access (if needed outside plant Wi-Fi)**: Terminate access over the company WireGuard/OpenVPN or Cloudflare Tunnel/reverse proxy rather than opening `5432` or raw HTTP `8000` to the internet.
- **Internal LAN CA trust**: If using internal self-signed TLS on LAN, export the Caddy root CA via `deploy/factory/export-ca.sh` and install it on Android devices / workstations, or configure `mobile/lib/core/config/factory_trust.dart`.

---

## 2. Environment Templates & Secrets

1. Copy `deploy/.env.example` to `deploy/.env` on the production host (or run `deploy/factory/setup-env.sh`).
2. Rotate all generated secrets before first start:
   - `POSTGRES_PASSWORD`
   - `JWT_SECRET`
   - `ANON_KEY` and `SERVICE_ROLE_KEY` (signed with the new `JWT_SECRET`)
   - `DASHBOARD_PASSWORD`
3. Web build env (`web/.env.production` or build-time env via `deploy/factory/build-web.sh`):
   - `VITE_SUPABASE_URL=https://<plant-cmms-host>`
   - `VITE_SUPABASE_ANON_KEY=<ANON_KEY>`
4. **Never commit `.env`, `deploy/factory/out/initial-passwords.csv`, or TLS private keys to git.**

---

## 3. Configurable Mobile Endpoint (`--dart-define`)

`mobile/lib/core/config/supabase_config.dart` reads the backend URL and anon key at build time:

```bash
# Plant LAN HTTPS host
flutter build apk --release \
  --dart-define=SUPABASE_URL=https://cmms.factory.local \
  --dart-define=SUPABASE_ANON_KEY=<ANON_KEY>

# Or external VPN/public host
flutter build apk --release \
  --dart-define=SUPABASE_URL=https://cmms.company.com \
  --dart-define=SUPABASE_ANON_KEY=<ANON_KEY>
```

Host `build/app/outputs/flutter-apk/app-release.apk` as `web/public/downloads/cmms-mobile.apk` (which `vite build` copies to `web/dist/downloads/cmms-mobile.apk`). Do not split per processor: a split file carries another build number, and phones would refuse the next normal release. For every new release raise the number after `+` in `mobile/pubspec.yaml` and `kAppBuild` in `mobile/lib/features/update/app_release.dart`, and set `$Release` in `deploy/windows/update.ps1` to the same version; that is how phones learn of it.

---

## 4. First-Time Production Deployment Sequence

Run from `deploy/` on the target server:

1. **Start core stack + Caddy + Logs**:
   ```bash
   docker compose -f docker-compose.yml -f docker-compose.factory.yml -f docker-compose.caddy.yml -f docker-compose.logs.yml up -d
   ```
2. **Apply database migrations**:
   ```bash
   bash factory/apply-migrations.sh
   ```
3. **Verify clean state / reset non-master data (only if migrating from staging/test copy)**:
   ```bash
   bash factory/reset-for-launch.sh
   ```
   *(Prints target host/DB/ref and requires exact typed confirmation; refuses cloud targets.)*
4. **Seed launch users** (4 Admins, 2 Maintenance Engineers Anwar & Ramy, per-dept Production Supervisors & Operators, 3 Mechanical + 3 Electrical Maintenance Supervisors):
   ```bash
   bash factory/seed-launch-users.sh
   ```
   - Generates strong random initial passwords written **only** to `deploy/factory/out/initial-passwords.csv` (`must_change_password = true` enforced in DB/RLS until first password change).
   - Hand out credentials securely and delete `initial-passwords.csv` once distributed.
5. **Build & publish Web frontend**:
   ```bash
   bash factory/build-web.sh
   ```
6. **Run post-deploy smoke verification**:
   ```bash
   bash factory/verify.sh
   ```

---

## 5. Health Checks & Logging

- **Container health**: `docker compose ps` — ensure `supabase-db`, `supabase-auth`, `supabase-rest`, `supabase-kong`, `supabase-edge-functions` report `(healthy)`.
- **HTTP health check**: `curl -fsS https://<plant-cmms-host>/rest/v1/ -H "apikey: <ANON_KEY>"` should return `200`.
- **Logs**: `docker compose logs -f --tail=200 kong auth rest db edge-functions` (plus centralized logs when `docker-compose.logs.yml` is enabled).

---

## 6. Backup, Restore & Recovery Runbook

### Automated Backups
Schedule `deploy/factory/backup.sh` via host `cron` (e.g., daily at `02:00` Africa/Cairo):
```cron
0 2 * * * cd /opt/cmms/deploy && bash factory/backup.sh >> /var/log/cmms-backup.log 2>&1
```
Offsite/NAS copy of the backup archive is strongly recommended.

### Restore Procedure
1. Stop write traffic (bring down `kong` / `caddy`):
   ```bash
   docker compose stop caddy kong
   ```
2. Restore DB dump using `deploy/factory/restore.sh <backup-file>`.
3. Restart services:
   ```bash
   docker compose up -d
   ```
4. Verify via `bash factory/verify.sh`.

### Migration Rollback
Down migrations are stored in `supabase/migrations_down/<migration>.down.sql`. Test every rollback on a staging copy (`pg_dump` -> restore -> apply down SQL) before running on production.

---

## 7. Remaining Owner / Infrastructure Checklist (Not Executed by CI/Agent)
- [ ] Provision production Linux host (Docker Engine + Compose v2, >= 4 vCPU, 8 GB RAM, SSD).
- [ ] Configure plant DNS (`cmms.factory.local` or public domain) and TLS certificates in Caddy.
- [ ] Configure company VPN (if remote access outside plant Wi-Fi is required) and verify port `5432` is blocked externally.
- [ ] Generate production `.env` secrets and run `apply-migrations.sh` + `seed-launch-users.sh`.
- [ ] Distribute `initial-passwords.csv` securely and verify forced password change on first login.
- [ ] Build release APK with production `--dart-define=SUPABASE_URL=...` and `--dart-define=SUPABASE_ANON_KEY=...` and test on real 4G + plant Wi-Fi roaming.
