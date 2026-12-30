import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Security/scope lint only. These tests do NOT parse/execute PostgreSQL or prove RLS.
void main() {
  final sql = File(
    'supabase/proposals/20261202000100_workout_foundation.sql',
  ).readAsStringSync().replaceAll(RegExp(r'--[^\n]*'), '');
  final preflight = File(
    'supabase/proposals/workout_preflight.READONLY.sql',
  ).readAsStringSync().replaceAll(RegExp(r'--[^\n]*'), '');
  const publicTables = {
    'public.workout_exercises',
    'public.workout_exercise_bases',
    'public.workout_sessions',
    'public.workout_session_exercises',
    'public.workout_sets',
  };
  const internalTables = {
    'noura_workout_private.workout_previews',
    'noura_workout_private.workout_mutation_receipts',
  };
  test(
    'proposal stays outside automatic migrations with atomic fail-closed guard',
    () {
      expect(
        File(
          'supabase/migrations/20261202000100_workout_foundation.sql',
        ).existsSync(),
        isFalse,
      );
      expect(sql.trim().startsWith('BEGIN;'), isTrue);
      expect(sql.trim().endsWith('COMMIT;'), isTrue);
      expect(
        sql.indexOf('RAISE EXCEPTION'),
        lessThan(sql.indexOf('CREATE SCHEMA')),
      );
      expect(sql, contains("current_user <> 'postgres'"));
      expect(sql, isNot(contains('IF NOT EXISTS')));
      expect(sql, contains("p.proname LIKE 'workout\\_%'"));
    },
  );
  test('DDL creates only scoped new tables and enables RLS on every one', () {
    final tables = RegExp(
      r'CREATE TABLE\s+([\w.]+)',
      caseSensitive: false,
    ).allMatches(sql).map((m) => m[1]!).toSet();
    expect(tables, {...publicTables, ...internalTables});
    final protected = RegExp(
      r'ALTER TABLE\s+([\w.]+)\s+ENABLE ROW LEVEL SECURITY',
      caseSensitive: false,
    ).allMatches(sql).map((m) => m[1]!).toSet();
    expect(protected, tables);
    expect(
      RegExp(
        r'^\s*(?:INSERT|UPDATE|DELETE|DROP|TRUNCATE|CREATE FUNCTION|ALTER FUNCTION)\b',
        caseSensitive: false,
        multiLine: true,
      ).hasMatch(sql),
      isFalse,
    );
  });
  test(
    'every grant is exact authenticated SELECT on the five public read tables',
    () {
      final grants = RegExp(
        r'\bGRANT\s+([^;]+);',
        caseSensitive: false,
      ).allMatches(sql).toList();
      final granted = <String>{};
      for (final grant in grants) {
        final parsed = RegExp(
          r'^SELECT ON TABLE ([\w.]+) TO authenticated$',
          caseSensitive: false,
        ).firstMatch(grant[1]!.trim());
        expect(
          parsed,
          isNotNull,
          reason:
              'No client DML, internal reads, PUBLIC/anon or blanket grants.',
        );
        granted.add(parsed![1]!);
      }
      expect(grants.length, publicTables.length);
      expect(granted, publicTables);
      expect(
        sql,
        contains(
          'REVOKE ALL ON SCHEMA noura_workout_private FROM PUBLIC, anon, authenticated',
        ),
      );
      expect(
        sql,
        contains(
          'noura_workout_private.workout_mutation_receipts FROM PUBLIC, anon, authenticated',
        ),
      );
    },
  );
  test(
    'private owner policies are SELECT-only and do not expose internal records',
    () {
      final policies = RegExp(
        r'CREATE POLICY\s+\w+\s+ON\s+([\w.]+)\s+([^;]+);',
        caseSensitive: false,
      ).allMatches(sql).toList();
      expect(policies.length, 5);
      for (final p in policies) {
        expect(publicTables, contains(p[1]));
        expect(p[2], startsWith('FOR SELECT TO authenticated'));
        if (!p[1]!.contains('workout_exercise')) {
          expect(p[2], contains('(SELECT auth.uid()) = owner_id'));
        }
      }
      expect(sql, contains('USING (NOT retired AND EXISTS'));
      expect(sql, contains('WHERE e.id = exercise_id AND NOT e.retired'));
    },
  );
  test(
    'owner/session/mode composite foreign keys preserve child ownership and history',
    () {
      expect(
        sql,
        contains(
          'FOREIGN KEY (owner_id, session_id) REFERENCES public.workout_sessions(owner_id, id) ON DELETE CASCADE',
        ),
      );
      expect(
        sql,
        contains('FOREIGN KEY (owner_id, session_id, entry_id, load_mode)'),
      );
      expect(
        sql,
        contains(
          'REFERENCES public.workout_session_exercises(owner_id, session_id, id, load_mode_snapshot) ON DELETE CASCADE',
        ),
      );
      expect(
        sql,
        contains(
          'REFERENCES public.workout_exercise_bases(exercise_id, id) ON DELETE RESTRICT',
        ),
      );
      expect(sql, contains('catalog_version_snapshot text NOT NULL'));
      expect(sql, contains('UNIQUE (owner_id, command_key)'));
    },
  );
  test('partial draft shape and protected preview bounds remain explicit', () {
    expect(sql, contains('reps integer CHECK (reps BETWEEN 1 AND 1000)'));
    expect(sql, contains("load_mode = 'repsOnly' AND load_kg IS NULL"));
    expect(sql, contains('load_kg > 0 AND load_kg <= 1000'));
    expect(sql, contains("expires_at <= issued_at + interval '5 minutes'"));
    expect(sql, contains("jsonb_typeof(canonical_envelope::jsonb) = 'object'"));
    expect(sql, isNot(contains('current_date')));
    expect(sql, isNot(contains('CREATE EXTENSION')));
  });
  test(
    'metadata preflight is read-only, no user rows, bodies or mutation statements',
    () {
      expect(preflight, contains('ISOLATION LEVEL REPEATABLE READ READ ONLY'));
      expect(preflight.trim().endsWith('ROLLBACK;'), isTrue);
      expect(
        RegExp(
          r'^\s*(?:CREATE|ALTER|DROP|INSERT|UPDATE|DELETE|TRUNCATE|GRANT|REVOKE|COMMIT)\b',
          caseSensitive: false,
          multiLine: true,
        ).hasMatch(preflight),
        isFalse,
      );
      expect(
        RegExp(
          r'\bFROM\s+(?:public|auth|noura_workout_private)\.',
          caseSensitive: false,
        ).hasMatch(preflight),
        isFalse,
      );
      expect(preflight, contains('md5(pg_catalog.pg_get_functiondef(p.oid))'));
      expect(preflight, isNot(contains('auth.users')));
    },
  );
}
