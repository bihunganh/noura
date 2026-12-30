import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/application/workout_catalog_option.dart';
import 'package:noura/features/workout/application/workout_server_preview.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/application/workout_session_draft.dart';
import 'package:noura/features/workout/application/workout_set_input.dart';
import 'package:noura/features/workout/data/sqlite_workout_command_store.dart';
import 'package:noura/features/workout/data/workout_pending_codec.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

WorkoutSessionDraft versionedDraft({
  String kg = '300.01',
  String revision = 'catalog-1',
}) => WorkoutSessionDraft(
  id: 'session',
  date: WorkoutDate.parse('2026-12-02'),
  timezoneIana: 'Asia/Ho_Chi_Minh',
  createdAt: DateTime.utc(2026, 12, 2),
  exercises: [
    WorkoutExerciseDraft(
      entryId: 'entry',
      exerciseId: 'bench',
      displayName: 'Đẩy ngực',
      basisId: 'barbell',
      side: WorkoutSide.bilateral,
      mode: WorkoutLoadMode.externalTotal,
      catalogVersion: revision,
      sets:
          [
                const WorkoutSetInput(
                  id: 's',
                  mode: WorkoutLoadMode.externalTotal,
                  kind: WorkoutSetKind.working,
                  performed: true,
                  loadText: '300.01',
                  repsText: '8',
                ),
                // Pass raw load through a separate constructor to keep all tests immutable.
              ]
              .map(
                (s) => WorkoutSetInput(
                  id: s.id,
                  mode: s.mode,
                  kind: s.kind,
                  performed: s.performed,
                  loadText: kg,
                  repsText: s.repsText,
                ),
              )
              .toList(),
    ),
  ],
);

class CodecStore implements WorkoutCommandStore {
  final rows = <String, String>{};
  @override
  bool get isDurable => true;
  @override
  Future<WorkoutPendingCommand?> load(String owner) async {
    final text = rows[owner];
    if (text == null) return null;
    return WorkoutPendingCodec.decode(
      text,
      ownerId: owner,
      requestKey:
          (jsonDecode(text) as Map<String, dynamic>)['request_key'] as String,
    );
  }

  @override
  Future<void> save(WorkoutPendingCommand pending) async {
    final old = await load(pending.ownerId);
    if (old != null &&
        (old.command.key != pending.command.key ||
            old.command.canonicalJson != pending.command.canonicalJson ||
            jsonEncode(old.confirmation?.toJson()) !=
                jsonEncode(pending.confirmation?.toJson()))) {
      throw StateError('pending conflict');
    }
    rows[pending.ownerId] = WorkoutPendingCodec.encode(pending);
  }

  @override
  Future<void> clear(String owner, String key) async {
    final old = await load(owner);
    if (old != null && old.command.key != key) throw StateError('wrong key');
    rows.remove(owner);
  }
}

class LegacyOnlyGateway implements WorkoutSessionGateway {
  @override
  Future<WorkoutSavedSession> load(WorkoutIdentity identity, String id) =>
      throw UnimplementedError();
  @override
  Future<WorkoutSaveResult> save(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
  ) => throw UnimplementedError();
}

class ConfirmedGateway implements WorkoutConfirmedSessionGateway {
  ConfirmedGateway(this.now);
  final DateTime Function() now;
  int previews = 0, legacyWrites = 0, writes = 0;
  bool loseResponse = false, rejectCatalog = false;
  final issued = <String, WorkoutServerConfirmation>{};
  final receipts = <String, WorkoutSaveResult>{};
  final envelopes = <String, String>{};
  Future<WorkoutRemotePreview> Function(WorkoutIdentity, WorkoutSaveCommand)?
  previewHook;
  WorkoutRemotePreview issue(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
  ) {
    final warnings = command.draft
        .validate(
          completing: command.status == WorkoutStatus.completed,
          today: command.draft.date,
          retainedDate: command.draft.date,
          ownerId: identity.ownerId,
        )
        .warnings;
    final confirmation = WorkoutServerConfirmation(
      token: 'opaque-synthetic-${issued.length}',
      ownerId: identity.ownerId,
      commandKey: command.key,
      canonicalEnvelope: command.canonicalJson,
      warningSignature: workoutWarningSignature(warnings),
      issuedAt: now(),
      expiresAt: now().add(const Duration(minutes: 5)),
    );
    issued[confirmation.token] = confirmation;
    return WorkoutRemotePreview(confirmation: confirmation, warnings: warnings);
  }

