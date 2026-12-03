# Database Migration Report

## Status

| Item | Status |
|---|---|
| Target self-hosted PostgreSQL (Supabase stack) | **Built and verified locally** |
| Migration tooling (export → import → verify → storage copy) | **Built and verified end-to-end** with the local stack acting as the source |
| Export of the real Supabase Cloud project `ptlzpwfrrxfqfprkvbuf` | **NOT run** — no database credentials were available to this session. Nothing was read from or written to production. |
| Storage file copy from the cloud | Script ready (`factory/migrate-storage.sh`); not run (needs the cloud service-role key) |

## Source inventory (cloud) — what we know

From `supabase/PRODUCTION_BASELINE.md` (inspected 2026-09-28) and the
dashboard smoke tests: 54 machines, 7 departments, 8 role rows, work orders,
work-order events, downtime logs, seven reporting views; 13 ledger entries
whose IDs do **not** match the repository migrations (schema drift). The real
counts are produced by `export-cloud.sh` (`inventory.tsv`) at cut-over time.

Because of the drift, the migration **does not rebuild the schema from the
repository migrations**. It copies the production schema as it actually is
(`pg_dump --schema-only` of `public` and `private`), the data (including
`auth.users` password hashes and `storage.buckets`), the storage policies and
the realtime publication, then applies only the repository migrations that are
newer than production.

## What is copied

| Object class | How |
|---|---|
| Schemas `public`, `private`: tables, PK/FK, unique/check constraints, defaults, sequences, indexes, views, functions/RPCs (SECURITY DEFINER), triggers, RLS policies, grants | `schema.sql` (pg_dump schema-only) |
| Business data (all tables in `public`, `private`) | `data.sql` (pg_dump data-only, triggers disabled during load) |
| Users: `auth.users`, `auth.identities` | `data.sql` — bcrypt hashes kept, **users keep their passwords** |
| Sessions / refresh tokens | **Not copied** on purpose (new JWT secret) — everyone signs in once after cut-over |
| Storage buckets config | `data.sql` (`storage.buckets`) |
| Storage policies (`storage.objects`) | `storage_policies.sql` generated from `pg_policies` |
| Storage files | `migrate-storage.sh`: download from cloud Storage API (read-only) → upload to local at the **same path**, size-verified, re-runnable |
| Realtime publication membership | `realtime_publication.sql` |
| Extensions | Provided by the `supabase/postgres` image (pgcrypto, uuid-ossp, …) |
| Sequences | Reset to `max(id)+1` after load |

## Verification performed by `import-cloud.sh`

* SHA-256 of every export file checked before import.
* Exact `count(*)` for every table in `public`, `private`, `auth.users`,
  `auth.identities`, `storage.buckets` compared with the source inventory;
  any mismatch aborts with a report (`import_verification.tsv`).
* Import runs as a temporary superuser **without default privileges**, so
  table grants equal the source (restoring as `postgres` would add
  anon/authenticated privileges — verified and prevented).

## Drill results (local source → fresh local target, 2026-12-03)

| Check | Result |
|---|---|
| Export (read-only session enforced: `default_transaction_read_only=on`) | 20 tables inventoried, 26 policies, 3 storage objects |
| Import into an empty stack | 19/19 tables row counts identical |
| Privileges (`anon` on `user_profiles`, `authenticated UPDATE(role)`) | identical to source |
| Storage policies / realtime tables | 4 / 6 present |
| Login with pre-migration password | works |
| End-to-end RBAC + storage + RPC suite | 34/34 |

## Cut-over procedure (production)

Prerequisites: server installed (deployment guide §1), **fresh** database
(do not run `apply-migrations.sh --seed`), maintenance window announced.

```bash
# 1. Read-only export (connection string from Supabase Dashboard -> Database)
export SOURCE_DB_URL='postgresql://postgres.<ref>:<db-password>@<pooler-host>:5432/postgres'
bash factory/export-cloud.sh /var/backups/cmms/cloud-export-final
unset SOURCE_DB_URL

# 2. Import + newer repo migrations + verification
#    20261108153924 = newest repo migration believed present in production;
#    confirm with the owner (see PRODUCTION_BASELINE.md) before running.
bash factory/import-cloud.sh /var/backups/cmms/cloud-export-final 20261108153924

# 3. Files
export SOURCE_URL='https://ptlzpwfrrxfqfprkvbuf.supabase.co' SOURCE_SERVICE_ROLE_KEY='<cloud service_role key>'
bash factory/migrate-storage.sh /var/backups/cmms/cloud-export-final
unset SOURCE_URL SOURCE_SERVICE_ROLE_KEY

# 4. Checks
bash factory/verify.sh
CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... python3 factory/tests/e2e_admin_rbac.py
```

If step 2 fails while applying a newer migration (production drift), the
target is simply rebuilt: `docker compose down`, move `volumes/db/data`
aside, `docker compose up -d`, fix, re-run. The cloud project is never
modified and stays the rollback path until the owner approves decommissioning.

Rehearse steps 1–4 on a test server before the real cut-over, and freeze
writes to the cloud apps during the final export (or accept that changes made
after the export are not copied).
