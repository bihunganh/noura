-- DRAFT / NOT APPLIED. Read-only, single-statement snapshot; no seed or writes.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='30s';
DO $guard$
BEGIN
  IF current_user <> 'postgres' OR to_regclass('public.workout_sets') IS NULL
     OR to_regprocedure('noura_workout_preferences.valid_zone(text)') IS NULL THEN
    RAISE EXCEPTION 'Workout read prerequisites unavailable';
  END IF;
  IF to_regprocedure('public.read_workout_snapshot(uuid,date,date,text,uuid)') IS NOT NULL
     OR to_regprocedure('public.read_workout_timezone_options()') IS NOT NULL THEN
    RAISE EXCEPTION 'Workout read objects already exist; reconcile first';
  END IF;
END;
$guard$;

CREATE FUNCTION public.read_workout_snapshot(p_session_id uuid,p_from date,p_to date,
  p_exercise_id text,p_request_nonce uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='' SET timezone='UTC'
AS $fn$
DECLARE v_owner uuid:=auth.uid(); v_count integer; v_rows jsonb;
BEGIN
  IF v_owner IS NULL THEN RAISE EXCEPTION USING ERRCODE='28000',MESSAGE='Authentication required'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=v_owner
    AND p.onboarding_completed_at IS NOT NULL AND char_length(pg_catalog.regexp_replace(p.nickname,'^[[:space:]]+|[[:space:]]+$','','g')) BETWEEN 2 AND 24) THEN
    RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Complete profile required';
  END IF;
  IF p_request_nonce IS NULL OR (p_from IS NULL)<>(p_to IS NULL)
    OR p_from>p_to OR (p_from IS NOT NULL AND (NOT isfinite(p_from) OR NOT isfinite(p_to)))
    OR (p_exercise_id IS NOT NULL AND (p_exercise_id<>btrim(p_exercise_id) OR char_length(p_exercise_id) NOT BETWEEN 1 AND 160))
    OR (p_session_id IS NOT NULL AND (p_from IS NOT NULL OR p_exercise_id IS NOT NULL)) THEN
    RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Invalid Workout read scope';
  END IF;
  -- All rows, counts and children share ONE SQL statement MVCC snapshot.
  -- No PostgREST max-rows truncation inside JSON aggregation. At >1000 sessions
  -- fail completely; never publish a misleading first-page PR/volume total.
  WITH selected AS MATERIALIZED (
    SELECT s.* FROM public.workout_sessions s
    WHERE s.owner_id=v_owner
      AND ((p_session_id IS NOT NULL AND s.id=p_session_id)
        OR (p_session_id IS NULL AND s.status='completed'
          AND (p_from IS NULL OR s.workout_date BETWEEN p_from AND p_to)
          AND (p_exercise_id IS NULL OR EXISTS(SELECT 1 FROM public.workout_session_exercises e
            WHERE e.owner_id=v_owner AND e.session_id=s.id AND e.exercise_id=p_exercise_id))))
    ORDER BY s.workout_date DESC,s.created_at DESC,s.id ASC LIMIT 1001
  ), counted AS (SELECT count(*)::integer n FROM selected)
  SELECT c.n,CASE WHEN c.n<=1000 THEN (
    SELECT coalesce(jsonb_agg(jsonb_build_object(
      'owner_id',s.owner_id,'version',s.version,'status',s.status,'created_at',s.created_at,
      'draft',jsonb_build_object('id',s.id,'date',s.workout_date,'timezone',s.timezone_iana,
        'title',s.title,'exercises',(
          SELECT coalesce(jsonb_agg(jsonb_build_object('entry_id',e.id,'exercise_id',e.exercise_id,
            'display_name',e.display_name_snapshot,'basis_id',e.basis_id,'side',e.side,
            'mode',e.load_mode_snapshot,'catalog_version',e.catalog_version_snapshot,
            'sets',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',t.id,'kind',t.kind,
              'performed',t.performed,'load',t.load_kg::text,'reps',t.reps) ORDER BY t.position),'[]'::jsonb)
              FROM public.workout_sets t WHERE t.owner_id=v_owner AND t.session_id=s.id AND t.entry_id=e.id)
          ) ORDER BY e.position),'[]'::jsonb)
          FROM public.workout_session_exercises e WHERE e.owner_id=v_owner AND e.session_id=s.id))
      ) ORDER BY s.workout_date DESC,s.created_at DESC,s.id ASC),'[]'::jsonb) FROM selected s
    ) ELSE NULL END INTO v_count,v_rows FROM counted c;
  IF v_count>1000 THEN RAISE EXCEPTION USING ERRCODE='54000',MESSAGE='Narrow Workout history scope'; END IF;
  RETURN jsonb_build_object('protocol_version','noura-workout-read-v1','owner_id',v_owner,
    'request_nonce',p_request_nonce,'session_id',p_session_id,
    'scope',jsonb_build_object('status','completed','from',p_from,'to',p_to,'exercise_id',p_exercise_id),
    'total_sessions',v_count,'sessions',v_rows);
END;
$fn$;

CREATE FUNCTION public.read_workout_timezone_options() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=''
AS $fn$
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION USING ERRCODE='28000',MESSAGE='Authentication required'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=auth.uid()
    AND p.onboarding_completed_at IS NOT NULL AND char_length(pg_catalog.regexp_replace(p.nickname,'^[[:space:]]+|[[:space:]]+$','','g')) BETWEEN 2 AND 24) THEN
    RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Complete profile required';
  END IF;
  RETURN jsonb_build_object('protocol_version','noura-workout-zones-v1','owner_id',auth.uid(),
    'zones',(SELECT jsonb_agg(name ORDER BY name) FROM pg_catalog.pg_timezone_names
      WHERE (name='UTC' OR position('/' IN name)>0) AND name NOT LIKE 'posix/%' AND name NOT LIKE 'right/%'));
END;
$fn$;
REVOKE ALL ON FUNCTION public.read_workout_snapshot(uuid,date,date,text,uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.read_workout_timezone_options() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.read_workout_snapshot(uuid,date,date,text,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.read_workout_timezone_options() TO authenticated;
COMMIT;
