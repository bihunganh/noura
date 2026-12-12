-- NON-APPLIED safety closure, only if the reviewed DEV apply scope approves it.
-- Stops new Progress capabilities; retains all M3 data and extension/schema.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='30s';
DO $guard$
BEGIN
 IF current_user<>'postgres' OR to_regnamespace('noura_progress_api') IS NULL THEN
   RAISE EXCEPTION 'Progress capability closure requires owned API/administrator';
 END IF;
END;$guard$;
REVOKE EXECUTE ON FUNCTION public.read_progress_context(uuid),public.read_progress_snapshot(date,date,uuid),
 public.preview_progress_mutation(uuid,text,uuid),public.execute_progress_mutation(uuid,text,jsonb,uuid),
 public.lookup_progress_receipt(uuid,text,uuid) FROM authenticated;
REVOKE EXECUTE ON FUNCTION noura_progress_api.dispatch(text,uuid,text,jsonb,date,date,uuid) FROM authenticated;
COMMIT;
