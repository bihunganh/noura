import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/app/noura_app.dart';
import 'package:noura/app/router/app_router.dart';
import 'package:noura/app/router/app_routes.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/progress_review/application/review_providers.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import '../../helpers/auth_fakes.dart';
import 'package:noura/features/assistant/application/module_request.dart';
import 'package:noura/features/assistant/domain/assistant_scope.dart';
import 'package:noura/features/assistant/presentation/module_action_editor.dart';
import 'package:noura/features/assistant/presentation/module_action_route.dart';
import 'package:noura/features/assistant/presentation/review_assistant_panel.dart';
import 'package:noura/features/progress/application/progress_submission_providers.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/application/review_session_phase_bridge.dart';
import 'package:noura/features/progress_review/data/mock_review_source.dart';
import 'package:noura/features/workout/domain/workout.dart';
import '../workout/workout_workspace_controller_test.dart' as harness;
import '../progress_review/review_test_support.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_pending.dart';
import 'package:noura/features/progress/application/progress_draft_submission.dart';
import 'package:noura/features/progress/application/progress_protocol.dart';
import 'package:noura/features/progress/domain/progress.dart';
import '../progress/progress_confirmation_section_review_test.dart'
    show SyntheticStore;
import '../progress/progress_draft_submission_test.dart' show ProductGateway;
import '../progress/progress_sdk_fixtures.dart';

const weight = 'Ghi cân nặng 71 kg ngày 6/12/2026';
const exercise = 'Thêm hiệp chính 65 kg x 8 lần';

Future<AssistantScope> selection(String owner, {bool short = false}) async {
  final data = input(0)
    ..['owner'] = owner
    ..['from'] = '2026-12-01'
    ..['to'] = short ? '2026-12-03' : '2026-12-08'
    ..['phase'] = null
    ..['selected_photo_ids'] = [null, null]
    ..['selected_metric_dates'] = ['2026-12-01', '2026-12-03'];
  for (final k in ['metrics', 'nutrition', 'workout', 'photos']) {
    data[k] = [];
  }
  final s = MockReviewSource(data),
      c = ReviewController(s),
      b = ReviewSessionPhaseBridge(c);
  addTearDown(() {
    b.dispose();
    c.dispose();
  });
  b.bindSession(ReviewHostSession(ownerId: owner, isCurrent: () => true));
  await b.select(s.selection);
  return AssistantScope(c, b.capture(c.currentRequest!));
}

