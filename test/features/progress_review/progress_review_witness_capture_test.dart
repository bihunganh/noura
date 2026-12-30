import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/data/module_review_source.dart';
import 'package:noura/features/progress_review/data/progress_review_capture.dart';
import 'package:noura/features/progress_review/data/progress_review_completeness_adapter.dart';
import 'package:noura/features/progress_review/data/progress_review_receipt_producer.dart';
import 'package:noura/features/progress_review/data/progress_review_witness_capture.dart';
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
    final counts = index == 5
        ? [0, 0, 0]
        : index == 3
        ? [1, 1, 1]
        : [1, 2, 2];
    response = {
      'protocol': 'noura-progress-api-v1',
      'action': 'read',
      'owner_id': scope.owner,
      'request_nonce': nonce,
      'body': <String, Object?>{
        'context': null,
        'snapshot': {
          'from': snapshot.range.start.value, 'to': snapshot.range.end.value,
          'revision': snapshot.revision,
          // Source fixture rows + decoder double, NOT a real M3 wire row test.
          'phases': List.generate(counts[0], (i) => {'fixture_row': i}),
          'metrics': List.generate(counts[1], (i) => {'fixture_row': i}),
          'photos': List.generate(counts[2], (i) => {'fixture_row': i}),
        },
      },
    };
  }
  static Future<_Fixture> load([int i = 0]) async {
    final r = ReviewRequest(mock(i).selection);
    return _Fixture(i, (await mock(i).progress(r)).value);
  }

  static const nonce = '00000000-0000-4000-8000-000000000001';
  final int index;
  final ProgressSnapshot snapshot;
  late final _Scope scope;
  _Scope? selected;
  late Map<String, Object?> response;
  Map<String, Object?> get wire =>
      (response['body'] as Map)['snapshot'] as Map<String, Object?>;
  bool lease = true;
  bool Function()? leaseCheck;
  bool Function(_Scope)? sdkCheck;
  _Scope Function(_Result)? resultScopeOf;
  ProgressSnapshot Function(_Result)? resultSnapshotOf;
  ProgressSnapshot Function(Object?, String, ProgressRange)? decoder;
  int decodes = 0, reads = 0, clocks = 0;
  final observation = DateTime.utc(2026, 12, 11, 9);
  ReviewProgressWitnessCapture<_Scope, _Result>? frame;
  ReviewProgressCompletenessWitness<_Scope, _Result>? witness;
  _Result? result;

  ReviewProgressWitnessCapture<_Scope, _Result> capture({
    Object? raw,
    String? expectedNonce,
  }) => captureReviewProgressReadBoundary<_Scope, _Result>(
    verifiedResponse: raw ?? response,
    requestNonce: expectedNonce ?? nonce,
    scope: scope,
    range: snapshot.range,
    currentScope: () => selected,
    ownerOf: (s) => s.owner,
    scopeIsCurrent: (s) => sdkCheck?.call(s) ?? s.current,
    readLeaseIsCurrent: () => leaseCheck?.call() ?? lease,
    decodeSnapshot: (raw, owner, range) {
      decodes++;
      return decoder?.call(raw, owner, range) ?? snapshot;
    },
    scopeOf: (r) => resultScopeOf?.call(r) ?? r.scope,
    snapshotOf: (r) => resultSnapshotOf?.call(r) ?? r.snapshot,
  );

  late final producer = ReviewProgressReceiptProducer<_Scope, _Result>(
    delegateRead: (scope, range) async {
      reads++;
      final readFrame = frame = capture();
      final decodedResult = result = _Result(scope, readFrame.snapshot);
      witness = readFrame.bindResult(decodedResult);
      return decodedResult;
    },
    currentScope: () => selected,
    ownerOf: (s) => s.owner,
    scopeIsCurrent: (s) => s.current,
    scopeOf: (r) => r.scope,
    snapshotOf: (r) => r.snapshot,
    completenessOf: (r) => adaptReviewProgressCompleteness<_Scope, _Result>(
      result: r,
      witness: witness!,
      currentScope: () => selected,
      scopeOf: (r) => r.scope,
      snapshotOf: (r) => r.snapshot,
      ownerOf: (s) => s.owner,
      scopeIsCurrent: (s) => s.current,
    ),
    observationClock: () {
      clocks++;
      return observation;
    },
  );
}

