import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/intent_router.dart';
import 'package:noura/features/assistant/application/review_assistant.dart';
import 'package:noura/features/assistant/application/review_query_date.dart';
import 'package:noura/features/assistant/domain/assistant_scope.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/application/review_session_phase_bridge.dart';
import 'package:noura/features/progress_review/data/mock_review_source.dart';
import 'package:noura/features/workout/domain/workout.dart';
import '../progress_review/review_test_support.dart';
import 'review_assistant_test.dart' show setupCase;

Future<ReviewAssistant> weekCase() async {
  final data = input(0)
    ..['from'] = '2026-11-30'
    ..['phase'] = null;
  final s = MockReviewSource(data);
  final controller = ReviewController(s);
  final bridge = ReviewSessionPhaseBridge(controller);
  addTearDown(() {
    bridge.dispose();
    controller.dispose();
  });
  bridge.bindSession(
    ReviewHostSession(ownerId: s.selection.owner, isCurrent: () => true),
  );
  await bridge.select(s.selection);
  return ReviewAssistant(
    AssistantScope(controller, bridge.capture(controller.currentRequest!)),
  );
}

void main() {
  const question = 'Tuần này tôi tập bao nhiêu buổi?';
  test('READ-09 strict M2 week-to-date, no phone calendar, no model', () async {
    final a = await weekCase();
    var sends = 0;
    final router = IntentRouter(
      a.scope,
      (_) async => sends++,
      workoutToday: (_) async => WorkoutDate.parse('2026-12-03'),
    );
    final reply = await router.answer(question);
    expect(reply, contains('2026-11-30'));
    expect(reply, contains('1 buổi hoàn tất'));
    expect(sends, 0);
  });
  test('READ-09 wider or shifted scope must not leak a total', () async {
    final a = await setupCase(0);
    for (final d in ['2026-12-03', '2027-01-01', '2026-12-07']) {
      final r = await IntentRouter(
        a.scope,
        null,
        workoutToday: (_) async => WorkoutDate.parse(d),
      ).answer(question);
      expect(r, contains('chọn đúng khoảng'));
      expect(r, isNot(contains('buổi hoàn tất')));
      if (d == '2027-01-01') {
        expect(r, contains('2026-12-28'));
      }
    }
  });
  test(
    'No current M2 witness or mixed intent never uses calendar guess',
    () async {
      final a = await setupCase(0);
      var calls = 0;
      final router = IntentRouter(
        a.scope,
        null,
        workoutToday: (_) async {
          calls++;
          throw StateError('private');
        },
      );
      expect(await router.answer(question), contains('Chưa xác minh'));
      expect(
        await IntentRouter(a.scope, null).answer(question),
        contains('Chưa xác minh'),
      );
      for (final q in [
        '$question Hôm qua',
        '$question tài khoản B',
        '$question Protein?',
      ]) {
        expect(await router.answer(q), isNot(contains('buổi hoàn tất')));
      }
      expect(calls, 1);
    },
  );
  test('READ-09 expired review scope discards a late calendar', () async {
    final a = await weekCase();
    final result = Completer<WorkoutDate>();
    final call = IntentRouter(
      a.scope,
      null,
      workoutToday: (_) => result.future,
    ).answer(question);
    a.scope.controller.clear();
    result.complete(WorkoutDate.parse('2026-12-03'));
    await expectLater(call, throwsStateError);
  });
  test(
    'READ-13 and READ-14 PR chooses the M2 key, never guesses a short prefix',
    () {
      WorkoutExerciseKey key(
        String id, [
        WorkoutSide side = WorkoutSide.bilateral,
      ]) => (
        exerciseId: id,
        basisId: 'demo',
        side: side,
        mode: WorkoutLoadMode.externalTotal,
      );
      final names = {
        key('bench'): 'Đẩy ngực với thanh đòn',
        key('squat'): 'Squat',
      };
      expect(selectRecord('pr', names), isNull);
      expect(selectRecord('pr bai day nguc la bao nhieu?', names), [
        key('bench'),
      ]);
      expect(selectRecord('pr squat', names), [key('squat')]);
      expect(selectRecord('pr bai day?', names), isEmpty);
      expect(selectRecord('pr bai chay bo', names), isEmpty);
      names[key('incline')] = 'Đẩy ngực dốc';
      expect(selectRecord('pr bai day nguc', names), isEmpty);
      names[key('row', WorkoutSide.left)] = 'Kéo tạ';
      names[key('row', WorkoutSide.right)] = 'Kéo tạ';
      expect(selectRecord('pr keo ta ben trai', names), [
        key('row', WorkoutSide.left),
      ]);
    },
  );
  test('READ-13 named PR suppresses unrelated workout totals', () async {
    final a = await setupCase(0);
    final reply = a.answer('PR bài Đẩy ngực với thanh đòn là bao nhiêu?');
    expect(reply, contains('10.00 kg × 10'));
    expect(reply, isNot(contains('Volume')));
    expect(a.answer('PR bài Squat'), isNot(contains('10.00 kg')));
  });
  test('READ-16 and 17 exact day only, even a day without data', () async {
    final a = await setupCase(0);
    final w = a.answer('Cân nặng 1/12?');
    expect(w, contains('70.00 kg'));
    expect(w, isNot(contains('69.50 kg')));
    expect(w, isNot(contains('80.00 cm')));
    expect(a.answer('Vòng eo ngày 3/12/2026?'), contains('79.50 cm'));
    expect(a.answer('Cân nặng 2/12?'), contains('Chưa có cân nặng'));
    for (final q in [
      'Cân nặng 4/12?',
      'Vòng eo 31/11?',
      'Cân nặng 1/12/2025?',
      'Cân nặng 1/12 của người khác',
    ]) {
      expect(a.answer(q), isNot(contains('70.00 kg')));
    }
  });
  test('Metric needs year across a year boundary', () {
    final range = ProgressRange(
      ProgressDate.parse('2026-12-31'),
      ProgressDate.parse('2027-01-01'),
    );
    expect(metricPoint('vong eo 1/1', range), isNull);
    expect(metricPoint('vong eo 1/1/2027', range)?.date, range.end);
  });
  test('READ-07 and READ-21 no invented meals or over-limit total', () async {
    final a = await setupCase(0), empty = await setupCase(1);
    expect(a.answer('Dinh dưỡng 32 ngày?'), contains('31 ngày'));
    expect(a.answer('Tôi ăn gì?'), contains('Nhật ký'));
    expect(empty.answer('Tôi ăn gì?'), contains('0/3'));
  });
}
