import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_draft_submission.dart';
import 'package:noura/features/progress/application/progress_pending.dart';
import 'package:noura/features/progress/application/progress_protocol.dart';
import 'package:noura/features/progress/application/progress_submission_providers.dart';
import 'package:noura/features/progress/application/progress_host_providers.dart';
import 'package:noura/features/progress/data/sqlite_progress_pending_store.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'progress_sdk_fixtures.dart';

class ProductGateway implements ProgressReadGateway, ProgressMutationGateway {
  String origin = 'http://127.0.0.1:8137';
  @override
  String get backend => origin;
  final rows = <String, Map<String, dynamic>>{},
      phases = <String, Map<String, dynamic>>{};
  final receipts = <String, Map<String, dynamic>>{};
  int previews = 0, executes = 0, lookups = 0, reads = 0;
  bool loseResponse = false;
  Future<void> Function()? beforeExecute, beforePreview;
  void Function(Map<String, dynamic>)? mutateTarget;
  final DateTime now = DateTime.utc(2026, 12, 6, 12);
  ProgressCalendar calendar(ProgressSessionScope scope) => ProgressCalendar(
    scope: scope,
    today: ProgressDate.parse('2026-12-06'),
    timezone: 'UTC',
    preferenceVersion: 1,
    observedAtUtc: now,
    expiresAtUtc: now.add(const Duration(minutes: 1)),
  );
  @override
  Future<ProgressReadResult> read(
    ProgressSessionScope scope,
    ProgressRange range,
  ) async {
    reads++;
    return ProgressReadResult(
      scope: scope,
      calendar: calendar(scope),
      snapshot: ProgressSnapshot(
        ownerId: scope.ownerId,
        range: range,
        revision: 'saved-$executes-${scope.ownerId}',
        phases: [
          for (final r in phases.values)
            if (r['owner_id'] == scope.ownerId)
              decodeProgressPhase(r, scope.ownerId),
        ],
        metrics: [
          for (final r in rows.values)
            if (r['owner_id'] == scope.ownerId &&
                range.contains(ProgressDate.parse(r['date'] as String)))
              decodeProgressMetric(r, scope.ownerId),
        ],
        photos: [],
      ),
    );
  }

  Map<String, dynamic> target(ProgressSessionScope scope, ProgressCommand c) {
    if (c.operation.startsWith('metric_')) {
      final previous = rows[c.data['id']];
      final deleted = c.operation == 'metric_delete';
      return {
        'id': c.data['id'],
        'owner_id': scope.ownerId,
        'date': c.data['date'],
        'timezone_snapshot': previous?['timezone_snapshot'] ?? c.timezone,
        'version': c.expectedVersion + 1,
        'deleted': deleted,
        'weight_kg': deleted ? null : c.data['weight_kg'],
        'waist_cm': deleted ? null : c.data['waist_cm'],
      };
    }
    return {
      ...?phases[c.data['id']],
      ...c.data,
      'owner_id': scope.ownerId,
      'version': c.expectedVersion + 1,
      'deleted': c.operation == 'phase_delete',
    };
  }

  @override
  Future<ProgressReply> preview(
    ProgressSessionScope scope,
    ProgressCommand command,
  ) async {
    previews++;
    await beforePreview?.call();
    final t = target(scope, command);
    mutateTarget?.call(t);
    return ProgressServerPreview(
      command: command,
      ownerId: scope.ownerId,
      target: t,
      warnings: progressTargetWarnings(t, command),
      previewId: sdkPreviewId,
      secret: sdkSecret,
      issuedAt: now,
      expiresAt: now.add(const Duration(minutes: 1)),
    );
  }

  @override
  void validatePreview(
    ProgressSessionScope scope,
    ProgressCommand command,
    ProgressServerPreview preview,
  ) {
    if (!scope.isCurrent() || preview.ownerId != scope.ownerId) {
      throw const ProgressPendingFailure();
    }
  }

  @override
  Future<ProgressMutationResult> execute(
    ProgressSessionScope scope,
    ProgressCommand command,
    ProgressServerPreview preview,
  ) async {
    executes++;
    await beforeExecute?.call();
    final t = preview.target;
    (command.operation.startsWith('metric_') ? rows : phases)[t['id']
            as String] =
        t;
    receipts[command.key] = t;
    if (loseResponse) throw StateError('synthetic lost response');
    return ProgressMutationResult(ProgressOutcome.applied, saved: t);
  }

