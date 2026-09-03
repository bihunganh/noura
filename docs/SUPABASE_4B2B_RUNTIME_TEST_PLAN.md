# NOURA 4B2b runtime verification plan

This document is the historical verification record for the implemented 4B2b
food-log mutation migration. The migration was applied successfully exactly
once, its post-application verification passed, and the approved runtime and
cleanup scope completed successfully. The migration and cleanup must never be
rerun.
The SQL blocks and operator gates below remain historical/reference material;
they do not authorize another apply, runtime call, fixture creation,
concurrency run, observation, or cleanup.

The runtime harness must use a generated local registry named only by the
generic reference `<approved-run-id>`. Exact registry identifiers, UUIDs,
credentials, request payloads, rendered observations, and cleanup SQL remain
outside the main repository.

## Manual preflight (read-only, completed historical gate)

This read-only gate was completed before the one-time apply. It invokes no RPC,
prints no function body, and returns exactly seven ordered rows. Its historical
acceptance condition was overall `READY`; every other result blocked
application.

```sql
with
roles as (
  select
    pg_catalog.max(role.oid) filter (
      where role.rolname = 'anon'
    ) as anon_oid,
    pg_catalog.max(role.oid) filter (
      where role.rolname = 'authenticated'
    ) as authenticated_oid,
    pg_catalog.max(role.oid) filter (
      where role.rolname = 'service_role'
    ) as service_role_oid,
    pg_catalog.max(role.oid) filter (
      where role.rolname = 'postgres'
    ) as postgres_oid
  from pg_catalog.pg_roles as role
),
environment_state as (
  select
    current_user = 'postgres' as migration_role_ok,
    pg_catalog.to_regprocedure('auth.uid()') is not null as auth_uid_ok
),
required_tables(name) as (
  values
    ('catalog_foods'),
    ('catalog_food_portions'),
    ('user_foods'),
    ('user_food_portions'),
    ('food_log_entries'),
    ('food_mutation_receipts')
),
table_state as (
  select
    pg_catalog.count(*) filter (
      where relation.oid is not null and relation.relkind = 'r'
    )::integer as present_count,
    pg_catalog.count(*) filter (
      where relation.oid is not null and relation.relrowsecurity
    )::integer as rls_count
  from required_tables as expected
  left join pg_catalog.pg_namespace as namespace
    on namespace.nspname = 'public'
  left join pg_catalog.pg_class as relation
    on relation.relnamespace = namespace.oid
   and relation.relname = expected.name
),
required_column_sets(
  table_name, column_names, type_names, not_nulls
) as (
  values
  (
    'catalog_foods',
    array['id','display_name','brand','calories_per_100g','carbohydrate_per_100g','protein_per_100g','fat_per_100g','source_reference','source_version','nutrition_estimated','review_status','retired_at']::text[],
    array['uuid','text','text','numeric(10,4)','numeric(10,4)','numeric(10,4)','numeric(10,4)','text','text','boolean','text','timestamp with time zone']::text[],
    array[true,true,false,true,true,true,true,true,true,true,true,false]::boolean[]
  ),
  (
    'catalog_food_portions',
    array['id','catalog_food_id','label','gram_weight','is_estimated','is_active']::text[],
    array['uuid','uuid','text','numeric(9,4)','boolean','boolean']::text[],
    array[true,true,true,true,true,true]::boolean[]
  ),
  (
    'user_foods',
    array['id','user_id','display_name','brand','calories_per_100g','carbohydrate_per_100g','protein_per_100g','fat_per_100g','archived_at','version']::text[],
    array['uuid','uuid','text','text','numeric(10,4)','numeric(10,4)','numeric(10,4)','numeric(10,4)','timestamp with time zone','integer']::text[],
    array[true,true,true,false,true,true,true,true,false,true]::boolean[]
  ),
  (
    'user_food_portions',
    array['id','user_id','user_food_id','label','gram_weight','is_estimated','is_active']::text[],
    array['uuid','uuid','uuid','text','numeric(9,4)','boolean','boolean']::text[],
    array[true,true,true,true,true,true,true]::boolean[]
  ),
  (
    'food_log_entries',
    array['id','user_id','diary_date','meal_kind','meal_number','consumed_time','logged_at','updated_at','version','catalog_food_id','catalog_food_portion_id','user_food_id','user_food_portion_id','quantity_grams','food_name_snapshot','brand_snapshot','source_kind_snapshot','source_reference_snapshot','source_version_snapshot','portion_label_snapshot','portion_grams_snapshot','portion_estimated_snapshot','nutrition_estimated_snapshot','calories_per_100g_snapshot','carbohydrate_per_100g_snapshot','protein_per_100g_snapshot','fat_per_100g_snapshot','calories_snapshot','carbohydrate_snapshot','protein_snapshot','fat_snapshot']::text[],
    array['uuid','uuid','date','text','smallint','time without time zone','timestamp with time zone','timestamp with time zone','integer','uuid','uuid','uuid','uuid','numeric(9,4)','text','text','text','text','text','text','numeric(9,4)','boolean','boolean','numeric(10,4)','numeric(10,4)','numeric(10,4)','numeric(10,4)','numeric(12,4)','numeric(12,4)','numeric(12,4)','numeric(12,4)']::text[],
    array[true,true,true,true,false,false,true,true,true,false,false,false,false,true,true,false,true,true,true,false,false,true,true,true,true,true,true,true,true,true,true]::boolean[]
  ),
  (
    'food_mutation_receipts',
    array['user_id','idempotency_key','operation','request_payload','result_resource_id','result_version','created_at']::text[],
    array['uuid','uuid','text','jsonb','uuid','integer','timestamp with time zone']::text[],
    array[true,true,true,true,false,false,true]::boolean[]
  )
),
required_columns as (
  select
    expected.table_name,
    expected.column_names[ordinal.position] as column_name,
    expected.type_names[ordinal.position] as type_name,
    expected.not_nulls[ordinal.position] as is_not_null
  from required_column_sets as expected
  cross join lateral pg_catalog.generate_subscripts(
    expected.column_names,
    1
  ) as ordinal(position)
),
column_state as (
  select
    pg_catalog.count(*)::integer as expected_count,
    pg_catalog.count(attribute.attname)::integer as matching_count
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
   and attribute.attnotnull = expected.is_not_null
),
required_constraints(table_name, constraint_name, constraint_type) as (
  values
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
),
constraint_state as (
  select
    pg_catalog.count(*)::integer as expected_count,
    pg_catalog.count(constraint_row.oid)::integer as matching_count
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
   and constraint_row.convalidated
),
trigger_state as (
  select pg_catalog.count(*)::integer as matching_count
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
),
receipt_state as (
  select case
    when current_user <> 'postgres'
      or pg_catalog.to_regclass('public.food_mutation_receipts') is null
      then -1
    else coalesce(
      pg_catalog.array_to_string(
        pg_catalog.xpath(
          '/table/row/b2b_receipt_count/text()',
          pg_catalog.query_to_xml(
            $query$
              select count(*) as b2b_receipt_count
              from public.food_mutation_receipts
              where operation in (
                'log_food_entry',
                'update_food_log_entry',
                'delete_food_log_entry'
              )
            $query$,
            false,
            false,
            ''
          )
        ),
        ''
      )::integer,
      -1
    )
  end as b2b_receipt_count
),
baseline_expected(signature, needs_pt409) as (
  values
    ('public.search_foods(text,integer,integer)', false),
    ('public.save_user_food(uuid,integer,text,text,text,numeric,numeric,numeric,numeric,text,numeric,text,numeric,text[],uuid)', true),
    ('public.archive_user_food(uuid,integer,uuid)', true)
),
baseline_state as (
  select
    pg_catalog.count(*) filter (
      where function_row.oid is not null
        and owner_role.rolname = 'postgres'
    )::integer as present_owned_count,
    pg_catalog.count(*) filter (
      where expected.needs_pt409
        and pg_catalog.strpos(
          pg_catalog.lower(pg_catalog.pg_get_functiondef(function_row.oid)),
          'errcode = ''pt409'', message = ''stale version'''
        ) > 0
        and pg_catalog.strpos(
          pg_catalog.lower(pg_catalog.pg_get_functiondef(function_row.oid)),
          'errcode = ''40001'', message = ''stale version'''
        ) = 0
    )::integer as corrected_count
  from baseline_expected as expected
  left join pg_catalog.pg_proc as function_row
    on function_row.oid = pg_catalog.to_regprocedure(expected.signature)
  left join pg_catalog.pg_roles as owner_role
    on owner_role.oid = function_row.proowner
),
b2b_absence as (
  select pg_catalog.count(*)::integer as same_name_count
  from pg_catalog.pg_proc as function_row
  join pg_catalog.pg_namespace as namespace
    on namespace.oid = function_row.pronamespace
  where namespace.nspname = 'public'
    and function_row.proname in (
      'log_food_entry',
      'update_food_log_entry',
      'delete_food_log_entry'
    )
),
security_tables(name, authenticated_select) as (
  values
    ('catalog_foods', true),
    ('catalog_food_aliases', true),
    ('catalog_food_portions', true),
    ('user_foods', true),
    ('user_food_aliases', true),
    ('user_food_portions', true),
    ('food_log_entries', true),
    ('food_mutation_receipts', false)
),
expected_policies(table_name, policy_name, policy_kind) as (
  values
    ('catalog_foods', 'catalog_foods_select_published', 'published'),
    ('catalog_food_aliases', 'catalog_food_aliases_select_visible_parent', 'parent'),
    ('catalog_food_portions', 'catalog_food_portions_select_visible_parent', 'active_parent'),
    ('user_foods', 'user_foods_select_own', 'owner'),
    ('user_food_aliases', 'user_food_aliases_select_own', 'owner'),
    ('user_food_portions', 'user_food_portions_select_own', 'owner'),
    ('food_log_entries', 'food_log_entries_select_own', 'owner')
),
policy_state as (
  select
    (select pg_catalog.count(*) from expected_policies)::integer
      as expected_count,
    pg_catalog.count(policy.oid)::integer as matching_count,
    (
      select pg_catalog.count(*)::integer
      from pg_catalog.pg_policy as all_policy
      join pg_catalog.pg_class as all_relation
        on all_relation.oid = all_policy.polrelid
      join pg_catalog.pg_namespace as all_namespace
        on all_namespace.oid = all_relation.relnamespace
      where all_namespace.nspname = 'public'
        and all_relation.relname in (select name from security_tables)
    ) as actual_count
  from expected_policies as expected
  cross join roles
  left join pg_catalog.pg_namespace as namespace
    on namespace.nspname = 'public'
  left join pg_catalog.pg_class as relation
    on relation.relnamespace = namespace.oid
   and relation.relname = expected.table_name
  left join pg_catalog.pg_policy as policy
    on policy.polrelid = relation.oid
   and policy.polname = expected.policy_name
   and policy.polcmd = 'r'
   and policy.polpermissive
   and policy.polroles = array[roles.authenticated_oid]::oid[]
   and policy.polwithcheck is null
   and case expected.policy_kind
     when 'published' then
       pg_catalog.strpos(
         pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
         'review_status'
       ) > 0
       and pg_catalog.strpos(
         pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
         'published'
       ) > 0
       and pg_catalog.strpos(
         pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
         'retired_at'
       ) > 0
     when 'parent' then
       pg_catalog.strpos(
         pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
         'catalog_foods'
       ) > 0
       and pg_catalog.strpos(
         pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
         'published'
       ) > 0
       and pg_catalog.strpos(
         pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
         'retired_at'
       ) > 0
     when 'active_parent' then
       pg_catalog.strpos(
         pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
         'catalog_foods'
       ) > 0
       and pg_catalog.strpos(
         pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
         'is_active'
       ) > 0
       and pg_catalog.strpos(
         pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
         'published'
       ) > 0
       and pg_catalog.strpos(
         pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
         'retired_at'
       ) > 0
     when 'owner' then
       pg_catalog.strpos(
         pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
         'auth.uid()'
       ) > 0
       and pg_catalog.strpos(
         pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
         'user_id'
       ) > 0
     else false
   end
),
table_security_state as (
  select
    pg_catalog.count(relation.oid)::integer as present_count,
    pg_catalog.count(*) filter (
      where relation.oid is not null and relation.relrowsecurity
    )::integer as rls_count,
    pg_catalog.count(*) filter (
      where relation.relacl is not null
        and coalesce(pg_catalog.array_ndims(relation.relacl), 0) <> 1
    )::integer as invalid_acl_array_count,
    coalesce(pg_catalog.bool_and(
      case
        when relation.oid is null then false
        when relation.relacl is not null
          and coalesce(pg_catalog.array_ndims(relation.relacl), 0) <> 1
          then false
        else
          not pg_catalog.has_table_privilege(
            roles.anon_oid,
            relation.oid,
            'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'
          )
          and not pg_catalog.has_table_privilege(
            roles.authenticated_oid,
            relation.oid,
            'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'
          )
          and pg_catalog.has_table_privilege(
            roles.authenticated_oid,
            relation.oid,
            'SELECT'
          ) = expected.authenticated_select
      end
    ), false) as client_acl_ok
  from security_tables as expected
  cross join roles
  left join pg_catalog.pg_namespace as namespace
    on namespace.nspname = 'public'
  left join pg_catalog.pg_class as relation
    on relation.relnamespace = namespace.oid
   and relation.relname = expected.name
   and relation.relkind = 'r'
),
activity_state as (
  select pg_catalog.count(*)::integer as active_count
  from pg_catalog.pg_stat_activity as activity
  where activity.pid <> pg_catalog.pg_backend_pid()
    and activity.backend_type = 'client backend'
    and activity.state = 'active'
    and activity.application_name ilike 'PostgREST%'
    and coalesce(activity.query, '') ~* (
      'search_foods|save_user_food|archive_user_food|log_food_entry|'
      'update_food_log_entry|delete_food_log_entry'
    )
),
decisions as (
  select
    table_state.present_count = 6
      and table_state.rls_count = 6
      and column_state.matching_count = column_state.expected_count
      and constraint_state.matching_count = constraint_state.expected_count
      and trigger_state.matching_count = 1
      and environment_state.migration_role_ok
      and environment_state.auth_uid_ok as foundation_ok,
    receipt_state.b2b_receipt_count = 0 as receipt_ok,
    baseline_state.present_owned_count = 3
      and baseline_state.corrected_count = 2 as baseline_ok,
    roles.anon_oid is not null
      and roles.authenticated_oid is not null
      and roles.service_role_oid is not null
      and roles.postgres_oid is not null
      and table_security_state.present_count = 8
      and table_security_state.rls_count = 8
      and table_security_state.invalid_acl_array_count = 0
      and table_security_state.client_acl_ok
      and policy_state.matching_count = policy_state.expected_count
      and policy_state.actual_count = policy_state.expected_count
      as security_ok,
    b2b_absence.same_name_count = 0 as absence_ok,
    activity_state.active_count = 0 as activity_ok,
    table_state.present_count,
    table_state.rls_count,
    column_state.expected_count as expected_column_count,
    column_state.matching_count as matching_column_count,
    constraint_state.expected_count as expected_constraint_count,
    constraint_state.matching_count as matching_constraint_count,
    trigger_state.matching_count as trigger_count,
    environment_state.migration_role_ok,
    environment_state.auth_uid_ok,
    receipt_state.b2b_receipt_count,
    baseline_state.present_owned_count,
    baseline_state.corrected_count,
    policy_state.expected_count as expected_policy_count,
    policy_state.matching_count as matching_policy_count,
    policy_state.actual_count as actual_policy_count,
    table_security_state.invalid_acl_array_count,
    table_security_state.client_acl_ok,
    b2b_absence.same_name_count,
    activity_state.active_count
  from table_state
  cross join constraint_state
  cross join column_state
  cross join trigger_state
  cross join environment_state
  cross join receipt_state
  cross join baseline_state
  cross join roles
  cross join policy_state
  cross join table_security_state
  cross join b2b_absence
  cross join activity_state
),
rows as (
  select 1 as row_order, 'OVERALL'::text as check_name,
    case when foundation_ok and receipt_ok and baseline_ok and security_ok
      and absence_ok and activity_ok then 'READY' else 'NOT READY' end as status,
    pg_catalog.jsonb_build_object(
      'foundation', foundation_ok,
      'receipt', receipt_ok,
      'baseline', baseline_ok,
      'security', security_ok,
      'b2b_absent', absence_ok,
      'activity', activity_ok
    ) as details
  from decisions
  union all
  select 2, '4B1 FOUNDATION',
    case when foundation_ok then 'PASS' else 'FAIL' end,
    pg_catalog.jsonb_build_object(
      'tables', present_count,
      'rls_tables', rls_count,
      'expected_columns', expected_column_count,
      'matching_columns', matching_column_count,
      'expected_constraints', expected_constraint_count,
      'matching_constraints', matching_constraint_count,
      'updated_at_trigger', trigger_count,
      'migration_role', migration_role_ok,
      'auth_uid', auth_uid_ok
    )
  from decisions
  union all
  select 3, 'RECEIPT LEDGER',
    case when receipt_ok then 'PASS' else 'FAIL' end,
    pg_catalog.jsonb_build_object('existing_4b2b_receipts', b2b_receipt_count)
  from decisions
  union all
  select 4, '4B2A BASELINE',
    case when baseline_ok then 'PASS' else 'FAIL' end,
    pg_catalog.jsonb_build_object(
      'owned_functions', present_owned_count,
      'pt409_functions', corrected_count
    )
  from decisions
  union all
  select 5, 'SECURITY BOUNDARY',
    case when security_ok then 'PASS' else 'FAIL' end,
    pg_catalog.jsonb_build_object(
      'expected_policies', expected_policy_count,
      'matching_policies', matching_policy_count,
      'actual_policies', actual_policy_count,
      'invalid_acl_arrays', invalid_acl_array_count,
      'client_acl', client_acl_ok
    )
  from decisions
  union all
  select 6, '4B2B ABSENCE',
    case when absence_ok then 'PASS' else 'FAIL' end,
    pg_catalog.jsonb_build_object('same_name_function_count', same_name_count)
  from decisions
  union all
  select 7, 'ACTIVE FOOD RPC BACKENDS',
    case when activity_ok then 'PASS' else 'FAIL' end,
    pg_catalog.jsonb_build_object('active_count', active_count)
  from decisions
)
select row_order, check_name, status, details
from rows
order by row_order;
```

