-- ==============================================================================
-- 20261214000002_must_change_password.sql
-- Adds must_change_password flag to user_profiles for forced first-login
-- password change on launch-seeded accounts.
-- ==============================================================================

ALTER TABLE public.user_profiles
  ADD COLUMN IF NOT EXISTS must_change_password BOOLEAN NOT NULL DEFAULT FALSE;

NOTIFY pgrst, 'reload schema';