  @override
  Future<ProgressMutationResult> lookup(
    ProgressSessionScope scope,
    ProgressCommand command,
  ) async {
    lookups++;
    final saved = receipts[command.key];
    return ProgressMutationResult(
      saved == null ? ProgressOutcome.notFound : ProgressOutcome.applied,
      saved: saved,
      replayed: saved != null,
    );
  }
}

void main() {
  test(
    'app providers keep SDK and database unopened with production gate closed',
    () async {
      final container = ProviderContainer(
        overrides: [
          progressControllerProvider.overrideWith((ref) {
            final idle = ProgressController(
              gateway: null,
              initialRange: ProgressRange(
                ProgressDate.parse('2026-12-01'),
                ProgressDate.parse('2026-12-31'),
              ),
              idFactory: () => throw StateError('ID must remain untouched'),
            );
            ref.onDispose(idle.dispose);
            return idle;
          }),
          progressSdkSessionSourceProvider.overrideWith(
            (ref) => throw StateError('SDK must remain untouched'),
          ),
          progressDurablePendingStoreProvider.overrideWith(
            (ref) => throw StateError('Store must remain untouched'),
          ),
        ],
      );
      try {
        final appFlow = container.read(progressDraftSubmissionProvider);
        expect(appFlow.isEnabled, isFalse);
        expect(container.read(progressMutationGatewayProvider), isNull);
        expect(container.read(progressPendingCoordinatorProvider), isNull);
        await expectLater(
          appFlow.prepare(),
          throwsA(isA<ProgressPendingFailure>()),
        );
        await expectLater(
          appFlow.reconcile(),
          throwsA(isA<ProgressPendingFailure>()),
        );
      } finally {
        container.dispose();
      }
    },
  );
  late ProductGateway gateway;
  late ProgressController controller;
  late ProgressDraftSubmission flow;
  late SqliteProgressPendingStore store;
  late ProgressPendingCoordinator pending;
  late ProgressSessionScope scope;
  late Directory dir;
  late String databasePath;
  late bool current;
  var ids = 0, keys = 0, calendarCalls = 0;
  DateTime Function()? clock;
  void Function()? keyHook;
  ProgressRange range(String from, String to) =>
      ProgressRange(ProgressDate.parse(from), ProgressDate.parse(to));
  Future<Database> open() => databaseFactoryFfi.openDatabase(
    databasePath,
    options: OpenDatabaseOptions(
      version: 1,
      onConfigure: SqliteProgressPendingStore.configure,
      onCreate: (db, _) => SqliteProgressPendingStore.createSchema(db),
    ),
  );
  ProgressDraftSubmission makeFlow({bool closed = false}) {
    Future<ProgressCalendar?> calendar(ProgressSessionScope s) async {
      calendarCalls++;
      return gateway.calendar(s);
    }

    String key() {
      keys++;
      keyHook?.call();
      return '20000000-0000-0000-0000-${keys.toString().padLeft(12, '0')}';
    }

    if (closed) {
      return ProgressDraftSubmission(
        controller: controller,
        gateway: gateway,
        pending: pending,
        currentScope: () => scope,
        calendarFor: calendar,
        commandKey: key,
        clock: clock,
      );
    }
    return ProgressDraftSubmission.forTesting(
      controller: controller,
      gateway: gateway,
      pending: pending,
      currentScope: () => scope,
      calendarFor: calendar,
      commandKey: key,
      clock: clock,
    );
  }

  bool metric(String day, String weight, {int version = 0, String? waist}) =>
      controller.prepareMetric(
        date: ProgressDate.parse(day),
        operation: version == 0
            ? ProgressMetricOperation.create
            : ProgressMetricOperation.patch,
        expectedVersion: version,
        weight: ProgressFieldInput.set(weight),
        waist: waist == null
            ? const ProgressFieldInput.unchanged()
            : ProgressFieldInput.set(waist),
      );
  Future<void> save() async {
    final t = await flow.prepare();
    expect(
      (await flow.confirm(
        t,
        userConfirmed: true,
        acknowledgedWarnings: t.warningCodes,
      ))?.outcome,
      ProgressOutcome.applied,
    );
  }

  setUp(() async {
    sqfliteFfiInit();
    current = true;
    ids = 0;
    keys = 0;
    calendarCalls = 0;
    keyHook = null;
    gateway = ProductGateway();
    clock = () => gateway.now;
    scope = ProgressSessionScope(ownerId: sdkOwner, isCurrent: () => current);
    dir = await Directory.systemTemp.createTemp(
      'noura-product-save-SYNTHETIC-',
    );
    expect(dir.absolute.parent.path, Directory.systemTemp.absolute.path);
    databasePath = '${dir.path}/pending.db';
    store = SqliteProgressPendingStore(open: open);
    pending = ProgressPendingCoordinator(gateway: gateway, store: store);
    controller = ProgressController(
      gateway: gateway,
      initialRange: range('2026-12-01', '2026-12-31'),
      clock: clock,
      idFactory: () =>
          '30000000-0000-0000-0000-${(++ids).toString().padLeft(12, '0')}',
    );
    await controller.bind(scope);
    flow = makeFlow();
  });
  tearDown(() async {
    flow.dispose();
    controller.dispose();
    await store.close();
    expect(dir.absolute.parent.path, Directory.systemTemp.absolute.path);
    expect(
      dir.path.split(Platform.pathSeparator).last,
      startsWith('noura-product-save-SYNTHETIC-'),
    );
    await dir.delete(recursive: true);
  });
  test(
    'production gate blocks context, key, SQLite and preview before all I/O',
    () async {
      expect(metric('2026-12-06', '70'), isTrue);
      final closed = makeFlow(closed: true);
      await expectLater(
        closed.prepare(),
        throwsA(isA<ProgressPendingFailure>()),
      );
      expect(
        (calendarCalls, keys, gateway.previews, gateway.executes),
        (0, 0, 0, 0),
      );
      expect(File(databasePath).existsSync(), isFalse);
      closed.dispose();
      expect(progressWritesEnabled, isFalse);
      expect(controller.state.canCommit, isFalse);
    },
  );
  test(
    'phase -> selected range -> create/edit one daily row -> compare saved dates',
    () async {
      expect(
        controller.preparePhase(
          expectedVersion: 0,
          range: range('2026-12-01', '2026-12-10'),
          name: 'Theo dõi',
          objective: 'Ghi nhận',
        ),
        isTrue,
      );
      await save();
      final phase = controller.state.snapshot!.phases.single;
      expect(await controller.selectPhase(phase.id, phase.version), isTrue);
      expect(metric('2026-12-01', '70', waist: '80'), isTrue);
      await save();
      final first = controller.state.snapshot!.metrics.single;
      expect(metric('2026-12-01', '71', version: 1, waist: '79'), isTrue);
      await save();
      expect(controller.state.snapshot!.metrics.single.id, first.id);
      expect(controller.state.snapshot!.metrics.single.version, 2);
      expect(metric('2026-12-06', '70.5', waist: '78'), isTrue);
      await save();
      expect(
        controller.compareDates(
          ProgressDate.parse('2026-12-01'),
          ProgressDate.parse('2026-12-06'),
        ),
        isTrue,
      );
      expect(controller.state.comparison!.weightDelta, -50);
      expect(controller.state.comparison!.waistDelta, -100);
      expect(await store.load(gateway.backend, sdkOwner), isNull);
    },
  );
  test(
    'server preview and cancel stage nothing; confirmation cannot be reused',
    () async {
      expect(metric('2026-12-06', '70'), isTrue);
      final ticket = await flow.prepare();
      expect(gateway.previews, 1);
      expect(gateway.executes, 0);
      expect(await store.load(gateway.backend, sdkOwner), isNull);
      expect(
        await flow.confirm(
          ticket,
          userConfirmed: false,
          acknowledgedWarnings: [],
        ),
        isNull,
      );
      await expectLater(
        flow.confirm(ticket, userConfirmed: true, acknowledgedWarnings: []),
        throwsA(isA<ProgressPendingFailure>()),
      );
      expect(gateway.executes, 0);
    },
  );
  test(
    'durable stage precedes exactly one confirmed dispatch; duplicate tap blocked',
    () async {
      expect(metric('2026-12-06', '70'), isTrue);
      final t = await flow.prepare();
      final entered = Completer<void>(), finish = Completer<void>();
      gateway.beforeExecute = () async {
        expect(
          (await store.load(gateway.backend, sdkOwner))!.command.data['date'],
          '2026-12-06',
        );
        entered.complete();
        await finish.future;
      };
      final first = flow.confirm(
        t,
        userConfirmed: true,
        acknowledgedWarnings: [],
      );
      await entered.future;
      await expectLater(
        flow.confirm(t, userConfirmed: true, acknowledgedWarnings: []),
        throwsA(isA<ProgressPendingFailure>()),
      );
      finish.complete();
      await first;
      expect(gateway.executes, 1);
    },
  );
  test(
    'unknown response survives SQLite reopen; recovery lookup never resends',
    () async {
      expect(metric('2026-12-06', '70'), isTrue);
      final t = await flow.prepare();
      gateway.loseResponse = true;
      await expectLater(
        flow.confirm(t, userConfirmed: true, acknowledgedWarnings: []),
        throwsA(isA<ProgressPendingFailure>()),
      );
      final row = (await store.load(gateway.backend, sdkOwner))!;
      await store.close();
      flow.dispose();
      store = SqliteProgressPendingStore(open: open);
      pending = ProgressPendingCoordinator(gateway: gateway, store: store);
      flow = makeFlow();
      expect(
        (await store.load(
          gateway.backend,
          sdkOwner,
        ))!.command.canonicalEnvelope,
        row.command.canonicalEnvelope,
      );
      await expectLater(flow.prepare(), throwsA(isA<ProgressPendingFailure>()));
      expect(gateway.previews, 1);
      expect((await flow.reconcile())!.outcome, ProgressOutcome.applied);
      expect((gateway.executes, gateway.lookups), (1, 1));
      expect(await store.load(gateway.backend, sdkOwner), isNull);
    },
  );
  test(
    'missing receipt keeps original pending command and blocks new key',
    () async {
      expect(metric('2026-12-06', '70'), isTrue);
      final t = await flow.prepare();
      gateway.loseResponse = true;
      await expectLater(
        flow.confirm(t, userConfirmed: true, acknowledgedWarnings: []),
        throwsA(isA<ProgressPendingFailure>()),
      );
      gateway.receipts.clear();
      expect((await flow.reconcile())!.outcome, ProgressOutcome.notFound);
      final oldKeys = keys;
      await expectLater(flow.prepare(), throwsA(isA<ProgressPendingFailure>()));
      expect(keys, oldKeys);
      expect(await store.load(gateway.backend, sdkOwner), isNotNull);
      expect(gateway.executes, 1);
    },
  );
  test('editing form invalidates confirmation without dispatch', () async {
    expect(metric('2026-12-06', '70'), isTrue);
    final t = await flow.prepare();
    expect(metric('2026-12-06', '71'), isTrue);
    await expectLater(
      flow.confirm(t, userConfirmed: true, acknowledgedWarnings: []),
      throwsA(isA<ProgressPendingFailure>()),
    );
    expect(gateway.executes, 0);
    expect(await store.load(gateway.backend, sdkOwner), isNull);
  });
  test(
    'warning acknowledgements remain exact and required before stage',
    () async {
      expect(metric('2026-12-06', '27'), isTrue);
      final t = await flow.prepare();
      expect(t.warningCodes, ['weight_check']);
      await expectLater(
        flow.confirm(t, userConfirmed: true, acknowledgedWarnings: []),
        throwsA(isA<ProgressPendingFailure>()),
      );
      expect(gateway.executes, 0);
      expect(await store.load(gateway.backend, sdkOwner), isNull);
    },
  );
  test('A to B before confirm rejects A ticket without leaking rows', () async {
    expect(metric('2026-12-06', '70'), isTrue);
    final t = await flow.prepare();
    current = false;
    scope = ProgressSessionScope(ownerId: sdkOther, isCurrent: () => true);
    await controller.bind(scope);
    await expectLater(
      flow.confirm(t, userConfirmed: true, acknowledgedWarnings: []),
      throwsA(isA<ProgressPendingFailure>()),
    );
    expect(controller.state.snapshot!.ownerId, sdkOther);
    expect(controller.state.snapshot!.metrics, isEmpty);
    expect(gateway.executes, 0);
  });
  test(
    'late preview after same owner session replacement cannot be confirmed',
    () async {
      expect(metric('2026-12-06', '70'), isTrue);
      final entered = Completer<void>(), finish = Completer<void>();
      gateway.beforePreview = () async {
        entered.complete();
        await finish.future;
      };
      final f = flow.prepare();
      final assertion = expectLater(f, throwsA(isA<ProgressPendingFailure>()));
      await entered.future;
      current = false;
      scope = ProgressSessionScope(ownerId: sdkOwner, isCurrent: () => true);
      await controller.bind(scope);
      finish.complete();
      await assertion;
      expect(gateway.executes, 0);
    },
  );
  test('different issuer and changed server target are rejected', () async {
    expect(metric('2026-12-06', '70'), isTrue);
    final t = await flow.prepare();
    final other = makeFlow();
    await expectLater(
      other.confirm(t, userConfirmed: true, acknowledgedWarnings: []),
      throwsA(isA<ProgressPendingFailure>()),
    );
    other.dispose();
    await flow.confirm(t, userConfirmed: true, acknowledgedWarnings: []);
    expect(metric('2026-12-06', '71', version: 1), isTrue);
    gateway.mutateTarget = (t) => t['timezone_snapshot'] = 'Asia/Tokyo';
    await expectLater(flow.prepare(), throwsA(isA<ProgressPendingFailure>()));
    expect(gateway.executes, 1);
  });
  test(
    'key callback cannot dispatch after replacing the active form',
    () async {
      expect(metric('2026-12-06', '70'), isTrue);
      keyHook = () => metric('2026-12-06', '71');
      await expectLater(flow.prepare(), throwsA(isA<ProgressPendingFailure>()));
      expect((gateway.previews, gateway.executes), (0, 0));
      expect(await store.load(gateway.backend, sdkOwner), isNull);
    },
  );
  test(
    'late confirmed A operation keeps A pending and never reloads B',
    () async {
      expect(metric('2026-12-06', '70'), isTrue);
      final ticket = await flow.prepare();
      final entered = Completer<void>(), finish = Completer<void>();
      gateway.beforeExecute = () async {
        entered.complete();
        await finish.future;
      };
      final result = flow.confirm(
        ticket,
        userConfirmed: true,
        acknowledgedWarnings: [],
      );
      final assertion = expectLater(
        result,
        throwsA(isA<ProgressPendingFailure>()),
      );
      await entered.future;
      current = false;
      scope = ProgressSessionScope(ownerId: sdkOther, isCurrent: () => true);
      await controller.bind(scope);
      final reads = gateway.reads;
      finish.complete();
      await assertion;
      expect(gateway.reads, reads);
      expect(controller.state.snapshot!.ownerId, sdkOther);
      expect(controller.state.snapshot!.metrics, isEmpty);
      expect(await store.load(gateway.backend, sdkOwner), isNotNull);
      expect(await store.load(gateway.backend, sdkOther), isNull);
      expect(gateway.executes, 1);
    },
  );
  test(
    'remote test hook is refused and no overlap/future metrics relaxed',
    () async {
      gateway.origin = 'https://synthetic.invalid';
      expect(() => makeFlow(), throwsA(isA<ProgressPendingFailure>()));
      gateway.origin = 'http://127.0.0.1:8137';
      expect(metric('2026-12-07', '70'), isFalse);
      expect(gateway.previews, 0);
      expect(
        controller.preparePhase(
          expectedVersion: 0,
          range: range('2026-12-01', '2026-12-06'),
          name: 'Một',
          objective: 'Ghi nhận',
        ),
        isTrue,
      );
      await save();
      expect(
        controller.preparePhase(
          expectedVersion: 0,
          range: range('2026-12-06', '2026-12-10'),
          name: 'Hai',
          objective: 'Ghi nhận',
        ),
        isFalse,
      );
    },
  );
}
