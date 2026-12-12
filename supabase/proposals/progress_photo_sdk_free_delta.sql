-- OFFLINE post-D2 delta proposal; not a migration execution instruction.
-- No Storage object INSERT/UPDATE/DELETE. Storage API owns file mutation.
-- H1/D2 sources remain unchanged; new runtime starts disabled.
-- Custom triggers are permitted by the Storage FAQ/schema restriction notice.
-- Actual hosted API compatibility is still unproved: disabled deploy only;
-- local PostgreSQL PASS does not authorize activation or object operations.
BEGIN;
SET LOCAL search_path='';
SET LOCAL lock_timeout='5s';
DO $g$ BEGIN
 IF current_user<>'postgres' OR to_regprocedure('noura_progress_api.owner()') IS NULL
 OR to_regprocedure('storage.allow_only_operation(text)') IS NULL
 OR to_regclass('noura_progress_private.sdk_photo_intents') IS NOT NULL
 -- Granting schema USAGE for the RLS predicate must not accidentally expose
 -- old routines/tables that were protected only by missing schema USAGE.
 OR EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='noura_progress_private' AND
    (has_function_privilege('authenticated',p.oid,'EXECUTE') OR has_function_privilege('anon',p.oid,'EXECUTE')))
 OR EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='noura_progress_private' AND c.relkind IN ('r','p','v','m','f') AND
    (has_table_privilege('authenticated',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
     OR has_table_privilege('anon',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')))
 OR (SELECT count(*) FROM noura_media_private.runtime_config)<>1
 OR NOT EXISTS(SELECT 1 FROM noura_media_private.runtime_config WHERE singleton IS TRUE AND enabled IS FALSE)
 OR EXISTS(SELECT 1 FROM pg_roles WHERE rolname IN ('anon','authenticated') AND (rolsuper OR rolbypassrls))
 OR pg_has_role('authenticated','service_role','MEMBER') OR pg_has_role('anon','service_role','MEMBER')
 OR EXISTS(SELECT 1 FROM pg_class WHERE oid IN ('storage.objects'::regclass,'storage.buckets'::regclass,
    'noura_progress_private.photos'::regclass) AND NOT relrowsecurity)
 OR NOT EXISTS(SELECT 1 FROM storage.buckets b WHERE id='progress-private' AND NOT public
    AND file_size_limit=5242880 AND allowed_mime_types=ARRAY['image/jpeg']::text[]
    AND to_jsonb(b)->>'versioning_status'='DISABLED')
 OR NOT EXISTS(SELECT 1 FROM pg_policy WHERE polrelid='storage.objects'::regclass
    AND polname='noura_media_objects_deny_v01' AND NOT polpermissive AND polcmd='*'
    AND cardinality(polroles)=2 AND polroles @> ARRAY[(SELECT oid FROM pg_roles WHERE rolname='anon'),(SELECT oid FROM pg_roles WHERE rolname='authenticated')]
    AND pg_get_expr(polqual,polrelid)='(bucket_id IS DISTINCT FROM ''progress-private''::text)'
    AND pg_get_expr(polwithcheck,polrelid)='(bucket_id IS DISTINCT FROM ''progress-private''::text)')
 OR NOT EXISTS(SELECT 1 FROM pg_policy WHERE polrelid='storage.buckets'::regclass AND polname='noura_media_bucket_deny_v01'
    AND NOT polpermissive AND polcmd='*' AND cardinality(polroles)=2
    AND polroles @> ARRAY[(SELECT oid FROM pg_roles WHERE rolname='anon'),(SELECT oid FROM pg_roles WHERE rolname='authenticated')]
    AND pg_get_expr(polqual,polrelid)='(id IS DISTINCT FROM ''progress-private''::text)'
    AND pg_get_expr(polwithcheck,polrelid)='(id IS DISTINCT FROM ''progress-private''::text)')
 THEN RAISE EXCEPTION 'SDK photo post-D2 baseline mismatch'; END IF;
 PERFORM set_config('noura.sdk_bucket_guard',
  (SELECT pg_get_expr(polqual,polrelid)||'|'||pg_get_expr(polwithcheck,polrelid)||'|'||polroles::text
   FROM pg_policy WHERE polrelid='storage.buckets'::regclass AND polname='noura_media_bucket_deny_v01'),true);
 IF current_setting('noura.sdk_bucket_guard',true) IS NULL THEN RAISE EXCEPTION 'Bucket admin guard missing'; END IF;
END;$g$;
CREATE TABLE noura_progress_private.sdk_photo_runtime (
 singleton boolean PRIMARY KEY CHECK(singleton),enabled boolean NOT NULL DEFAULT false);
INSERT INTO noura_progress_private.sdk_photo_runtime VALUES(true,false);
CREATE TABLE noura_progress_private.sdk_photo_intents (
 photo_id uuid PRIMARY KEY,owner_id uuid NOT NULL,
 dispatched boolean NOT NULL DEFAULT false,writer_settled boolean NOT NULL DEFAULT false,
 object_id uuid,object_version text,delete_command uuid UNIQUE,delete_base integer,
 absence_verified_at timestamptz,
 FOREIGN KEY(owner_id,photo_id) REFERENCES noura_progress_private.photos(owner_id,id),
 CHECK((object_id IS NULL)=(object_version IS NULL)),
 CHECK((delete_command IS NULL)=(delete_base IS NULL)),
 CHECK(NOT writer_settled OR object_id IS NOT NULL));
ALTER TABLE noura_progress_private.sdk_photo_runtime ENABLE ROW LEVEL SECURITY;
ALTER TABLE noura_progress_private.sdk_photo_intents ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON noura_progress_private.sdk_photo_runtime,noura_progress_private.sdk_photo_intents FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION noura_progress_private.sdk_photo_actor() RETURNS uuid
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
DECLARE u uuid;
BEGIN
 PERFORM 1 FROM noura_progress_private.sdk_photo_runtime WHERE singleton AND enabled FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private photo unavailable'; END IF;
 u:=noura_progress_api.owner();
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-photo-upload:'||u::text,0));
 -- Recheck after waiting; no expired/revoked session gets a delayed operation.
 IF noura_progress_api.owner() IS DISTINCT FROM u THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private photo unavailable'; END IF;
 RETURN u;
END;$f$;

CREATE FUNCTION noura_progress_private.sdk_photo_allowed(path text,writing boolean) RETURNS boolean
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
DECLARE u uuid;p noura_progress_private.photos%ROWTYPE;
BEGIN
 u:=noura_progress_private.sdk_photo_actor();
 SELECT * INTO p FROM noura_progress_private.photos WHERE owner_id=u AND object_key=path;
 IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM noura_progress_private.sdk_photo_intents i WHERE i.photo_id=p.id AND i.owner_id=u) THEN RETURN false; END IF;
 IF writing THEN RETURN storage.allow_only_operation('object.upload') AND p.state='uploading'
  AND EXISTS(SELECT 1 FROM noura_progress_private.sdk_photo_intents WHERE photo_id=p.id AND dispatched AND NOT writer_settled AND delete_command IS NULL); END IF;
 RETURN (storage.allow_only_operation('object.get_authenticated') AND p.state='ready')
     OR (storage.allow_only_operation('object.delete_many') AND p.state='delete_pending');
EXCEPTION WHEN insufficient_privilege OR invalid_text_representation THEN RETURN false;
END;$f$;

-- Actual write barrier: RLS probes can roll back before Storage's privileged
-- final catalog write. A trigger on the actual write closes that TOCTOU gap.
-- Other buckets pass through unchanged. Never writes Storage records itself.
CREATE FUNCTION noura_progress_private.sdk_photo_storage_barrier() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$
DECLARE p noura_progress_private.photos%ROWTYPE;i noura_progress_private.sdk_photo_intents%ROWTYPE;target text;
BEGIN
 IF TG_OP='UPDATE' THEN
  IF OLD.bucket_id='progress-private' OR NEW.bucket_id='progress-private' THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Immutable private photo'; END IF;
  RETURN NEW;
 END IF;
 IF TG_OP='DELETE' THEN target:=OLD.bucket_id;ELSE target:=NEW.bucket_id;END IF;
 IF target IS DISTINCT FROM 'progress-private' THEN IF TG_OP='DELETE' THEN RETURN OLD;ELSE RETURN NEW;END IF;END IF;
 SELECT * INTO p FROM noura_progress_private.photos WHERE object_key=CASE WHEN TG_OP='DELETE' THEN OLD.name ELSE NEW.name END;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private photo unavailable'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-photo-upload:'||p.owner_id::text,0));
 SELECT * INTO p FROM noura_progress_private.photos WHERE id=p.id FOR UPDATE;
 SELECT * INTO i FROM noura_progress_private.sdk_photo_intents WHERE photo_id=p.id AND owner_id=p.owner_id FOR UPDATE;
 IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM noura_progress_private.sdk_photo_runtime WHERE singleton AND enabled) THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private photo unavailable'; END IF;
 IF TG_OP='DELETE' THEN
  IF p.state<>'delete_pending' OR i.delete_command IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private photo unavailable'; END IF;
  RETURN OLD;
 END IF;
 IF p.state<>'uploading' OR NOT i.dispatched OR i.writer_settled OR i.delete_command IS NOT NULL
 OR NEW.owner_id IS DISTINCT FROM p.owner_id::text OR NOT storage.allow_only_operation('object.upload') THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private photo unavailable'; END IF;
 -- Initial Storage permission probe has only mimetype/contentLength; final
 -- catalog row has size. A probe cannot establish permanent writer settlement.
 IF NEW.metadata ? 'size' AND (NEW.metadata->>'mimetype' IS DISTINCT FROM 'image/jpeg'
 OR (NEW.metadata->>'size') !~ '^[0-9]+$' OR (NEW.metadata->>'size')::numeric NOT BETWEEN 4 AND 5242880) THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private photo unavailable'; END IF;
 RETURN NEW;
