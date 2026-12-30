-- OFFLINE CANDIDATE ONLY; NOT part of a historical D1 manifest.
-- Requires foundation, media grants, upload intents. Does not enable runtime.
-- Breaking service grant delta: unfenced upload claims are withdrawn atomically.
-- Physical object deletion belongs to the Storage API, NEVER SQL storage tables.
BEGIN;
SET LOCAL search_path='';
DO $guard$ BEGIN
 IF current_user<>'postgres' OR to_regclass('noura_media_private.photo_upload_jobs') IS NULL
 OR to_regclass('noura_media_private.photo_erasure_jobs') IS NOT NULL
 OR EXISTS(SELECT 1 FROM noura_media_private.runtime_config WHERE enabled) THEN
  RAISE EXCEPTION 'Erasure candidate requires disabled media runtime and fresh schema';
 END IF;
END;$guard$;

CREATE TABLE noura_media_private.photo_writer_fences (
 photo_id uuid PRIMARY KEY REFERENCES noura_media_private.photo_upload_jobs(photo_id),
 owner_id uuid NOT NULL,
 intent_id uuid UNIQUE NOT NULL,
 acknowledged_at timestamptz,
 FOREIGN KEY(owner_id,photo_id) REFERENCES noura_progress_private.photos(owner_id,id)
);
CREATE TABLE noura_media_private.photo_erasure_jobs (
 photo_id uuid PRIMARY KEY,
 owner_id uuid NOT NULL,
 command_id uuid UNIQUE NOT NULL,
 requested_version integer NOT NULL CHECK(requested_version BETWEEN 1 AND 2147483645),
 tombstone_version integer NOT NULL CHECK(tombstone_version=requested_version+1),
 requested_at timestamptz NOT NULL,
 attempt_id uuid UNIQUE,
 dispatched_at timestamptz,
 witness_id uuid UNIQUE,
 absence_verified_at timestamptz,
 retain_until timestamptz,
 FOREIGN KEY(owner_id,photo_id) REFERENCES noura_progress_private.photos(owner_id,id),
 CHECK((attempt_id IS NULL)=(dispatched_at IS NULL)),
 CHECK((witness_id IS NULL)=(absence_verified_at IS NULL)),
 CHECK((absence_verified_at IS NULL)=(retain_until IS NULL)),
 CHECK(witness_id IS NULL OR attempt_id IS NOT NULL),
 CHECK(absence_verified_at IS NULL OR retain_until>=absence_verified_at+interval '30 days')
);
ALTER TABLE noura_media_private.photo_writer_fences ENABLE ROW LEVEL SECURITY;
ALTER TABLE noura_media_private.photo_erasure_jobs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON noura_media_private.photo_writer_fences,noura_media_private.photo_erasure_jobs
 FROM PUBLIC,anon,authenticated,service_role;
CREATE INDEX media_grants_photo_erasure_idx ON noura_media_private.read_grants(photo_id,owner_id);

REVOKE EXECUTE ON FUNCTION
 noura_media_private.claim_photo_upload(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text),
 noura_media_api.claim_progress_photo_upload(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text)
 FROM service_role;

