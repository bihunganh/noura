-- OFFLINE PROPOSAL, NOT APPLIED TO DEV. Additive post-D2 authority only.
-- No password, LOGIN activation, RLS weakening, Storage or user fixture.
BEGIN;
SET LOCAL search_path='';
DO $guard$
BEGIN
 IF current_user<>'postgres'
 OR to_regclass('noura_media_private.photo_erasure_jobs') IS NULL
 OR EXISTS(SELECT 1 FROM noura_media_private.runtime_config WHERE enabled)
 OR EXISTS(SELECT 1 FROM pg_roles WHERE rolname IN ('noura_media_gateway_runtime','noura_media_erasure_runtime'))
 OR to_regclass('noura_media_private.host_admission_leases') IS NOT NULL
 OR encode(sha256(convert_to((SELECT prosrc FROM pg_proc WHERE oid='noura_media_private.require_service()'::regprocedure),'UTF8')),'hex')
    IS DISTINCT FROM 'b4e4ece69fa2bc7c115eb4c87504cb522e9da113a64f71aae12881d9981eae1b'
 THEN RAISE EXCEPTION 'Media host authority prerequisite mismatch'; END IF;
END;$guard$;

CREATE ROLE noura_media_gateway_runtime NOLOGIN NOINHERIT NOBYPASSRLS NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION CONNECTION LIMIT 4;
CREATE ROLE noura_media_erasure_runtime NOLOGIN NOINHERIT NOBYPASSRLS NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION CONNECTION LIMIT 1;
GRANT CONNECT ON DATABASE postgres TO noura_media_gateway_runtime,noura_media_erasure_runtime;
GRANT USAGE ON SCHEMA noura_media_api TO noura_media_gateway_runtime,noura_media_erasure_runtime;
-- NO membership in service_role/postgres or private table privileges.
-- Six EXISTING SECURITY INVOKER API wrappers need exact helper execution.
-- USAGE is NOT table access or Data API exposure; do not convert the wrappers
-- to SECURITY DEFINER just to avoid these explicit, auditable privileges.
GRANT USAGE ON SCHEMA noura_media_private TO noura_media_gateway_runtime;
GRANT EXECUTE ON FUNCTION
 noura_media_private.authorize_read(uuid,uuid,bigint,uuid,integer,uuid,text,uuid),
 noura_media_private.mint_grant(uuid,uuid,bigint,uuid,integer,uuid,text,uuid),
 noura_media_private.reserve_photo_upload(uuid,uuid,bigint,uuid,date,text,integer),
 noura_media_private.begin_photo_processing(uuid,uuid,bigint,uuid,integer),
 noura_media_private.publish_photo_job(uuid,uuid,bigint,uuid,integer,integer,integer,integer,text,text,text),
 noura_media_private.lookup_photo_upload(uuid,uuid,bigint,uuid)
 TO noura_media_gateway_runtime;

CREATE OR REPLACE FUNCTION noura_media_private.require_service() RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path='' AS $f$
BEGIN
 IF current_setting('role',true) NOT IN ('service_role','noura_media_gateway_runtime','noura_media_erasure_runtime')
 OR current_setting('role',true) IS NULL THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private media unavailable';
 END IF;
 PERFORM 1 FROM noura_media_private.runtime_config WHERE singleton AND enabled FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private media unavailable'; END IF;
END;$f$;

GRANT EXECUTE ON FUNCTION
 noura_media_api.authorize_progress_media_read_v01(uuid,uuid,bigint,uuid,integer,uuid,text,uuid),
 noura_media_api.mint_progress_media_grant_v01(uuid,uuid,bigint,uuid,integer,uuid,text,uuid),
 noura_media_api.reserve_progress_photo_upload(uuid,uuid,bigint,uuid,date,text,integer),
 noura_media_api.begin_progress_photo_processing(uuid,uuid,bigint,uuid,integer),
 noura_media_api.claim_progress_photo_upload_fenced(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text),
 noura_media_api.acknowledge_progress_photo_writer(uuid,uuid,uuid),
 noura_media_api.publish_progress_photo_job_artifact(uuid,uuid,bigint,uuid,integer,integer,integer,integer,text,text,text),
 noura_media_api.lookup_progress_photo_upload(uuid,uuid,bigint,uuid),
 noura_media_api.request_progress_photo_erasure(uuid,uuid,bigint,uuid,integer,uuid,boolean),
 noura_media_api.lookup_progress_photo_erasure_for_actor(uuid,uuid,bigint,uuid,integer,uuid)
 TO noura_media_gateway_runtime;
