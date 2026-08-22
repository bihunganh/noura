begin;

create extension if not exists unaccent with schema extensions;

create function public.normalize_food_search_text(input text)
returns text
language sql
stable
parallel safe
returns null on null input
set search_path = pg_catalog, extensions
as $function$
  select pg_catalog.btrim(
    pg_catalog.regexp_replace(
      pg_catalog.lower(
        pg_catalog.replace(
          pg_catalog.replace(
            extensions.unaccent(normalize(input, NFC)),
            'Đ',
            'D'
          ),
          'đ',
          'd'
        )
      ),
      '[[:space:]]+',
      ' ',
      'g'
    )
  );
$function$;

-- PostgreSQL runtime fixtures are required before apply; static tests only pin
-- this contract and helper composition:
--   'Phở bò' -> 'pho bo'
--   'pho bo' -> 'pho bo'
--   'Ức gà' -> 'uc ga'
--   'uc ga' -> 'uc ga'
--   'Đ' -> 'd'
--   'đ' -> 'd'
--   '  Phở   bò  ' -> 'pho bo'
--   U&'Pho\031B\0309 bo' -> 'pho bo' (combining form)

create function public.set_food_search_normalized()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $function$
begin
  if tg_table_schema <> 'public' then
    raise exception 'unsupported normalization trigger schema'
      using errcode = '0A000';
  end if;

  if tg_table_name in ('catalog_foods', 'user_foods') then
    new.normalized_display_name :=
      public.normalize_food_search_text(new.display_name);
    new.normalized_brand := public.normalize_food_search_text(new.brand);
  elsif tg_table_name in ('catalog_food_aliases', 'user_food_aliases') then
    new.normalized_alias := public.normalize_food_search_text(new.alias_text);
  elsif tg_table_name in ('catalog_food_portions', 'user_food_portions') then
    new.normalized_label := public.normalize_food_search_text(new.label);
  else
    raise exception 'unsupported normalization trigger target'
      using errcode = '0A000';
  end if;

  return new;
end;
$function$;

