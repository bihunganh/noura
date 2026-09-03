begin;

-- Milestone 4B2b adds only the three trusted food-log mutation boundaries.
-- Existing tables, policies, catalog data, and earlier functions are unchanged.

do $migration$
declare
  v_required_table_count integer;
  v_expected_column_count integer;
  v_matching_column_count integer;
  v_expected_constraint_count integer;
  v_matching_constraint_count integer;
  v_active_backend_count integer;
  v_signature text;
  v_function oid;
begin
  if current_user <> 'postgres' then
    raise exception using
      errcode = '55000',
      message = 'postgres migration role required';
  end if;

  if not exists (
    select 1 from pg_catalog.pg_roles as role where role.rolname = 'anon'
  ) or not exists (
    select 1 from pg_catalog.pg_roles as role
    where role.rolname = 'authenticated'
  ) or not exists (
    select 1 from pg_catalog.pg_roles as role
    where role.rolname = 'service_role'
  ) then
    raise exception using
      errcode = '55000',
      message = 'required Supabase role is missing';
  end if;

  if pg_catalog.to_regprocedure('auth.uid()') is null then
    raise exception using
      errcode = '55000',
      message = 'required auth identity function is missing';
  end if;

  select pg_catalog.count(*)::integer
  into v_required_table_count
  from pg_catalog.pg_class as relation
  join pg_catalog.pg_namespace as namespace
    on namespace.oid = relation.relnamespace
  where namespace.nspname = 'public'
    and relation.relkind = 'r'
    and relation.relname in (
      'catalog_foods',
      'catalog_food_portions',
      'user_foods',
      'user_food_portions',
      'food_log_entries',
      'food_mutation_receipts'
    );

  if v_required_table_count <> 6 then
    raise exception using
      errcode = '55000',
      message = 'required food schema drifted';
  end if;

  with required_columns(
    table_name, column_name, type_name, is_not_null
  ) as (
    values
      ('catalog_foods', 'id', 'uuid', true),
      ('catalog_foods', 'display_name', 'text', true),
      ('catalog_foods', 'brand', 'text', false),
      ('catalog_foods', 'calories_per_100g', 'numeric(10,4)', true),
      ('catalog_foods', 'carbohydrate_per_100g', 'numeric(10,4)', true),
      ('catalog_foods', 'protein_per_100g', 'numeric(10,4)', true),
      ('catalog_foods', 'fat_per_100g', 'numeric(10,4)', true),
      ('catalog_foods', 'source_reference', 'text', true),
      ('catalog_foods', 'source_version', 'text', true),
      ('catalog_foods', 'nutrition_estimated', 'boolean', true),
      ('catalog_foods', 'review_status', 'text', true),
      ('catalog_foods', 'retired_at', 'timestamp with time zone', false),
      ('catalog_food_portions', 'id', 'uuid', true),
      ('catalog_food_portions', 'catalog_food_id', 'uuid', true),
      ('catalog_food_portions', 'label', 'text', true),
      ('catalog_food_portions', 'gram_weight', 'numeric(9,4)', true),
      ('catalog_food_portions', 'is_estimated', 'boolean', true),
      ('catalog_food_portions', 'is_active', 'boolean', true),
      ('user_foods', 'id', 'uuid', true),
      ('user_foods', 'user_id', 'uuid', true),
      ('user_foods', 'display_name', 'text', true),
      ('user_foods', 'brand', 'text', false),
      ('user_foods', 'calories_per_100g', 'numeric(10,4)', true),
      ('user_foods', 'carbohydrate_per_100g', 'numeric(10,4)', true),
      ('user_foods', 'protein_per_100g', 'numeric(10,4)', true),
      ('user_foods', 'fat_per_100g', 'numeric(10,4)', true),
      ('user_foods', 'archived_at', 'timestamp with time zone', false),
      ('user_foods', 'version', 'integer', true),
      ('user_food_portions', 'id', 'uuid', true),
      ('user_food_portions', 'user_id', 'uuid', true),
      ('user_food_portions', 'user_food_id', 'uuid', true),
      ('user_food_portions', 'label', 'text', true),
      ('user_food_portions', 'gram_weight', 'numeric(9,4)', true),
      ('user_food_portions', 'is_estimated', 'boolean', true),
      ('user_food_portions', 'is_active', 'boolean', true),
      ('food_log_entries', 'id', 'uuid', true),
      ('food_log_entries', 'user_id', 'uuid', true),
      ('food_log_entries', 'diary_date', 'date', true),
      ('food_log_entries', 'meal_kind', 'text', true),
      ('food_log_entries', 'meal_number', 'smallint', false),
      ('food_log_entries', 'consumed_time', 'time without time zone', false),
      ('food_log_entries', 'logged_at', 'timestamp with time zone', true),
      ('food_log_entries', 'updated_at', 'timestamp with time zone', true),
      ('food_log_entries', 'version', 'integer', true),
      ('food_log_entries', 'catalog_food_id', 'uuid', false),
      ('food_log_entries', 'catalog_food_portion_id', 'uuid', false),
      ('food_log_entries', 'user_food_id', 'uuid', false),
      ('food_log_entries', 'user_food_portion_id', 'uuid', false),
      ('food_log_entries', 'quantity_grams', 'numeric(9,4)', true),
      ('food_log_entries', 'food_name_snapshot', 'text', true),
      ('food_log_entries', 'brand_snapshot', 'text', false),
      ('food_log_entries', 'source_kind_snapshot', 'text', true),
      ('food_log_entries', 'source_reference_snapshot', 'text', true),
      ('food_log_entries', 'source_version_snapshot', 'text', true),
      ('food_log_entries', 'portion_label_snapshot', 'text', false),
      ('food_log_entries', 'portion_grams_snapshot', 'numeric(9,4)', false),
      ('food_log_entries', 'portion_estimated_snapshot', 'boolean', true),
      ('food_log_entries', 'nutrition_estimated_snapshot', 'boolean', true),
      ('food_log_entries', 'calories_per_100g_snapshot', 'numeric(10,4)', true),
      ('food_log_entries', 'carbohydrate_per_100g_snapshot', 'numeric(10,4)', true),
      ('food_log_entries', 'protein_per_100g_snapshot', 'numeric(10,4)', true),
      ('food_log_entries', 'fat_per_100g_snapshot', 'numeric(10,4)', true),
      ('food_log_entries', 'calories_snapshot', 'numeric(12,4)', true),
      ('food_log_entries', 'carbohydrate_snapshot', 'numeric(12,4)', true),
      ('food_log_entries', 'protein_snapshot', 'numeric(12,4)', true),
      ('food_log_entries', 'fat_snapshot', 'numeric(12,4)', true),
      ('food_mutation_receipts', 'user_id', 'uuid', true),
      ('food_mutation_receipts', 'idempotency_key', 'uuid', true),
      ('food_mutation_receipts', 'operation', 'text', true),
      ('food_mutation_receipts', 'request_payload', 'jsonb', true),
      ('food_mutation_receipts', 'result_resource_id', 'uuid', false),
      ('food_mutation_receipts', 'result_version', 'integer', false),
      ('food_mutation_receipts', 'created_at', 'timestamp with time zone', true)
  )
  select
    pg_catalog.count(*)::integer,
    pg_catalog.count(attribute.attname)::integer
  into v_expected_column_count, v_matching_column_count
  from required_columns as expected
  left join pg_catalog.pg_namespace as namespace
    on namespace.nspname = 'public'
  left join pg_catalog.pg_class as relation
    on relation.relnamespace = namespace.oid
   and relation.relname = expected.table_name
   and relation.relkind = 'r'
  left join pg_catalog.pg_attribute as attribute
    on attribute.attrelid = relation.oid
   and attribute.attname = expected.column_name
   and attribute.attnum > 0
   and not attribute.attisdropped
   and pg_catalog.format_type(attribute.atttypid, attribute.atttypmod)
     = expected.type_name
   and attribute.attnotnull = expected.is_not_null;

  if v_matching_column_count <> v_expected_column_count then
    raise exception using
      errcode = '55000',
      message = 'required food column drifted';
  end if;

  with required_constraints(table_name, constraint_name, constraint_type) as (
    values
      ('catalog_foods', 'catalog_foods_pkey', 'p'),
      ('catalog_food_portions', 'catalog_food_portions_pkey', 'p'),
      ('catalog_food_portions', 'catalog_food_portions_food_id_key', 'u'),
      ('user_foods', 'user_foods_pkey', 'p'),
      ('user_foods', 'user_foods_user_id_id_key', 'u'),
      ('user_food_portions', 'user_food_portions_pkey', 'p'),
      ('user_food_portions', 'user_food_portions_user_food_id_key', 'u'),
      ('food_log_entries', 'food_log_entries_pkey', 'p'),
      ('food_log_entries', 'food_log_entries_user_id_profiles_fkey', 'f'),
      ('food_log_entries', 'food_log_entries_catalog_food_id_fkey', 'f'),
      ('food_log_entries', 'food_log_entries_catalog_food_portion_fkey', 'f'),
      ('food_log_entries', 'food_log_entries_user_food_fkey', 'f'),
      ('food_log_entries', 'food_log_entries_user_food_portion_fkey', 'f'),
      ('food_log_entries', 'food_log_entries_meal_context_valid', 'c'),
      ('food_log_entries', 'food_log_entries_source_xor', 'c'),
      ('food_log_entries', 'food_log_entries_source_portion_consistent', 'c'),
      ('food_log_entries', 'food_log_entries_source_snapshot_consistent', 'c'),
      ('food_log_entries', 'food_log_entries_quantity_grams_range', 'c'),
      ('food_log_entries', 'food_log_entries_portion_snapshot_consistent', 'c'),
      ('food_log_entries', 'food_log_entries_calories_snapshot_calculated', 'c'),
      ('food_log_entries', 'food_log_entries_carbohydrate_snapshot_calculated', 'c'),
      ('food_log_entries', 'food_log_entries_protein_snapshot_calculated', 'c'),
      ('food_log_entries', 'food_log_entries_fat_snapshot_calculated', 'c'),
      ('food_log_entries', 'food_log_entries_version_positive', 'c'),
      ('food_mutation_receipts', 'food_mutation_receipts_pkey', 'p'),
      ('food_mutation_receipts', 'food_mutation_receipts_user_id_profiles_fkey', 'f'),
      ('food_mutation_receipts', 'food_mutation_receipts_operation_allowed', 'c'),
      ('food_mutation_receipts', 'food_mutation_receipts_request_payload_object', 'c'),
      ('food_mutation_receipts', 'food_mutation_receipts_request_payload_size', 'c'),
      ('food_mutation_receipts', 'food_mutation_receipts_result_version_positive', 'c')
  )
  select
    pg_catalog.count(*)::integer,
    pg_catalog.count(constraint_row.oid)::integer
  into v_expected_constraint_count, v_matching_constraint_count
  from required_constraints as expected
  left join pg_catalog.pg_namespace as namespace
    on namespace.nspname = 'public'
  left join pg_catalog.pg_class as relation
    on relation.relnamespace = namespace.oid
   and relation.relname = expected.table_name
   and relation.relkind = 'r'
  left join pg_catalog.pg_constraint as constraint_row
    on constraint_row.conrelid = relation.oid
   and constraint_row.conname = expected.constraint_name
   and constraint_row.contype::text = expected.constraint_type
   and constraint_row.convalidated;

  if v_matching_constraint_count <> v_expected_constraint_count then
    raise exception using
      errcode = '55000',
      message = 'required food constraint drifted';
  end if;

  if not exists (
    select 1
    from pg_catalog.pg_trigger as trigger_row
    join pg_catalog.pg_class as relation
      on relation.oid = trigger_row.tgrelid
    join pg_catalog.pg_namespace as namespace
      on namespace.oid = relation.relnamespace
    where namespace.nspname = 'public'
      and relation.relname = 'food_log_entries'
      and trigger_row.tgname = 'set_food_log_entries_updated_at'
      and not trigger_row.tgisinternal
      and trigger_row.tgenabled = 'O'
      and trigger_row.tgtype = 19
      and trigger_row.tgfoid = pg_catalog.to_regprocedure(
        'public.set_updated_at()'
      )
  ) then
    raise exception using
      errcode = '55000',
      message = 'required food log trigger drifted';
  end if;

  if exists (
    select 1
    from pg_catalog.pg_proc as function_row
    join pg_catalog.pg_namespace as namespace
      on namespace.oid = function_row.pronamespace
    where namespace.nspname = 'public'
      and function_row.proname in (
        'log_food_entry',
        'update_food_log_entry',
        'delete_food_log_entry'
      )
  ) then
    raise exception using
      errcode = '55000',
      message = '4B2b food function already exists';
  end if;

  if exists (
    select 1
    from public.food_mutation_receipts as receipt
    where receipt.operation in (
      'log_food_entry',
      'update_food_log_entry',
      'delete_food_log_entry'
    )
  ) then
    raise exception using
      errcode = '55000',
      message = 'unexpected 4B2b receipt exists';
  end if;

  foreach v_signature in array array[
    'public.search_foods(text,integer,integer)',
    'public.save_user_food(uuid,integer,text,text,text,numeric,numeric,numeric,numeric,text,numeric,text,numeric,text[],uuid)',
    'public.archive_user_food(uuid,integer,uuid)'
  ]
  loop
    v_function := pg_catalog.to_regprocedure(v_signature);
    if v_function is null then
      raise exception using
        errcode = '55000',
        message = 'required 4B2a food function is missing';
    end if;
    if pg_catalog.pg_get_userbyid(
      (select function_row.proowner
       from pg_catalog.pg_proc as function_row
       where function_row.oid = v_function)
    ) <> 'postgres' then
      raise exception using
        errcode = '55000',
        message = 'required 4B2a function owner drifted';
    end if;
  end loop;

  foreach v_signature in array array[
    'public.save_user_food(uuid,integer,text,text,text,numeric,numeric,numeric,numeric,text,numeric,text,numeric,text[],uuid)',
    'public.archive_user_food(uuid,integer,uuid)'
  ]
  loop
    v_function := pg_catalog.to_regprocedure(v_signature);
    if pg_catalog.strpos(
      pg_catalog.lower(pg_catalog.pg_get_functiondef(v_function)),
      'errcode = ''pt409'', message = ''stale version'''
    ) = 0 or pg_catalog.strpos(
      pg_catalog.lower(pg_catalog.pg_get_functiondef(v_function)),
      'errcode = ''40001'', message = ''stale version'''
    ) > 0 then
      raise exception using
        errcode = '55000',
        message = 'required 4B2a stale contract drifted';
    end if;
  end loop;

  select pg_catalog.count(*)::integer
  into v_active_backend_count
  from pg_catalog.pg_stat_activity as activity
  where activity.pid <> pg_catalog.pg_backend_pid()
    and activity.backend_type = 'client backend'
    and activity.state = 'active'
    and activity.application_name ilike 'PostgREST%'
    and coalesce(activity.query, '') ~* (
      'search_foods|save_user_food|archive_user_food|log_food_entry|'
      'update_food_log_entry|delete_food_log_entry'
    );

  if v_active_backend_count <> 0 then
    raise exception using
      errcode = '55000',
      message = 'active food RPC backend exists';
  end if;
