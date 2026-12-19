import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/application/progress_controller.dart';

ProgressDate d(String value) => ProgressDate.parse(value);
final range = ProgressRange(d('2026-12-01'), d('2026-12-12'));
final now = DateTime.utc(2026, 12, 6, 12);

final class Gateway implements ProgressReadGateway {
  Gateway(this.onRead);
  final Future<ProgressReadResult> Function(ProgressSessionScope, ProgressRange)
  onRead;
  int calls = 0;
  @override
  Future<ProgressReadResult> read(
    ProgressSessionScope scope,
    ProgressRange range,
  ) {
    calls++;
    return onRead(scope, range);
  }
}

ProgressReadResult result(
  ProgressSessionScope scope,
  ProgressRange filter, {
  bool calendar = true,
  bool empty = false,
  int phaseVersion = 1,
}) => ProgressReadResult(
  scope: scope,
  calendar: calendar
      ? ProgressCalendar(
          scope: scope,
          today: d('2026-12-06'),
          timezone: 'Asia/Ho_Chi_Minh',
          preferenceVersion: 1,
          observedAtUtc: now,
          expiresAtUtc: now.add(const Duration(minutes: 1)),
        )
      : null,
  snapshot: ProgressSnapshot(
    ownerId: scope.ownerId,
    range: filter,
    revision: 'revision-$phaseVersion',
    phases: empty
        ? []
        : [
            ProgressGoalPhase(
              id: 'phase',
              ownerId: scope.ownerId,
              range: range,
              name: 'Theo dõi',
              objective: 'Ghi nhận',
              version: phaseVersion,
            ),
          ],
    metrics: empty
        ? []
        : [
            for (final row in [
              ('2026-12-01', '70', '80'),
              ('2026-12-06', '71', '79'),
            ])
              if (filter.contains(d(row.$1)))
                ProgressDailyMetric(
                  id: 'm-${row.$1}',
                  ownerId: scope.ownerId,
                  date: d(row.$1),
                  timezoneSnapshot: 'UTC',
                  version: 1,
                  weight: ProgressValue.parse(row.$2),
                  waist: ProgressValue.parse(row.$3),
                ),
          ],
    photos: [],
  ),
);

