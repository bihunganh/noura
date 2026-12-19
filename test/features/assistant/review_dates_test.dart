import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/review_query_date.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'review_assistant_test.dart' show setupCase;

void main() {
  final now = DateTime(2026, 12, 12);
  String? match(String prompt, String start) => matchReviewDates(
    prompt,
    ProgressRange(ProgressDate.parse(start), ProgressDate.parse('2026-12-12')),
    now,
  );
  test('relative days cannot borrow the wrong scope or M2 calendar', () {
    expect(match('protein 7 ngay gan nhat', '2026-12-06'), isNotNull);
    expect(match('protein 7 ngay gan nhat', '2026-12-07'), isNull);
    expect(match('hom nay an bao nhieu kcal', '2026-12-12'), isNotNull);
    expect(match('hom nay an va tap', '2026-12-12'), isNull);
    expect(match('hom qua protein hom nay', '2026-12-12'), isNull);
    expect(match('hom nay tap', '2026-12-12'), isNull);
  });
  test('two endpoints in order and with the correct year', () async {
    final a = await setupCase(0);
    expect(a.answer('Tổng kcal từ 1/12 đến 03/12?'), contains('3000.00 kcal'));
    for (final q in [
      'Tổng kcal ngày 1/12',
      'Tổng kcal từ 03/12 đến 1/12',
      'Tổng kcal từ 1/12/2025 đến 3/12/2025',
      'Tổng kcal từ 1/12 đến 3/12 của người khác',
    ]) {
      expect(a.answer(q), isNot(contains('3000.00 kcal')));
    }
    expect(a.answer('PR bài đẩy?'), contains('bài nào'));
  });
}