end;
$migration$;

create function public.log_food_entry(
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
returns table (
  resource_id uuid,
  result_version integer,
  replayed boolean
)
language plpgsql
volatile
parallel unsafe
called on null input
security definer
not leakproof
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_quantity_grams numeric;
  v_meal_kind text;
  v_diary_date_text text;
  v_consumed_time_text text;
  v_payload jsonb;
  v_receipt public.food_mutation_receipts%rowtype;
  v_utc_today date;
  v_food_name text;
  v_brand text;
  v_source_kind text;
  v_source_reference text;
  v_source_version text;
  v_portion_label text;
  v_portion_grams numeric;
  v_portion_estimated boolean;
  v_nutrition_estimated boolean;
  v_calories_per_100g numeric;
  v_carbohydrate_per_100g numeric;
  v_protein_per_100g numeric;
  v_fat_per_100g numeric;
  v_calories numeric;
  v_carbohydrate numeric;
  v_protein numeric;
  v_fat numeric;
begin
  if v_user_id is null then
    raise exception using errcode = '28000', message = 'authentication required';
  end if;

  if p_idempotency_key is null then
    raise exception using errcode = '22023', message = 'invalid idempotency key';
  end if;

  if p_quantity_grams is null
    or p_quantity_grams::text in ('NaN', 'Infinity', '-Infinity')
    or p_quantity_grams <= 0
    or p_quantity_grams > 5000
  then
    raise exception using errcode = '22023', message = 'invalid quantity';
  end if;

  v_quantity_grams := pg_catalog.round(p_quantity_grams, 4);
  if v_quantity_grams <= 0 or v_quantity_grams > 5000 then
    raise exception using errcode = '22023', message = 'invalid quantity';
  end if;

  v_meal_kind := pg_catalog.btrim(p_meal_kind);
  v_diary_date_text := pg_catalog.to_char(
    cast(p_diary_date as timestamp without time zone),
    'YYYY-MM-DD'
  );
  v_consumed_time_text := pg_catalog.to_char(
    date '2000-01-01' + p_consumed_time,
    'HH24:MI:SS.US'
  );

  v_payload := pg_catalog.jsonb_build_object(
    'catalog_food_id', p_catalog_food_id,
    'catalog_food_portion_id', p_catalog_food_portion_id,
    'user_food_id', p_user_food_id,
    'user_food_portion_id', p_user_food_portion_id,
    'quantity_grams', v_quantity_grams,
    'diary_date', v_diary_date_text,
    'meal_kind', v_meal_kind,
    'meal_number', p_meal_number,
    'consumed_time', v_consumed_time_text
  );

  if pg_catalog.jsonb_typeof(v_payload) <> 'object'
    or pg_catalog.pg_column_size(v_payload) > 16384
  then
    raise exception using errcode = '22023', message = 'request too large';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtext(v_user_id::text),
    pg_catalog.hashtext(p_idempotency_key::text)
  );

  select
    receipt.user_id,
    receipt.idempotency_key,
    receipt.operation,
    receipt.request_payload,
    receipt.result_resource_id,
    receipt.result_version,
    receipt.created_at
  into v_receipt
  from public.food_mutation_receipts as receipt
  where receipt.user_id = v_user_id
    and receipt.idempotency_key = p_idempotency_key
  for update of receipt;

  if found then
    if v_receipt.operation = 'log_food_entry'
      and v_receipt.request_payload = v_payload
    then
      if v_receipt.result_resource_id is null
        or v_receipt.result_version is null
        or v_receipt.result_version < 1
      then
        raise exception using
          errcode = '55000',
          message = 'incomplete mutation receipt';
      end if;
      resource_id := v_receipt.result_resource_id;
      result_version := v_receipt.result_version;
      replayed := true;
      return next;
      return;
    end if;
    raise exception using errcode = '23505', message = 'idempotency key conflict';
  end if;

  if p_diary_date is null
    or not coalesce(
      (
        v_meal_kind = 'meal'
        and p_meal_number between 1 and 8
      )
      or
      (
        v_meal_kind = 'snack'
        and p_meal_number is null
      ),
      false
    )
    or ((p_catalog_food_id is not null) = (p_user_food_id is not null))
    or (p_catalog_food_id is not null and p_user_food_portion_id is not null)
    or (p_user_food_id is not null and p_catalog_food_portion_id is not null)
  then
    raise exception using errcode = '22023', message = 'invalid log input';
  end if;

  v_utc_today := pg_catalog.timezone(
    'UTC',
    pg_catalog.transaction_timestamp()
  )::date;
  if p_diary_date < v_utc_today - 366
    or p_diary_date > v_utc_today + 1
  then
    raise exception using errcode = '22023', message = 'date out of range';
  end if;

  if p_catalog_food_id is not null then
    v_source_kind := 'catalog';
    if p_catalog_food_portion_id is null then
      select
        food.display_name,
        food.brand,
        food.source_reference,
        food.source_version,
        food.nutrition_estimated,
        food.calories_per_100g,
        food.carbohydrate_per_100g,
        food.protein_per_100g,
        food.fat_per_100g
      into
        v_food_name,
        v_brand,
        v_source_reference,
        v_source_version,
        v_nutrition_estimated,
        v_calories_per_100g,
        v_carbohydrate_per_100g,
        v_protein_per_100g,
        v_fat_per_100g
      from public.catalog_foods as food
      where food.id = p_catalog_food_id
        and food.review_status = 'published'
        and food.retired_at is null
      for share of food;
      v_portion_label := null;
      v_portion_grams := null;
      v_portion_estimated := false;
    else
      select
        food.display_name,
        food.brand,
        food.source_reference,
        food.source_version,
        food.nutrition_estimated,
        food.calories_per_100g,
        food.carbohydrate_per_100g,
        food.protein_per_100g,
        food.fat_per_100g,
        portion.label,
        portion.gram_weight,
        portion.is_estimated
      into
        v_food_name,
        v_brand,
        v_source_reference,
        v_source_version,
        v_nutrition_estimated,
        v_calories_per_100g,
        v_carbohydrate_per_100g,
        v_protein_per_100g,
        v_fat_per_100g,
        v_portion_label,
        v_portion_grams,
        v_portion_estimated
      from public.catalog_foods as food
      join public.catalog_food_portions as portion
        on portion.catalog_food_id = food.id
      where food.id = p_catalog_food_id
        and portion.id = p_catalog_food_portion_id
        and portion.catalog_food_id = food.id
        and food.review_status = 'published'
        and food.retired_at is null
        and portion.is_active
      for share of food, portion;
    end if;
  else
    v_source_kind := 'user';
    v_nutrition_estimated := false;
    if p_user_food_portion_id is null then
      select
        food.display_name,
        food.brand,
        food.id::text,
        food.version::text,
        food.calories_per_100g,
        food.carbohydrate_per_100g,
        food.protein_per_100g,
        food.fat_per_100g
      into
        v_food_name,
        v_brand,
        v_source_reference,
        v_source_version,
        v_calories_per_100g,
        v_carbohydrate_per_100g,
        v_protein_per_100g,
        v_fat_per_100g
      from public.user_foods as food
      where food.id = p_user_food_id
        and food.user_id = v_user_id
        and food.archived_at is null
      for share of food;
      v_portion_label := null;
      v_portion_grams := null;
      v_portion_estimated := false;
    else
      select
        food.display_name,
        food.brand,
        food.id::text,
        food.version::text,
        food.calories_per_100g,
        food.carbohydrate_per_100g,
        food.protein_per_100g,
        food.fat_per_100g,
        portion.label,
        portion.gram_weight,
        portion.is_estimated
      into
        v_food_name,
        v_brand,
        v_source_reference,
        v_source_version,
        v_calories_per_100g,
        v_carbohydrate_per_100g,
        v_protein_per_100g,
        v_fat_per_100g,
        v_portion_label,
        v_portion_grams,
        v_portion_estimated
      from public.user_foods as food
      join public.user_food_portions as portion
        on portion.user_id = food.user_id
       and portion.user_food_id = food.id
      where food.id = p_user_food_id
        and food.user_id = v_user_id
        and food.archived_at is null
        and portion.id = p_user_food_portion_id
        and portion.user_id = v_user_id
        and portion.user_food_id = food.id
        and portion.is_active
      for share of food, portion;
    end if;
  end if;

  if not found then
    raise exception using errcode = 'P0002', message = 'resource unavailable';
  end if;

  v_calories := pg_catalog.round(
    v_calories_per_100g * v_quantity_grams / 100,
    4
  );
  v_carbohydrate := pg_catalog.round(
    v_carbohydrate_per_100g * v_quantity_grams / 100,
    4
  );
  v_protein := pg_catalog.round(
    v_protein_per_100g * v_quantity_grams / 100,
    4
  );
  v_fat := pg_catalog.round(
    v_fat_per_100g * v_quantity_grams / 100,
    4
  );

  insert into public.food_log_entries as entry (
    user_id,
    diary_date,
    meal_kind,
    meal_number,
    consumed_time,
    catalog_food_id,
    catalog_food_portion_id,
    user_food_id,
    user_food_portion_id,
    quantity_grams,
    food_name_snapshot,
    brand_snapshot,
    source_kind_snapshot,
    source_reference_snapshot,
    source_version_snapshot,
    portion_label_snapshot,
    portion_grams_snapshot,
    portion_estimated_snapshot,
    nutrition_estimated_snapshot,
    calories_per_100g_snapshot,
    carbohydrate_per_100g_snapshot,
    protein_per_100g_snapshot,
    fat_per_100g_snapshot,
    calories_snapshot,
    carbohydrate_snapshot,
    protein_snapshot,
    fat_snapshot
  ) values (
    v_user_id,
    p_diary_date,
    v_meal_kind,
    p_meal_number,
    p_consumed_time,
    p_catalog_food_id,
    p_catalog_food_portion_id,
    p_user_food_id,
    p_user_food_portion_id,
    v_quantity_grams,
    v_food_name,
    v_brand,
    v_source_kind,
    v_source_reference,
    v_source_version,
    v_portion_label,
    v_portion_grams,
    v_portion_estimated,
    v_nutrition_estimated,
    v_calories_per_100g,
    v_carbohydrate_per_100g,
    v_protein_per_100g,
    v_fat_per_100g,
    v_calories,
    v_carbohydrate,
    v_protein,
    v_fat
  )
  returning entry.id, entry.version into resource_id, result_version;

  insert into public.food_mutation_receipts as receipt (
    user_id,
    idempotency_key,
    operation,
    request_payload,
    result_resource_id,
    result_version
  ) values (
    v_user_id,
    p_idempotency_key,
    'log_food_entry',
    v_payload,
    resource_id,
    result_version
  );

  replayed := false;
  return next;
