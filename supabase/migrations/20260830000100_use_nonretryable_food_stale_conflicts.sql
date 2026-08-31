begin;

-- SQLSTATE 40001 is reserved for retryable serialization failures. These
-- deterministic optimistic-concurrency conflicts use PostgREST's PT409
-- contract so infrastructure retry layers return HTTP 409 without replaying
-- a request that cannot succeed until the caller refreshes its version.

do $migration$
declare
  v_signature text;
  v_function oid;
begin
  foreach v_signature in array array[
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
      (select p.proowner from pg_catalog.pg_proc p where p.oid = v_function)
    ) <> 'postgres' then
      raise exception using
        errcode = '55000',
        message = 'required 4B2a food function owner drifted';
    end if;
    if pg_catalog.strpos(
      pg_catalog.pg_get_functiondef(v_function),
      'errcode = ''40001'', message = ''stale version'''
    ) = 0 then
      raise exception using
        errcode = '55000',
        message = 'required 4B2a stale contract drifted';
    end if;
  end loop;
end;
$migration$;

create or replace function public.save_user_food(
  p_user_food_id uuid,
  p_expected_version integer,
  p_display_name text,
  p_brand text,
  p_declaration_basis text,
  p_declared_calories numeric,
  p_declared_carbohydrate numeric,
  p_declared_protein numeric,
  p_declared_fat numeric,
  p_declared_serving_label text,
  p_declared_serving_grams numeric,
  p_default_portion_label text,
  p_default_portion_grams numeric,
  p_aliases text[],
  p_idempotency_key uuid
)
returns table (
  resource_id uuid,
  result_version integer,
  replayed boolean
)
language plpgsql
volatile
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_display_name text := pg_catalog.btrim(p_display_name);
  v_normalized_display_name text;
  v_brand text := pg_catalog.btrim(p_brand);
  v_normalized_brand text;
  v_basis text := pg_catalog.btrim(p_declaration_basis);
  v_declared_calories numeric(12, 4);
  v_declared_carbohydrate numeric(12, 4);
  v_declared_protein numeric(12, 4);
  v_declared_fat numeric(12, 4);
  v_serving_label text := pg_catalog.btrim(p_declared_serving_label);
  v_serving_grams numeric(9, 4);
  v_default_label text := pg_catalog.btrim(p_default_portion_label);
  v_default_normalized_label text;
  v_default_grams numeric(9, 4);
  v_calories_per_100g numeric;
  v_carbohydrate_per_100g numeric;
  v_protein_per_100g numeric;
  v_fat_per_100g numeric;
  v_alias text;
  v_normalized_alias text;
  v_alias_texts text[] := array[]::text[];
  v_normalized_aliases text[] := array[]::text[];
  v_current_aliases text[] := array[]::text[];
  v_payload jsonb;
  v_receipt public.food_mutation_receipts%rowtype;
  v_food public.user_foods%rowtype;
  v_default_portion public.user_food_portions%rowtype;
  v_has_default_portion boolean := false;
  v_scalar_changed boolean := false;
  v_aliases_changed boolean := false;
  v_portion_changed boolean := false;
  v_new_food_id uuid;
  v_index integer;
