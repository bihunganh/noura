import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../application/intent_router.dart';
import '../domain/assistant_intent.dart';

/// No network calls without a separately reviewed host override.
final assistantSuggestionProvider = Provider<SuggestionFactory?>((_) => null);

// Same grammar as isReadPlan on the Edge. Reject ACT and scrambled tokens
// before calling the SDK, even if a caller bypasses the normal intent router.
bool _readOnly(IntentPlan plan) {
  final tokens = plan.tokens;
  if (tokens.length < 3 ||
      tokens.first != IntentToken.question ||
      tokens.last != IntentToken.range ||
      !const {
        IntentToken.meal,
        IntentToken.training,
        IntentToken.record,
        IntentToken.measurement,
        IntentToken.milestone,
        IntentToken.describe,
      }.contains(tokens[1])) {
    return false;
  }
  const modifiers = [
    IntentToken.sum,
    IntentToken.average,
    IntentToken.compare,
    IntentToken.missing,
  ];
  var previous = -1;
  for (final token in tokens.skip(2).take(tokens.length - 3)) {
    final index = modifiers.indexOf(token);
    if (index <= previous) return false;
    previous = index;
  }
  return true;
}

SuggestionFactory edgeSuggestion(
  SupabaseClient client,
  bool Function() current,
) => (scope) {
  final session = client.auth.currentSession;
  bool active() =>
      current() &&
      scope.current &&
      session != null &&
      session.user.id == scope.selection.owner &&
      identical(session, client.auth.currentSession);
  return (plan) async {
    if (!_readOnly(plan) || !active()) throw StateError('Session unavailable');
    final response = await client.functions.invoke(
      'noura-assistant',
      headers: {'Authorization': 'Bearer ${session!.accessToken}'},
      body: plan.toWire(),
    );
    if (!active() || response.status != 200) {
      throw StateError('Suggestion unavailable');
    }
    return response.data;
  };
};