end;
$function$;

create function public.update_food_log_entry(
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
returns table (
  resource_id uuid,
  result_version integer,
  replayed boolean
)
language plpgsql
volatile
parallel unsafe
called on null input
security definer
not leakproof
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_quantity_grams numeric;
  v_meal_kind text;
  v_diary_date_text text;
  v_consumed_time_text text;
  v_payload jsonb;
  v_receipt public.food_mutation_receipts%rowtype;
  v_entry public.food_log_entries%rowtype;
  v_utc_today date;
  v_food_name text;
  v_brand text;
  v_source_kind text;
  v_source_reference text;
  v_source_version text;
  v_portion_label text;
  v_portion_grams numeric;
  v_portion_estimated boolean;
  v_nutrition_estimated boolean;
  v_calories_per_100g numeric;
  v_carbohydrate_per_100g numeric;
  v_protein_per_100g numeric;
  v_fat_per_100g numeric;
  v_calories numeric;
  v_carbohydrate numeric;
  v_protein numeric;
  v_fat numeric;
  v_is_noop boolean;
begin
  if v_user_id is null then
    raise exception using errcode = '28000', message = 'authentication required';
  end if;

  if p_idempotency_key is null then
    raise exception using errcode = '22023', message = 'invalid idempotency key';
  end if;

  if p_quantity_grams is null
    or p_quantity_grams::text in ('NaN', 'Infinity', '-Infinity')
    or p_quantity_grams <= 0
    or p_quantity_grams > 5000
  then
    raise exception using errcode = '22023', message = 'invalid quantity';
  end if;

  v_quantity_grams := pg_catalog.round(p_quantity_grams, 4);
  if v_quantity_grams <= 0 or v_quantity_grams > 5000 then
    raise exception using errcode = '22023', message = 'invalid quantity';
  end if;

  v_meal_kind := pg_catalog.btrim(p_meal_kind);
  v_diary_date_text := pg_catalog.to_char(
    cast(p_diary_date as timestamp without time zone),
    'YYYY-MM-DD'
  );
  v_consumed_time_text := pg_catalog.to_char(
    date '2000-01-01' + p_consumed_time,
    'HH24:MI:SS.US'
  );

  v_payload := pg_catalog.jsonb_build_object(
    'food_log_entry_id', p_food_log_entry_id,
    'expected_version', p_expected_version,
    'catalog_food_id', p_catalog_food_id,
    'catalog_food_portion_id', p_catalog_food_portion_id,
    'user_food_id', p_user_food_id,
    'user_food_portion_id', p_user_food_portion_id,
    'quantity_grams', v_quantity_grams,
    'diary_date', v_diary_date_text,
    'meal_kind', v_meal_kind,
    'meal_number', p_meal_number,
    'consumed_time', v_consumed_time_text
  );

  if pg_catalog.jsonb_typeof(v_payload) <> 'object'
    or pg_catalog.pg_column_size(v_payload) > 16384
  then
    raise exception using errcode = '22023', message = 'request too large';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtext(v_user_id::text),
    pg_catalog.hashtext(p_idempotency_key::text)
  );

  select
    receipt.user_id,
    receipt.idempotency_key,
    receipt.operation,
    receipt.request_payload,
    receipt.result_resource_id,
    receipt.result_version,
    receipt.created_at
  into v_receipt
  from public.food_mutation_receipts as receipt
  where receipt.user_id = v_user_id
    and receipt.idempotency_key = p_idempotency_key
  for update of receipt;

  if found then
    if v_receipt.operation = 'update_food_log_entry'
      and v_receipt.request_payload = v_payload
    then
      if v_receipt.result_resource_id is null
        or v_receipt.result_version is null
        or v_receipt.result_version < 1
      then
        raise exception using
          errcode = '55000',
          message = 'incomplete mutation receipt';
      end if;
      resource_id := v_receipt.result_resource_id;
      result_version := v_receipt.result_version;
      replayed := true;
      return next;
      return;
    end if;
    raise exception using errcode = '23505', message = 'idempotency key conflict';
  end if;

  if p_food_log_entry_id is null
    or p_expected_version is null
    or p_expected_version < 1
    or p_diary_date is null
    or not coalesce(
      (
        v_meal_kind = 'meal'
        and p_meal_number between 1 and 8
      )
      or
      (
        v_meal_kind = 'snack'
        and p_meal_number is null
      ),
      false
    )
    or ((p_catalog_food_id is not null) = (p_user_food_id is not null))
    or (p_catalog_food_id is not null and p_user_food_portion_id is not null)
    or (p_user_food_id is not null and p_catalog_food_portion_id is not null)
  then
    raise exception using errcode = '22023', message = 'invalid update input';
  end if;

  select
    entry.id,
    entry.user_id,
    entry.diary_date,
    entry.meal_kind,
    entry.meal_number,
    entry.consumed_time,
    entry.logged_at,
    entry.updated_at,
    entry.version,
    entry.catalog_food_id,
    entry.catalog_food_portion_id,
    entry.user_food_id,
    entry.user_food_portion_id,
    entry.quantity_grams,
    entry.food_name_snapshot,
    entry.brand_snapshot,
    entry.source_kind_snapshot,
    entry.source_reference_snapshot,
    entry.source_version_snapshot,
    entry.portion_label_snapshot,
    entry.portion_grams_snapshot,
    entry.portion_estimated_snapshot,
    entry.nutrition_estimated_snapshot,
    entry.calories_per_100g_snapshot,
    entry.carbohydrate_per_100g_snapshot,
    entry.protein_per_100g_snapshot,
    entry.fat_per_100g_snapshot,
    entry.calories_snapshot,
    entry.carbohydrate_snapshot,
    entry.protein_snapshot,
    entry.fat_snapshot
  into v_entry
  from public.food_log_entries as entry
  where entry.id = p_food_log_entry_id
    and entry.user_id = v_user_id
  for update of entry;

  if not found then
    raise exception using errcode = 'P0002', message = 'resource unavailable';
  end if;
  if v_entry.version <> p_expected_version then
    raise exception using errcode = 'PT409', message = 'stale version';
  end if;

  v_utc_today := pg_catalog.timezone(
    'UTC',
    pg_catalog.transaction_timestamp()
  )::date;
  if p_diary_date is distinct from v_entry.diary_date
    and (
      p_diary_date < v_utc_today - 366
      or p_diary_date > v_utc_today + 1
    )
  then
    raise exception using errcode = '22023', message = 'date out of range';
  end if;

  if p_catalog_food_id is not null then
    v_source_kind := 'catalog';
    if p_catalog_food_portion_id is null then
      select
        food.display_name,
        food.brand,
        food.source_reference,
        food.source_version,
        food.nutrition_estimated,
        food.calories_per_100g,
        food.carbohydrate_per_100g,
        food.protein_per_100g,
        food.fat_per_100g
      into
        v_food_name,
        v_brand,
        v_source_reference,
        v_source_version,
        v_nutrition_estimated,
        v_calories_per_100g,
        v_carbohydrate_per_100g,
        v_protein_per_100g,
        v_fat_per_100g
      from public.catalog_foods as food
      where food.id = p_catalog_food_id
        and food.review_status = 'published'
        and food.retired_at is null
      for share of food;
      v_portion_label := null;
      v_portion_grams := null;
      v_portion_estimated := false;
    else
      select
        food.display_name,
        food.brand,
        food.source_reference,
        food.source_version,
        food.nutrition_estimated,
        food.calories_per_100g,
        food.carbohydrate_per_100g,
        food.protein_per_100g,
        food.fat_per_100g,
        portion.label,
        portion.gram_weight,
        portion.is_estimated
      into
        v_food_name,
        v_brand,
        v_source_reference,
        v_source_version,
        v_nutrition_estimated,
        v_calories_per_100g,
        v_carbohydrate_per_100g,
        v_protein_per_100g,
        v_fat_per_100g,
        v_portion_label,
        v_portion_grams,
        v_portion_estimated
      from public.catalog_foods as food
      join public.catalog_food_portions as portion
        on portion.catalog_food_id = food.id
      where food.id = p_catalog_food_id
        and portion.id = p_catalog_food_portion_id
        and portion.catalog_food_id = food.id
        and food.review_status = 'published'
        and food.retired_at is null
        and portion.is_active
      for share of food, portion;
    end if;
  else
    v_source_kind := 'user';
    v_nutrition_estimated := false;
    if p_user_food_portion_id is null then
      select
        food.display_name,
        food.brand,
        food.id::text,
        food.version::text,
        food.calories_per_100g,
        food.carbohydrate_per_100g,
        food.protein_per_100g,
        food.fat_per_100g
      into
        v_food_name,
        v_brand,
        v_source_reference,
        v_source_version,
        v_calories_per_100g,
        v_carbohydrate_per_100g,
        v_protein_per_100g,
        v_fat_per_100g
      from public.user_foods as food
      where food.id = p_user_food_id
        and food.user_id = v_user_id
        and food.archived_at is null
      for share of food;
      v_portion_label := null;
      v_portion_grams := null;
      v_portion_estimated := false;
    else
      select
        food.display_name,
        food.brand,
        food.id::text,
        food.version::text,
        food.calories_per_100g,
        food.carbohydrate_per_100g,
        food.protein_per_100g,
        food.fat_per_100g,
        portion.label,
        portion.gram_weight,
        portion.is_estimated
      into
        v_food_name,
        v_brand,
        v_source_reference,
        v_source_version,
        v_calories_per_100g,
        v_carbohydrate_per_100g,
        v_protein_per_100g,
        v_fat_per_100g,
        v_portion_label,
        v_portion_grams,
        v_portion_estimated
      from public.user_foods as food
      join public.user_food_portions as portion
        on portion.user_id = food.user_id
       and portion.user_food_id = food.id
      where food.id = p_user_food_id
        and food.user_id = v_user_id
        and food.archived_at is null
        and portion.id = p_user_food_portion_id
        and portion.user_id = v_user_id
        and portion.user_food_id = food.id
        and portion.is_active
      for share of food, portion;
    end if;
  end if;

  if not found then
    raise exception using errcode = 'P0002', message = 'resource unavailable';
  end if;

  v_calories := pg_catalog.round(
    v_calories_per_100g * v_quantity_grams / 100,
    4
  );
  v_carbohydrate := pg_catalog.round(
    v_carbohydrate_per_100g * v_quantity_grams / 100,
    4
  );
  v_protein := pg_catalog.round(
    v_protein_per_100g * v_quantity_grams / 100,
    4
  );
  v_fat := pg_catalog.round(
    v_fat_per_100g * v_quantity_grams / 100,
    4
  );

  v_is_noop :=
    v_entry.diary_date is not distinct from p_diary_date
    and v_entry.meal_kind is not distinct from v_meal_kind
    and v_entry.meal_number is not distinct from p_meal_number
    and v_entry.consumed_time is not distinct from p_consumed_time
    and v_entry.catalog_food_id is not distinct from p_catalog_food_id
    and v_entry.catalog_food_portion_id is not distinct from
      p_catalog_food_portion_id
    and v_entry.user_food_id is not distinct from p_user_food_id
    and v_entry.user_food_portion_id is not distinct from
      p_user_food_portion_id
    and v_entry.quantity_grams is not distinct from v_quantity_grams
    and v_entry.food_name_snapshot is not distinct from v_food_name
    and v_entry.brand_snapshot is not distinct from v_brand
    and v_entry.source_kind_snapshot is not distinct from v_source_kind
    and v_entry.source_reference_snapshot is not distinct from
      v_source_reference
    and v_entry.source_version_snapshot is not distinct from v_source_version
    and v_entry.portion_label_snapshot is not distinct from v_portion_label
    and v_entry.portion_grams_snapshot is not distinct from v_portion_grams
    and v_entry.portion_estimated_snapshot is not distinct from
      v_portion_estimated
    and v_entry.nutrition_estimated_snapshot is not distinct from
      v_nutrition_estimated
    and v_entry.calories_per_100g_snapshot is not distinct from
      v_calories_per_100g
    and v_entry.carbohydrate_per_100g_snapshot is not distinct from
      v_carbohydrate_per_100g
    and v_entry.protein_per_100g_snapshot is not distinct from
      v_protein_per_100g
    and v_entry.fat_per_100g_snapshot is not distinct from v_fat_per_100g
    and v_entry.calories_snapshot is not distinct from v_calories
    and v_entry.carbohydrate_snapshot is not distinct from v_carbohydrate
    and v_entry.protein_snapshot is not distinct from v_protein
    and v_entry.fat_snapshot is not distinct from v_fat;

  resource_id := p_food_log_entry_id;
  if v_is_noop then
    result_version := v_entry.version;
  else
    update public.food_log_entries as entry
    set
      diary_date = p_diary_date,
      meal_kind = v_meal_kind,
      meal_number = p_meal_number,
      consumed_time = p_consumed_time,
      catalog_food_id = p_catalog_food_id,
      catalog_food_portion_id = p_catalog_food_portion_id,
      user_food_id = p_user_food_id,
      user_food_portion_id = p_user_food_portion_id,
      quantity_grams = v_quantity_grams,
      food_name_snapshot = v_food_name,
      brand_snapshot = v_brand,
      source_kind_snapshot = v_source_kind,
      source_reference_snapshot = v_source_reference,
      source_version_snapshot = v_source_version,
      portion_label_snapshot = v_portion_label,
      portion_grams_snapshot = v_portion_grams,
      portion_estimated_snapshot = v_portion_estimated,
      nutrition_estimated_snapshot = v_nutrition_estimated,
      calories_per_100g_snapshot = v_calories_per_100g,
      carbohydrate_per_100g_snapshot = v_carbohydrate_per_100g,
      protein_per_100g_snapshot = v_protein_per_100g,
      fat_per_100g_snapshot = v_fat_per_100g,
      calories_snapshot = v_calories,
      carbohydrate_snapshot = v_carbohydrate,
      protein_snapshot = v_protein,
      fat_snapshot = v_fat,
      version = entry.version + 1
    where entry.id = p_food_log_entry_id
      and entry.user_id = v_user_id
    returning entry.version into result_version;
  end if;

  insert into public.food_mutation_receipts as receipt (
    user_id,
    idempotency_key,
    operation,
    request_payload,
    result_resource_id,
    result_version
  ) values (
    v_user_id,
    p_idempotency_key,
    'update_food_log_entry',
    v_payload,
    resource_id,
    result_version
  );

  replayed := false;
  return next;
