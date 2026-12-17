-- Down for 20261212000001: back to the (broken) 10-arg wrapper of 20261203000001.
DROP FUNCTION IF EXISTS public.admin_apply_profile(
  UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT, TEXT[]
);
