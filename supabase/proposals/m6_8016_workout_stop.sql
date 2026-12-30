-- Stop new creations. Retain all data, owner filters, validators and existing reads.
BEGIN;
SET LOCAL lock_timeout='5s';
REVOKE ALL ON FUNCTION public.m6_create_workout_exercise(text,text,text)
  FROM PUBLIC,anon,authenticated;
COMMIT;
