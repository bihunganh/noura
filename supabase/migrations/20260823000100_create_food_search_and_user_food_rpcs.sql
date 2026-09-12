begin;

create function public.search_foods(
  p_query text default '',
  p_limit integer default 20,
  p_offset integer default 0
)
returns table (
  source_kind text,
  food_id uuid,
  display_name text,
  brand text,
  nutrition_estimated boolean,
  calories_per_100g numeric,
  carbohydrate_per_100g numeric,
  protein_per_100g numeric,
  fat_per_100g numeric,
  default_portion_id uuid,
  default_portion_label text,
  default_portion_grams numeric,
  default_portion_estimated boolean,
  display_calories numeric,
  is_recent boolean,
  last_logged_at timestamptz,
  match_rank integer
)
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_query_input text := pg_catalog.btrim(coalesce(p_query, ''));
  v_query text;
begin
  if v_user_id is null then
    raise exception using errcode = '28000', message = 'authentication required';
  end if;

  if pg_catalog.char_length(v_query_input) > 120
    or p_limit is null
    or p_limit < 1
    or p_limit > 50
    or p_offset is null
    or p_offset < 0
    or p_offset > 500
  then
    raise exception using errcode = '22023', message = 'invalid search input';
  end if;

  v_query := coalesce(
    public.normalize_food_search_text(v_query_input),
    ''
  );

  return query
  with recent_foods as (
    select
      'catalog'::text as recent_source_kind,
      entry.catalog_food_id as recent_food_id,
      pg_catalog.max(entry.logged_at) as recent_logged_at
    from public.food_log_entries as entry
    where entry.user_id = v_user_id
      and entry.catalog_food_id is not null
    group by entry.catalog_food_id

    union all

    select
      'user'::text as recent_source_kind,
      entry.user_food_id as recent_food_id,
      pg_catalog.max(entry.logged_at) as recent_logged_at
    from public.food_log_entries as entry
    where entry.user_id = v_user_id
      and entry.user_food_id is not null
    group by entry.user_food_id
  ),
  candidates as (
    select
      'catalog'::text as candidate_source_kind,
      food.id as candidate_food_id,
      food.display_name as candidate_display_name,
      food.brand as candidate_brand,
      food.nutrition_estimated as candidate_nutrition_estimated,
      food.calories_per_100g as candidate_calories_per_100g,
      food.carbohydrate_per_100g as candidate_carbohydrate_per_100g,
      food.protein_per_100g as candidate_protein_per_100g,
      food.fat_per_100g as candidate_fat_per_100g,
      portion.id as candidate_portion_id,
      portion.label as candidate_portion_label,
      portion.gram_weight as candidate_portion_grams,
      portion.is_estimated as candidate_portion_estimated,
      recent.recent_logged_at,
      food.normalized_display_name = v_query as canonical_exact,
      coalesce(alias_match.alias_exact, false) as alias_exact,
      pg_catalog.left(
        food.normalized_display_name,
        pg_catalog.char_length(v_query)
      ) = v_query as canonical_prefix,
      coalesce(alias_match.alias_prefix, false) as alias_prefix,
      (
        food.normalized_brand = v_query
        or pg_catalog.left(
          food.normalized_brand,
          pg_catalog.char_length(v_query)
        ) = v_query
      ) as brand_exact_or_prefix,
      (
        pg_catalog.strpos(food.normalized_display_name, v_query) > 0
        or coalesce(alias_match.alias_contains, false)
        or pg_catalog.strpos(food.normalized_brand, v_query) > 0
      ) as any_contains
    from public.catalog_foods as food
    left join recent_foods as recent
      on recent.recent_source_kind = 'catalog'
      and recent.recent_food_id = food.id
    left join lateral (
      select
        pg_catalog.bool_or(alias.normalized_alias = v_query) as alias_exact,
        pg_catalog.bool_or(
          pg_catalog.left(
            alias.normalized_alias,
            pg_catalog.char_length(v_query)
          ) = v_query
        ) as alias_prefix,
        pg_catalog.bool_or(
          pg_catalog.strpos(alias.normalized_alias, v_query) > 0
        ) as alias_contains
      from public.catalog_food_aliases as alias
      where alias.catalog_food_id = food.id
    ) as alias_match on true
    left join lateral (
      select
        food_portion.id,
        food_portion.label,
        food_portion.gram_weight,
        food_portion.is_estimated
      from public.catalog_food_portions as food_portion
      where food_portion.catalog_food_id = food.id
        and food_portion.is_active
        and food_portion.is_default
      order by food_portion.sort_order, food_portion.id
      limit 1
    ) as portion on true
    where food.review_status = 'published'
      and food.retired_at is null
      and (
        (v_query = '' and recent.recent_food_id is not null)
        or
        (
          v_query <> ''
          and (
            food.normalized_display_name = v_query
            or pg_catalog.left(
              food.normalized_display_name,
              pg_catalog.char_length(v_query)
            ) = v_query
            or pg_catalog.strpos(food.normalized_display_name, v_query) > 0
            or food.normalized_brand = v_query
            or pg_catalog.left(
              food.normalized_brand,
              pg_catalog.char_length(v_query)
            ) = v_query
            or pg_catalog.strpos(food.normalized_brand, v_query) > 0
            or coalesce(alias_match.alias_contains, false)
          )
        )
      )

    union all

    select
      'user'::text as candidate_source_kind,
      food.id as candidate_food_id,
      food.display_name as candidate_display_name,
      food.brand as candidate_brand,
      false as candidate_nutrition_estimated,
      food.calories_per_100g as candidate_calories_per_100g,
      food.carbohydrate_per_100g as candidate_carbohydrate_per_100g,
      food.protein_per_100g as candidate_protein_per_100g,
      food.fat_per_100g as candidate_fat_per_100g,
      portion.id as candidate_portion_id,
      portion.label as candidate_portion_label,
      portion.gram_weight as candidate_portion_grams,
      portion.is_estimated as candidate_portion_estimated,
      recent.recent_logged_at,
      food.normalized_display_name = v_query as canonical_exact,
      coalesce(alias_match.alias_exact, false) as alias_exact,
      pg_catalog.left(
        food.normalized_display_name,
        pg_catalog.char_length(v_query)
      ) = v_query as canonical_prefix,
      coalesce(alias_match.alias_prefix, false) as alias_prefix,
      (
        food.normalized_brand = v_query
        or pg_catalog.left(
          food.normalized_brand,
          pg_catalog.char_length(v_query)
        ) = v_query
      ) as brand_exact_or_prefix,
      (
        pg_catalog.strpos(food.normalized_display_name, v_query) > 0
        or coalesce(alias_match.alias_contains, false)
        or pg_catalog.strpos(food.normalized_brand, v_query) > 0
      ) as any_contains
    from public.user_foods as food
    left join recent_foods as recent
      on recent.recent_source_kind = 'user'
      and recent.recent_food_id = food.id
    left join lateral (
      select
        pg_catalog.bool_or(alias.normalized_alias = v_query) as alias_exact,
        pg_catalog.bool_or(
          pg_catalog.left(
            alias.normalized_alias,
            pg_catalog.char_length(v_query)
          ) = v_query
        ) as alias_prefix,
        pg_catalog.bool_or(
          pg_catalog.strpos(alias.normalized_alias, v_query) > 0
        ) as alias_contains
      from public.user_food_aliases as alias
      where alias.user_id = v_user_id
        and alias.user_food_id = food.id
    ) as alias_match on true
    left join lateral (
      select
        food_portion.id,
        food_portion.label,
        food_portion.gram_weight,
        food_portion.is_estimated
      from public.user_food_portions as food_portion
      where food_portion.user_id = v_user_id
        and food_portion.user_food_id = food.id
        and food_portion.is_active
        and food_portion.is_default
      order by food_portion.sort_order, food_portion.id
      limit 1
    ) as portion on true
    where food.user_id = v_user_id
      and food.archived_at is null
      and (
        (v_query = '' and recent.recent_food_id is not null)
        or
        (
          v_query <> ''
          and (
            food.normalized_display_name = v_query
            or pg_catalog.left(
              food.normalized_display_name,
              pg_catalog.char_length(v_query)
            ) = v_query
            or pg_catalog.strpos(food.normalized_display_name, v_query) > 0
            or food.normalized_brand = v_query
            or pg_catalog.left(
              food.normalized_brand,
              pg_catalog.char_length(v_query)
            ) = v_query
            or pg_catalog.strpos(food.normalized_brand, v_query) > 0
            or coalesce(alias_match.alias_contains, false)
          )
        )
      )
  ),
  ranked as (
    select
      candidate.*,
      case
        when v_query = '' then 1
        when candidate.recent_logged_at is not null
          and (candidate.canonical_exact or candidate.alias_exact) then 1
        when candidate.canonical_exact then 2
        when candidate.alias_exact then 3
        when candidate.canonical_prefix then 4
        when candidate.alias_prefix then 5
        when candidate.brand_exact_or_prefix then 6
        when candidate.any_contains then 7
        else 8
      end as candidate_match_rank
    from candidates as candidate
  )
  select
    ranked.candidate_source_kind,
    ranked.candidate_food_id,
    ranked.candidate_display_name,
    ranked.candidate_brand,
    ranked.candidate_nutrition_estimated,
    ranked.candidate_calories_per_100g,
    ranked.candidate_carbohydrate_per_100g,
    ranked.candidate_protein_per_100g,
    ranked.candidate_fat_per_100g,
    ranked.candidate_portion_id,
    ranked.candidate_portion_label,
    ranked.candidate_portion_grams,
    coalesce(ranked.candidate_portion_estimated, false),
    pg_catalog.round(
      ranked.candidate_calories_per_100g
        * coalesce(ranked.candidate_portion_grams, 100)
        / 100,
      4
    ),
    ranked.recent_logged_at is not null,
    ranked.recent_logged_at,
    ranked.candidate_match_rank
  from ranked
  order by
    ranked.candidate_match_rank,
    (ranked.recent_logged_at is not null) desc,
    ranked.recent_logged_at desc nulls last,
    public.normalize_food_search_text(ranked.candidate_display_name),
    ranked.candidate_source_kind,
    ranked.candidate_food_id
  limit p_limit
  offset p_offset;
end;
$function$;

create function public.save_user_food(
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
      raise exception using errcode = '40001', message = 'stale version';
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

create function public.archive_user_food(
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
    raise exception using errcode = '40001', message = 'stale version';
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

revoke execute on function public.search_foods(text, integer, integer)
from public, anon, authenticated;
revoke execute on function public.save_user_food(
  uuid,
  integer,
  text,
  text,
  text,
  numeric,
  numeric,
  numeric,
  numeric,
  text,
  numeric,
  text,
  numeric,
  text[],
  uuid
)
from public, anon, authenticated;
revoke execute on function public.archive_user_food(uuid, integer, uuid)
from public, anon, authenticated;

grant execute on function public.search_foods(text, integer, integer)
to authenticated;
grant execute on function public.save_user_food(
  uuid,
  integer,
  text,
  text,
  text,
  numeric,
  numeric,
  numeric,
  numeric,
  text,
  numeric,
  text,
  numeric,
  text[],
  uuid
)
to authenticated;
grant execute on function public.archive_user_food(uuid, integer, uuid)
to authenticated;

commit;