begin
  if v_user_id is null then
    raise exception using errcode = '28000', message = 'authentication required';
  end if;

  if p_idempotency_key is null
    or (
      p_user_food_id is null
      and p_expected_version is not null
    )
    or (
      p_user_food_id is not null
      and (p_expected_version is null or p_expected_version < 1)
    )
    or v_display_name is null
    or pg_catalog.char_length(v_display_name) not between 1 and 160
    or (
      p_brand is not null
      and pg_catalog.char_length(v_brand) not between 1 and 120
    )
    or v_basis is null
    or v_basis not in ('per_100g', 'serving')
    or p_declared_calories is null
    or p_declared_carbohydrate is null
    or p_declared_protein is null
    or p_declared_fat is null
    or p_declared_calories::text in ('NaN', 'Infinity', '-Infinity')
    or p_declared_carbohydrate::text in ('NaN', 'Infinity', '-Infinity')
    or p_declared_protein::text in ('NaN', 'Infinity', '-Infinity')
    or p_declared_fat::text in ('NaN', 'Infinity', '-Infinity')
    or p_declared_calories not between 0 and 100000
    or p_declared_carbohydrate not between 0 and 5000
    or p_declared_protein not between 0 and 5000
    or p_declared_fat not between 0 and 5000
    or coalesce(pg_catalog.cardinality(p_aliases), 0) > 20
  then
    raise exception using errcode = '22023', message = 'invalid food input';
  end if;

  v_normalized_display_name := public.normalize_food_search_text(
    v_display_name
  );
  if p_brand is not null then
    v_normalized_brand := public.normalize_food_search_text(v_brand);
  end if;

  if pg_catalog.char_length(v_normalized_display_name) not between 1 and 320
    or (
      p_brand is not null
      and pg_catalog.char_length(v_normalized_brand) not between 1 and 240
    )
  then
    raise exception using errcode = '22023', message = 'invalid food input';
  end if;

  if v_basis = 'per_100g' then
    if p_declared_serving_label is not null
      or p_declared_serving_grams is not null
      or ((v_default_label is null) <> (p_default_portion_grams is null))
      or (
        v_default_label is not null
        and pg_catalog.char_length(v_default_label) > 80
      )
      or (
        p_default_portion_grams is not null
        and (
          p_default_portion_grams::text in ('NaN', 'Infinity', '-Infinity')
          or p_default_portion_grams <= 0
          or p_default_portion_grams > 5000
        )
      )
    then
      raise exception using errcode = '22023', message = 'invalid food input';
    end if;

    v_declared_calories := pg_catalog.round(p_declared_calories, 4);
    v_declared_carbohydrate := pg_catalog.round(
      p_declared_carbohydrate,
      4
    );
    v_declared_protein := pg_catalog.round(p_declared_protein, 4);
    v_declared_fat := pg_catalog.round(p_declared_fat, 4);
    if p_default_portion_grams is not null then
      v_default_grams := pg_catalog.round(p_default_portion_grams, 4);
    end if;
    v_calories_per_100g := v_declared_calories;
    v_carbohydrate_per_100g := pg_catalog.round(
      v_declared_carbohydrate,
      4
    );
    v_protein_per_100g := v_declared_protein;
    v_fat_per_100g := v_declared_fat;
  else
    if v_serving_label is null
      or pg_catalog.char_length(v_serving_label) not between 1 and 80
      or p_declared_serving_grams is null
      or p_declared_serving_grams::text in ('NaN', 'Infinity', '-Infinity')
      or p_declared_serving_grams <= 0
      or p_declared_serving_grams > 5000
      or v_default_label is not null
      or p_default_portion_grams is not null
    then
      raise exception using errcode = '22023', message = 'invalid food input';
    end if;

    v_declared_calories := pg_catalog.round(p_declared_calories, 4);
    v_declared_carbohydrate := pg_catalog.round(
      p_declared_carbohydrate,
      4
    );
    v_declared_protein := pg_catalog.round(p_declared_protein, 4);
    v_declared_fat := pg_catalog.round(p_declared_fat, 4);
    v_serving_grams := pg_catalog.round(p_declared_serving_grams, 4);
    v_default_label := v_serving_label;
    v_default_grams := v_serving_grams;
    v_calories_per_100g := pg_catalog.round(
      v_declared_calories * 100 / v_serving_grams,
      4
    );
    v_carbohydrate_per_100g := pg_catalog.round(
      v_declared_carbohydrate * 100 / v_serving_grams,
      4
    );
    v_protein_per_100g := pg_catalog.round(
      v_declared_protein * 100 / v_serving_grams,
      4
    );
    v_fat_per_100g := pg_catalog.round(
      v_declared_fat * 100 / v_serving_grams,
      4
    );
  end if;

  if (v_serving_grams is not null and v_serving_grams <= 0)
    or (v_default_grams is not null and v_default_grams <= 0)
  then
    raise exception using errcode = '22023', message = 'invalid portion input';
  end if;

  if v_calories_per_100g > 2000
    or v_carbohydrate_per_100g > 100
    or v_protein_per_100g > 100
    or v_fat_per_100g > 100
  then
    raise exception using errcode = '22023', message = 'invalid nutrition input';
  end if;

  if v_default_label is not null then
    v_default_normalized_label := public.normalize_food_search_text(
      v_default_label
    );
    if pg_catalog.char_length(v_default_normalized_label) not between 1 and 160
    then
      raise exception using errcode = '22023', message = 'invalid portion input';
    end if;
  end if;

  foreach v_alias in array coalesce(p_aliases, array[]::text[])
  loop
    v_alias := pg_catalog.btrim(v_alias);
    v_normalized_alias := public.normalize_food_search_text(v_alias);
    if v_alias is null
      or pg_catalog.char_length(v_alias) not between 1 and 160
      or pg_catalog.char_length(v_normalized_alias) not between 1 and 320
    then
      raise exception using errcode = '22023', message = 'invalid alias input';
    end if;
  end loop;

  select
    coalesce(
      pg_catalog.array_agg(alias_value.alias_text order by alias_value.normalized_alias),
      array[]::text[]
    ),
    coalesce(
      pg_catalog.array_agg(
        alias_value.normalized_alias
        order by alias_value.normalized_alias
      ),
      array[]::text[]
    )
  into v_alias_texts, v_normalized_aliases
  from (
    select
      pg_catalog.min(pg_catalog.btrim(input_alias.alias_text)) as alias_text,
      public.normalize_food_search_text(
        pg_catalog.btrim(input_alias.alias_text)
      ) as normalized_alias
    from pg_catalog.unnest(
      coalesce(p_aliases, array[]::text[])
    ) as input_alias(alias_text)
    where public.normalize_food_search_text(
      pg_catalog.btrim(input_alias.alias_text)
    ) <> v_normalized_display_name
    group by public.normalize_food_search_text(
      pg_catalog.btrim(input_alias.alias_text)
    )
  ) as alias_value;

  v_payload := pg_catalog.jsonb_build_object(
    'user_food_id', p_user_food_id,
    'expected_version', p_expected_version,
    'display_name', v_display_name,
    'brand', v_brand,
    'declaration_basis', v_basis,
    'declared_calories', v_declared_calories,
    'declared_carbohydrate', v_declared_carbohydrate,
    'declared_protein', v_declared_protein,
    'declared_fat', v_declared_fat,
    'declared_serving_label', v_serving_label,
    'declared_serving_grams', v_serving_grams,
    'default_portion_label', v_default_label,
    'default_portion_grams', v_default_grams,
    'aliases', pg_catalog.to_jsonb(v_normalized_aliases)
  );

  if pg_catalog.pg_column_size(v_payload) > 16384 then
    raise exception using errcode = '22023', message = 'request too large';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtext(v_user_id::text),
    pg_catalog.hashtext(p_idempotency_key::text)
  );

  select receipt.*
  into v_receipt
  from public.food_mutation_receipts as receipt
  where receipt.user_id = v_user_id
    and receipt.idempotency_key = p_idempotency_key
  for update;

  if found then
    if v_receipt.operation = 'save_user_food'
      and v_receipt.request_payload = v_payload
    then
      resource_id := v_receipt.result_resource_id;
      result_version := v_receipt.result_version;
      replayed := true;
      return next;
      return;
    end if;

    raise exception using errcode = '23505', message = 'idempotency key conflict';
  end if;

  if p_user_food_id is null then
    v_new_food_id := pg_catalog.gen_random_uuid();

    insert into public.user_foods (
      id,
      user_id,
      display_name,
      brand,
      declaration_basis,
      calories_per_100g,
      carbohydrate_per_100g,
      protein_per_100g,
      fat_per_100g,
      declared_calories,
      declared_carbohydrate,
      declared_protein,
      declared_fat,
      declared_serving_label,
      declared_serving_grams,
      version
    ) values (
      v_new_food_id,
      v_user_id,
      v_display_name,
      v_brand,
      v_basis,
      v_calories_per_100g,
      v_carbohydrate_per_100g,
      v_protein_per_100g,
      v_fat_per_100g,
      v_declared_calories,
      v_declared_carbohydrate,
      v_declared_protein,
      v_declared_fat,
      v_serving_label,
      v_serving_grams,
      1
    );

    for v_index in 1..coalesce(
      pg_catalog.array_length(v_normalized_aliases, 1),
      0
    )
    loop
      insert into public.user_food_aliases (
        user_id,
        user_food_id,
        alias_text,
        normalized_alias,
        alias_type
      ) values (
        v_user_id,
        v_new_food_id,
        v_alias_texts[v_index],
        v_normalized_aliases[v_index],
        'alternate'
      );
    end loop;

    if v_default_label is not null then
      insert into public.user_food_portions (
        user_id,
        user_food_id,
        label,
        gram_weight,
        is_default,
        is_estimated,
        sort_order,
        is_active
      ) values (
        v_user_id,
        v_new_food_id,
        v_default_label,
        v_default_grams,
        true,
        false,
        0,
        true
      );
    end if;

    resource_id := v_new_food_id;
    result_version := 1;
  else
    select food.*
    into v_food
    from public.user_foods as food
    where food.id = p_user_food_id
      and food.user_id = v_user_id
    for update;

    if not found then
      raise exception using errcode = 'P0002', message = 'resource unavailable';
    end if;
    if v_food.archived_at is not null then
      raise exception using errcode = '55000', message = 'archived food unavailable';
    end if;
    if v_food.version <> p_expected_version then
      raise exception using errcode = 'PT409', message = 'stale version';
    end if;

    select coalesce(
      pg_catalog.array_agg(alias.normalized_alias order by alias.normalized_alias),
      array[]::text[]
    )
    into v_current_aliases
    from public.user_food_aliases as alias
    where alias.user_id = v_user_id
      and alias.user_food_id = p_user_food_id;

    select portion.*
    into v_default_portion
    from public.user_food_portions as portion
    where portion.user_id = v_user_id
      and portion.user_food_id = p_user_food_id
      and portion.is_active
      and portion.is_default
    order by portion.sort_order, portion.id
    limit 1;
    v_has_default_portion := found;

    v_scalar_changed := v_food.display_name is distinct from v_display_name
      or v_food.brand is distinct from v_brand
      or v_food.declaration_basis is distinct from v_basis
      or v_food.calories_per_100g is distinct from v_calories_per_100g
      or v_food.carbohydrate_per_100g is distinct from v_carbohydrate_per_100g
      or v_food.protein_per_100g is distinct from v_protein_per_100g
      or v_food.fat_per_100g is distinct from v_fat_per_100g
      or v_food.declared_calories is distinct from v_declared_calories
      or v_food.declared_carbohydrate is distinct from v_declared_carbohydrate
      or v_food.declared_protein is distinct from v_declared_protein
      or v_food.declared_fat is distinct from v_declared_fat
      or v_food.declared_serving_label is distinct from v_serving_label
      or v_food.declared_serving_grams is distinct from v_serving_grams;
    v_aliases_changed := v_current_aliases is distinct from v_normalized_aliases;
    v_portion_changed := (
      v_default_label is null
      and v_has_default_portion
    ) or (
      v_default_label is not null
      and (
        not v_has_default_portion
        or v_default_portion.label is distinct from v_default_label
        or v_default_portion.normalized_label is distinct from
          v_default_normalized_label
        or v_default_portion.gram_weight is distinct from
          v_default_grams
        or v_default_portion.is_estimated
      )
    );

    if v_scalar_changed or v_aliases_changed or v_portion_changed then
      update public.user_foods as food
      set
        display_name = v_display_name,
        brand = v_brand,
        declaration_basis = v_basis,
        calories_per_100g = v_calories_per_100g,
        carbohydrate_per_100g = v_carbohydrate_per_100g,
        protein_per_100g = v_protein_per_100g,
        fat_per_100g = v_fat_per_100g,
        declared_calories = v_declared_calories,
        declared_carbohydrate = v_declared_carbohydrate,
        declared_protein = v_declared_protein,
        declared_fat = v_declared_fat,
        declared_serving_label = v_serving_label,
        declared_serving_grams = v_serving_grams,
        version = food.version + 1
      where food.id = p_user_food_id
        and food.user_id = v_user_id
      returning food.version into result_version;

      if v_aliases_changed then
        delete from public.user_food_aliases as alias
        where alias.user_id = v_user_id
          and alias.user_food_id = p_user_food_id;

        for v_index in 1..coalesce(
          pg_catalog.array_length(v_normalized_aliases, 1),
          0
        )
        loop
          insert into public.user_food_aliases (
            user_id,
            user_food_id,
            alias_text,
            normalized_alias,
            alias_type
          ) values (
            v_user_id,
            p_user_food_id,
            v_alias_texts[v_index],
            v_normalized_aliases[v_index],
            'alternate'
          );
        end loop;
      end if;

      if v_portion_changed then
        update public.user_food_portions as portion
        set
          is_default = false,
          is_active = false
        where portion.user_id = v_user_id
          and portion.user_food_id = p_user_food_id
          and portion.is_active
          and portion.is_default;

        if v_default_label is not null then
          update public.user_food_portions as portion
          set
            label = v_default_label,
            gram_weight = v_default_grams,
            is_default = true,
            is_estimated = false,
            sort_order = 0,
            is_active = true
          where portion.user_id = v_user_id
            and portion.user_food_id = p_user_food_id
            and portion.normalized_label = v_default_normalized_label;

          if not found then
            insert into public.user_food_portions (
              user_id,
              user_food_id,
              label,
              gram_weight,
              is_default,
              is_estimated,
              sort_order,
              is_active
            ) values (
              v_user_id,
              p_user_food_id,
              v_default_label,
              v_default_grams,
              true,
              false,
              0,
              true
            );
          end if;
        end if;
      end if;
    else
      result_version := v_food.version;
    end if;

    resource_id := p_user_food_id;
  end if;

  insert into public.food_mutation_receipts (
    user_id,
    idempotency_key,
    operation,
    request_payload,
    result_resource_id,
    result_version
  ) values (
    v_user_id,
    p_idempotency_key,
    'save_user_food',
    v_payload,
    resource_id,
    result_version
  );

  replayed := false;
  return next;
