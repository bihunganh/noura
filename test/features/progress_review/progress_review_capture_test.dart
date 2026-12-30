import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/application/review_session_phase_bridge.dart';
import 'package:noura/features/progress_review/data/module_review_source.dart';
import 'package:noura/features/progress_review/data/progress_review_capture.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'module_adapter_fixtures.dart';
import 'review_test_support.dart';

// Host boundary doubles only. No M3 controller/projection implementation copy.
class _State {
  _State(this.snapshot, {this.readable = true});
  final ProgressSnapshot? snapshot;
  final bool readable;
}

class _Scope {
  _Scope(this.owner);
  final String owner;
  bool current = true;
}

class _Fixture {
  _Fixture(this.index, this.snapshot) {
    request = ReviewRequest(mock(index).selection);
    state = _State(snapshot);
    scope = _Scope(snapshot.ownerId);
    receiptScope = scope!;
    receiptSnapshot = snapshot;
    parent = ReviewModuleLease(
      request: request,
      owner: snapshot.ownerId,
      isCurrent: () => parentCurrent,
    );
  }
  static Future<_Fixture> load(int i) async {
    final r = ReviewRequest(mock(i).selection);
    return _Fixture(i, (await mock(i).progress(r)).value);
  }

  final int index;
  final ProgressSnapshot snapshot;
  late final ReviewRequest request;
  late final ReviewModuleLease parent;
  late _State state;
  _Scope? scope;
  late _Scope receiptScope;
  late ProgressSnapshot receiptSnapshot;
  DateTime observedAt = DateTime.utc(2026, 12, 8);
  bool parentCurrent = true,
      complete = true,
      receiptCurrent = true,
      projectionCurrent = true;
  int captures = 0, reads = 0;
  bool Function()? receiptCheck, projectionCheck;
  void Function()? duringCapture, duringRead;
  _State? projectionState;
  _Scope? projectionScope;
  Map<String, Object?> Function(Map<String, Object?>)? alterWire;