  @override
  Future<WorkoutRemotePreview> preview(
    WorkoutIdentity i,
    WorkoutSaveCommand c,
  ) async {
    previews++;
    if (rejectCatalog) throw const WorkoutSaveRejected(stale: true);
    return previewHook == null ? issue(i, c) : previewHook!(i, c);
  }

  @override
  Future<WorkoutSaveResult> save(
    WorkoutIdentity i,
    WorkoutSaveCommand c,
  ) async {
    legacyWrites++;
    throw StateError('legacy save must never run');
  }

  @override
  Future<WorkoutSavedSession> load(WorkoutIdentity i, String id) async =>
      WorkoutSavedSession(
        ownerId: i.ownerId,
        draft: versionedDraft(),
        version: 1,
        status: WorkoutStatus.completed,
      );
  @override
  Future<WorkoutSaveResult> saveConfirmed(
    WorkoutIdentity i,
    WorkoutSaveCommand c,
    WorkoutServerConfirmation confirmation,
  ) async {
    writes++;
    if (issued[confirmation.token]?.canonicalEnvelope != c.canonicalJson ||
        confirmation.ownerId != i.ownerId ||
        confirmation.commandKey != c.key) {
      throw const WorkoutSaveRejected();
    }
    final key = '${i.ownerId}/${c.key}';
    final old = receipts[key];
    if (old != null) {
      if (envelopes[key] != c.canonicalJson) throw const WorkoutSaveRejected();
      return WorkoutSaveResult(
        commandKey: c.key,
        saved: old.saved,
        replayed: true,
      );
    }
    if (!confirmation.isFresh(now())) throw const WorkoutSaveRejected();
    final result = WorkoutSaveResult(
      commandKey: c.key,
      replayed: false,
      saved: WorkoutSavedSession(
        ownerId: i.ownerId,
        draft: c.draft,
        version: c.expectedVersion + 1,
        status: c.status,
      ),
    );
    receipts[key] = result;
    envelopes[key] = c.canonicalJson;
    if (loseResponse) {
      loseResponse = false;
      throw StateError('synthetic lost response');
    }
    return result;
  }
}

