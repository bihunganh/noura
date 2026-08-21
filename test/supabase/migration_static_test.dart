import 'dart:convert';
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

  test(
    'previously applied RPC migration canonical content remains unchanged',
    () {
      final sql = File(appliedMigration).readAsStringSync(encoding: utf8);
      expect(
        _canonicalGitBlobHash(sql),
        '2be09c9687d37eed90a8aad2e6a1f0d8e618dfad',
      );
    },
  );

  test('canonical Git blob hash is portable across line endings', () {
    const lfSql = 'begin;\nselect 1;\ncommit;\n';
    const crlfSql = 'begin;\r\nselect 1;\r\ncommit;\r\n';
    const crSql = 'begin;\rselect 1;\rcommit;\r';
    const changedSql = 'begin;\nselect 2;\ncommit;\n';

    final canonicalHash = _canonicalGitBlobHash(lfSql);
    expect(_canonicalGitBlobHash(crlfSql), canonicalHash);
    expect(_canonicalGitBlobHash(crSql), canonicalHash);
    expect(_canonicalGitBlobHash(changedSql), isNot(canonicalHash));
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

String _canonicalGitBlobHash(String content) {
  final canonicalContent = content
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');
  final contentBytes = utf8.encode(canonicalContent);
  final headerBytes = utf8.encode('blob ${contentBytes.length}\u0000');
  return _sha1Hex(<int>[...headerBytes, ...contentBytes]);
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