Future<void> press(WidgetTester tester, String label) async {
  final target = find.text(label);
  expect(target, findsOneWidget, reason: label);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> chat(
  WidgetTester tester,
  AssistantScope scope,
  String sentence, {
  ProgressDraftSubmission? submission,
  harness.Rig? rig,
}) async {
  tester.view.physicalSize = const Size(900, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (submission != null)
          progressDraftSubmissionProvider.overrideWithValue(submission),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: SingleChildScrollView(
              child: ReviewAssistantPanel(
                scope: scope,
                showFood: false,
                openModule: (r) async {
                  if (rig == null) return openModuleAction(context, r);
                  return await Navigator.of(context).push<bool>(
                        MaterialPageRoute<bool>(
                          builder: (_) => ModuleActionEditor(
                            request: r,
                            workspace: rig.workspace,
                          ),
                        ),
                      ) ==
                      true;
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await press(tester, 'Hỏi về giai đoạn này');
  await tester.enterText(find.byType(TextField).last, sentence);
  await tester.testTextInput.receiveAction(TextInputAction.send);
  await tester.pumpAndSettle();
  if (submission != null || rig != null) {
    expect(find.byType(ModuleActionEditor), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      sentence,
    );
  }
}

Future<void> confirmTwice(WidgetTester tester) async {
  final button = find.text('Xác nhận lưu');
  await tester.ensureVisible(button);
  final tap = tester
      .widget<FilledButton>(
        find.ancestor(of: button, matching: find.byType(FilledButton)),
      )
      .onPressed!;
  // Simulate two callbacks in the same frame before the disabled button rebuilds.
  tap();
  tap();
  await tester.pumpAndSettle();
}

void main() {
  test('Single use handoff, no ID or food quantity inference', () async {
    final scope = await selection('A');
    expect(ModuleRequest.fromChat(scope, 'Thêm 1 kg cơm trắng'), isNull);
    expect(ModuleRequest.fromChat(scope, 'Xóa hiệp chính'), isNull);
    expect(ModuleRequest.fromChat(scope, '$weight${" " * 180}'), isNull);
    final transfer = ModuleRequest.fromChat(scope, weight)!;
    expect(transfer.toString(), isNot(contains('71')));
    expect(transfer.take(), weight);
    expect(transfer.take(), isNull);
    final stale = ModuleRequest.fromChat(scope, exercise)!;
    scope.controller.clear();
    expect(stale.take(), isNull);
    expect(ModuleRequest.fromChat(scope, exercise), isNull);
  });
  testWidgets('Writer off closes the route without exposing the sentence', (
    tester,
  ) async {
    await chat(tester, await selection('A'), exercise);
    expect(find.textContaining('Chưa bật quyền ghi buổi tập'), findsOneWidget);
    expect(find.text(exercise), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text(exercise), findsNothing);
  });
  for (final branch in [
    'create',
    'edit',
    'cancel',
    'stale',
    'lost response',
    'outside',
    'app router',
    'app router manual only',
    'other owner',
    'incomplete',
  ]) {
    testWidgets('Review chat to M3 · $branch', (tester) async {
      final gateway = ProductGateway();
      if (branch != 'create') {
        gateway.rows[sdkRow] = sdkTarget()..['waist_cm'] = '78.00';
      }
      const active = true;
      final scope = ProgressSessionScope(
        ownerId: sdkOwner,
        isCurrent: () => active,
      );
      final controller = ProgressController(
        gateway: gateway,
        initialRange: ProgressRange(
          ProgressDate.parse('2026-12-01'),
          ProgressDate.parse('2026-12-31'),
        ),
        idFactory: () => sdkRow,
        clock: () => gateway.now,
      );
      final store = SyntheticStore();
      var key = 0;
      final submission = ProgressDraftSubmission.forTesting(
        controller: controller,
        gateway: gateway,
        pending: ProgressPendingCoordinator(gateway: gateway, store: store),
        currentScope: () => scope,
        calendarFor: (s) async => gateway.calendar(s),
        commandKey: () =>
            '20000000-0000-0000-0000-${(++key).toString().padLeft(12, '0')}',
        clock: () => gateway.now,
      );
      try {
        await controller.bind(scope);

        if (branch == 'app router' || branch == 'app router manual only') {
          final enrolled = branch == 'app router';
          tester.view.physicalSize = const Size(360, 780);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final auth = FakeAuthenticationGateway(
            session: AuthUserSession(userId: sdkOwner),
            onboardingComplete: true,
          );
          addTearDown(auth.dispose);
          final router = createAppRouter(
            initialLocation: AppRoutes.reviewPath,
            readAuth: () => const AuthViewState(
              session: AuthSessionState(
                status: AuthStatus.signedInComplete,
                userId: sdkOwner,
              ),
            ),
          );
          addTearDown(router.dispose);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                authenticationGatewayProvider.overrideWithValue(auth),
                onboardingPersistenceGatewayProvider.overrideWithValue(
                  FakeOnboardingPersistenceGateway(),
                ),
                progressDraftSubmissionProvider.overrideWithValue(submission),
                if (enrolled) ...[
                  assistantWeightOwnerProvider.overrideWithValue(sdkOwner),
                  assistantWeightSubmissionProvider.overrideWithValue(
                    submission,
                  ),
                ],
              ],
              child: NouraApp(router: router),
            ),
          );
          await tester.pumpAndSettle();
          final host = ProviderScope.containerOf(
            tester.element(find.text('Chọn khoảng ngày')),
            listen: false,
          ).read(reviewAppHostProvider)!;
          await host.select(
            ReviewSelection(
              owner: sdkOwner,
              range: ProgressRange(
                ProgressDate.parse('2026-12-01'),
                ProgressDate.parse('2026-12-08'),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final before = host.controller.currentRequest!;
          await press(tester, 'Hỏi về giai đoạn này');
          final field = find.byWidgetPredicate(
            (w) =>
                w is TextField &&
                w.decoration?.hintText == 'Hỏi về khoảng đã chọn',
          );
          await tester.ensureVisible(field);
          await tester.enterText(field, weight);
          await tester.testTextInput.receiveAction(TextInputAction.send);
          await tester.pumpAndSettle();
          expect(
            router.routeInformationProvider.value.uri.path,
            AppRoutes.reviewPath,
          );
          expect(router.routeInformationProvider.value.uri.query, isEmpty);
          expect(gateway.executes, 0);
          if (!enrolled ||
              !const bool.fromEnvironment('NOURA_M5_MODULE_TEXT')) {
            expect(
              find.textContaining('Bạn có thể nhập “Ghi cân nặng'),
              findsNothing,
            );
            expect(gateway.previews, 0);
            expect(find.byType(ModuleActionEditor), findsNothing);
            expect(host.controller.currentRequest, same(before));
            return;
          }
          await press(tester, 'Xem trước');
          expect(gateway.executes, 0);
          await press(tester, 'Xác nhận lưu');
          expect(gateway.executes, 1);
          expect(gateway.receipts, hasLength(1));
          expect(gateway.rows.values.single['waist_cm'], '78.00');
          expect(host.controller.currentRequest, isNot(same(before)));
          expect(
            host.controller.currentRequest!.selection,
            same(before.selection),
          );
          expect(find.byType(ModuleActionEditor), findsNothing);
          expect(find.text(weight), findsNothing);
          expect(tester.takeException(), isNull);
          return;
        }
        final selected = await selection(
          branch == 'other owner' ? 'B' : sdkOwner,
          short: branch == 'outside',
        );
        await chat(
          tester,
          selected,
          branch == 'incomplete' ? 'Ghi cân nặng 71 kg' : weight,
          submission: submission,
        );
        await press(tester, 'Xem trước');
        expect(gateway.executes, 0);
        expect(store.row, isNull);
        if (['other owner', 'incomplete'].contains(branch)) {
          expect(find.text('Xác nhận lưu'), findsNothing);
          expect(controller.state.preview, isNull);
          return;
        }
        expect(find.text('Xác nhận lưu'), findsOneWidget);
        expect(find.textContaining('Chưa có cm'), findsNothing);
        if (branch != 'create') {
          expect(find.textContaining('Cân nặng cũ'), findsOneWidget);
          expect(find.textContaining('78,00 cm'), findsOneWidget);
        } else {
          expect(find.textContaining('Chưa có số đo vòng eo'), findsOneWidget);
        }
        if (branch == 'outside') {
          expect(find.textContaining('Ngày đo nằm ngoài'), findsOneWidget);
        }
        if (branch == 'stale' || branch == 'cancel') {
          if (branch == 'stale') {
            selected.controller.clear();
            await tester.pumpAndSettle();
          } else {
            await press(tester, 'Hủy');
          }
          expect(find.text('Xác nhận lưu'), findsNothing);
          expect(controller.state.preview, isNull);
          expect(gateway.executes, 0);
          return;
        }
        if (branch == 'edit') {
          await press(tester, 'Sửa yêu cầu');
          final editor = tester.widget<TextField>(find.byType(TextField).last);
          expect(editor.enableSuggestions, isTrue);
          expect(editor.hintLocales, contains(const Locale('vi', 'VN')));
          expect(controller.state.preview, isNull);
          await tester.enterText(
            find.byType(TextField).last,
            weight.replaceFirst('71', '72'),
          );
          await press(tester, 'Xem trước');
          expect(gateway.executes, 0);
        }
        gateway.loseResponse = branch == 'lost response';
        await confirmTwice(tester);
        expect(gateway.executes, 1);
        expect(gateway.receipts, hasLength(1));
        expect(gateway.rows, hasLength(1));
        final row = gateway.rows.values.single;
        expect(row['waist_cm'], branch == 'create' ? null : '78.00');
        expect(row['weight_kg'], branch == 'edit' ? '72.00' : '71.00');
        if (branch == 'lost response') {
          expect(find.textContaining('Không gửi lại'), findsOneWidget);
          expect(find.text('Xác nhận lưu'), findsNothing);
          expect(store.row, isNotNull);
          expect(
            (await submission.reconcile())?.outcome,
            ProgressOutcome.applied,
          );
          expect(gateway.executes, 1);
        } else {
          expect(find.byType(ModuleActionEditor), findsNothing);
          expect(find.text(weight), findsNothing);
        }
        expect(store.row, isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        submission.dispose();
        controller.dispose();
      }
    });
  }
  for (final branch in [
    'history',
    'edit',
    'cancel',
    'dirty',
    'missing reps',
    'missing load',
    'stale',
    'lost response',
  ]) {
    testWidgets('Review chat to M2 · $branch', (tester) async {
      final selected = await selection('A');
      final rig = harness.Rig(), w = rig.workspace;
      addTearDown(w.dispose);
      rig.reader.rows.add(
        WorkoutSession(
          id: 'session',
          ownerId: 'A',
          date: WorkoutDate.parse('2026-12-02'),
          timezoneIana: 'Asia/Ho_Chi_Minh',
          createdAt: DateTime.utc(2026, 12, 2),
          status: WorkoutStatus.completed,
          exercises: [
            WorkoutExercise(
              entryId: 'entry',
              exerciseId: 'bench',
              displayName: 'Đẩy ngực',
              basisId: 'barbell',
              side: WorkoutSide.bilateral,
              mode: WorkoutLoadMode.externalTotal,
              sets: [
                WorkoutSet(
                  id: 's',
                  kind: WorkoutSetKind.working,
                  performed: true,
                  reps: 8,
                  load: WorkoutLoad.parse('300.01'),
                ),
              ],
            ),
          ],
        ),
      );
      await w.bindAuth(harness.auth('A'), harness.a);
      if (branch == 'dirty') await w.begin(harness.draft());
      await chat(tester, selected, exercise, rig: rig);
      if (branch == 'dirty') {
        expect(find.textContaining('Cần mở Tập luyện'), findsOneWidget);
        expect(w.state.editor.hasUnsavedChanges, isTrue);
        expect(rig.gateway.writes, 0);
        return;
      }
      await press(tester, '1. 02/12/2026');
      await press(tester, '1. Đẩy ngực');
      if (branch == 'missing reps' || branch == 'missing load') {
        await tester.enterText(
          find.byType(TextField).last,
          branch == 'missing reps'
              ? 'Thêm hiệp chính 65 kg'
              : 'Thêm hiệp chính 8 lần',
        );
        await press(tester, 'Xem trước');
        expect(
          find.text('Kiểm tra số lần và mức tạ mỗi lần của bài đã chọn.'),
          findsOneWidget,
        );
        expect(find.text('Xác nhận lưu'), findsNothing);
        expect(w.state.editor.preview, isNull);
        expect(w.state.editor.hasUnsavedChanges, isFalse);
        expect(rig.gateway.writes, 0);
        return;
      }
      await press(tester, 'Xem trước');
      expect(rig.gateway.writes, 0);
      expect(find.textContaining('65,00 kg'), findsOneWidget);
      if (branch == 'cancel' || branch == 'stale') {
        if (branch == 'stale') {
          selected.controller.clear();
          await tester.pumpAndSettle();
          await tester.pageBack();
          await tester.pumpAndSettle();
        } else {
          await press(tester, 'Hủy');
        }
        expect(w.state.editor.hasUnsavedChanges, isFalse);
        expect(w.state.editor.preview, isNull);
        expect(rig.gateway.writes, 0);
        return;
      }
      if (branch == 'edit') {
        await press(tester, 'Sửa yêu cầu');
        await tester.enterText(
          find.byType(TextField).last,
          exercise.replaceFirst('8', '7'),
        );
        await press(tester, 'Xem trước');
        expect(rig.gateway.writes, 0);
      }
      expect(find.byType(CheckboxListTile), findsWidgets);
      await press(tester, 'Xác nhận lưu');
      expect(rig.gateway.writes, 0);
      for (final tile in find.byType(CheckboxListTile).evaluate().toList()) {
        await tester.tap(find.byWidget(tile.widget));
        await tester.pumpAndSettle();
      }
      rig.gateway.loseResponse = branch == 'lost response';
      await confirmTwice(tester);
      expect(rig.gateway.writes, 1);
      if (branch == 'lost response') {
        expect(find.textContaining('Không gửi lại'), findsOneWidget);
        expect(w.state.editor.pending, isNotNull);
      } else {
        final saved = w.state.editor.persisted!;
        expect(saved.version, 2);
        expect(saved.draft.exercises.single.sets, hasLength(2));
        expect(
          saved.draft.exercises.single.sets.last.repsText,
          branch == 'edit' ? '7' : '8',
        );
        expect(find.byType(ModuleActionEditor), findsNothing);
      }
    });
  }
}