END;$f$;
CREATE TRIGGER noura_sdk_photo_storage_barrier BEFORE INSERT OR UPDATE OR DELETE ON storage.objects
FOR EACH ROW EXECUTE FUNCTION noura_progress_private.sdk_photo_storage_barrier();

CREATE FUNCTION noura_progress_private.sdk_photo_storage_published() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$
BEGIN
 IF NEW.bucket_id='progress-private' AND NEW.metadata ? 'size' AND NEW.version IS NOT NULL THEN
  UPDATE noura_progress_private.sdk_photo_intents SET writer_settled=true,object_id=NEW.id,object_version=NEW.version
   WHERE photo_id=(SELECT id FROM noura_progress_private.photos WHERE object_key=NEW.name);
 END IF;
 RETURN NEW;
END;$f$;
CREATE TRIGGER noura_sdk_photo_storage_published AFTER INSERT ON storage.objects
FOR EACH ROW EXECUTE FUNCTION noura_progress_private.sdk_photo_storage_published();

CREATE FUNCTION noura_progress_api.sdk_photo_reserve(p_photo uuid,p_day date,p_timezone text,p_preference integer,
 p_bytes integer,p_width integer,p_height integer,p_sha256 text,p_confirmed boolean) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
DECLARE u uuid:=noura_progress_private.sdk_photo_actor();p noura_progress_private.photos%ROWTYPE;pref noura_progress_private.account_preferences%ROWTYPE;
BEGIN
 IF p_photo IS NULL OR p_confirmed IS DISTINCT FROM true OR p_bytes IS NULL OR p_bytes NOT BETWEEN 4 AND 5242880
 OR p_width IS NULL OR p_width NOT BETWEEN 1 AND 2048 OR p_height IS NULL OR p_height NOT BETWEEN 1 AND 2048
 OR p_sha256 IS NULL OR p_sha256 !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'Private photo shape invalid'; END IF;
 SELECT * INTO pref FROM noura_progress_private.account_preferences WHERE owner_id=u FOR SHARE;
 IF NOT FOUND OR pref.timezone_iana IS DISTINCT FROM p_timezone OR pref.version IS DISTINCT FROM p_preference
 OR p_day IS NULL OR p_day<date '1900-01-01' OR p_day>(clock_timestamp() AT TIME ZONE pref.timezone_iana)::date THEN
  RAISE EXCEPTION 'Private photo calendar changed'; END IF;
 SELECT * INTO p FROM noura_progress_private.photos WHERE id=p_photo FOR UPDATE;
 IF FOUND THEN
  IF p.owner_id<>u OR p.photo_date<>p_day OR p.timezone_snapshot<>p_timezone OR p.stored_bytes<>p_bytes
  OR p.pixel_width<>p_width OR p.pixel_height<>p_height OR p.content_sha256<>p_sha256
  OR NOT EXISTS(SELECT 1 FROM noura_progress_private.sdk_photo_intents WHERE photo_id=p_photo AND owner_id=u) THEN
   RAISE EXCEPTION 'Private photo identity conflict'; END IF;
 ELSE
  IF (SELECT count(*) FROM noura_progress_private.photos WHERE owner_id=u AND photo_date=p_day AND state<>'deleted')>=3 THEN
   RAISE EXCEPTION 'Private photo slots full'; END IF;
  INSERT INTO noura_progress_private.photos(id,owner_id,photo_date,timezone_snapshot,object_key,state,version,stored_bytes,pixel_width,pixel_height,content_sha256)
  VALUES(p_photo,u,p_day,p_timezone,u::text||'/'||p_photo::text||'.jpg','reserved',1,p_bytes,p_width,p_height,p_sha256) RETURNING * INTO p;
  INSERT INTO noura_progress_private.sdk_photo_intents(photo_id,owner_id) VALUES(p_photo,u);
 END IF;
 RETURN jsonb_build_object('photo_id',p.id,'owner_id',u,'state',p.state,'version',p.version);