## A. Static local validation — COMPLETED

- Recompute and pin all earlier migration hashes.
- Run Dart format on the changed static test.
- Run Flutter analysis, the targeted migration test, and the full suite.
- Require transaction/delimiter balance and exactly three function definitions.
- Check signatures, metadata, owner, ACL, payloads, locks, receipt ordering,
  date/time formatting, 26-field no-op semantics, PT409, and delete privacy.
- Static checks remain structural regression guards; they do not prove that
  PostgreSQL parses or executes the migration.

The approved static validation completed successfully and remains supporting
evidence for the applied migration.

## B. Safe sequential two-user runtime — COMPLETED

The approved harness completed sequential cases 1-43 with PASS and the
post-sequential observation passed. The harness defaulted to a non-network dry
run, wrote every intended mutation key and expected artifact to its local
registry before issuing a request, disabled retries, stopped on the first
unclassified result, and never stored credentials or payloads. This completed
phase must not be rerun from this plan.

Approved user-food cases cover:

1. Auth readiness and anon function-ACL denial.
2. Basic log creation with and without a selected private portion.
3. Snapshot values and one final four-decimal calculation.
4. Exact replay and mismatching same-key conflict.
5. Four-decimal quantity and trimmed-meal canonical equivalence.
6. Raw and normalized quantity boundaries.
7. Meal 1-8, Snack/null, and invalid meal combinations.
8. Null and microsecond-preserving consumed time.
9. Both inclusive UTC envelope edges and both outside failures.
10. Source XOR, cross-source portion, inactive portion, and archived food.
11. User B cannot use or update User A's private source/log.
12. Update no-op preserves version and update timestamp.
13. Snapshot-changing update increments exactly once.
14. Stale update returns PT409 and creates no receipt.
15. Owner delete, replay, already-missing delete, and stale delete.
16. Cross-owner delete returns indistinguishable success without changing the
    other owner's row.