  ReviewProgressLease capture({ReviewModuleLease? lease}) =>
      captureReviewProgressProjection<_State, _Scope>(
        lease: lease ?? parent,
        currentState: () => state,
        currentScope: () => scope,
        snapshotOf: (s) => s.snapshot,
        isReadableState: (s) => s.readable,
        ownerOf: (s) => s.owner,
        scopeIsCurrent: (s) => s.current,
        receipt: ReviewProgressReadReceipt(
          scope: receiptScope,
          snapshot: receiptSnapshot,
          observedAtUtc: observedAt,
          complete: complete,
          isCurrent: () => receiptCheck?.call() ?? receiptCurrent,
        ),
        captureProjection: (s, g) {
          captures++;
          duringCapture?.call();
          return ReviewProgressProjectionBinding(
            state: projectionState ?? s,
            scope: projectionScope ?? g,
            isCurrent: () => projectionCheck?.call() ?? projectionCurrent,
            read: () {
              reads++;
              duringRead?.call();
              final wire = FixtureModulePorts(
                index,
              ).fixtureProjection(snapshot);
              return alterWire?.call(wire) ?? wire;
            },
          );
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
    ReviewModuleLease lease,
  ) async => last = fixture.capture(lease: lease);
}

void main() {
  test(
    'factory preserves exact parent/snapshot and read observation, does not rebuild projection',
    () async {
      final f = await _Fixture.load(0), c = f.capture();
      expect(c.lease, same(f.parent));
      expect(c.snapshot, same(f.snapshot));
      expect(c.loadedAt, same(f.observedAt));
      expect(c.complete, isTrue);
      expect(c.isCurrent(), isTrue);
      expect(f.captures, 1);
      expect(f.reads, 0);
      expect(c.readProjection()['revision'], f.snapshot.revision);
      expect(f.reads, 1);
    },
  );

  for (final bad in [
    'locked/loading/failed',
    'snapshot null',
    'scope null',
    'scope owner',
    'snapshot owner',
    'range',
    'receipt scope',
    'receipt snapshot',
    'incomplete',
    'local time',
  ]) {
    test('reject $bad before acquiring projection', () async {
      final f = await _Fixture.load(0);
      switch (bad) {
        case 'locked/loading/failed':
          f.state = _State(f.snapshot, readable: false);
        case 'snapshot null':
          f.state = _State(null);
        case 'scope null':
          f.scope = null;
        case 'scope owner':
          f.scope = _Scope('other-owner');
        case 'snapshot owner':
          f.state = _State((await _Fixture.load(5)).snapshot);
          f.receiptSnapshot = f.state.snapshot!;
        case 'range':
          f.state = _State(
            ProgressSnapshot(
              ownerId: f.snapshot.ownerId,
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
          f.receiptSnapshot = f.state.snapshot!;
        case 'receipt scope':
          f.receiptScope = _Scope(f.snapshot.ownerId);
        case 'receipt snapshot':
          f.receiptSnapshot = (await _Fixture.load(0)).snapshot;
        case 'incomplete':
          f.complete = false;
        case 'local time':
          f.observedAt = DateTime(2026, 12, 8);
      }
      expect(f.capture, throwsStateError);
      expect(f.captures, 0);
      expect(f.reads, 0);
    });
  }

  for (final part in ['state', 'scope']) {
    test(
      'projection tagged with another $part even if values match is rejected',
      () async {
        final f = await _Fixture.load(0);
        if (part == 'state') {
          f.projectionState = _State(f.snapshot);
        } else {
          f.projectionScope = _Scope(f.snapshot.ownerId);
        }
        expect(f.capture, throwsStateError);
        expect(f.reads, 0);
      },
    );
    test(
      '$part changes during projection capture: no lease returned',
      () async {
        final f = await _Fixture.load(0);
        f.duringCapture = () {
          if (part == 'state') {
            f.state = _State(f.snapshot);
          } else {
            f.scope = _Scope(f.snapshot.ownerId);
          }
        };
        expect(f.capture, throwsStateError);
      },
    );
    test(
      '$part A→B→A after capture never revives observed revoked binding',
      () async {
        final f = await _Fixture.load(0),
            oldState = f.state,
            oldScope = f.scope;
        final c = f.capture();
        if (part == 'state') {
          f.state = _State(f.snapshot);
        } else {
          f.scope = _Scope(f.snapshot.ownerId);
        }
        expect(c.isCurrent(), isFalse);
        f.state = oldState;
        f.scope = oldScope;
        expect(c.isCurrent(), isFalse);
        expect(c.readProjection, throwsStateError);
        expect(f.reads, 0);
      },
    );
    test(
      '$part changes during read: discard wire and latch revocation',
      () async {
        final f = await _Fixture.load(0),
            oldState = f.state,
            oldScope = f.scope;
        final c = f.capture();
        f.duringRead = () {
          if (part == 'state') {
            f.state = _State(f.snapshot);
          } else {
            f.scope = _Scope(f.snapshot.ownerId);
          }
        };
        expect(c.readProjection, throwsStateError);
        f.state = oldState;
        f.scope = oldScope;
        expect(c.isCurrent(), isFalse);
        expect(f.reads, 1);
      },
    );
  }

  for (final part in ['parent', 'SDK scope', 'receipt', 'projection']) {
    test('$part revoke and restore does not revive old capture', () async {
      final f = await _Fixture.load(0), c = f.capture();
      switch (part) {
        case 'parent':
          f.parentCurrent = false;
        case 'SDK scope':
          f.scope!.current = false;
        case 'receipt':
          f.receiptCurrent = false;
        case 'projection':
          f.projectionCurrent = false;
      }
      expect(c.isCurrent(), isFalse);
      f.parentCurrent = true;
      f.scope!.current = true;
      f.receiptCurrent = true;
      f.projectionCurrent = true;
      expect(c.isCurrent(), isFalse);
      expect(c.readProjection, throwsStateError);
    });
  }

  for (final part in ['receipt', 'projection', 'read']) {
    test('$part callback throw fails closed', () async {
      final f = await _Fixture.load(0), c = f.capture();
      bool fail() => throw StateError('synthetic closed source');
      if (part == 'receipt') {
        f.receiptCheck = fail;
      } else if (part == 'projection') {
        f.projectionCheck = fail;
      } else {
        f.duringRead = fail;
      }
      expect(c.readProjection, throwsStateError);
      f.receiptCheck = null;
      f.projectionCheck = null;
      f.duringRead = null;
      expect(c.isCurrent(), isFalse);
    });
  }

  for (final callback in ['receipt', 'projection', 'parent']) {
    test(
      'reentrant $callback validation cannot override a revoked inner check',
      () async {
        final f = await _Fixture.load(0);
        var armed = false, inside = false;
        ReviewProgressLease? capture;
        bool check() {
          if (armed && !inside) {
            inside = true;
            f.scope!.current = false;
            expect(capture!.isCurrent(), isFalse);
            f.scope!.current = true;
            inside = false;
          }
          return true;
        }

        if (callback == 'receipt') f.receiptCheck = check;
        if (callback == 'projection') f.projectionCheck = check;
        final parent = callback == 'parent'
            ? ReviewModuleLease(
                request: f.request,
                owner: f.snapshot.ownerId,
                isCurrent: check,
              )
            : f.parent;
        capture = f.capture(lease: parent);
        armed = true;
        expect(capture.isCurrent(), isFalse);
        armed = false;
        expect(capture.isCurrent(), isFalse);
        expect(capture.readProjection, throwsStateError);
        expect(f.reads, 0);
      },
    );
  }

  test(
    'reentrant validation is bounded before invoking callback recursively',
    () async {
      final f = await _Fixture.load(0), c = f.capture();
      var calls = 0;
      f.projectionCheck = () {
        calls++;
        // Bound the pre-fix reproduction so it cannot overflow the test stack.
        return calls < 4 && c.isCurrent();
      };
      expect(c.isCurrent(), isFalse);
      expect(calls, 1);
      expect(c.readProjection, throwsStateError);
      expect(f.reads, 0);
    },
  );

  test(
    'reentrant read during a current check never invokes projection read',
    () async {
      final f = await _Fixture.load(0), c = f.capture();
      f.projectionCheck = () {
        expect(c.readProjection, throwsStateError);
        return true;
      };
      expect(c.isCurrent(), isFalse);
      f.projectionCheck = null;
      expect(c.isCurrent(), isFalse);
      expect(f.reads, 0);
    },
  );

  test(
    'reentrant projection read is bounded and cannot publish a nested wire',
    () async {
      final f = await _Fixture.load(0), c = f.capture();
      f.duringRead = () {
        // Limit only the pre-fix reproduction; production must stop at one read.
        if (f.reads < 4) c.readProjection();
      };
      expect(c.readProjection, throwsStateError);
      expect(f.reads, 1);
      f.duringRead = null;
      expect(c.isCurrent(), isFalse);
    },
  );

  test(
    'module adapter masks reentrant Progress while keeping ready siblings',
    () async {
      final f = await _Fixture.load(0), ports = _Ports(f);
      var inside = false;
      f.projectionCheck = () {
        final c = ports.last;
        if (c != null && !inside) {
          inside = true;
          f.scope!.current = false;
          expect(c.isCurrent(), isFalse);
          f.scope!.current = true;
          inside = false;
        }
        return true;
      };
      final c = ReviewController(
        ModuleReviewSource(ports: ports, maxNutritionDays: 31),
      );
      try {
        await c.select(mock(0).selection);
        expect(c.progress.status, ReviewStatus.unavailable);
        expect(c.progress.value, isNull);
        expect(c.nutrition.status, ReviewStatus.ready);
        expect(c.workout.status, ReviewStatus.ready);
        expect(f.reads, 0);
        expect(ports.last!.isCurrent(), isFalse);
      } finally {
        c.dispose();
      }
    },
  );

  for (final bad in ['revision', 'phase', 'comparison', 'private_url']) {
    test(
      'module adapter rejects $bad in public projection while siblings remain ready',
      () async {
        final f = await _Fixture.load(0);
        f.alterWire = (wire) {
          switch (bad) {
            case 'revision':
              wire['revision'] = 'other-revision';
            case 'phase':
              (wire['selection'] as Map)['phase_version'] = 99;
            case 'comparison':
              (wire['comparison'] as Map)['weight_delta_hundredths_kg'] = 99;
            case 'private_url':
              wire['private_url'] = 'synthetic-forbidden-field';
          }
          return wire;
        };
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
  }

  test(
    'Review host A→B→A revokes M3 capture even if same M3 state/scope references return',
    () async {
      final f = await _Fixture.load(0), ports = _Ports(f);
      final c = ReviewController(
        ModuleReviewSource(ports: ports, maxNutritionDays: 31),
      );
      final bridge = ReviewSessionPhaseBridge(c);
      ports.host = bridge;
      final a = ReviewHostSession(
        ownerId: f.snapshot.ownerId,
        isCurrent: () => true,
      );
      try {
        bridge.bindSession(a);
        expect(await bridge.select(mock(0).selection), isTrue);
        final old = ports.last!;
        bridge.bindSession(
          ReviewHostSession(
            ownerId: input(5)['owner'] as String,
            isCurrent: () => true,
          ),
        );
        expect(c.progress.value, isNull);
        bridge.bindSession(a);
        expect(await bridge.select(mock(0).selection), isTrue);
        expect(old.isCurrent(), isFalse);
        expect(old.readProjection, throwsStateError);
        expect(ports.last!.isCurrent(), isTrue);
        expect(c.progress.status, ReviewStatus.ready);
      } finally {
        bridge.dispose();
        c.dispose();
      }
    },
  );

  for (var i = 0; i < 6; i++) {
    test(
      'R0${i + 1} uses new M3 bridge and keeps all v00 expected fields',
      () async {
        final f = await _Fixture.load(i), ports = _Ports(f);
        final c = ReviewController(
          ModuleReviewSource(ports: ports, maxNutritionDays: 31),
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
          expect(
            c.progress.status,
            i == 5 ? ReviewStatus.empty : ReviewStatus.ready,
          );
          expect(ports.last!.snapshot, same(f.snapshot));
          expect(ports.last!.loadedAt, f.observedAt);
        } finally {
          c.dispose();
        }
      },
    );
  }
}
