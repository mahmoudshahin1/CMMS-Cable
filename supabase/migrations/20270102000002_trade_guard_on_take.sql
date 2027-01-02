-- Phone apps before 1.5.2 start a repair in two calls: take the order, then start it. A supervisor
-- of the other trade was refused the second only, so the order stayed in the wrong name and the
-- right supervisor could not start it. Taking it for oneself, from nobody or from a colleague,
-- is now held to the same rule.
DROP TRIGGER IF EXISTS trg_trade_guard ON public.work_orders;
CREATE TRIGGER trg_trade_guard BEFORE UPDATE OF status ON public.work_orders
  FOR EACH ROW WHEN ((NEW.status = 'inProgress' AND OLD.status IN ('open', 'assigned'))
    OR (NEW.status = 'assigned' AND OLD.status IN ('open', 'assigned') AND NEW.assigned_to_technician_id = NEW.assigned_by_supervisor_id
        AND NEW.assigned_to_technician_id IS DISTINCT FROM OLD.assigned_to_technician_id))
  EXECUTE FUNCTION private.trade_guard();