Catalog cases are not part of this phase because no approved catalog fixture
exists.

## C. Separately approved concurrency — COMPLETED

After the sequential observation was reviewed, concurrency cases 44-52 ran and
passed. The post-concurrency observation also passed. The verified coverage was:

- same key and same log payload;
- same key with different log payloads;
- different operations sharing one key;
- two updates sharing one expected version;
- update versus delete sharing one expected version;
- two deletes with different keys;
- log/update versus `save_user_food` source and portion changes;
- log versus `archive_user_food`;
- unrelated owner/source requests.

Different keys are not claimed to serialize through the advisory lock. Domain
row locks determined the permitted outcomes. Each branch was registered before
request issue, and cleanup did not run until a read-only observation classified
every branch.

## D. Deferred, elevated, and destructive

- Catalog source/portion and catalog-lock races: deferred to approved 4C
  fixtures and curator controls.
- Direct `SET TIME ZONE` or `SET DateStyle`: elevated unless one database
  session is demonstrably controlled by the diagnostic client.
- A log older than the UTC envelope: elevated fixture setup.
- Account deletion and cascade ordering: destructive, disposable identity, and
  separate approval.
- Exact user-local date enforcement: deferred to Flutter 4D and a verified IANA
  timezone contract.

These cases remain `DEFERRED`, never `PASS`.

