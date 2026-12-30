import '../domain/assistant_intent.dart';
import '../domain/assistant_scope.dart';
import 'review_assistant.dart';

/// Short-lived transfer. A route rebuild, browser history or another session
/// cannot obtain a second copy from this object.
final class ModuleRequest {
  ModuleRequest._(this.scope, this.intent, this._sentence);
  final AssistantScope scope;
  final AssistantIntent intent;
  String? _sentence;
  static ModuleRequest? fromChat(AssistantScope scope, String text) {
    if (!scope.current || text.runes.length > 160) return null;
    final intent = ReviewAssistant(scope).classify(text);
    if (intent != AssistantIntent.weight &&
        intent != AssistantIntent.workingSet) {
      return null;
    }
    // A food quantity in kg alone is not a request to update body weight.
    if (intent == AssistantIntent.weight &&
        !RegExp(
          r'^(?:ghi|them|nhap) (?:can nang\b|\d+(?:[.,]\d+)? *kg (?:vao )?ngay )',
        ).hasMatch(foldVietnamese(text))) {
      return null;
    }
    return ModuleRequest._(scope, intent, text.trim());
  }

  String? take() {
    final result = _sentence;
    _sentence = null;
    return scope.current ? result : null;
  }

  void clear() => _sentence = null;
  @override
  String toString() => 'ModuleRequest(redacted)';
}

typedef OpenModule = Future<bool> Function(ModuleRequest request);
