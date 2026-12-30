import 'dart:convert';

import '../application/workout_session_controller.dart';
import '../application/workout_session_draft.dart';
import '../application/workout_set_input.dart';
import '../application/workout_server_preview.dart';
import '../domain/workout.dart';

/// Private local storage schema. Contains no credentials or session tokens.
/// Unknown versions/fields/corruption fail closed; never discard to recover.
abstract final class WorkoutPendingCodec {
  static const maxBytes = 1024 * 1024;

  static String encode(WorkoutPendingCommand pending) {
    _id(pending.ownerId);
    final text = jsonEncode({
      'storage_version': 2,
      'owner_id': pending.ownerId,
      'request_key': pending.command.key,
      'created_at_utc': pending.command.draft.createdAt.toIso8601String(),
      'canonical_command': pending.command.canonicalJson,
      'server_confirmation': pending.confirmation?.toJson(),
    });
    if (utf8.encode(text).length > maxBytes) _invalid();
    return text;
  }

  static WorkoutPendingCommand decode(
    String text, {
    required String ownerId,
    required String requestKey,
  }) {
    try {
      _id(ownerId);
      _id(requestKey);
      if (utf8.encode(text).length > maxBytes) _invalid();
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic> ||
          decoded['storage_version'] is! int ||
          !{1, 2}.contains(decoded['storage_version'])) {
        _invalid();
      }
      final storageVersion = decoded['storage_version'] as int;
      final root = _map(decoded, {
        'storage_version',
        'owner_id',
        'request_key',
        'created_at_utc',
        'canonical_command',
        if (storageVersion == 2) 'server_confirmation',
      });
      if (root['storage_version'] is! int ||
          root['owner_id'] != ownerId ||
          root['request_key'] != requestKey ||
          jsonEncode(root) != text) {
        _invalid();
      }
      final createdText = _string(root['created_at_utc']);
      final created = DateTime.parse(createdText);
      if (!created.isUtc || created.toIso8601String() != createdText) {
        _invalid();
      }
      final canonical = _string(root['canonical_command']);
      final command = _map(jsonDecode(canonical), {
        'contract_version',
        'expected_version',
        'target_status',
        'draft',
      });
      if (storageVersion == 1 &&
          command['contract_version'] != workoutContractVersion) {
        _invalid();
      }
      if (command['expected_version'] is! int) _invalid();
      final draft = _map(command['draft'], {
        'id',
        'date',
        'timezone',
        'title',
        'exercises',
      });
      final entries = _list(draft['exercises'], 50);
      var total = 0;
      final exercises = <WorkoutExerciseDraft>[];
      for (final value in entries) {
        final e = _map(value, {
          'entry_id',
          'exercise_id',
          'display_name',
          'basis_id',
          'side',
          'mode',
          'sets',
          if (storageVersion == 2 &&
              value is Map &&
              value.containsKey('catalog_version'))
            'catalog_version',
        });
        final rows = _list(e['sets'], 100);
        total += rows.length;
        if (total > 500) _invalid();
        final mode = _enum(e['mode'], WorkoutLoadMode.values);
        final sets = <WorkoutSetInput>[];
        for (final value in rows) {
          final s = _map(value, {'id', 'kind', 'performed', 'load', 'reps'});
          if (s['performed'] is! bool ||
              (s['reps'] != null && s['reps'] is! int) ||
              (s['load'] != null && s['load'] is! String)) {
            _invalid();
          }
          sets.add(
            WorkoutSetInput(
              id: _string(s['id']),
              mode: mode,
              kind: _enum(s['kind'], WorkoutSetKind.values),
              performed: s['performed'] as bool,
              loadText: s['load'] as String? ?? '',
              repsText: s['reps']?.toString() ?? '',
            ),
          );
        }
        exercises.add(
          WorkoutExerciseDraft(
            entryId: _string(e['entry_id']),
            exerciseId: _string(e['exercise_id']),
            displayName: _string(e['display_name']),
            basisId: _string(e['basis_id']),
            side: _enum(e['side'], WorkoutSide.values),
            mode: mode,
            catalogVersion: e.containsKey('catalog_version')
                ? _string(e['catalog_version'])
                : null,
            sets: sets,
          ),
        );
      }
      final restored = WorkoutSaveCommand.restore(
        key: requestKey,
        draft: WorkoutSessionDraft(
          id: _string(draft['id']),
          date: WorkoutDate.parse(_string(draft['date'])),
          timezoneIana: _string(draft['timezone']),
          title: _string(draft['title']),
          createdAt: created,
          exercises: exercises,
        ),
        expectedVersion: command['expected_version'] as int,
        status: _enum(command['target_status'], WorkoutStatus.values),
        contractVersion: _string(command['contract_version']),
      );
      if (restored.canonicalJson != canonical) _invalid();
      final confirmation =
          storageVersion == 2 && root['server_confirmation'] != null
          ? WorkoutServerConfirmation.fromJson(root['server_confirmation'])
          : null;
      if (confirmation != null &&
          (restored.contractVersion != workoutServerContractVersion ||
              !confirmation.isBound(
                owner: ownerId,
                key: restored.key,
                envelope: restored.canonicalJson,
                warnings: workoutWarningSignature(
                  restored.draft
                      .validate(
                        completing: restored.status == WorkoutStatus.completed,
                        today: restored.draft.date,
                        retainedDate: restored.draft.date,
                        ownerId: ownerId,
                      )
                      .warnings,
                ),
              ))) {
        _invalid();
      }
      return WorkoutPendingCommand(
        ownerId,
        restored,
        confirmation: confirmation,
      );
    } catch (_) {
      // Do not include private payload or database context in the exception.
      throw const FormatException('Invalid stored workout command.');
    }
  }

  static Map<String, dynamic> _map(Object? value, Set<String> keys) {
    if (value is! Map<String, dynamic> ||
        value.length != keys.length ||
        !keys.every(value.containsKey)) {
      _invalid();
    }
    return value;
  }

  static List<dynamic> _list(Object? value, int max) {
    if (value is! List || value.length > max) _invalid();
    return value;
  }

  static String _string(Object? value) {
    if (value is! String) _invalid();
    return value;
  }

  static T _enum<T extends Enum>(Object? value, List<T> values) =>
      values.singleWhere((e) => e.name == value);
  static void _id(String value) {
    if (value.isEmpty || value != value.trim() || value.length > 160) {
      _invalid();
    }
  }

  static Never _invalid() =>
      throw const FormatException('Invalid stored workout command.');
}