class _Ports extends FixtureModulePorts {
  _Ports(this.fixture) : super(fixture.index);
  final _Fixture fixture;
  @override
  Future<ReviewProgressLease> progressProjection(
    ReviewModuleLease parent,
  ) async {
    final f = fixture, r = f.result!;
    final receipt = f.producer.receiptFor(r.snapshot, r.scope);
    if (receipt == null) throw StateError('No source-bound witness receipt');
    return captureReviewProgressProjection<_Result, _Scope>(
      lease: parent,
      currentState: () => f.result!,
      currentScope: () => f.selected,
      snapshotOf: (r) => r.snapshot,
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
    'capture uses one decoder result and source array counts, bind exact result',
    () async {
      final f = await _Fixture.load();
      Object? seen;
      f.decoder = (wire, owner, range) {
        seen = wire;
        expect(owner, f.scope.owner);
        expect(range.key, f.snapshot.range.key);
        return f.snapshot;
      };
      final frame = f.capture(), result = _Result(f.scope, f.snapshot);
      expect(frame.snapshot, same(f.snapshot));
      expect(f.decodes, 1);
      final w = frame.bindResult(result);
      expect(w.result, same(result));
      expect(w.snapshot, same(frame.snapshot));
      expect(w.scope, same(f.scope));
      expect([w.phaseCount, w.metricCount, w.photoCount], [1, 2, 2]);
      expect(w.allOwnerPhases, isTrue);
      expect(w.rangeComplete, isTrue);
      expect(w.isCurrent(), isTrue);
      expect(seen, isA<Map>());
      expect(f.reads, 0);
      expect(f.clocks, 0);
      expect(frame.toString(), 'ReviewProgressWitnessCapture(redacted)');
    },
  );

  for (final bad in [
    'protocol',
    'action',
    'owner_id',
    'request_nonce',
    'extra envelope',
    'missing body',
    'extra body',
    'extra snapshot',
    'from',
    'to',
    'non-map',
    'non-list',
  ]) {
    test(
      'reject $bad before decode, not a successful full-read witness',
      () async {
        final f = await _Fixture.load();
        Object? raw = f.response;
        switch (bad) {
          case 'protocol':
            f.response['protocol'] = 'other-protocol';
          case 'action':
            f.response['action'] = 'preview';
          case 'owner_id':
            f.response['owner_id'] = 'other-owner';
          case 'request_nonce':
            f.response['request_nonce'] = 'old-read-nonce';
          case 'extra envelope':
            f.response['has_more'] = true;
          case 'missing body':
            f.response.remove('body');
          case 'extra body':
            (f.response['body'] as Map)['next_page'] = 'partial';
          case 'extra snapshot':
            f.wire['truncated'] = true;
          case 'from':
            f.wire['from'] = '2026-12-02';
          case 'to':
            f.wire['to'] = '2026-12-04';
          case 'non-map':
            raw = <Object?>[];
          case 'non-list':
            f.wire['metrics'] = {'count': 2};
        }
        expect(() => f.capture(raw: raw), throwsStateError);
        expect(f.decodes, 0);
      },
    );
  }

  for (final field in ['phases', 'metrics', 'photos']) {
    for (final add in [false, true]) {
      test(
        '$field source count ${add ? 'over' : 'under'} decoded count refuses capture',
        () async {
          final f = await _Fixture.load();
          final rows = f.wire[field] as List;
          if (add) {
            rows.add({'fixture_row': 99});
          } else {
            rows.removeLast();
          }
          expect(f.capture, throwsStateError);
          expect(f.decodes, 1);
          expect(f.clocks, 0);
        },
      );
    }
  }
  test('balanced source total cannot conceal wrong per-list counts', () async {
    final f = await _Fixture.load();
    f.wire['phases'] = [{}, {}, {}];
    f.wire['metrics'] = <Object?>[];
    expect(f.capture, throwsStateError);
  });

  for (final bad in ['decoder failure', 'owner', 'range', 'revision']) {
    test('invalid decoder outcome $bad yields no frame', () async {
      final f = await _Fixture.load();
      final other = await _Fixture.load(5);
      f.decoder = (_, owner, range) {
        if (bad == 'decoder failure') {
          throw StateError('M3 rejected source rows');
        }
        if (bad == 'owner') return other.snapshot;
        return ProgressSnapshot(
          ownerId: owner,
          range: bad == 'range'
              ? ProgressRange(
                  ProgressDate.parse('2026-12-04'),
                  ProgressDate.parse('2026-12-06'),
                )
              : range,
          revision: bad == 'revision'
              ? 'different-revision'
              : f.snapshot.revision,
          phases: [],
          metrics: [],
          photos: [],
        );
      };
      expect(f.capture, throwsStateError);
      expect(f.decodes, 1);
    });
  }

  test('decoder cannot mutate captured source arrays', () async {
    final f = await _Fixture.load();
    f.decoder = (wire, _, _) {
      ((wire as Map)['metrics'] as List).clear();
      return f.snapshot;
    };
    expect(f.capture, throwsUnsupportedError);
  });
  test(
    'decoder cannot replace frozen source revision to match another snapshot',
    () async {
      final f = await _Fixture.load();
      f.decoder = (wire, owner, range) {
        const substituted =
            'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
        (wire as Map)['revision'] = substituted;
        return ProgressSnapshot(
          ownerId: owner,
          range: range,
          revision: substituted,
          phases: f.snapshot.phases,
          metrics: f.snapshot.metrics,
          photos: f.snapshot.photos,
        );
      };
      expect(f.capture, throwsUnsupportedError);
      expect(f.decodes, 1);
      expect(f.reads, 0);
      expect(f.clocks, 0);
    },
  );
  test('decoder cannot mutate a nested source row', () async {
    final f = await _Fixture.load();
    f.decoder = (wire, _, _) {
      (((wire as Map)['metrics'] as List).first as Map)['fixture_row'] = 99;
      return f.snapshot;
    };
    expect(f.capture, throwsUnsupportedError);
  });
  test(
    'expected nonce comes from request, independently of a valid response',
    () async {
      final f = await _Fixture.load();
      expect(
        () => f.capture(expectedNonce: 'different-request'),
        throwsStateError,
      );
      expect(f.decodes, 0);
      expect(f.reads, 0);
      expect(f.clocks, 0);
    },
  );
  test(
    'a nonempty raw count cannot certify a complete-empty snapshot',
    () async {
      final f = await _Fixture.load(5);
      f.wire['phases'] = <Object?>[
        {'fixture_row': 0},
      ];
      expect(f.capture, throwsStateError);
      expect(f.decodes, 1);
      expect(f.clocks, 0);
    },
  );
  test(
    'mutating original response after capture does not change captured counts',
    () async {
      final f = await _Fixture.load(), frame = f.capture();
      (f.wire['metrics'] as List).clear();
      f.wire['revision'] = 'later-edit';
      final w = frame.bindResult(_Result(f.scope, f.snapshot));
      expect(w.metricCount, 2);
      expect(w.revision, f.snapshot.revision);
      expect(w.isCurrent(), isTrue);
    },
  );

  for (final bad in [
    'SDK false',
    'SDK throw',
    'scope replacement',
    'lease false',
    'lease throw',
  ]) {
    test('$bad prevents decode', () async {
      final f = await _Fixture.load();
      switch (bad) {
        case 'SDK false':
          f.scope.current = false;
        case 'SDK throw':
          f.sdkCheck = (_) => throw StateError('SDK disposed');
        case 'scope replacement':
          f.selected = _Scope(f.scope.owner);
        case 'lease false':
          f.lease = false;
        case 'lease throw':
          f.leaseCheck = () => throw StateError('read disposed');
      }
      expect(f.capture, throwsStateError);
      expect(f.decodes, 0);
    });
    test(
      '$bad after decode revokes frame and cannot revive on restore',
      () async {
        final f = await _Fixture.load(), frame = f.capture();
        switch (bad) {
          case 'SDK false':
            f.scope.current = false;
          case 'SDK throw':
            f.sdkCheck = (_) => throw StateError('SDK disposed');
          case 'scope replacement':
            f.selected = _Scope(f.scope.owner);
          case 'lease false':
            f.lease = false;
          case 'lease throw':
            f.leaseCheck = () => throw StateError('read disposed');
        }
        expect(frame.isCurrent, isFalse);
        f.scope.current = true;
        f.sdkCheck = null;
        f.selected = f.scope;
        f.lease = true;
        f.leaseCheck = null;
        expect(frame.isCurrent, isFalse);
        expect(
          () => frame.bindResult(_Result(f.scope, f.snapshot)),
          throwsStateError,
        );
      },
    );
  }
  test('lease expires while decoder runs: do not return frame', () async {
    final f = await _Fixture.load();
    f.decoder = (_, _, _) {
      f.lease = false;
      return f.snapshot;
    };
    expect(f.capture, throwsStateError);
  });
  test(
    'scope changes while decoder runs: do not publish decoded frame',
    () async {
      final f = await _Fixture.load();
      f.decoder = (_, _, _) {
        f.selected = _Scope(f.scope.owner);
        return f.snapshot;
      };
      expect(f.capture, throwsStateError);
      expect(f.decodes, 1);
    },
  );
  for (final part in ['scope', 'snapshot']) {
    test('$part accessor revokes the lease during bind: no witness', () async {
      final f = await _Fixture.load(), frame = f.capture();
      if (part == 'scope') {
        f.resultScopeOf = (r) {
          f.selected = _Scope(f.scope.owner);
          return r.scope;
        };
      } else {
        f.resultSnapshotOf = (r) {
          f.lease = false;
          return r.snapshot;
        };
      }
      expect(
        () => frame.bindResult(_Result(f.scope, frame.snapshot)),
        throwsStateError,
      );
      f.selected = f.scope;
      f.lease = true;
      expect(frame.isCurrent, isFalse);
      expect(f.reads, 0);
      expect(f.clocks, 0);
    });
  }
  test('SDK expires during read lease check: fail before decode', () async {
    final f = await _Fixture.load();
    f.leaseCheck = () {
      f.scope.current = false;
      return true;
    };
    expect(f.capture, throwsStateError);
    expect(f.decodes, 0);
  });

  for (final part in ['scope', 'snapshot']) {
    test('result $part copy cannot bind; failed binding is terminal', () async {
      final f = await _Fixture.load(),
          other = await _Fixture.load(),
          frame = f.capture();
      final bad = _Result(
        part == 'scope' ? _Scope(f.scope.owner) : f.scope,
        part == 'snapshot' ? other.snapshot : f.snapshot,
      );
      expect(() => frame.bindResult(bad), throwsStateError);
      expect(frame.isCurrent, isFalse);
      expect(
        () => frame.bindResult(_Result(f.scope, f.snapshot)),
        throwsStateError,
      );
    });
  }
  test(
    'duplicate bind is refused without revoking the successful witness',
    () async {
      final f = await _Fixture.load(),
          frame = f.capture(),
          r = _Result(f.scope, f.snapshot);
      final w = frame.bindResult(r);
      expect(() => frame.bindResult(r), throwsStateError);
      expect(w.isCurrent(), isTrue);
      expect(f.decodes, 1);
    },
  );
  test('abort on context/cleanup failure revokes existing witness', () async {
    final f = await _Fixture.load(), frame = f.capture();
    final w = frame.bindResult(_Result(f.scope, f.snapshot));
    frame.abort();
    frame.abort();
    expect(frame.isCurrent, isFalse);
    expect(w.isCurrent(), isFalse);
  });
  test(
    'raw A→B→A event revokes old capture even without an intervening lookup',
    () async {
      final f = await _Fixture.load(), old = f.capture();
      final w = old.bindResult(_Result(f.scope, old.snapshot));
      // Host must abort synchronously on the raw event, before awaiting SDK work.
      old.abort();
      f.selected = _Scope('owner-B');
      f.selected = f.scope;
      expect(old.isCurrent, isFalse);
      expect(w.isCurrent(), isFalse);
      final fresh = f.capture();
      expect(
        fresh.bindResult(_Result(f.scope, fresh.snapshot)).isCurrent(),
        isTrue,
      );
      expect(f.decodes, 2);
    },
  );
  test(
    'reentrant frame current check is bounded and latches revocation',
    () async {
      final f = await _Fixture.load(), frame = f.capture();
      bool? inner;
      f.leaseCheck = () {
        inner = frame.isCurrent;
        return true;
      };
      expect(frame.isCurrent, isFalse);
      expect(inner, isFalse);
      f.leaseCheck = null;
      expect(frame.isCurrent, isFalse);
    },
  );
  test(
    'aborted read boundary invalidates an already produced receipt without restamp',
    () async {
      final f = await _Fixture.load();
      addTearDown(f.producer.dispose);
      await f.producer.read(f.scope, f.snapshot.range);
      final receipt = f.producer.receiptFor(f.snapshot, f.scope)!;
      f.frame!.abort();
      expect(receipt.isCurrent(), isFalse);
      expect(f.producer.receiptFor(f.snapshot, f.scope), isNull);
      expect(f.clocks, 1);
      expect(f.reads, 1);
    },
  );
  test(
    'read-generation revocation clears Progress while other domains remain ready',
    () async {
      final f = await _Fixture.load();
      addTearDown(f.producer.dispose);
      await f.producer.read(f.scope, f.snapshot.range);
      final receipt = f.producer.receiptFor(f.snapshot, f.scope)!;
      // The SDK scope can stay identical while the read generation is retired.
      f.lease = false;
      expect(receipt.isCurrent(), isFalse);
      f.lease = true;
      expect(f.producer.receiptFor(f.snapshot, f.scope), isNull);
      final c = ReviewController(
        ModuleReviewSource(ports: _Ports(f), maxNutritionDays: 31),
      );
      try {
        await c.select(mock(0).selection);
        expect(c.progress.value, isNull);
        expect(c.progress.status, ReviewStatus.unavailable);
        expect(c.nutrition.status, ReviewStatus.ready);
        expect(c.workout.status, ReviewStatus.ready);
        expect(f.reads, 1);
        expect(f.clocks, 1);
      } finally {
        c.dispose();
      }
    },
  );

  for (var i = 0; i < 6; i++) {
    test(
      'R0${i + 1}: boundary → witness → evidence → receipt → projection → Review',
      () async {
        final f = await _Fixture.load(i);
        addTearDown(f.producer.dispose);
        await f.producer.read(f.scope, f.snapshot.range);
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
          expect(f.decodes, 1);
          expect(f.clocks, 1);
        } finally {
          c.dispose();
        }
      },
    );
  }
}
