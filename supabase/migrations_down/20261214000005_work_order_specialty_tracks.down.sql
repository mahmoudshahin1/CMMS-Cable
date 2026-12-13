-- Down migration for 20261214000005_work_order_specialty_tracks.sql

DROP TRIGGER IF EXISTS trg_sync_tracks_on_wo_status ON public.work_orders;
DROP FUNCTION IF EXISTS private.sync_tracks_on_wo_status();
DROP FUNCTION IF EXISTS public.rpc_assign_specialty_track(UUID, UUID, TEXT, UUID);
DROP FUNCTION IF EXISTS public.rpc_start_specialty_track(UUID, UUID, TEXT);
DROP FUNCTION IF EXISTS public.rpc_complete_specialty_track(UUID, UUID, TEXT, TEXT, TEXT, TEXT, INT, TEXT);
DROP FUNCTION IF EXISTS private.assert_can_manage_specialty_track(UUID, TEXT, UUID, TEXT);
DROP FUNCTION IF EXISTS private.sync_wo_specialty_tracks(UUID, TEXT);
DROP TABLE IF EXISTS public.work_order_specialty_tracks;

NOTIFY pgrst, 'reload schema';
