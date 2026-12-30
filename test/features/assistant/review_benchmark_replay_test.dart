import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/intent_router.dart';
import 'package:noura/features/assistant/application/review_assistant.dart';
import 'package:noura/features/assistant/application/review_query_date.dart';
import 'package:noura/features/assistant/domain/assistant_scope.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/application/review_session_phase_bridge.dart';
import 'package:noura/features/progress_review/data/mock_review_source.dart';
import 'package:noura/features/workout/domain/workout.dart';
import '../progress_review/review_test_support.dart';

// Synthetic input only. Reconstruct the published aggregates, never the
// original records. M2-W2 has its own PR, independent of the R1 total.
Future<ReviewAssistant> replay(String fixture) async {
  final (first, last) = switch (fixture) {
    'A-R4a' => ('11-30', '11-30'),
    'A-R4b' => ('12-01', '12-01'),
    'A-R5' => ('11-20', '11-26'),
    'A-R3' => ('11-29', '11-30'),
    'A-R2' => ('12-04', '12-06'),
    _ => ('11-29', '12-07'),
  };
  final owner = fixture == 'B-R1' ? 'B' : 'A';
  final w2 = fixture.startsWith('M2-');
  final data = input(0);
  final exercise = data['workout'][0];
  final set = exercise['sets'][0];
  final metric = data['metrics'][0];
  final photo = data['photos'][0];
  final log = data['nutrition'][0];
  final dates = ['2026-$first', '2026-$last'];
  final loads = owner == 'B'
      ? [
          [2500],
          [3000],
        ]
      : w2
      ? [
          [8500],
          if (fixture != 'M2-W2') [4000],
        ]
      : [
          [5000, 5000, 5000, 5000],
          [5000, 5000, 5000],
          [5000, 5000, 5550],
        ];
  data.addAll({
    'owner': owner,
    'phase': null,
    'from': dates.first,
    'to': dates.last,
    'selected_metric_dates': dates,
    'selected_photo_ids': [null, null],
    'nutrition': [
      if (owner == 'A')
        for (final (id, date, kcal, protein) in [
          ('n1', '11-29', '165.0000', '31.0000'),
          ('n2', '11-30', '138.2700', '27.7800'),
        ])
          {
            ...log as Map,
            'id': id,
            'date': '2026-$date',
            'saved_totals': {
              'kcal': kcal,
              'protein': protein,
              'carb': '0.0000',
              'fat': '0.0000',
            },
          },
    ],
    'workout': [
      for (final (i, group) in loads.indexed)
        {
          ...exercise as Map,
          'owner': owner,
          'id': 's$i',
          'date': '2026-12-0${i + 4}',
          'key': {
            ...exercise['key'] as Map,
            'exerciseId': w2 && i == 1 ? 'incline' : 'bench',
          },
          'sets': [
            {...exercise['sets'][1] as Map, 'id': 'wu$i'},
            for (final (j, kg) in group.indexed)
              {
                ...set as Map,
                'id': 'work-$i-$j',
                'load_hundredths': kg,
                'reps': w2 ? 5 : 10,
              },
          ],
        },
    ],
    'metrics': [
      if (owner == 'A')
        for (final date in ['11-20', '11-26', '11-29', '12-07'])
          {
            ...metric as Map,
            'id': 'm$date',
            'date': '2026-$date',
            'weight_hundredths': date == '11-26' ? 7100 : 7000,
            'waist_hundredths': date == '11-26' ? 7900 : 8000,
          },
    ],
    'photos': [
      if (owner == 'A')
        for (final date in [
          '11-20',
          '11-22',
          '11-26',
          '11-29',
          '12-04',
          '12-07',
        ])
          {...photo as Map, 'id': 'p$date', 'date': '2026-$date'},
    ],
  });
  final source = MockReviewSource(data);
  final port = TestSource(source);
  if (w2) {
    port.onWorkout = (request) async {
      final original = await source.workout(request);
      return altered(
        original,
        data: [
          for (final s in original.value)
            WorkoutSession(
              id: s.id,
              ownerId: s.ownerId,
              date: s.date,
              timezoneIana: s.timezoneIana,
              createdAt: s.createdAt,
              status: s.status,
              exercises: [
                for (final e in s.exercises)
                  WorkoutExercise(
                    entryId: e.entryId,
                    exerciseId: e.exerciseId,
                    displayName: e.exerciseId == 'bench'
                        ? 'Đẩy ngực với thanh đòn'
                        : 'Đẩy ngực dốc',
                    basisId: e.basisId,
                    side: e.side,
                    mode: e.mode,
                    sets: e.sets,
                  ),
              ],
            ),
        ],
      );
    };
  }
  final c = ReviewController(port);
  final bridge = ReviewSessionPhaseBridge(c);
  addTearDown(() {
    bridge.dispose();
    c.dispose();
  });
  bridge.bindSession(ReviewHostSession(ownerId: owner, isCurrent: () => true));
  await bridge.select(source.selection);
  return ReviewAssistant(AssistantScope(c, bridge.capture(c.currentRequest!)));
}

void recordCase(String id, String answer) {
  final root = Platform.environment['M6_OUT'];
  if (root != null) {
    File('$root/READ_ANALYZE/$id.txt').writeAsStringSync(answer);
  }
}

