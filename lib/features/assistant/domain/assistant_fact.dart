import '../../progress_review/application/review_controller.dart';
import 'assistant_scope.dart';

enum FactSource { nutrition, workout, progress }

final class AssistantFact {
  AssistantFact(this.scope, this.source, this.text) {
    scope.requireCurrent();
    if (text.trim().isEmpty) throw const FormatException();
    final d = domain;
    if ((d.status == ReviewStatus.ready || d.status == ReviewStatus.empty) &&
        (d.value == null ||
            d.revision == null ||
            d.revision!.isEmpty ||
            d.loadedAt == null)) {
      throw StateError('Thiếu bằng chứng nguồn.');
    }
  }
  final AssistantScope scope;
  final FactSource source;
  final String text;
  ReviewDomain<Object> get domain => switch (source) {
    FactSource.nutrition => scope.nutrition,
    FactSource.workout => scope.workout,
    FactSource.progress => scope.progress,
  };
  String get label => switch (source) {
    FactSource.nutrition => 'Dinh dưỡng',
    FactSource.workout => 'Tập luyện',
    FactSource.progress => 'Tiến trình',
  };
  String render() {
    scope.requireCurrent();
    final stamp = domain.loadedAt?.toLocal().toString().substring(0, 16);
    return '$label${stamp == null ? "" : " · $stamp"}\n$text';
  }
}
