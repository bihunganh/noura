import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const appliedMigration =
      'supabase/migrations/20260821000100_complete_nutrition_onboarding_rpc.sql';
  const hardeningMigration =
      'supabase/migrations/20260822000100_harden_onboarding_rpc_idempotency.sql';

  test('onboarding RPC migration has the controlled transaction boundary', () {
    final sql = File(appliedMigration).readAsStringSync().toLowerCase();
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

  test('previously applied RPC migration remains byte-for-byte unchanged', () {
    final result = Process.runSync('git', <String>[
      'hash-object',
      '--no-filters',
      appliedMigration,
    ]);
    expect(result.exitCode, 0);
    expect(
      (result.stdout as String).trim(),
      '2be09c9687d37eed90a8aad2e6a1f0d8e618dfad',
    );
  });

  test('hardening migration preserves the exact secure RPC contract', () {
    final sql = File(hardeningMigration).readAsStringSync().toLowerCase();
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
    final sql = File(hardeningMigration).readAsStringSync().toLowerCase();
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
}