create table public.catalog_foods (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  catalog_key text not null,
  display_name text not null,
  normalized_display_name text not null,
  brand text null,
  normalized_brand text null,
  preparation_state text not null,
  calories_per_100g numeric(10, 4) not null,
  carbohydrate_per_100g numeric(10, 4) not null,
  protein_per_100g numeric(10, 4) not null,
  fat_per_100g numeric(10, 4) not null,
  source_type text not null,
  source_reference text not null,
  source_version text not null,
  source_publication_date date null,
  source_retrieved_at timestamptz null,
  license_note text not null,
  attribution_text text null,
  recipe_version text null,
  nutrition_estimated boolean not null default false,
  review_status text not null default 'draft',
  reviewed_at timestamptz null,
  published_at timestamptz null,
  retired_at timestamptz null,
  created_at timestamptz not null default pg_catalog.now(),
  updated_at timestamptz not null default pg_catalog.now(),
  constraint catalog_foods_catalog_key_key unique (catalog_key),
  constraint catalog_foods_catalog_key_valid
    check (
      catalog_key = pg_catalog.btrim(catalog_key)
      and pg_catalog.char_length(catalog_key) between 1 and 96
      and catalog_key ~ '^[a-z0-9]+(-[a-z0-9]+)*$'
    ),
  constraint catalog_foods_display_name_valid
    check (
      display_name = pg_catalog.btrim(display_name)
      and pg_catalog.char_length(display_name) between 1 and 160
      and pg_catalog.char_length(normalized_display_name) between 1 and 320
    ),
  constraint catalog_foods_brand_valid
    check (
      (
        brand is null
        and normalized_brand is null
      )
      or
      (
        brand = pg_catalog.btrim(brand)
        and pg_catalog.char_length(brand) between 1 and 120
        and pg_catalog.char_length(normalized_brand) between 1 and 240
      )
    ),
  constraint catalog_foods_preparation_state_valid
    check (
      preparation_state = pg_catalog.btrim(preparation_state)
      and pg_catalog.char_length(preparation_state) between 1 and 120
    ),
  constraint catalog_foods_calories_per_100g_range
    check (calories_per_100g between 0 and 2000),
  constraint catalog_foods_carbohydrate_per_100g_range
    check (carbohydrate_per_100g between 0 and 100),
  constraint catalog_foods_protein_per_100g_range
    check (protein_per_100g between 0 and 100),
  constraint catalog_foods_fat_per_100g_range
    check (fat_per_100g between 0 and 100),
  constraint catalog_foods_source_type_valid
    check (
      source_type = pg_catalog.btrim(source_type)
      and source_type in (
        'usda_fdc',
        'noura_recipe',
        'manufacturer_label'
      )
    ),
  constraint catalog_foods_source_reference_valid
    check (
      source_reference = pg_catalog.btrim(source_reference)
      and pg_catalog.char_length(source_reference) between 1 and 240
    ),
  constraint catalog_foods_source_version_valid
    check (
      source_version = pg_catalog.btrim(source_version)
      and pg_catalog.char_length(source_version) between 1 and 120
    ),
  constraint catalog_foods_license_note_valid
    check (
      license_note = pg_catalog.btrim(license_note)
      and pg_catalog.char_length(license_note) between 1 and 500
    ),
  constraint catalog_foods_attribution_text_valid
    check (
      attribution_text is null
      or (
        attribution_text = pg_catalog.btrim(attribution_text)
        and pg_catalog.char_length(attribution_text) between 1 and 500
      )
    ),
  constraint catalog_foods_recipe_version_valid
    check (
      recipe_version is null
      or (
        recipe_version = pg_catalog.btrim(recipe_version)
        and pg_catalog.char_length(recipe_version) between 1 and 120
      )
    ),
  constraint catalog_foods_recipe_source_consistent
    check ((source_type = 'noura_recipe') = (recipe_version is not null)),
  constraint catalog_foods_usda_provenance_required
    check (
      source_type <> 'usda_fdc'
      or (
        attribution_text is not null
        and source_retrieved_at is not null
      )
    ),
  constraint catalog_foods_review_status_allowed
    check (review_status in ('draft', 'reviewed', 'published', 'retired')),
  constraint catalog_foods_lifecycle_consistent
    check (
      (
        review_status = 'draft'
        and reviewed_at is null
        and published_at is null
        and retired_at is null
      )
      or
      (
        review_status = 'reviewed'
        and reviewed_at is not null
        and published_at is null
        and retired_at is null
      )
      or
      (
        review_status = 'published'
        and reviewed_at is not null
        and published_at is not null
        and retired_at is null
        and published_at >= reviewed_at
      )
      or
      (
        review_status = 'retired'
        and reviewed_at is not null
        and published_at is not null
        and retired_at is not null
        and published_at >= reviewed_at
        and retired_at >= published_at
      )
    )
);

create table public.catalog_food_aliases (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  catalog_food_id uuid not null,
  alias_text text not null,
  normalized_alias text not null,
  locale text null,
  alias_type text not null,
  created_at timestamptz not null default pg_catalog.now(),
  updated_at timestamptz not null default pg_catalog.now(),
  constraint catalog_food_aliases_catalog_food_id_fkey
    foreign key (catalog_food_id)
    references public.catalog_foods (id)
    on delete cascade,
  constraint catalog_food_aliases_food_normalized_alias_key
    unique (catalog_food_id, normalized_alias),
  constraint catalog_food_aliases_alias_text_valid
    check (
      alias_text = pg_catalog.btrim(alias_text)
      and pg_catalog.char_length(alias_text) between 1 and 160
      and pg_catalog.char_length(normalized_alias) between 1 and 320
    ),
  constraint catalog_food_aliases_locale_valid
    check (
      locale is null
      or (
        locale = pg_catalog.btrim(locale)
        and pg_catalog.char_length(locale) between 1 and 35
      )
    ),
  constraint catalog_food_aliases_alias_type_allowed
    check (
      alias_type in (
        'translation',
        'unaccented',
        'common',
        'alternate',
        'brand'
      )
    )
);

