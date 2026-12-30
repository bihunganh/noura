import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/application/review_session_phase_bridge.dart';
import 'package:noura/features/progress_review/data/module_review_source.dart';
import 'package:noura/features/progress_review/data/progress_review_capture.dart';
import 'package:noura/features/progress_review/data/progress_review_receipt_producer.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'module_adapter_fixtures.dart';
import 'review_test_support.dart';

class _Scope {
  _Scope(this.owner);
  final String owner;
  bool current = true;
}

class _Result {
  _Result(this.scope, this.snapshot);
  final _Scope scope;
  final ProgressSnapshot snapshot;
}

class _Fixture {
  _Fixture(this.index, this.snapshot) {
    scope = _Scope(snapshot.ownerId);
    selected = scope;
    result = _Result(scope, snapshot);
  }
  static Future<_Fixture> load([int i = 0]) async {
    final r = ReviewRequest(mock(i).selection);
    return _Fixture(i, (await mock(i).progress(r)).value);
  }

  final int index;
  final ProgressSnapshot snapshot;
  late final _Scope scope;
  _Scope? selected;
  late _Result result;
  int reads = 0, clocks = 0;
  DateTime now = DateTime.utc(2026, 12, 11, 1);
  Duration timeout = const Duration(seconds: 15);
  Future<_Result> Function(_Scope, ProgressRange)? delegate;
  ReviewProgressReadCompleteness<_Result> Function(_Result)? proof;
  bool Function(_Scope)? scopeCheck;
  DateTime Function()? clock;
  late final producer = ReviewProgressReceiptProducer<_Scope, _Result>(
    delegateRead: (s, r) async {
      reads++;
      return delegate == null ? result : await delegate!(s, r);
    },
    currentScope: () => selected,
    ownerOf: (s) => s.owner,
    scopeIsCurrent: (s) => scopeCheck?.call(s) ?? s.current,
    scopeOf: (r) => r.scope,
    snapshotOf: (r) => r.snapshot,
    completenessOf: (r) => proof?.call(r) ?? evidence(r),
    observationClock: () {
      clocks++;
      return clock?.call() ?? now;
    },
    timeout: timeout,
  );

  ReviewProgressReadCompleteness<_Result> evidence(
    _Result r, {
    _Result? result,
    ProgressSnapshot? snapshot,
    bool phases = true,
    bool range = true,
    int? phaseCount,
    int? metricCount,
    int? photoCount,
    bool Function()? current,
  }) {
    // Independent synthetic source counts for approved R01–R06, not a DB claim.
    final counts = index == 5
        ? [0, 0, 0]
        : index == 3
        ? [1, 1, 1]
        : [1, 2, 2];
    return ReviewProgressReadCompleteness(
      result: result ?? r,
      snapshot: snapshot ?? r.snapshot,
      allOwnerPhases: phases,
      rangeComplete: range,
      phaseCount: phaseCount ?? counts[0],
      metricCount: metricCount ?? counts[1],
      photoCount: photoCount ?? counts[2],
      isCurrent: current ?? () => true,
    );
  }
}

class _Ports extends FixtureModulePorts {
  _Ports(this.fixture) : super(fixture.index);
  final _Fixture fixture;
  ReviewSessionPhaseBridge? host;
  ReviewProgressLease? last;
  @override
  ReviewModuleLease capture(ReviewRequest r) =>
      host?.capture(r) ?? super.capture(r);
  @override
  Future<ReviewProgressLease> progressProjection(
    ReviewModuleLease parent,
  ) async {
    final f = fixture, state = fixture.result;
    final receipt = f.producer.receiptFor(state.snapshot, state.scope);
    if (receipt == null) throw StateError('Read receipt missing');
    return last = captureReviewProgressProjection<_Result, _Scope>(
      lease: parent,
      currentState: () => f.result,
      currentScope: () => f.selected,
      snapshotOf: (s) => s.snapshot,
      isReadableState: (_) => true,
      ownerOf: (s) => s.owner,
      scopeIsCurrent: (s) => s.current,
      receipt: receipt,
      captureProjection: (s, scope) => ReviewProgressProjectionBinding(
        state: s,
        scope: scope,
        read: () => fixtureProjection(s.snapshot),
        isCurrent: () =>
            identical(f.result, s) &&
            identical(f.selected, scope) &&
            scope.current,
      ),
    );
  }
}

