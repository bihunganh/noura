-- LOCAL PROPOSAL ONLY. Independent of the 66 public exercise additions.
-- Requires explicit DEV approval plus owner A/B and account-deletion checks.
-- Preserve all M2 public IDs, snapshots, summary functions and receipts.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='30s';
SET LOCAL search_path=pg_catalog;
DO $guard$
BEGIN
  IF current_user <> 'postgres' OR
     to_regprocedure('noura_workout_writer.validate(uuid,jsonb)') IS NULL OR
     to_regprocedure('noura_workout_writer.owner()') IS NULL OR
     to_regprocedure('noura_workout_writer.dispatch(text,uuid,text,jsonb,uuid)') IS NULL OR
     EXISTS (
       SELECT 1 FROM pg_class c
       WHERE c.oid IN ('public.workout_exercises'::regclass,
                       'public.workout_exercise_bases'::regclass,
                       'public.workout_session_exercises'::regclass,
                       'public.workout_sessions'::regclass,
                       'public.workout_sets'::regclass)
         AND (NOT c.relrowsecurity
              OR has_any_column_privilege('anon', c.oid, 'SELECT,INSERT,UPDATE')
              OR has_any_column_privilege('authenticated', c.oid, 'INSERT,UPDATE')
              OR has_table_privilege('anon', c.oid, 'DELETE,TRUNCATE')
              OR has_table_privilege('authenticated', c.oid, 'DELETE,TRUNCATE'))
     ) OR
     EXISTS (SELECT 1 FROM public.workout_exercises WHERE id LIKE 'noura-personal-%') THEN
    RAISE EXCEPTION 'Review M2 deployment and existing rows first';
  END IF;
END;
$guard$;
ALTER TABLE public.workout_exercises ADD COLUMN personal_owner uuid
  REFERENCES public.profiles(id) ON DELETE CASCADE,
  ADD CONSTRAINT m6_workout_personal_namespace CHECK (
    (personal_owner IS NOT NULL) = (id LIKE 'noura-personal-%'));
CREATE UNIQUE INDEX m6_workout_personal_name ON public.workout_exercises
  (personal_owner, lower(display_name)) WHERE personal_owner IS NOT NULL;
-- Only the existing profile cascade can discard a private basis. When the
-- parent is gone, its sessions are cascading too. Entry deletion can be
-- queued behind exercise deletion, so drain the same owner's matching
-- entries before removing their restricted basis. Shared rows never match.
CREATE FUNCTION noura_workout_writer.m6_profile_personal_cleanup() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
BEGIN
  IF OLD.personal_owner IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.profiles p WHERE p.id=OLD.personal_owner
  ) THEN
    DELETE FROM public.workout_session_exercises
      WHERE owner_id=OLD.personal_owner AND exercise_id=OLD.id;
    DELETE FROM public.workout_exercise_bases WHERE exercise_id=OLD.id;
  END IF;
  RETURN OLD;
END;
$fn$;
REVOKE ALL ON FUNCTION noura_workout_writer.m6_profile_personal_cleanup()
  FROM PUBLIC,anon,authenticated;
CREATE TRIGGER m6_profile_personal_cleanup BEFORE DELETE ON public.workout_exercises
  FOR EACH ROW WHEN (OLD.personal_owner IS NOT NULL)
  EXECUTE FUNCTION noura_workout_writer.m6_profile_personal_cleanup();

-- Restrictive gates work in combination with existing enabled M2 SELECT policies.
CREATE POLICY m6_personal_exercise_owner ON public.workout_exercises AS RESTRICTIVE
  FOR SELECT TO PUBLIC USING (personal_owner IS NULL OR personal_owner=(SELECT auth.uid()));
CREATE POLICY m6_personal_basis_owner ON public.workout_exercise_bases AS RESTRICTIVE
  FOR SELECT TO PUBLIC USING (EXISTS (
    SELECT 1 FROM public.workout_exercises e WHERE e.id=exercise_id
      AND (e.personal_owner IS NULL OR e.personal_owner=(SELECT auth.uid()))));

-- M2 dispatch is a definer function. Do not rely only on SELECT RLS.
ALTER FUNCTION noura_workout_writer.validate(uuid,jsonb) RENAME TO validate_before_personal_m6;
REVOKE ALL ON FUNCTION noura_workout_writer.validate_before_personal_m6(uuid,jsonb)
  FROM PUBLIC,anon,authenticated;
