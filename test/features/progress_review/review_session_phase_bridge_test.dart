import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/application/review_session_phase_bridge.dart';
import 'package:noura/features/progress_review/data/mock_review_source.dart';
import 'package:noura/features/progress_review/data/module_review_source.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'package:noura/features/progress_review/presentation/progress_review_page.dart';
import 'module_adapter_fixtures.dart';
import 'review_test_support.dart';

// In-memory second phase only. The six approved JSON fixtures remain unchanged.
MockReviewSource secondPhase() {
  final shifted = jsonEncode(input(0))
      .replaceAllMapped(
        RegExp(r'2026-12-0[13]'),
        (m) => m[0] == '2026-12-01' ? '2026-12-04' : '2026-12-06',
      )
      .replaceAll('phase-A', 'phase-A2');
  return MockReviewSource(jsonDecode(shifted) as Map<String, dynamic>);
}

class BridgedPorts extends FixtureModulePorts {
  BridgedPorts(super.index);
  late ReviewSessionPhaseBridge bridge;
  @override
  ReviewModuleLease capture(ReviewRequest request) => bridge.capture(request);
}

void expectCleared(ReviewController c) {
  expect(c.currentRequest, isNull);
  expect(c.selection, isNull);
  expect(c.nutrition.value, isNull);
  expect(c.workout.value, isNull);
  expect(c.progress.value, isNull);
  expect(c.nutrition.status, ReviewStatus.loading);
  expect(c.workout.status, ReviewStatus.loading);
  expect(c.progress.status, ReviewStatus.loading);
}