create table public.catalog_food_portions (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  catalog_food_id uuid not null,
  label text not null,
  normalized_label text not null,
  gram_weight numeric(9, 4) not null,
  is_default boolean not null default false,
  is_estimated boolean not null default false,
  sort_order integer not null default 0,
  source_reference text null,
  source_version text null,
  is_active boolean not null default true,
  created_at timestamptz not null default pg_catalog.now(),
  updated_at timestamptz not null default pg_catalog.now(),
  constraint catalog_food_portions_catalog_food_id_fkey
    foreign key (catalog_food_id)
    references public.catalog_foods (id)
    on delete cascade,
  constraint catalog_food_portions_food_id_key
    unique (catalog_food_id, id),
  constraint catalog_food_portions_food_normalized_label_key
    unique (catalog_food_id, normalized_label),
  constraint catalog_food_portions_label_valid
    check (
      label = pg_catalog.btrim(label)
      and pg_catalog.char_length(label) between 1 and 80
      and pg_catalog.char_length(normalized_label) between 1 and 160
    ),
  constraint catalog_food_portions_gram_weight_range
    check (gram_weight > 0 and gram_weight <= 5000),
  constraint catalog_food_portions_sort_order_nonnegative
    check (sort_order >= 0),
  constraint catalog_food_portions_source_reference_valid
    check (
      source_reference is null
      or (
        source_reference = pg_catalog.btrim(source_reference)
        and pg_catalog.char_length(source_reference) between 1 and 240
      )
    ),
  constraint catalog_food_portions_source_version_valid
    check (
      source_version is null
      or (
        source_version = pg_catalog.btrim(source_version)
        and pg_catalog.char_length(source_version) between 1 and 120
      )
    ),
  constraint catalog_food_portions_source_pair_consistent
    check ((source_reference is null) = (source_version is null))
);

create table public.user_foods (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  user_id uuid not null,
  display_name text not null,
  normalized_display_name text not null,
  brand text null,
  normalized_brand text null,
  declaration_basis text not null,
  calories_per_100g numeric(10, 4) not null,
  carbohydrate_per_100g numeric(10, 4) not null,
  protein_per_100g numeric(10, 4) not null,
  fat_per_100g numeric(10, 4) not null,
  declared_calories numeric(12, 4) not null,
  declared_carbohydrate numeric(12, 4) not null,
  declared_protein numeric(12, 4) not null,
  declared_fat numeric(12, 4) not null,
  declared_serving_label text null,
  declared_serving_grams numeric(9, 4) null,
  archived_at timestamptz null,
  created_at timestamptz not null default pg_catalog.now(),
  updated_at timestamptz not null default pg_catalog.now(),
  version integer not null default 1,
  constraint user_foods_user_id_profiles_fkey
    foreign key (user_id)
    references public.profiles (id)
    on delete cascade,
  constraint user_foods_user_id_id_key unique (user_id, id),
  constraint user_foods_display_name_valid
    check (
      display_name = pg_catalog.btrim(display_name)
      and pg_catalog.char_length(display_name) between 1 and 160
      and pg_catalog.char_length(normalized_display_name) between 1 and 320
    ),
  constraint user_foods_brand_valid
    check (
      (
        brand is null
        and normalized_brand is null
      )
      or
      (
        brand = pg_catalog.btrim(brand)
        and pg_catalog.char_length(brand) between 1 and 120
        and pg_catalog.char_length(normalized_brand) between 1 and 240
      )
    ),
  constraint user_foods_declaration_basis_allowed
    check (declaration_basis in ('per_100g', 'serving')),
  constraint user_foods_calories_per_100g_range
    check (calories_per_100g between 0 and 2000),
  constraint user_foods_carbohydrate_per_100g_range
    check (carbohydrate_per_100g between 0 and 100),
  constraint user_foods_protein_per_100g_range
    check (protein_per_100g between 0 and 100),
  constraint user_foods_fat_per_100g_range
    check (fat_per_100g between 0 and 100),
  constraint user_foods_declared_nutrition_range
    check (
      declared_calories between 0 and 100000
      and declared_carbohydrate between 0 and 5000
      and declared_protein between 0 and 5000
      and declared_fat between 0 and 5000
    ),
  constraint user_foods_declared_serving_label_valid
    check (
      declared_serving_label is null
      or (
        declared_serving_label = pg_catalog.btrim(declared_serving_label)
        and pg_catalog.char_length(declared_serving_label) between 1 and 80
      )
    ),
  constraint user_foods_declared_serving_grams_range
    check (
      declared_serving_grams is null
      or (
        declared_serving_grams > 0
        and declared_serving_grams <= 5000
      )
    ),
  constraint user_foods_declaration_consistent
    check (
      (
        declaration_basis = 'per_100g'
        and declared_serving_label is null
        and declared_serving_grams is null
        and declared_calories = calories_per_100g
        and declared_carbohydrate = carbohydrate_per_100g
        and declared_protein = protein_per_100g
        and declared_fat = fat_per_100g
      )
      or
      (
        declaration_basis = 'serving'
        and declared_serving_label is not null
        and declared_serving_grams is not null
        and calories_per_100g = pg_catalog.round(
          declared_calories * 100 / declared_serving_grams,
          4
        )
        and carbohydrate_per_100g = pg_catalog.round(
          declared_carbohydrate * 100 / declared_serving_grams,
          4
        )
        and protein_per_100g = pg_catalog.round(
          declared_protein * 100 / declared_serving_grams,
          4
        )
        and fat_per_100g = pg_catalog.round(
          declared_fat * 100 / declared_serving_grams,
          4
        )
      )
    ),
  constraint user_foods_version_positive check (version >= 1)
);

