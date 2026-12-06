-- PROPOSED DATA / NOT APPROVED / NOT APPLIED. noura-dev only.
-- Exact four tracking identities; not workout instruction or a training plan.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='30s';
DO $guard$
BEGIN
  IF current_user <> 'postgres' THEN RAISE EXCEPTION 'Reviewed admin context required'; END IF;
  IF to_regclass('public.workout_exercises') IS NULL OR to_regclass('public.workout_exercise_bases') IS NULL
    OR to_regprocedure('public.execute_workout_session(uuid,text,jsonb,uuid)') IS NULL THEN
    RAISE EXCEPTION 'Reviewed Workout deployment must exist first';
  END IF;
END;
$guard$;
LOCK TABLE public.workout_exercises,public.workout_exercise_bases IN SHARE ROW EXCLUSIVE MODE;
DO $empty$
BEGIN
  IF EXISTS(SELECT 1 FROM public.workout_exercises) OR EXISTS(SELECT 1 FROM public.workout_exercise_bases) THEN
    RAISE EXCEPTION 'Initial catalog is not empty; stop, do not upsert or overwrite';
  END IF;
END;
$empty$;
INSERT INTO public.workout_exercises(id,display_name,catalog_version,retired) VALUES
('noura-ex-bench-barbell-v1','Đẩy ngực với thanh đòn','noura-dev4-20261204-v1',false),
('noura-ex-squat-barbell-v1','Squat với thanh đòn','noura-dev4-20261204-v1',false),
('noura-ex-row-dumbbell-v1','Kéo tạ đơn một bên','noura-dev4-20261204-v1',false),
('noura-ex-pushup-reps-v1','Chống đẩy','noura-dev4-20261204-v1',false);
INSERT INTO public.workout_exercise_bases(exercise_id,id,basis_label,load_mode,allowed_sides,retired) VALUES
('noura-ex-bench-barbell-v1','barbell-total-kg-v1','Tổng thanh đòn và bánh tạ (kg)','externalTotal',ARRAY['bilateral']::text[],false),
('noura-ex-squat-barbell-v1','barbell-total-kg-v1','Tổng thanh đòn và bánh tạ (kg)','externalTotal',ARRAY['bilateral']::text[],false),
('noura-ex-row-dumbbell-v1','dumbbell-one-side-kg-v1','Tạ đơn của bên đang ghi (kg)','externalTotal',ARRAY['left','right']::text[],false),
('noura-ex-pushup-reps-v1','bodyweight-reps-v1','Chỉ số lần; không quy đổi cân nặng','repsOnly',ARRAY['bilateral']::text[],false);
COMMIT;
