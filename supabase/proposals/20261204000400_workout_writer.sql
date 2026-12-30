-- DRAFT / NOT APPLIED. Protected writer, no seed, no client table DML grants.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='30s';
DO $guard$
BEGIN
  IF current_user<>'postgres' OR to_regclass('noura_workout_private.workout_previews') IS NULL
    OR to_regclass('auth.sessions') IS NULL OR to_regprocedure('auth.jwt()') IS NULL
    OR NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid=to_regclass('auth.sessions') AND attname='not_after' AND NOT attisdropped AND atttypid='timestamptz'::regtype)
    OR to_regprocedure('public.read_workout_snapshot(uuid,date,date,text,uuid)') IS NULL THEN
    RAISE EXCEPTION 'Workout writer prerequisites unavailable';
  END IF;
  IF EXISTS(SELECT 1 FROM pg_namespace WHERE nspname='noura_workout_writer')
    OR EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
      WHERE n.nspname='public' AND p.proname IN('preview_workout_session','execute_workout_session','lookup_workout_receipt')) THEN
    RAISE EXCEPTION 'Writer objects already exist; reconcile first';
  END IF;
END;
$guard$;
CREATE SCHEMA noura_workout_writer AUTHORIZATION postgres;
REVOKE ALL ON SCHEMA noura_workout_writer FROM PUBLIC,anon,authenticated;

-- Helpers have NO authenticated EXECUTE. Only dispatch() below is a capability.
CREATE FUNCTION noura_workout_writer.shape(j jsonb,keys text[]) RETURNS void
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path='' AS $f$
BEGIN
  IF jsonb_typeof(j) IS DISTINCT FROM 'object'
    OR (SELECT count(*) FROM jsonb_object_keys(j))<>cardinality(keys)
    OR NOT j ?& keys THEN
    RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Invalid Workout structure';
  END IF;
END;$f$;
CREATE FUNCTION noura_workout_writer.uid_text(j jsonb) RETURNS uuid
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path='' AS $f$
DECLARE t text:=j#>>'{}'; u uuid;
BEGIN
  IF jsonb_typeof(j) IS DISTINCT FROM 'string' OR t !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' THEN
    RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Invalid Workout identifier';
  END IF;
  u:=t::uuid;
  IF u::text<>t THEN RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Invalid Workout identifier'; END IF;
  RETURN u;
EXCEPTION WHEN SQLSTATE 'WQ001' THEN
  -- Claim-shape failures are authorization failures, never known-not-applied.
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Workout authorization unavailable';
END;$f$;

-- Explicit compatibility allowlist for the two understood stored representations.
-- No migration or inference from arbitrary JSON containing a saved member.
-- v1: saved-only historical snapshot. v2: saved + SHA256 confirmation digest.
CREATE FUNCTION noura_workout_writer.receipt_format(r noura_workout_private.workout_mutation_receipts) RETURNS text
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='' AS $f$
DECLARE j jsonb:=r.canonical_envelope::jsonb; s jsonb:=r.original_response->'saved'; d jsonb; e jsonb; t jsonb; keys text[];
BEGIN
  IF r.operation<>'save_session' OR r.contract_version NOT IN('noura-workout-v1','noura-workout-v2')
    OR j->>'contract_version' IS DISTINCT FROM r.contract_version THEN
    RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Unsupported Workout receipt';
  END IF;
  IF r.contract_version='noura-workout-v1' THEN
    PERFORM noura_workout_writer.shape(r.original_response,ARRAY['saved']);
    keys:=ARRAY['entry_id','exercise_id','display_name','basis_id','side','mode','sets'];
  ELSE
    PERFORM noura_workout_writer.shape(r.original_response,ARRAY['saved','confirmation_sha256']);
    IF jsonb_typeof(r.original_response->'confirmation_sha256') IS DISTINCT FROM 'string'
      OR (r.original_response->>'confirmation_sha256') !~ '^[0-9a-f]{64}$' THEN
      RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Unsupported Workout receipt';
    END IF;
    keys:=ARRAY['entry_id','exercise_id','display_name','basis_id','side','mode','catalog_version','sets'];
  END IF;
  PERFORM noura_workout_writer.shape(s,ARRAY['owner_id','version','status','created_at','draft']);
  d:=s->'draft';
  PERFORM noura_workout_writer.shape(d,ARRAY['id','date','timezone','title','exercises']);
  IF jsonb_typeof(d->'exercises') IS DISTINCT FROM 'array' OR jsonb_array_length(d->'exercises')>50 THEN
    RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Unsupported Workout receipt';
  END IF;
  FOR e IN SELECT value FROM jsonb_array_elements(d->'exercises') LOOP
    PERFORM noura_workout_writer.shape(e,keys);
    IF jsonb_typeof(e->'sets') IS DISTINCT FROM 'array' OR jsonb_array_length(e->'sets')>100 THEN
      RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Unsupported Workout receipt';
    END IF;
    FOR t IN SELECT value FROM jsonb_array_elements(e->'sets') LOOP
      PERFORM noura_workout_writer.shape(t,ARRAY['id','kind','performed','load','reps']);
    END LOOP;
  END LOOP;
  RETURN CASE r.contract_version WHEN 'noura-workout-v1' THEN 'noura-workout-receipt-v1' ELSE 'noura-workout-receipt-v2' END;
