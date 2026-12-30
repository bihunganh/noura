import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/config/supabase_config.dart';
import '../core/config/progress_candidate_qa_targets.dart';
import '../features/progress/application/progress_controller.dart';
import '../features/progress/application/progress_runtime_policy.dart';
import '../features/progress/application/progress_photo_submission.dart';
import '../features/progress/data/progress_candidate_faults.dart';
import '../features/progress/data/progress_direct_photo_gateway.dart';
import '../features/progress/data/sqlite_progress_photo_journal.dart';
import '../features/progress/data/supabase_direct_photo_io.dart';
import '../features/progress/data/supabase_progress_gateway.dart';
import '../features/progress/domain/progress.dart';
import 'progress_candidate_qa_fixture.dart';

/// Fixed reservation/race invocations, not a production upload API. Constructors
/// perform no DB/network I/O. Unknown outcomes retain the compiled fixture IDs.
final class ProgressCandidateQaScenarios extends ChangeNotifier {
  ProgressCandidateQaScenarios._({
    required this.backend,
    required this.scope,
    required this.io,
    required this.journal,
    required this.calendarFor,
    required this.currentScope,
    required this.faults,
    required bool synthetic,
  }) : policy = null {
    gateway = synthetic
        ? ProgressDirectPhotoGateway.forTesting(
            backend: backend,
            io: io,
            currentScope: currentScope,
          )
        : ProgressDirectPhotoGateway(
            policy: policy!,
            backend: backend,
            io: io,
            currentScope: currentScope,
          );
    flow = synthetic
        ? ProgressPhotoSubmission.forTesting(
            gateway: gateway,
            journal: journal,
            currentScope: currentScope,
            newPhotoId: () => progressQaNegativePhoto,
          )
        : ProgressPhotoSubmission(
            policy: policy!,
            gateway: gateway,
            journal: journal,
            currentScope: currentScope,
            newPhotoId: () => progressQaNegativePhoto,
          );
  }

  // The live constructor sets the policy before delegating to the lazy services.
  factory ProgressCandidateQaScenarios.fromCandidate({
    required SupabaseConfig config,
    required SupabaseClient client,
    required SupabaseProgressSessionSource source,
    required ProgressRuntimePolicy policy,
    required Future<ProgressCalendar?> Function(ProgressSessionScope)
    calendarFor,
  }) {
    final scope = source.scope;
    const owner = String.fromEnvironment('NOURA_PROGRESS_CANDIDATE_OWNER_A');
    if (!progressCandidateExtendedQaEnabled ||
        !kDebugMode ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        !policy.allowsQaProbe ||
        !policy.allowsWritesTo(config.normalizedUrl) ||
        scope == null ||
        scope.ownerId != owner ||
        !policy.allowsMutationOwner(scope.ownerId) ||
        config.normalizedUrl != progressMediaOrigin ||
        client.rest.url != '$progressMediaOrigin/rest/v1' ||
        policy.requestBudget?.qaFaults == null) {
      throw StateError('Extended SDK scenario closed');
    }
    return ProgressCandidateQaScenarios._live(
      backend: config.normalizedUrl,
      scope: scope,
      policy: policy,
      io: SupabaseDirectPhotoIo(
        policy: policy,
        config: config,
        client: client,
        source: source,
      ),
      journal: SqliteProgressPhotoJournal(),
      calendarFor: calendarFor,
      currentScope: () => source.scope,
      faults: policy.requestBudget!.qaFaults!,
    );
  }

  ProgressCandidateQaScenarios._live({
    required this.backend,
    required this.scope,
    required this.policy,
    required this.io,
    required this.journal,
    required this.calendarFor,
    required this.currentScope,
    required this.faults,
  }) {
    gateway = ProgressDirectPhotoGateway(
      policy: policy!,
      backend: backend,
      io: io,
      currentScope: currentScope,
    );
    flow = ProgressPhotoSubmission(
      policy: policy!,
      gateway: gateway,
      journal: journal,
      currentScope: currentScope,
      newPhotoId: () => progressQaNegativePhoto,
    );
  }