GRANT EXECUTE ON FUNCTION
 noura_media_api.lookup_progress_photo_erasure(uuid,uuid,uuid),
 noura_media_api.claim_progress_photo_erasure(uuid,uuid,uuid,uuid),
 noura_media_api.complete_progress_photo_erasure(uuid,uuid,uuid,uuid,uuid)
 TO noura_media_erasure_runtime;

CREATE TABLE noura_media_private.host_admission_leases (
 lease_id uuid PRIMARY KEY,
 owner_id uuid NOT NULL REFERENCES public.profiles(id),
 runtime_role name NOT NULL CHECK(runtime_role IN ('noura_media_gateway_runtime','noura_media_erasure_runtime')),
 normalizing boolean NOT NULL,
 expires_at timestamptz NOT NULL
);
CREATE INDEX host_admission_owner_idx ON noura_media_private.host_admission_leases(owner_id,expires_at);
CREATE TABLE noura_media_private.host_admission_rates (
 owner_id uuid PRIMARY KEY REFERENCES public.profiles(id),
 window_started_at timestamptz NOT NULL,
 used integer NOT NULL CHECK(used BETWEEN 1 AND 12)
);
ALTER TABLE noura_media_private.host_admission_leases ENABLE ROW LEVEL SECURITY;
ALTER TABLE noura_media_private.host_admission_rates ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON noura_media_private.host_admission_leases,noura_media_private.host_admission_rates
 FROM PUBLIC,anon,authenticated,service_role,noura_media_gateway_runtime,noura_media_erasure_runtime;

