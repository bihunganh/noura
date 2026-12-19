import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/application/workout_catalog_option.dart';
import 'package:noura/features/workout/application/workout_library.dart';
import 'package:noura/features/workout/application/workout_personal.dart';
import 'package:noura/features/workout/application/workout_sentence.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/domain/workout_summary.dart';
import 'package:noura/features/workout/presentation/widgets/workout_personal_form.dart';

import 'workout_domain_test.dart' as fixtures;
import 'workout_library_8007_test.dart' show catalogFixture;

const _id = 'noura-personal-11111111-1111-4111-8111-111111111111';

void main() {
  test('H07 personal name with embedded numbers keeps both movements', () {
    const basis = 'cable-stack-kg-v1';
    final option = WorkoutCatalogOption(
      exerciseId: _id,
      displayName: 'Keo cap M6A',
      catalogVersion: 'noura-personal-v1.Lưng',
      basisId: basis,
      basisLabel: WorkoutPersonalRequest.loadRules[basis]!.loadLabel,
      mode: WorkoutLoadMode.externalTotal,
      allowedSides: {WorkoutSide.bilateral},
    );
    const sentence =
        'Keo cap M6A 10 kg 2 hiep 10 lan roi keo xo rong tay 30 kg 2 hiep 8 lan';
    final catalog = catalogFixture();
    final parsed = parseWorkoutSentence(sentence, [...catalog, option]);
    expect(parsed.map((g) => g.load?.decimal), ['10.00', '30.00']);
    expect(parsed.first.option, same(option));
    expect(parsed.last.reps, 8);
    expect(
      () => parseWorkoutSentence(sentence, catalog),
      throwsFormatException,
    );
  });

  test(
    'Private catalog, search, sentence, per-rep load, PR and working-set totals',
    () {
      final request = WorkoutPersonalRequest(
        name: 'Đẩy ghế riêng',
        muscle: 'Ngực',
        basis: 'barbell-total-kg-v1',
      );
      final rule = WorkoutPersonalRequest.loadRules[request.basis]!;
      final option = WorkoutCatalogOption(
        exerciseId: _id,
        displayName: request.name,
        catalogVersion: 'noura-personal-v1.Ngực',
        basisId: request.basis,
        basisLabel: rule.loadLabel,
        mode: WorkoutLoadMode.externalTotal,
        allowedSides: {WorkoutSide.bilateral},
      );
      expect(WorkoutPersonalRequest.loadRules, hasLength(9));
      expect(request.matches(option), isTrue);
      expect(WorkoutLibrary.matches(option, 'day ghe rieng'), isTrue);
      expect(WorkoutLibrary.matches(option, 'nguc thanh don'), isTrue);
      const text = 'đẩy ghế riêng 10 kg 1 hiệp 10 lần';
      final public = catalogFixture();
      expect(() => parseWorkoutSentence(text, public), throwsFormatException);
      final parsed = parseWorkoutSentence(text, [...public, option]).single;
      final session = fixtures.session([
        fixtures.exercise(
          parsed.option.exerciseId,
          [
            fixtures.row('warm', '25', 8, kind: WorkoutSetKind.warmup),
            fixtures.row('main', parsed.load!.decimal, parsed.reps),
          ],
          name: parsed.option.displayName,
          basis: parsed.option.basisId,
        ),
      ]);
      final result = WorkoutSummary.calculate(
        ownerId: 'A',
        sessions: [session],
      );
      expect(result.workingSets, 1);
      expect(result.externalVolumeHundredths, 10000);
      final record = result.perExercise.values.single.best;
      expect(record.set.load!.hundredths, 1000);
      expect(record.set.reps, 10);
      expect(record.session.exercises.single.displayName, request.name);
      expect(
        WorkoutSummary.calculate(
          ownerId: 'B',
          sessions: [session],
        ).sessionCount,
        0,
      );
    },
  );

  testWidgets(
    'Private creation requires explicit tap, suppresses repeat and does not retry unknown response',
    (tester) async {
      final responses = <Completer<String>>[];
      final published = <String>[];
      final requests = <WorkoutPersonalRequest>[];
      final checks = <WorkoutPersonalRequest>[];
      final lookup = Completer<String>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: WorkoutPersonalForm(
                enabled: true,
                create: (request) {
                  requests.add(request);
                  final response = Completer<String>();
                  responses.add(response);
                  return response.future;
                },
                onCreated: published.add,
                check: (request) {
                  checks.add(request);
                  return lookup.future;
                },
                onCancel: () {},
              ),
            ),
          ),
        ),
      );
      final save = find.byKey(const Key('workout-personal-save'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.enterText(
        find.byKey(const Key('workout-personal-name')),
        'Đẩy ghế riêng',
      );
      for (final choice in ['Ngực', 'Thanh đòn']) {
        await tester.ensureVisible(find.text(choice));
        await tester.pumpAndSettle();
        await tester.tap(find.text(choice));
        await tester.pumpAndSettle();
      }
      expect(requests, isEmpty);
      final press = tester.widget<FilledButton>(save).onPressed!;
      press();
      press();
      await tester.pump();
      expect(requests.single.toParams(), {
        'p_name': 'Đẩy ghế riêng',
        'p_group': 'Ngực',
        'p_basis': 'barbell-total-kg-v1',
      });
      responses.single.completeError(TimeoutException('synthetic'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Chưa xác nhận được kết quả'), findsOneWidget);
      expect(published, isEmpty);
      expect(requests, hasLength(1));
      expect(save, findsNothing);
      press();
      expect(requests, hasLength(1));
      final read = tester
          .widget<FilledButton>(find.byKey(const Key('workout-personal-check')))
          .onPressed!;
      read();
      read();
      await tester.pump();
      expect(checks.single, same(requests.single));
      lookup.complete(_id);
      await tester.pumpAndSettle();
      expect(published, [_id]);
      expect(requests, hasLength(1));
    },
  );
}
