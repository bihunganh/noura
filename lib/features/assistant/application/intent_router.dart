import '../domain/assistant_intent.dart';
import '../domain/assistant_scope.dart';
import 'review_assistant.dart';
import 'review_workout_week.dart';

typedef SuggestTopic = Future<Object?> Function(IntentPlan);
typedef SuggestionFactory = SuggestTopic Function(AssistantScope);

/// This boundary can only ask a closed vocabulary question. The original
/// expression and all values, names and dates stay within the app.
final class IntentRouter {
  IntentRouter(
    this.scope,
    this.suggest, {
    this.workoutToday,
    this.timeout = const Duration(seconds: 9),
  });
  final AssistantScope scope;
  final SuggestTopic? suggest;
  final WorkoutToday? workoutToday;
  final Duration timeout;

  IntentPlan? _plan(AssistantIntent intent, String folded) {
    final topic = switch (intent) {
      AssistantIntent.analyze => IntentToken.describe,
      AssistantIntent.nutrition => IntentToken.meal,
      AssistantIntent.workout => IntentToken.training,
      AssistantIntent.measurements => IntentToken.measurement,
      AssistantIntent.records => IntentToken.record,
      AssistantIntent.photos => IntentToken.milestone,
      _ => null,
    };
    if (topic == null) return null;
    bool cue(String pattern) => RegExp(pattern).hasMatch(folded);
    return IntentPlan([
      IntentToken.question,
      topic,
      if (cue(r'\btong\b')) IntentToken.sum,
      if (cue(r'\btrung binh\b')) IntentToken.average,
      if (cue(r'\b(so sanh|thay doi)\b')) IntentToken.compare,
      if (cue(r'\b(thieu|du chua)\b')) IntentToken.missing,
      IntentToken.range,
    ]);
  }

  Future<String> answer(String question) async {
    scope.requireCurrent();
    final local = ReviewAssistant(scope);
    final intent = local.classify(question);
    if (intent == AssistantIntent.clarify &&
        isWorkoutWeek(foldVietnamese(question))) {
      return workoutWeek(scope, workoutToday);
    }
    final api = suggest;
    if (api == null) return local.answer(question);
    final plan = _plan(intent, foldVietnamese(question));
    if (plan == null) return local.answer(question);
    AssistantIntent? suggestion;
    try {
      suggestion = plan.validate(await api(plan).timeout(timeout));
    } catch (_) {
      // Do not surface provider errors or replay with a different session.
    }
    scope.requireCurrent();
    if (suggestion == AssistantIntent.clarify) {
      return 'Bạn muốn xem dinh dưỡng, tập luyện hay chỉ số trong khoảng này?';
    }
    if (suggestion == AssistantIntent.refuse) {
      return 'Trợ lý chưa thể xử lý câu này. Hãy chọn một mục trong Tổng kết.';
    }
    final fallback = suggestion != intent;
    final answer = local.answer(question);
    return fallback ? 'Đang dùng dữ liệu cục bộ.\n$answer' : answer;
  }
}