END;$f$;

CREATE FUNCTION noura_progress_api.sdk_photo_begin(p_photo uuid) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
DECLARE u uuid:=noura_progress_private.sdk_photo_actor();permitted boolean:=false;
BEGIN
 UPDATE noura_progress_private.photos p SET state='uploading',version=2,updated_at=clock_timestamp()
 WHERE id=p_photo AND owner_id=u AND state='reserved' AND version=1
 AND EXISTS(SELECT 1 FROM noura_progress_private.sdk_photo_intents i WHERE i.photo_id=p.id AND NOT i.dispatched AND i.delete_command IS NULL);
 IF FOUND THEN UPDATE noura_progress_private.sdk_photo_intents SET dispatched=true WHERE photo_id=p_photo;permitted:=true; END IF;
 RETURN jsonb_build_object('photo_id',p_photo,'dispatch_allowed',permitted);
END;$f$;

CREATE FUNCTION noura_progress_api.sdk_photo_inspect(p_photo uuid) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET row_security=off AS $f$
-- row_security=off does NOT bypass RLS: it errors if the function owner would
-- receive a masked result. Never convert a filtered empty catalog into proof.
DECLARE u uuid:=noura_progress_private.sdk_photo_actor();p noura_progress_private.photos%ROWTYPE;
 i noura_progress_private.sdk_photo_intents%ROWTYPE;o storage.objects%ROWTYPE;present boolean;verified boolean;
