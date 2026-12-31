-- Used by start-fresh.ps1 -Undo: puts every table start-fresh.sql changed back as it was just
-- before it. Anything entered since then is lost. One transaction: all of it or nothing.
-- The mail and WhatsApp settings are left as they are: the wipe does not touch them.
SET client_min_messages = warning;
BEGIN;
DO $there$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'start_fresh_undo') THEN
    RAISE EXCEPTION 'There is nothing to take back. Nothing was changed.';
  END IF;
END $there$;
SET LOCAL session_replication_role = replica;
DO $undo$
DECLARE t record; cols text; now_sum text; then_sum text;
BEGIN
  FOR t IN SELECT c.relname AS copy, split_part(c.relname, '.', 1) AS s, split_part(c.relname, '.', 2) AS r
           FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'start_fresh_undo' AND c.relkind = 'r' AND c.relname LIKE '%.%'
             AND c.relname NOT IN ('private.mail_server', 'private.whatsapp')
  LOOP
    EXECUTE format('SELECT md5(coalesce(string_agg(x::text, chr(10) ORDER BY x::text), '''')) FROM %I.%I x', t.s, t.r) INTO now_sum;
    EXECUTE format('SELECT md5(coalesce(string_agg(x::text, chr(10) ORDER BY x::text), '''')) FROM start_fresh_undo.%I x', t.copy) INTO then_sum;
    CONTINUE WHEN now_sum = then_sum;
    SELECT string_agg(format('%I', attname), ', ' ORDER BY attnum) INTO cols FROM pg_attribute
    WHERE attrelid = format('%I.%I', t.s, t.r)::regclass AND attnum > 0 AND NOT attisdropped AND attgenerated = ''
      -- A column added by a later update keeps its default.
      AND attname IN (SELECT b.attname FROM pg_attribute b WHERE b.attrelid = format('start_fresh_undo.%I', t.copy)::regclass AND b.attnum > 0);
    EXECUTE format('DELETE FROM %I.%I', t.s, t.r);
    EXECUTE format('INSERT INTO %I.%I (%s) OVERRIDING SYSTEM VALUE SELECT %s FROM start_fresh_undo.%I', t.s, t.r, cols, cols, t.copy);
  END LOOP;
END $undo$;
DROP SCHEMA start_fresh_undo CASCADE;
COMMIT;
