-- OFFLINE PROPOSAL ONLY. Not in D1, not a migration or execution manifest.
-- Requires the unchanged foundation + media grant schema. Does not enable media,
-- expose an API schema, change existing functions/RLS, or create Storage data.
BEGIN;
SET LOCAL search_path='';

CREATE TABLE noura_media_private.photo_upload_jobs (
 photo_id uuid PRIMARY KEY,
 owner_id uuid NOT NULL,
 preference_version integer NOT NULL CHECK(preference_version>0),
 reserved_at timestamptz NOT NULL,
 reservation_expires_at timestamptz NOT NULL,
 intent_id uuid UNIQUE,
 intent_version integer,
 content_sha256 text,
 stored_bytes integer,
 width integer,
 height integer,
 normalizer_build_sha256 text REFERENCES noura_media_private.normalizer_builds(build_sha256),
 policy_version text,
 dispatched_at timestamptz,
 -- Future physical-absence verifier only; not populated or inferred by expiry.
 absence_verified_at timestamptz,
 FOREIGN KEY(owner_id,photo_id) REFERENCES noura_progress_private.photos(owner_id,id) ON DELETE RESTRICT,
 CHECK(reservation_expires_at=reserved_at+interval '15 minutes'),
 CHECK((intent_id IS NULL AND intent_version IS NULL AND content_sha256 IS NULL
  AND stored_bytes IS NULL AND width IS NULL AND height IS NULL
  AND normalizer_build_sha256 IS NULL AND policy_version IS NULL AND dispatched_at IS NULL)
 OR (intent_id IS NOT NULL AND intent_version IS NOT NULL AND intent_version BETWEEN 1 AND 2147483646
  AND content_sha256 IS NOT NULL AND content_sha256~'^[0-9a-f]{64}$'
  AND stored_bytes IS NOT NULL AND stored_bytes BETWEEN 4 AND 5242880
  AND width IS NOT NULL AND width BETWEEN 1 AND 2048 AND height IS NOT NULL AND height BETWEEN 1 AND 2048
  AND normalizer_build_sha256 IS NOT NULL AND policy_version IS NOT NULL
  AND policy_version='noura-photo-proposal-v01' AND dispatched_at IS NOT NULL))
);
CREATE INDEX photo_upload_jobs_owner_idx ON noura_media_private.photo_upload_jobs(owner_id,photo_id);
ALTER TABLE noura_media_private.photo_upload_jobs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON noura_media_private.photo_upload_jobs FROM PUBLIC,anon,authenticated,service_role;

