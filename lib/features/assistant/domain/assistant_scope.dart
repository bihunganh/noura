import '../../progress_review/application/review_controller.dart';
import '../../progress_review/data/module_review_source.dart';
import '../../progress_review/domain/progress_review.dart';

/// No copy of credentials or serialized private snapshot. A new request,
/// a replaced domain or even a same-owner session change revokes this scope.
final class AssistantScope {
  AssistantScope(this.controller, this.lease)
    : nutrition = controller.nutrition,
      workout = controller.workout,
      progress = controller.progress {
    requireCurrent();
  }
  final ReviewController controller;
  final ReviewModuleLease lease;
  final ReviewDomain<ReviewNutrition> nutrition;
  final ReviewDomain<Object> workout, progress;
  ReviewSelection get selection => lease.request.selection;
  bool get current {
    try {
      requireCurrent();
      return true;
    } catch (_) {
      return false;
    }
  }

  void requireCurrent() {
    lease.requireCurrent(lease.request);
    if (!identical(controller.currentRequest, lease.request) ||
        !identical(controller.nutrition, nutrition) ||
        !identical(controller.workout, workout) ||
        !identical(controller.progress, progress)) {
      throw StateError('Dữ liệu đã thay đổi. Vui lòng hỏi lại.');
    }
  }
}
