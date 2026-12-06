import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_config.dart';
import '../../profile/domain/nickname_validator.dart';
import '../application/workout_catalog_option.dart';
import '../application/workout_session_controller.dart';
import '../domain/workout.dart';
import 'supabase_workout_host_controller.dart';
import 'supabase_workout_session_source.dart';
import 'workout_load_trace.dart';

/// Explicit owner/session-scoped zone input. Its production source (per-session
/// selection versus saved preference) is intentionally not chosen by this type.
final class WorkoutTimezoneBinding {
  const WorkoutTimezoneBinding({
    required this.identity,
    required this.timezoneIana,
  });
  final WorkoutIdentity identity;
  final String timezoneIana;
}

typedef WorkoutTimezoneBindingLoader =
    Future<WorkoutTimezoneBinding> Function(WorkoutSessionLease lease);

final class WorkoutContextReadFailure implements Exception {
  const WorkoutContextReadFailure();
  @override
  String toString() => 'Không tải được ngữ cảnh tập luyện an toàn.';
}

typedef _ProfileSnapshot = ({
  String owner,
  String nickname,
  String completed,
  String updated,
});

/// Opt-in protected SELECT adapter for existing profiles and proposed Workout
/// catalog schema. Does not apply/provision schema or claim live RLS acceptance.
/// One isolated REST client per load pins the captured lease token; it never
/// changes the shared Supabase client's headers or exchanges tokens mid-load.
final class SupabaseWorkoutHostContextLoader
    implements WorkoutHostContextLoader {
  SupabaseWorkoutHostContextLoader({
    required SupabaseConfig config,
    required this.timezoneForLease,
    required this.todayForTimezone,
    this.requestTimeout = const Duration(seconds: 5),
    this.trace = const WorkoutLoadTrace(),
  }) : _restUrl = _endpoint(config, false),
       _publicKey = config.normalizedPublishableKey;

  @visibleForTesting
  SupabaseWorkoutHostContextLoader.forTesting({
    required SupabaseConfig config,
    required this.timezoneForLease,
    required this.todayForTimezone,
    this.requestTimeout = const Duration(seconds: 5),
    this.trace = const WorkoutLoadTrace(),
  }) : _restUrl = _endpoint(config, true),
       _publicKey = config.normalizedPublishableKey;

  // Resource bound, not a Q5 cap on the catalog's business size. A larger catalog
  // requires a reviewed snapshot API; never silently return its first page.
  static const maxCatalogRows = 1000;
  static const _catalogProjection =
      'exercise_id,id,basis_label,load_mode,allowed_sides,retired,'
      'exercise:workout_exercises!inner(id,display_name,catalog_version,retired)';
  final String _restUrl;
  final String _publicKey;
  final WorkoutTimezoneBindingLoader timezoneForLease;
  final WorkoutDate Function(String timezoneIana) todayForTimezone;
  final Duration requestTimeout;
  final WorkoutLoadTrace trace;

  static String _endpoint(SupabaseConfig config, bool loopbackTest) {
    final uri = Uri.tryParse(config.normalizedUrl);
    final keyValid = SupabaseConfig(
      url: 'https://validation.invalid',
      publishableKey: config.normalizedPublishableKey,
    ).isValid;
    final schemeValid =
        uri != null &&
        (uri.scheme == 'https' ||
            (loopbackTest &&
                uri.scheme == 'http' &&
                {'127.0.0.1', '::1'}.contains(uri.host)));
    if (!keyValid ||
        !schemeValid ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const WorkoutContextReadFailure();
    }
    return uri.replace(path: '/rest/v1').toString();
  }

  static void _requireLease(WorkoutSessionLease lease) {
    if (!lease.isCurrent) throw const WorkoutContextReadFailure();
  }

  @override
  Future<WorkoutHostContext> load(WorkoutSessionLease lease) async {
    PostgrestClient? rest;
    try {
      _requireLease(lease);
      final zone = await trace.run(
        WorkoutLoadStep.binding,
        // Binding contains a preference read plus at most two calendar read
        // attempts. Each network attempt keeps its own requestTimeout; do not
        // cut the entire sequence off at one attempt's deadline. The host also
        // retains its independent 15-second total context-load bound.
        () => timezoneForLease(lease).timeout(requestTimeout * 3),
      );
      _requireLease(lease);
      if (!identical(zone.identity, lease.identity) ||
          zone.timezoneIana.trim().isEmpty ||
          zone.timezoneIana != zone.timezoneIana.trim() ||
          zone.timezoneIana.length > 160) {
        throw const WorkoutContextReadFailure();
      }
      todayForTimezone(
        zone.timezoneIana,
      ); // Authoritative zone resolver, not string guessing.
      _requireLease(lease);
      rest = PostgrestClient(
        _restUrl,
        headers: {
          'apikey': _publicKey,
          'Authorization': 'Bearer ${lease.accessToken}',
        },
        retryEnabled: false,
        requestTimeout: requestTimeout,
      );
      final profile = await trace.run(
        WorkoutLoadStep.profileBefore,
        () => _readProfile(rest!, lease),
      );
      _requireLease(lease);
      final catalog = await trace.run(
        WorkoutLoadStep.catalog,
        () => rest!
            .from('workout_exercise_bases')
            .select(_catalogProjection)
            .eq('retired', false)
            .eq('exercise.retired', false)
            .order('exercise_id', ascending: true)
            .order('id', ascending: true)
            .range(0, maxCatalogRows - 1)
            .count(CountOption.exact),
      );
      _requireLease(lease);
      if (catalog.count < 0 ||
          catalog.count > maxCatalogRows ||
          catalog.data.length != catalog.count) {
        throw const WorkoutContextReadFailure();
      }
      final options = <WorkoutCatalogOption>[];
      final identities = <(String, String)>{};
      for (final row in catalog.data) {
        final option = _option(row);
        if (!identities.add((option.exerciseId, option.basisId))) {
          throw const WorkoutContextReadFailure();
        }
        options.add(option);
      }
      // Detect profile changes during the catalog read. These SELECTs are NOT a
      // serializable cross-table transaction; preview/save must reauthorize.
      final after = await trace.run(
        WorkoutLoadStep.profileAfter,
        () => _readProfile(rest!, lease),
      );
      if (profile != after) throw const WorkoutContextReadFailure();
      _requireLease(lease);
      return WorkoutHostContext(
        identity: lease.identity,
        profileOwnerId: profile.owner,
        profileComplete: true,
        timezoneIana: zone.timezoneIana,
        catalog: options,
        // Do not relabel history using current catalog names/revisions.
        exerciseLabels: const {},
      );
    } catch (_) {
      // Never forward PostgREST exception details, headers or credentials.
      throw const WorkoutContextReadFailure();
    } finally {
      await rest?.dispose();
    }
  }

  Future<_ProfileSnapshot> _readProfile(
    PostgrestClient rest,
    WorkoutSessionLease lease,
  ) async {
    _requireLease(lease);
    final response = await rest
        .from('profiles')
        .select('id,onboarding_completed_at,nickname,updated_at')
        .eq('id', lease.identity.ownerId)
        .range(0, 1)
        .count(CountOption.exact);
    _requireLease(lease);
    if (response.count != 1 || response.data.length != 1) {
      throw const WorkoutContextReadFailure();
    }
    final row = response.data.single;
    final owner = _text(row['id']);
    final rawNickname = row['nickname'];
    if (rawNickname is! String || !NicknameValidator.isValid(rawNickname)) {
      throw const WorkoutContextReadFailure();
    }
    final nickname = NicknameValidator.normalize(rawNickname);
    final completed = _text(row['onboarding_completed_at']);
    final updated = _text(row['updated_at']);
    if (owner != lease.identity.ownerId ||
        !NicknameValidator.isValid(nickname) ||
        DateTime.tryParse(completed) == null ||
        DateTime.tryParse(updated) == null) {
      throw const WorkoutContextReadFailure();
    }
    return (
      owner: owner,
      nickname: nickname,
      completed: completed,
      updated: updated,
    );
  }

  static String _text(Object? value) {
    if (value is! String ||
        value.trim().isEmpty ||
        value != value.trim() ||
        value.length > 160) {
      throw const WorkoutContextReadFailure();
    }
    return value;
  }

  static WorkoutCatalogOption _option(Map<String, dynamic> row) {
    final exercise = row['exercise'];
    final sides = row['allowed_sides'];
    if (exercise is! Map<String, dynamic> ||
        row['retired'] != false ||
        exercise['retired'] != false ||
        sides is! List ||
        sides.isEmpty ||
        sides.length > WorkoutSide.values.length) {
      throw const WorkoutContextReadFailure();
    }
    final exerciseId = _text(row['exercise_id']);
    if (exerciseId != exercise['id'] ||
        !RegExp(r'^[a-z0-9][a-z0-9._-]{0,159}$').hasMatch(exerciseId)) {
      throw const WorkoutContextReadFailure();
    }
    final mode = switch (row['load_mode']) {
      'externalTotal' => WorkoutLoadMode.externalTotal,
      'repsOnly' => WorkoutLoadMode.repsOnly,
      _ => throw const WorkoutContextReadFailure(),
    };
    final allowedSides = <WorkoutSide>{};
    for (final value in sides) {
      final side = switch (value) {
        'bilateral' => WorkoutSide.bilateral,
        'left' => WorkoutSide.left,
        'right' => WorkoutSide.right,
        _ => throw const WorkoutContextReadFailure(),
      };
      if (!allowedSides.add(side)) throw const WorkoutContextReadFailure();
    }
    return WorkoutCatalogOption(
      exerciseId: exerciseId,
      displayName: _text(exercise['display_name']),
      catalogVersion: _text(exercise['catalog_version']),
      basisId: _text(row['id']),
      basisLabel: _text(row['basis_label']),
      mode: mode,
      allowedSides: allowedSides,
    );
  }
}