end;
$function$;

create function public.delete_food_log_entry(
  p_food_log_entry_id uuid,
  p_expected_version integer,
  p_idempotency_key uuid
)
returns table (
  resource_id uuid,
  result_version integer,
  replayed boolean
)
language plpgsql
volatile
parallel unsafe
called on null input
security definer
not leakproof
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_payload jsonb;
  v_receipt public.food_mutation_receipts%rowtype;
  v_locked_entry_id uuid;
  v_locked_version integer;
  v_deleted_count integer;
begin
  if v_user_id is null then
    raise exception using errcode = '28000', message = 'authentication required';
  end if;

  if p_idempotency_key is null then
    raise exception using errcode = '22023', message = 'invalid idempotency key';
  end if;

  v_payload := pg_catalog.jsonb_build_object(
    'food_log_entry_id', p_food_log_entry_id,
    'expected_version', p_expected_version
  );

  if pg_catalog.jsonb_typeof(v_payload) <> 'object'
    or pg_catalog.pg_column_size(v_payload) > 16384
  then
    raise exception using errcode = '22023', message = 'request too large';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtext(v_user_id::text),
    pg_catalog.hashtext(p_idempotency_key::text)
  );

  select
    receipt.user_id,
    receipt.idempotency_key,
    receipt.operation,
    receipt.request_payload,
    receipt.result_resource_id,
    receipt.result_version,
    receipt.created_at
  into v_receipt
  from public.food_mutation_receipts as receipt
  where receipt.user_id = v_user_id
    and receipt.idempotency_key = p_idempotency_key
  for update of receipt;

  if found then
    if v_receipt.operation = 'delete_food_log_entry'
      and v_receipt.request_payload = v_payload
    then
      if v_receipt.result_resource_id is null
        or v_receipt.result_version is not null
      then
        raise exception using
          errcode = '55000',
          message = 'incomplete mutation receipt';
      end if;
      resource_id := v_receipt.result_resource_id;
      result_version := null;
      replayed := true;
      return next;
      return;
    end if;
    raise exception using errcode = '23505', message = 'idempotency key conflict';
  end if;

  if p_food_log_entry_id is null
    or p_expected_version is null
    or p_expected_version < 1
  then
    raise exception using errcode = '22023', message = 'invalid delete input';
  end if;

  select entry.id, entry.version
  into v_locked_entry_id, v_locked_version
  from public.food_log_entries as entry
  where entry.id = p_food_log_entry_id
    and entry.user_id = v_user_id
  for update of entry;

  resource_id := p_food_log_entry_id;
  result_version := null;

  if found then
    if v_locked_version <> p_expected_version then
      raise exception using errcode = 'PT409', message = 'stale version';
    end if;

    delete from public.food_log_entries as entry
    where entry.id = v_locked_entry_id
      and entry.user_id = v_user_id;
    get diagnostics v_deleted_count = row_count;
    if v_deleted_count <> 1 then
      raise exception using
        errcode = '55000',
        message = 'food log delete invariant failed';
    end if;
  end if;

  insert into public.food_mutation_receipts as receipt (
    user_id,
    idempotency_key,
    operation,
    request_payload,
    result_resource_id,
    result_version
  ) values (
    v_user_id,
    p_idempotency_key,
    'delete_food_log_entry',
    v_payload,
    resource_id,
    null
  );

  replayed := false;
  return next;