void main() {
  late ProgressSessionScope a, b;
  late Gateway gateway;
  late ProgressController controller;
  late DateTime clock;
  setUp(() {
    clock = now;
    a = ProgressSessionScope(ownerId: 'A', isCurrent: () => true);
    b = ProgressSessionScope(ownerId: 'B', isCurrent: () => true);
    gateway = Gateway((s, r) async => result(s, r));
    controller = ProgressController(
      gateway: gateway,
      initialRange: range,
      idFactory: () => 'new-id',
      clock: () => clock,
    );
  });
  tearDown(() => controller.dispose());
  test(
    'Text API validates dates centrally and clears stale comparison',
    () async {
      await controller.bind(a);
      expect(controller.compareDateText('2026-12-01', '2026-12-06'), isTrue);
      expect(controller.compareDateText('2026-02-30', '2026-12-06'), isFalse);
      expect(controller.state.comparison, isNull);
      expect(
        controller.prepareMetricText(
          dateText: '2026-02-30',
          operation: ProgressMetricOperation.create,
          expectedVersion: 0,
          weight: const ProgressFieldInput.set('70'),
        ),
        isFalse,
      );
      expect(
        controller.preparePhaseText(
          expectedVersion: 0,
          startDate: '2026-12-20',
          endDate: '2026-12-13',
          name: 'Mới',
          objective: 'Theo dõi',
        ),
        isFalse,
      );
      expect(
        controller.preparePhaseText(
          expectedVersion: 0,
          startDate: '2026-12-13',
          endDate: '2026-12-20',
          name: ' Mới ',
          objective: ' Theo dõi ',
        ),
        isTrue,
      );
      expect(controller.state.preview!.goalPhase!.name, 'Mới');
    },
  );
  test(
    'Read timeout ignores late completion and supports explicit reload',
    () async {
      final pending = Completer<ProgressReadResult>();
      var calls = 0;
      final other = ProgressController(
        gateway: Gateway(
          (s, r) => ++calls == 1 ? pending.future : Future.value(result(s, r)),
        ),
        initialRange: range,
        idFactory: () => 'id',
        clock: () => now,
        timeout: const Duration(milliseconds: 10),
      );
      await other.bind(a);
      expect(other.state.phase, ProgressViewPhase.failed);
      await other.reload();
      pending.complete(result(a, range, phaseVersion: 9));
      await Future<void>.delayed(Duration.zero);
      expect(other.state.snapshot!.revision, 'revision-1');
      other.dispose();
    },
  );
  test(
    'Latest load wins even when two same-owner responses reverse order',
    () async {
      final first = Completer<ProgressReadResult>(),
          second = Completer<ProgressReadResult>();
      var calls = 0;
      final other = ProgressController(
        gateway: Gateway((s, r) => ++calls == 1 ? first.future : second.future),
        initialRange: range,
        idFactory: () => 'id',
        clock: () => now,
      );
      final old = other.bind(a), latest = other.reload();
      second.complete(result(a, range, phaseVersion: 2));
      await latest;
      first.complete(result(a, range));
      await old;
      expect(other.state.snapshot!.revision, 'revision-2');
      other.dispose();
    },
  );
  test(
    'Phase selection rejects a version changed during the range read',
    () async {
      var calls = 0;
      final other = ProgressController(
        gateway: Gateway(
          (s, r) async => result(s, r, phaseVersion: ++calls == 1 ? 1 : 2),
        ),
        initialRange: range,
        idFactory: () => 'id',
        clock: () => now,
      );
      await other.bind(a);
      expect(await other.selectPhase('phase', 1), isFalse);
      expect(other.state.draftPhase, ProgressDraftPhase.conflict);
      expect(other.state.selectedPhaseId, isNull);
      other.dispose();
    },
  );
  testWidgets(
    'Calendar expiry actively invalidates previews without another action',
    (tester) async {
      final other = ProgressController(
        gateway: Gateway(
          (s, r) async => ProgressReadResult(
            scope: s,
            snapshot: result(s, r).snapshot,
            calendar: ProgressCalendar(
              scope: s,
              today: d('2026-12-06'),
              timezone: 'UTC',
              preferenceVersion: 1,
              observedAtUtc: now,
              expiresAtUtc: now.add(const Duration(minutes: 1)),
            ),
          ),
        ),
        initialRange: range,
        idFactory: () => 'id',
        clock: () => clock,
      );
      await other.bind(a);
      other.prepareMetric(
        date: d('2026-12-06'),
        operation: ProgressMetricOperation.patch,
        expectedVersion: 1,
      );
      expect(other.state.preview, isNotNull);
      clock = now.add(const Duration(minutes: 1));
      await tester.pump(const Duration(minutes: 1));
      expect(other.state.preview, isNull);
      expect(other.state.canPrepare, isFalse);
      other.dispose();
    },
  );
  testWidgets(
    'Delayed calendar uses remaining TTL and cannot revive on rollback',
    (tester) async {
      final other = ProgressController(
        gateway: Gateway(
          (s, r) async => ProgressReadResult(
            scope: s,
            snapshot: result(s, r).snapshot,
            calendar: ProgressCalendar(
              scope: s,
              today: d('2026-12-06'),
              timezone: 'UTC',
              preferenceVersion: 1,
              observedAtUtc: now.subtract(const Duration(seconds: 50)),
              expiresAtUtc: now.add(const Duration(seconds: 10)),
            ),
          ),
        ),
        initialRange: range,
        idFactory: () => 'id',
        clock: () => clock,
      );
      await other.bind(a);
      expect(other.state.canPrepare, isTrue);
      // Keep wall clock frozen: the received remaining10s budget must still end.
      await tester.pump(const Duration(seconds: 10));
      expect(other.state.canPrepare, isFalse);
      clock = now.subtract(const Duration(seconds: 20));
      expect(other.state.canPrepare, isFalse);
      expect(
        other.prepareMetric(
          date: d('2026-12-06'),
          operation: ProgressMetricOperation.patch,
          expectedVersion: 1,
        ),
        isFalse,
      );
      other.dispose();
    },
  );
  test('Locked and unavailable do not manufacture snapshots', () async {
    await controller.reload();
    expect(controller.state.phase, ProgressViewPhase.locked);
    expect(gateway.calls, 0);
    final noGateway = ProgressController(
      gateway: null,
      initialRange: range,
      idFactory: () => 'id',
    );
    await noGateway.bind(a);
    expect(noGateway.state.phase, ProgressViewPhase.unavailable);
    expect(noGateway.state.snapshot, isNull);
    noGateway.dispose();
  });
  test(
    'Real persistence remains unavailable; local preview never mutates snapshot',
    () async {
      await controller.bind(a);
      expect(
        controller.prepareMetric(
          date: d('2026-12-06'),
          operation: ProgressMetricOperation.patch,
          expectedVersion: 1,
          weight: const ProgressFieldInput.set('72'),
        ),
        isTrue,
      );
      expect(controller.state.preview!.metric!.id, 'm-2026-12-06');
      expect(controller.state.preview!.metric!.waist!.decimal, '79.00');
      expect(
        controller.state.snapshot!.metricOn(d('2026-12-06'))!.weight!.decimal,
        '71.00',
      );
      expect(progressWritesEnabled, isFalse);
      expect(controller.state.canCommit, isFalse);
      controller.cancelPreview();
      expect(controller.state.preview, isNull);
      expect(controller.state.draftPhase, ProgressDraftPhase.none);
    },
  );
  test(
    'Controller supplies Vietnamese comparison/missing/photo labels',
    () async {
      await controller.bind(a);
      expect(controller.compareDates(d('2026-12-06'), d('2026-12-01')), isTrue);
      expect(controller.state.comparison!.weightLabel, '+1.00 kg');
      expect(controller.state.comparison!.waistLabel, '-1.00 cm');
      expect(controller.state.photoPair, isEmpty);
      expect(controller.compareDates(d('2026-12-05'), d('2026-12-06')), isTrue);
      expect(controller.state.comparison!.weightDelta, isNull);
      expect(
        controller.compareDates(d('2026-12-06'), d('2026-12-06')),
        isFalse,
      );
      expect(controller.state.comparison, isNull);
    },
  );
  test('Empty and read-only-without-calendar are distinct', () async {
    final other = ProgressController(
      gateway: Gateway(
        (s, r) async => result(s, r, calendar: false, empty: true),
      ),
      initialRange: range,
      idFactory: () => 'id',
      clock: () => now,
    );
    await other.bind(a);
    expect(other.state.phase, ProgressViewPhase.empty);
    expect(other.state.canPrepare, isFalse);
    expect(
      other.prepareMetric(
        date: d('2026-12-06'),
        operation: ProgressMetricOperation.create,
        expectedVersion: 0,
        weight: const ProgressFieldInput.set('70'),
      ),
      isFalse,
    );
    other.dispose();
  });
  test('Inclusive overlap, adjacency, invalid input, stale version', () async {
    await controller.bind(a);
    expect(
      controller.preparePhase(
        expectedVersion: 0,
        range: ProgressRange(d('2026-12-12'), d('2026-12-20')),
        name: 'Mới',
        objective: 'Theo dõi',
      ),
      isFalse,
    );
    expect(controller.state.draftPhase, ProgressDraftPhase.invalid);
    expect(
      controller.preparePhase(
        expectedVersion: 0,
        range: ProgressRange(d('2026-12-13'), d('2026-12-20')),
        name: 'Mới',
        objective: 'Theo dõi',
      ),
      isTrue,
    );
    expect(
      controller.prepareMetric(
        date: d('2026-12-06'),
        operation: ProgressMetricOperation.patch,
        expectedVersion: 0,
        weight: const ProgressFieldInput.set('70'),
      ),
      isFalse,
    );
    expect(controller.state.draftPhase, ProgressDraftPhase.conflict);
    expect(
      controller.prepareMetric(
        date: d('2026-12-06'),
        operation: ProgressMetricOperation.patch,
        expectedVersion: 1,
        weight: const ProgressFieldInput.set('70.001'),
      ),
      isFalse,
    );
    expect(controller.state.draftPhase, ProgressDraftPhase.invalid);
  });
  test(
    'Warnings and delete previews retain identity; no actual delete',
    () async {
      await controller.bind(a);
      controller.prepareMetric(
        date: d('2026-12-06'),
        operation: ProgressMetricOperation.patch,
        expectedVersion: 1,
        weight: const ProgressFieldInput.set('350.01'),
      );
      expect(controller.state.preview!.warningLabels, hasLength(1));
      controller.prepareMetric(
        date: d('2026-12-06'),
        operation: ProgressMetricOperation.delete,
        expectedVersion: 1,
      );
      expect(controller.state.preview!.metric!.deleted, isTrue);
      expect(
        controller.state.snapshot!.metricOn(d('2026-12-06'))!.deleted,
        isFalse,
      );
      controller.preparePhase(
        id: 'phase',
        expectedVersion: 1,
        range: range,
        name: 'ignored',
        objective: 'ignored',
        delete: true,
      );
      expect(controller.state.preview!.goalPhase!.deleted, isTrue);
      expect(controller.state.snapshot!.metrics, hasLength(2));
    },
  );
  test(
    'Expired/backward calendar removes preview and blocks prepare',
    () async {
      expect(controller.measurementToday, isNull);
      await controller.bind(a);
      expect(controller.measurementToday, d('2026-12-06'));
      controller.prepareMetric(
        date: d('2026-12-06'),
        operation: ProgressMetricOperation.patch,
        expectedVersion: 1,
      );
      clock = now.add(const Duration(minutes: 1));
      expect(controller.measurementToday, isNull);
      expect(controller.state.preview, isNull);
      expect(controller.state.canPrepare, isFalse);
      expect(
        controller.prepareMetric(
          date: d('2026-12-06'),
          operation: ProgressMetricOperation.patch,
          expectedVersion: 1,
        ),
        isFalse,
      );
      clock = now.subtract(const Duration(seconds: 1));
      expect(controller.measurementToday, isNull);
      expect(controller.state.canPrepare, isFalse);
    },
  );
  test('Late A response cannot publish into B', () async {
    final pending = Completer<ProgressReadResult>();
    final other = ProgressController(
      gateway: Gateway(
        (s, r) => identical(s, a) ? pending.future : Future.value(result(s, r)),
      ),
      initialRange: range,
      idFactory: () => 'id',
      clock: () => now,
    );
    final loadingA = other.bind(a);
    await other.bind(b);
    pending.complete(result(a, range));
    await loadingA;
    expect(other.state.snapshot!.ownerId, 'B');
    other.dispose();
  });
  test(
    'Same-owner replacement session and signout invalidate stale completion',
    () async {
      final pending = Completer<ProgressReadResult>();
      final replacement = ProgressSessionScope(
        ownerId: 'A',
        isCurrent: () => true,
      );
      final other = ProgressController(
        gateway: Gateway(
          (s, r) =>
              identical(s, a) ? pending.future : Future.value(result(s, r)),
        ),
        initialRange: range,
        idFactory: () => 'id',
        clock: () => now,
      );
      final oldLoad = other.bind(a);
      await other.bind(replacement);
      await other.bind(null);
      pending.complete(result(a, range));
      await oldLoad;
      expect(other.state.phase, ProgressViewPhase.locked);
      expect(other.state.snapshot, isNull);
      other.dispose();
    },
  );
  test(
    'Wrong scope/range and transport errors yield sanitized error',
    () async {
      for (final reader in [
        Gateway((s, r) async => result(b, r)),
        Gateway((s, r) async => throw StateError('private server details')),
      ]) {
        final other = ProgressController(
          gateway: reader,
          initialRange: range,
          idFactory: () => 'id',
          clock: () => now,
        );
        await other.bind(a);
        expect(other.state.phase, ProgressViewPhase.failed);
        expect(other.state.snapshot, isNull);
        expect(other.state.message, isNot(contains('private')));
        other.dispose();
      }
    },
  );
  test('Phase selection rechecks version after asynchronous reload', () async {
    await controller.bind(a);
    expect(await controller.selectPhase('phase', 2), isFalse);
    expect(await controller.selectPhase('phase', 1), isTrue);
    expect(controller.state.selectedPhaseVersion, 1);
    final other = ProgressController(
      gateway: Gateway((s, r) async => result(s, r, phaseVersion: 2)),
      initialRange: range,
      idFactory: () => 'id',
      clock: () => now,
    );
    await other.bind(a);
    expect(await other.selectPhase('phase', 1), isFalse);
    other.dispose();
  });
  test(
    'Scope revocation hides all sensitive state and blocks local actions',
    () async {
      var live = true;
      final scope = ProgressSessionScope(ownerId: 'A', isCurrent: () => live);
      await controller.bind(scope);
      live = false;
      expect(controller.state.snapshot, isNull);
      expect(
        controller.compareDates(d('2026-12-01'), d('2026-12-06')),
        isFalse,
      );
    },
  );
  test(
    'ID factory reentrancy cannot publish stale metric/phase preview',
    () async {
      late ProgressController other;
      other = ProgressController(
        gateway: gateway,
        initialRange: range,
        clock: () => now,
        idFactory: () {
          unawaited(other.bind(null));
          return 'id';
        },
      );
      await other.bind(a);
      expect(
        other.prepareMetric(
          date: d('2026-12-05'),
          operation: ProgressMetricOperation.create,
          expectedVersion: 0,
          weight: const ProgressFieldInput.set('70'),
        ),
        isFalse,
      );
      expect(other.state.preview, isNull);
      await other.bind(a);
      expect(
        other.preparePhase(
          expectedVersion: 0,
          range: ProgressRange(d('2026-12-13'), d('2026-12-20')),
          name: 'Mới',
          objective: 'Theo dõi',
        ),
        isFalse,
      );
      expect(other.state.preview, isNull);
      other.dispose();
    },
  );
  test('Disposed controller never publishes a late result', () async {
    final pending = Completer<ProgressReadResult>();
    final other = ProgressController(
      gateway: Gateway((s, r) => pending.future),
      initialRange: range,
      idFactory: () => 'id',
      clock: () => now,
    );
    var events = 0;
    other.addListener(() => events++);
    final load = other.bind(a);
    other.dispose();
    pending.complete(result(a, range));
    await load;
    expect(events, 1);
  });
  test('Loading listener can lock before any gateway dispatch', () async {
    var locked = false;
    controller.addListener(() {
      if (controller.state.phase == ProgressViewPhase.loading && !locked) {
        locked = true;
        unawaited(controller.bind(null));
      }
    });
    await controller.bind(a);
    expect(gateway.calls, 0);
    expect(controller.state.phase, ProgressViewPhase.locked);
  });
}
