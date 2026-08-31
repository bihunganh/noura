import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const coreMigration =
      'supabase/migrations/20260816000100_create_core_profiles.sql';
  const appliedMigration =
      'supabase/migrations/20260821000100_complete_nutrition_onboarding_rpc.sql';
  const hardeningMigration =
      'supabase/migrations/20260822000100_harden_onboarding_rpc_idempotency.sql';
  const foodSchemaMigration =
      'supabase/migrations/20260822000200_create_food_logging_schema.sql';
  const foodRpcMigration =
      'supabase/migrations/'
      '20260823000100_create_food_search_and_user_food_rpcs.sql';
  const foodRpcConflictMigration =
      'supabase/migrations/'
      '20260830000100_use_nonretryable_food_stale_conflicts.sql';
  const foodRpcRuntimePlan = 'docs/SUPABASE_4B2A_RUNTIME_TEST_PLAN.md';

  test('onboarding RPC migration has the controlled transaction boundary', () {
    final sql = _readCanonicalMigration(appliedMigration).toLowerCase();
    expect(sql, contains('security definer'));
    expect(sql, contains("set search_path = ''"));
    expect(sql, contains('auth.uid()'));
    expect(sql, isNot(contains('p_user_id')));
    expect(sql, contains('revoke all privileges on table public.profiles'));
    expect(sql, contains('from public, anon'));
    expect(sql, contains('to authenticated'));
    expect(sql, isNot(contains('drop table')));

    final profileUpsert = sql.indexOf('insert into public.nutrition_profiles');
    final targetUpsert = sql.indexOf('insert into public.nutrition_targets');
    final completion = sql.indexOf('set onboarding_completed_at');
    expect(profileUpsert, greaterThan(0));
    expect(targetUpsert, greaterThan(profileUpsert));
    expect(completion, greaterThan(targetUpsert));
  });

  test(
    'all previously applied migration canonical contents remain unchanged',
    () {
      const expectedHashes = <String, String>{
        coreMigration: '53d5b8b6ff202e59699a8ebef90d4b22439d452d',
        appliedMigration: '2be09c9687d37eed90a8aad2e6a1f0d8e618dfad',
        hardeningMigration: '580d12b2cf138708368889f5c85035334af47427',
      };

      for (final entry in expectedHashes.entries) {
        final sql = _readCanonicalMigration(entry.key);
        expect(_canonicalGitBlobHash(sql), entry.value, reason: entry.key);
      }
    },
  );

  test('migration text canonicalization is structurally portable', () {
    const lfSql = 'begin;\nselect 1;\ncommit;\n';
    const crlfSql = 'begin;\r\nselect 1;\r\ncommit;\r\n';
    const crSql = 'begin;\rselect 1;\rcommit;\r';
    const changedSql = 'begin;\nselect 2;\ncommit;\n';
    const indexSql =
        'create index food_log_entries_catalog_food_fkey_idx\n'
        'on public.food_log_entries (catalog_food_id)\n'
        'where catalog_food_id is not null;';
    const spacedSql = 'select  catalog_food_id,\tlogged_at\nfrom entries;\n';

    expect(_canonicalizeLineEndings(lfSql), lfSql);
    expect(_canonicalizeLineEndings(crlfSql), lfSql);
    expect(_canonicalizeLineEndings(crSql), lfSql);
    expect(
      _canonicalizeLineEndings(indexSql.replaceAll('\n', '\r\n')),
      contains(indexSql),
    );
    expect(
      _canonicalizeLineEndings(indexSql.replaceAll('\n', '\r')),
      contains(indexSql),
    );
    expect(_canonicalizeLineEndings(spacedSql), spacedSql);
    expect(
      _canonicalizeLineEndings(
        indexSql.replaceFirst('(catalog_food_id)', '(user_id)'),
      ),
      isNot(contains(indexSql)),
    );

    final canonicalHash = _canonicalGitBlobHash(lfSql);
    expect(_canonicalGitBlobHash(crlfSql), canonicalHash);
    expect(_canonicalGitBlobHash(crSql), canonicalHash);
    expect(_canonicalGitBlobHash(changedSql), isNot(canonicalHash));
  });

  test('hardening migration preserves the exact secure RPC contract', () {
    final sql = _readCanonicalMigration(hardeningMigration).toLowerCase();
    final normalized = sql.replaceAll(RegExp(r'\s+'), ' ');
    const signature =
        'create or replace function '
        'public.complete_nutrition_onboarding( '
        'p_nutrition_focus text, p_weight_goal text, '
        'p_body_composition_goal text, p_energy_equation text, '
        'p_age smallint, p_height_cm numeric, p_current_weight_kg numeric, '
        'p_target_weight_kg numeric, p_activity_level text, '
        'p_resistance_frequency text, p_calculator_version text, '
        'p_resting_energy_kcal numeric, p_tdee_kcal numeric, '
        'p_daily_calories integer, p_carbohydrate_grams integer, '
        'p_protein_grams integer, p_fat_grams integer, '
        'p_lower_boundary_applied boolean, p_protein_cap_applied boolean ) '
        'returns void';
    expect(normalized, contains(signature));
    expect(sql, contains('security definer'));
    expect(sql, contains("set search_path = ''"));
    expect(sql, contains('v_user_id uuid := auth.uid()'));
    expect(sql, contains("raise exception 'authentication required'"));
    expect(sql, isNot(contains('p_user_id')));
    expect(sql, contains('from public, anon, authenticated'));
    expect(sql, contains('to authenticated'));
  });

  test('hardening migration skips timestamp-only identical updates', () {
    final sql = _readCanonicalMigration(hardeningMigration).toLowerCase();
    final profileUpsert = sql.indexOf('insert into public.nutrition_profiles');
    final targetUpsert = sql.indexOf('insert into public.nutrition_targets');
    final completion = sql.indexOf('update public.profiles');
    expect(profileUpsert, greaterThan(0));
    expect(targetUpsert, greaterThan(profileUpsert));
    expect(completion, greaterThan(targetUpsert));

    final profileConflict = sql.substring(profileUpsert, targetUpsert);
    final targetConflict = sql.substring(targetUpsert, completion);
    expect(profileConflict, contains('is distinct from'));
    expect(targetConflict, contains('is distinct from'));
    expect(targetConflict, contains('calculated_at = excluded.calculated_at'));
    final targetCondition = targetConflict.substring(
      targetConflict.indexOf('where ('),
    );
    expect(targetCondition, isNot(contains('existing_target.calculated_at')));

    final completionSql = sql.substring(completion);
    expect(completionSql, contains('onboarding_completed_at is null'));
    expect(completionSql, contains('if not found and not exists'));
    expect(completionSql, contains('from public.profiles'));
    expect(completionSql, isNot(contains('coalesce(onboarding_completed_at')));
  });

  test('food schema migration canonical content is pinned', () {
    final sql = _readCanonicalMigration(foodSchemaMigration);
    expect(
      _canonicalGitBlobHash(sql),
      '6e0b2db61ddfb716d286e15366bd54893d397598',
    );
  });

  test('catalog source types and provenance are explicitly constrained', () {
    final sql = _readCanonicalMigration(foodSchemaMigration).toLowerCase();
    final normalized = sql.replaceAll(RegExp(r'\s+'), ' ');
    expect(
      RegExp(
        r"source_type in \(\s*'usda_fdc',\s*'noura_recipe',\s*"
        r"'manufacturer_label'\s*\)",
      ).allMatches(sql),
      hasLength(1),
    );
    expect(
      normalized,
      contains(
        "check ((source_type = 'noura_recipe') = "
        '(recipe_version is not null))',
      ),
    );
    expect(sql, contains('constraint catalog_foods_usda_provenance_required'));
    expect(
      normalized,
      contains(
        "source_type <> 'usda_fdc' or ( attribution_text is not null "
        'and source_retrieved_at is not null )',
      ),
    );
  });

  test('catalog portion provenance is an optional complete pair', () {
    final sql = _readCanonicalMigration(foodSchemaMigration).toLowerCase();
    final normalized = sql.replaceAll(RegExp(r'\s+'), ' ');
    expect(
      sql,
      contains('constraint catalog_food_portions_source_pair_consistent'),
    );
    expect(
      normalized,
      contains('check ((source_reference is null) = (source_version is null))'),
    );
  });

  test('food schema creates exactly eight collision-free tables', () {
    final sql = _readCanonicalMigration(foodSchemaMigration).toLowerCase();
    final tableNames = RegExp(
      r'^create table public\.([a-z_]+) \($',
      multiLine: true,
    ).allMatches(sql).map((match) => match.group(1)).toSet();
    expect(tableNames, <String>{
      'catalog_foods',
      'catalog_food_aliases',
      'catalog_food_portions',
      'user_foods',
      'user_food_aliases',
      'user_food_portions',
      'food_log_entries',
      'food_mutation_receipts',
    });

    final previousSql = <String>[
      coreMigration,
      appliedMigration,
      hardeningMigration,
    ].map((path) => _readCanonicalMigration(path).toLowerCase()).join('\n');
    for (final tableName in tableNames) {
      expect(
        previousSql,
        isNot(contains('create table public.$tableName')),
        reason: tableName,
      );
    }
    for (final objectName in <String>[
      'normalize_food_search_text',
      'set_food_search_normalized',
    ]) {
      expect(
        previousSql,
        isNot(contains('function public.$objectName')),
        reason: objectName,
      );
    }
    final unqualifiedObjectNames = RegExp(
      r'^create (?:unique )?(?:index|policy|trigger) ([a-z_]+)$',
      multiLine: true,
    ).allMatches(sql).map((match) => match.group(1)!);
    for (final objectName in unqualifiedObjectNames) {
      expect(previousSql, isNot(contains(objectName)), reason: objectName);
    }
  });

  test('food schema is forward-only, transactional, and seed-free', () {
    final sql = _readCanonicalMigration(foodSchemaMigration).toLowerCase();
    final trimmed = sql.trim();
    expect(trimmed, startsWith('begin;'));
    expect(trimmed, endsWith('commit;'));
    expect(RegExp(r'^begin;$', multiLine: true).allMatches(sql), hasLength(1));
    expect(RegExp(r'^commit;$', multiLine: true).allMatches(sql), hasLength(1));
    expect(sql, isNot(contains('drop table')));
    expect(sql, isNot(contains('drop function')));
    expect(sql, isNot(contains('drop policy')));
    expect(sql, isNot(contains('drop trigger')));
    expect(sql, isNot(contains('insert into public.catalog_foods')));
    expect(sql, isNot(contains('insert into public.catalog_food_aliases')));
    expect(sql, isNot(contains('insert into public.catalog_food_portions')));
    expect(sql, isNot(contains('current_date')));
    expect(sql, isNot(contains('pg_trgm')));
    expect(sql, isNot(contains('service_role')));
    expect(sql, isNot(contains('supabase_url')));
    expect(sql, isNot(contains('publishable_key')));
    expect(sql, isNot(contains('smtp')));
    expect(sql, isNot(contains('password')));
    expect(sql, isNot(contains(' otp')));
  });

  test(
    'food search normalization is stable, internal, and trigger-maintained',
    () {
      final original = _readCanonicalMigration(foodSchemaMigration);
      final sql = original.toLowerCase();
      final helperStart = sql.indexOf(
        'create function public.normalize_food_search_text',
      );
      final triggerFunctionStart = sql.indexOf(
        'create function public.set_food_search_normalized',
      );
      expect(helperStart, greaterThan(0));
      expect(triggerFunctionStart, greaterThan(helperStart));
      final helperSql = sql.substring(helperStart, triggerFunctionStart);
      expect(
        sql,
        contains(
          'create extension if not exists unaccent with schema extensions',
        ),
      );
      expect(helperSql, contains('stable'));
      expect(helperSql, isNot(contains('immutable')));
      expect(helperSql, contains('returns null on null input'));
      expect(helperSql, contains('set search_path = pg_catalog, extensions'));
      expect(helperSql, contains('extensions.unaccent(normalize(input, nfc))'));
      expect(helperSql, contains('pg_catalog.lower'));
      expect(helperSql, contains('pg_catalog.regexp_replace'));
      expect(original, contains("'Đ'"));
      expect(original, contains("'đ'"));
      expect(original, contains("'Phở bò' -> 'pho bo'"));
      expect(original, contains("'pho bo' -> 'pho bo'"));
      expect(original, contains("'Ức gà' -> 'uc ga'"));
      expect(original, contains("'uc ga' -> 'uc ga'"));
      expect(original, contains("'  Phở   bò  ' -> 'pho bo'"));
      expect(original, contains(r"U&'Pho\031B\0309 bo' -> 'pho bo'"));

      final triggerFunctionSql = sql.substring(triggerFunctionStart);
      expect(triggerFunctionSql, contains('security invoker'));
      expect(triggerFunctionSql, contains("set search_path = ''"));
      expect(triggerFunctionSql, contains('public.normalize_food_search_text'));
      expect(
        RegExp(
          r'^create trigger normalize_[a-z_]+_search_fields$',
          multiLine: true,
        ).allMatches(sql),
        hasLength(6),
      );
      expect(
        sql,
        contains(
          'revoke execute on function public.normalize_food_search_text(text)',
        ),
      );
      expect(
        sql,
        contains(
          'revoke execute on function public.set_food_search_normalized()',
        ),
      );
      expect(
        RegExp(
          r'create (?:unique )?index[^;]+normalize_food_search_text',
        ).hasMatch(sql),
        isFalse,
      );
    },
  );

  test('food schema has six updated-at and six normalization triggers', () {
    final sql = _readCanonicalMigration(foodSchemaMigration).toLowerCase();
    final triggerNames = RegExp(
      r'^create trigger ([a-z_]+)$',
      multiLine: true,
    ).allMatches(sql).map((match) => match.group(1)).toSet();
    expect(triggerNames, hasLength(12));
    expect(
      triggerNames.where((name) => name!.startsWith('normalize_')),
      hasLength(6),
    );
    expect(sql, isNot(contains('before insert or update of')));
    expect(
      triggerNames.where((name) => name!.startsWith('set_')),
      hasLength(6),
    );
    expect(sql, contains('execute function public.set_updated_at()'));
    expect(sql, contains('revoke execute on function public.set_updated_at()'));
    expect(
      RegExp(r'^create function public\.', multiLine: true).allMatches(sql),
      hasLength(2),
    );
  });

  test('all eight food tables use RLS with seven SELECT-only policies', () {
    final sql = _readCanonicalMigration(foodSchemaMigration).toLowerCase();
    expect(
      RegExp(
        r'^alter table public\.[a-z_]+ enable row level security;$',
        multiLine: true,
      ).allMatches(sql),
      hasLength(8),
    );
    final policyNames = RegExp(
      r'^create policy ([a-z_]+)$',
      multiLine: true,
    ).allMatches(sql).map((match) => match.group(1)).toSet();
    expect(policyNames, <String>{
      'catalog_foods_select_published',
      'catalog_food_aliases_select_visible_parent',
      'catalog_food_portions_select_visible_parent',
      'user_foods_select_own',
      'user_food_aliases_select_own',
      'user_food_portions_select_own',
      'food_log_entries_select_own',
    });
    expect(
      RegExp(r'^for select$', multiLine: true).allMatches(sql),
      hasLength(7),
    );
    expect(sql, isNot(contains('for insert')));
    expect(sql, isNot(contains('for update')));
    expect(sql, isNot(contains('for delete')));
    expect(sql, isNot(contains('using (true)')));
    expect(sql, isNot(contains('to anon')));
    expect(sql, isNot(contains('food_mutation_receipts_select')));
  });

  test('food table grants are SELECT-only and receipts remain inaccessible', () {
    final sql = _readCanonicalMigration(foodSchemaMigration).toLowerCase();
    expect(
      RegExp(
        r'^revoke all privileges on table public\.[a-z_]+$',
        multiLine: true,
      ).allMatches(sql),
      hasLength(8),
    );
    expect(
      RegExp(
        r'^grant select on table public\.[a-z_]+ to authenticated;$',
        multiLine: true,
      ).allMatches(sql),
      hasLength(7),
    );
    expect(sql, isNot(contains('grant insert')));
    expect(sql, isNot(contains('grant update')));
    expect(sql, isNot(contains('grant delete')));
    expect(sql, isNot(contains('grant all')));
    expect(
      sql,
      isNot(
        contains(
          'grant select on table public.food_mutation_receipts to authenticated',
        ),
      ),
    );
    expect(sql, isNot(contains('service_role')));
  });

  test(
    'ownership-preserving foreign keys support controlled account deletion',
    () {
      final sql = _readCanonicalMigration(foodSchemaMigration).toLowerCase();
      final normalized = sql.replaceAll(RegExp(r'\s+'), ' ');
      expect(
        normalized,
        contains(
          'foreign key (user_id) references public.profiles (id) '
          'on delete cascade',
        ),
      );
      expect(
        normalized,
        contains(
          'foreign key (user_id, user_food_id) references '
          'public.user_foods (user_id, id) on delete cascade',
        ),
      );
      expect(
        normalized,
        contains(
          'constraint food_log_entries_user_food_fkey foreign key '
          '(user_id, user_food_id) references public.user_foods (user_id, id) '
          'on delete no action deferrable initially deferred',
        ),
      );
      expect(
        normalized,
        contains(
          'constraint food_log_entries_user_food_portion_fkey foreign key '
          '(user_id, user_food_id, user_food_portion_id) references '
          'public.user_food_portions (user_id, user_food_id, id) '
          'on delete no action deferrable initially deferred',
        ),
      );
      expect(
        normalized,
        contains(
          'constraint food_log_entries_catalog_food_id_fkey foreign key '
          '(catalog_food_id) references public.catalog_foods (id) '
          'on delete restrict',
        ),
      );
      expect(
        normalized,
        contains(
          'constraint catalog_food_aliases_catalog_food_id_fkey foreign key '
          '(catalog_food_id) references public.catalog_foods (id) '
          'on delete cascade',
        ),
      );
    },
  );

  test('meal, source XOR, and selected portion integrity are constrained', () {
    final sql = _readCanonicalMigration(foodSchemaMigration).toLowerCase();
    final normalized = sql.replaceAll(RegExp(r'\s+'), ' ');
    expect(sql, contains('constraint food_log_entries_meal_context_valid'));
    expect(
      normalized,
      contains("meal_kind = 'meal' and meal_number between 1 and 8"),
    );
    expect(normalized, contains("meal_kind = 'snack' and meal_number is null"));
    expect(
      normalized,
      contains(
        'check ((catalog_food_id is not null) <> '
        '(user_food_id is not null))',
      ),
    );
    expect(
      normalized,
      contains(
        'foreign key (catalog_food_id, catalog_food_portion_id) references '
        'public.catalog_food_portions (catalog_food_id, id)',
      ),
    );
    expect(
      normalized,
      contains(
        'foreign key (user_id, user_food_id, user_food_portion_id) references '
        'public.user_food_portions (user_id, user_food_id, id)',
      ),
    );
    expect(
      sql,
      contains('constraint food_log_entries_source_portion_consistent'),
    );
    expect(
      sql,
      contains('constraint food_log_entries_portion_snapshot_consistent'),
    );
    expect(sql, contains('source_reference_snapshot text not null'));
    expect(sql, contains('source_version_snapshot text not null'));
    expect(
      normalized,
      contains(
        "catalog_food_id is not null and source_kind_snapshot = 'catalog' "
        'and source_reference_snapshot is not null '
        'and source_version_snapshot is not null',
      ),
    );
    expect(
      normalized,
      contains(
        "user_food_id is not null and source_kind_snapshot = 'user' "
        'and source_reference_snapshot is not null '
        'and source_version_snapshot is not null',
      ),
    );
  });

  test('nutrition uses bounded fixed decimals and deterministic snapshots', () {
    final sql = _readCanonicalMigration(foodSchemaMigration).toLowerCase();
    expect(sql, isNot(contains('double precision')));
    expect(sql, isNot(contains(' real ')));
    expect(sql, contains('numeric(10, 4)'));
    expect(sql, contains('numeric(9, 4)'));
    expect(sql, contains('numeric(12, 4)'));
    expect(sql, contains('calories_per_100g between 0 and 2000'));
    expect(sql, contains('carbohydrate_per_100g between 0 and 100'));
    expect(sql, contains('quantity_grams > 0 and quantity_grams <= 5000'));
    expect(sql, contains('gram_weight > 0 and gram_weight <= 5000'));
    expect(
      RegExp(r'_snapshot = pg_catalog\.round\(').allMatches(sql),
      hasLength(4),
    );
    expect(
      RegExp(
        r'_per_100g_snapshot \* quantity_grams / 100,\s+4',
      ).allMatches(sql),
      hasLength(4),
    );
    expect(sql, isNot(contains('current_date')));
  });

  test('food schema defines only query-backed indexes', () {
    final sql = _readCanonicalMigration(foodSchemaMigration).toLowerCase();
    expect(
      RegExp(r'^  constraint [a-z_]+', multiLine: true).allMatches(sql),
      hasLength(89),
    );
    final indexNames = RegExp(
      r'^create (?:unique )?index ([a-z_]+)$',
      multiLine: true,
    ).allMatches(sql).map((match) => match.group(1)).toSet();
    expect(indexNames, <String>{
      'catalog_foods_normalized_display_name_idx',
      'catalog_food_aliases_normalized_alias_idx',
      'catalog_food_portions_food_sort_idx',
      'catalog_food_portions_one_active_default_idx',
      'user_foods_owner_normalized_display_name_idx',
      'user_food_aliases_owner_normalized_alias_idx',
      'user_food_portions_owner_food_sort_idx',
      'user_food_portions_one_active_default_idx',
      'food_log_entries_owner_diary_meal_idx',
      'food_log_entries_recent_catalog_idx',
      'food_log_entries_recent_user_food_idx',
      'food_log_entries_catalog_food_fkey_idx',
      'food_log_entries_catalog_portion_fkey_idx',
      'food_log_entries_user_food_portion_fkey_idx',
    });
    expect(
      RegExp(
        r'create unique index [^;]+one_active_default_idx[\s\S]+?'
        r'where is_active and is_default;',
      ).allMatches(sql),
      hasLength(2),
    );
    expect(sql, isNot(contains('food_mutation_receipts_created_at_idx')));
    expect(
      sql,
      contains(
        'create index food_log_entries_catalog_food_fkey_idx\n'
        'on public.food_log_entries (catalog_food_id)\n'
        'where catalog_food_id is not null;',
      ),
    );
  });

  test('mutation receipts are server-only and constrained for 4B2', () {
    final sql = _readCanonicalMigration(foodSchemaMigration).toLowerCase();
    final normalized = sql.replaceAll(RegExp(r'\s+'), ' ');
    expect(normalized, contains('primary key (user_id, idempotency_key)'));
    expect(
      normalized,
      contains(
        "operation in ( 'save_user_food', 'archive_user_food', "
        "'log_food_entry', 'update_food_log_entry', "
        "'delete_food_log_entry' )",
      ),
    );
    expect(
      normalized,
      contains("check (pg_catalog.jsonb_typeof(request_payload) = 'object')"),
    );
    expect(
      normalized,
      contains('check (pg_catalog.pg_column_size(request_payload) <= 16384)'),
    );
    expect(
      sql,
      contains(
        'alter table public.food_mutation_receipts enable row level security',
      ),
    );
    expect(sql, isNot(contains('food_mutation_receipts_select')));
    expect(
      sql,
      isNot(
        contains(
          'grant select on table public.food_mutation_receipts to authenticated',
        ),
      ),
    );
  });

  test('food schema has balanced static SQL delimiters', () {
    final sql = _readCanonicalMigration(foodSchemaMigration);
    expect(_countOccurrences(sql, r'$function$'), 4);
    expect(_countOccurrences(sql, '('), _countOccurrences(sql, ')'));
    expect(_countOccurrences(sql, 'begin;'), 1);
    expect(_countOccurrences(sql, 'commit;'), 1);
  });

  test('food RPC migration canonical content is pinned', () {
    final sql = _readCanonicalMigration(foodRpcMigration);
    expect(
      _canonicalGitBlobHash(sql),
      'e4adf8c82380af59eeda35b4aa9e68254abe8d21',
    );
    expect(
      _canonicalGitBlobHash(_readCanonicalMigration(foodSchemaMigration)),
      '6e0b2db61ddfb716d286e15366bd54893d397598',
    );
  });

  test('food stale conflicts use a non-retryable HTTP 409 contract', () {
    final sql = _readCanonicalMigration(foodRpcConflictMigration);
    final lowerSql = sql.toLowerCase();
    final replacedFunctions = RegExp(
      r'^create or replace function public\.([a-z_]+)\($',
      multiLine: true,
    ).allMatches(lowerSql).map((match) => match.group(1)).toList();

    expect(replacedFunctions, <String>['save_user_food', 'archive_user_food']);
    expect(
      RegExp(
        r"errcode = 'pt409', message = 'stale version'",
      ).allMatches(lowerSql),
      hasLength(2),
    );
    expect(
      RegExp(r"errcode\s*=\s*'40[0-9a-z]{3}'").hasMatch(lowerSql),
      isFalse,
    );
    expect(lowerSql.trim(), startsWith('begin;'));
    expect(lowerSql.trim(), endsWith('commit;'));
    expect(lowerSql, isNot(contains('create table')));
    expect(lowerSql, isNot(contains('alter table')));
    expect(lowerSql, isNot(contains('drop function')));
    expect(lowerSql, isNot(contains('grant execute')));
    expect(lowerSql, isNot(contains('revoke execute')));
    expect(lowerSql, isNot(contains('alter function')));
  });

  test('corrective migration preserves both exact food RPC definitions', () {
    final original = _readCanonicalMigration(foodRpcMigration).toLowerCase();
    final corrective = _readCanonicalMigration(
      foodRpcConflictMigration,
    ).toLowerCase();

    for (final name in <String>['save_user_food', 'archive_user_food']) {
      final originalFunction = _extractFoodRpcFunction(original, name);
      final expected = originalFunction
          .replaceFirst(
            'create function public.',
            'create or replace function public.',
          )
          .replaceAll(
            "errcode = '40001', message = 'stale version'",
            "errcode = 'pt409', message = 'stale version'",
          );
      final actual = _extractCorrectiveFoodRpcFunction(corrective, name);

      expect(actual, expected, reason: name);
      expect(actual, contains('returns table ('));
      expect(actual, contains('language plpgsql'));
      expect(actual, contains('volatile'));
      expect(actual, contains('security definer'));
      expect(actual, contains("set search_path = ''"));
      expect(actual, isNot(contains("errcode = '40001'")));
      expect(actual, isNot(contains("errcode = '40p01'")));

      final staleFailure = actual.indexOf(
        "errcode = 'pt409', message = 'stale version'",
      );
      final receiptInsert = actual.indexOf(
        'insert into public.food_mutation_receipts',
      );
      expect(staleFailure, greaterThan(0), reason: name);
      expect(receiptInsert, greaterThan(staleFailure), reason: name);
      expect(
        actual.indexOf('update public.user_foods as food'),
        greaterThan(staleFailure),
        reason: name,
      );
    }
  });

  test('food RPC migration exposes exactly three controlled functions', () {
    final sql = _readCanonicalMigration(foodRpcMigration).toLowerCase();
    final functions = RegExp(
      r'^create function public\.([a-z_]+)\($',
      multiLine: true,
    ).allMatches(sql).map((match) => match.group(1)).toList();
    expect(functions, <String>[
      'search_foods',
      'save_user_food',
      'archive_user_food',
    ]);
    _expectControlledFoodRpc(
      sql,
      name: 'search_foods',
      signature: 'text, integer, integer',
    );
    _expectControlledFoodRpc(
      sql,
      name: 'save_user_food',
      signature:
          'uuid, integer, text, text, text, numeric, numeric, numeric, '
          'numeric, text, numeric, text, numeric, text[], uuid',
    );
    _expectControlledFoodRpc(
      sql,
      name: 'archive_user_food',
      signature: 'uuid, integer, uuid',
    );
    expect(sql, isNot(contains('p_user_id')));
  });

  test('food RPC execute privileges are exact and authenticated-only', () {
    final sql = _readCanonicalMigration(foodRpcMigration).toLowerCase();
    expect(
      RegExp(
        r'^revoke execute on function public\.',
        multiLine: true,
      ).allMatches(sql),
      hasLength(3),
    );
    expect(
      RegExp(
        r'^from public, anon, authenticated;$',
        multiLine: true,
      ).allMatches(sql),
      hasLength(3),
    );
    expect(
      RegExp(
        r'^grant execute on function public\.',
        multiLine: true,
      ).allMatches(sql),
      hasLength(3),
    );
    expect(
      RegExp(r'^to authenticated;$', multiLine: true).allMatches(sql),
      hasLength(3),
    );
    expect(sql, isNot(contains('to anon')));
    expect(sql, isNot(contains('service_role')));
    expect(sql, isNot(contains('grant insert')));
    expect(sql, isNot(contains('grant update')));
    expect(sql, isNot(contains('grant delete')));
    expect(sql, isNot(contains('create policy')));
  });

  test('food search is bounded, normalized, and manually scoped', () {
    final sql = _readCanonicalMigration(foodRpcMigration).toLowerCase();
    final searchSql = _extractFoodRpcFunction(sql, 'search_foods');
    expect(searchSql, contains("p_query text default ''"));
    expect(searchSql, contains('p_limit integer default 20'));
    expect(searchSql, contains('p_offset integer default 0'));
    expect(searchSql, contains('pg_catalog.char_length(v_query_input) > 120'));
    expect(searchSql, contains('p_limit < 1'));
    expect(searchSql, contains('p_limit > 50'));
    expect(searchSql, contains('p_offset < 0'));
    expect(searchSql, contains('p_offset > 500'));
    expect(searchSql, contains('public.normalize_food_search_text'));
    expect(searchSql, contains("food.review_status = 'published'"));
    expect(searchSql, contains('food.retired_at is null'));
    expect(searchSql, contains('food.user_id = v_user_id'));
    expect(searchSql, contains('food.archived_at is null'));
    expect(
      RegExp(r'entry\.user_id = v_user_id').allMatches(searchSql),
      hasLength(2),
    );
    expect(searchSql, contains("recent.recent_source_kind = 'catalog'"));
    expect(searchSql, contains("recent.recent_source_kind = 'user'"));
    expect(searchSql, isNot(contains('execute ')));
    expect(searchSql, isNot(contains('pg_trgm')));
  });

  test('food search deduplicates recents and ranks deterministically', () {
    final sql = _readCanonicalMigration(foodRpcMigration).toLowerCase();
    final searchSql = _extractFoodRpcFunction(sql, 'search_foods');
    expect(searchSql, contains('group by entry.catalog_food_id'));
    expect(searchSql, contains('group by entry.user_food_id'));
    expect(
      RegExp(r'pg_catalog\.max\(entry\.logged_at\)').allMatches(searchSql),
      hasLength(2),
    );
    for (var rank = 1; rank <= 7; rank++) {
      expect(searchSql, contains('then $rank'));
    }
    expect(searchSql, contains('ranked.recent_logged_at desc nulls last'));
    expect(
      searchSql,
      contains(
        'public.normalize_food_search_text(ranked.candidate_display_name)',
      ),
    );
    expect(searchSql, contains('ranked.candidate_source_kind'));
    expect(searchSql, contains('ranked.candidate_food_id'));
    expect(
      _normalizeSqlWhitespace(searchSql),
      contains(
        'order by ranked.candidate_match_rank, '
        '(ranked.recent_logged_at is not null) desc, '
        'ranked.recent_logged_at desc nulls last, '
        'public.normalize_food_search_text('
        'ranked.candidate_display_name), '
        'ranked.candidate_source_kind, ranked.candidate_food_id',
      ),
    );
    expect(searchSql, contains('limit p_limit'));
    expect(searchSql, contains('offset p_offset'));
  });

  test('food search uses one deterministic active default portion', () {
    final sql = _readCanonicalMigration(foodRpcMigration).toLowerCase();
    final searchSql = _extractFoodRpcFunction(sql, 'search_foods');
    expect(
      RegExp(r'and food_portion\.is_active').allMatches(searchSql),
      hasLength(2),
    );
    expect(
      RegExp(r'and food_portion\.is_default').allMatches(searchSql),
      hasLength(2),
    );
    expect(
      RegExp(
        r'order by food_portion\.sort_order, food_portion\.id',
      ).allMatches(searchSql),
      hasLength(2),
    );
    expect(
      searchSql,
      contains('coalesce(ranked.candidate_portion_grams, 100)'),
    );
    expect(searchSql, contains('/ 100,'));
    expect(searchSql, isNot(contains('returns table (\n  user_id')));
  });

  test('food mutations serialize and enforce canonical receipt replay', () {
    final sql = _readCanonicalMigration(foodRpcMigration).toLowerCase();
    expect(
      RegExp(r'pg_catalog\.pg_advisory_xact_lock\(').allMatches(sql),
      hasLength(2),
    );
    expect(
      RegExp(r'pg_catalog\.hashtext\(v_user_id::text\)').allMatches(sql),
      hasLength(2),
    );
    expect(
      RegExp(
        r'pg_catalog\.pg_column_size\(v_payload\) > 16384',
      ).allMatches(sql),
      hasLength(2),
    );
    expect(
      RegExp(r'v_receipt\.request_payload = v_payload').allMatches(sql),
      hasLength(2),
    );
    expect(
      RegExp(
        r"errcode = '23505', message = 'idempotency key conflict'",
      ).allMatches(sql),
      hasLength(2),
    );
    expect(
      RegExp(r'insert into public\.food_mutation_receipts').allMatches(sql),
      hasLength(2),
    );
    expect(sql, isNot(contains('password')));
    expect(sql, isNot(contains('token')));
    expect(sql, isNot(contains('email')));
    for (final errorCode in <String>[
      '28000',
      '22023',
      'p0002',
      '40001',
      '23505',
      '55000',
    ]) {
      expect(sql, contains("errcode = '$errorCode'"));
    }
  });

  test('save user food derives nutrition and canonicalizes aliases', () {
    final sql = _readCanonicalMigration(foodRpcMigration).toLowerCase();
    final saveSql = _extractFoodRpcFunction(sql, 'save_user_food');
    expect(saveSql, contains("v_basis not in ('per_100g', 'serving')"));
    expect(saveSql, contains('v_declared_calories * 100 / v_serving_grams'));
    expect(saveSql, contains('v_calories_per_100g > 2000'));
    expect(saveSql, contains('v_carbohydrate_per_100g > 100'));
    expect(saveSql, contains('pg_catalog.cardinality(p_aliases), 0) > 20'));
    expect(saveSql, contains('group by public.normalize_food_search_text'));
    expect(saveSql, contains('order by alias_value.normalized_alias'));
    expect(saveSql, contains('v_normalized_display_name'));
    expect(saveSql, contains('v_normalized_brand'));
    expect(saveSql, contains('v_default_normalized_label'));
    expect(saveSql, contains('v_normalized_alias'));
    expect(
      saveSql,
      contains(
        'pg_catalog.char_length(v_normalized_display_name) '
        'not between 1 and 320',
      ),
    );
    expect(
      saveSql,
      contains(
        'pg_catalog.char_length(v_normalized_brand) not between 1 and 240',
      ),
    );
    expect(
      saveSql,
      contains(
        'pg_catalog.char_length(v_default_normalized_label) '
        'not between 1 and 160',
      ),
    );
    expect(
      saveSql,
      contains(
        'pg_catalog.char_length(v_normalized_alias) not between 1 and 320',
      ),
    );
    expect(
      saveSql,
      contains("'aliases', pg_catalog.to_jsonb(v_normalized_aliases)"),
    );
    expect(saveSql, contains("'alternate'"));
    expect(saveSql, isNot(contains('p_calories_per_100g')));
    expect(saveSql, isNot(contains('p_normalized')));
    final normalizedGuard = saveSql.indexOf(
      'pg_catalog.char_length(v_normalized_display_name)',
    );
    final advisoryLock = saveSql.indexOf('pg_catalog.pg_advisory_xact_lock(');
    final firstDomainWrite = saveSql.indexOf('insert into public.user_foods');
    expect(normalizedGuard, greaterThan(0));
    expect(advisoryLock, greaterThan(normalizedGuard));
    expect(firstDomainWrite, greaterThan(advisoryLock));
  });

  test('food RPC runtime plan covers review regression fixtures', () {
    final plan = _normalizeSqlWhitespace(
      _readCanonicalMigration(foodRpcRuntimePlan).toLowerCase(),
    );
    for (final whitespaceFixture in <String>[
      r"e'\t'",
      r"e'\n'",
      r"e'\r\n'",
      'mixed tabs/spaces/newlines',
      'unicode whitespace',
    ]) {
      expect(plan, contains(whitespaceFixture));
    }
    for (final concurrencyCase in <String>[
      'concurrent identical creates',
      'different save payloads',
      'save and archive',
      'two different keys',
      'save versus archive',
    ]) {
      expect(plan, contains(concurrencyCase));
    }
    expect(plan, contains('function-acl denial `42501`'));
    expect(plan, contains('private exact `apple`'));
    expect(plan, contains('catalog contains `pineapple`'));
    expect(plan, contains('no duplicates'));
    expect(plan, contains('no missing rows'));
    expect(plan, contains('explain (analyze, buffers)'));
    expect(plan, contains('no receipt'));
    expect(plan, contains('same idempotency uuid'));
  });

  test('save user food is owner/version scoped and preserves no-ops', () {
    final sql = _readCanonicalMigration(foodRpcMigration).toLowerCase();
    final saveSql = _extractFoodRpcFunction(sql, 'save_user_food');
    expect(saveSql, contains('food.user_id = v_user_id'));
    expect(saveSql, contains('for update;'));
    expect(saveSql, contains("message = 'resource unavailable'"));
    expect(saveSql, contains("message = 'archived food unavailable'"));
    expect(saveSql, contains("message = 'stale version'"));
    expect(
      saveSql,
      contains('if v_scalar_changed or v_aliases_changed or v_portion_changed'),
    );
    expect(saveSql, contains('version = food.version + 1'));
    expect(saveSql, contains('else\n      result_version := v_food.version;'));
    expect(saveSql, contains('if v_aliases_changed then'));
    expect(saveSql, contains('if v_portion_changed then'));
    _expectReceiptMutationBoundary(saveSql, 'save_user_food');
  });

  test('default portions are deactivated or reused without hard deletion', () {
    final sql = _readCanonicalMigration(foodRpcMigration).toLowerCase();
    final saveSql = _extractFoodRpcFunction(sql, 'save_user_food');
    expect(saveSql, contains('is_default = false'));
    expect(saveSql, contains('is_active = false'));
    expect(
      saveSql,
      contains('portion.normalized_label = v_default_normalized_label'),
    );
    expect(saveSql, contains('insert into public.user_food_portions'));
    expect(saveSql, isNot(contains('delete from public.user_food_portions')));
    expect(saveSql, isNot(contains('update public.food_log_entries')));
    expect(saveSql, isNot(contains('delete from public.food_log_entries')));
  });

  test('archive is owner/version scoped, soft, and repeatable', () {
    final sql = _readCanonicalMigration(foodRpcMigration).toLowerCase();
    final archiveSql = _extractFoodRpcFunction(sql, 'archive_user_food');
    expect(archiveSql, contains('food.user_id = v_user_id'));
    expect(archiveSql, contains('v_food.version <> p_expected_version'));
    expect(archiveSql, contains('if v_food.archived_at is null then'));
    expect(archiveSql, contains('archived_at = pg_catalog.now()'));
    expect(archiveSql, contains('version = food.version + 1'));
    expect(archiveSql, contains('else\n    result_version := v_food.version;'));
    expect(archiveSql, isNot(contains('delete from public.user_foods')));
    expect(archiveSql, isNot(contains('delete from public.user_food_aliases')));
    expect(
      archiveSql,
      isNot(contains('delete from public.user_food_portions')),
    );
    expect(archiveSql, isNot(contains('update public.food_log_entries')));
    _expectReceiptMutationBoundary(archiveSql, 'archive_user_food');
  });

  test('food RPC migration is transactional, seed-free, and balanced', () {
    final sql = _readCanonicalMigration(foodRpcMigration);
    final lowerSql = sql.toLowerCase();
    expect(lowerSql.trim(), startsWith('begin;'));
    expect(lowerSql.trim(), endsWith('commit;'));
    expect(_countOccurrences(sql, r'$function$'), 6);
    expect(_countOccurrences(sql, '('), _countOccurrences(sql, ')'));
    expect(_countOccurrences(lowerSql, 'begin;'), 1);
    expect(_countOccurrences(lowerSql, 'commit;'), 1);
    expect(lowerSql, isNot(contains('insert into public.catalog_foods')));
    expect(
      lowerSql,
      isNot(contains('insert into public.catalog_food_aliases')),
    );
    expect(
      lowerSql,
      isNot(contains('insert into public.catalog_food_portions')),
    );
    expect(lowerSql, isNot(contains('create table')));
    expect(lowerSql, isNot(contains('alter table')));
    expect(lowerSql, isNot(contains('drop table')));
    expect(lowerSql, isNot(contains('drop function')));
    expect(lowerSql, isNot(contains('pg_catalog.coalesce')));
    expect(lowerSql, isNot(contains('pg_catalog.nullif')));
  });
}