end;
$function$;

alter function public.log_food_entry(
  uuid,
  uuid,
  uuid,
  uuid,
  numeric,
  date,
  text,
  integer,
  time without time zone,
  uuid
) owner to postgres;
alter function public.update_food_log_entry(
  uuid,
  integer,
  uuid,
  uuid,
  uuid,
  uuid,
  numeric,
  date,
  text,
  integer,
  time without time zone,
  uuid
) owner to postgres;
alter function public.delete_food_log_entry(uuid, integer, uuid)
owner to postgres;

revoke all privileges on function public.log_food_entry(
  uuid,
  uuid,
  uuid,
  uuid,
  numeric,
  date,
  text,
  integer,
  time without time zone,
  uuid
) from public;
revoke all privileges on function public.log_food_entry(
  uuid,
  uuid,
  uuid,
  uuid,
  numeric,
  date,
  text,
  integer,
  time without time zone,
  uuid
) from anon;
revoke all privileges on function public.log_food_entry(
  uuid,
  uuid,
  uuid,
  uuid,
  numeric,
  date,
  text,
  integer,
  time without time zone,
  uuid
) from authenticated;
revoke all privileges on function public.log_food_entry(
  uuid,
  uuid,
  uuid,
  uuid,
  numeric,
  date,
  text,
  integer,
  time without time zone,
  uuid
) from service_role;
grant execute on function public.log_food_entry(
  uuid,
  uuid,
  uuid,
  uuid,
  numeric,
  date,
  text,
  integer,
  time without time zone,
  uuid
) to authenticated;
grant execute on function public.log_food_entry(
  uuid,
  uuid,
  uuid,
  uuid,
  numeric,
  date,
  text,
  integer,
  time without time zone,
  uuid
) to service_role;