end;
$function$;

create or replace function public.archive_user_food(
  p_user_food_id uuid,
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
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_payload jsonb;
  v_receipt public.food_mutation_receipts%rowtype;
  v_food public.user_foods%rowtype;
begin
  if v_user_id is null then
    raise exception using errcode = '28000', message = 'authentication required';
  end if;

  if p_user_food_id is null
    or p_expected_version is null
    or p_expected_version < 1
    or p_idempotency_key is null
  then
    raise exception using errcode = '22023', message = 'invalid archive input';
  end if;

  v_payload := pg_catalog.jsonb_build_object(
    'user_food_id', p_user_food_id,
    'expected_version', p_expected_version
  );

  if pg_catalog.pg_column_size(v_payload) > 16384 then
    raise exception using errcode = '22023', message = 'request too large';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtext(v_user_id::text),
    pg_catalog.hashtext(p_idempotency_key::text)
  );

  select receipt.*
  into v_receipt
  from public.food_mutation_receipts as receipt
  where receipt.user_id = v_user_id
    and receipt.idempotency_key = p_idempotency_key
  for update;

  if found then
    if v_receipt.operation = 'archive_user_food'
      and v_receipt.request_payload = v_payload
    then
      resource_id := v_receipt.result_resource_id;
      result_version := v_receipt.result_version;
      replayed := true;
      return next;
      return;
    end if;

    raise exception using errcode = '23505', message = 'idempotency key conflict';
  end if;

  select food.*
  into v_food
  from public.user_foods as food
  where food.id = p_user_food_id
    and food.user_id = v_user_id
  for update;

  if not found then
    raise exception using errcode = 'P0002', message = 'resource unavailable';
  end if;
  if v_food.version <> p_expected_version then
    raise exception using errcode = 'PT409', message = 'stale version';
  end if;

  resource_id := p_user_food_id;
  if v_food.archived_at is null then
    update public.user_foods as food
    set
      archived_at = pg_catalog.now(),
      version = food.version + 1
    where food.id = p_user_food_id
      and food.user_id = v_user_id
    returning food.version into result_version;
  else
    result_version := v_food.version;
  end if;

  insert into public.food_mutation_receipts (
    user_id,
    idempotency_key,
    operation,
    request_payload,
    result_resource_id,
    result_version
  ) values (
    v_user_id,
    p_idempotency_key,
    'archive_user_food',
    v_payload,
    resource_id,
    result_version
  );

  replayed := false;
  return next;
end;
$function$;

commit;
