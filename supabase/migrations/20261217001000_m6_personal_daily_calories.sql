-- Owner-only targets. Legacy versions and their effective dates stay intact.
set local lock_timeout = '3s';
set local statement_timeout = '12s';

create table public.nutrition_daily_choices (
  user_id uuid not null references public.nutrition_targets(user_id) on delete cascade,
  effective_on date not null,
  daily_calories integer not null check (daily_calories between 1000 and 10000),
  recorded_at timestamptz not null,
  protein_grams integer not null check (protein_grams >= 0),
  carbohydrate_grams integer not null check (carbohydrate_grams >= 0),
  fat_grams integer not null check (fat_grams >= 0),
  primary key (user_id, effective_on),
  check (effective_on = (recorded_at at time zone 'Asia/Ho_Chi_Minh')::date)
);
alter table public.nutrition_daily_choices enable row level security;
revoke all on public.nutrition_daily_choices from public, anon, authenticated;
grant select, insert(user_id, effective_on, daily_calories),
  update(user_id, effective_on, daily_calories) on public.nutrition_daily_choices to authenticated;
create policy m6_choice_read on public.nutrition_daily_choices for select to authenticated
  using (user_id = (select auth.uid()));
create policy m6_choice_insert on public.nutrition_daily_choices for insert to authenticated
  with check (user_id = (select auth.uid()) and effective_on = (now() at time zone 'Asia/Ho_Chi_Minh')::date);
create policy m6_choice_update on public.nutrition_daily_choices for update to authenticated
  using (user_id = (select auth.uid()) and effective_on = (now() at time zone 'Asia/Ho_Chi_Minh')::date)
  with check (user_id = (select auth.uid()) and effective_on = (now() at time zone 'Asia/Ho_Chi_Minh')::date);

-- Only the latest approved profile can supply the editor range. Do not
-- grant any extra rights on the existing plans or their inputs.
create view public.noura_calorie_options with (security_invoker = true) as
select t.user_id, t.daily_calories as suggested, round(t.tdee_kcal)::int as maintenance,
       greatest(case when p.energy_equation='female' then 1200 else 1500 end,
                ceil(t.tdee_kcal - case when p.body_composition_goal='lose_fat' then 300 else 500 end)::int) as min_kcal,
       least(10000, greatest(t.daily_calories, floor(t.tdee_kcal+300)::int)) as max_kcal,
       t.carbohydrate_grams, t.protein_grams, t.fat_grams, greatest(t.created_at,t.updated_at,t.calculated_at) as calculated_at,
       p.nutrition_focus, p.body_composition_goal, p.current_weight_kg
from public.nutrition_targets t
join public.nutrition_profiles p using (user_id)
join public.profiles a on a.id=t.user_id
where t.user_id=(select auth.uid()) and a.onboarding_completed_at is not null;
revoke all on public.noura_calorie_options from public, anon, authenticated;
grant select on public.noura_calorie_options to authenticated;

create function public.noura_compute_daily_choice() returns trigger
language plpgsql security invoker set search_path='' as $$
declare
  cfg record;
  k numeric := new.daily_calories;
  protein numeric;
begin
  new.recorded_at := clock_timestamp();
  if new.user_id is distinct from auth.uid() or
     new.effective_on is distinct from (new.recorded_at at time zone 'Asia/Ho_Chi_Minh')::date then
    raise exception 'Invalid target scope';
  end if;
  select * into strict cfg from public.noura_calorie_options where user_id=new.user_id;
  if k=cfg.suggested then
    new.protein_grams:=cfg.protein_grams;
    new.carbohydrate_grams:=cfg.carbohydrate_grams;
    new.fat_grams:=cfg.fat_grams;
  elsif k not between cfg.min_kcal and cfg.max_kcal then
    raise exception 'Invalid daily target';
  elsif cfg.nutrition_focus='weight_management' then
    new.protein_grams:=round(k*0.25/4);
    new.carbohydrate_grams:=round(k*0.45/4);
    new.fat_grams:=round(k*0.30/9);
  else
    protein:=least(cfg.current_weight_kg * case when cfg.body_composition_goal='build_muscle' then 1.6 else 1.8 end, k*0.30/4);
    new.protein_grams:=round(protein);
    new.fat_grams:=round(k*0.25/9);
    new.carbohydrate_grams:=round((k*0.75-4*protein)/4);
  end if;
  return new;
end;
$$;
revoke all on function public.noura_compute_daily_choice() from public, anon, authenticated;
create trigger compute_m6_choice before insert or update on public.nutrition_daily_choices
for each row execute function public.noura_compute_daily_choice();

-- One row per date. New onboarding plans are available immediately.
-- Older goals use their stored effective date, without rewriting history.
create view public.noura_daily_goals with (security_invoker = true) as
with events as (
  select v.user_id, v.recorded_at, v.daily_calories,v.protein_grams,
    case when v.recorded_at >= timestamptz '2026-12-17 00:00:00+07' then v.effective_on-1 else v.effective_on end effective_on,
    v.recorded_at >= timestamptz '2026-12-17 00:00:00+07' as immediate,
    null::int as carbohydrate_grams, null::int as fat_grams, false as custom
  from public.nutrition_goal_versions v where v.user_id=(select auth.uid())
  union all
  select user_id,recorded_at,daily_calories,protein_grams,effective_on,true,carbohydrate_grams,fat_grams,true
  from public.nutrition_daily_choices where user_id=(select auth.uid())
), versions as (
  select distinct on (user_id,effective_on) * from events order by user_id,effective_on desc,recorded_at desc,custom desc
)
select e.user_id,e.effective_on,e.recorded_at,e.daily_calories,e.protein_grams,e.immediate,
  case when e.custom then e.carbohydrate_grams when e.recorded_at >= o.calculated_at and e.daily_calories=o.suggested and e.protein_grams=o.protein_grams then o.carbohydrate_grams end as carbohydrate_grams,
  case when e.custom then e.fat_grams when e.recorded_at >= o.calculated_at and e.daily_calories=o.suggested and e.protein_grams=o.protein_grams then o.fat_grams end as fat_grams,
  o.maintenance,o.suggested,o.min_kcal,o.max_kcal
from versions e join public.noura_calorie_options o using (user_id);
revoke all on public.noura_daily_goals from public, anon, authenticated;
grant select on public.noura_daily_goals to authenticated;