String _extractFoodRpcFunction(String sql, String name) {
  final startMarker = 'create function public.$name(';
  final start = sql.indexOf(startMarker);
  expect(start, greaterThanOrEqualTo(0), reason: name);
  final end = sql.indexOf(r'$function$;', start);
  expect(end, greaterThan(start), reason: name);
  return sql.substring(start, end + r'$function$;'.length);
}

String _extractCorrectiveFoodRpcFunction(String sql, String name) {
  final startMarker = 'create or replace function public.$name(';
  final start = sql.indexOf(startMarker);
  expect(start, greaterThanOrEqualTo(0), reason: name);
  final end = sql.indexOf(r'$function$;', start);
  expect(end, greaterThan(start), reason: name);
  return sql.substring(start, end + r'$function$;'.length);
}

void _expectControlledFoodRpc(
  String sql, {
  required String name,
  required String signature,
}) {
  final functionSql = _extractFoodRpcFunction(sql, name);
  expect(functionSql, contains('security definer'), reason: name);
  expect(functionSql, contains("set search_path = ''"), reason: name);
  expect(functionSql, contains('v_user_id uuid := auth.uid();'), reason: name);
  expect(functionSql, contains('if v_user_id is null then'), reason: name);
  expect(functionSql, contains("errcode = '28000'"), reason: name);

  final normalizedSql = _normalizeSqlWhitespace(sql);
  final exactSignature = 'public.$name($signature)';
  expect(
    normalizedSql,
    contains(
      'revoke execute on function $exactSignature '
      'from public, anon, authenticated;',
    ),
    reason: name,
  );
  expect(
    normalizedSql,
    contains('grant execute on function $exactSignature to authenticated;'),
    reason: name,
  );
}

