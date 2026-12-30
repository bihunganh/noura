import 'dart:async';
import 'dart:io';

import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/supabase_config.dart';
import '../features/progress/application/progress_controller.dart';
import '../features/progress/application/progress_pending.dart';
import '../features/progress/application/progress_protocol.dart';
import '../features/progress/data/sqlite_progress_pending_store.dart';
import '../features/progress/data/supabase_progress_gateway.dart';

const npRun = '3092047e-527b-4338-b2dc-ac8a92c6a55e';
const npBackend = 'https://synthetic-progress.invalid';
const npActions = [
  'NP01.stage',
  'NP01.inspect',
  'NP02.begin',
  'NP02.resume',
  'NP03.begin',
  'NP03.resume',
  'NP04.notFound.begin',
  'NP04.notFound.resume',
  'NP04.unknown.begin',
  'NP04.unknown.resume',
  'NP04.rejected.begin',
  'NP04.rejected.resume',
  'NP04.error.begin',
  'NP04.error.resume',
  'NP05.probe',
  'NP06.probe',
  'NP07.stage',
  'NP07.inspect',
  'NP08.probe',
];

String _id(int n) => '00000000-0000-0000-0000-${n.toString().padLeft(12, '0')}';
int npSlot(String action) {
  if (action.startsWith('NP04.')) {
    return 10 +
        [
          'notFound',
          'unknown',
          'rejected',
          'error',
        ].indexOf(action.split('.')[1]);
  }
  return int.parse(action.substring(2, 4));
}

ProgressPendingCommand npPending(
  int slot, {
  String backend = npBackend,
  int variant = 0,
}) {
  final command = ProgressCommand(
    key: _id(100 + slot + variant),
    operation: 'metric_create',
    expectedVersion: 0,
    timezone: 'UTC',
    preferenceVersion: 1,
    data: {'id': _id(200 + slot), 'date': '2026-12-06', 'weight_kg': '70.00'},
  );
  return ProgressPendingCommand(
    backend: backend,
    ownerId: _id(slot),
    command: command,
    expectedTarget: {
      'id': _id(200 + slot),
      'owner_id': _id(slot),
      'date': '2026-12-06',
      'timezone_snapshot': 'UTC',
      'version': 1,
      'deleted': false,
      'weight_kg': '70.00',
      'waist_cm': null,
    },
  );
}

ProgressServerPreview _preview(ProgressPendingCommand p) {
  final now = DateTime.now().toUtc();
  return ProgressServerPreview(
    command: p.command,
    ownerId: p.ownerId,
    target: p.expectedTarget,
    warnings: [],
    previewId: _id(900),
    secret: _id(901),
    issuedAt: now,
    expiresAt: now.add(const Duration(minutes: 1)),
  );
}

