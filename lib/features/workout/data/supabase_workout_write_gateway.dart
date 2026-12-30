import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_config.dart';
import '../application/workout_server_preview.dart';
import '../application/workout_session_controller.dart';
import '../domain/workout.dart';
import 'supabase_workout_read_gateway.dart';
import 'supabase_workout_session_source.dart';

final class WorkoutWriteFailure implements Exception {
  const WorkoutWriteFailure();
  @override
  String toString() =>
      'Chưa xác định được kết quả tập luyện. Giữ nguyên yêu cầu để đối chiếu.';
}

/// An absent receipt is NOT permission to resend, clear or migrate a legacy row.
final class WorkoutReceiptLookup {
  const WorkoutReceiptLookup(this.applied);
  final WorkoutSaveResult? applied;
}

/// Opt-in protected transport. Production enablement is a separate reviewed
/// deployment gate. No automatic mutation retry, token swap or legacy save.
final class SupabaseWorkoutWriteGateway
    implements WorkoutConfirmedSessionGateway, WorkoutReceiptGateway {
  SupabaseWorkoutWriteGateway({
    required SupabaseConfig config,
    required this.source,
    required this.reader,
    this.requestTimeout = const Duration(seconds: 15),
  }) : _url = _endpoint(config, false),
       _key = config.normalizedPublishableKey;
  @visibleForTesting
  SupabaseWorkoutWriteGateway.forTesting({
    required SupabaseConfig config,
    required this.source,
    required this.reader,
    this.requestTimeout = const Duration(seconds: 15),
  }) : _url = _endpoint(config, true),
       _key = config.normalizedPublishableKey;
  final SupabaseWorkoutSessionSource source;
  final SupabaseWorkoutReadGateway reader;
  final String _url, _key;
  final Duration requestTimeout;
  bool _disposed = false;
  void dispose() =>
      _disposed = true; // Caller owns source and shared read adapter.
  static String _endpoint(SupabaseConfig config, bool test) {
    final u = Uri.tryParse(config.normalizedUrl);
    if (!SupabaseConfig(
          url: 'https://validation.invalid',
          publishableKey: config.normalizedPublishableKey,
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
      throw const WorkoutWriteFailure();
    }
    return u.replace(path: '/rest/v1').toString();
  }

  static final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
  void _command(WorkoutSaveCommand c, {bool legacy = false}) {
    if (!_uuid.hasMatch(c.key) ||
        !_uuid.hasMatch(c.draft.id) ||
        (!legacy && c.contractVersion != workoutServerContractVersion) ||
        utf8.encode(c.canonicalJson).length > 1024 * 1024 ||
        c.draft.exercises.any(
          (e) =>
              !_uuid.hasMatch(e.entryId) ||
              e.sets.any((s) => !_uuid.hasMatch(s.id)),
        )) {
      throw const WorkoutWriteFailure();
    }
  }

  Future<Map<String, dynamic>> _request(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
    String rpc, {
    WorkoutServerConfirmation? confirmation,
    bool legacy = false,
  }) async {
    PostgrestClient? rest;
    WorkoutSessionLease? lease;
    try {
      _command(command, legacy: legacy);
      if (_disposed) throw const WorkoutWriteFailure();
      lease = source.capture(identity);
      final nonce = newWorkoutUuid();
      rest = PostgrestClient(
        _url,
        headers: {
          'apikey': _key,
          'Authorization': 'Bearer ${lease.accessToken}',
        },
        requestTimeout: requestTimeout,
        retryEnabled: false,
      );
      final raw = await rest.rpc(
        rpc,
        params: {
          'p_command_key': command.key,
          'p_canonical_envelope': command.canonicalJson,
          'p_request_nonce': nonce,
          if (confirmation != null) 'p_confirmation': confirmation.toJson(),
        },
      );
      if (_disposed ||
          !lease.isCurrent ||
          raw is! Map<String, dynamic> ||
          raw['protocol_version'] != 'noura-workout-write-v1' ||
          raw['owner_id'] != identity.ownerId ||
          raw['command_key'] != command.key ||
          raw['canonical_envelope'] != command.canonicalJson ||
          raw['request_nonce'] != nonce) {
        throw const WorkoutWriteFailure();
      }
      return raw;
    } catch (_) {
      throw const WorkoutWriteFailure();
    } finally {
      try {
        await rest?.dispose();
      } catch (_) {
        throw const WorkoutWriteFailure();
      }
      if (lease != null && (_disposed || !lease.isCurrent)) {
        throw const WorkoutWriteFailure();
      }
    }
  }

  static const _messages = {
    'load_high': 'Tải ngoài vượt 300 kg; hãy kiểm tra.',
    'reps_high': 'Số lần vượt 30; hãy kiểm tra.',
    'exercise_sets_high': 'Vượt 10 hiệp chính mỗi bài; hãy kiểm tra.',
    'session_sets_high': 'Vượt 40 hiệp chính mỗi buổi; hãy kiểm tra.',
    'volume_high': 'Tải ngoài vượt 50000 kg·rep mỗi buổi; hãy kiểm tra.',
  };
  @override
  Future<WorkoutRemotePreview> preview(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
  ) async {
    try {
      final r = await _request(identity, command, 'preview_workout_session');
      if (r.length != 8 ||
          r['outcome'] != 'preview' ||
          r['warnings'] is! List ||
          (r['warnings'] as List).length > 1052) {
        throw const WorkoutWriteFailure();
      }
      final warnings = <WorkoutIssue>[];
      for (final w in r['warnings'] as List) {
        if (w is! Map<String, dynamic> ||
            w.length != 3 ||
            _messages[w['code']] == null ||
            w['resource_id'] is! String) {
          throw const WorkoutWriteFailure();
        }
        warnings.add(
          WorkoutIssue(
            w['code'] as String,
            WorkoutIssueScope.values.byName(w['scope'] as String),
            w['resource_id'] as String,
            _messages[w['code']]!,
          ),
        );
      }
      final proof = WorkoutServerConfirmation.fromJson(r['confirmation']);
      final expected = workoutWarningSignature(
        command.draft
            .validate(
              completing: command.status == WorkoutStatus.completed,
              today: command.draft.date,
              retainedDate: command.draft.date,
              ownerId: identity.ownerId,
            )
            .warnings,
      );
      if (workoutWarningSignature(warnings) != expected ||
          !proof.isBound(
            owner: identity.ownerId,
            key: command.key,
            envelope: command.canonicalJson,
            warnings: expected,
          ) ||
          !proof.isFresh(DateTime.now().toUtc())) {
        throw const WorkoutWriteFailure();
      }
      return WorkoutRemotePreview(confirmation: proof, warnings: warnings);
    } catch (_) {
      throw const WorkoutWriteFailure();
    }
  }

  @override
  Future<WorkoutSaveResult> saveConfirmed(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
    WorkoutServerConfirmation confirmation,
  ) async {
    // Expired proof is allowed for reconciliation: the server checks immutable
    // receipt FIRST. Binding remains exact; only a new execution checks expiry.
    final signature = workoutWarningSignature(
      command.draft
          .validate(
            completing: command.status == WorkoutStatus.completed,
            today: command.draft.date,
            retainedDate: command.draft.date,
            ownerId: identity.ownerId,
          )
          .warnings,
    );
    if (!confirmation.isBound(
      owner: identity.ownerId,
      key: command.key,
      envelope: command.canonicalJson,
      warnings: signature,
    )) {
      throw const WorkoutWriteFailure();
    }
    final r = await _request(
      identity,
      command,
      'execute_workout_session',
      confirmation: confirmation,
    );
    if (r.length == 8 &&
        r['outcome'] == 'rejected' &&
        r['known_not_applied'] == true &&
        r['stale'] is bool &&
        !r.containsKey('saved') &&
        !r.containsKey('replayed')) {
      throw WorkoutSaveRejected(stale: r['stale'] as bool);
    }
    return _result(r, identity, command);
  }

  Future<WorkoutReceiptLookup> lookupReceipt(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
  ) async {
    final r = await _request(
      identity,
      command,
      'lookup_workout_receipt',
      legacy: true,
    );
    if (r.length == 6 &&
        r['outcome'] == 'absent' &&
        !r.containsKey('saved') &&
        !r.containsKey('replayed') &&
        !r.containsKey('known_not_applied')) {
      return const WorkoutReceiptLookup(null);
    }
    if (r['replayed'] != true) throw const WorkoutWriteFailure();
    return WorkoutReceiptLookup(_result(r, identity, command));
  }

  @override
  Future<WorkoutSaveResult?> lookupAppliedReceipt(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
  ) async => (await lookupReceipt(identity, command)).applied;

  WorkoutSaveResult _result(
    Map<String, dynamic> r,
    WorkoutIdentity identity,
    WorkoutSaveCommand c,
  ) {
    try {
      if (r.length != 10 ||
          r['outcome'] != 'applied' ||
          r['replayed'] is! bool ||
          r['receipt_contract_version'] != c.contractVersion ||
          r['receipt_format'] !=
              (c.contractVersion == workoutContractVersion
                  ? 'noura-workout-receipt-v1'
                  : 'noura-workout-receipt-v2') ||
          r.containsKey('known_not_applied')) {
        throw const WorkoutWriteFailure();
      }
      final saved = SupabaseWorkoutReadGateway.decodeSavedSession(
        r['saved'],
        identity.ownerId,
        allowLegacy: c.contractVersion == workoutContractVersion,
      );
      if (saved.version != c.expectedVersion + 1 ||
          saved.status != c.status ||
          jsonEncode(saved.draft.toJson()) != c.payloadJson) {
        throw const WorkoutWriteFailure();
      }
      return WorkoutSaveResult(
        commandKey: c.key,
        saved: saved,
        replayed: r['replayed'] as bool,
      );
    } catch (_) {
      throw const WorkoutWriteFailure();
    }
  }

  @override
  Future<WorkoutSavedSession> load(
    WorkoutIdentity identity,
    String sessionId,
  ) => reader.load(identity, sessionId);
  @override
  Future<WorkoutSaveResult> save(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
  ) async => throw const WorkoutWriteFailure();
}
