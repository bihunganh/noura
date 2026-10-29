import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/development/android_food_development_app.dart';
import 'package:noura/features/food_logging/data/sqlite_diary_repository.dart';
import 'package:noura/features/food_logging/domain/diary_storage_failure.dart';

void main() {
  testWidgets('Android host loading has no persona chooser', (tester) async {
    final pending = Completer<SqliteDiaryRepository>();
    await tester.pumpWidget(
      AndroidFoodDevelopmentApp(openDiary: () => pending.future),
    );
    expect(find.byKey(const Key('storage-opening')), findsOneWidget);
    expect(find.byKey(const Key('development-owner')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  for (final problem in [
    DiaryStorageProblem.corruptData,
    DiaryStorageProblem.unsupportedVersion,
    DiaryStorageProblem.unavailable,
  ]) {
    testWidgets(
      'Android host $problem reports a preserved-data error, not empty success',
      (tester) async {
        await tester.pumpWidget(
          AndroidFoodDevelopmentApp(
            openDiary: () => Future.error(DiaryStorageFailure(problem)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('storage-open-error')), findsOneWidget);
        expect(find.text('Retry opening'), findsOneWidget);
        expect(find.byKey(const Key('add-food')), findsNothing);
        expect(find.byKey(const Key('diary-empty')), findsNothing);
      },
    );
  }
}