void _expectReceiptMutationBoundary(String functionSql, String operation) {
  expect(functionSql, contains('pg_catalog.pg_advisory_xact_lock('));
  expect(functionSql, contains('pg_catalog.hashtext(v_user_id::text)'));
  expect(functionSql, contains('pg_catalog.hashtext(p_idempotency_key::text)'));
  expect(functionSql, contains('receipt.user_id = v_user_id'));
  expect(functionSql, contains('receipt.idempotency_key = p_idempotency_key'));
  expect(functionSql, contains("v_receipt.operation = '$operation'"));
  expect(functionSql, contains('v_receipt.request_payload = v_payload'));
  expect(functionSql, contains("errcode = '23505'"));
  expect(functionSql, contains('insert into public.food_mutation_receipts'));
  expect(functionSql, contains("'$operation'"));
}

String _normalizeSqlWhitespace(String sql) {
  return sql
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'\(\s+'), '(')
      .replaceAll(RegExp(r'\s+\)'), ')')
      .trim();
}

int _countOccurrences(String input, String pattern) {
  return pattern.allMatches(input).length;
}

String _canonicalGitBlobHash(String content) {
  final canonicalContent = _canonicalizeLineEndings(content);
  final contentBytes = utf8.encode(canonicalContent);
  final headerBytes = utf8.encode('blob ${contentBytes.length}\u0000');
  return _sha1Hex(<int>[...headerBytes, ...contentBytes]);
}