  @visibleForTesting
  factory ProgressCandidateQaScenarios.forSyntheticTests({
    required String backend,
    required ProgressSessionScope scope,
    required ProgressDirectPhotoIo io,
    required ProgressPhotoJournal journal,
    required Future<ProgressCalendar?> Function(ProgressSessionScope)
    calendarFor,
    required ProgressSessionScope? Function() currentScope,
    required ProgressCandidateFaults faults,
  }) {
    final u = Uri.parse(backend);
    if (u.scheme != 'http' ||
        !{'127.0.0.1', '::1'}.contains(u.host) ||
        u.userInfo.isNotEmpty ||
        u.path.isNotEmpty ||
        u.hasQuery ||
        u.hasFragment) {
      throw StateError('Synthetic scenario requires loopback');
    }
    return ProgressCandidateQaScenarios._(
      backend: backend,
      scope: scope,
      io: io,
      journal: journal,
      calendarFor: calendarFor,
      currentScope: currentScope,
      faults: faults,
      synthetic: true,
    );
  }

  final String backend;
  final ProgressSessionScope scope;
  final ProgressRuntimePolicy? policy;
  final ProgressDirectPhotoIo io;
  final ProgressPhotoJournal journal;
  final Future<ProgressCalendar?> Function(ProgressSessionScope) calendarFor;
  final ProgressSessionScope? Function() currentScope;
  final ProgressCandidateFaults faults;
  late final ProgressDirectPhotoGateway gateway;
  late final ProgressPhotoSubmission flow;
  final _used = <String>{};
  final List<String> _reports = [];
  List<String> get reports => List.unmodifiable(_reports);
  bool busy = false, _disposed = false;
  Future<void>? _writer;
  bool get current =>
      !_disposed && scope.isCurrent() && identical(currentScope(), scope);
  void _check() {
    if (!current) throw StateError('Scenario scope unavailable');
  }

  void _report(String text) {
    if (!_disposed) {
      _reports.add(text);
      notifyListeners();
    }
  }

