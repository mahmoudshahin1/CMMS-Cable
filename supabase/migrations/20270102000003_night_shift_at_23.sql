-- The night shift starts at 23:00, not 23:30: 07:30 to 15:30, 15:30 to 23:00, 23:00 to 07:30.
-- The built-in times now stand in one place; they count only if the setting is missing.
CREATE OR REPLACE FUNCTION private.shift_times() RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$ SELECT coalesce(private.setting('shifts')::jsonb, '{"shift1":"07:30","shift2":"15:30","shift3":"23:00"}'::jsonb) $$;
REVOKE ALL ON FUNCTION private.shift_times() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.cairo_shift_at(p_ts timestamp with time zone DEFAULT now())
 RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  -- The last shift that has started today; before the first one, last night's.
  SELECT s.name
  FROM (SELECT private.shift_times() AS v) c,
       LATERAL (VALUES ('shift1'), ('shift2'), ('shift3')) AS s(name),
       LATERAL (SELECT (c.v ->> s.name)::time AS starts, (coalesce(p_ts, now()) AT TIME ZONE 'Africa/Cairo')::time AS clock) t
  ORDER BY (t.starts <= t.clock) DESC, t.starts DESC
  LIMIT 1
$$;

CREATE OR REPLACE FUNCTION private.shift_span(p_day date, p_shift text) RETURNS tstzrange
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  WITH c AS (SELECT private.shift_times() AS v),
       t AS (SELECT (v ->> p_shift)::time AS starts,
                    (v ->> CASE p_shift WHEN 'shift1' THEN 'shift2' WHEN 'shift2' THEN 'shift3' ELSE 'shift1' END)::time AS ends FROM c)
  SELECT tstzrange((p_day + starts) AT TIME ZONE 'Africa/Cairo',
                   (p_day + ends + CASE WHEN ends <= starts THEN interval '1 day' ELSE interval '0' END) AT TIME ZONE 'Africa/Cairo') FROM t
$$;

CREATE OR REPLACE FUNCTION private.next_shift_change(p_from timestamptz)
RETURNS timestamptz LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT min(((p_from AT TIME ZONE 'Africa/Cairo')::date + d.ahead + (c.v ->> s.name)::time) AT TIME ZONE 'Africa/Cairo')
  FROM (SELECT private.shift_times() AS v) c,
       (VALUES ('shift1'), ('shift2'), ('shift3')) AS s(name),
       (VALUES (0), (1), (2)) AS d(ahead)
  WHERE ((p_from AT TIME ZONE 'Africa/Cairo')::date + d.ahead + (c.v ->> s.name)::time) AT TIME ZONE 'Africa/Cairo' > p_from
$$;

-- Only the old built-in times; whatever the admin set since stays.
UPDATE public.app_settings SET value = '{"shift1":"07:30","shift2":"15:30","shift3":"23:00"}'
WHERE key = 'shifts' AND value::jsonb = '{"shift1":"07:30","shift2":"15:30","shift3":"23:30"}'::jsonb;
