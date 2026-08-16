begin;

create table public.profiles (
  id uuid primary key,
  onboarding_completed_at timestamptz null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_id_auth_users_fkey
    foreign key (id) references auth.users (id) on delete cascade
);

create table public.nutrition_profiles (
  user_id uuid primary key,
  nutrition_focus text not null,
  weight_goal text null,
  body_composition_goal text null,
  energy_equation text not null,
  age smallint not null,
  height_cm numeric(5, 2) not null,
  current_weight_kg numeric(6, 2) not null,
  target_weight_kg numeric(6, 2) null,
  activity_level text not null,
  resistance_frequency text null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint nutrition_profiles_user_id_profiles_fkey
    foreign key (user_id) references public.profiles (id) on delete cascade,
  constraint nutrition_profiles_nutrition_focus_allowed
    check (nutrition_focus in ('weight_management', 'muscle_body_composition')),
  constraint nutrition_profiles_weight_goal_allowed
    check (
      weight_goal is null
      or weight_goal in ('lose_weight', 'maintain_weight', 'gain_weight')
    ),
  constraint nutrition_profiles_body_composition_goal_allowed
    check (
      body_composition_goal is null
      or body_composition_goal in ('lose_fat', 'build_muscle', 'recomposition')
    ),
  constraint nutrition_profiles_energy_equation_allowed
    check (energy_equation in ('female', 'male')),
  constraint nutrition_profiles_activity_level_allowed
    check (
      activity_level in (
        'sedentary',
        'lightly_active',
        'moderately_active',
        'very_active'
      )
    ),
  constraint nutrition_profiles_resistance_frequency_allowed
    check (
      resistance_frequency is null
      or resistance_frequency in (
        'none',
        'one_to_two',
        'three_to_four',
        'five_plus'
      )
    ),
  constraint nutrition_profiles_age_range
    check (age between 18 and 100),
  constraint nutrition_profiles_height_cm_range
    check (height_cm between 100 and 250),
  constraint nutrition_profiles_current_weight_kg_range
    check (current_weight_kg between 30 and 350),
  constraint nutrition_profiles_target_weight_kg_range
    check (target_weight_kg is null or target_weight_kg between 30 and 350),
  constraint nutrition_profiles_focus_goal_consistency
    check (
      (
        nutrition_focus = 'weight_management'
        and weight_goal is not null
        and body_composition_goal is null
        and resistance_frequency is null
      )
      or
      (
        nutrition_focus = 'muscle_body_composition'
        and weight_goal is null
        and body_composition_goal is not null
        and resistance_frequency is not null
      )
    ),
  constraint nutrition_profiles_lose_weight_target_direction
    check (
      weight_goal is distinct from 'lose_weight'
      or (
        target_weight_kg is not null
        and target_weight_kg < current_weight_kg
      )
    ),
  constraint nutrition_profiles_gain_weight_target_direction
    check (
      weight_goal is distinct from 'gain_weight'
      or (
        target_weight_kg is not null
        and target_weight_kg > current_weight_kg
      )
    )
);

create table public.nutrition_targets (
  user_id uuid primary key,
  calculator_version text not null,
  resting_energy_kcal numeric(10, 2) not null,
  tdee_kcal numeric(10, 2) not null,
  daily_calories integer not null,
  carbohydrate_grams integer not null,
  protein_grams integer not null,
  fat_grams integer not null,
  lower_boundary_applied boolean not null default false,
  protein_cap_applied boolean not null default false,
  calculated_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint nutrition_targets_user_id_nutrition_profiles_fkey
    foreign key (user_id)
    references public.nutrition_profiles (user_id)
    on delete cascade,
  constraint nutrition_targets_calculator_version_valid
    check (
      calculator_version = btrim(calculator_version)
      and char_length(calculator_version) between 1 and 64
    ),
  constraint nutrition_targets_resting_energy_kcal_positive
    check (
      resting_energy_kcal > 0
      and resting_energy_kcal < 'Infinity'::numeric
    ),
  constraint nutrition_targets_tdee_kcal_positive
    check (
      tdee_kcal > 0
      and tdee_kcal < 'Infinity'::numeric
    ),
  constraint nutrition_targets_daily_calories_range
    check (daily_calories between 1000 and 10000),
  constraint nutrition_targets_carbohydrate_grams_nonnegative
    check (carbohydrate_grams >= 0),
  constraint nutrition_targets_protein_grams_nonnegative
    check (protein_grams >= 0),
  constraint nutrition_targets_fat_grams_nonnegative
    check (fat_grams >= 0)
);

create function public.set_updated_at()
returns trigger
language plpgsql
security invoker
set search_path = pg_catalog
as $function$
begin
  new.updated_at := now();
  return new;
end;
$function$;

create trigger set_profiles_updated_at
before update on public.profiles
for each row execute function public.set_updated_at();

create trigger set_nutrition_profiles_updated_at
before update on public.nutrition_profiles
for each row execute function public.set_updated_at();

create trigger set_nutrition_targets_updated_at
before update on public.nutrition_targets
for each row execute function public.set_updated_at();

create function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  insert into public.profiles (id)
  values (new.id)
  on conflict (id) do nothing;

  return new;
end;
$function$;

create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

insert into public.profiles (id)
select id
from auth.users
on conflict (id) do nothing;

revoke execute on function public.set_updated_at() from public, anon, authenticated;
revoke execute on function public.handle_new_user() from public, anon, authenticated;

alter table public.profiles enable row level security;
alter table public.nutrition_profiles enable row level security;
alter table public.nutrition_targets enable row level security;

create policy profiles_select_own
on public.profiles
for select
to authenticated
using ((select auth.uid()) = id);

create policy profiles_update_own
on public.profiles
for update
to authenticated
using ((select auth.uid()) = id)
with check ((select auth.uid()) = id);

create policy nutrition_profiles_select_own
on public.nutrition_profiles
for select
to authenticated
using ((select auth.uid()) = user_id);

create policy nutrition_profiles_insert_own
on public.nutrition_profiles
for insert
to authenticated
with check ((select auth.uid()) = user_id);

create policy nutrition_profiles_update_own
on public.nutrition_profiles
for update
to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);

create policy nutrition_targets_select_own
on public.nutrition_targets
for select
to authenticated
using ((select auth.uid()) = user_id);

create policy nutrition_targets_insert_own
on public.nutrition_targets
for insert
to authenticated
with check ((select auth.uid()) = user_id);

create policy nutrition_targets_update_own
on public.nutrition_targets
for update
to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);

revoke all privileges on table public.profiles from public, anon, authenticated;
revoke all privileges on table public.nutrition_profiles from public, anon, authenticated;
revoke all privileges on table public.nutrition_targets from public, anon, authenticated;

grant select on table public.profiles to authenticated;
grant update (onboarding_completed_at)
on table public.profiles
to authenticated;

grant select on table public.nutrition_profiles to authenticated;
grant insert (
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
)
on table public.nutrition_profiles
to authenticated;
grant update (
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
)
on table public.nutrition_profiles
to authenticated;

grant select on table public.nutrition_targets to authenticated;
grant insert (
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
)
on table public.nutrition_targets
to authenticated;
grant update (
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
)
on table public.nutrition_targets
to authenticated;

commit;