revoke all privileges on function public.update_food_log_entry(
  uuid,
  integer,
  uuid,
  uuid,
  uuid,
  uuid,
  numeric,
  date,
  text,
  integer,
  time without time zone,
  uuid
) from public;
revoke all privileges on function public.update_food_log_entry(
  uuid,
  integer,
  uuid,
  uuid,
  uuid,
  uuid,
  numeric,
  date,
  text,
  integer,
  time without time zone,
  uuid
) from anon;
revoke all privileges on function public.update_food_log_entry(
  uuid,
  integer,
  uuid,
  uuid,
  uuid,
  uuid,
  numeric,
  date,
  text,
  integer,
  time without time zone,
  uuid
) from authenticated;
revoke all privileges on function public.update_food_log_entry(
  uuid,
  integer,
  uuid,
  uuid,
  uuid,
  uuid,
  numeric,
  date,
  text,
  integer,
  time without time zone,
  uuid
) from service_role;
grant execute on function public.update_food_log_entry(
  uuid,
  integer,
  uuid,
  uuid,
  uuid,
  uuid,
  numeric,
  date,
  text,
  integer,
  time without time zone,
  uuid
) to authenticated;
grant execute on function public.update_food_log_entry(
  uuid,
  integer,
  uuid,
  uuid,
  uuid,
  uuid,
  numeric,
  date,
  text,
  integer,
  time without time zone,
  uuid
) to service_role;

revoke all privileges on function public.delete_food_log_entry(
  uuid,
  integer,
  uuid
) from public;
revoke all privileges on function public.delete_food_log_entry(
  uuid,
  integer,
  uuid
) from anon;
revoke all privileges on function public.delete_food_log_entry(
  uuid,
  integer,
  uuid
) from authenticated;
revoke all privileges on function public.delete_food_log_entry(
  uuid,
  integer,
  uuid
) from service_role;
grant execute on function public.delete_food_log_entry(
  uuid,
  integer,
  uuid
) to authenticated;
grant execute on function public.delete_food_log_entry(
  uuid,
  integer,
  uuid
) to service_role;

commit;