/// Only synthetic data. A native action is explicit; process startup never opens DB.
/// Main app routes/providers and all production source remain untouched.
final class ProgressNativeDiag {
  ProgressNativeDiag({required this.emit, SqliteProgressPendingStore? store})
    : store = store ?? SqliteProgressPendingStore(),
      _defaultPath = store == null;
  final bool _defaultPath;
  final Future<void> Function(Map<String, dynamic>) emit;
  final SqliteProgressPendingStore store;
  bool busy = false;
  int executes = 0, lookups = 0;
  Future<void> command(String action) async {
    if (!npActions.contains(action) || busy) {
      throw const ProgressPendingFailure();
    }
    busy = true;
    try {
      if (action == 'NP08.probe') {
        await _gate();
        return;
      }
      if (action == 'NP05.probe') {
        await _partitions();
        return;
      }
      if (action == 'NP06.probe') {
        await _badFiles();
        return;
      }
      final p = npPending(npSlot(action));
      final scope = ProgressSessionScope(
        ownerId: p.ownerId,
        isCurrent: () => true,
      );
      if (action.endsWith('.stage')) {
        if (await store.load(p.backend, p.ownerId) != null) {
          throw const ProgressPendingFailure();
        }
        await store.stage(p, isCurrent: () => true);
        if (action == 'NP01.stage' && _defaultPath) {
          final db = await openDatabase(
            '${await getDatabasesPath()}/noura_pending_progress_v1.db',
          );
          await SqliteProgressPendingStore.configure(db);
          final sync = await db.rawQuery('PRAGMA synchronous');
          if (await db.getVersion() != 1 || sync.single.values.single != 2) {
            throw const ProgressPendingFailure();
          }
          await emit({
            'action': action,
            'checkpoint': 'DEFAULT_ANDROID_SQLITE_VERIFIED',
            'schema_version': 1,
            'synchronous_full': true,
            'engine': (await db.rawQuery(
              'SELECT sqlite_version() AS v',
            )).single['v'],
          });
        }
        await _record(action, 'COMMITTED', p);
        return;
      }
      if (action.endsWith('.inspect')) {
        await _record(action, 'SURVIVED', p);
        return;
      }
      final current = await store.load(p.backend, p.ownerId);
      if (action.endsWith('.begin')) {
        if (current != null) throw const ProgressPendingFailure();
        final gateway = _NpGateway(
          p,
          onExecute: () async {
            if (action == 'NP03.begin') executes++;
            await _record(
              action,
              action == 'NP02.begin'
                  ? 'BEFORE_SYNTHETIC_EXECUTE'
                  : action == 'NP03.begin'
                  ? 'SYNTHETIC_APPLIED_RESPONSE_WITHHELD'
                  : 'AMBIGUOUS_SYNTHETIC_RESPONSE_WITHHELD',
              p,
            );
            // Intentionally no graceful completion. External driver must kill process.
            return Completer<ProgressMutationResult>().future;
          },
        );
        await ProgressPendingCoordinator(
          gateway: gateway,
          store: store,
        ).submitConfirmed(
          scope,
          _preview(p),
          userConfirmed: true,
          acknowledgedWarnings: [],
        );
      } else {
        if (current == null) throw const ProgressPendingFailure();
        await _record(action, 'RECOVERED_EXACT', p);
        final mode = action.startsWith('NP04.')
            ? action.split('.')[1]
            : action == 'NP03.resume'
            ? 'applied'
            : 'notFound';
        final gateway = _NpGateway(
          p,
          onLookup: () async {
            lookups++;
            if (mode == 'error') throw const ProgressPendingFailure();
            return ProgressMutationResult(
              switch (mode) {
                'applied' => ProgressOutcome.applied,
                'unknown' => ProgressOutcome.unknown,
                'rejected' => ProgressOutcome.rejected,
                _ => ProgressOutcome.notFound,
              },
              saved: mode == 'applied' ? p.expectedTarget : null,
              replayed: mode == 'applied',
            );
          },
        );
        var threw = false;
        try {
          await ProgressPendingCoordinator(
            gateway: gateway,
            store: store,
          ).reconcile(scope);
        } catch (_) {
          threw = true;
        }
        if (threw != (mode == 'error')) throw const ProgressPendingFailure();
        final remaining = await store.load(p.backend, p.ownerId);
        if (mode == 'applied') {
          if (remaining != null) throw const ProgressPendingFailure();
          await emit({
            'action': action,
            'checkpoint': 'RETIRED_APPLIED_SYNTHETIC',
            'executes': executes,
            'lookups': lookups,
          });
        } else {
          if (remaining == null) throw const ProgressPendingFailure();
          var blocked = false;
          try {
            await store.stage(
              npPending(npSlot(action), variant: 500),
              isCurrent: () => true,
            );
          } catch (_) {
            blocked = true;
          }
          if (!blocked) throw const ProgressPendingFailure();
          await _record(action, 'RETAINED_NO_RESEND', p);
        }
      }
    } finally {
      busy = false;
    }
  }

  Future<void> _record(
    String action,
    String checkpoint,
    ProgressPendingCommand p,
  ) async {
    final saved = await store.load(p.backend, p.ownerId);
    final original = progressCanonicalJson({
      'backend': p.backend,
      'owner': p.ownerId,
      'key': p.command.key,
      'envelope': p.command.canonicalEnvelope,
      'target': p.expectedTarget,
    });
    if (saved == null ||
        progressCanonicalJson({
              'backend': saved.backend,
              'owner': saved.ownerId,
              'key': saved.command.key,
              'envelope': saved.command.canonicalEnvelope,
              'target': saved.expectedTarget,
            }) !=
            original) {
      throw const ProgressPendingFailure();
    }
    await emit({
      'action': action,
      'checkpoint': checkpoint,
      'canonical_synthetic_row': original,
      'executes': executes,
      'lookups': lookups,
    });
  }

  Future<void> _partitions() async {
    final a = npPending(15),
        b = npPending(16),
        other = npPending(15, backend: 'https://other-synthetic.invalid');
    for (final p in [a, b, other]) {
      await store.stage(p, isCurrent: () => true);
    }
    await store.stage(a, isCurrent: () => true);
    var conflict = false;
    try {
      await store.stage(npPending(15, variant: 500), isCurrent: () => true);
    } catch (_) {
      conflict = true;
    }
    if (!conflict) throw const ProgressPendingFailure();
    var count = 0, rolled = false;
    final rollback = npPending(17);
    try {
      await store.stage(rollback, isCurrent: () => ++count < 3);
    } catch (_) {
      rolled = true;
    }
    if (!rolled ||
        await store.load(rollback.backend, rollback.ownerId) != null) {
      throw const ProgressPendingFailure();
    }
    count = 0;
    rolled = false;
    try {
      await store.retireApplied(
        a,
        a.expectedTarget,
        isCurrent: () => ++count < 3,
      );
    } catch (_) {
      rolled = true;
    }
    if (!rolled) throw const ProgressPendingFailure();
    for (final p in [a, b, other]) {
      await _record('NP05.probe', 'PARTITION_AND_ROLLBACK_VERIFIED', p);
    }
  }