## Manual postflight (read-only, completed historical gate)

This read-only gate completed after the separately approved one-time apply and
returned overall `VERIFIED`. It returns exactly six ordered rows, prints no
body, and invokes no RPC.

```sql
with
expected(
  ord, name, signature, arg_names, input_types, all_types, arg_modes
) as (
  values
  (
    1,
    'log_food_entry',
    'public.log_food_entry(uuid,uuid,uuid,uuid,numeric,date,text,integer,time without time zone,uuid)',
    array[
      'p_catalog_food_id','p_catalog_food_portion_id','p_user_food_id',
      'p_user_food_portion_id','p_quantity_grams','p_diary_date',
      'p_meal_kind','p_meal_number','p_consumed_time','p_idempotency_key',
      'resource_id','result_version','replayed'
    ]::text[],
    array[
      'uuid','uuid','uuid','uuid','numeric','date','text','integer',
      'time without time zone','uuid'
    ]::text[],
    array[
      'uuid','uuid','uuid','uuid','numeric','date','text','integer',
      'time without time zone','uuid','uuid','integer','boolean'
    ]::text[],
    array['i','i','i','i','i','i','i','i','i','i','t','t','t']::text[]
  ),
  (
    2,
    'update_food_log_entry',
    'public.update_food_log_entry(uuid,integer,uuid,uuid,uuid,uuid,numeric,date,text,integer,time without time zone,uuid)',
    array[
      'p_food_log_entry_id','p_expected_version','p_catalog_food_id',
      'p_catalog_food_portion_id','p_user_food_id','p_user_food_portion_id',
      'p_quantity_grams','p_diary_date','p_meal_kind','p_meal_number',
      'p_consumed_time','p_idempotency_key','resource_id','result_version',
      'replayed'
    ]::text[],
    array[
      'uuid','integer','uuid','uuid','uuid','uuid','numeric','date','text',
      'integer','time without time zone','uuid'
    ]::text[],
    array[
      'uuid','integer','uuid','uuid','uuid','uuid','numeric','date','text',
      'integer','time without time zone','uuid','uuid','integer','boolean'
    ]::text[],
    array[
      'i','i','i','i','i','i','i','i','i','i','i','i','t','t','t'
    ]::text[]
  ),
  (
    3,
    'delete_food_log_entry',
    'public.delete_food_log_entry(uuid,integer,uuid)',
    array[
      'p_food_log_entry_id','p_expected_version','p_idempotency_key',
      'resource_id','result_version','replayed'
    ]::text[],
    array['uuid','integer','uuid']::text[],
    array['uuid','integer','uuid','uuid','integer','boolean']::text[],
    array['i','i','i','t','t','t']::text[]
  )
),
roles as (
  select
    pg_catalog.max(role.oid) filter (
      where role.rolname = 'anon'
    ) as anon_oid,
    pg_catalog.max(role.oid) filter (
      where role.rolname = 'authenticated'
    ) as authenticated_oid,
    pg_catalog.max(role.oid) filter (
      where role.rolname = 'service_role'
    ) as service_role_oid,
    pg_catalog.max(role.oid) filter (
      where role.rolname = 'postgres'
    ) as postgres_oid
  from pg_catalog.pg_roles as role
),
security_tables(name, authenticated_select) as (
  values
    ('catalog_foods', true),
    ('catalog_food_aliases', true),
    ('catalog_food_portions', true),
    ('user_foods', true),
    ('user_food_aliases', true),
    ('user_food_portions', true),
    ('food_log_entries', true),
    ('food_mutation_receipts', false)
),
expected_policies(table_name, policy_name, policy_kind) as (
  values
    ('catalog_foods', 'catalog_foods_select_published', 'published'),
    ('catalog_food_aliases', 'catalog_food_aliases_select_visible_parent', 'parent'),
    ('catalog_food_portions', 'catalog_food_portions_select_visible_parent', 'active_parent'),
    ('user_foods', 'user_foods_select_own', 'owner'),
    ('user_food_aliases', 'user_food_aliases_select_own', 'owner'),
    ('user_food_portions', 'user_food_portions_select_own', 'owner'),
    ('food_log_entries', 'food_log_entries_select_own', 'owner')
),
raw as (
  select
    expected.*,
    function_row.oid,
    function_row.proowner,
    owner_role.rolname as owner_name,
    language.lanname,
    function_row.proargnames,
    function_row.proargmodes,
    function_row.proallargtypes,
    function_row.proargtypes,
    function_row.pronargdefaults,
    function_row.proargdefaults,
    function_row.prorettype,
    function_row.proretset,
    function_row.provolatile,
    function_row.proparallel,
    function_row.proisstrict,
    function_row.prosecdef,
    function_row.proleakproof,
    function_row.proconfig,
    function_row.proacl,
    pg_catalog.lower(
      pg_catalog.regexp_replace(
        coalesce(function_row.prosrc, ''),
        '[[:space:]]+',
        '',
        'g'
      )
    ) as body,
    (
      select pg_catalog.count(*)
      from pg_catalog.pg_proc as same_name
      join pg_catalog.pg_namespace as same_namespace
        on same_namespace.oid = same_name.pronamespace
      where same_namespace.nspname = 'public'
        and same_name.proname = expected.name
        and same_name.prokind = 'f'
    )::integer as same_name_count
  from expected
  left join pg_catalog.pg_proc as function_row
    on function_row.oid = pg_catalog.to_regprocedure(expected.signature)
  left join pg_catalog.pg_roles as owner_role
    on owner_role.oid = function_row.proowner
  left join pg_catalog.pg_language as language
    on language.oid = function_row.prolang
),
typed as (
  select
    raw.*,
    coalesce(array(
      select pg_catalog.format_type(argument.oid, null)
      from pg_catalog.unnest(
        coalesce(raw.proargtypes::oid[], '{}'::oid[])
      ) with ordinality as argument(oid, ord)
      order by argument.ord
    ), '{}'::text[]) as actual_input_types,
    coalesce(array(
      select pg_catalog.format_type(argument.oid, null)
      from pg_catalog.unnest(
        coalesce(raw.proallargtypes, raw.proargtypes::oid[], '{}'::oid[])
      ) with ordinality as argument(oid, ord)
      order by argument.ord
    ), '{}'::text[]) as actual_all_types,
    coalesce(array(
      select argument.mode::text
      from pg_catalog.unnest(
        coalesce(raw.proargmodes, '{}'::"char"[])
      ) with ordinality as argument(mode, ord)
      order by argument.ord
    ), '{}'::text[]) as actual_modes,
    coalesce(raw.proargnames, '{}'::text[]) as actual_names
  from raw
),
safe_acl as (
  select
    typed.*,
    typed.proacl is not null
      and coalesce(pg_catalog.array_ndims(typed.proacl), 0) <> 1
      as invalid_proacl_array,
    case
      when typed.proacl is not null
        and pg_catalog.array_ndims(typed.proacl) = 1
        then typed.proacl
      else pg_catalog.acldefault(
        'f',
        coalesce(typed.proowner, roles.postgres_oid, 0::oid)
      )
    end as acl_for_inspection
  from typed
  cross join roles
),
acl as (
  select
    typed.ord,
    pg_catalog.bool_or(typed.invalid_proacl_array) as invalid_proacl_array,
    pg_catalog.count(*) filter (
      where item.privilege_type = 'EXECUTE'
    )::integer as execute_count,
    pg_catalog.count(*) filter (
      where item.privilege_type = 'EXECUTE'
        and item.grantee = typed.proowner
        and item.grantor = typed.proowner
        and not item.is_grantable
    )::integer as owner_count,
    pg_catalog.count(*) filter (
      where item.privilege_type = 'EXECUTE'
        and item.grantee = roles.authenticated_oid
        and item.grantor = typed.proowner
        and not item.is_grantable
    )::integer as authenticated_count,
    pg_catalog.count(*) filter (
      where item.privilege_type = 'EXECUTE'
        and item.grantee = roles.service_role_oid
        and item.grantor = typed.proowner
        and not item.is_grantable
    )::integer as service_count,
    pg_catalog.count(*) filter (
      where item.privilege_type = 'EXECUTE'
        and item.grantee = roles.anon_oid
    )::integer as anon_count,
    pg_catalog.count(*) filter (
      where item.privilege_type = 'EXECUTE' and item.grantee = 0
    )::integer as public_count
  from safe_acl as typed
  cross join roles
  cross join lateral pg_catalog.aclexplode(
    typed.acl_for_inspection
  ) as item
  group by typed.ord
),
checked as (
  select
    typed.*,
    acl.execute_count,
    acl.owner_count,
    acl.authenticated_count,
    acl.service_count,
    acl.anon_count,
    acl.public_count,
    coalesce(
      typed.oid is not null
      and typed.same_name_count = 1
      and typed.owner_name = 'postgres'
      and typed.lanname = 'plpgsql'
      and typed.actual_names = typed.arg_names
      and typed.actual_input_types = typed.input_types
      and typed.actual_all_types = typed.all_types
      and typed.actual_modes = typed.arg_modes
      and typed.pronargdefaults = 0
      and typed.proargdefaults is null
      and typed.prorettype = 'record'::pg_catalog.regtype
      and typed.proretset
      and typed.provolatile = 'v'
      and typed.proparallel = 'u'
      and not typed.proisstrict
      and typed.prosecdef
      and not typed.proleakproof
      and pg_catalog.cardinality(typed.proconfig) = 1
      and pg_catalog.split_part(typed.proconfig[1], '=', 1) = 'search_path'
      and pg_catalog.substr(
        typed.proconfig[1],
        pg_catalog.strpos(typed.proconfig[1], '=') + 1
      ) in ('', '""')
      and typed.proacl is not null
      and not typed.invalid_proacl_array
      and acl.execute_count = 3
      and acl.owner_count = 1
      and acl.authenticated_count = 1
      and acl.service_count = 1
      and acl.anon_count = 0
      and acl.public_count = 0
      and case
        when typed.invalid_proacl_array then false
        else
          coalesce(
            pg_catalog.has_function_privilege(
              roles.authenticated_oid,
              typed.oid,
              'EXECUTE'
            ),
            false
          )
          and coalesce(
            pg_catalog.has_function_privilege(
              roles.service_role_oid,
              typed.oid,
              'EXECUTE'
            ),
            false
          )
          and not coalesce(
            pg_catalog.has_function_privilege(
              roles.anon_oid,
              typed.oid,
              'EXECUTE'
            ),
            false
          )
      end
      and pg_catalog.regexp_count(
        typed.body,
        'errcode=''40[0-9a-z]{3}'''
      ) = 0
      and case typed.name
        when 'log_food_entry' then
          pg_catalog.regexp_count(typed.body, 'errcode=''pt409''') = 0
          and pg_catalog.strpos(typed.body, 'forupdateofreceipt') > 0
          and pg_catalog.strpos(typed.body, 'frompublic.catalog_foods')
            > pg_catalog.strpos(typed.body, 'forupdateofreceipt')
        when 'update_food_log_entry' then
          pg_catalog.regexp_count(typed.body, 'errcode=''pt409''') = 1
          and pg_catalog.regexp_count(typed.body, 'isnotdistinctfrom') = 26
          and pg_catalog.regexp_count(
            typed.body,
            'version=entry.version\+1'
          ) = 1
        when 'delete_food_log_entry' then
          pg_catalog.regexp_count(typed.body, 'errcode=''pt409''') = 1
          and pg_catalog.strpos(typed.body, 'errcode=''p0002''') = 0
          and pg_catalog.strpos(
            typed.body,
            'entry.id=p_food_log_entry_idandentry.user_id=v_user_id'
          ) > 0
        else false
      end,
      false
    ) as ok
  from safe_acl as typed
  join acl on acl.ord = typed.ord
  cross join roles
),
boundary as (
  select
    table_checks.present_count = 8
      and table_checks.rls_count = 8
      and table_checks.invalid_acl_array_count = 0
      and table_checks.client_acl_ok
      and policy_checks.matching_count = 7
      and policy_checks.actual_count = 7
      and trigger_checks.matching_count = 1 as ok,
    table_checks.present_count,
    table_checks.rls_count,
    table_checks.invalid_acl_array_count,
    table_checks.client_acl_ok,
    policy_checks.matching_count,
    policy_checks.actual_count,
    trigger_checks.matching_count as trigger_count
  from (
    select
      pg_catalog.count(relation.oid)::integer as present_count,
      pg_catalog.count(*) filter (
      where relation.oid is not null and relation.relrowsecurity
      )::integer as rls_count,
      pg_catalog.count(*) filter (
        where relation.relacl is not null
          and coalesce(pg_catalog.array_ndims(relation.relacl), 0) <> 1
      )::integer as invalid_acl_array_count,
      coalesce(pg_catalog.bool_and(
        case
          when relation.oid is null then false
          when relation.relacl is not null
            and coalesce(pg_catalog.array_ndims(relation.relacl), 0) <> 1
            then false
          else
            not pg_catalog.has_table_privilege(
              roles.anon_oid,
              relation.oid,
              'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'
            )
            and not pg_catalog.has_table_privilege(
              roles.authenticated_oid,
              relation.oid,
              'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'
            )
            and pg_catalog.has_table_privilege(
              roles.authenticated_oid,
              relation.oid,
              'SELECT'
            ) = expected.authenticated_select
        end
      ), false) as client_acl_ok
    from security_tables as expected
    cross join roles
    left join pg_catalog.pg_namespace as namespace
      on namespace.nspname = 'public'
    left join pg_catalog.pg_class as relation
      on relation.relnamespace = namespace.oid
     and relation.relname = expected.name
     and relation.relkind = 'r'
  ) as table_checks
  cross join (
    select
      pg_catalog.count(policy.oid)::integer as matching_count,
      (
        select pg_catalog.count(*)::integer
        from pg_catalog.pg_policy as all_policy
        join pg_catalog.pg_class as all_relation
          on all_relation.oid = all_policy.polrelid
        join pg_catalog.pg_namespace as all_namespace
          on all_namespace.oid = all_relation.relnamespace
        where all_namespace.nspname = 'public'
          and all_relation.relname in (select name from security_tables)
      ) as actual_count
    from expected_policies as expected
    cross join roles
    left join pg_catalog.pg_namespace as namespace
      on namespace.nspname = 'public'
    left join pg_catalog.pg_class as relation
      on relation.relnamespace = namespace.oid
     and relation.relname = expected.table_name
    left join pg_catalog.pg_policy as policy
      on policy.polrelid = relation.oid
     and policy.polname = expected.policy_name
     and policy.polcmd = 'r'
     and policy.polpermissive
     and policy.polroles = array[roles.authenticated_oid]::oid[]
     and policy.polwithcheck is null
     and case expected.policy_kind
       when 'published' then
         pg_catalog.strpos(
           pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
           'review_status'
         ) > 0
         and pg_catalog.strpos(
           pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
           'published'
         ) > 0
         and pg_catalog.strpos(
           pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
           'retired_at'
         ) > 0
       when 'parent' then
         pg_catalog.strpos(
           pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
           'catalog_foods'
         ) > 0
         and pg_catalog.strpos(
           pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
           'published'
         ) > 0
         and pg_catalog.strpos(
           pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
           'retired_at'
         ) > 0
       when 'active_parent' then
         pg_catalog.strpos(
           pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
           'catalog_foods'
         ) > 0
         and pg_catalog.strpos(
           pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
           'is_active'
         ) > 0
         and pg_catalog.strpos(
           pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
           'published'
         ) > 0
         and pg_catalog.strpos(
           pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
           'retired_at'
         ) > 0
       when 'owner' then
         pg_catalog.strpos(
           pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
           'auth.uid()'
         ) > 0
         and pg_catalog.strpos(
           pg_catalog.lower(pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)),
           'user_id'
         ) > 0
       else false
     end
  ) as policy_checks
  cross join (
    select pg_catalog.count(*)::integer as matching_count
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
  ) as trigger_checks
),
activity as (
  select pg_catalog.count(*)::integer as active_count
  from pg_catalog.pg_stat_activity as activity
  where activity.pid <> pg_catalog.pg_backend_pid()
    and activity.backend_type = 'client backend'
    and activity.state = 'active'
    and activity.application_name ilike 'PostgREST%'
    and coalesce(activity.query, '') ~* (
      'log_food_entry|update_food_log_entry|delete_food_log_entry'
    )
),
rows as (
  select 1 as row_order, 'OVERALL'::text as check_name,
    case when
      (select pg_catalog.count(*) = 3 and pg_catalog.bool_and(ok) from checked)
      and (select ok from boundary)
      and (select active_count = 0 from activity)
    then 'VERIFIED' else 'NOT VERIFIED' end as status,
    pg_catalog.jsonb_build_object(
      'function_rows', (select pg_catalog.count(*) from checked),
      'function_rows_passing', (
        select pg_catalog.count(*) from checked where checked.ok
      ),
      'boundary', (select ok from boundary),
      'active_backends', (select active_count from activity)
    ) as details
  union all
  select checked.ord + 1, checked.signature,
    case when checked.ok then 'PASS' else 'FAIL' end,
    pg_catalog.jsonb_build_object(
      'exists', checked.oid is not null,
      'same_name_count', checked.same_name_count,
      'owner', checked.owner_name,
      'proacl_explicit', checked.proacl is not null,
      'invalid_proacl_array', checked.invalid_proacl_array,
      'execute_acl_count', checked.execute_count,
      'authenticated_acl_count', checked.authenticated_count,
      'service_role_acl_count', checked.service_count,
      'anon_acl_count', checked.anon_count,
      'public_acl_count', checked.public_count,
      'blocking_checks_passed', checked.ok
    )
  from checked
  union all
  select 5, 'UNCHANGED TABLE/RLS BOUNDARY',
    case when boundary.ok then 'PASS' else 'FAIL' end,
    pg_catalog.jsonb_build_object(
      'boundary_unchanged', boundary.ok,
      'tables', boundary.present_count,
      'rls_tables', boundary.rls_count,
      'invalid_acl_arrays', boundary.invalid_acl_array_count,
      'client_acl', boundary.client_acl_ok,
      'matching_policies', boundary.matching_count,
      'actual_policies', boundary.actual_count,
      'updated_at_trigger', boundary.trigger_count
    )
  from boundary
  union all
  select 6, 'ACTIVE FOOD RPC BACKENDS',
    case when activity.active_count = 0 then 'PASS' else 'FAIL' end,
    pg_catalog.jsonb_build_object('active_count', activity.active_count)
  from activity
)
select row_order, check_name, status, details
from rows
order by row_order;
```