-- These service-only helpers extend the existing narrowly delegated actor guard.
-- Order: runtime -> owner advisory -> live actor -> preferences/photo/job/build.
-- Owner serialization prevents competing reservations from exceeding PH02 quota.
CREATE FUNCTION noura_media_private.reserve_photo_upload(
 p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_day date,p_timezone text,p_preference integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $f$
DECLARE pref noura_progress_private.account_preferences%ROWTYPE;
 p noura_progress_private.photos%ROWTYPE;j noura_media_private.photo_upload_jobs%ROWTYPE;
 stamp timestamptz;used bigint;
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_owner IS NULL OR p_photo IS NULL OR p_day IS NULL OR p_timezone IS NULL OR p_preference IS NULL
 OR p_day NOT BETWEEN date '1900-01-01' AND date '2100-12-31' THEN RETURN NULL; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-photo-upload:'||p_owner::text,0));
 IF NOT noura_media_private.lock_actor(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 SELECT * INTO pref FROM noura_progress_private.account_preferences WHERE owner_id=p_owner FOR SHARE;
 IF NOT FOUND OR pref.timezone_iana<>p_timezone OR pref.version<>p_preference
 OR NOT EXISTS(SELECT 1 FROM pg_timezone_names WHERE name=p_timezone) THEN RETURN NULL; END IF;
 SELECT * INTO p FROM noura_progress_private.photos WHERE id=p_photo FOR UPDATE;
 IF FOUND THEN
  SELECT * INTO j FROM noura_media_private.photo_upload_jobs WHERE photo_id=p_photo FOR UPDATE;
  IF NOT FOUND OR p.owner_id<>p_owner OR p.photo_date<>p_day OR p.timezone_snapshot<>p_timezone
  OR j.owner_id<>p_owner OR j.preference_version<>p_preference THEN RETURN NULL; END IF;
 ELSE
  SELECT count(*) INTO used FROM noura_progress_private.photos q
   LEFT JOIN noura_media_private.photo_upload_jobs u ON u.photo_id=q.id AND u.owner_id=q.owner_id
   WHERE q.owner_id=p_owner AND q.photo_date=p_day AND
    (q.state NOT IN ('failed','deleted') OR u.absence_verified_at IS NULL);
  IF used>=3 OR NOT noura_media_private.actor_current(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
  stamp:=clock_timestamp();
  INSERT INTO noura_progress_private.photos(id,owner_id,photo_date,timezone_snapshot,object_key,state,version)
   VALUES(p_photo,p_owner,p_day,p_timezone,p_owner::text||'/'||p_photo::text||'.jpg','reserved',1) RETURNING * INTO p;
  INSERT INTO noura_media_private.photo_upload_jobs(photo_id,owner_id,preference_version,reserved_at,reservation_expires_at)
   VALUES(p_photo,p_owner,p_preference,stamp,stamp+interval '15 minutes') RETURNING * INTO j;
 END IF;
 IF NOT noura_media_private.actor_current(p_owner,p_session,p_exp) THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private media unavailable';
 END IF;
 RETURN jsonb_build_object('kind','NOURA_PHOTO_UPLOAD_JOB_V1','owner_id',p_owner,'photo_id',p_photo,
  'date',p.photo_date,'timezone_snapshot',p.timezone_snapshot,'version',p.version,'state',p.state,
  'reservation_expires_at',j.reservation_expires_at,'reservation_usable',j.reservation_expires_at>clock_timestamp(),
  'dispatch_claimed',j.intent_id IS NOT NULL);
END;$f$;

CREATE FUNCTION noura_media_private.begin_photo_processing(
 p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_expected_version integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $f$
DECLARE p noura_progress_private.photos%ROWTYPE;j noura_media_private.photo_upload_jobs%ROWTYPE;
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_owner IS NULL OR p_photo IS NULL OR p_expected_version IS NULL OR p_expected_version NOT BETWEEN 1 AND 2147483646 THEN RETURN NULL; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-photo-upload:'||p_owner::text,0));
 IF NOT noura_media_private.lock_actor(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 SELECT * INTO p FROM noura_progress_private.photos WHERE id=p_photo AND owner_id=p_owner FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO j FROM noura_media_private.photo_upload_jobs WHERE photo_id=p_photo AND owner_id=p_owner FOR UPDATE;
 IF NOT FOUND OR j.reservation_expires_at<=clock_timestamp() OR j.intent_id IS NOT NULL
 OR NOT noura_media_private.actor_current(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 IF p.state='reserved' AND p.version=p_expected_version THEN
  UPDATE noura_progress_private.photos SET state='processing',version=version+1,updated_at=clock_timestamp() WHERE id=p_photo RETURNING * INTO p;
 ELSIF p.state<>'processing' OR p.version<>p_expected_version+1 THEN RETURN NULL;
 END IF;
 IF NOT noura_media_private.actor_current(p_owner,p_session,p_exp) THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private media unavailable';
 END IF;
 RETURN jsonb_build_object('kind','NOURA_PHOTO_PROCESSING_V1','owner_id',p_owner,'photo_id',p_photo,'version',p.version,'state',p.state);
END;$f$;

CREATE FUNCTION noura_media_private.claim_photo_upload(
 p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_expected_version integer,
 p_sha256 text,p_stored_bytes integer,p_width integer,p_height integer,p_build text,p_policy text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $f$
DECLARE p noura_progress_private.photos%ROWTYPE;j noura_media_private.photo_upload_jobs%ROWTYPE;fresh boolean:=false;
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_owner IS NULL OR p_photo IS NULL OR p_expected_version IS NULL OR p_expected_version NOT BETWEEN 1 AND 2147483646
 OR p_sha256 IS NULL OR p_sha256!~'^[0-9a-f]{64}$' OR p_stored_bytes IS NULL OR p_stored_bytes NOT BETWEEN 4 AND 5242880
 OR p_width IS NULL OR p_width NOT BETWEEN 1 AND 2048 OR p_height IS NULL OR p_height NOT BETWEEN 1 AND 2048
 OR p_build IS NULL OR p_policy IS DISTINCT FROM 'noura-photo-proposal-v01' THEN RETURN NULL; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-photo-upload:'||p_owner::text,0));
 IF NOT noura_media_private.lock_actor(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 SELECT * INTO p FROM noura_progress_private.photos WHERE id=p_photo AND owner_id=p_owner FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO j FROM noura_media_private.photo_upload_jobs WHERE photo_id=p_photo AND owner_id=p_owner FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 PERFORM 1 FROM noura_media_private.normalizer_builds WHERE build_sha256=p_build AND policy_version=p_policy AND enabled FOR SHARE;
 IF NOT FOUND OR NOT noura_media_private.actor_current(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 IF j.intent_id IS NULL THEN
  IF p.state<>'processing' OR p.version<>p_expected_version OR j.reservation_expires_at<=clock_timestamp() THEN RETURN NULL; END IF;
  UPDATE noura_media_private.photo_upload_jobs SET intent_id=gen_random_uuid(),intent_version=p_expected_version,
   content_sha256=p_sha256,stored_bytes=p_stored_bytes,width=p_width,height=p_height,
   normalizer_build_sha256=p_build,policy_version=p_policy,dispatched_at=clock_timestamp()
   WHERE photo_id=p_photo RETURNING * INTO j;
  fresh:=true;
 ELSE
  IF j.intent_version<>p_expected_version OR j.content_sha256<>p_sha256 OR j.stored_bytes<>p_stored_bytes
  OR j.width<>p_width OR j.height<>p_height OR j.normalizer_build_sha256<>p_build OR j.policy_version<>p_policy THEN RETURN NULL; END IF;
 END IF;
 IF NOT noura_media_private.actor_current(p_owner,p_session,p_exp) THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private media unavailable';
 END IF;
 -- A committed claim permits ONE dispatch. Lost response/replay never re-grants
 -- dispatch: callers retain the processing job and reconcile with readback.
 RETURN jsonb_build_object('kind','DURABLE_PROGRESS_PHOTO_UPLOAD_INTENT_V1','ownerId',p_owner,'photoId',p_photo,
  'expectedVersion',j.intent_version,'contentSha256',j.content_sha256,'storedBytes',j.stored_bytes,
  'intentId',j.intent_id,'dispatchAllowed',fresh);
END;$f$;

CREATE FUNCTION noura_media_api.reserve_progress_photo_upload(p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_day date,p_timezone text,p_preference integer) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$ SELECT noura_media_private.reserve_photo_upload(p_owner,p_session,p_exp,p_photo,p_day,p_timezone,p_preference);$f$;
CREATE FUNCTION noura_media_api.begin_progress_photo_processing(p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_expected_version integer) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$ SELECT noura_media_private.begin_photo_processing(p_owner,p_session,p_exp,p_photo,p_expected_version);$f$;
CREATE FUNCTION noura_media_api.claim_progress_photo_upload(p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_expected_version integer,p_sha256 text,p_stored_bytes integer,p_width integer,p_height integer,p_build text,p_policy text) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$ SELECT noura_media_private.claim_photo_upload(p_owner,p_session,p_exp,p_photo,p_expected_version,p_sha256,p_stored_bytes,p_width,p_height,p_build,p_policy);$f$;

-- New job path publishes only a descriptor whose dispatch intent already
-- committed. The historical publisher stays byte-identical and service-only.
CREATE FUNCTION noura_media_private.publish_photo_job(
 p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_expected_version integer,
 p_stored_bytes integer,p_width integer,p_height integer,p_sha256 text,p_normalizer_build text,p_policy text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $f$
DECLARE j noura_media_private.photo_upload_jobs%ROWTYPE;
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_owner IS NULL OR p_photo IS NULL THEN RETURN NULL; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-photo-upload:'||p_owner::text,0));
 IF NOT noura_media_private.lock_actor(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 PERFORM 1 FROM noura_progress_private.photos WHERE id=p_photo AND owner_id=p_owner FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO j FROM noura_media_private.photo_upload_jobs WHERE photo_id=p_photo AND owner_id=p_owner FOR SHARE;
 IF NOT FOUND OR j.intent_id IS NULL OR j.absence_verified_at IS NOT NULL
 OR j.intent_version IS DISTINCT FROM p_expected_version OR j.content_sha256 IS DISTINCT FROM p_sha256
 OR j.stored_bytes IS DISTINCT FROM p_stored_bytes OR j.width IS DISTINCT FROM p_width OR j.height IS DISTINCT FROM p_height
 OR j.normalizer_build_sha256 IS DISTINCT FROM p_normalizer_build OR j.policy_version IS DISTINCT FROM p_policy THEN RETURN NULL; END IF;
 RETURN noura_media_private.publish_artifact(p_owner,p_session,p_exp,p_photo,p_expected_version,p_stored_bytes,p_width,p_height,p_sha256,p_normalizer_build,p_policy);
END;$f$;
CREATE FUNCTION noura_media_api.publish_progress_photo_job_artifact(p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_expected_version integer,p_stored_bytes integer,p_width integer,p_height integer,p_sha256 text,p_normalizer_build text,p_policy text) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$ SELECT noura_media_private.publish_photo_job(p_owner,p_session,p_exp,p_photo,p_expected_version,p_stored_bytes,p_width,p_height,p_sha256,p_normalizer_build,p_policy);$f$;

REVOKE ALL ON FUNCTION noura_media_private.reserve_photo_upload(uuid,uuid,bigint,uuid,date,text,integer),
 noura_media_private.begin_photo_processing(uuid,uuid,bigint,uuid,integer),
 noura_media_private.claim_photo_upload(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text),
 noura_media_api.reserve_progress_photo_upload(uuid,uuid,bigint,uuid,date,text,integer),
 noura_media_api.begin_progress_photo_processing(uuid,uuid,bigint,uuid,integer),
 noura_media_api.claim_progress_photo_upload(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text),
 noura_media_private.publish_photo_job(uuid,uuid,bigint,uuid,integer,integer,integer,integer,text,text,text),
 noura_media_api.publish_progress_photo_job_artifact(uuid,uuid,bigint,uuid,integer,integer,integer,integer,text,text,text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION noura_media_private.reserve_photo_upload(uuid,uuid,bigint,uuid,date,text,integer),
 noura_media_private.begin_photo_processing(uuid,uuid,bigint,uuid,integer),
 noura_media_private.claim_photo_upload(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text),
 noura_media_api.reserve_progress_photo_upload(uuid,uuid,bigint,uuid,date,text,integer),
 noura_media_api.begin_progress_photo_processing(uuid,uuid,bigint,uuid,integer),
 noura_media_api.claim_progress_photo_upload(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text),
 noura_media_private.publish_photo_job(uuid,uuid,bigint,uuid,integer,integer,integer,integer,text,text,text),
 noura_media_api.publish_progress_photo_job_artifact(uuid,uuid,bigint,uuid,integer,integer,integer,integer,text,text,text)
 TO service_role;
COMMIT;