create table public.user_food_aliases (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  user_id uuid not null,
  user_food_id uuid not null,
  alias_text text not null,
  normalized_alias text not null,
  alias_type text not null,
  created_at timestamptz not null default pg_catalog.now(),
  constraint user_food_aliases_user_food_fkey
    foreign key (user_id, user_food_id)
    references public.user_foods (user_id, id)
    on delete cascade,
  constraint user_food_aliases_food_normalized_alias_key
    unique (user_id, user_food_id, normalized_alias),
  constraint user_food_aliases_alias_text_valid
    check (
      alias_text = pg_catalog.btrim(alias_text)
      and pg_catalog.char_length(alias_text) between 1 and 160
      and pg_catalog.char_length(normalized_alias) between 1 and 320
    ),
  constraint user_food_aliases_alias_type_allowed
    check (
      alias_type in (
        'translation',
        'unaccented',
        'common',
        'alternate',
        'brand'
      )
    )
);

create table public.user_food_portions (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  user_id uuid not null,
  user_food_id uuid not null,
  label text not null,
  normalized_label text not null,
  gram_weight numeric(9, 4) not null,
  is_default boolean not null default false,
  is_estimated boolean not null default false,
  sort_order integer not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default pg_catalog.now(),
  updated_at timestamptz not null default pg_catalog.now(),
  constraint user_food_portions_user_food_fkey
    foreign key (user_id, user_food_id)
    references public.user_foods (user_id, id)
    on delete cascade,
  constraint user_food_portions_user_food_id_key
    unique (user_id, user_food_id, id),
  constraint user_food_portions_food_normalized_label_key
    unique (user_id, user_food_id, normalized_label),
  constraint user_food_portions_label_valid
    check (
      label = pg_catalog.btrim(label)
      and pg_catalog.char_length(label) between 1 and 80
      and pg_catalog.char_length(normalized_label) between 1 and 160
    ),
  constraint user_food_portions_gram_weight_range
    check (gram_weight > 0 and gram_weight <= 5000),
  constraint user_food_portions_sort_order_nonnegative
    check (sort_order >= 0)
);

