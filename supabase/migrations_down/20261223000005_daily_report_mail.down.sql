-- Undoes 20261223000005_daily_report_mail.sql. The mail settings, recipients and the record of sent mails are lost.

DO $$
BEGIN
  IF to_regclass('cron.job') IS NOT NULL THEN
    PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname IN ('cmms-every-five-minutes', 'cmms-clean-history');
  END IF;
  IF to_regclass('private.mail_server') IS NOT NULL AND to_regclass('vault.secrets') IS NOT NULL THEN
    DELETE FROM vault.secrets WHERE id IN (SELECT password_id FROM private.mail_server);
  END IF;
END;
$$;

DROP TRIGGER IF EXISTS trg_check_daily_report_setting ON public.app_settings;
DROP TABLE IF EXISTS private.mail_server CASCADE;
DROP TABLE IF EXISTS public.report_mails CASCADE;
DROP TABLE IF EXISTS public.report_recipients CASCADE;
DELETE FROM public.app_settings WHERE key IN ('daily_report');

DROP FUNCTION IF EXISTS public.mail_done(text,uuid,text);
DROP FUNCTION IF EXISTS public.mail_take(text);
DROP FUNCTION IF EXISTS private.check_daily_report_setting();
DROP FUNCTION IF EXISTS private.every_five_minutes();
DROP FUNCTION IF EXISTS private.queue_daily_reports();
DROP FUNCTION IF EXISTS private.report_data(uuid,date);
DROP FUNCTION IF EXISTS private.report_machines(uuid);
DROP FUNCTION IF EXISTS private.wake_mail_sender();
DROP FUNCTION IF EXISTS public.rpc_admin_mail_server();
DROP FUNCTION IF EXISTS public.rpc_admin_report_preview(uuid);
DROP FUNCTION IF EXISTS public.rpc_admin_save_mail_server(jsonb);
DROP FUNCTION IF EXISTS public.rpc_admin_send_report(uuid,text);
DROP FUNCTION IF EXISTS public.rpc_app_config();
