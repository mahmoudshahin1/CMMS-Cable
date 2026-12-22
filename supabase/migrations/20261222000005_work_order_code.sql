-- A code people can read and say: machine code + how many orders that machine has had, e.g. DT01-012.
-- The database gives the number, so web and phone always show the same one.
ALTER TABLE public.work_orders ADD COLUMN IF NOT EXISTS code text;

-- Counted per machine code, not machine id: if a code moves to another machine, its numbers go on instead of repeating.
CREATE TABLE IF NOT EXISTS private.work_order_counters (
  machine_code text PRIMARY KEY,
  last_number integer NOT NULL
);
ALTER TABLE private.work_order_counters ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.work_order_counters FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.work_order_code(p_machine_code text, p_number integer)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = ''
AS $$ SELECT p_machine_code || '-' || lpad(p_number::text, greatest(3, length(p_number::text)), '0') $$;

-- Existing orders are numbered oldest first. Triggers are off meanwhile so that no date, version or machine status moves.
ALTER TABLE public.work_orders DISABLE TRIGGER USER;
WITH numbered AS (
  SELECT o.id, m.code AS machine_code, row_number() OVER (PARTITION BY o.machine_id ORDER BY o.created_at, o.id)::integer AS n
  FROM public.work_orders o JOIN public.machines m ON m.id = o.machine_id
)
UPDATE public.work_orders o SET code = private.work_order_code(numbered.machine_code, numbered.n)
FROM numbered WHERE numbered.id = o.id AND o.code IS NULL;
ALTER TABLE public.work_orders ENABLE TRIGGER USER;

INSERT INTO private.work_order_counters (machine_code, last_number)
SELECT m.code, count(*) FROM public.work_orders o JOIN public.machines m ON m.id = o.machine_id GROUP BY m.code
ON CONFLICT (machine_code) DO NOTHING;

ALTER TABLE public.work_orders ALTER COLUMN code SET NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS work_orders_code_key ON public.work_orders (code);

CREATE OR REPLACE FUNCTION private.set_work_order_code()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_machine_code text;
  v_number integer;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    NEW.code := OLD.code; -- given once, never edited
    RETURN NEW;
  END IF;
  SELECT code INTO v_machine_code FROM public.machines WHERE id = NEW.machine_id;
  IF v_machine_code IS NULL THEN
    RAISE EXCEPTION 'NOT_FOUND: Machine % does not exist', NEW.machine_id USING errcode = 'P0002';
  END IF;
  -- The row lock taken here makes two reports sent at the same moment wait for each other.
  INSERT INTO private.work_order_counters AS c (machine_code, last_number) VALUES (v_machine_code, 1)
  ON CONFLICT (machine_code) DO UPDATE SET last_number = c.last_number + 1
  RETURNING last_number INTO v_number;
  NEW.code := private.work_order_code(v_machine_code, v_number);
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.set_work_order_code() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_work_order_code ON public.work_orders;
CREATE TRIGGER trg_work_order_code BEFORE INSERT OR UPDATE ON public.work_orders
FOR EACH ROW EXECUTE FUNCTION private.set_work_order_code();

-- The engineer's report shows the same code.
DROP FUNCTION public.rpc_stop_events(timestamptz, timestamptz);
CREATE OR REPLACE FUNCTION public.rpc_stop_events(p_from timestamptz, p_to timestamptz)
RETURNS TABLE (
  event_id uuid, work_order_id uuid, work_order_code text,
  machine_id text, code text, name text, department text,
  kind text, title text, cause text, action_taken text, technician text, status text,
  started_at timestamptz, ended_at timestamptz, hours numeric
)
LANGUAGE sql STABLE SET search_path = ''
AS $$
  WITH events AS (
    SELECT o.id AS event_id, o.id AS work_order_id, o.code AS work_order_code, o.machine_id,
           CASE WHEN o.breakdown_type IN ('mechanical', 'electrical', 'mechanical_electrical')
                THEN o.breakdown_type ELSE 'unspecified' END AS kind,
           o.title, o.root_cause AS cause, o.actions_taken AS action_taken, o.assigned_to_technician_id AS person, o.status,
           o.created_at AS started_at,
           CASE WHEN o.status IN ('completed', 'verified', 'verifiedClosed')
                THEN greatest(o.created_at, coalesce(o.completed_at, o.closed_at, o.updated_at)) END AS ended_at
    FROM public.work_orders o
    WHERE o.type = 'breakdown'
    UNION ALL
    SELECT s.id, NULL, NULL, s.machine_id, 'internal', s.reason, s.category, NULL, NULL, 'closed', s.started_at, s.ended_at
    FROM public.machine_internal_stops s
    UNION ALL
    -- Old downtime log entries that never became a work order.
    SELECT l.id, NULL, NULL, l.machine_id,
           CASE l.category WHEN 'mechanicalBreakdown' THEN 'mechanical' WHEN 'electricalBreakdown' THEN 'electrical'
                ELSE CASE WHEN l.is_maintenance_requested OR l.category = 'utilityFailure' THEN 'unspecified' ELSE 'internal' END END,
           l.reason, NULL, NULL, NULL, CASE WHEN l.ended_at IS NULL THEN 'open' ELSE 'closed' END, l.started_at, l.ended_at
    FROM public.downtime_logs l
    WHERE l.work_order_id IS NULL
  )
  SELECT e.event_id, e.work_order_id, e.work_order_code, m.id, m.code, m.name, m.department,
         e.kind, coalesce(e.title, ''), coalesce(e.cause, ''), coalesce(e.action_taken, ''), coalesce(p.full_name, ''), e.status,
         e.started_at, e.ended_at,
         round(extract(epoch FROM least(coalesce(e.ended_at, now()), p_to, now()) - greatest(e.started_at, p_from))::numeric / 3600, 2)
  FROM events e
  JOIN public.machines m ON m.id = e.machine_id
  LEFT JOIN public.user_profiles p ON p.id = e.person
  WHERE e.started_at < p_to AND e.started_at <= now() AND coalesce(e.ended_at, now()) >= p_from
  ORDER BY e.started_at DESC
  LIMIT 1000;
$$;
REVOKE ALL ON FUNCTION public.rpc_stop_events(timestamptz, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_stop_events(timestamptz, timestamptz) TO authenticated;

NOTIFY pgrst, 'reload schema';