create table public.food_log_entries (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  user_id uuid not null,
  diary_date date not null,
  meal_kind text not null,
  meal_number smallint null,
  consumed_time time without time zone null,
  logged_at timestamptz not null default pg_catalog.now(),
  updated_at timestamptz not null default pg_catalog.now(),
  version integer not null default 1,
  catalog_food_id uuid null,
  catalog_food_portion_id uuid null,
  user_food_id uuid null,
  user_food_portion_id uuid null,
  quantity_grams numeric(9, 4) not null,
  food_name_snapshot text not null,
  brand_snapshot text null,
  source_kind_snapshot text not null,
  source_reference_snapshot text not null,
  source_version_snapshot text not null,
  portion_label_snapshot text null,
  portion_grams_snapshot numeric(9, 4) null,
  portion_estimated_snapshot boolean not null default false,
  nutrition_estimated_snapshot boolean not null default false,
  calories_per_100g_snapshot numeric(10, 4) not null,
  carbohydrate_per_100g_snapshot numeric(10, 4) not null,
  protein_per_100g_snapshot numeric(10, 4) not null,
  fat_per_100g_snapshot numeric(10, 4) not null,
  calories_snapshot numeric(12, 4) not null,
  carbohydrate_snapshot numeric(12, 4) not null,
  protein_snapshot numeric(12, 4) not null,
  fat_snapshot numeric(12, 4) not null,
  constraint food_log_entries_user_id_profiles_fkey
    foreign key (user_id)
    references public.profiles (id)
    on delete cascade,
  constraint food_log_entries_catalog_food_id_fkey
    foreign key (catalog_food_id)
    references public.catalog_foods (id)
    on delete restrict,
  constraint food_log_entries_catalog_food_portion_fkey
    foreign key (catalog_food_id, catalog_food_portion_id)
    references public.catalog_food_portions (catalog_food_id, id)
    on delete restrict,
  constraint food_log_entries_user_food_fkey
    foreign key (user_id, user_food_id)
    references public.user_foods (user_id, id)
    on delete no action
    deferrable initially deferred,
  constraint food_log_entries_user_food_portion_fkey
    foreign key (user_id, user_food_id, user_food_portion_id)
    references public.user_food_portions (user_id, user_food_id, id)
    on delete no action
    deferrable initially deferred,
  constraint food_log_entries_meal_context_valid
    check (
      (
        meal_kind = 'meal'
        and meal_number between 1 and 8
      )
      or
      (
        meal_kind = 'snack'
        and meal_number is null
      )
    ),
  constraint food_log_entries_source_xor
    check ((catalog_food_id is not null) <> (user_food_id is not null)),
  constraint food_log_entries_source_portion_consistent
    check (
      (
        catalog_food_id is not null
        and user_food_portion_id is null
      )
      or
      (
        user_food_id is not null
        and catalog_food_portion_id is null
      )
    ),
  constraint food_log_entries_source_snapshot_consistent
    check (
      (
        catalog_food_id is not null
        and source_kind_snapshot = 'catalog'
        and source_reference_snapshot is not null
        and source_version_snapshot is not null
      )
      or
      (
        user_food_id is not null
        and source_kind_snapshot = 'user'
        and source_reference_snapshot is not null
        and source_version_snapshot is not null
      )
    ),
  constraint food_log_entries_quantity_grams_range
    check (quantity_grams > 0 and quantity_grams <= 5000),
  constraint food_log_entries_food_name_snapshot_valid
    check (
      food_name_snapshot = pg_catalog.btrim(food_name_snapshot)
      and pg_catalog.char_length(food_name_snapshot) between 1 and 160
    ),
  constraint food_log_entries_brand_snapshot_valid
    check (
      brand_snapshot is null
      or (
        brand_snapshot = pg_catalog.btrim(brand_snapshot)
        and pg_catalog.char_length(brand_snapshot) between 1 and 120
      )
    ),
  constraint food_log_entries_source_reference_snapshot_valid
    check (
      source_reference_snapshot = pg_catalog.btrim(source_reference_snapshot)
      and pg_catalog.char_length(source_reference_snapshot) between 1 and 240
    ),
  constraint food_log_entries_source_version_snapshot_valid
    check (
      source_version_snapshot = pg_catalog.btrim(source_version_snapshot)
      and pg_catalog.char_length(source_version_snapshot) between 1 and 120
    ),
  constraint food_log_entries_portion_snapshot_consistent
    check (
      (portion_label_snapshot is null) = (portion_grams_snapshot is null)
      and (
        (
          catalog_food_portion_id is null
          and user_food_portion_id is null
          and portion_label_snapshot is null
          and portion_estimated_snapshot = false
        )
        or
        (
          (catalog_food_portion_id is not null) <>
            (user_food_portion_id is not null)
          and portion_label_snapshot is not null
          and portion_grams_snapshot is not null
        )
      )
    ),
  constraint food_log_entries_portion_label_snapshot_valid
    check (
      portion_label_snapshot is null
      or (
        portion_label_snapshot = pg_catalog.btrim(portion_label_snapshot)
        and pg_catalog.char_length(portion_label_snapshot) between 1 and 80
      )
    ),
  constraint food_log_entries_portion_grams_snapshot_range
    check (
      portion_grams_snapshot is null
      or (
        portion_grams_snapshot > 0
        and portion_grams_snapshot <= 5000
      )
    ),
  constraint food_log_entries_calories_per_100g_snapshot_range
    check (calories_per_100g_snapshot between 0 and 2000),
  constraint food_log_entries_carbohydrate_per_100g_snapshot_range
    check (carbohydrate_per_100g_snapshot between 0 and 100),
  constraint food_log_entries_protein_per_100g_snapshot_range
    check (protein_per_100g_snapshot between 0 and 100),
  constraint food_log_entries_fat_per_100g_snapshot_range
    check (fat_per_100g_snapshot between 0 and 100),
  constraint food_log_entries_calories_snapshot_calculated
    check (
      calories_snapshot = pg_catalog.round(
        calories_per_100g_snapshot * quantity_grams / 100,
        4
      )
    ),
  constraint food_log_entries_carbohydrate_snapshot_calculated
    check (
      carbohydrate_snapshot = pg_catalog.round(
        carbohydrate_per_100g_snapshot * quantity_grams / 100,
        4
      )
    ),
  constraint food_log_entries_protein_snapshot_calculated
    check (
      protein_snapshot = pg_catalog.round(
        protein_per_100g_snapshot * quantity_grams / 100,
        4
      )
    ),
  constraint food_log_entries_fat_snapshot_calculated
    check (
      fat_snapshot = pg_catalog.round(
        fat_per_100g_snapshot * quantity_grams / 100,
        4
      )
    ),
  constraint food_log_entries_version_positive check (version >= 1)
);