String _readCanonicalMigration(String path) {
  return _canonicalizeLineEndings(File(path).readAsStringSync(encoding: utf8));
}

String _canonicalizeLineEndings(String value) {
  return value.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
}

String _sha1Hex(List<int> input) {
  const mask32 = 0xffffffff;
  final message = <int>[...input, 0x80];
  while (message.length % 64 != 56) {
    message.add(0);
  }

  final bitLength = input.length * 8;
  for (var shift = 56; shift >= 0; shift -= 8) {
    message.add((bitLength >> shift) & 0xff);
  }

  var h0 = 0x67452301;
  var h1 = 0xefcdab89;
  var h2 = 0x98badcfe;
  var h3 = 0x10325476;
  var h4 = 0xc3d2e1f0;
  final words = List<int>.filled(80, 0);

  for (var offset = 0; offset < message.length; offset += 64) {
    for (var index = 0; index < 16; index++) {
      final byteOffset = offset + (index * 4);
      words[index] =
          (message[byteOffset] << 24) |
          (message[byteOffset + 1] << 16) |
          (message[byteOffset + 2] << 8) |
          message[byteOffset + 3];
    }
    for (var index = 16; index < 80; index++) {
      words[index] = _rotateLeft(
        words[index - 3] ^
            words[index - 8] ^
            words[index - 14] ^
            words[index - 16],
        1,
      );
    }

    var a = h0;
    var b = h1;
    var c = h2;
    var d = h3;
    var e = h4;

    for (var index = 0; index < 80; index++) {
      late final int function;
      late final int constant;
      if (index < 20) {
        function = (b & c) | ((~b) & d);
        constant = 0x5a827999;
      } else if (index < 40) {
        function = b ^ c ^ d;
        constant = 0x6ed9eba1;
      } else if (index < 60) {
        function = (b & c) | (b & d) | (c & d);
        constant = 0x8f1bbcdc;
      } else {
        function = b ^ c ^ d;
        constant = 0xca62c1d6;
      }

      final temporary =
          (_rotateLeft(a, 5) + function + e + constant + words[index]) & mask32;
      e = d;
      d = c;
      c = _rotateLeft(b, 30);
      b = a;
      a = temporary;
    }

    h0 = (h0 + a) & mask32;
    h1 = (h1 + b) & mask32;
    h2 = (h2 + c) & mask32;
    h3 = (h3 + d) & mask32;
    h4 = (h4 + e) & mask32;
  }

  return <int>[
    h0,
    h1,
    h2,
    h3,
    h4,
  ].map((word) => word.toRadixString(16).padLeft(8, '0')).join();
}

int _rotateLeft(int value, int amount) {
  return ((value << amount) | (value >>> (32 - amount))) & 0xffffffff;
}
