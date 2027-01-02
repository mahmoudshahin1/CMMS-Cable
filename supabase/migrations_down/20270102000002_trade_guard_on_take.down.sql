-- As 20261231000001 wrote it.
DROP TRIGGER IF EXISTS trg_trade_guard ON public.work_orders;
CREATE TRIGGER trg_trade_guard BEFORE UPDATE OF status ON public.work_orders
  FOR EACH ROW WHEN (NEW.status = 'inProgress' AND OLD.status IN ('open', 'assigned'))
  EXECUTE FUNCTION private.trade_guard();