CREATE FUNCTION noura_media_api.admit_progress_media_host(
 p_lease uuid,p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_command uuid,p_worker boolean,p_normalize boolean
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
DECLARE r text:=current_setting('role',true); stamp timestamptz; n integer;
BEGIN
 IF r IS NULL OR r NOT IN ('noura_media_gateway_runtime','noura_media_erasure_runtime')
 OR p_worker IS DISTINCT FROM (r='noura_media_erasure_runtime') THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private media unavailable';
 END IF;
 PERFORM noura_media_private.require_service();
 IF p_lease IS NULL OR p_owner IS NULL OR p_normalize IS NULL THEN RETURN NULL; END IF;
 IF p_worker THEN
  IF p_session IS NOT NULL OR p_exp IS NOT NULL OR p_normalize
  OR noura_media_api.lookup_progress_photo_erasure(p_owner,p_photo,p_command) IS NULL THEN RETURN NULL; END IF;
 ELSE
  IF p_photo IS NOT NULL OR p_command IS NOT NULL
  OR NOT noura_media_private.lock_actor(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-media-host-admission-v1',0));
 -- All time/actor checks follow waits. No lease or rate expiry ACKs a writer.
 IF NOT p_worker AND NOT noura_media_private.actor_current(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 stamp:=clock_timestamp();
 DELETE FROM noura_media_private.host_admission_leases WHERE expires_at<=stamp;
 DELETE FROM noura_media_private.host_admission_rates WHERE window_started_at<=stamp-interval '1 hour';
 IF EXISTS(SELECT 1 FROM noura_media_private.host_admission_leases WHERE lease_id=p_lease)
 OR (SELECT count(*) FROM noura_media_private.host_admission_leases)>=4
 OR (SELECT count(*) FROM noura_media_private.host_admission_leases WHERE owner_id=p_owner)>=2
 OR (p_normalize AND EXISTS(SELECT 1 FROM noura_media_private.host_admission_leases WHERE normalizing))
 THEN RETURN NULL; END IF;
 SELECT used INTO n FROM noura_media_private.host_admission_rates
 WHERE owner_id=p_owner AND window_started_at>stamp-interval '1 minute';
 IF FOUND AND n>=12 THEN RETURN NULL; END IF;
 INSERT INTO noura_media_private.host_admission_rates(owner_id,window_started_at,used)
 VALUES(p_owner,stamp,1) ON CONFLICT(owner_id) DO UPDATE SET
 window_started_at=CASE WHEN host_admission_rates.window_started_at<=stamp-interval '1 minute' THEN stamp ELSE host_admission_rates.window_started_at END,
 used=CASE WHEN host_admission_rates.window_started_at<=stamp-interval '1 minute' THEN 1 ELSE host_admission_rates.used+1 END;
 INSERT INTO noura_media_private.host_admission_leases VALUES(p_lease,p_owner,r::name,p_normalize,stamp+interval '15 seconds');
 RETURN jsonb_build_object('kind','NOURA_MEDIA_HOST_PERMIT_V1','lease_id',p_lease,'owner_id',p_owner,'remaining_ms',15000);
END;$f$;

CREATE FUNCTION noura_media_api.release_progress_media_host(p_lease uuid) RETURNS boolean
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
DECLARE r text:=current_setting('role',true);
BEGIN
 IF r IS NULL OR r NOT IN ('noura_media_gateway_runtime','noura_media_erasure_runtime') THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private media unavailable'; END IF;
 -- Cleanup remains possible when runtime is closed; cannot delete other role's lease.
 DELETE FROM noura_media_private.host_admission_leases WHERE lease_id=p_lease AND runtime_role=r::name;
 RETURN FOUND;
END;$f$;

CREATE INDEX photo_erasure_jobs_host_scan_idx ON noura_media_private.photo_erasure_jobs(requested_at,photo_id)
 WHERE absence_verified_at IS NULL;
CREATE FUNCTION noura_media_api.scan_progress_photo_erasure_jobs(p_after_time timestamptz,p_after_photo uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
DECLARE result jsonb;
BEGIN
 IF current_setting('role',true) IS DISTINCT FROM 'noura_media_erasure_runtime' THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private media unavailable'; END IF;
 PERFORM noura_media_private.require_service();
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 16 OR (p_after_time IS NULL)<>(p_after_photo IS NULL) THEN
  RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Private media unavailable'; END IF;
 SELECT coalesce(jsonb_agg(to_jsonb(j) ORDER BY requested_at,photo_id),'[]'::jsonb) INTO result FROM (
  SELECT e.owner_id,e.photo_id,e.command_id,e.requested_at
  FROM noura_media_private.photo_erasure_jobs e JOIN noura_progress_private.photos p
  ON p.id=e.photo_id AND p.owner_id=e.owner_id
  WHERE p.state='delete_pending' AND e.absence_verified_at IS NULL
  AND (p_after_time IS NULL OR (e.requested_at,e.photo_id)>(p_after_time,p_after_photo))
  ORDER BY e.requested_at,e.photo_id LIMIT p_limit
 ) j;
 RETURN result;
END;$f$;

REVOKE ALL ON FUNCTION noura_media_api.admit_progress_media_host(uuid,uuid,uuid,bigint,uuid,uuid,boolean,boolean),
 noura_media_api.release_progress_media_host(uuid),noura_media_api.scan_progress_photo_erasure_jobs(timestamptz,uuid,integer)
 FROM PUBLIC,anon,authenticated,service_role,noura_media_gateway_runtime,noura_media_erasure_runtime;
GRANT EXECUTE ON FUNCTION noura_media_api.admit_progress_media_host(uuid,uuid,uuid,bigint,uuid,uuid,boolean,boolean),
 noura_media_api.release_progress_media_host(uuid) TO noura_media_gateway_runtime,noura_media_erasure_runtime;
GRANT EXECUTE ON FUNCTION noura_media_api.scan_progress_photo_erasure_jobs(timestamptz,uuid,integer) TO noura_media_erasure_runtime;
DO $post$
BEGIN
 IF EXISTS(SELECT 1 FROM noura_media_private.runtime_config WHERE enabled)
 OR EXISTS(SELECT 1 FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.member
           WHERE r.rolname IN ('noura_media_gateway_runtime','noura_media_erasure_runtime'))
 OR EXISTS(SELECT 1 FROM pg_roles WHERE rolname IN ('noura_media_gateway_runtime','noura_media_erasure_runtime')
           AND (rolcanlogin OR rolsuper OR rolinherit OR rolbypassrls OR rolcreatedb OR rolcreaterole OR rolreplication))
 THEN RAISE EXCEPTION 'Media host authority postguard mismatch'; END IF;
END;$post$;
COMMIT;
