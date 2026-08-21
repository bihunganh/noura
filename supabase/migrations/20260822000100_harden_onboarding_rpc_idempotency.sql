begin;

create or replace function public.complete_nutrition_onboarding(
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

  insert into public.nutrition_profiles as existing_profile (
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
    resistance_frequency = excluded.resistance_frequency
  where (
    existing_profile.nutrition_focus,
    existing_profile.weight_goal,
    existing_profile.body_composition_goal,
    existing_profile.energy_equation,
    existing_profile.age,
    existing_profile.height_cm,
    existing_profile.current_weight_kg,
    existing_profile.target_weight_kg,
    existing_profile.activity_level,
    existing_profile.resistance_frequency
  ) is distinct from (
    excluded.nutrition_focus,
    excluded.weight_goal,
    excluded.body_composition_goal,
    excluded.energy_equation,
    excluded.age,
    excluded.height_cm,
    excluded.current_weight_kg,
    excluded.target_weight_kg,
    excluded.activity_level,
    excluded.resistance_frequency
  );

  insert into public.nutrition_targets as existing_target (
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
    calculated_at = excluded.calculated_at
  where (
    existing_target.calculator_version,
    existing_target.resting_energy_kcal,
    existing_target.tdee_kcal,
    existing_target.daily_calories,
    existing_target.carbohydrate_grams,
    existing_target.protein_grams,
    existing_target.fat_grams,
    existing_target.lower_boundary_applied,
    existing_target.protein_cap_applied
  ) is distinct from (
    excluded.calculator_version,
    excluded.resting_energy_kcal,
    excluded.tdee_kcal,
    excluded.daily_calories,
    excluded.carbohydrate_grams,
    excluded.protein_grams,
    excluded.fat_grams,
    excluded.lower_boundary_applied,
    excluded.protein_cap_applied
  );

  update public.profiles
  set onboarding_completed_at = pg_catalog.now()
  where id = v_user_id
    and onboarding_completed_at is null;

  if not found and not exists (
    select 1
    from public.profiles
    where id = v_user_id
  ) then
    raise exception 'profile unavailable' using errcode = '23503';
  end if;
end;
$function$;

revoke execute on function public.complete_nutrition_onboarding(
  text, text, text, text, smallint, numeric, numeric, numeric, text, text,
  text, numeric, numeric, integer, integer, integer, integer, boolean, boolean
) from public, anon, authenticated;

grant execute on function public.complete_nutrition_onboarding(
  text, text, text, text, smallint, numeric, numeric, numeric, text, text,
  text, numeric, numeric, integer, integer, integer, integer, boolean, boolean
) to authenticated;

commit;
