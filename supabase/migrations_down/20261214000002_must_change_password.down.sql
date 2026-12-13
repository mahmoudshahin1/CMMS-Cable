-- Down migration for 20261214000002_must_change_password.sql

ALTER TABLE public.user_profiles
  DROP COLUMN IF EXISTS must_change_password;

NOTIFY pgrst, 'reload schema';