create table public.food_mutation_receipts (
  user_id uuid not null,
  idempotency_key uuid not null,
  operation text not null,
  request_payload jsonb not null,
  result_resource_id uuid null,
  result_version integer null,
  created_at timestamptz not null default pg_catalog.now(),
  constraint food_mutation_receipts_pkey
    primary key (user_id, idempotency_key),
  constraint food_mutation_receipts_user_id_profiles_fkey
    foreign key (user_id)
    references public.profiles (id)
    on delete cascade,
  constraint food_mutation_receipts_operation_allowed
    check (
      operation in (
        'save_user_food',
        'archive_user_food',
        'log_food_entry',
        'update_food_log_entry',
        'delete_food_log_entry'
      )
    ),
  constraint food_mutation_receipts_request_payload_object
    check (pg_catalog.jsonb_typeof(request_payload) = 'object'),
  constraint food_mutation_receipts_request_payload_size
    check (pg_catalog.pg_column_size(request_payload) <= 16384),
  constraint food_mutation_receipts_result_version_positive
    check (result_version is null or result_version >= 1)
);

create index catalog_foods_normalized_display_name_idx
on public.catalog_foods (normalized_display_name);

create index catalog_food_aliases_normalized_alias_idx
on public.catalog_food_aliases (normalized_alias, catalog_food_id);

create index catalog_food_portions_food_sort_idx
on public.catalog_food_portions (catalog_food_id, sort_order, id);

create unique index catalog_food_portions_one_active_default_idx
on public.catalog_food_portions (catalog_food_id)
where is_active and is_default;

create index user_foods_owner_normalized_display_name_idx
on public.user_foods (user_id, normalized_display_name);

create index user_food_aliases_owner_normalized_alias_idx
on public.user_food_aliases (user_id, normalized_alias, user_food_id);

create index user_food_portions_owner_food_sort_idx
on public.user_food_portions (user_id, user_food_id, sort_order, id);

create unique index user_food_portions_one_active_default_idx
on public.user_food_portions (user_id, user_food_id)
where is_active and is_default;

create index food_log_entries_owner_diary_meal_idx
on public.food_log_entries (
  user_id,
  diary_date,
  meal_kind,
  meal_number,
  logged_at
);

create index food_log_entries_recent_catalog_idx
on public.food_log_entries (user_id, catalog_food_id, logged_at desc)
where catalog_food_id is not null;

create index food_log_entries_recent_user_food_idx
on public.food_log_entries (user_id, user_food_id, logged_at desc)
where user_food_id is not null;

create index food_log_entries_catalog_food_fkey_idx
on public.food_log_entries (catalog_food_id)
where catalog_food_id is not null;

create index food_log_entries_catalog_portion_fkey_idx
on public.food_log_entries (catalog_food_id, catalog_food_portion_id)
where catalog_food_portion_id is not null;

create index food_log_entries_user_food_portion_fkey_idx
on public.food_log_entries (user_id, user_food_id, user_food_portion_id)
where user_food_portion_id is not null;

create trigger normalize_catalog_foods_search_fields
before insert or update on public.catalog_foods
for each row execute function public.set_food_search_normalized();

