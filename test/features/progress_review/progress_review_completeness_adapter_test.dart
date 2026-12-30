import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/application/review_session_phase_bridge.dart';
import 'package:noura/features/progress_review/data/module_review_source.dart';
import 'package:noura/features/progress_review/data/progress_review_capture.dart';
import 'package:noura/features/progress_review/data/progress_review_completeness_adapter.dart';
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
  late final _Result result;
  _Scope? selected;
  bool leaseCurrent = true;
  bool Function()? leaseCheck;
  bool Function(_Scope)? sdkCheck;
  int checks = 0, reads = 0, clocks = 0;
  ReviewProgressCompletenessWitness<_Scope, _Result>? sourceWitness;
  final observation = DateTime.utc(2026, 12, 11, 7);

  ReviewProgressCompletenessWitness<_Scope, _Result> witness({
    _Result? result,
    ProgressSnapshot? snapshot,
    _Scope? scope,
    String? owner,
    ProgressRange? range,
    String? revision,
    bool phases = true,
    bool rangeComplete = true,
    int? phaseCount,
    int? metricCount,
    int? photoCount,
  }) {
    // Independent synthetic source counters for R01–R06; no production claim.
    final counts = index == 5
        ? [0, 0, 0]
        : index == 3
        ? [1, 1, 1]
        : [1, 2, 2];
    return ReviewProgressCompletenessWitness(
      result: result ?? this.result,
      snapshot: snapshot ?? this.snapshot,
      scope: scope ?? this.scope,
      ownerId: owner ?? this.snapshot.ownerId,
      range: range ?? this.snapshot.range,
      revision: revision ?? this.snapshot.revision,
      allOwnerPhases: phases,
      rangeComplete: rangeComplete,
      phaseCount: phaseCount ?? counts[0],
      metricCount: metricCount ?? counts[1],
      photoCount: photoCount ?? counts[2],
      isCurrent: () {
        checks++;
        return leaseCheck?.call() ?? leaseCurrent;
      },
    );
  }

  ReviewProgressReadCompleteness<_Result> adapt([
    ReviewProgressCompletenessWitness<_Scope, _Result>? w,
  ]) => adaptReviewProgressCompleteness<_Scope, _Result>(
    result: result,
    witness: w ?? sourceWitness ?? witness(),
    currentScope: () => selected,
    scopeOf: (r) => r.scope,
    snapshotOf: (r) => r.snapshot,
    ownerOf: (s) => s.owner,
    scopeIsCurrent: (s) => sdkCheck?.call(s) ?? s.current,
  );

  late final producer = ReviewProgressReceiptProducer<_Scope, _Result>(
    delegateRead: (_, _) async {
      reads++;
      return result;
    },
    currentScope: () => selected,
    scopeOf: (r) => r.scope,
    snapshotOf: (r) => r.snapshot,
    ownerOf: (s) => s.owner,
    scopeIsCurrent: (s) => sdkCheck?.call(s) ?? s.current,
    completenessOf: (_) => adapt(),
    observationClock: () {
      clocks++;
      return observation;
    },
  );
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
    final f = fixture;
    final receipt = f.producer.receiptFor(f.snapshot, f.scope);
    if (receipt == null) throw StateError('No verified evidence receipt');
    return last = captureReviewProgressProjection<_Result, _Scope>(
      lease: parent,
      currentState: () => f.result,
      currentScope: () => f.selected,
      snapshotOf: (r) => r.snapshot,
      isReadableState: (_) => true,
      ownerOf: (s) => s.owner,
      scopeIsCurrent: (s) => s.current,
      receipt: receipt,
      captureProjection: (state, scope) => ReviewProgressProjectionBinding(
        state: state,
        scope: scope,
        read: () => fixtureProjection(state.snapshot),
        isCurrent: () =>
            identical(state, f.result) &&
            identical(scope, f.selected) &&
            scope.current,
      ),
    );
  }
}