CREATE FUNCTION noura_workout_writer.validate(u uuid,j jsonb) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path='' SET timezone='UTC' AS $fn$
BEGIN
  IF jsonb_typeof(j#>'{draft,exercises}')='array' THEN
    IF EXISTS (
      SELECT 1 FROM jsonb_array_elements(j#>'{draft,exercises}') input(item)
      WHERE input.item->>'exercise_id' LIKE 'noura-personal-%'
      AND NOT EXISTS (
        SELECT 1 FROM public.workout_exercises e
        WHERE e.id=input.item->>'exercise_id' AND e.personal_owner=u AND NOT e.retired
      )
    ) THEN
      RAISE EXCEPTION USING ERRCODE='WQ002', MESSAGE='Workout catalog changed';
    END IF;
  END IF;
  RETURN noura_workout_writer.validate_before_personal_m6(u,j);
END;
$fn$;
REVOKE ALL ON FUNCTION noura_workout_writer.validate(uuid,jsonb) FROM PUBLIC,anon,authenticated;

-- Also apply the ownership condition at persistence, including non-editor callers.
CREATE FUNCTION noura_workout_writer.m6_check_personal_entry() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $fn$
BEGIN
  IF NEW.exercise_id LIKE 'noura-personal-%' AND NOT EXISTS (
    SELECT 1 FROM public.workout_exercises e
    WHERE e.id=NEW.exercise_id AND e.personal_owner=NEW.owner_id
  ) THEN RAISE EXCEPTION USING ERRCODE='WQ002',MESSAGE='Workout catalog changed'; END IF;
  RETURN NEW;
END;
$fn$;
REVOKE ALL ON FUNCTION noura_workout_writer.m6_check_personal_entry() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER m6_guard_workout_owner BEFORE INSERT OR UPDATE OF owner_id,exercise_id
  ON public.workout_session_exercises FOR EACH ROW
  EXECUTE FUNCTION noura_workout_writer.m6_check_personal_entry();

-- Same owner, same name and same definition resolves to the same ID after a lost response.
-- There is no RPC to make a personal exercise public or change a previous snapshot.
CREATE FUNCTION public.m6_create_workout_exercise(p_name text,p_group text,p_basis text)
RETURNS text LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $fn$
DECLARE u uuid; k text; ver text; existing public.workout_exercises%ROWTYPE; rule record;
BEGIN
  u:=noura_workout_writer.owner();
  IF p_name IS NULL OR p_name<>btrim(p_name) OR char_length(p_name) NOT BETWEEN 1 AND 70
      OR p_name ~ '[[:cntrl:]]' OR p_name !~ '[^[:space:]]'
      OR p_group IS NULL OR p_group NOT IN ('Ngực','Lưng','Vai','Tay trước','Tay sau','Chân','Mông','Bụng','Khác')
  THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Invalid exercise'; END IF;
  SELECT * INTO rule FROM (VALUES
    ('barbell-total-kg-v1','Tổng thanh đòn và bánh tạ (kg)','externalTotal',ARRAY['bilateral']::text[]),
    ('dumbbell-one-side-kg-v1','Tạ đơn của bên đang ghi (kg)','externalTotal',ARRAY['left','right']::text[]),
    ('bodyweight-reps-v1','Chỉ số lần; không quy đổi cân nặng','repsOnly',ARRAY['bilateral']::text[]),
    ('dumbbell-pair-total-kg-v1','Tổng kg của hai tạ dùng cùng lúc trong một lần','externalTotal',ARRAY['bilateral']::text[]),
    ('dumbbell-single-kg-v1','Số kg của một tạ dùng chung cho hai tay','externalTotal',ARRAY['bilateral']::text[]),
    ('cable-stack-kg-v1','Mức kg chọn trên một chồng tạ cáp','externalTotal',ARRAY['bilateral']::text[]),
    ('cable-stack-side-kg-v1','Mức kg trên máy cáp của bên đang ghi','externalTotal',ARRAY['left','right']::text[]),
    ('machine-stack-kg-v1','Mức kg trên máy có một chồng tạ','externalTotal',ARRAY['bilateral']::text[]),
    ('bodyweight-side-reps-v1','Chỉ số lần của bên đang ghi, không nhập kg','repsOnly',ARRAY['left','right']::text[])
  ) allowed(id,label,mode,sides) WHERE allowed.id=p_basis;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Unsupported equipment'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('noura-workout-owner:'||u::text,0));
  IF noura_workout_writer.owner() IS DISTINCT FROM u THEN
    RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Workout unavailable';
  END IF;
  ver:='noura-personal-v1.'||p_group;
  SELECT * INTO existing FROM public.workout_exercises e
    WHERE e.personal_owner=u AND lower(e.display_name)=lower(p_name) FOR SHARE;
  IF FOUND THEN
    IF existing.display_name=p_name AND existing.catalog_version=ver AND NOT existing.retired AND EXISTS (
        SELECT 1 FROM public.workout_exercise_bases b WHERE b.exercise_id=existing.id
        AND b.id=p_basis AND b.basis_label=rule.label AND b.load_mode=rule.mode AND b.allowed_sides=rule.sides AND NOT b.retired
      ) THEN RETURN existing.id; END IF;
    RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Exercise name already in use';
  END IF;
  IF (SELECT count(*) FROM public.workout_exercise_bases b
      JOIN public.workout_exercises e ON e.id=b.exercise_id
      WHERE (e.personal_owner IS NULL OR e.personal_owner=u)
        AND NOT e.retired AND NOT b.retired) >= 1000 THEN
    RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Catalog size limit';
  END IF;
  k:='noura-personal-'||gen_random_uuid()::text;
  INSERT INTO public.workout_exercises(id,display_name,catalog_version,personal_owner)
    VALUES(k,p_name,ver,u);
  INSERT INTO public.workout_exercise_bases(exercise_id,id,basis_label,load_mode,allowed_sides)
    VALUES(k,p_basis,rule.label,rule.mode,rule.sides);
  IF noura_workout_writer.owner() IS DISTINCT FROM u THEN
    RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Workout unavailable';
  END IF;
  RETURN k;
END;
$fn$;
REVOKE ALL ON FUNCTION public.m6_create_workout_exercise(text,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.m6_create_workout_exercise(text,text,text) TO authenticated;
COMMIT;