create trigger normalize_catalog_food_aliases_search_fields
before insert or update on public.catalog_food_aliases
for each row execute function public.set_food_search_normalized();

create trigger normalize_catalog_food_portions_search_fields
before insert or update on public.catalog_food_portions
for each row execute function public.set_food_search_normalized();

create trigger normalize_user_foods_search_fields
before insert or update on public.user_foods
for each row execute function public.set_food_search_normalized();

create trigger normalize_user_food_aliases_search_fields
before insert or update on public.user_food_aliases
for each row execute function public.set_food_search_normalized();

create trigger normalize_user_food_portions_search_fields
before insert or update on public.user_food_portions
for each row execute function public.set_food_search_normalized();

create trigger set_catalog_foods_updated_at
before update on public.catalog_foods
for each row execute function public.set_updated_at();

create trigger set_catalog_food_aliases_updated_at
before update on public.catalog_food_aliases
for each row execute function public.set_updated_at();

create trigger set_catalog_food_portions_updated_at
before update on public.catalog_food_portions
for each row execute function public.set_updated_at();

create trigger set_user_foods_updated_at
before update on public.user_foods
for each row execute function public.set_updated_at();

create trigger set_user_food_portions_updated_at
before update on public.user_food_portions
for each row execute function public.set_updated_at();

create trigger set_food_log_entries_updated_at
before update on public.food_log_entries
for each row execute function public.set_updated_at();

revoke execute on function public.normalize_food_search_text(text)
from public, anon, authenticated;
revoke execute on function public.set_food_search_normalized()
from public, anon, authenticated;
revoke execute on function public.set_updated_at()
from public, anon, authenticated;

alter table public.catalog_foods enable row level security;
alter table public.catalog_food_aliases enable row level security;
alter table public.catalog_food_portions enable row level security;
alter table public.user_foods enable row level security;
alter table public.user_food_aliases enable row level security;
alter table public.user_food_portions enable row level security;
alter table public.food_log_entries enable row level security;
alter table public.food_mutation_receipts enable row level security;

create policy catalog_foods_select_published
on public.catalog_foods
for select
to authenticated
using (
  review_status = 'published'
  and retired_at is null
);

create policy catalog_food_aliases_select_visible_parent
on public.catalog_food_aliases
for select
to authenticated
using (
  exists (
    select 1
    from public.catalog_foods
    where catalog_foods.id = catalog_food_aliases.catalog_food_id
      and catalog_foods.review_status = 'published'
      and catalog_foods.retired_at is null
  )
);

create policy catalog_food_portions_select_visible_parent
on public.catalog_food_portions
for select
to authenticated
using (
  is_active
  and exists (
    select 1
    from public.catalog_foods
    where catalog_foods.id = catalog_food_portions.catalog_food_id
      and catalog_foods.review_status = 'published'
      and catalog_foods.retired_at is null
  )
);

create policy user_foods_select_own
on public.user_foods
for select
to authenticated
using ((select auth.uid()) = user_id);

create policy user_food_aliases_select_own
on public.user_food_aliases
for select
to authenticated
using ((select auth.uid()) = user_id);

create policy user_food_portions_select_own
on public.user_food_portions
for select
to authenticated
using ((select auth.uid()) = user_id);

create policy food_log_entries_select_own
on public.food_log_entries
for select
to authenticated
using ((select auth.uid()) = user_id);

revoke all privileges on table public.catalog_foods
from public, anon, authenticated;
revoke all privileges on table public.catalog_food_aliases
from public, anon, authenticated;
revoke all privileges on table public.catalog_food_portions
from public, anon, authenticated;
revoke all privileges on table public.user_foods
from public, anon, authenticated;
revoke all privileges on table public.user_food_aliases
from public, anon, authenticated;
revoke all privileges on table public.user_food_portions
from public, anon, authenticated;
revoke all privileges on table public.food_log_entries
from public, anon, authenticated;
revoke all privileges on table public.food_mutation_receipts
from public, anon, authenticated;

grant select on table public.catalog_foods to authenticated;
grant select on table public.catalog_food_aliases to authenticated;
grant select on table public.catalog_food_portions to authenticated;
grant select on table public.user_foods to authenticated;
grant select on table public.user_food_aliases to authenticated;
grant select on table public.user_food_portions to authenticated;
grant select on table public.food_log_entries to authenticated;

commit;