void main() {
  late TestSource source;
  late ReviewController c;
  late ReviewSessionPhaseBridge bridge;
  late ReviewHostSession a, b;
  late bool eligible;
  setUp(() {
    eligible = true;
    source = TestSource(mock(0));
    c = ReviewController(source);
    bridge = ReviewSessionPhaseBridge(c);
    a = ReviewHostSession(
      ownerId: input(0)['owner'] as String,
      isCurrent: () => eligible,
    );
    b = ReviewHostSession(
      ownerId: input(5)['owner'] as String,
      isCurrent: () => true,
    );
    bridge.bindSession(a);
  });
  tearDown(() {
    bridge.dispose();
    c.dispose();
  });

  test(
    'phase start masks ready data; only latest confirmed range may read',
    () async {
      await bridge.select(mock(0).selection);
      final old = bridge.capture(c.currentRequest!);
      final first = bridge.beginPhaseChange()!;
      expectCleared(c);
      expect(() => old.requireCurrent(old.request), throwsStateError);
      final second = bridge.beginPhaseChange()!;
      expect(
        await bridge.completePhaseChange(first, mock(0).selection),
        isFalse,
      );
      expect(bridge.cancelPhaseChange(first), isFalse);
      final next = secondPhase();
      source.onNutrition = next.nutrition;
      source.onWorkout = next.workout;
      source.onProgress = next.progress;
      expect(await bridge.completePhaseChange(second, next.selection), isTrue);
      expect(c.selection!.range.start.value, '2026-12-04');
      expect(c.selection!.phase!.id, 'phase-A2');
      expect(c.nutrition.status, ReviewStatus.ready);
      expect(c.nutrition.value!.loggedDays, 2);
      expect(c.workout.status, ReviewStatus.ready);
      expect(c.progress.status, ReviewStatus.ready);
      expect(
        await bridge.completePhaseChange(second, mock(0).selection),
        isFalse,
      );
      expect(bridge.cancelPhaseChange(first), isFalse);
      expect(c.selection!.phase!.id, 'phase-A2');
    },
  );

  test(
    'matching phase failure cancels safely; stale ticket cannot revive it',
    () async {
      final ticket = bridge.beginPhaseChange()!;
      expect(bridge.cancelPhaseChange(ticket), isTrue);
      expectCleared(c);
      expect(
        await bridge.completePhaseChange(ticket, mock(0).selection),
        isFalse,
      );
      expect(bridge.cancelPhaseChange(ticket), isFalse);
      expect(await bridge.select(mock(0).selection), isTrue);
    },
  );

  for (final fails in [false, true]) {
    test('A→B→A ignores all late old-A domains (error=$fails)', () async {
      final gate = Completer<void>();
      ReviewRequest? old;
      Future<void> wait(ReviewRequest r) async {
        old ??= r;
        if (identical(old, r)) {
          await gate.future;
          if (fails) throw StateError('late old-A failure');
        }
      }

      source.onNutrition = (r) async {
        await wait(r);
        return mock(
          r.selection.owner == b.ownerId
              ? 5
              : identical(old, r)
              ? 0
              : 1,
        ).nutrition(r);
      };
      source.onWorkout = (r) async {
        await wait(r);
        return mock(r.selection.owner == b.ownerId ? 5 : 0).workout(r);
      };
      source.onProgress = (r) async {
        await wait(r);
        return mock(r.selection.owner == b.ownerId ? 5 : 0).progress(r);
      };
      final pending = bridge.select(mock(0).selection);
      final oldLease = bridge.capture(c.currentRequest!);
      bridge.bindSession(b);
      expectCleared(c);
      expect(await bridge.select(mock(5).selection), isTrue);
      expect(c.nutrition.status, ReviewStatus.empty);
      bridge.bindSession(a); // Same A object, fresh epoch required.
      expectCleared(c);
      expect(await bridge.select(mock(1).selection), isTrue);
      final nutrition = c.nutrition, workout = c.workout, progress = c.progress;
      var notifications = 0;
      c.addListener(() => notifications++);
      gate.complete();
      expect(await pending, isFalse);
      expect(c.nutrition, same(nutrition));
      expect(c.workout, same(workout));
      expect(c.progress, same(progress));
      expect(notifications, 0);
      expect(() => oldLease.requireCurrent(oldLease.request), throwsStateError);
    });
  }

  test(
    'raw session event clears immediately; old profile A cannot replace latest A',
    () async {
      await bridge.select(mock(0).selection);
      final old = bridge.beginSessionChange()!;
      expectCleared(c);
      expect(bridge.beginPhaseChange(), isNull);
      final middle = bridge.beginSessionChange()!;
      expect(bridge.completeSessionChange(middle, b), isTrue);
      final latest = bridge.beginSessionChange()!;
      expect(bridge.completeSessionChange(latest, a), isTrue);
      expect(bridge.completeSessionChange(old, a), isFalse);
      expect(bridge.completeSessionChange(middle, b), isFalse);
      expect(await bridge.select(mock(0).selection), isTrue);
    },
  );

  test(
    'A→A invalidates leases and pending phase despite equal owner/session',
    () async {
      await bridge.select(mock(0).selection);
      final lease = bridge.capture(c.currentRequest!);
      final phase = bridge.beginPhaseChange()!;
      bridge.bindSession(a);
      expectCleared(c);
      expect(
        await bridge.completePhaseChange(phase, mock(0).selection),
        isFalse,
      );
      expect(() => lease.requireCurrent(lease.request), throwsStateError);
      expect(await bridge.select(mock(0).selection), isTrue);
    },
  );

  test(
    'null/invalid session remains locked, phase click preserves auth ticket',
    () async {
      bridge.bindSession(null);
      expect(await bridge.select(mock(0).selection), isFalse);
      final ticket = bridge.beginSessionChange()!;
      expect(bridge.beginPhaseChange(), isNull);
      expect(bridge.completeSessionChange(ticket, a), isTrue);
      eligible = false;
      expect(bridge.bindSession(a), isFalse);
      expect(await bridge.select(mock(0).selection), isFalse);
      expectCleared(c);
    },
  );

  test('wrong owner never starts reads', () async {
    var calls = 0;
    source.onNutrition = (r) {
      calls++;
      return mock(0).nutrition(r);
    };
    expect(await bridge.select(mock(5).selection), isFalse);
    expectCleared(c);
    expect(calls, 0);
  });

  test(
    'capture requires exact approved controller request, fails closed on eligibility',
    () async {
      final selection = mock(0).selection;
      expect(() => bridge.capture(ReviewRequest(selection)), throwsStateError);
      await bridge.select(selection);
      final request = c.currentRequest!,
          lease = bridge.capture(c.currentRequest!);
      expect(() => bridge.capture(ReviewRequest(selection)), throwsStateError);
      lease.requireCurrent(request);
      eligible = false;
      expect(() => lease.requireCurrent(request), throwsStateError);
      expect(bridge.beginPhaseChange(), isNull);
      expectCleared(c);
    },
  );

  test(
    'throwing SDK eligibility fails closed for existing lease and fresh binding',
    () async {
      var throwsNow = false;
      final session = ReviewHostSession(
        ownerId: a.ownerId,
        isCurrent: () {
          if (throwsNow) throw StateError('SDK closed');
          return true;
        },
      );
      bridge.bindSession(session);
      await bridge.select(mock(0).selection);
      final lease = bridge.capture(c.currentRequest!);
      throwsNow = true;
      expect(() => lease.requireCurrent(lease.request), throwsStateError);
      expect(bridge.bindSession(session), isFalse);
      expectCleared(c);
    },
  );

  test('source invalidation masks rendered data and revokes lease', () async {
    await bridge.select(mock(0).selection);
    final lease = bridge.capture(c.currentRequest!);
    bridge.invalidate();
    expectCleared(c);
    expect(() => lease.requireCurrent(lease.request), throwsStateError);
    expect(await bridge.select(mock(0).selection), isTrue);
  });

  test(
    'dispose clears data, rejects tickets and does not own controller disposal',
    () async {
      await bridge.select(mock(0).selection);
      final lease = bridge.capture(c.currentRequest!);
      final ticket = bridge.beginSessionChange()!;
      bridge.dispose();
      expectCleared(c);
      expect(bridge.completeSessionChange(ticket, a), isFalse);
      expect(await bridge.select(mock(0).selection), isFalse);
      expect(() => lease.requireCurrent(lease.request), throwsStateError);
      // No double dispose of controller: bridge does not dispose it.
    },
  );

  test(
    'reentrant session eligibility cannot overwrite a newer session event',
    () {
      final ticket = bridge.beginSessionChange()!;
      final reentrant = ReviewHostSession(
        ownerId: a.ownerId,
        isCurrent: () {
          bridge.bindSession(b);
          return true;
        },
      );
      expect(bridge.completeSessionChange(ticket, reentrant), isFalse);
      expect(bridge.beginPhaseChange()!.ownerId, b.ownerId);
    },
  );

  test(
    'reentrant phase eligibility cannot replace new session or start old reads',
    () async {
      var reenter = false;
      final session = ReviewHostSession(
        ownerId: a.ownerId,
        isCurrent: () {
          if (reenter) {
            reenter = false;
            bridge.bindSession(b);
          }
          return true;
        },
      );
      bridge.bindSession(session);
      final ticket = bridge.beginPhaseChange()!;
      reenter = true;
      expect(
        await bridge.completePhaseChange(ticket, mock(0).selection),
        isFalse,
      );
      expectCleared(c);
      expect(bridge.beginPhaseChange()!.ownerId, b.ownerId);
      bridge.bindSession(session);
      reenter = true;
      expect(bridge.beginPhaseChange(), isNull);
      expect(bridge.beginPhaseChange()!.ownerId, b.ownerId);
    },
  );

  for (final event in ['phase', 'invalidate', 'dispose']) {
    test('pending three-domain reads cannot repopulate after $event', () async {
      final gate = Completer<void>();
      source.onNutrition = (r) async {
        await gate.future;
        return mock(0).nutrition(r);
      };
      source.onWorkout = (r) async {
        await gate.future;
        return mock(0).workout(r);
      };
      source.onProgress = (r) async {
        await gate.future;
        return mock(0).progress(r);
      };
      final pending = bridge.select(mock(0).selection);
      final old = bridge.capture(c.currentRequest!);
      if (event == 'phase') {
        final next = secondPhase();
        source.onNutrition = next.nutrition;
        source.onWorkout = next.workout;
        source.onProgress = next.progress;
        expect(await bridge.select(next.selection), isTrue);
      } else if (event == 'dispose') {
        bridge.dispose();
        expectCleared(c);
      } else {
        bridge.invalidate();
        expectCleared(c);
      }
      final n = c.nutrition, w = c.workout, p = c.progress;
      gate.complete();
      expect(await pending, isFalse);
      expect(c.nutrition, same(n));
      expect(c.workout, same(w));
      expect(c.progress, same(p));
      expect(() => old.requireCurrent(old.request), throwsStateError);
    });
  }

  for (final throwsNow in [false, true]) {
    test(
      'observed SDK revocation masks ready data and cannot revive old lease (throw=$throwsNow)',
      () async {
        var revoked = false;
        final session = ReviewHostSession(
          ownerId: a.ownerId,
          isCurrent: () {
            if (revoked && throwsNow) throw StateError('expired SDK lease');
            return !revoked;
          },
        );
        bridge.bindSession(session);
        await bridge.select(mock(0).selection);
        final lease = bridge.capture(c.currentRequest!);
        revoked = true;
        expect(() => lease.requireCurrent(lease.request), throwsStateError);
        expectCleared(c);
        revoked = false;
        expect(() => lease.requireCurrent(lease.request), throwsStateError);
        expect(bridge.beginPhaseChange(), isNull);
        expect(bridge.bindSession(session), isTrue);
        expect(await bridge.select(mock(0).selection), isTrue);
        expect(() => lease.requireCurrent(lease.request), throwsStateError);
      },
    );
  }

  test(
    'old lease stays revoked even if the SDK callback returns true again',
    () async {
      await bridge.select(mock(0).selection);
      final lease = bridge.capture(c.currentRequest!);
      eligible = false;
      expect(() => lease.requireCurrent(lease.request), throwsStateError);
      eligible = true;
      expect(() => lease.requireCurrent(lease.request), throwsStateError);
      expect(bridge.beginPhaseChange(), isNull);
    },
  );

  test(
    'rejected phase ticket stays revoked if SDK eligibility later returns',
    () async {
      final ticket = bridge.beginPhaseChange()!;
      eligible = false;
      expect(
        await bridge.completePhaseChange(ticket, mock(0).selection),
        isFalse,
      );
      eligible = true;
      expect(
        await bridge.completePhaseChange(ticket, mock(0).selection),
        isFalse,
      );
      expect(bridge.beginPhaseChange(), isNull);
      expectCleared(c);
    },
  );

  test(
    'session revoked during last domain completion clears previously ready domains',
    () async {
      final gate = Completer<void>(), nutritionReady = Completer<void>();
      source.onNutrition = (r) async {
        final read = await mock(0).nutrition(r);
        nutritionReady.complete();
        return read;
      };
      source.onProgress = (r) async {
        await gate.future;
        eligible = false;
        return mock(0).progress(r);
      };
      final pending = bridge.select(mock(0).selection);
      await nutritionReady.future;
      await Future<void>.delayed(Duration.zero);
      expect(c.nutrition.status, ReviewStatus.ready);
      gate.complete();
      expect(await pending, isFalse);
      expectCleared(c);
    },
  );

  test(
    'module parent lease revocation clears an already ready sibling domain',
    () async {
      final ports = BridgedPorts(0),
          gate = Completer<void>(),
          ready = Completer<void>();
      final controller = ReviewController(
        ModuleReviewSource(ports: ports, maxNutritionDays: 31),
      );
      final host = ReviewSessionPhaseBridge(controller);
      ports.bridge = host;
      var current = true;
      ports.beforeProgress = () => gate.future;
      controller.addListener(() {
        if (controller.nutrition.status == ReviewStatus.ready &&
            !ready.isCompleted) {
          ready.complete();
        }
      });
      try {
        host.bindSession(
          ReviewHostSession(ownerId: a.ownerId, isCurrent: () => current),
        );
        final pending = host.select(mock(0).selection);
        await ready.future;
        final lease = host.capture(controller.currentRequest!);
        current = false;
        gate.complete();
        expect(await pending, isFalse);
        expectCleared(controller);
        current = true;
        expect(() => lease.requireCurrent(lease.request), throwsStateError);
        expect(host.beginPhaseChange(), isNull);
      } finally {
        host.dispose();
        controller.dispose();
      }
    },
  );

  for (final throwsNow in [false, true]) {
    test(
      'old lease callback cannot clear reentrant new B data (throw=$throwsNow)',
      () async {
        var reenter = false;
        Future<bool>? newSelection;
        bridge.bindSession(
          ReviewHostSession(
            ownerId: a.ownerId,
            isCurrent: () {
              if (reenter) {
                reenter = false;
                bridge.bindSession(b);
                source.onNutrition = mock(5).nutrition;
                source.onWorkout = mock(5).workout;
                source.onProgress = mock(5).progress;
                newSelection = bridge.select(mock(5).selection);
                if (throwsNow) throw StateError('old SDK closed');
                return false;
              }
              return true;
            },
          ),
        );
        await bridge.select(mock(0).selection);
        final lease = bridge.capture(c.currentRequest!);
        reenter = true;
        expect(() => lease.requireCurrent(lease.request), throwsStateError);
        expect(await newSelection, isTrue);
        expect(c.selection!.owner, b.ownerId);
        expect(c.nutrition.status, ReviewStatus.empty);
        final active = bridge.capture(c.currentRequest!);
        expect(() => lease.requireCurrent(lease.request), throwsStateError);
        active.requireCurrent(active.request);
        expect(c.selection!.owner, b.ownerId);
      },
    );
  }

  for (var i = 0; i < 6; i++) {
    test(
      'R0${i + 1} module adapter accepts bridge capture without changing golden totals',
      () async {
        final ports = BridgedPorts(i);
        final controller = ReviewController(
          ModuleReviewSource(ports: ports, maxNutritionDays: 31),
        );
        final host = ReviewSessionPhaseBridge(controller);
        ports.bridge = host;
        try {
          host.bindSession(
            ReviewHostSession(
              ownerId: input(i)['owner'] as String,
              isCurrent: () => true,
            ),
          );
          expect(await host.select(mock(i).selection), isTrue);
          expect(
            controller.nutrition.status,
            i == 1 || i == 5 ? ReviewStatus.empty : ReviewStatus.ready,
          );
          expect(
            controller.workout.status,
            i == 2 || i == 5 ? ReviewStatus.empty : ReviewStatus.ready,
          );
          expect(
            controller.progress.status,
            i == 5 ? ReviewStatus.empty : ReviewStatus.ready,
          );
          expect(
            controller.nutrition.value!.loggedDays,
            i == 1 || i == 5 ? 0 : 2,
          );
          expect(
            controller.workout.value!.sessionCount,
            i == 2 || i == 5 ? 0 : 1,
          );
          final n = controller.nutrition.value!,
              w = controller.workout.value!,
              p = controller.progress.value!;
          final actual = {
            'selected_days': controller.selection!.selectedDays,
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
        } finally {
          host.dispose();
          controller.dispose();
        }
      },
    );
  }

  testWidgets('host-driven phase and A→B→A remove displayed old-owner totals', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: ProgressReviewPage(controller: c, choices: const {}),
      ),
    );
    await bridge.select(mock(0).selection);
    await tester.pump();
    expect(find.text('Ngày có log: 2/3 ngày'), findsOneWidget);
    final phase = bridge.beginPhaseChange()!;
    await tester.pump();
    expect(find.text('Ngày có log: 2/3 ngày'), findsNothing);
    bridge.cancelPhaseChange(phase);
    bridge.bindSession(b);
    source.onNutrition = mock(5).nutrition;
    source.onWorkout = mock(5).workout;
    source.onProgress = mock(5).progress;
    await bridge.select(mock(5).selection);
    await tester.pump();
    expect(find.text('Ngày có log: 0/3 ngày'), findsOneWidget);
    bridge.bindSession(a);
    await tester.pump();
    expect(find.text('Ngày có log: 0/3 ngày'), findsNothing);
    source.onNutrition = null;
    source.onWorkout = null;
    source.onProgress = null;
    await bridge.select(mock(0).selection);
    await tester.pump();
    expect(find.text('Ngày có log: 2/3 ngày'), findsOneWidget);
    expect(
      find.text('Bám mục tiêu: chưa đọc được lịch sử mục tiêu.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
