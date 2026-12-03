# Docker Deployment Guide — factory server

> **ملخص بالعربي:** السيرفر بيشغّل كل حاجة (قاعدة البيانات، تسجيل الدخول، الملفات،
> التحديث اللحظي، لوحة الويب) جوه Docker على شبكة المصنع. الموبايل والويب بيتصلوا
> بعنوان واحد `https://cmms.<domain>`. الخطوات تحت بالترتيب؛ كل أمر بيتنفذ على السيرفر.

## 0. Server requirements

* Linux x86_64 (Ubuntu 22.04/24.04 LTS or RHEL 9), 4 vCPU, **8 GB RAM** (16 GB
  recommended), 100 GB SSD + a NAS/second server for backups.
* Docker Engine 24+ with the compose plugin, `openssl`, `python3`, `curl`.
* A fixed LAN IP and a DNS name, e.g. `cmms.energya.local` → server IP
  (DNS A record, or hosts-file entries on PCs).
* Internet is needed only to pull images / build the web app once. For an
  air-gapped server: on a connected PC run
  `docker compose pull && docker save $(docker compose config --images) -o cmms-images.tar`,
  copy the tar, then `docker load -i cmms-images.tar` on the server.

## 1. Install

```bash
sudo mkdir -p /opt/cmms && sudo chown "$USER" /opt/cmms
git clone https://github.com/mahmoudshahin1/CMMS-Cable.git /opt/cmms
cd /opt/cmms/deploy
bash factory/setup-env.sh cmms.energya.local     # creates .env (mode 600) with fresh secrets
docker compose pull
mkdir -p web-dist && docker compose up -d
docker compose ps                                  # wait until every service is "healthy"
```

`.env` holds every secret (DB password, JWT secret, service key, Studio
password). It is git-ignored; back it up (backup.sh does) and never commit it.

## 2. Database

**A — fresh installation (no cloud data):**
```bash
bash factory/apply-migrations.sh --seed
```

**B — move the existing cloud data (recommended):** see
`DATABASE_MIGRATION_REPORT.md` → "Cut-over procedure".

## 3. First administrator

```bash
bash factory/create-admin.sh admin@energya.com "System Admin"   # asks for the password
```
Afterwards admins manage all accounts in the web dashboard → **Users & roles**.

## 4. Web dashboard

```bash
bash factory/build-web.sh            # builds inside Docker (needs npm registry once)
# behind a TLS-inspecting firewall:
EXTRA_CA_CERT=/path/company-root-ca.pem bash factory/build-web.sh
# or build on a PC with Node and copy deploy/web-dist/ to the server:
bash factory/build-web.sh --host
```
Open `https://cmms.energya.local`.

## 5. HTTPS certificate

* `TLS_MODE=internal` (default): Caddy creates a private CA. Export it and
  install it on every PC / phone ("Install certificate → CA certificate"):
  ```bash
  bash factory/export-ca.sh > factory-root-ca.crt
  ```
  Windows: double-click → Install → Local Machine → *Trusted Root Certification Authorities*.
  Android: Settings → Security → Encryption & credentials → Install a certificate → CA certificate.
  (MDM can push it to all devices.)
* `TLS_MODE=company`: put `fullchain.pem` and `privkey.pem` from the company CA
  into `deploy/volumes/proxy/certs/` and set `TLS_MODE=company` in `.env`,
  then `docker compose up -d caddy`.

## 6. Mobile app (factory build)

On the build PC (Flutter SDK):
```powershell
bash deploy/factory/export-ca.sh > mobile/assets/certs/factory_ca.pem   # internal CA only
cd mobile
flutter build apk --release `
  --dart-define=SUPABASE_URL=https://cmms.energya.local `
  --dart-define=SUPABASE_ANON_KEY=<ANON_KEY from deploy/.env>
```
The ANON key is public by design (RLS protects data). The service-role key must
never be put in an app.

## 7. Operations

| Task | Command |
|---|---|
| Status / health + security checks | `bash factory/verify.sh` |
| Logs of one service | `docker compose logs -f auth` |
| Restart everything | `docker compose restart` |
| Stop / start | `docker compose down` / `docker compose up -d` (data is kept) |
| Apply new migrations after `git pull` | `bash factory/apply-migrations.sh` |
| Backup now | `bash factory/backup.sh` |
| Database admin UI | `https://cmms.energya.local:8443` (user/password in `.env`) |

Cron (root):
```
15 2 * * *   /opt/cmms/deploy/factory/backup.sh  >> /var/log/cmms-backup.log 2>&1
*/10 * * * * /opt/cmms/deploy/factory/verify.sh --quiet >> /var/log/cmms-verify.log 2>&1
```
Docker restarts containers automatically (`restart: unless-stopped`) after a
crash or server reboot — enable Docker at boot: `sudo systemctl enable docker`.

## 8. Upgrading the stack

Image versions are pinned in `deploy/docker-compose.yml`. To upgrade: take a
backup, update the file from a newer upstream release (keep the factory
overlay files), `docker compose pull && docker compose up -d`, run
`factory/verify.sh` and the e2e test (`factory/tests/e2e_admin_rbac.py`).

## 9. Never do this

* Do not run `docker compose down -v` (deletes volumes).
* Do not expose 443/8443/5432 to the internet; use the VPN.
* Do not delete `.env` or change its secrets on a running system.
