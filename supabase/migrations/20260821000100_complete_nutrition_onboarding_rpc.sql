begin;

drop policy if exists profiles_update_own on public.profiles;
drop policy if exists nutrition_profiles_insert_own on public.nutrition_profiles;
drop policy if exists nutrition_profiles_update_own on public.nutrition_profiles;
drop policy if exists nutrition_targets_insert_own on public.nutrition_targets;
drop policy if exists nutrition_targets_update_own on public.nutrition_targets;

revoke all privileges on table public.profiles from authenticated;
revoke all privileges on table public.nutrition_profiles from authenticated;
revoke all privileges on table public.nutrition_targets from authenticated;
revoke update (onboarding_completed_at) on table public.profiles from authenticated;
revoke insert (
  user_id, nutrition_focus, weight_goal, body_composition_goal,
  energy_equation, age, height_cm, current_weight_kg, target_weight_kg,
  activity_level, resistance_frequency
) on table public.nutrition_profiles from authenticated;
revoke update (
  nutrition_focus, weight_goal, body_composition_goal, energy_equation, age,
  height_cm, current_weight_kg, target_weight_kg, activity_level,
  resistance_frequency
) on table public.nutrition_profiles from authenticated;
revoke insert (
  user_id, calculator_version, resting_energy_kcal, tdee_kcal, daily_calories,
  carbohydrate_grams, protein_grams, fat_grams, lower_boundary_applied,
  protein_cap_applied, calculated_at
) on table public.nutrition_targets from authenticated;
revoke update (
  calculator_version, resting_energy_kcal, tdee_kcal, daily_calories,
  carbohydrate_grams, protein_grams, fat_grams, lower_boundary_applied,
  protein_cap_applied, calculated_at
) on table public.nutrition_targets from authenticated;
grant select on table public.profiles to authenticated;
grant select on table public.nutrition_profiles to authenticated;
grant select on table public.nutrition_targets to authenticated;

create function public.complete_nutrition_onboarding(
  p_nutrition_focus text,
  p_weight_goal text,
  p_body_composition_goal text,
  p_energy_equation text,
  p_age smallint,
  p_height_cm numeric,
  p_current_weight_kg numeric,
  p_target_weight_kg numeric,
  p_activity_level text,
  p_resistance_frequency text,
  p_calculator_version text,
  p_resting_energy_kcal numeric,
  p_tdee_kcal numeric,
  p_daily_calories integer,
  p_carbohydrate_grams integer,
  p_protein_grams integer,
  p_fat_grams integer,
  p_lower_boundary_applied boolean,
  p_protein_cap_applied boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;

  insert into public.nutrition_profiles (
    user_id,
    nutrition_focus,
    weight_goal,
    body_composition_goal,
    energy_equation,
    age,
    height_cm,
    current_weight_kg,
    target_weight_kg,
    activity_level,
    resistance_frequency
  ) values (
    v_user_id,
    p_nutrition_focus,
    p_weight_goal,
    p_body_composition_goal,
    p_energy_equation,
    p_age,
    p_height_cm,
    p_current_weight_kg,
    p_target_weight_kg,
    p_activity_level,
    p_resistance_frequency
  )
  on conflict (user_id) do update set
    nutrition_focus = excluded.nutrition_focus,
    weight_goal = excluded.weight_goal,
    body_composition_goal = excluded.body_composition_goal,
    energy_equation = excluded.energy_equation,
    age = excluded.age,
    height_cm = excluded.height_cm,
    current_weight_kg = excluded.current_weight_kg,
    target_weight_kg = excluded.target_weight_kg,
    activity_level = excluded.activity_level,
    resistance_frequency = excluded.resistance_frequency;

  insert into public.nutrition_targets (
    user_id,
    calculator_version,
    resting_energy_kcal,
    tdee_kcal,
    daily_calories,
    carbohydrate_grams,
    protein_grams,
    fat_grams,
    lower_boundary_applied,
    protein_cap_applied,
    calculated_at
  ) values (
    v_user_id,
    p_calculator_version,
    p_resting_energy_kcal,
    p_tdee_kcal,
    p_daily_calories,
    p_carbohydrate_grams,
    p_protein_grams,
    p_fat_grams,
    p_lower_boundary_applied,
    p_protein_cap_applied,
    pg_catalog.now()
  )
  on conflict (user_id) do update set
    calculator_version = excluded.calculator_version,
    resting_energy_kcal = excluded.resting_energy_kcal,
    tdee_kcal = excluded.tdee_kcal,
    daily_calories = excluded.daily_calories,
    carbohydrate_grams = excluded.carbohydrate_grams,
    protein_grams = excluded.protein_grams,
    fat_grams = excluded.fat_grams,
    lower_boundary_applied = excluded.lower_boundary_applied,
    protein_cap_applied = excluded.protein_cap_applied,
    calculated_at = excluded.calculated_at;

  update public.profiles
  set onboarding_completed_at = coalesce(onboarding_completed_at, pg_catalog.now())
  where id = v_user_id;

  if not found then
    raise exception 'profile unavailable' using errcode = '23503';
  end if;
end;
$function$;

revoke execute on function public.complete_nutrition_onboarding(
  text, text, text, text, smallint, numeric, numeric, numeric, text, text,
  text, numeric, numeric, integer, integer, integer, integer, boolean, boolean
) from public, anon;

grant execute on function public.complete_nutrition_onboarding(
  text, text, text, text, smallint, numeric, numeric, numeric, text, text,
  text, numeric, numeric, integer, integer, integer, integer, boolean, boolean
) to authenticated;

commit;
