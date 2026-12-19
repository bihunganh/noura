import '../../workout/domain/workout.dart';
import '../domain/assistant_scope.dart';
import '../domain/assistant_intent.dart';
import 'review_assistant.dart';

typedef WorkoutToday = Future<WorkoutDate> Function(AssistantScope scope);

bool isWorkoutWeek(String phrase) => RegExp(
  r'^(?:trong )?(?:tuan nay (?:toi |minh )?(?:da )?(?:di )?tap (?:duoc )?(?:bao nhieu|may) buoi|(?:toi |minh )?(?:da )?(?:di )?tap (?:duoc )?(?:bao nhieu|may) buoi (?:trong )?tuan nay)[.?!]?$',
).hasMatch(phrase);

/// A week-to-date question never borrows the device calendar or a wider
/// aggregate. The only total we can cite is the current M4 selection.
Future<String> workoutWeek(AssistantScope scope, WorkoutToday? read) async {
  scope.requireCurrent();
  const missing =
      'Chưa xác minh được lịch tập M2. Kiểm tra múi giờ tài khoản hoặc chọn khoảng ngày cụ thể trong Tổng kết.';
  if (read == null) return missing;
  late WorkoutDate today;
  try {
    today = await read(scope).timeout(const Duration(seconds: 12));
  } catch (_) {
    scope.requireCurrent();
    return missing;
  }
  scope.requireCurrent();
  final monday = today.calendar
      .subtract(Duration(days: today.calendar.weekday - DateTime.monday))
      .toIso8601String()
      .split('T')
      .first;
  final range = scope.selection.range;
  final label =
      'Tuần này theo lịch tập M2 · thứ Hai $monday → hôm nay ${today.value}';
  if (range.start.value != monday || range.end.value != today.value) {
    return '$label. Hãy chọn đúng khoảng này trong Tổng kết rồi hỏi lại.';
  }
  final fact = ReviewAssistant(scope).facts(AssistantIntent.workout).single;
  return '$label\n${fact.render()}';
}
