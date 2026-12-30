-- Only before any personal use. Never remove RLS while private rows exist.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='30s';
SET LOCAL search_path=pg_catalog;
LOCK TABLE public.workout_exercises, public.workout_exercise_bases,
  public.workout_session_exercises IN ACCESS EXCLUSIVE MODE;
DO $guard$
BEGIN
  IF current_user <> 'postgres' OR EXISTS (
    SELECT 1 FROM public.workout_exercises WHERE personal_owner IS NOT NULL
  ) THEN RAISE EXCEPTION 'Stop creation only; preserve exercise data and RLS'; END IF;
END;
$guard$;
DROP FUNCTION public.m6_create_workout_exercise(text,text,text);
DROP TRIGGER m6_guard_workout_owner ON public.workout_session_exercises;
DROP FUNCTION noura_workout_writer.m6_check_personal_entry();
DROP FUNCTION noura_workout_writer.validate(uuid,jsonb);
ALTER FUNCTION noura_workout_writer.validate_before_personal_m6(uuid,jsonb) RENAME TO validate;
DROP POLICY m6_personal_basis_owner ON public.workout_exercise_bases;
DROP POLICY m6_personal_exercise_owner ON public.workout_exercises;
DROP TRIGGER m6_profile_personal_cleanup ON public.workout_exercises;
DROP FUNCTION noura_workout_writer.m6_profile_personal_cleanup();
ALTER TABLE public.workout_exercises DROP COLUMN personal_owner;
COMMIT;