BEGIN
 SELECT * INTO p FROM noura_progress_private.photos WHERE id=p_photo AND owner_id=u FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL;END IF;
 SELECT * INTO i FROM noura_progress_private.sdk_photo_intents WHERE photo_id=p_photo AND owner_id=u FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL;END IF;
 SELECT * INTO o FROM storage.objects WHERE bucket_id='progress-private' AND name=p.object_key;
 present:=FOUND;
 verified:=coalesce(present AND i.writer_settled AND i.object_id=o.id AND i.object_version=o.version
 AND o.owner_id=u::text AND o.metadata->>'mimetype'='image/jpeg' AND (o.metadata->>'size')::numeric=p.stored_bytes,false);
 IF verified AND p.state='uploading' THEN
  UPDATE noura_progress_private.photos SET state='ready',version=3,updated_at=clock_timestamp() WHERE id=p.id RETURNING * INTO p;
 END IF;
 -- Absence is privileged exact catalog lookup, not an RLS-masked empty list.
 -- An unconfirmed writer NEVER gains completion merely from catalog absence.
 IF p.state='delete_pending' AND NOT present AND (NOT i.dispatched OR i.writer_settled) THEN
  UPDATE noura_progress_private.photos SET state='deleted',version=i.delete_base+2,updated_at=clock_timestamp() WHERE id=p.id RETURNING * INTO p;
  UPDATE noura_progress_private.sdk_photo_intents SET absence_verified_at=clock_timestamp() WHERE photo_id=p.id RETURNING * INTO i;
 END IF;
 RETURN jsonb_build_object('photo_id',p.id,'owner_id',u,'date',p.photo_date,'state',p.state,'version',p.version,
  'object_present',present,'object_verified',verified,'writer_settled',i.writer_settled,'dispatched',i.dispatched,
  'content_sha256',p.content_sha256,'stored_bytes',p.stored_bytes,
  'delete_command',i.delete_command,'delete_base',i.delete_base,'absence_verified',i.absence_verified_at IS NOT NULL,
  'proof_scope','STORAGE_CATALOG_AND_ACCESS_REVOCATION_NOT_PROVIDER_BYTE_ERASURE');
END;$f$;

