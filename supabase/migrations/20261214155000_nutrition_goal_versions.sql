-- One saved goal per effective date. Effective from the next full
-- Vietnam civil day. Never project a version backwards before its timestamp.
set local lock_timeout='3s';
set local statement_timeout='12s';
lock table public.nutrition_targets in share row exclusive mode;
create table public.nutrition_goal_versions (
 user_id uuid not null references public.nutrition_targets(user_id) on delete cascade,
 effective_on date not null,
 recorded_at timestamptz not null,
 daily_calories integer not null check(daily_calories > 0),
 protein_grams integer not null check(protein_grams >= 0),
 primary key (user_id,effective_on),
 check(effective_on=(recorded_at at time zone 'Asia/Ho_Chi_Minh')::date + 1)
);
alter table public.nutrition_goal_versions enable row level security;
revoke all on public.nutrition_goal_versions from public,anon,authenticated;
create policy nutrition_goal_read_self on public.nutrition_goal_versions
 for select to authenticated using (user_id=(select auth.uid()));
grant select on public.nutrition_goal_versions to authenticated;

-- Existing nutrition onboarding writes as the table owner. No privilege escalation.
create function public.noura_capture_goal() returns trigger
language plpgsql security invoker set search_path='' as $$
declare
 t timestamptz := clock_timestamp();
begin
 if TG_TABLE_SCHEMA <> 'public' or TG_TABLE_NAME <> 'nutrition_targets' then
  raise exception 'unexpected trigger source';
 end if;
 insert into public.nutrition_goal_versions(user_id,effective_on,recorded_at,daily_calories,protein_grams)
 values(new.user_id,(t at time zone 'Asia/Ho_Chi_Minh')::date+1,t,new.daily_calories,new.protein_grams)
 on conflict (user_id,effective_on) do update set
 recorded_at=excluded.recorded_at,daily_calories=excluded.daily_calories,protein_grams=excluded.protein_grams;
 return new;
end;
$$;
revoke all on function public.noura_capture_goal() from public,anon,authenticated;
create trigger noura_goal_recorded after insert or update of daily_calories,protein_grams
on public.nutrition_targets for each row execute function public.noura_capture_goal();

insert into public.nutrition_goal_versions (user_id,effective_on,recorded_at,daily_calories,protein_grams)
select user_id,(t at time zone 'Asia/Ho_Chi_Minh')::date+1,t,daily_calories,protein_grams
from (select user_id,greatest(created_at,updated_at,calculated_at) t,daily_calories,protein_grams
      from public.nutrition_targets) v
where isfinite(t) and t<=clock_timestamp();
