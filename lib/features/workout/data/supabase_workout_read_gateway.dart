import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_config.dart';
import '../application/workout_history_controller.dart';
import '../application/workout_server_preview.dart';
import '../application/workout_session_controller.dart';
import '../application/workout_session_draft.dart';
import '../application/workout_set_input.dart';
import '../domain/workout.dart';
import 'supabase_workout_session_source.dart';

final class WorkoutReadFailure implements Exception {
  const WorkoutReadFailure();
  @override
  String toString() => 'Chưa tải được dữ liệu tập luyện đầy đủ. Hãy thử lại.';
}

String newWorkoutUuid() {
  final r = Random.secure();
  final b = List.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 15) | 64;
  b[8] = (b[8] & 63) | 128;
  final h = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

final class _Snapshot {
  _Snapshot(this.lease, this.scope, this.rows, this.watch);
  final WorkoutSessionLease lease;
  final WorkoutHistoryScope scope;
  final List<WorkoutSession> rows;
  final Stopwatch watch;
}

/// Reads one complete server snapshot, then slices locally. No independently
/// fetched child pages, device-time fallback, automatic retry or write endpoint.
/// Implements confirmed interface only to safely block the unimplemented writer.
final class SupabaseWorkoutReadGateway
    implements WorkoutConfirmedSessionGateway, WorkoutHistoryGateway {
  SupabaseWorkoutReadGateway({
    required SupabaseConfig config,
    required this.source,
    this.requestTimeout = const Duration(seconds: 15),
  }) : _url = _endpoint(config, false),
       _key = config.normalizedPublishableKey {
    source.addListener(_clear);
  }
  @visibleForTesting
  SupabaseWorkoutReadGateway.forTesting({
    required SupabaseConfig config,
    required this.source,
    this.requestTimeout = const Duration(seconds: 15),
  }) : _url = _endpoint(config, true),
       _key = config.normalizedPublishableKey {
    source.addListener(_clear);
  }
  final SupabaseWorkoutSessionSource source;
  final String _url, _key;
  final Duration requestTimeout;
  final _snapshots = <String, _Snapshot>{};
  bool _disposed = false;
  void _clear() => _snapshots.clear();
  void dispose() {
    _disposed = true;
    source.removeListener(_clear);
    _clear();
  }

  static String _endpoint(SupabaseConfig c, bool test) {
    final u = Uri.tryParse(c.normalizedUrl);
    if (!SupabaseConfig(
          url: 'https://validation.invalid',
          publishableKey: c.normalizedPublishableKey,
        ).isValid ||
        u == null ||
        u.host.isEmpty ||
        u.userInfo.isNotEmpty ||
        u.hasQuery ||
        u.hasFragment ||
        (u.path.isNotEmpty && u.path != '/') ||
        !(u.scheme == 'https' ||
            (test &&
                u.scheme == 'http' &&
                {'127.0.0.1', '::1'}.contains(u.host)))) {
      throw const WorkoutReadFailure();
    }
    return u.replace(path: '/rest/v1').toString();
  }

  Future<Object?> _rpc(
    WorkoutSessionLease lease,
    String name,
    Map<String, dynamic> params,
  ) async {
    PostgrestClient? rest;
    try {
      if (_disposed || !lease.isCurrent) throw const WorkoutReadFailure();
      rest = PostgrestClient(
        _url,
        headers: {
          'apikey': _key,
          'Authorization': 'Bearer ${lease.accessToken}',
        },
        requestTimeout: requestTimeout,
        retryEnabled: false,
      );
      final value = await rest.rpc(name, params: params);
      if (_disposed || !lease.isCurrent) throw const WorkoutReadFailure();
      return value;
    } catch (_) {
      throw const WorkoutReadFailure();
    } finally {
      try {
        await rest?.dispose();
      } catch (_) {
        throw const WorkoutReadFailure();
      }
      if (_disposed || !lease.isCurrent) throw const WorkoutReadFailure();
    }
  }

  Future<Map<String, String>> timezoneOptions(WorkoutIdentity identity) async {
    final lease = source.capture(identity);
    final root = _map(await _rpc(lease, 'read_workout_timezone_options', {}));
    if (root['protocol_version'] != 'noura-workout-zones-v1' ||
        root['owner_id'] != identity.ownerId) {
      _invalid();
    }
    final zones = _list(root['zones'], 1000);
    final result = <String, String>{};
    for (final zone in zones) {
      final id = _text(zone);
      if (!(id == 'UTC' || id.contains('/')) ||
          id.startsWith('posix/') ||
          id.startsWith('right/') ||
          result.containsKey(id)) {
        _invalid();
      }
      result[id] =
          id; // Display the exact server IANA ID, never invent an offset.
    }
    if (result.isEmpty) _invalid();
    return Map.unmodifiable(result);
  }

  Future<List<WorkoutSavedSession>> _read(
    WorkoutIdentity identity,
    WorkoutHistoryScope scope,
    String? id,
    String nonce,
  ) async {
    final lease = source.capture(identity);
    final value = await _rpc(lease, 'read_workout_snapshot', {
      'p_session_id': id,
      'p_from': scope.from?.value,
      'p_to': scope.to?.value,
      'p_exercise_id': scope.exerciseId,
      'p_request_nonce': nonce,
    });
    final root = _map(value), wireScope = _map(root['scope']);
    if (root['protocol_version'] != 'noura-workout-read-v1' ||
        root['request_nonce'] != nonce ||
        root['owner_id'] != identity.ownerId ||
        root['session_id'] != id ||
        wireScope.length != 4 ||
        wireScope['status'] != 'completed' ||
        wireScope['from'] != scope.from?.value ||
        wireScope['to'] != scope.to?.value ||
        wireScope['exercise_id'] != scope.exerciseId) {
      _invalid();
    }
    final rows = _list(root['sessions'], 1000);
    if (root['total_sessions'] is! int ||
        root['total_sessions'] != rows.length) {
      _invalid();
    }
    final saved = rows
        .map((r) => decodeSavedSession(r, identity.ownerId))
        .toList();
    if (id != null && (saved.length != 1 || saved.single.draft.id != id)) {
      _invalid();
    }
    return saved;
  }

  @override
  Future<WorkoutSavedSession> load(
    WorkoutIdentity identity,
    String sessionId,
  ) async {
    try {
      return (await _read(
        identity,
        WorkoutHistoryScope(),
        _text(sessionId),
        newWorkoutUuid(),
      )).single;
    } catch (_) {
      throw const WorkoutReadFailure();
    }
  }

  @override
  Future<WorkoutHistoryPage> readPage({
    required WorkoutIdentity identity,
    required WorkoutHistoryScope scope,
    required int limit,
    required String? cursor,
    required String? snapshotId,
  }) async {
    try {
      if (_disposed || limit < 1 || limit > 100) _invalid();
      _snapshots.removeWhere(
        (_, s) =>
            !s.lease.isCurrent || s.watch.elapsed >= const Duration(minutes: 1),
      );
      String key;
      _Snapshot snap;
      int start;
      if (cursor == null && snapshotId == null) {
        key = newWorkoutUuid();
        final lease = source.capture(identity);
        final saved = await _read(identity, scope, null, key);
        final rows = saved.map(_history).toList();
        final ids = <String>{};
        for (var i = 0; i < rows.length; i++) {
          if (!scope.contains(rows[i]) ||
              !ids.add(rows[i].id) ||
              (i > 0 && compareWorkoutHistory(rows[i - 1], rows[i]) >= 0)) {
            _invalid();
          }
        }
        if (_disposed || !lease.isCurrent) _invalid();
        snap = _Snapshot(
          lease,
          scope,
          List.unmodifiable(rows),
          Stopwatch()..start(),
        );
        if (_snapshots.length >= 2) _snapshots.remove(_snapshots.keys.first);
        _snapshots[key] = snap;
        start = 0;
      } else {
        if (cursor == null || snapshotId == null) _invalid();
        key = snapshotId;
        final found = _snapshots[key];
        if (found == null ||
            !identical(found.lease.identity, identity) ||
            found.scope.canonicalKey != scope.canonicalKey) {
          _invalid();
        }
        snap = found;
        final parsed = int.tryParse(cursor);
        if (parsed == null ||
            parsed.toString() != cursor ||
            parsed <= 0 ||
            parsed >= snap.rows.length) {
          _invalid();
        }
        start = parsed;
      }
      final end = min(start + limit, snap.rows.length);
      return WorkoutHistoryPage(
        ownerId: identity.ownerId,
        scopeKey: scope.canonicalKey,
        snapshotId: key,
        requestCursor: cursor,
        nextCursor: end < snap.rows.length ? '$end' : null,
        totalSessions: snap.rows.length,
        sessions: snap.rows.sublist(start, end),
      );
    } catch (_) {
      throw const WorkoutReadFailure();
    }
  }

  static WorkoutSession _history(WorkoutSavedSession s) => WorkoutSession(
    id: s.draft.id,
    title: s.draft.title,
    ownerId: s.ownerId,
    date: s.draft.date,
    timezoneIana: s.draft.timezoneIana,
    createdAt: s.draft.createdAt,
    status: s.status,
    exercises: [
      for (final e in s.draft.exercises)
        WorkoutExercise(
          entryId: e.entryId,
          exerciseId: e.exerciseId,
          displayName: e.displayName,
          basisId: e.basisId,
          side: e.side,
          mode: e.mode,
          sets: [for (final set in e.sets) set.validate().normalizedSet!],
        ),
    ],
  );

  /// Shared strict decoder for read snapshots and immutable mutation receipts.
  static WorkoutSavedSession decodeSavedSession(
    Object? value,
    String owner, {
    bool allowLegacy = false,
  }) {
    final r = _map(value), d = _map(r['draft']);
    _keys(r, {'owner_id', 'version', 'status', 'created_at', 'draft'});
    _keys(d, {'id', 'date', 'timezone', 'title', 'exercises'});
    if (r['owner_id'] != owner ||
        r['version'] is! int ||
        (r['version'] as int) < 1 ||
        (r['version'] as int) > 2147483647) {
      _invalid();
    }
    final at = _text(r['created_at']);
    if (!RegExp(
      r'^\d{4}-\d{2}-\d{2}T([01]\d|2[0-3]):[0-5]\d:[0-5]\d(\.\d{1,6})?(Z|\+00:00)$',
    ).hasMatch(at)) {
      _invalid();
    }
    WorkoutDate.parse(at.substring(0, 10));
    final created = DateTime.parse(at);
    if (!created.isUtc) _invalid();
    final status = _enum(r['status'], WorkoutStatus.values);
    final entries = <WorkoutExerciseDraft>[];
    for (final ev in _list(d['exercises'], 50)) {
      final e = _map(ev);
      _keys(e, {
        'entry_id',
        'exercise_id',
        'display_name',
        'basis_id',
        'side',
        'mode',
        'sets',
        if (!allowLegacy || e.containsKey('catalog_version')) 'catalog_version',
      });
      final mode = _enum(e['mode'], WorkoutLoadMode.values);
      final sets = <WorkoutSetInput>[];
      for (final sv in _list(e['sets'], 100)) {
        final s = _map(sv), load = s['load'], reps = s['reps'];
        _keys(s, {'id', 'kind', 'performed', 'load', 'reps'});
        if (s['performed'] is! bool ||
            (load != null && load is! String) ||
            (reps != null && reps is! int)) {
          _invalid();
        }
        if (load != null && WorkoutLoad.parse(load as String).decimal != load) {
          _invalid();
        }
        sets.add(
          WorkoutSetInput(
            id: _text(s['id']),
            mode: mode,
            kind: _enum(s['kind'], WorkoutSetKind.values),
            performed: s['performed'] as bool,
            loadText: load as String? ?? '',
            repsText: reps?.toString() ?? '',
          ),
        );
      }
      entries.add(
        WorkoutExerciseDraft(
          entryId: _text(e['entry_id']),
          exerciseId: _text(e['exercise_id']),
          displayName: _text(e['display_name']),
          basisId: _text(e['basis_id']),
          side: _enum(e['side'], WorkoutSide.values),
          mode: mode,
          catalogVersion: allowLegacy && !e.containsKey('catalog_version')
              ? null
              : _text(e['catalog_version']),
          sets: sets,
        ),
      );
    }
    final draft = WorkoutSessionDraft(
      id: _text(d['id']),
      date: WorkoutDate.parse(_text(d['date'])),
      timezoneIana: _text(d['timezone']),
      createdAt: created,
      title: _text(d['title'], empty: true),
      exercises: entries,
    );
    if (!(draft.timezoneIana == 'UTC' || draft.timezoneIana.contains('/')) ||
        draft.timezoneIana.startsWith('posix/') ||
        draft.timezoneIana.startsWith('right/')) {
      _invalid();
    }
    if (draft
            .validate(
              completing: status == WorkoutStatus.completed,
              today: draft.date,
              retainedDate: draft.date,
              ownerId: owner,
            )
            .errors
            .isNotEmpty ||
        jsonEncode(draft.toJson()) !=
            jsonEncode({
              'id': d['id'],
              'date': d['date'],
              'timezone': d['timezone'],
              'title': d['title'],
              'exercises': [for (final e in entries) e.toJson()],
            })) {
      _invalid();
    }
    return WorkoutSavedSession(
      ownerId: owner,
      draft: draft,
      version: r['version'] as int,
      status: status,
    );
  }

  static Never _invalid() => throw const WorkoutReadFailure();
  static void _keys(Map<String, dynamic> value, Set<String> keys) {
    if (value.length != keys.length || !keys.every(value.containsKey)) {
      _invalid();
    }
  }

  static Map<String, dynamic> _map(Object? v) {
    if (v is! Map<String, dynamic>) _invalid();
    return v;
  }

  static List<dynamic> _list(Object? v, int max) {
    if (v is! List || v.length > max) _invalid();
    return v;
  }

  static String _text(Object? v, {bool empty = false}) {
    if (v is! String ||
        (!empty && v.isEmpty) ||
        v != v.trim() ||
        v.length > 160) {
      _invalid();
    }
    return v;
  }

  static T _enum<T extends Enum>(Object? v, List<T> values) =>
      values.firstWhere((e) => e.name == v, orElse: _invalid);
  // Writer is deliberately unavailable until its own reviewed RPC exists.
  // In particular do NOT clear an old pending command as "known not applied".
  @override
  Future<WorkoutRemotePreview> preview(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
  ) async => throw const WorkoutReadFailure();
  @override
  Future<WorkoutSaveResult> saveConfirmed(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
    WorkoutServerConfirmation confirmation,
  ) async => throw const WorkoutReadFailure();
  @override
  Future<WorkoutSaveResult> save(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
  ) async => throw const WorkoutReadFailure();
}