void main() {
  test(
    'adapter maps independent source metadata without reading or stamping',
    () async {
      final f = await _Fixture.load(), e = f.adapt();
      expect(e.result, same(f.result));
      expect(e.snapshot, same(f.snapshot));
      expect(e.phaseCount, 1);
      expect(e.metricCount, 2);
      expect(e.photoCount, 2);
      expect(e.allOwnerPhases, isTrue);
      expect(e.rangeComplete, isTrue);
      expect(e.isCurrent(), isTrue);
      expect(f.reads, 0);
      expect(f.clocks, 0);
      e.requireCompleteRead(f.result, f.snapshot);
    },
  );

  for (final bad in [
    'result identity',
    'snapshot identity',
    'scope identity',
    'owner',
    'range',
    'revision',
    'all phases',
    'whole range',
    'phase under',
    'phase over',
    'metric under',
    'metric over',
    'photo under',
    'photo over',
    'negative phases',
    'negative metrics',
    'negative photos',
  ]) {
    test('reject $bad source witness, no self-complete fallback', () async {
      final f = await _Fixture.load();
      late ReviewProgressCompletenessWitness<_Scope, _Result> w;
      switch (bad) {
        case 'result identity':
          w = f.witness(result: _Result(f.scope, f.snapshot));
        case 'snapshot identity':
          w = f.witness(snapshot: (await _Fixture.load()).snapshot);
        case 'scope identity':
          w = f.witness(scope: _Scope(f.scope.owner));
        case 'owner':
          w = f.witness(owner: 'other-owner');
        case 'range':
          w = f.witness(
            range: ProgressRange(
              ProgressDate.parse('2026-12-04'),
              ProgressDate.parse('2026-12-06'),
            ),
          );
        case 'revision':
          w = f.witness(revision: 'other-read-revision');
        case 'all phases':
          w = f.witness(phases: false);
        case 'whole range':
          w = f.witness(rangeComplete: false);
        case 'phase under':
          w = f.witness(phaseCount: 0);
        case 'phase over':
          w = f.witness(phaseCount: 2);
        case 'metric under':
          w = f.witness(metricCount: 1);
        case 'metric over':
          w = f.witness(metricCount: 3);
        case 'photo under':
          w = f.witness(photoCount: 1);
        case 'photo over':
          w = f.witness(photoCount: 3);
        case 'negative phases':
          w = f.witness(phaseCount: -1);
        case 'negative metrics':
          w = f.witness(metricCount: -1);
        case 'negative photos':
          w = f.witness(photoCount: -1);
      }
      expect(() => f.adapt(w), throwsStateError);
      expect(f.checks, 0);
      expect(f.reads, 0);
      expect(f.clocks, 0);
    });
  }

  for (final bad in [
    'scope null',
    'same-owner replacement',
    'SDK false',
    'SDK throw',
    'lease false',
    'lease throw',
  ]) {
    test('$bad refuses initial adapter binding', () async {
      final f = await _Fixture.load();
      switch (bad) {
        case 'scope null':
          f.selected = null;
        case 'same-owner replacement':
          f.selected = _Scope(f.scope.owner);
        case 'SDK false':
          f.scope.current = false;
        case 'SDK throw':
          f.sdkCheck = (_) => throw StateError('SDK disposed');
        case 'lease false':
          f.leaseCurrent = false;
        case 'lease throw':
          f.leaseCheck = () => throw StateError('read lease revoked');
      }
      expect(f.adapt, throwsStateError);
      expect(f.reads, 0);
      expect(f.clocks, 0);
    });
  }

  for (final event in ['scope', 'SDK', 'lease']) {
    test('$event A→B→A cannot revive observed revoked evidence', () async {
      final f = await _Fixture.load(), e = f.adapt();
      if (event == 'scope') f.selected = _Scope(f.scope.owner);
      if (event == 'SDK') f.scope.current = false;
      if (event == 'lease') f.leaseCurrent = false;
      expect(e.isCurrent(), isFalse);
      f.selected = f.scope;
      f.scope.current = true;
      f.leaseCurrent = true;
      expect(e.isCurrent(), isFalse);
    });
  }

  for (final throwsNow in [false, true]) {
    test(
      'SDK expires during witness check (throw=$throwsNow), evidence stays revoked',
      () async {
        final f = await _Fixture.load(), e = f.adapt();
        f.leaseCheck = () {
          if (throwsNow) {
            f.sdkCheck = (_) => throw StateError('SDK expired');
          } else {
            f.scope.current = false;
          }
          return true;
        };
        expect(e.isCurrent(), isFalse);
        f.leaseCheck = null;
        f.sdkCheck = null;
        f.scope.current = true;
        expect(e.isCurrent(), isFalse);
      },
    );
  }

  test(
    'scope changes while witness is checked, no evidence returned',
    () async {
      final f = await _Fixture.load();
      f.leaseCheck = () {
        f.selected = _Scope(f.scope.owner);
        return true;
      };
      expect(f.adapt, throwsStateError);
    },
  );

  test(
    'nested current checks fail closed without reading or stamping',
    () async {
      final f = await _Fixture.load(), e = f.adapt();
      bool? inner;
      f.leaseCheck = () {
        inner = e.isCurrent();
        return true;
      };
      expect(e.isCurrent(), isFalse);
      expect(inner, isFalse);
      f.leaseCheck = null;
      expect(e.isCurrent(), isFalse);
      expect(f.reads, 0);
      expect(f.clocks, 0);
    },
  );

  test(
    'all-owner phase count includes phase outside selected metric/photo range',
    () async {
      final f = await _Fixture.load();
      final outside = ProgressGoalPhase(
        id: 'outside-phase',
        ownerId: f.scope.owner,
        range: ProgressRange(
          ProgressDate.parse('2026-12-10'),
          ProgressDate.parse('2026-12-12'),
        ),
        name: 'Synthetic outside phase',
        objective: 'Metadata coverage',
        version: 1,
      );
      final s = ProgressSnapshot(
        ownerId: f.scope.owner,
        range: f.snapshot.range,
        revision: 'two-phases',
        phases: [...f.snapshot.phases, outside],
        metrics: f.snapshot.metrics,
        photos: f.snapshot.photos,
      );
      final r = _Result(f.scope, s);
      final w = ReviewProgressCompletenessWitness(
        result: r,
        snapshot: s,
        scope: f.scope,
        ownerId: f.scope.owner,
        range: s.range,
        revision: s.revision,
        allOwnerPhases: true,
        rangeComplete: true,
        phaseCount: 2,
        metricCount: 2,
        photoCount: 2,
        isCurrent: () => true,
      );
      final e = adaptReviewProgressCompleteness<_Scope, _Result>(
        result: r,
        witness: w,
        currentScope: () => f.scope,
        scopeOf: (r) => r.scope,
        snapshotOf: (r) => r.snapshot,
        ownerOf: (s) => s.owner,
        scopeIsCurrent: (s) => s.current,
      );
      expect(e.phaseCount, 2);
      expect(e.snapshot.phases, contains(outside));
    },
  );

  test(
    'missing source coverage fails before receipt clock and masks only Progress',
    () async {
      final f = await _Fixture.load();
      addTearDown(f.producer.dispose);
      f.sourceWitness = f.witness(rangeComplete: false);
      await expectLater(
        f.producer.read(f.scope, f.snapshot.range),
        throwsStateError,
      );
      expect(f.producer.receiptFor(f.snapshot, f.scope), isNull);
      expect(f.reads, 1);
      expect(f.clocks, 0);
      final c = ReviewController(
        ModuleReviewSource(ports: _Ports(f), maxNutritionDays: 31),
      );
      try {
        await c.select(mock(0).selection);
        expect(c.progress.status, ReviewStatus.unavailable);
        expect(c.progress.value, isNull);
        expect(c.nutrition.status, ReviewStatus.ready);
        expect(c.workout.status, ReviewStatus.ready);
      } finally {
        c.dispose();
      }
    },
  );

  test(
    'equal total count cannot hide per-list source count mismatches',
    () async {
      final f = await _Fixture.load();
      // Payload is 1 phase + 2 metrics + 2 photos = 5, but categories differ.
      final w = f.witness(phaseCount: 3, metricCount: 0, photoCount: 2);
      expect(w.phaseCount + w.metricCount + w.photoCount, 5);
      expect(() => f.adapt(w), throwsStateError);
      expect(f.checks, 0);
      expect(f.reads, 0);
      expect(f.clocks, 0);
    },
  );

  test(
    'SDK scope owner must match source witness even when object tags match',
    () async {
      final f = await _Fixture.load();
      expect(
        () => adaptReviewProgressCompleteness<_Scope, _Result>(
          result: f.result,
          witness: f.witness(),
          currentScope: () => f.scope,
          scopeOf: (r) => r.scope,
          snapshotOf: (r) => r.snapshot,
          ownerOf: (_) => 'other-sdk-owner',
          scopeIsCurrent: (s) => s.current,
        ),
        throwsStateError,
      );
      expect(f.checks, 0);
    },
  );

  for (final accessor in ['result scope', 'result snapshot']) {
    test(
      '$accessor drift after adaptation cannot revive evidence when restored',
      () async {
        final f = await _Fixture.load(), copy = await _Fixture.load();
        var sourceScope = f.scope;
        var sourceSnapshot = f.snapshot;
        final e = adaptReviewProgressCompleteness<_Scope, _Result>(
          result: f.result,
          witness: f.witness(),
          currentScope: () => f.selected,
          scopeOf: (_) => sourceScope,
          snapshotOf: (_) => sourceSnapshot,
          ownerOf: (s) => s.owner,
          scopeIsCurrent: (s) => s.current,
        );
        if (accessor == 'result scope') {
          sourceScope = _Scope(f.scope.owner);
        } else {
          sourceSnapshot = copy.snapshot;
        }
        expect(e.isCurrent(), isFalse);
        sourceScope = f.scope;
        sourceSnapshot = f.snapshot;
        expect(e.isCurrent(), isFalse);
        expect(f.reads, 0);
        expect(f.clocks, 0);
      },
    );
  }

  test(
    'read lease throwing after evidence issue permanently revokes that evidence',
    () async {
      final f = await _Fixture.load(), e = f.adapt();
      f.leaseCheck = () => throw StateError('read lease disposed');
      expect(e.isCurrent(), isFalse);
      f.leaseCheck = null;
      expect(e.isCurrent(), isFalse);
    },
  );

  test(
    'read lease revoked after receipt prevents Progress publication and restamping',
    () async {
      final f = await _Fixture.load();
      addTearDown(f.producer.dispose);
      await f.producer.read(f.scope, f.snapshot.range);
      final receipt = f.producer.receiptFor(f.snapshot, f.scope)!;
      f.leaseCurrent = false;
      final c = ReviewController(
        ModuleReviewSource(ports: _Ports(f), maxNutritionDays: 31),
      );
      try {
        await c.select(mock(0).selection);
        expect(c.progress.status, ReviewStatus.unavailable);
        expect(c.progress.value, isNull);
        expect(c.nutrition.status, ReviewStatus.ready);
        expect(c.workout.status, ReviewStatus.ready);
        f.leaseCurrent = true;
        expect(receipt.isCurrent(), isFalse);
        expect(f.producer.receiptFor(f.snapshot, f.scope), isNull);
        expect(f.reads, 1);
        expect(f.clocks, 1);
      } finally {
        c.dispose();
      }
    },
  );

  test(
    'Review refresh preserves source evidence receipt but replaces parent lease',
    () async {
      final f = await _Fixture.load(), ports = _Ports(f);
      addTearDown(f.producer.dispose);
      await f.producer.read(f.scope, f.snapshot.range);
      final receipt = f.producer.receiptFor(f.snapshot, f.scope)!;
      final c = ReviewController(
        ModuleReviewSource(ports: ports, maxNutritionDays: 31),
      );
      final host = ReviewSessionPhaseBridge(c);
      ports.host = host;
      try {
        host.bindSession(
          ReviewHostSession(
            ownerId: f.scope.owner,
            isCurrent: () => f.scope.current,
          ),
        );
        expect(await host.select(mock(0).selection), isTrue);
        final old = ports.last!;
        expect(await host.select(mock(0).selection), isTrue);
        expect(old.isCurrent(), isFalse);
        expect(ports.last!.isCurrent(), isTrue);
        expect(f.producer.receiptFor(f.snapshot, f.scope), same(receipt));
        expect(c.progress.loadedAt, f.observation);
        expect(f.reads, 1);
        expect(f.clocks, 1);
        f.scope.current = false;
        f.producer.invalidate();
        host.bindSession(null);
        expect(c.progress.value, isNull);
        expect(receipt.isCurrent(), isFalse);
        expect(ports.last!.isCurrent(), isFalse);
      } finally {
        host.dispose();
        c.dispose();
      }
    },
  );

  for (var i = 0; i < 6; i++) {
    test(
      'R0${i + 1}: evidence adapter → receipt → projection → Review, all expected',
      () async {
        final f = await _Fixture.load(i);
        addTearDown(f.producer.dispose);
        await f.producer.read(f.scope, f.snapshot.range);
        final receipt = f.producer.receiptFor(f.snapshot, f.scope)!;
        expect(receipt.snapshot, same(f.snapshot));
        expect(receipt.scope, same(f.scope));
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
          expect(c.progress.loadedAt, f.observation);
          expect(f.reads, 1);
          expect(f.clocks, 1);
        } finally {
          c.dispose();
        }
      },
    );
  }
}