  Future<void> _run(
    String key,
    bool confirmed,
    Future<void> Function() work, {
    bool repeatable = false,
  }) async {
    _check();
    if (!confirmed || busy || (!repeatable && _used.contains(key))) {
      throw StateError('Scenario confirmation unavailable');
    }
    busy = true;
    if (!repeatable) _used.add(key);
    notifyListeners();
    try {
      await work();
      _check();
    } catch (_) {
      _report('$key: unknown_or_blocked; inspect fixed IDs, no resend');
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<ProgressCalendar> _calendar() async {
    _check();
    final c = await calendarFor(scope);
    _check();
    final now = DateTime.now().toUtc();
    if (c == null ||
        !identical(c.scope, scope) ||
        c.timezone != 'UTC' ||
        c.preferenceVersion != 1 ||
        now.isBefore(c.observedAtUtc) ||
        !now.isBefore(c.expiresAtUtc) ||
        c.today.compareTo(ProgressDate.parse(progressQaNegativeDay)) < 0) {
      throw StateError('Fixture calendar changed');
    }
    return c;
  }

  Future<Map<String, dynamic>?> _rpc(
    String name,
    Map<String, dynamic> fields,
  ) async {
    _check();
    final r = await io.rpc(scope, name, fields);
    _check();
    return r;
  }

  Future<Map<String, dynamic>?> _inspect(String id) async {
    final r = await _rpc('sdk_photo_inspect', {'p_photo': id});
    if (r != null &&
        (r['photo_id'] != id ||
            r['owner_id'] != scope.ownerId ||
            r['proof_scope'] !=
                'STORAGE_CATALOG_AND_ACCESS_REVOCATION_NOT_PROVIDER_BYTE_ERASURE')) {
      throw StateError('Fixture witness mismatch');
    }
    return r;
  }

  String _view(String id, Map<String, dynamic>? r) => r == null
      ? '$id: no_owned_fixture_row; not object absence proof'
      : '$id: state=${r['state']}; version=${r['version']}; dispatched=${r['dispatched']}; settled=${r['writer_settled']}; object=${r['object_present']}; absence=${r['absence_verified']}';
  Future<void> _absent(Iterable<String> ids) async {
    for (final id in ids) {
      if (await _inspect(id) != null) {
        throw StateError('Existing fixture; inspect rather than reseed');
      }
    }
  }

  Future<void> _reserve(String id, String day) async {
    final bytes = progressQaFixtureJpeg();
    try {
      final r = await _rpc('sdk_photo_reserve', {
        'p_photo': id,
        'p_day': day,
        'p_timezone': 'UTC',
        'p_preference': 1,
        'p_confirmed': true,
        ...progressClientJpegDescriptor(bytes),
      });
      if (r?['photo_id'] != id ||
          r?['owner_id'] != scope.ownerId ||
          r?['state'] != 'reserved' ||
          r?['version'] != 1) {
        throw StateError('Fresh reserve unavailable');
      }
      _report('$id: reserved v1; no begin/upload');
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  Future<void> seedNegative(
    bool confirmed,
  ) => _run('seed04', confirmed, () async {
    final calendar = await _calendar();
    await _absent([progressQaNegativePhoto]);
    final bytes = progressQaFixtureJpeg();
    try {
      final result = await flow.submitConfirmed(
        scope,
        userConfirmed: true,
        date: ProgressDate.parse(progressQaNegativeDay),
        timezone: calendar.timezone,
        preferenceVersion: calendar.preferenceVersion,
        original: bytes,
      );
      _report(
        'seed04: ${result.outcome.name}; version=${result.version}; exact readback through normal durable flow',
      );
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  });
  Future<void> reconcileSeed(bool confirmed) => _run(
    'reconcile04',
    confirmed,
    () async {
      final intent = await journal.load(backend, scope.ownerId);
      _check();
      if (intent == null) {
        _report('reconcile04: no local intent; no object-absence inference');
        return;
      }
      if (intent.photoId != progressQaNegativePhoto ||
          intent.date.value != progressQaNegativeDay ||
          intent.backend != backend ||
          intent.ownerId != scope.ownerId) {
        throw StateError('Unrelated pending preserved');
      }
      final result = await flow.reconcile(scope, userConfirmed: true);
      _report('reconcile04: ${result?.outcome.name}; original stable ID only');
    },
    repeatable: true,
  );
  Future<void> inspectFixtures(bool confirmed) =>
      _run('inspect', confirmed, () async {
        for (final id in [
          progressQaNegativePhoto,
          ...progressQaQuotaPhotos,
          progressQaRacePhoto,
        ]) {
          _report(_view(id, await _inspect(id)));
        }
      }, repeatable: true);

  Future<void> seedQuota(
    bool confirmed,
  ) => _run('seedQuota01', confirmed, () async {
    await _calendar();
    await _absent(progressQaQuotaPhotos);
    for (final id in progressQaQuotaPhotos.take(2)) {
      await _reserve(id, progressQaQuotaDay);
    }
    _report(
      'seedQuota01: require independent postflight2reserved/no objects before contenders',
    );
  });
  Future<void> raceQuota(
    bool confirmed,
  ) => _run('parallelQuota01', confirmed, () async {
    await _calendar();
    for (final id in progressQaQuotaPhotos.take(2)) {
      final r = await _inspect(id);
      if (r?['state'] != 'reserved' ||
          r?['version'] != 1 ||
          r?['dispatched'] != false) {
        throw StateError('Quota seeds changed');
      }
    }
    await _absent(progressQaQuotaPhotos.skip(2));
    await Future.wait(
      progressQaQuotaPhotos.skip(2).map((id) async {
        try {
          await _reserve(id, progressQaQuotaDay);
        } catch (_) {
          _report('$id: reserve unknown/rejected; not quota proof alone');
        }
      }),
    );
    _report(
      'parallelQuota01: postflight required; exactly3active and one contender, never infer from exception',
    );
  });
  Future<void> cleanupQuota(
    bool confirmed,
  ) => _run('cleanupQuota01', confirmed, () async {
    for (var i = 0; i < progressQaQuotaPhotos.length; i++) {
      final id = progressQaQuotaPhotos[i],
          command = progressQaQuotaDeleteCommands[i];
      var r = await _inspect(id);
      if (r == null) {
        _report(_view(id, r));
        continue;
      }
      if (r['state'] == 'deleted' &&
          r['delete_command'] == command &&
          r['delete_base'] == 1 &&
          r['absence_verified'] == true &&
          r['object_present'] == false &&
          r['dispatched'] == false) {
        _report(_view(id, r));
        continue;
      }
      if (r['dispatched'] != false || r['object_present'] != false) {
        throw StateError('Dispatched/unknown fixture retained');
      }
      if (r['state'] == 'reserved' &&
          r['version'] == 1 &&
          r['delete_command'] == null) {
        r = await _rpc('sdk_photo_delete', {
          'p_photo': id,
          'p_expected': 1,
          'p_command': command,
          'p_confirmed': true,
        });
      } else if (r['state'] == 'delete_pending' &&
          r['delete_command'] == command &&
          r['delete_base'] == 1) {
        r = await _inspect(id);
      } else {
        throw StateError('Fixture state changed');
      }
      if (r?['photo_id'] != id ||
          r?['owner_id'] != scope.ownerId ||
          r?['proof_scope'] !=
              'STORAGE_CATALOG_AND_ACCESS_REVOCATION_NOT_PROVIDER_BYTE_ERASURE' ||
          r?['state'] != 'deleted' ||
          r?['version'] != 3 ||
          r?['absence_verified'] != true ||
          r?['object_present'] != false ||
          r?['dispatched'] != false ||
          r?['delete_command'] != command) {
        throw StateError('Cleanup unknown; preserve exact command');
      }
      _report(_view(id, r));
    }
  }, repeatable: true);

  Future<void> startRace(bool confirmed) =>
      _run('startRace03', confirmed, _startRace);
  Future<void> _startRace() async {
    await _calendar();
    await _absent([progressQaRacePhoto]);
    await _reserve(progressQaRacePhoto, progressQaRaceDay);
    final r = await _rpc('sdk_photo_begin', {'p_photo': progressQaRacePhoto});
    if (r?['photo_id'] != progressQaRacePhoto ||
        r?['dispatch_allowed'] != true) {
      throw StateError('Race begin unavailable');
    }
    faults.arm(
      ProgressQaFault.uploadBodyHold,
      actor: scope.ownerId,
      isCurrent: () => current,
      targetPhoto: progressQaRacePhoto,
    );
    final bytes = progressQaFixtureJpeg();
    _writer = io
        .upload(scope, '${scope.ownerId}/$progressQaRacePhoto.jpg', bytes)
        .then<void>(
          (_) {
            _report('race03: original upload completed; inspect exact catalog');
          },
          onError: (Object _, StackTrace _) {
            _report('race03: original writer unknown/rejected; never retry');
          },
        )
        .whenComplete(() => bytes.fillRange(0, bytes.length, 0));
    await faults.waitForHold().timeout(const Duration(seconds: 8));
    _report(
      'race03: prefix queued/send entered; delete promptly while held. Wire ordering still requires postflight.',
    );
  }

  Future<void> deleteRace(bool confirmed) =>
      _run('deleteRace03', confirmed, _deleteRace);
  Future<void> _deleteRace() async {
    if (faults.holding != ProgressQaFault.uploadBodyHold.name ||
        _writer == null) {
      throw StateError('No original held writer');
    }
    final r = await _rpc('sdk_photo_delete', {
      'p_photo': progressQaRacePhoto,
      'p_expected': 2,
      'p_command': progressQaRaceDeleteCommand,
      'p_confirmed': true,
    });
    if (r?['photo_id'] != progressQaRacePhoto ||
        r?['owner_id'] != scope.ownerId ||
        r?['delete_command'] != progressQaRaceDeleteCommand ||
        r?['delete_base'] != 2) {
      throw StateError('Race delete unknown');
    }
    _report(_view(progressQaRacePhoto, r));
  }

  /// One explicit confirmation; the delete is dispatched as soon as the real
  /// SDK stream is held, without depending on UI automation within12seconds.
  Future<void> boundedRace(
    bool confirmed,
  ) => _run('boundedRace23', confirmed, () async {
    await _startRace();
    _report('race23: original prefix held; dispatching exact delete command');
    await _deleteRace();
    // Unknown delete never reaches this release. Its original writer remains
    // bounded by the existing hold timeout; no second upload or forced settle.
    faults.releaseHold();
    await _writer;
    _report(_view(progressQaRacePhoto, await _inspect(progressQaRacePhoto)));
    _report(
      'race23: preserve pending/slot unless exact absence and settled proof',
    );
  });
  Future<void> releaseRace(
    bool confirmed,
  ) => _run('releaseRace03', confirmed, () async {
    faults.releaseHold();
    await _writer;
    _report(_view(progressQaRacePhoto, await _inspect(progressQaRacePhoto)));
    _report(
      'race03: unsettled writer must retain pending/slot even when object0; no force completion',
    );
  });
  Future<void> close() async {
    if (_disposed) return;
    _disposed = true;
    if (_writer != null &&
        faults.holding == ProgressQaFault.uploadBodyHold.name) {
      faults.disarm();
    }
    io.dispose();
    flow.dispose();
    if (journal is SqliteProgressPhotoJournal) {
      await (journal as SqliteProgressPhotoJournal).close();
    }
    super.dispose();
  }
}
