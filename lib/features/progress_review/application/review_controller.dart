import 'package:flutter/foundation.dart';
import '../../workout/domain/workout_summary.dart';
import '../../workout/domain/workout.dart';
import '../../nutrition_diary/domain/nutrition_diary_read.dart';
import '../domain/progress_review.dart';

enum ReviewStatus { loading, ready, empty, unavailable }

final class ReviewDomain<T> {
  const ReviewDomain(this.status, {this.value, this.revision, this.loadedAt});
  final ReviewStatus status;
  final T? value;
  final String? revision;
  final DateTime? loadedAt;
}

/// Isolated presentation coordinator; no app providers, writers or session API.
final class ReviewController extends ChangeNotifier {
  ReviewController(this.source);
  final ReviewSource source;
  ReviewRequest? _request;
  bool _disposed = false;
  ReviewSelection? get selection => _request?.selection;

  /// Read-only binding seam for the session/phase host; never an Auth authority.
  ReviewRequest? get currentRequest => _request;
  ReviewDomain<ReviewNutrition> nutrition = const ReviewDomain(
    ReviewStatus.loading,
  );
  ReviewDomain<WorkoutSummary> workout = const ReviewDomain(
    ReviewStatus.loading,
  );
  ReviewDomain<ReviewProgress> progress = const ReviewDomain(
    ReviewStatus.loading,
  );

  // Keep only the immutable rows validated for this exact Review request.
  List<NutritionDiarySnapshot>? _meals;
  List<WorkoutSession>? _sessions;

  ({List<NutritionDiarySnapshot> meals, List<WorkoutSession> sessions})
  exportRows(ReviewRequest request) {
    if (_disposed ||
        !identical(_request, request) ||
        _meals == null ||
        _sessions == null ||
        nutrition.value == null ||
        workout.value == null ||
        progress.value == null) {
      throw StateError('Review changed');
    }
    return (meals: _meals!, sessions: _sessions!);
  }

  void _releaseRows() {
    _meals = null;
    _sessions = null;
  }

  Future<void> select(ReviewSelection choice) async {
    _releaseRows();
    if (_disposed) return;
    final r = ReviewRequest(choice);
    _request = r;
    nutrition = const ReviewDomain(ReviewStatus.loading);
    workout = const ReviewDomain(ReviewStatus.loading);
    progress = const ReviewDomain(ReviewStatus.loading);
    notifyListeners();
    await Future.wait([
      _load(
        r,
        () => source.nutrition(r),
        (request, read) {
          final result = ReviewNutrition.calculate(request, read);
          _meals = List.unmodifiable(read.value);
          return result;
        },
        (v) => v.loggedDays == 0,
        (v) => nutrition = v,
      ),
      _load(
        r,
        () => source.workout(r),
        (request, read) {
          final result = reviewWorkout(request, read);
          _sessions = List.unmodifiable(read.value);
          return result;
        },
        (v) => v.sessionCount == 0,
        (v) => workout = v,
      ),
      _load(
        r,
        () => source.progress(r),
        ReviewProgress.calculate,
        (v) => v.isEmpty,
        (v) => progress = v,
      ),
    ]);
  }

  Future<void> _load<T, S>(
    ReviewRequest r,
    Future<ReviewRead<S>> Function() read,
    T Function(ReviewRequest, ReviewRead<S>) calculate,
    bool Function(T) empty,
    void Function(ReviewDomain<T>) assign,
  ) async {
    bool current() => !_disposed && identical(_request, r);
    // A listener can synchronously clear or replace this selection during notify.
    if (!current()) return;
    try {
      final result = await read();
      if (!current()) return;
      final value = calculate(r, result);
      assign(
        ReviewDomain(
          empty(value) ? ReviewStatus.empty : ReviewStatus.ready,
          value: value,
          revision: result.revision,
          loadedAt: result.loadedAt,
        ),
      );
    } catch (_) {
      if (!current()) return;
      assign(const ReviewDomain(ReviewStatus.unavailable));
    }
    if (current()) notifyListeners();
  }

  /// Host must call synchronously on logout/session invalidation, including A→A.
  void clear() {
    _releaseRows();
    if (_disposed) return;
    _request = null;
    nutrition = const ReviewDomain(ReviewStatus.loading);
    workout = const ReviewDomain(ReviewStatus.loading);
    progress = const ReviewDomain(ReviewStatus.loading);
    notifyListeners();
  }

  @override
  void dispose() {
    _releaseRows();
    _disposed = true;
    _request = null;
    super.dispose();
  }
}