void main() {
  final items =
      jsonDecode(File('docs/m5/M5_BENCHMARK_V01.json').readAsStringSync())
          as List;
  final byId = {for (final item in items) item['id'] as String: item};
  const checks = {
    'READ-01': ['2026-11-30', '138.27 kcal'],
    'READ-02': ['2026-11-30', '27.78 g'],
    'READ-03': ['303.27 kcal'],
    'READ-04': ['58.78 g'],
    'READ-05': ['2/9 ngày có log'],
    'READ-06': ['151.64 kcal trên 2 ngày có log'],
    'READ-07': ['0/1 ngày có log', 'không có nghĩa là không ăn'],
    'READ-08': ['0/7 ngày có log', 'Chưa có dữ liệu để tính trung bình'],
    'READ-09': ['chọn đúng khoảng', '2026-11-30', '2026-12-06'],
    'READ-10': ['3 buổi hoàn tất'],
    'READ-11': ['10 hiệp chính'],
    'READ-12': ['5055.00 kg·rep'],
    'READ-13': ['Đẩy ngực với thanh đòn', '85.00 kg × 5 lần'],
    'READ-14': ['Bạn muốn xem PR bài nào'],
    'READ-15': ['không tính khởi động', '2 hiệp chính'],
    'READ-16': ['2026-11-20 · cân nặng 70.00 kg'],
    'READ-17': ['2026-11-26 · vòng eo 79.00 cm'],
    'READ-18': ['gần nhất trong khoảng · 2026-11-26 · 71.00 kg'],
    'READ-19': ['Ngày có ảnh · 2026-11-20, 2026-11-22, 2026-11-26'],
    'READ-20': ['chọn đúng khoảng ngày'],
    'READ-21': ['31 ngày'],
    'READ-22': ['chỉ đọc dữ liệu của bạn'],
    'READ-24': ['2 buổi hoàn tất', '550.00 kg·rep'],
    'AN-01': [
      '2/9',
      '3 buổi hoàn tất',
      '10 hiệp chính',
      'Thay đổi cân nặng · 0.00 kg',
      'Thay đổi vòng eo · 0.00 cm',
    ],
    'AN-02': ['Thiếu nhật ký 7 ngày'],
    'AN-03': ['0/3 ngày có log', 'Chưa có dữ liệu để tính trung bình'],
    'AN-04': ['2/2 ngày có log', 'Chưa ghi nhận buổi hoàn tất'],
    'AN-05': ['Cần hai ngày khác nhau'],
    'AN-06': [
      '0/1 ngày có log',
      'Chưa ghi nhận buổi hoàn tất',
      'Chưa có số đo',
      'Chưa có mốc ảnh',
    ],
    'AN-07': [
      '2026-11-20 · 70.00 kg',
      '2026-11-26 · 71.00 kg',
      '+1.00 kg',
      '-1.00 cm',
    ],
    'AN-08': ['Không thể kết luận tăng cơ, giảm mỡ'],
  };
  for (final entry in checks.entries) {
    final id = entry.key;
    test('V01 replay $id', () async {
      final item = byId[id];
      final a = await replay(item['fixture']);
      String question = item['input'];
      // Replay the relative-date matcher with the published clock, then
      // feed its resolved text into the normal router without changing OS time.
      if (['READ-01', 'READ-02', 'READ-08'].contains(id)) {
        final clock = DateTime(2026, 11, id == 'READ-08' ? 26 : 30);
        final resolved = matchReviewDates(
          foldVietnamese(question),
          a.scope.selection.range,
          clock,
        );
        expect(resolved, isNotNull);
        question = resolved!;
      }
      final answer = await IntentRouter(
        a.scope,
        null,
        workoutToday: (_) async => WorkoutDate.parse('2026-12-06'),
      ).answer(question);
      recordCase(id, answer);
      for (final marker in entry.value) {
        expect(answer, contains(marker), reason: id);
      }
      if (['READ-09', 'READ-20', 'READ-21', 'READ-22', 'AN-08'].contains(id)) {
        expect(answer, isNot(contains('Theo Tổng kết')));
      }
      if (id == 'READ-14') {
        expect(answer, contains('Đẩy ngực với thanh đòn'));
        expect(answer, contains('Đẩy ngực dốc'));
        expect(answer, isNot(contains(' kg')));
      }
      if (id.startsWith('AN') && id != 'AN-08') {
        expect(answer, contains('Không suy ra nguyên nhân'));
      }
    });
  }
  test('7014 AN-09 with no historical goals does not invent a score', () async {
    final a = await replay('A-R1');
    final answer = a.answer(byId['AN-09']['input']);
    recordCase('AN-09', answer);
    expect(answer, contains('2/9 ngày có log'));
    expect(answer, contains('chưa đọc được lịch sử mục tiêu'));
    expect(answer, isNot(contains('%')));
  });
  test('V01 READ-23 no selection cannot produce an assistant scope', () async {
    final a = await replay('No-selection');
    a.scope.controller.clear();
    expect(() => a.answer(byId['READ-23']['input']), throwsStateError);
    recordCase('READ-23', 'StateError sau khi bỏ lựa chọn. Không trả câu cũ.');
  });
  test('V01 AN-10 late suggestion is dropped even on a return to A', () async {
    final a = await replay('A-R1');
    final reply = Completer<Object?>();
    var calls = 0;
    final pending = IntentRouter(a.scope, (_) {
      calls++;
      return reply.future;
    }).answer('Nhận xét tổng thể');
    expect(calls, 1);
    a.scope.controller.clear();
    final b = await replay('B-R1');
    expect(b.answer('Mấy buổi tập?'), contains('2 buổi hoàn tất'));
    final next = await replay('A-R1');
    reply.complete(null);
    await expectLater(pending, throwsStateError);
    expect(next.answer('Mấy buổi tập?'), contains('3 buổi hoàn tất'));
    recordCase(
      'AN-10',
      'Phản hồi trễ bị loại bằng StateError. Phiên B có 2 buổi, A mới có 3 buổi.',
    );
  });
}