void main() {
  test(
    'no lookup receipt before a read; returns exact result/snapshot/scope',
    () async {
      final f = await _Fixture.load();
      addTearDown(f.producer.dispose);
      expect(f.producer.receiptFor(f.snapshot, f.scope), isNull);
      expect(f.reads, 0);
      expect(f.clocks, 0);
      final result = await f.producer.read(f.scope, f.snapshot.range);
      expect(result, same(f.result));
      final receipt = f.producer.receiptFor(f.snapshot, f.scope)!;
      expect(receipt.snapshot, same(f.snapshot));
      expect(receipt.scope, same(f.scope));
      expect(receipt.complete, isTrue);
      expect(receipt.isCurrent(), isTrue);
      expect(f.reads, 1);
      expect(f.clocks, 1);
      final copy = (await _Fixture.load()).snapshot;
      expect(f.producer.receiptFor(copy, f.scope), isNull);
      expect(f.producer.receiptFor(f.snapshot, _Scope(f.scope.owner)), isNull);
      expect(f.producer.receiptFor(f.snapshot, f.scope), same(receipt));
    },
  );

  test(
    'clock runs after delegate AND completeness validation; lookup never restamps',
    () async {
      final f = await _Fixture.load(), gate = Completer<_Result>();
      addTearDown(f.producer.dispose);
      var validated = false;
      f.delegate = (_, _) => gate.future;
      f.proof = (r) {
        validated = true;
        f.now = DateTime.utc(2026, 12, 11, 2);
        return f.evidence(r);
      };
      f.clock = () {
        expect(validated, isTrue);
        return f.now;
      };
      final pending = f.producer.read(f.scope, f.snapshot.range);
      expect(f.clocks, 0);
      expect(f.producer.receiptFor(f.snapshot, f.scope), isNull);
      gate.complete(f.result);
      await pending;
      final receipt = f.producer.receiptFor(f.snapshot, f.scope)!;
      expect(receipt.observedAtUtc, DateTime.utc(2026, 12, 11, 2));
      f.now = DateTime.utc(2026, 12, 15);
      expect(f.producer.receiptFor(f.snapshot, f.scope), same(receipt));
      expect(receipt.observedAtUtc, DateTime.utc(2026, 12, 11, 2));
      expect(f.clocks, 1);
    },
  );

  for (final bad in ['scope null', 'scope false', 'scope throw']) {
    test('$bad prevents delegate read and stamp', () async {
      final f = await _Fixture.load();
      addTearDown(f.producer.dispose);
      if (bad == 'scope null') f.selected = null;
      if (bad == 'scope false') f.scope.current = false;
      if (bad == 'scope throw') {
        f.scopeCheck = (_) => throw StateError('closed');
      }
      await expectLater(
        f.producer.read(f.scope, f.snapshot.range),
        throwsStateError,
      );
      expect(f.reads, 0);
      expect(f.clocks, 0);
    });
  }

  for (final bad in [
    'result scope',
    'owner',
    'range',
    'evidence result',
    'evidence snapshot',
    'phases incomplete',
    'range incomplete',
    'phase count',
    'metric count',
    'photo count',
    'negative',
    'evidence false',
    'evidence throw',
  ]) {
    test('$bad cannot produce complete receipt', () async {
      final f = await _Fixture.load();
      addTearDown(f.producer.dispose);
      switch (bad) {
        case 'result scope':
          f.result = _Result(_Scope(f.scope.owner), f.snapshot);
        case 'owner':
          f.result = _Result(f.scope, (await _Fixture.load(5)).snapshot);
        case 'range':
          f.result = _Result(
            f.scope,
            ProgressSnapshot(
              ownerId: f.scope.owner,
              range: ProgressRange(
                ProgressDate.parse('2026-12-04'),
                ProgressDate.parse('2026-12-06'),
              ),
              revision: 'other-range',
              phases: [],
              metrics: [],
              photos: [],
            ),
          );
        case 'evidence result':
          f.proof = (r) => f.evidence(r, result: _Result(r.scope, r.snapshot));
        case 'evidence snapshot':
          final copy = (await _Fixture.load()).snapshot;
          f.proof = (r) => f.evidence(r, snapshot: copy);
        case 'phases incomplete':
          f.proof = (r) => f.evidence(r, phases: false);
        case 'range incomplete':
          f.proof = (r) => f.evidence(r, range: false);
        case 'phase count':
          f.proof = (r) => f.evidence(r, phaseCount: 2);
        case 'metric count':
          f.proof = (r) => f.evidence(r, metricCount: 3);
        case 'photo count':
          f.proof = (r) => f.evidence(r, photoCount: 3);
        case 'negative':
          f.proof = (r) => f.evidence(r, metricCount: -1);
        case 'evidence false':
          f.proof = (r) => f.evidence(r, current: () => false);
        case 'evidence throw':
          f.proof = (r) =>
              f.evidence(r, current: () => throw StateError('closed evidence'));
      }
      await expectLater(
        f.producer.read(f.scope, f.snapshot.range),
        throwsStateError,
      );
      expect(f.producer.receiptFor(f.snapshot, f.scope), isNull);
      expect(f.clocks, 0);
    });
  }

  for (final bad in ['local', 'throw', 'invalidate']) {
    test('clock $bad publishes no receipt', () async {
      final f = await _Fixture.load();
      addTearDown(f.producer.dispose);
      f.clock = () {
        if (bad == 'throw') throw StateError('clock unavailable');
        if (bad == 'invalidate') f.producer.invalidate();
        return bad == 'local' ? DateTime(2026, 12, 11) : f.now;
      };
      await expectLater(
        f.producer.read(f.scope, f.snapshot.range),
        throwsStateError,
      );
      expect(f.producer.receiptFor(f.snapshot, f.scope), isNull);
    });
  }

  for (final event in [
    'SDK scope',
    'SDK throw',
    'invalidate',
    'dispose',
    'same-owner new scope',
  ]) {
    test('$event while pending rejects late result', () async {
      final f = await _Fixture.load(), gate = Completer<_Result>();
      addTearDown(f.producer.dispose);
      f.delegate = (_, _) => gate.future;
      final pending = f.producer.read(f.scope, f.snapshot.range);
      final failed = expectLater(pending, throwsStateError);
      switch (event) {
        case 'SDK scope':
          f.scope.current = false;
        case 'SDK throw':
          f.scopeCheck = (_) => throw StateError('source closed');
        case 'invalidate':
          f.producer.invalidate();
        case 'dispose':
          f.producer.dispose();
        case 'same-owner new scope':
          f.selected = _Scope(f.scope.owner);
      }
      gate.complete(f.result);
      await failed;
      expect(f.producer.receiptFor(f.snapshot, f.scope), isNull);
      expect(f.clocks, 0);
    });
  }

  for (final fails in [false, true]) {
    test(
      'overlapping reads keep newest receipt after old ${fails ? 'error' : 'success'}',
      () async {
        final f = await _Fixture.load(), old = Completer<_Result>();
        addTearDown(f.producer.dispose);
        var call = 0;
        f.delegate = (_, _) =>
            ++call == 1 ? old.future : Future.value(f.result);
        final first = f.producer.read(f.scope, f.snapshot.range);
        final firstFails = expectLater(first, throwsStateError);
        await f.producer.read(f.scope, f.snapshot.range);
        final latest = f.producer.receiptFor(f.snapshot, f.scope)!;
        if (fails) {
          old.completeError(StateError('old failed'));
        } else {
          old.complete(f.result);
        }
        await firstFails;
        expect(f.producer.receiptFor(f.snapshot, f.scope), same(latest));
        expect(f.clocks, 1);
      },
    );
  }

  test(
    'new read clears receipt before await; failure never restores old receipt',
    () async {
      final f = await _Fixture.load(), gate = Completer<_Result>();
      addTearDown(f.producer.dispose);
      await f.producer.read(f.scope, f.snapshot.range);
      final old = f.producer.receiptFor(f.snapshot, f.scope)!;
      f.delegate = (_, _) => gate.future;
      final pending = f.producer.read(f.scope, f.snapshot.range);
      final failed = expectLater(pending, throwsStateError);
      expect(f.producer.receiptFor(f.snapshot, f.scope), isNull);
      expect(old.isCurrent(), isFalse);
      gate.completeError(StateError('failed reload'));
      await failed;
      expect(f.producer.receiptFor(f.snapshot, f.scope), isNull);
      expect(old.isCurrent(), isFalse);
    },
  );

  test(
    'SDK false/throw and evidence revoke latch; restoring flags cannot revive receipt',
    () async {
      final f = await _Fixture.load();
      addTearDown(f.producer.dispose);
      var proofCurrent = true;
      f.proof = (r) => f.evidence(r, current: () => proofCurrent);
      await f.producer.read(f.scope, f.snapshot.range);
      final receipt = f.producer.receiptFor(f.snapshot, f.scope)!;
      proofCurrent = false;
      expect(receipt.isCurrent(), isFalse);
      proofCurrent = true;
      expect(receipt.isCurrent(), isFalse);
      await f.producer.read(f.scope, f.snapshot.range);
      final second = f.producer.receiptFor(f.snapshot, f.scope)!;
      f.scopeCheck = (_) => throw StateError('SDK disposed');
      expect(second.isCurrent(), isFalse);
      f.scopeCheck = null;
      expect(second.isCurrent(), isFalse);
      expect(f.producer.receiptFor(f.snapshot, f.scope), isNull);
    },
  );

  test(
    'A→B→A with same original scope object cannot revive a prior receipt',
    () async {
      final f = await _Fixture.load(), b = await _Fixture.load(5);
      addTearDown(f.producer.dispose);
      await f.producer.read(f.scope, f.snapshot.range);
      final a = f.producer.receiptFor(f.snapshot, f.scope)!;
      f.producer.invalidate();
      f.selected = b.scope;
      f.result = b.result;
      f.proof = (r) => b.evidence(r);
      await f.producer.read(b.scope, b.snapshot.range);
      final rb = f.producer.receiptFor(b.snapshot, b.scope)!;
      f.producer.invalidate();
      f.selected = f.scope;
      f.result = _Result(f.scope, f.snapshot);
      f.proof = null;
      await f.producer.read(f.scope, f.snapshot.range);
      expect(a.isCurrent(), isFalse);
      expect(rb.isCurrent(), isFalse);
      expect(f.producer.receiptFor(f.snapshot, f.scope)!.isCurrent(), isTrue);
    },
  );

  test(
    'reentrant evidence current query cannot undo receipt revocation',
    () async {
      final f = await _Fixture.load();
      addTearDown(f.producer.dispose);
      ReviewProgressReadReceipt<_Scope>? receipt;
      var armed = false;
      bool? inner;
      f.proof = (r) => f.evidence(
        r,
        current: () {
          if (armed) inner = receipt!.isCurrent();
          return true;
        },
      );
      await f.producer.read(f.scope, f.snapshot.range);
      receipt = f.producer.receiptFor(f.snapshot, f.scope)!;
      armed = true;
      expect(receipt.isCurrent(), isFalse);
      expect(inner, isFalse);
      armed = false;
      expect(receipt.isCurrent(), isFalse);
    },
  );

  for (final stage in [1, 2]) {
    test(
      'SDK expires during evidence check $stage: reject before publishing',
      () async {
        final f = await _Fixture.load();
        addTearDown(f.producer.dispose);
        var checks = 0;
        f.proof = (r) => f.evidence(
          r,
          current: () {
            checks++;
            if (checks == stage) f.scope.current = false;
            return true; // Completeness evidence is valid, SDK scope has expired.
          },
        );
        await expectLater(
          f.producer.read(f.scope, f.snapshot.range),
          throwsStateError,
        );
        expect(f.producer.receiptFor(f.snapshot, f.scope), isNull);
        expect(f.clocks, stage == 1 ? 0 : 1);
      },
    );
  }

  for (final throwsNow in [false, true]) {
    test(
      'SDK expires during receipt lookup (throw=$throwsNow): null and latched',
      () async {
        final f = await _Fixture.load();
        addTearDown(f.producer.dispose);
        var expires = false;
        f.proof = (r) => f.evidence(
          r,
          current: () {
            if (expires) {
              if (throwsNow) {
                f.scopeCheck = (_) => throw StateError('SDK expired');
              } else {
                f.scope.current = false;
              }
            }
            return true;
          },
        );
        await f.producer.read(f.scope, f.snapshot.range);
        final old = f.producer.receiptFor(f.snapshot, f.scope)!;
        expires = true;
        expect(f.producer.receiptFor(f.snapshot, f.scope), isNull);
        expires = false;
        f.scope.current = true;
        f.scopeCheck = null;
        expect(old.isCurrent(), isFalse);
        expect(f.producer.receiptFor(f.snapshot, f.scope), isNull);
        expect(f.clocks, 1);
      },
    );
  }

  test('dispose rejects subsequent reads without calling delegate', () async {
    final f = await _Fixture.load();
    f.producer.dispose();
    await expectLater(
      f.producer.read(f.scope, f.snapshot.range),
      throwsStateError,
    );
    expect(f.reads, 0);
    expect(f.clocks, 0);
  });

  test('non-positive transport timeout is rejected', () async {
    final f = await _Fixture.load();
    f.timeout = Duration.zero;
    expect(() => f.producer, throwsArgumentError);
    expect(f.reads, 0);
  });

  test(
    'timeout and late completion never publish or stamp a receipt',
    () async {
      final f = await _Fixture.load(), gate = Completer<_Result>();
      f.timeout = const Duration(milliseconds: 1);
      f.delegate = (_, _) => gate.future;
      addTearDown(f.producer.dispose);
      await expectLater(
        f.producer.read(f.scope, f.snapshot.range),
        throwsA(isA<TimeoutException>()),
      );
      gate.complete(f.result);
      await Future<void>.delayed(Duration.zero);
      expect(f.producer.receiptFor(f.snapshot, f.scope), isNull);
      expect(f.clocks, 0);
    },
  );

  test(
    'Review refresh revokes old parent without re-reading or re-stamping M3 receipt',
    () async {
      final f = await _Fixture.load(), ports = _Ports(f);
      addTearDown(f.producer.dispose);
      await f.producer.read(f.scope, f.snapshot.range);
      final receipt = f.producer.receiptFor(f.snapshot, f.scope)!;
      final c = ReviewController(
        ModuleReviewSource(ports: ports, maxNutritionDays: 31),
      );
      final bridge = ReviewSessionPhaseBridge(c);
      ports.host = bridge;
      try {
        bridge.bindSession(
          ReviewHostSession(ownerId: f.scope.owner, isCurrent: () => true),
        );
        expect(await bridge.select(mock(0).selection), isTrue);
        final old = ports.last!;
        f.now = DateTime.utc(2026, 12, 15);
        expect(await bridge.select(mock(0).selection), isTrue);
        expect(old.isCurrent(), isFalse);
        expect(ports.last!.isCurrent(), isTrue);
        expect(f.producer.receiptFor(f.snapshot, f.scope), same(receipt));
        expect(c.progress.loadedAt, receipt.observedAtUtc);
        expect(f.reads, 1);
        expect(f.clocks, 1);
        // Raw session/source event must reach BOTH hosts, even when already ready.
        f.producer.invalidate();
        bridge.bindSession(null);
        expect(c.progress.value, isNull);
        expect(receipt.isCurrent(), isFalse);
        expect(ports.last!.isCurrent(), isFalse);
      } finally {
        bridge.dispose();
        c.dispose();
      }
    },
  );

  for (var i = 0; i < 6; i++) {
    test(
      'R0${i + 1}: produced receipt → projection → adapter keeps all expected',
      () async {
        final f = await _Fixture.load(i);
        addTearDown(f.producer.dispose);
        await f.producer.read(
          f.scope,
          f.snapshot.range,
        ); // M3 read precedes Review request.
        final c = ReviewController(
          ModuleReviewSource(ports: _Ports(f), maxNutritionDays: 31),
        );
        try {
          await c.select(mock(i).selection);
          final n = c.nutrition.value!,
              w = c.workout.value!,
              p = c.progress.value!;
          final actual = {
            'selected_days': c.selection!.selectedDays,
            'nutrition_logged_days': n.loggedDays,
            'nutrition_totals': n.totals.toJson(),
            'nutrition_average_logged_days': n.averageDisplay,
            'adherence': n.adherence,
            'workout_sessions': w.sessionCount,
            'working_sets': w.workingSets,
            'external_volume_hundredths': w.externalVolumeHundredths,
            'range_PR': w.perExercise.isEmpty
                ? null
                : {
                    'load_hundredths':
                        w.perExercise.values.single.best.set.load?.hundredths,
                    'reps': w.perExercise.values.single.best.set.reps,
                  },
            'weight_delta_hundredths': p.comparison?.weightDelta,
            'waist_delta_hundredths': p.comparison?.waistDelta,
            'photo_pair': p.photos.map((v) => v.id).toList(),
          };
          final expected = Map<String, dynamic>.from(
            fixtures()[i]['expected'] as Map,
          )..remove('late_A_callback');
          expect(actual, expected);
          expect(c.progress.loadedAt, f.now);
          expect(f.reads, 1);
          expect(f.clocks, 1);
        } finally {
          c.dispose();
        }
      },
    );
  }
}
