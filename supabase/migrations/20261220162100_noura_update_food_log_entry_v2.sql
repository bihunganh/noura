-- DEV. This endpoint only changes quantity and/or meal. The existing writer
-- owns validation, locking, receipt replay and recalculation of line totals.
set local lock_timeout = '4s';
set local statement_timeout = '15s';

create function public.noura_update_food_log_entry_v2(
  p_food_log_entry_id uuid,
  p_expected_version integer,
  p_catalog_food_id uuid,
  p_catalog_food_portion_id uuid,
  p_user_food_id uuid,
  p_user_food_portion_id uuid,
  p_quantity_grams numeric,
  p_diary_date date,
  p_meal_kind text,
  p_meal_number integer,
  p_consumed_time time without time zone,
  p_idempotency_key uuid
)
returns table (resource_id uuid, result_version integer, replayed boolean)
language plpgsql volatile security invoker set search_path = ''
as $guard$
declare
  actor constant uuid := auth.uid();
  before_entry public.food_log_entries%rowtype;
  after_entry public.food_log_entries%rowtype;
  -- Fail closed on any other change, including source identity, serving,
  -- source version, nutrient densities, labels, diary date or consumed time.
  editable constant text[] := array[
    'quantity_grams', 'meal_kind', 'meal_number', 'updated_at', 'version',
    'calories_snapshot', 'carbohydrate_snapshot', 'protein_snapshot', 'fat_snapshot'
  ];
begin
  if actor is null then
    raise exception using errcode = '28000', message = 'authentication required';
  end if;

  select e.* into before_entry from public.food_log_entries e
   where e.id = p_food_log_entry_id and e.user_id = actor;
  if not found then
    raise exception using errcode = 'P0002', message = 'resource unavailable';
  end if;
  if row(p_diary_date, p_consumed_time, p_catalog_food_id, p_catalog_food_portion_id,
         p_user_food_id, p_user_food_portion_id) is distinct from
     row(before_entry.diary_date, before_entry.consumed_time, before_entry.catalog_food_id,
         before_entry.catalog_food_portion_id, before_entry.user_food_id,
         before_entry.user_food_portion_id) then
    raise exception using errcode = 'PT409', message = 'meal source changed';
  end if;

  select r.resource_id, r.result_version, r.replayed
    into strict resource_id, result_version, replayed
    from public.update_food_log_entry(
      p_food_log_entry_id, p_expected_version,
      p_catalog_food_id, p_catalog_food_portion_id,
      p_user_food_id, p_user_food_portion_id,
      p_quantity_grams, p_diary_date, p_meal_kind, p_meal_number,
      p_consumed_time, p_idempotency_key
    ) r;

  -- The writer holds the row lock until commit for a fresh write. Raise here
  -- to roll back both the row and its receipt if it used a changed source.
  -- Replays also require a still-visible row at the exact confirmed revision.
  select e.* into after_entry from public.food_log_entries e
   where e.id = p_food_log_entry_id and e.user_id = actor;
  if not found or resource_id is distinct from p_food_log_entry_id
     or result_version is distinct from after_entry.version
     or replayed is null
     or (pg_catalog.to_jsonb(before_entry) - editable) is distinct from
        (pg_catalog.to_jsonb(after_entry) - editable) then
    raise exception using errcode = 'PT409', message = 'meal source changed';
  end if;
  return next;
end;
$guard$;

revoke all on function public.noura_update_food_log_entry_v2(
  uuid, integer, uuid, uuid, uuid, uuid, numeric, date, text, integer, time, uuid
) from public, anon, authenticated, service_role;
grant execute on function public.noura_update_food_log_entry_v2(
  uuid, integer, uuid, uuid, uuid, uuid, numeric, date, text, integer, time, uuid
) to authenticated;
