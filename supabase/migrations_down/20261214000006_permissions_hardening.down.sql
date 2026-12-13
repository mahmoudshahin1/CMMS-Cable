-- Down migration for 20261214000006_permissions_hardening.sql
-- Re-apply 20261214000005 / 20261208000002 definitions if rolling back.
NOTIFY pgrst, 'reload schema';
