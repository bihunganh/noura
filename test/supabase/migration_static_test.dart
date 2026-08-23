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