## Cleanup preview — COMPLETED

The rendered observation used all approved local registries, returned counts
and booleans only, and passed the following required checks:

- every attempted mutation key is registered with its expected owner;
- successful log/update result IDs and versions are registered;
- failed stale/conflict branches have no receipt unless the key has a separately
  recorded winning branch;
- cross-owner rows are unchanged;
- no active food RPC backend exists;
- every log and receipt intended for cleanup is covered exactly once;
- delete receipt result IDs do not add domain delete targets.

## Guarded cleanup design — completed historical gate

This section preserves the non-runnable template design and contains no IDs.
After the cleanup preview passed, the separately reviewed case 53 cleanup was
executed once and VERIFIED. It removed 72 scoped test artifacts: 18 log entries,
42 mutation receipts, two aliases, six portions, and four foods. It must not be
pasted, rendered, or executed again.

Required guarded order:

1. Require zero active food RPC backends.
2. Require exact preview counts and zero cross-owner collisions.
3. Delete log rows only by exact registered owner plus registered log ID.
4. Delete receipts only by exact owner plus registered idempotency key.
5. If the harness created private source fixtures, delete their aliases,
   portions, and foods only after all referenced logs are gone.
6. Compare every affected-row count with the reviewed preview.
7. Roll back on any mismatch; commit only after all assertions pass.

Never use owner-only deletion, `TRUNCATE`, `CASCADE`, dynamic SQL, delete-receipt
result IDs as domain scope, or deletion from auth users, profiles, or catalog
tables.

## Post-cleanup verification — COMPLETED

The separately rendered read-only verifier passed 7/7. It confirmed the
following required conditions:

- zero registered logs and receipts;
- zero harness-created private-source children and foods when applicable;
- no registered request key remains;
- cross-owner counts unchanged;
- test auth users and profiles preserved, using counts only;
- all three function definitions, metadata, ACLs, PT409 behavior, and table/RLS
  boundaries unchanged;
- zero active food RPC backend;
- overall `VERIFIED` only when every check passes.

Sequential cases 1-43, concurrency cases 44-52, case 53 cleanup, and their
observations/verifiers completed successfully within the approved scope. Zero
registered logs, receipts, or private fixtures remain; both test users and
profiles, all three RPC definitions and ACLs, and both stale `PT409` contracts
were preserved. No active food RPC backend remains. Deferred and elevated cases
remain unexecuted and are not PASS. Private local registry and rendered SQL
evidence remains outside this repository.