void main() {
  sqfliteFfiInit();
  late DateTime now;
  late CodecStore store;
  late ConfirmedGateway gateway;
  late WorkoutSessionController controller;
  const identity = WorkoutIdentity('A', 'session-a');
  var sequence = 0;
  WorkoutSessionController make({WorkoutCommandStore? actualStore}) =>
      WorkoutSessionController(
        gateway: gateway,
        store: actualStore ?? store,
        newId: () => 'key-${sequence++}',
        todayForTimezone: (_) => WorkoutDate.parse('2026-12-02'),
        clock: () => now,
      );
  setUp(() {
    now = DateTime.utc(2026, 12, 2, 12);
    store = CodecStore();
    gateway = ConfirmedGateway(() => now);
    controller = make();
  });
  tearDown(() => controller.dispose());
  test(
    'production controller fails closed for gateway without confirmation capability',
    () async {
      final legacy = WorkoutSessionController(
        gateway: LegacyOnlyGateway(),
        store: store,
        newId: () => 'unused',
        todayForTimezone: (_) => WorkoutDate.parse('2026-12-02'),
      );
      try {
        await legacy.activate(identity);
        expect(legacy.state.phase, WorkoutSessionPhase.unavailable);
        expect(legacy.edit(versionedDraft()), isFalse);
      } finally {
        legacy.dispose();
      }
    },
  );
  Future<WorkoutSessionPreview> local() async {
    await controller.activate(identity);
    expect(controller.edit(versionedDraft()), isTrue);
    return controller.preview(target: WorkoutStatus.completed)!;
  }

  Future<WorkoutSessionPreview> reviewed() async =>
      (await controller.requestServerPreview(await local()))!;

  test(
    'normal constructor requires server capability and never confirms local preview',
    () async {
      final p = await local();
      expect(await controller.confirm(p), isFalse);
      expect(gateway.previews, 0);
      expect(gateway.writes, 0);
      expect(store.rows, isEmpty);
      final remote = await controller.requestServerPreview(p);
      expect(remote, isNotNull);
      expect(
        await controller.confirm(p),
        isFalse,
      ); // Only the new reviewed object is valid.
      expect(await controller.confirm(remote!), isTrue);
      expect(gateway.legacyWrites, 0);
      expect(gateway.writes, 1);
      expect(store.rows, isEmpty);
    },
  );
  test(
    'server preview is read-only, warning set exact, confirmation metadata bound',
    () async {
      final p = await reviewed();
      expect(p.command.contractVersion, workoutServerContractVersion);
      expect(
        p.command.canonicalJson,
        contains('"catalog_version":"catalog-1"'),
      );
      expect(p.warnings.single.code, 'load_high');
      expect(gateway.receipts, isEmpty);
      expect(store.rows, isEmpty);
      expect(p.confirmation!.isFresh(now), isTrue);
      expect(await controller.confirm(p), isTrue);
    },
  );
  test(
    'missing catalog version fails before requesting server preview',
    () async {
      await controller.activate(identity);
      final d = versionedDraft();
      final e = d.exercises.single;
      controller.edit(
        d.withExercises([
          WorkoutExerciseDraft(
            entryId: e.entryId,
            exerciseId: e.exerciseId,
            displayName: e.displayName,
            basisId: e.basisId,
            side: e.side,
            mode: e.mode,
            sets: e.sets,
          ),
        ]),
      );
      expect(controller.preview(target: WorkoutStatus.completed), isNull);
      expect(gateway.previews, 0);
      expect(gateway.writes, 0);
    },
  );
  test(
    'catalog option fixes identity/revision/side, copies preserve revision',
    () {
      final option = WorkoutCatalogOption(
        exerciseId: 'row',
        displayName: 'Kéo tạ đơn',
        catalogVersion: 'r2',
        basisId: 'dumbbell',
        basisLabel: 'Tạ đơn',
        mode: WorkoutLoadMode.externalTotal,
        allowedSides: {WorkoutSide.left, WorkoutSide.right},
      );
      final entry = option.createEntry(
        entryId: 'entry',
        side: WorkoutSide.left,
      );
      expect(entry.withSets([]).catalogVersion, 'r2');
      expect(() => option.allowedSides.clear(), throwsUnsupportedError);
      expect(
        () => option.createEntry(entryId: 'entry', side: WorkoutSide.bilateral),
        throwsFormatException,
      );
      final retired = WorkoutCatalogOption(
        exerciseId: 'old',
        displayName: 'Bài cũ',
        catalogVersion: 'r1',
        basisId: 'basis',
        basisLabel: 'Thiết bị',
        mode: WorkoutLoadMode.externalTotal,
        allowedSides: {WorkoutSide.bilateral},
        retired: true,
      );
      expect(
        () => retired.createEntry(entryId: 'x', side: WorkoutSide.bilateral),
        throwsFormatException,
      );
    },
  );
  test(
    'edit/duplicate and catalog revision changes invalidate reviewed preview',
    () async {
      final p = await reviewed();
      expect(controller.duplicateSet('entry', 's'), isTrue);
      expect(
        controller.state.draft!.exercises.single.catalogVersion,
        'catalog-1',
      );
      expect(await controller.confirm(p), isFalse);
      controller.edit(versionedDraft(revision: 'catalog-2'));
      expect(await controller.confirm(p), isFalse);
      expect(gateway.writes, 0);
      expect(
        controller
            .preview(target: WorkoutStatus.completed)!
            .command
            .canonicalJson,
        contains('catalog-2'),
      );
    },
  );
  test(
    'cancel preview preserves edit buffer and makes old callbacks inert',
    () async {
      final p = await reviewed();
      expect(controller.cancelPreview(), isTrue);
      expect(controller.state.draft, isNotNull);
      expect(controller.state.hasUnsavedChanges, isTrue);
      expect(await controller.confirm(p), isFalse);
      expect(gateway.writes, 0);
    },
  );
  test(
    'late server preview after edit/cancel/owner switch is ignored',
    () async {
      for (final action in ['edit', 'cancel', 'switch']) {
        final response = Completer<WorkoutRemotePreview>();
        gateway.previewHook = (_, _) => response.future;
        final p = await local();
        final waiting = controller.requestServerPreview(p);
        if (action == 'edit') controller.edit(versionedDraft(kg: '20'));
        if (action == 'cancel') controller.cancelPreview();
        if (action == 'switch') {
          await controller.activate(const WorkoutIdentity('B', 'b'));
        }
        response.complete(gateway.issue(identity, p.command));
        expect(await waiting, isNull);
        expect(controller.state.preview, isNull);
        expect(gateway.writes, 0);
      }
    },
  );
  test('expired preview cannot be initially confirmed', () async {
    final p = await reviewed();
    now = now.add(const Duration(minutes: 5));
    expect(await controller.confirm(p), isFalse);
    expect(store.rows, isEmpty);
    expect(gateway.writes, 0);
  });
  test(
    'response bound to wrong owner/key/envelope/warnings or invalid time is rejected',
    () async {
      for (final bad in [
        'owner',
        'token',
        'key',
        'envelope',
        'warningSignature',
        'missingWarning',
        'blankMessage',
        'future',
        'expired',
        'longTtl',
      ]) {
        gateway.previewHook = (i, c) async {
          final good = gateway.issue(i, c);
          final f = good.confirmation;
          return WorkoutRemotePreview(
            confirmation: WorkoutServerConfirmation(
              token: bad == 'token' ? '' : f.token,
              ownerId: bad == 'owner' ? 'B' : f.ownerId,
              commandKey: bad == 'key' ? 'wrong' : f.commandKey,
              canonicalEnvelope: bad == 'envelope' ? '{}' : f.canonicalEnvelope,
              warningSignature: bad == 'warningSignature'
                  ? '[]'
                  : f.warningSignature,
              issuedAt: bad == 'future'
                  ? now.add(const Duration(minutes: 1))
                  : bad == 'expired'
                  ? now.subtract(const Duration(minutes: 6))
                  : f.issuedAt,
              expiresAt: bad == 'expired'
                  ? now.subtract(const Duration(minutes: 1))
                  : bad == 'longTtl'
                  ? now.add(const Duration(minutes: 6))
                  : f.expiresAt,
            ),
            warnings: bad == 'missingWarning'
                ? []
                : bad == 'blankMessage'
                ? [WorkoutIssue('load_high', WorkoutIssueScope.set, 's', '')]
                : good.warnings,
          );
        };
        final p = await local();
        expect(await controller.requestServerPreview(p), isNull, reason: bad);
        expect(gateway.writes, 0);
        expect(store.rows, isEmpty);
      }
    },
  );
  test(
    'server rejects stale catalog before save; no automatic normalization or mutation',
    () async {
      gateway.rejectCatalog = true;
      final p = await local();
      expect(await controller.requestServerPreview(p), isNull);
      expect(controller.state.phase, WorkoutSessionPhase.failed);
      expect(
        controller.state.draft!.exercises.single.catalogVersion,
        'catalog-1',
      );
      expect(gateway.writes, 0);
      expect(store.rows, isEmpty);
    },
  );
  test(
    'ambiguous applied request replays exact persisted confirmation after expiry',
    () async {
      gateway.loseResponse = true;
      final p = await reviewed();
      expect(await controller.confirm(p), isFalse);
      expect(controller.state.phase, WorkoutSessionPhase.ambiguous);
      final before = store.rows['A'];
      now = now.add(const Duration(hours: 1));
      final restarted = make();
      addTearDown(restarted.dispose);
      await restarted.activate(const WorkoutIdentity('A', 'new-session'));
      expect(gateway.writes, 1);
      expect(store.rows['A'], before);
      expect(await restarted.retryPending(), isTrue);
      expect(gateway.writes, 2);
      expect(gateway.receipts.length, 1);
      expect(restarted.state.result!.replayed, isTrue);
      expect(store.rows, isEmpty);
    },
  );
  test(
    'expired un-applied command rejected without mutation then requires new preview',
    () async {
      final p = await reviewed();
      final pending = WorkoutPendingCommand(
        'A',
        p.command,
        confirmation: p.confirmation,
      );
      await store.save(pending);
      now = now.add(const Duration(hours: 1));
      final restarted = make();
      addTearDown(restarted.dispose);
      await restarted.activate(identity);
      expect(await restarted.retryPending(), isFalse);
      expect(gateway.receipts, isEmpty);
      expect(store.rows, isEmpty);
      expect(restarted.state.phase, WorkoutSessionPhase.failed);
    },
  );
  test(
    'v1 rows remain byte-identical and cannot be blindly retried by production controller',
    () async {
      final modern = versionedDraft();
      final e = modern.exercises.single;
      final legacy = WorkoutSaveCommand.restore(
        key: 'legacy',
        draft: modern.withExercises([
          WorkoutExerciseDraft(
            entryId: e.entryId,
            exerciseId: e.exerciseId,
            displayName: e.displayName,
            basisId: e.basisId,
            side: e.side,
            mode: e.mode,
            sets: e.sets,
          ),
        ]),
        expectedVersion: 0,
        status: WorkoutStatus.completed,
        contractVersion: workoutContractVersion,
      );
      final root =
          jsonDecode(
                WorkoutPendingCodec.encode(WorkoutPendingCommand('A', legacy)),
              )
              as Map<String, dynamic>;
      root['storage_version'] = 1;
      root.remove('server_confirmation');
      final bytes = jsonEncode(root);
      store.rows['A'] = bytes;
      expect(
        (await store.load('A'))!.command.canonicalJson,
        legacy.canonicalJson,
      );
      await controller.activate(identity);
      expect(controller.state.phase, WorkoutSessionPhase.legacyPending);
      expect(await controller.retryPending(), isFalse);
      expect(controller.edit(versionedDraft()), isFalse);
      expect(store.rows['A'], bytes);
      expect(gateway.writes, 0);
    },
  );
  test(
    'v2 codec rejects changed confirmation binding and unknown versions without clearing',
    () async {
      final p = await reviewed();
      final original = WorkoutPendingCodec.encode(
        WorkoutPendingCommand('A', p.command, confirmation: p.confirmation),
      );
      for (final field in [
        'owner_id',
        'command_key',
        'canonical_envelope',
        'warning_signature',
      ]) {
        final root = jsonDecode(original) as Map<String, dynamic>;
        (root['server_confirmation'] as Map<String, dynamic>)[field] = 'wrong';
        expect(
          () => WorkoutPendingCodec.decode(
            jsonEncode(root),
            ownerId: 'A',
            requestKey: p.command.key,
          ),
          throwsFormatException,
        );
      }
      final unknown = jsonDecode(original) as Map<String, dynamic>;
      unknown['storage_version'] = 3;
      expect(
        () => WorkoutPendingCodec.decode(
          jsonEncode(unknown),
          ownerId: 'A',
          requestKey: p.command.key,
        ),
        throwsFormatException,
      );
      final restored = WorkoutPendingCodec.decode(
        original,
        ownerId: 'A',
        requestKey: p.command.key,
      );
      expect(restored.confirmation!.toJson(), p.confirmation!.toJson());
    },
  );
  test(
    'file SQLite retains v1 and v2 rows, rejects swapping token under pending key',
    () async {
      final dir = await Directory.systemTemp.createTemp('noura-confirmation-');
      final path = '${dir.path}/queue.db';
      Future<Database> open() => databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          singleInstance: false,
          onConfigure: SqliteWorkoutCommandStore.configure,
          onCreate: (db, _) => SqliteWorkoutCommandStore.createSchema(db),
        ),
      );
      var disk = SqliteWorkoutCommandStore(open: open);
      try {
        final p = await reviewed();
        final command = WorkoutPendingCommand(
          'A',
          p.command,
          confirmation: p.confirmation,
        );
        await disk.save(command);
        await disk.close();
        disk = SqliteWorkoutCommandStore(open: open);
        final loaded = (await disk.load('A'))!;
        expect(loaded.confirmation!.toJson(), p.confirmation!.toJson());
        final refreshed = gateway.issue(identity, p.command);
        await expectLater(
          disk.save(
            WorkoutPendingCommand(
              'A',
              p.command,
              confirmation: refreshed.confirmation,
            ),
          ),
          throwsStateError,
        );
        expect(
          (await disk.load('A'))!.confirmation!.token,
          p.confirmation!.token,
        );
        // Real file queue + production controller path, fake server only.
        gateway.loseResponse = true;
        await expectLater(
          gateway.saveConfirmed(identity, p.command, p.confirmation!),
          throwsStateError,
        );
        now = now.add(const Duration(hours: 1));
        final restoredController = make(actualStore: disk);
        try {
          await restoredController.activate(identity);
          expect(restoredController.state.phase, WorkoutSessionPhase.ambiguous);
          expect(await restoredController.retryPending(), isTrue);
          expect(gateway.receipts.length, 1);
          expect(restoredController.state.result!.replayed, isTrue);
          expect(await disk.load('A'), isNull);
        } finally {
          restoredController.dispose();
        }
        // A historical v1 payload is read, not rewritten to v2 on load.
        final v1 = versionedDraft();
        final e = v1.exercises.single;
        final c = WorkoutSaveCommand.restore(
          key: 'legacy',
          expectedVersion: 0,
          status: WorkoutStatus.completed,
          contractVersion: workoutContractVersion,
          draft: v1.withExercises([
            WorkoutExerciseDraft(
              entryId: e.entryId,
              exerciseId: e.exerciseId,
              displayName: e.displayName,
              basisId: e.basisId,
              side: e.side,
              mode: e.mode,
              sets: e.sets,
            ),
          ]),
        );
        final root =
            jsonDecode(
                  WorkoutPendingCodec.encode(WorkoutPendingCommand('B', c)),
                )
                as Map<String, dynamic>;
        root['storage_version'] = 1;
        root.remove('server_confirmation');
        final original = jsonEncode(root);
        final raw = await open();
        await raw.insert('pending_workout_commands', {
          'owner_id': 'B',
          'request_key': 'legacy',
          'payload': original,
        });
        expect((await disk.load('B'))!.command.key, 'legacy');
        expect(
          (await raw.query(
            'pending_workout_commands',
            where: 'owner_id = ?',
            whereArgs: ['B'],
          )).single['payload'],
          original,
        );
        await raw.close();
      } finally {
        await disk.close();
        final prefix =
            '${Directory.systemTemp.absolute.path}${Platform.pathSeparator}noura-confirmation-';
        if (!dir.absolute.path.startsWith(prefix)) {
          throw StateError('Unexpected test directory');
        }
        await dir.delete(recursive: true);
      }
    },
  );
}