CREATE FUNCTION noura_media_api.claim_progress_photo_upload_fenced(
 p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_expected_version integer,
 p_sha256 text,p_stored_bytes integer,p_width integer,p_height integer,p_build text,p_policy text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
DECLARE result jsonb;
BEGIN
 -- Old helper takes the SAME owner advisory lock and live actor/photo locks.
 -- Only a newly committed one-dispatch intent gets a fence; never backfill one
 -- for a legacy/unknown writer or treat replay as a new dispatch permission.
 result:=noura_media_private.claim_photo_upload(p_owner,p_session,p_exp,p_photo,p_expected_version,
  p_sha256,p_stored_bytes,p_width,p_height,p_build,p_policy);
 IF result->>'dispatchAllowed'='true' THEN
  INSERT INTO noura_media_private.photo_writer_fences(photo_id,owner_id,intent_id)
   VALUES(p_photo,p_owner,(result->>'intentId')::uuid);
 END IF;
 RETURN result;
END;$f$;

CREATE FUNCTION noura_media_api.acknowledge_progress_photo_writer(p_owner uuid,p_photo uuid,p_intent uuid)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_owner IS NULL OR p_photo IS NULL OR p_intent IS NULL THEN RETURN false; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-photo-upload:'||p_owner::text,0));
 -- Internal settlement after a trusted Storage 2xx, NOT a new user mutation.
 -- May settle after logout/tombstone. No timeout/expiry can settle a writer.
 UPDATE noura_media_private.photo_writer_fences f SET acknowledged_at=coalesce(f.acknowledged_at,clock_timestamp())
  WHERE f.owner_id=p_owner AND f.photo_id=p_photo AND f.intent_id=p_intent
  AND EXISTS(SELECT 1 FROM noura_media_private.photo_upload_jobs j
   WHERE j.photo_id=f.photo_id AND j.owner_id=f.owner_id AND j.intent_id=f.intent_id);
 RETURN FOUND;
END;$f$;

CREATE FUNCTION noura_media_api.request_progress_photo_erasure(
 p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_expected_version integer,p_command uuid,p_confirmed boolean)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $f$
DECLARE p noura_progress_private.photos%ROWTYPE;j noura_media_private.photo_erasure_jobs%ROWTYPE;
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_owner IS NULL OR p_photo IS NULL OR p_command IS NULL OR p_confirmed IS DISTINCT FROM true
 OR p_expected_version IS NULL OR p_expected_version NOT BETWEEN 1 AND 2147483645 THEN RETURN NULL; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-photo-upload:'||p_owner::text,0));
 IF NOT noura_media_private.lock_actor(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 SELECT * INTO p FROM noura_progress_private.photos WHERE id=p_photo AND owner_id=p_owner FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO j FROM noura_media_private.photo_erasure_jobs WHERE photo_id=p_photo FOR UPDATE;
 IF FOUND THEN
  IF j.owner_id<>p_owner OR j.command_id<>p_command OR j.requested_version<>p_expected_version THEN RETURN NULL; END IF;
 ELSE
  IF p.version<>p_expected_version OR p.state IN ('deleted','delete_pending') THEN RETURN NULL; END IF;
  INSERT INTO noura_media_private.photo_erasure_jobs(photo_id,owner_id,command_id,requested_version,tombstone_version,requested_at)
   VALUES(p_photo,p_owner,p_command,p_expected_version,p_expected_version+1,clock_timestamp()) RETURNING * INTO j;
  UPDATE noura_progress_private.photos SET state='delete_pending',version=version+1,updated_at=clock_timestamp() WHERE id=p_photo;
  UPDATE noura_media_private.read_grants SET revoked_at=coalesce(revoked_at,clock_timestamp()) WHERE photo_id=p_photo AND owner_id=p_owner;
 END IF;
 IF NOT noura_media_private.actor_current(p_owner,p_session,p_exp) THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private media unavailable';
 END IF;
 RETURN jsonb_build_object('owner_id',p_owner,'photo_id',p_photo,'command_id',p_command,
  'tombstone_version',j.tombstone_version,'state',CASE WHEN j.absence_verified_at IS NULL THEN 'delete_pending' ELSE 'deleted' END);
END;$f$;

-- Worker lookup locks the owner and photo for its transaction. All worker
-- mutations use this helper and cannot run ahead of a live upload claim.
CREATE FUNCTION noura_media_private.lock_photo_erasure(p_owner uuid,p_photo uuid,p_command uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
DECLARE p noura_progress_private.photos%ROWTYPE;j noura_media_private.photo_erasure_jobs%ROWTYPE;
 u noura_media_private.photo_upload_jobs%ROWTYPE;safe boolean:=false;
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_owner IS NULL OR p_photo IS NULL OR p_command IS NULL THEN RETURN NULL; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-photo-upload:'||p_owner::text,0));
 SELECT * INTO p FROM noura_progress_private.photos WHERE id=p_photo AND owner_id=p_owner FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO j FROM noura_media_private.photo_erasure_jobs WHERE photo_id=p_photo AND owner_id=p_owner AND command_id=p_command FOR UPDATE;
 IF NOT FOUND OR p.state NOT IN ('delete_pending','deleted') THEN RETURN NULL; END IF;
 SELECT * INTO u FROM noura_media_private.photo_upload_jobs WHERE photo_id=p_photo AND owner_id=p_owner FOR SHARE;
 IF FOUND THEN
  safe:=(u.intent_id IS NULL AND NOT EXISTS(SELECT 1 FROM noura_media_private.photo_writer_fences WHERE photo_id=p_photo)) OR EXISTS(SELECT 1 FROM noura_media_private.photo_writer_fences f
   WHERE f.photo_id=p_photo AND f.owner_id=p_owner AND f.intent_id=u.intent_id AND f.acknowledged_at IS NOT NULL);
 END IF;
 IF p.state='deleted' THEN
  IF NOT safe OR p.version<>j.tombstone_version+1 OR j.attempt_id IS NULL OR j.witness_id IS NULL
  OR j.absence_verified_at IS NULL OR u.absence_verified_at IS DISTINCT FROM j.absence_verified_at THEN RETURN NULL; END IF;
 ELSIF p.version<>j.tombstone_version OR j.absence_verified_at IS NOT NULL THEN RETURN NULL;
 END IF;
 RETURN jsonb_build_object('owner_id',p_owner,'photo_id',p_photo,'command_id',p_command,
  'tombstone_version',j.tombstone_version,'writer_settled',safe,
  'attempt_id',j.attempt_id,'state',p.state,'version',p.version,
  'overdue',j.absence_verified_at IS NULL AND clock_timestamp()>j.requested_at+interval '24 hours');
END;$f$;

CREATE FUNCTION noura_media_api.lookup_progress_photo_erasure(p_owner uuid,p_photo uuid,p_command uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
 SELECT noura_media_private.lock_photo_erasure(p_owner,p_photo,p_command);$f$;

CREATE FUNCTION noura_media_api.claim_progress_photo_erasure(p_owner uuid,p_photo uuid,p_command uuid,p_attempt uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
DECLARE result jsonb;fresh boolean:=false;
BEGIN
 result:=noura_media_private.lock_photo_erasure(p_owner,p_photo,p_command);
 IF result IS NULL OR p_attempt IS NULL THEN RETURN NULL; END IF;
 IF result->>'writer_settled'='true' AND result->>'state'='delete_pending' AND result->>'attempt_id' IS NULL THEN
  UPDATE noura_media_private.photo_erasure_jobs SET attempt_id=p_attempt,dispatched_at=clock_timestamp() WHERE photo_id=p_photo;
  result:=jsonb_set(result,'{attempt_id}',to_jsonb(p_attempt));fresh:=true;
 END IF;
 RETURN result||jsonb_build_object('dispatch_allowed',fresh);
END;$f$;

CREATE FUNCTION noura_media_api.complete_progress_photo_erasure(p_owner uuid,p_photo uuid,p_command uuid,p_attempt uuid,p_witness uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $f$
DECLARE result jsonb;stamp timestamptz;
BEGIN
 result:=noura_media_private.lock_photo_erasure(p_owner,p_photo,p_command);
 IF result IS NULL OR p_attempt IS NULL OR p_witness IS NULL OR result->>'writer_settled'<>'true'
 OR (result->>'attempt_id')::uuid IS DISTINCT FROM p_attempt THEN RETURN NULL; END IF;
 IF result->>'state'='deleted' THEN RETURN result; END IF;
 IF (result->>'version')::int<>(result->>'tombstone_version')::int THEN RETURN NULL; END IF;
 -- Service adapter is the physical-absence authority. UUID alone is NOT an
 -- object proof: caller must consume its target-bound single-use witness.
 stamp:=clock_timestamp();
 UPDATE noura_progress_private.photos SET state='deleted',version=version+1,updated_at=stamp WHERE id=p_photo;
 UPDATE noura_media_private.photo_upload_jobs SET absence_verified_at=stamp WHERE photo_id=p_photo AND owner_id=p_owner;
 UPDATE noura_media_private.photo_erasure_jobs SET witness_id=p_witness,absence_verified_at=stamp,
  retain_until=stamp+interval '30 days' WHERE photo_id=p_photo;
 RETURN noura_media_private.lock_photo_erasure(p_owner,p_photo,p_command);
END;$f$;

REVOKE ALL ON FUNCTION
 noura_media_private.lock_photo_erasure(uuid,uuid,uuid),
 noura_media_api.claim_progress_photo_upload_fenced(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text),
 noura_media_api.acknowledge_progress_photo_writer(uuid,uuid,uuid),
 noura_media_api.request_progress_photo_erasure(uuid,uuid,bigint,uuid,integer,uuid,boolean),
 noura_media_api.lookup_progress_photo_erasure(uuid,uuid,uuid),
 noura_media_api.claim_progress_photo_erasure(uuid,uuid,uuid,uuid),
 noura_media_api.complete_progress_photo_erasure(uuid,uuid,uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION
 noura_media_api.claim_progress_photo_upload_fenced(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text),
 noura_media_api.acknowledge_progress_photo_writer(uuid,uuid,uuid),
 noura_media_api.request_progress_photo_erasure(uuid,uuid,bigint,uuid,integer,uuid,boolean),
 noura_media_api.lookup_progress_photo_erasure(uuid,uuid,uuid),
 noura_media_api.claim_progress_photo_erasure(uuid,uuid,uuid,uuid),
 noura_media_api.complete_progress_photo_erasure(uuid,uuid,uuid,uuid,uuid)
 TO service_role;
COMMIT;
