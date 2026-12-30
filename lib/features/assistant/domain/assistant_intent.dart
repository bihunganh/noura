enum AssistantIntent {
  nutrition,
  adherence,
  workout,
  records,
  measurements,
  photos,
  analyze,
  food,
  workingSet,
  weight,
  clarify,
  refuse,
}

enum IntentToken {
  sum,
  average,
  compare,
  describe,
  missing,
  meal,
  training,
  record,
  measurement,
  milestone,
  add,
  set,
  amount,
  date,
  range,
  current,
  question,
}

/// The provider can suggest a topic only. No free-form text or arguments
/// can be represented on this boundary. Slot resolution stays in NOURA.
final class IntentPlan {
  IntentPlan(Iterable<IntentToken> input) : tokens = List.unmodifiable(input) {
    if (tokens.isEmpty || tokens.length > 16) throw const FormatException();
  }
  final List<IntentToken> tokens;
  Map<String, Object> toWire() => {
    'version': 1,
    'tokens': tokens.map((e) => e.name).toList(),
  };
  AssistantIntent validate(Object? result) {
    if (result is! Map ||
        result.length != 2 ||
        result['version'] is! int ||
        result['version'] != 1 ||
        result['intent'] is! String) {
      throw const FormatException();
    }
    final value = AssistantIntent.values
        .where((i) => i.name == result['intent'])
        .firstOrNull;
    if (value == null) throw const FormatException();
    final required = switch (value) {
      AssistantIntent.food => [IntentToken.add, IntentToken.meal],
      AssistantIntent.weight => [IntentToken.add, IntentToken.measurement],
      AssistantIntent.workingSet => [IntentToken.add, IntentToken.set],
      AssistantIntent.nutrition => [IntentToken.meal],
      AssistantIntent.workout => [IntentToken.training],
      AssistantIntent.records => [IntentToken.record],
      AssistantIntent.photos => [IntentToken.milestone],
      AssistantIntent.measurements => [IntentToken.measurement],
      AssistantIntent.analyze => [IntentToken.describe],
      _ => <IntentToken>[],
    };
    if (!tokens.toSet().containsAll(required)) throw const FormatException();
    return value;
  }
}
