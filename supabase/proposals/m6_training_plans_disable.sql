-- Stop access, keep prior data.
begin;
revoke execute on function public.save_m6_training_plan(uuid,bigint,jsonb) from authenticated;
revoke select on public.m6_training_plans from authenticated;
commit;