EXCEPTION WHEN SQLSTATE 'WQ001' THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Unsupported Workout receipt';
END;$f$;
CREATE FUNCTION noura_workout_writer.warning(c text,s text,r text) RETURNS jsonb
LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path='' AS $f$
 SELECT jsonb_build_object('code',c,'scope',s,'resource_id',r);
$f$;
CREATE FUNCTION noura_workout_writer.signature(w jsonb) RETURNS text
LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path='' AS $f$
 SELECT '['||coalesce(string_agg(to_json(k)::text,',' ORDER BY k COLLATE "C"),'')||']'
 FROM (SELECT '['||to_json(x->>'scope')::text||','||to_json(x->>'resource_id')::text||','||to_json(x->>'code')::text||']' AS k
 FROM jsonb_array_elements(w) x) q;
$f$;
CREATE FUNCTION noura_workout_writer.proof(p noura_workout_private.workout_previews) RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' SET timezone='UTC' AS $f$
 SELECT jsonb_build_object('token',p.id,'owner_id',p.owner_id,'command_key',p.command_key,
   'canonical_envelope',p.canonical_envelope,'warning_signature',p.warning_signature,
   'issued_at',to_char(p.issued_at,'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
   'expires_at',to_char(p.expires_at,'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
$f$;

-- Authorization derives only from server-validated claims and live auth/profile
-- rows. SHARE locks prevent deletion/profile revocation before this txn commits.
CREATE FUNCTION noura_workout_writer.owner() RETURNS uuid
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path='' AS $f$
DECLARE u uuid:=auth.uid(); sid uuid;
BEGIN
  IF u IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Workout authorization unavailable'; END IF;
  sid:=noura_workout_writer.uid_text(auth.jwt()->'session_id');
  PERFORM 1 FROM auth.sessions WHERE id=sid AND user_id=u
    AND (not_after IS NULL OR not_after>clock_timestamp()) FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Workout authorization unavailable'; END IF;
  PERFORM 1 FROM public.profiles WHERE id=u AND onboarding_completed_at IS NOT NULL
    AND char_length(regexp_replace(nickname,'^[[:space:]]+|[[:space:]]+$','','g')) BETWEEN 2 AND 24 FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Workout authorization unavailable'; END IF;
  RETURN u;
END;$f$;

-- Called only after receipt lookup under an owner-scoped transaction lock.
-- Validates every field; locks live catalog rows until commit, never rewrites
-- confirmed labels/revision. No session/child/receipt mutation in this helper.
CREATE FUNCTION noura_workout_writer.validate(u uuid,j jsonb) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path='' SET timezone='UTC' AS $f$
#variable_conflict use_variable
DECLARE d jsonb; e jsonb; t jsonb; id uuid; eid uuid; tid uuid; target text; expected integer;
  existing public.workout_sessions%ROWTYPE; ex public.workout_exercises%ROWTYPE;
  basis public.workout_exercise_bases%ROWTYPE; day date; today date; zone text;
  all_e uuid[]:='{}'; all_t uuid[]:='{}'; per_ex jsonb:='{}'; working_ex jsonb:='{}';
  n integer:=0; performed integer:=0; working integer:=0; volume numeric:=0;
  reps integer; kg numeric; complete boolean; warnings jsonb:='[]'; pair record;
BEGIN
  PERFORM noura_workout_writer.shape(j,ARRAY['contract_version','expected_version','target_status','draft']);
  IF j->>'contract_version' IS DISTINCT FROM 'noura-workout-v2'
    OR jsonb_typeof(j->'expected_version') IS DISTINCT FROM 'number'
    OR (j->>'expected_version') !~ '^(0|[1-9][0-9]{0,9})$'
    OR (j->>'expected_version')::numeric>2147483646
    OR j->>'target_status' NOT IN('draft','completed') OR j->>'target_status' IS NULL THEN
    RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Invalid Workout contract';
  END IF;
  expected:=(j->>'expected_version')::integer;target:=j->>'target_status';d:=j->'draft';
  PERFORM noura_workout_writer.shape(d,ARRAY['id','date','timezone','title','exercises']);
  id:=noura_workout_writer.uid_text(d->'id');
  SELECT * INTO existing FROM public.workout_sessions WHERE workout_sessions.id=id FOR UPDATE;
  IF (FOUND AND (existing.owner_id<>u OR existing.version<>expected)) OR (existing.id IS NULL AND expected<>0) THEN
    RAISE EXCEPTION USING ERRCODE='WQ002',MESSAGE='Workout version conflict';
  END IF;
  zone:=d->>'timezone';
  IF jsonb_typeof(d->'timezone') IS DISTINCT FROM 'string'
    OR NOT noura_workout_preferences.valid_zone(zone)
    OR (existing.id IS NOT NULL AND existing.timezone_iana<>zone)
    OR jsonb_typeof(d->'title') IS DISTINCT FROM 'string'
    OR d->>'title'<>regexp_replace(d->>'title','^[[:space:]]+|[[:space:]]+$','','g') OR char_length(d->>'title')>160
    OR jsonb_typeof(d->'date') IS DISTINCT FROM 'string' OR (d->>'date') !~ '^\d{4}-\d{2}-\d{2}$' THEN
    RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Invalid Workout metadata';
  END IF;
  day:=(d->>'date')::date;today:=(statement_timestamp() AT TIME ZONE zone)::date;
  IF to_char(day,'YYYY-MM-DD')<>d->>'date' OR (day IS DISTINCT FROM existing.workout_date AND (day>today OR day<today-365)) THEN
    RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Workout date unavailable';
  END IF;
  IF jsonb_typeof(d->'exercises') IS DISTINCT FROM 'array' OR jsonb_array_length(d->'exercises')>50 THEN
    RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Workout entry limit';
  END IF;
  FOR e IN SELECT value FROM jsonb_array_elements(d->'exercises') LOOP
    PERFORM noura_workout_writer.shape(e,ARRAY['entry_id','exercise_id','display_name','basis_id','side','mode','catalog_version','sets']);
    eid:=noura_workout_writer.uid_text(e->'entry_id');
    IF eid=ANY(all_e) THEN RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Duplicate Workout entry'; END IF;
    all_e:=array_append(all_e,eid);
    IF jsonb_typeof(e->'exercise_id') IS DISTINCT FROM 'string' OR jsonb_typeof(e->'basis_id') IS DISTINCT FROM 'string' THEN
      RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Invalid catalog reference';
    END IF;
    SELECT * INTO ex FROM public.workout_exercises WHERE workout_exercises.id=e->>'exercise_id' FOR SHARE;
    IF NOT FOUND OR ex.retired THEN RAISE EXCEPTION USING ERRCODE='WQ002',MESSAGE='Workout catalog changed'; END IF;
    SELECT * INTO basis FROM public.workout_exercise_bases WHERE exercise_id=ex.id AND workout_exercise_bases.id=e->>'basis_id' FOR SHARE;
    IF NOT FOUND OR basis.retired OR jsonb_typeof(e->'display_name') IS DISTINCT FROM 'string'
      OR jsonb_typeof(e->'catalog_version') IS DISTINCT FROM 'string'
      OR jsonb_typeof(e->'mode') IS DISTINCT FROM 'string' OR jsonb_typeof(e->'side') IS DISTINCT FROM 'string'
      OR e->>'display_name' IS DISTINCT FROM ex.display_name
      OR e->>'catalog_version' IS DISTINCT FROM ex.catalog_version OR e->>'mode' IS DISTINCT FROM basis.load_mode
      OR e->>'side' IS NULL OR NOT (e->>'side'=ANY(basis.allowed_sides)) THEN
      RAISE EXCEPTION USING ERRCODE='WQ002',MESSAGE='Workout catalog changed';
    END IF;
    IF jsonb_typeof(e->'sets') IS DISTINCT FROM 'array' OR jsonb_array_length(e->'sets')>100 THEN
      RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Workout set limit';
    END IF;
    n:=n+jsonb_array_length(e->'sets');
    per_ex:=jsonb_set(per_ex,ARRAY[ex.id],to_jsonb(coalesce((per_ex->>ex.id)::integer,0)+jsonb_array_length(e->'sets')));
    IF n>500 OR (per_ex->>ex.id)::integer>100 THEN RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Workout set limit'; END IF;
    FOR t IN SELECT value FROM jsonb_array_elements(e->'sets') LOOP
      PERFORM noura_workout_writer.shape(t,ARRAY['id','kind','performed','load','reps']);
      tid:=noura_workout_writer.uid_text(t->'id');
      IF tid=ANY(all_t) THEN RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Duplicate Workout set'; END IF;
      all_t:=array_append(all_t,tid);
      IF jsonb_typeof(t->'performed') IS DISTINCT FROM 'boolean' OR t->>'kind' IS NULL OR t->>'kind' NOT IN('working','warmup') THEN
        RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Invalid Workout set';
      END IF;
      reps:=NULL;kg:=NULL;
      IF t->'reps'<>'null'::jsonb THEN
        IF jsonb_typeof(t->'reps') IS DISTINCT FROM 'number' OR (t->>'reps') !~ '^[1-9][0-9]{0,3}$' OR (t->>'reps')::integer>1000 THEN
          RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Invalid Workout reps';
        END IF;
        reps:=(t->>'reps')::integer;
      END IF;
      IF t->'load'<>'null'::jsonb THEN
        IF basis.load_mode='repsOnly' OR jsonb_typeof(t->'load') IS DISTINCT FROM 'string'
          OR (t->>'load') !~ '^(0|[1-9][0-9]{0,3})\.[0-9]{2}$' THEN
          RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Invalid Workout load';
        END IF;
        kg:=(t->>'load')::numeric;
        IF kg<=0 OR kg>1000 THEN RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Invalid Workout load'; END IF;
      END IF;
      complete:=reps IS NOT NULL AND (basis.load_mode='repsOnly' OR kg IS NOT NULL);
      IF target='completed' AND NOT complete THEN RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Incomplete Workout set'; END IF;
      IF kg>300 THEN warnings:=warnings||jsonb_build_array(noura_workout_writer.warning('load_high','set',tid::text)); END IF;
      IF reps>30 THEN warnings:=warnings||jsonb_build_array(noura_workout_writer.warning('reps_high','set',tid::text)); END IF;
      IF complete AND (t->>'performed')::boolean THEN
        performed:=performed+1;
        IF t->>'kind'='working' THEN
          working:=working+1;volume:=volume+coalesce(kg,0)*reps;
          working_ex:=jsonb_set(working_ex,ARRAY[ex.id],to_jsonb(coalesce((working_ex->>ex.id)::integer,0)+1));
        END IF;
      END IF;
    END LOOP;
  END LOOP;
  IF target='completed' AND performed=0 THEN RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Workout needs a performed set'; END IF;
  FOR pair IN SELECT key,value FROM jsonb_each_text(working_ex) LOOP
    IF pair.value::integer>10 THEN warnings:=warnings||jsonb_build_array(noura_workout_writer.warning('exercise_sets_high','exercise',pair.key)); END IF;
  END LOOP;
  IF working>40 THEN warnings:=warnings||jsonb_build_array(noura_workout_writer.warning('session_sets_high','session',id::text)); END IF;
  IF volume>50000 THEN warnings:=warnings||jsonb_build_array(noura_workout_writer.warning('volume_high','session',id::text)); END IF;
  RETURN warnings;
END;$f$;

CREATE FUNCTION noura_workout_writer.dispatch(p_action text,p_key uuid,p_envelope text,p_confirmation jsonb,p_nonce uuid) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $f$
#variable_conflict use_variable
DECLARE u uuid; j jsonb; d jsonb; e jsonb; t jsonb; warnings jsonb; sig text;
  challenge noura_workout_private.workout_previews%ROWTYPE;
  receipt noura_workout_private.workout_mutation_receipts%ROWTYPE;
  proof jsonb; response jsonb; saved jsonb; id uuid; entry_id uuid; pos integer; set_pos integer;
  stamp timestamptz; v integer; stale boolean:=false; no_receipt boolean:=false; stored_format text;
BEGIN
  -- Authorization failures are NOT known-not-applied: a receipt may already exist.
  u:=noura_workout_writer.owner();
  IF p_key IS NULL OR p_nonce IS NULL OR p_envelope IS NULL OR octet_length(p_envelope) NOT BETWEEN 2 AND 1048576
    OR p_action NOT IN('preview','execute','lookup') OR p_action IS NULL THEN
    RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Workout request unavailable';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('noura-workout-owner:'||u::text,0));
  IF noura_workout_writer.owner() IS DISTINCT FROM u THEN
    RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Workout authorization unavailable';
  END IF;
  j:=p_envelope::jsonb;
  SELECT * INTO receipt FROM noura_workout_private.workout_mutation_receipts WHERE owner_id=u AND command_key=p_key;
  IF FOUND THEN
    stored_format:=noura_workout_writer.receipt_format(receipt);
    IF receipt.operation<>'save_session' THEN
      RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Workout receipt unavailable';
    END IF;
    IF receipt.canonical_envelope<>p_envelope THEN
      -- The DIFFERENT submitted envelope was not applied. Preserve the existing
      -- receipt, but give a bound stale outcome for this exact submitted body.
      RETURN jsonb_build_object('protocol_version','noura-workout-write-v1','owner_id',u,'command_key',p_key,
        'canonical_envelope',p_envelope,'request_nonce',p_nonce,'outcome','rejected','known_not_applied',true,'stale',true);
    END IF;
    IF p_action='preview' THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Workout request already applied'; END IF;
    IF p_action='execute' AND receipt.contract_version<>'noura-workout-v2' THEN
      RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Workout receipt requires read-only lookup';
    END IF;
    IF p_action='execute' AND receipt.original_response->>'confirmation_sha256' IS DISTINCT FROM encode(sha256(convert_to(p_confirmation::text,'UTF8')),'hex') THEN
      RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Workout receipt proof unavailable';
    END IF;
    response:=jsonb_build_object('outcome','applied','saved',receipt.original_response->'saved','replayed',true,
      'receipt_format',stored_format,'receipt_contract_version',receipt.contract_version);
  ELSE
    no_receipt:=true;
    IF p_action='lookup' THEN
      -- Absent legacy receipt never authorizes resending, clearing or migration.
      response:=jsonb_build_object('outcome','absent');
    ELSE
      SELECT * INTO challenge FROM noura_workout_private.workout_previews WHERE owner_id=u AND command_key=p_key;
      IF p_action='execute' THEN
        IF challenge.id IS NULL OR challenge.canonical_envelope<>p_envelope
          OR noura_workout_writer.proof(challenge) IS DISTINCT FROM p_confirmation THEN
          RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Workout confirmation unavailable';
        END IF;
        IF challenge.expires_at<=clock_timestamp() THEN RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Workout confirmation expired'; END IF;
      END IF;
      warnings:=noura_workout_writer.validate(u,j);sig:=noura_workout_writer.signature(warnings);
      -- Catalog/session validation can wait on row locks. Time passage is not
      -- prevented by SHARE locks: reauthorize after those waits before metadata.
      IF noura_workout_writer.owner() IS DISTINCT FROM u THEN
        RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Workout authorization unavailable';
      END IF;
      IF p_action='preview' THEN
        IF challenge.id IS NOT NULL AND (challenge.canonical_envelope<>p_envelope OR challenge.warning_signature<>sig OR challenge.expires_at<=clock_timestamp()) THEN
          RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Workout preview key unavailable';
        END IF;
        IF challenge.id IS NULL THEN
          stamp:=date_trunc('milliseconds',clock_timestamp());
          INSERT INTO noura_workout_private.workout_previews(owner_id,command_key,contract_version,canonical_envelope,warning_signature,issued_at,expires_at)
            VALUES(u,p_key,'noura-workout-v2',p_envelope,sig,stamp,stamp+interval '5 minutes') RETURNING * INTO challenge;
        END IF;
        response:=jsonb_build_object('outcome','preview','confirmation',noura_workout_writer.proof(challenge),'warnings',warnings);
      ELSE
        IF challenge.expires_at<=clock_timestamp() THEN RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Workout confirmation expired'; END IF;
        IF sig<>challenge.warning_signature THEN RAISE EXCEPTION USING ERRCODE='WQ001',MESSAGE='Workout warning set changed'; END IF;
        d:=j->'draft';id:=(d->>'id')::uuid;
        v:=(j->>'expected_version')::integer+1;
        -- Last authorization check immediately before starting business DML;
        -- this does NOT assert that COMMIT completes before the deadline.
        IF noura_workout_writer.owner() IS DISTINCT FROM u THEN
          RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Workout authorization unavailable';
        END IF;
        stamp:=clock_timestamp();
        IF v=1 THEN
          INSERT INTO public.workout_sessions(id,owner_id,workout_date,timezone_iana,title,status,version,created_at,updated_at)
            VALUES(id,u,(d->>'date')::date,d->>'timezone',d->>'title',j->>'target_status',v,stamp,stamp);
        ELSE
          UPDATE public.workout_sessions SET workout_date=(d->>'date')::date,title=d->>'title',status=j->>'target_status',version=v,updated_at=stamp
            WHERE workout_sessions.id=id AND owner_id=u AND version=v-1;
          IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='WQ002',MESSAGE='Workout version conflict'; END IF;
          DELETE FROM public.workout_session_exercises WHERE session_id=id AND owner_id=u;
        END IF;
        pos:=0;
        FOR e IN SELECT value FROM jsonb_array_elements(d->'exercises') LOOP
          entry_id:=(e->>'entry_id')::uuid;
          INSERT INTO public.workout_session_exercises(id,owner_id,session_id,exercise_id,basis_id,display_name_snapshot,catalog_version_snapshot,load_mode_snapshot,side,position)
            VALUES(entry_id,u,id,e->>'exercise_id',e->>'basis_id',e->>'display_name',e->>'catalog_version',e->>'mode',e->>'side',pos);
          set_pos:=0;
          FOR t IN SELECT value FROM jsonb_array_elements(e->'sets') LOOP
            INSERT INTO public.workout_sets(id,owner_id,session_id,entry_id,load_mode,kind,performed,load_kg,reps,position)
              VALUES((t->>'id')::uuid,u,id,entry_id,e->>'mode',t->>'kind',(t->>'performed')::boolean,(t->>'load')::numeric,(t->>'reps')::integer,set_pos);
            set_pos:=set_pos+1;
          END LOOP;
          pos:=pos+1;
        END LOOP;
        -- The protected read serializes exact stored audit/snapshots after DML.
        saved:=public.read_workout_snapshot(id,NULL,NULL,NULL,p_nonce)#>'{sessions,0}';
        IF saved IS NULL THEN RAISE EXCEPTION 'Workout receipt unavailable'; END IF;
        INSERT INTO noura_workout_private.workout_mutation_receipts(owner_id,command_key,operation,contract_version,canonical_envelope,original_response)
          VALUES(u,p_key,'save_session','noura-workout-v2',p_envelope,jsonb_build_object('saved',saved,'confirmation_sha256',encode(sha256(convert_to(p_confirmation::text,'UTF8')),'hex'))) RETURNING * INTO receipt;
        stored_format:=noura_workout_writer.receipt_format(receipt);
        response:=jsonb_build_object('outcome','applied','saved',saved,'replayed',false,
          'receipt_format',stored_format,'receipt_contract_version',receipt.contract_version);
      END IF;
    END IF;
  END IF;
  RETURN response||jsonb_build_object('protocol_version','noura-workout-write-v1','owner_id',u,'command_key',p_key,
    'canonical_envelope',p_envelope,'request_nonce',p_nonce);
EXCEPTION WHEN SQLSTATE 'WQ001' OR SQLSTATE 'WQ002' THEN
  -- PostgreSQL subtransaction rolls back ALL effects in this block, including
  -- challenge/business/receipt writes, before emitting a typed rejection.
  -- Invalid auth/session claims must never be converted into this safe outcome.
  IF u IS NULL OR NOT no_receipt THEN RAISE; END IF;
  stale:=(SQLSTATE='WQ002');
  RETURN jsonb_build_object('protocol_version','noura-workout-write-v1','owner_id',u,'command_key',p_key,
    'canonical_envelope',p_envelope,'request_nonce',p_nonce,'outcome','rejected','known_not_applied',true,'stale',stale);
END;$f$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA noura_workout_writer FROM PUBLIC,anon,authenticated;
GRANT USAGE ON SCHEMA noura_workout_writer TO authenticated;
GRANT EXECUTE ON FUNCTION noura_workout_writer.dispatch(text,uuid,text,jsonb,uuid) TO authenticated;
-- dispatch validates action/auth itself, including direct database calls.
CREATE FUNCTION public.preview_workout_session(p_command_key uuid,p_canonical_envelope text,p_request_nonce uuid) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$
 SELECT noura_workout_writer.dispatch('preview',p_command_key,p_canonical_envelope,NULL,p_request_nonce);$f$;
CREATE FUNCTION public.execute_workout_session(p_command_key uuid,p_canonical_envelope text,p_confirmation jsonb,p_request_nonce uuid) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$
 SELECT noura_workout_writer.dispatch('execute',p_command_key,p_canonical_envelope,p_confirmation,p_request_nonce);$f$;
CREATE FUNCTION public.lookup_workout_receipt(p_command_key uuid,p_canonical_envelope text,p_request_nonce uuid) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$
 SELECT noura_workout_writer.dispatch('lookup',p_command_key,p_canonical_envelope,NULL,p_request_nonce);$f$;
REVOKE ALL ON FUNCTION public.preview_workout_session(uuid,text,uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.execute_workout_session(uuid,text,jsonb,uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.lookup_workout_receipt(uuid,text,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.preview_workout_session(uuid,text,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.execute_workout_session(uuid,text,jsonb,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.lookup_workout_receipt(uuid,text,uuid) TO authenticated;
COMMIT;
