# Backup & Disaster Recovery

## What is backed up (`factory/backup.sh`)

Each run writes `$BACKUP_DIR/<YYYYmmdd-HHMMSS>/`:

| File | Content |
|---|---|
| `db.dump` | `pg_dump -Fc` of the whole database: business data, `auth` users (password hashes), storage metadata, functions, policies |
| `roles.sql` | Role definitions (no passwords) needed for restore |
| `storage.tar.gz` | All uploaded files (voice notes, photos) |
| `functions.tar.gz` | Edge Functions source |
| `env.backup` | **All secrets** (`deploy/.env`) — protect this backup like a password vault |
| `db.toc`, `SHA256SUMS` | Table of contents check + checksums |

The script fails (non-zero exit) if the dump is unreadable or misses core
tables. Retention: `BACKUP_RETENTION_DAYS` (default 14) locally.

**Off-server copy is mandatory.** A backup on the same disk does not survive a
disk or server failure. Mount a NAS share (or another server) and set
`BACKUP_REMOTE_DIR=/mnt/nas/cmms-backups` in `.env`; every backup is copied
there. `factory/verify.sh` fails while this is not configured.

Schedule (root crontab):
```
15 2 * * * /opt/cmms/deploy/factory/backup.sh >> /var/log/cmms-backup.log 2>&1
```

## Restore (`factory/restore.sh <backup-dir>`)

1. Verifies checksums, asks you to type `RESTORE`.
2. Takes a safety backup of the current state.
3. Stops the stack and **moves** the current `volumes/db/data` and
   `volumes/storage` aside (`*.pre_restore_<stamp>` — nothing is deleted).
4. Starts a fresh database, creates the roles services normally create on
   first start, and restores the dump **as a temporary role without default
   privileges** (restoring as `postgres`/`supabase_admin` would silently widen
   table privileges — found and fixed during the drill).
5. Restores files, starts all services, prints row counts.

After verification, delete the `*.pre_restore_*` directories.

### New server (disaster)

1. Install Docker, clone the repository (deployment guide §1, **skip setup-env**).
2. Copy `env.backup` from the backup to `deploy/.env` (same secrets → same keys
   in the apps, same JWT secret).
3. `docker compose up -d db && bash factory/restore.sh <backup-dir>`.
4. Point DNS `cmms.<domain>` to the new server, run `factory/verify.sh`.

## Restore drill results (2026-12-03, local test server)

| Check | Result |
|---|---|
| Restore into an empty database | `pg_restore` exit 0 (after creating lazily-created roles) |
| Row counts work_orders / machines / user_profiles / auth.users / storage.objects / process logs / audit log / migration ledger | identical (3/54/6/6/2/4/27/17) |
| Table privileges after restore (anon on user_profiles, authenticated UPDATE(role), INSERT on process logs) | identical to source (all `false`) |
| Object owners (`work_orders`→postgres, `auth.users`→supabase_auth_admin) | preserved |
| Services after restore | all 12 healthy |
| Admin login with old password, RBAC, storage, RPCs (e2e) | 34/34 checks passed |
| File uploaded before backup downloadable after restore | yes (HTTP 200, same size) |
| Damaged backup | refused (checksum mismatch) |

Run a drill at least quarterly on a spare machine: restore the latest NAS
backup and run `factory/verify.sh` + `factory/tests/e2e_admin_rbac.py`.

## Recovery objectives (with daily backups)

* RPO ≤ 24 h (data entered since the last backup is lost). For less, run
  `backup.sh` more often (it is online and fast) — e.g. every 4 hours.
* RTO ≈ 30–60 min on prepared hardware.
