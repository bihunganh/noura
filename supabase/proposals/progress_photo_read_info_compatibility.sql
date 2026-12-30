-- PROPOSED ONLY. Exact noura-dev C4 read-info compatibility patch.
-- Preserves actor/session, owner/path/intent, ready-state and runtime gates.
-- Does not enable either gate, change exposed schemas, ACLs or fixture rows.
BEGIN;
DO $guard$
BEGIN
 IF (SELECT md5(pg_get_functiondef('noura_progress_private.sdk_photo_allowed(text,boolean)'::regprocedure))) <> '3166873ab0dd9537dd60cd93d71689e4'
 OR NOT EXISTS(SELECT 1 FROM noura_progress_private.sdk_photo_runtime WHERE singleton IS TRUE AND enabled IS FALSE)
 OR NOT EXISTS(SELECT 1 FROM noura_media_private.runtime_config WHERE singleton IS TRUE AND enabled IS FALSE)
 OR (SELECT count(*) FROM noura_progress_private.sdk_photo_runtime) <> 1
 OR (SELECT count(*) FROM noura_media_private.runtime_config) <> 1
 THEN RAISE EXCEPTION 'Private read-info baseline or closed gates mismatch'; END IF;
END;$guard$;
CREATE OR REPLACE FUNCTION noura_progress_private.sdk_photo_allowed(path text, writing boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE u uuid;p noura_progress_private.photos%ROWTYPE;
BEGIN
 u:=noura_progress_private.sdk_photo_actor();
 SELECT * INTO p FROM noura_progress_private.photos WHERE owner_id=u AND object_key=path;
 IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM noura_progress_private.sdk_photo_intents i WHERE i.photo_id=p.id AND i.owner_id=u) THEN RETURN false; END IF;
 IF writing THEN RETURN storage.allow_only_operation('object.upload') AND p.state='uploading'
  AND EXISTS(SELECT 1 FROM noura_progress_private.sdk_photo_intents WHERE photo_id=p.id AND dispatched AND NOT writer_settled AND delete_command IS NULL); END IF;
 RETURN ((storage.allow_only_operation('object.get_authenticated') OR storage.allow_only_operation('object.get_authenticated_info')) AND p.state='ready')
     OR (storage.allow_only_operation('object.delete_many') AND p.state='delete_pending');
EXCEPTION WHEN insufficient_privilege OR invalid_text_representation THEN RETURN false;
END;$function$
;
DO $guard$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid='noura_progress_private.sdk_photo_allowed(text,boolean)'::regprocedure
  AND pg_get_userbyid(proowner)='postgres' AND prosecdef AND proconfig=ARRAY['search_path=""']
  AND proacl::text='{postgres=X/postgres,authenticated=X/postgres}')
 THEN RAISE EXCEPTION 'Private read-info owner, search_path or ACL drift'; END IF;
END;$guard$;
COMMIT;