CREATE FUNCTION noura_progress_api.sdk_photo_delete(p_photo uuid,p_expected integer,p_command uuid,p_confirmed boolean) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
DECLARE u uuid:=noura_progress_private.sdk_photo_actor();p noura_progress_private.photos%ROWTYPE;i noura_progress_private.sdk_photo_intents%ROWTYPE;
BEGIN
 IF p_confirmed IS DISTINCT FROM true OR p_command IS NULL OR p_expected IS NULL OR p_expected NOT BETWEEN 1 AND 2147483645 THEN RAISE EXCEPTION 'Private photo confirmation invalid'; END IF;
 SELECT * INTO p FROM noura_progress_private.photos WHERE id=p_photo AND owner_id=u FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL;END IF;
 SELECT * INTO i FROM noura_progress_private.sdk_photo_intents WHERE photo_id=p_photo AND owner_id=u FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL;END IF;
 IF i.delete_command IS NULL THEN
  IF p.version<>p_expected OR p.state IN ('deleted','delete_pending') THEN RAISE EXCEPTION 'Private photo version changed';END IF;
  UPDATE noura_progress_private.sdk_photo_intents SET delete_command=p_command,delete_base=p_expected WHERE photo_id=p.id;
  UPDATE noura_progress_private.photos SET state='delete_pending',version=p_expected+1,updated_at=clock_timestamp() WHERE id=p.id;
 ELSIF i.delete_command<>p_command OR i.delete_base<>p_expected THEN RAISE EXCEPTION 'Private photo deletion conflict'; END IF;
 RETURN noura_progress_api.sdk_photo_inspect(p_photo);
END;$f$;

-- Restrictive AND is replaced, not bypassed by a new permissive OR. Bucket
-- admin policy untouched; other buckets retain the exact old guard behavior.
ALTER POLICY noura_media_objects_deny_v01 ON storage.objects
 USING(bucket_id IS DISTINCT FROM 'progress-private' OR noura_progress_private.sdk_photo_allowed(name,false))
 WITH CHECK(bucket_id IS DISTINCT FROM 'progress-private' OR noura_progress_private.sdk_photo_allowed(name,true));
CREATE POLICY noura_sdk_photo_insert ON storage.objects FOR INSERT TO authenticated
 WITH CHECK(bucket_id='progress-private' AND noura_progress_private.sdk_photo_allowed(name,true));
CREATE POLICY noura_sdk_photo_select ON storage.objects FOR SELECT TO authenticated
 USING(bucket_id='progress-private' AND noura_progress_private.sdk_photo_allowed(name,false));
CREATE POLICY noura_sdk_photo_delete ON storage.objects FOR DELETE TO authenticated
 USING(bucket_id='progress-private' AND noura_progress_private.sdk_photo_allowed(name,false));
REVOKE ALL ON FUNCTION noura_progress_private.sdk_photo_actor(),noura_progress_private.sdk_photo_allowed(text,boolean),
 noura_progress_private.sdk_photo_storage_barrier(),noura_progress_private.sdk_photo_storage_published() FROM PUBLIC,anon,authenticated,service_role;
GRANT USAGE ON SCHEMA noura_progress_private TO authenticated;
GRANT EXECUTE ON FUNCTION noura_progress_private.sdk_photo_allowed(text,boolean) TO authenticated;
REVOKE ALL ON FUNCTION noura_progress_api.sdk_photo_reserve(uuid,date,text,integer,integer,integer,integer,text,boolean),
 noura_progress_api.sdk_photo_begin(uuid),noura_progress_api.sdk_photo_inspect(uuid),noura_progress_api.sdk_photo_delete(uuid,integer,uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT USAGE ON SCHEMA noura_progress_api TO authenticated;
GRANT EXECUTE ON FUNCTION noura_progress_api.sdk_photo_reserve(uuid,date,text,integer,integer,integer,integer,text,boolean),
 noura_progress_api.sdk_photo_begin(uuid),noura_progress_api.sdk_photo_inspect(uuid),noura_progress_api.sdk_photo_delete(uuid,integer,uuid,boolean) TO authenticated;
DO $post$ BEGIN
 IF current_setting('noura.sdk_bucket_guard') IS DISTINCT FROM
  (SELECT pg_get_expr(polqual,polrelid)||'|'||pg_get_expr(polwithcheck,polrelid)||'|'||polroles::text
   FROM pg_policy WHERE polrelid='storage.buckets'::regclass AND polname='noura_media_bucket_deny_v01')
 OR (SELECT count(*) FROM noura_progress_private.sdk_photo_runtime)<>1
 OR NOT EXISTS(SELECT 1 FROM noura_progress_private.sdk_photo_runtime WHERE singleton IS TRUE AND enabled IS FALSE)
 OR (SELECT count(*) FROM noura_media_private.runtime_config)<>1
 OR NOT EXISTS(SELECT 1 FROM noura_media_private.runtime_config WHERE singleton IS TRUE AND enabled IS FALSE)
 THEN RAISE EXCEPTION 'SDK photo disabled postguard mismatch';END IF;
END;$post$;
COMMIT;