  Future<void> _badFiles() async {
    // Only isolated app-private diagnostic files; no generic path input or cleanup.
    final base = await getDatabasesPath();
    final futurePath = '$base/np_future_schema.db',
        corruptPath = '$base/np_corrupt.db';
    if (await File(futurePath).exists() || await File(corruptPath).exists()) {
      throw const ProgressPendingFailure();
    }
    final future = await openDatabase(
      futurePath,
      version: 2,
      onCreate: (db, _) async {},
    );
    await future.close();
    await File(corruptPath).writeAsBytes([1, 2, 3, 4, 5], flush: true);
    for (final path in [futurePath, corruptPath]) {
      final bad = SqliteProgressPendingStore(
        open: () => openDatabase(
          path,
          onConfigure: SqliteProgressPendingStore.configure,
        ),
      );
      var blocked = false;
      try {
        await bad.load(npBackend, _id(6));
      } catch (_) {
        blocked = true;
      }
      try {
        await bad.close();
      } catch (_) {
        /* Preserve corrupt file. */
      }
      if (!blocked) throw const ProgressPendingFailure();
    }
    final bad = SqliteProgressPendingStore(
      open: () async => throw const ProgressPendingFailure(),
    );
    var blocked = false;
    try {
      await bad.load(npBackend, _id(6));
    } catch (_) {
      blocked = true;
    }
    if (!blocked) throw const ProgressPendingFailure();
    await emit({
      'action': 'NP06.probe',
      'checkpoint': 'INJECTED_ANDROID_PATH_FAILURES_BLOCKED',
      'real_disk_full': 'NOT_RUN',
    });
  }

  Future<void> _gate() async {
    if (progressWritesEnabled) throw const ProgressPendingFailure();
    // Inactive in-memory SDK object only; no sign-in, persistence or Auth request.
    const config = SupabaseConfig(
      url: 'https://synthetic-progress.invalid',
      publishableKey: 'sb_publishable_synthetic_np',
    );
    final client = SupabaseClient(
      config.url,
      config.publishableKey,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    final source = SupabaseProgressSessionSource(client), p = npPending(8);
    final gateway = SupabaseProgressGateway(config: config, source: source);
    final scope = ProgressSessionScope(
      ownerId: p.ownerId,
      isCurrent: () => true,
    );
    try {
      for (final execute in [false, true]) {
        var blocked = false;
        try {
          if (execute) {
            await gateway.execute(scope, p.command, _preview(p));
          } else {
            await gateway.preview(scope, p.command);
          }
        } catch (_) {
          blocked = true;
        }
        if (!blocked) throw const ProgressPendingFailure();
      }
      await emit({
        'action': 'NP08.probe',
        'checkpoint': 'ORDINARY_GATE_BLOCKED',
        'auth_requests': 0,
      });
    } finally {
      gateway.dispose();
      source.dispose();
      await client.dispose();
    }
  }
}

final class _NpGateway implements ProgressMutationGateway {
  _NpGateway(this.pending, {this.onExecute, this.onLookup});
  final ProgressPendingCommand pending;
  final Future<ProgressMutationResult> Function()? onExecute, onLookup;
  @override
  String get backend => pending.backend;
  @override
  void validatePreview(
    ProgressSessionScope s,
    ProgressCommand c,
    ProgressServerPreview p,
  ) {
    if (!s.isCurrent() ||
        s.ownerId != pending.ownerId ||
        c.canonicalEnvelope != pending.command.canonicalEnvelope ||
        c.key != pending.command.key) {
      throw const ProgressPendingFailure();
    }
  }

  @override
  Future<ProgressReply> preview(
    ProgressSessionScope s,
    ProgressCommand c,
  ) async => throw const ProgressPendingFailure();
  @override
  Future<ProgressMutationResult> execute(
    ProgressSessionScope s,
    ProgressCommand c,
    ProgressServerPreview p,
  ) async {
    if (onExecute == null) throw const ProgressPendingFailure();
    return onExecute!();
  }

  @override
  Future<ProgressMutationResult> lookup(
    ProgressSessionScope s,
    ProgressCommand c,
  ) async {
    if (onLookup == null) throw const ProgressPendingFailure();
    return onLookup!();
  }
}
