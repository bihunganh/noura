import 'dart:convert';
import 'dart:io';
import 'package:noura/features/nutrition_diary/domain/nutrition_diary_read.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress_review/data/mock_review_source.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'package:noura/features/workout/domain/workout.dart';

List<Map<String, dynamic>> fixtures() =>
    (jsonDecode(
              File(
                'docs/m4/REVIEW_M4_MOCK_FIXTURES_V00_20261208.json',
              ).readAsStringSync(),
            )['cases']
            as List)
        .cast<Map<String, dynamic>>();

Map<String, dynamic> input(int index) =>
    fixtures()[index]['inputs'] as Map<String, dynamic>;
MockReviewSource mock(int index) => MockReviewSource(input(index));

ReviewRead<T> altered<T>(
  ReviewRead<T> value, {
  T? data,
  bool? complete,
  ReviewRequest? request,
  int? count,
  String? revision,
}) => ReviewRead(
  request: request ?? value.request,
  value: data ?? value.value,
  revision: revision ?? value.revision,
  loadedAt: value.loadedAt,
  complete: complete ?? value.complete,
  rowCount: count ?? value.rowCount,
);

class TestSource implements ReviewSource {
  TestSource(this.base);
  final ReviewSource base;
  Future<ReviewRead<List<NutritionDiarySnapshot>>> Function(ReviewRequest)?
  onNutrition;
  Future<ReviewRead<List<WorkoutSession>>> Function(ReviewRequest)? onWorkout;
  Future<ReviewRead<ProgressSnapshot>> Function(ReviewRequest)? onProgress;
  @override
  Future<ReviewRead<List<NutritionDiarySnapshot>>> nutrition(ReviewRequest r) =>
      onNutrition?.call(r) ?? base.nutrition(r);
  @override
  Future<ReviewRead<List<WorkoutSession>>> workout(ReviewRequest r) =>
      onWorkout?.call(r) ?? base.workout(r);
  @override
  Future<ReviewRead<ProgressSnapshot>> progress(ReviewRequest r) =>
      onProgress?.call(r) ?? base.progress(r);
}
